#!/usr/bin/env python3
"""Summarize Q82 one-frame gas-ramp local and ordinary physical runs."""

import sys
from pathlib import Path


def fields(line: str) -> dict[str, str]:
    return dict(part.split("=", 1) for part in line.split()[1:] if "=" in part)


def summarize(path: Path) -> None:
    lines = path.read_text().splitlines()
    begin = [fields(line) for line in lines if line.startswith("Q82_PRODUCT_BEGIN ")]
    finish = [fields(line) for line in lines if line.startswith("Q82_PRODUCT_END ")]
    momentum = [fields(line) for line in lines if line.startswith("Q82_MOMENTUM ")]
    product = [fields(line) for line in lines if line.startswith("Q82_PRODUCT piece=")]
    ledger = [fields(line) for line in lines if line.startswith("Q82_PRODUCT_LEDGER ")]
    if not all(len(rows) == 1 for rows in (begin, finish, ledger)):
        raise ValueError(f"incomplete run: {path}")
    start = begin[0]
    n = int(start["substeps"])
    if start["input"] != "gasRamp" or int(start["pieces"]) != n or start["startFill"] != "0.05":
        raise ValueError(f"not a gas-ramp first-frame run: {path}")
    if momentum[0]["piece"] != "0" or momentum[-1]["piece"] != str(n) or product[-1]["piece"] != str(n):
        raise ValueError(f"missing final state: {path}")
    end = momentum[-1]
    work = ledger[0]
    energy_change = float(end["kinetic"]) + float(end["stored"]) - float(momentum[0]["stored"])
    input_work = float(work["cumulativeInput"])
    dissipation = float(work["cumulativeDissipation"])
    residual = energy_change + dissipation - input_work
    line_sum = abs(energy_change) + abs(dissipation) + abs(input_work)
    print(f"path={start['path']} substeps={n} moles={product[-1]['moles']} angular={end['angular']} "
          f"kinetic={end['kinetic']} stored={end['stored']} input={input_work} "
          f"localEvent={work['cumulativeLocalEvent']} dissipation={dissipation} "
          f"ledgerResidual={residual} ledgerRatio={abs(residual) / line_sum} source={path.name}")


if __name__ == "__main__":
    for filename in sys.argv[1:]:
        summarize(Path(filename))
