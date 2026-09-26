#!/usr/bin/env python3
"""Compare a completed legacy full-run summary with one fast run on the same commit."""

import argparse
import csv
import json
from pathlib import Path
import re


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--legacy-log", type=Path, required=True)
    parser.add_argument("--legacy-commit", required=True, help="Commit recorded by the legacy task")
    parser.add_argument("--fast-output", type=Path, required=True)
    parser.add_argument("--expected-count", type=int, default=316)
    parser.add_argument("--legacy-wall-seconds", type=float, help="Measured legacy run wall time; verify at least 2x speedup")
    args = parser.parse_args()
    metadata = json.loads((args.fast_output / "metadata.json").read_text())
    if not metadata["commit"].startswith(args.legacy_commit):
        raise SystemExit(f"commit mismatch: fast={metadata['commit']} legacy={args.legacy_commit}")
    with (args.fast_output / "timings.tsv").open() as handle:
        fast = {row["name"]: row["status"] for row in csv.DictReader(handle, delimiter="\t")}
    legacy = {}
    for line in args.legacy_log.read_text(errors="replace").splitlines():
        match = re.match(r"^([A-Z]+[0-9]+): .* \| (ok|CHECK FAILED.*)$", line)
        if match:
            legacy[match.group(1)] = match.group(2)
    if len(legacy) != args.expected_count or len(fast) != args.expected_count:
        raise SystemExit(f"incomplete comparison: legacy={len(legacy)} fast={len(fast)} expected={args.expected_count}")
    missing = sorted(set(legacy) ^ set(fast))
    differing = sorted(name for name in set(legacy) & set(fast) if (legacy[name] == "ok") != (fast[name] == "ok"))
    print(f"commit={metadata['commit']} legacy={len(legacy)} fast={len(fast)} missing={missing} differing={differing}")
    if missing or differing:
        raise SystemExit(1)
    if args.legacy_wall_seconds is None:
        print("speed=unverified (provide --legacy-wall-seconds after the legacy run completes)")
        return
    summary = json.loads((args.fast_output / "run-summary.json").read_text())
    if summary["resumed"]:
        raise SystemExit("fast run was resumed; runner_wall_s excludes the earlier segment")
    ratio = summary["runner_wall_s"] / args.legacy_wall_seconds
    print(f"legacy_wall_s={args.legacy_wall_seconds:.3f} fast_wall_s={summary['runner_wall_s']:.3f} fast/legacy={ratio:.3f}")
    if ratio > 0.5:
        raise SystemExit("speed target failed: fast run took more than half the legacy time")


if __name__ == "__main__":
    main()
