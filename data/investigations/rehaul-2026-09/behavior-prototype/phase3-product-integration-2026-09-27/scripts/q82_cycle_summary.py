#!/usr/bin/env python3
"""Summarize the opt-in Q82 physical cycle without treating an incomplete log as a pass."""

import argparse
import math
from collections import defaultdict
from pathlib import Path


def fields(line: str) -> dict[str, str]:
    return dict(part.split("=", 1) for part in line.split()[1:] if "=" in part)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("log", type=Path)
    parser.add_argument("--allow-incomplete", action="store_true")
    parser.add_argument("--allow-failed", action="store_true", help="summarize committed prefix while retaining failure status")
    args = parser.parse_args()
    lines = args.log.read_text().splitlines()
    begin = [fields(line) for line in lines if line.startswith("Q82_CYCLE_BEGIN ")]
    end = [fields(line) for line in lines if line.startswith("Q82_CYCLE_END ")]
    failed = [line for line in lines if line.startswith("Q82_CYCLE_FAILED ")]
    rows = [fields(line) for line in lines if line.startswith("Q82_CYCLE phase=")]
    if len(begin) != 1 or len(end) > 1 or (not end and not args.allow_incomplete and not (failed and args.allow_failed)):
        raise ValueError("cycle log lacks one start and a complete end; use --allow-incomplete only for progress")
    if failed and not args.allow_failed:
        raise ValueError(f"cycle failed: {failed[-1]}")
    expected = {"charge": 10, "restAfterCharge": 2, "vent": 10, "restAfterVent": 2}
    by_phase = defaultdict(list)
    for row in rows:
        phase = row["phase"]
        if phase not in expected:
            raise ValueError(f"unknown phase {phase}")
        for name in ("triangleDelta", "triangleResidual", "ledgerRatio", "ledgerResidual", "eventWork", "kineticPeak"):
            if not math.isfinite(float(row[name])):
                raise ValueError(f"nonfinite {name} in {phase} second {row['second']}")
        by_phase[phase].append(row)
    complete = bool(end) and not failed
    if complete and any(len(by_phase[phase]) != count for phase, count in expected.items()):
        raise ValueError("end marker exists but phase row counts are incomplete")
    print(f"Q82_CYCLE_SUMMARY complete={complete} failed={bool(failed)} rows={len(rows)} shape={begin[0].get('shape')} substeps={begin[0].get('substeps')}")
    for phase, count in expected.items():
        phase_rows = by_phase[phase]
        if not phase_rows:
            continue
        numbers = [int(row["second"]) for row in phase_rows]
        if numbers != list(range(1, len(numbers) + 1)):
            raise ValueError(f"nonsequential checkpoints for {phase}: {numbers}")
        offset_rows = [row for row in phase_rows if abs(float(row["triangleDelta"])) > 0.025]
        ledger_rows = [row for row in phase_rows if float(row["ledgerRatio"]) > 0.05]
        max_offset = max(abs(float(row["triangleDelta"])) for row in phase_rows)
        max_area_residual = max(float(row["triangleResidual"]) for row in phase_rows)
        max_ledger = max(float(row["ledgerRatio"]) for row in phase_rows)
        max_abs_ledger_residual = max(abs(float(row["ledgerResidual"])) for row in phase_rows)
        max_kinetic = max(float(row["kineticPeak"]) for row in phase_rows)
        event_sum = sum(float(row["eventWork"]) for row in phase_rows)
        print(f"PHASE name={phase} rows={len(phase_rows)}/{count} maxAbsTriangleDelta={max_offset:.12g} "
              f"offsetWarningSeconds={','.join(row['second'] for row in offset_rows) or 'none'} "
              f"maxTriangleResidual={max_area_residual:.12g} maxLedgerRatio={max_ledger:.12g} "
              f"maxAbsLedgerResidualJ={max_abs_ledger_residual:.12g} "
              f"ledgerOver5Seconds={','.join(row['second'] for row in ledger_rows) or 'none'} "
              f"maxKineticJ={max_kinetic:.12g} eventWorkSumJ={event_sum:.12g}")
    if complete:
        final = end[0]
        print(f"FINAL moles={final['finalMoles']} cumulativeEventJ={final['cumulativeEvent']} "
              f"cumulativeInputJ={final['cumulativeInput']} cumulativeDissipationJ={final['cumulativeDissipation']} "
              f"kineticPeakJ={final['kineticPeak']}")
    if failed:
        print(f"FAILURE {failed[-1]}")


if __name__ == "__main__":
    main()
