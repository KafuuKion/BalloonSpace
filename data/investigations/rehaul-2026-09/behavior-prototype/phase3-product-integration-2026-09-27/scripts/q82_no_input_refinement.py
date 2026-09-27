#!/usr/bin/env python3
"""Summarize one physical frame split into Q82 no-gas substeps."""

import sys
from pathlib import Path


def fields(line: str) -> dict[str, str]:
    return dict(part.split("=", 1) for part in line.split()[1:] if "=" in part)


def report(path: Path) -> None:
    lines = path.read_text().splitlines()
    begin = [fields(line) for line in lines if line.startswith("Q82_PRODUCT_BEGIN ")]
    end = [fields(line) for line in lines if line.startswith("Q82_PRODUCT_END ")]
    if len(begin) != 1 or len(end) != 1:
        raise ValueError(f"incomplete test log: {path}")
    pieces = int(begin[0]["pieces"])
    substeps = int(begin[0].get("substeps", "1"))
    if pieces != substeps or begin[0]["input"] != "none":
        raise ValueError(f"expected no-gas fixed-duration refinement: {path}")
    momentum = [fields(line) for line in lines if line.startswith("Q82_MOMENTUM ")]
    product = [fields(line) for line in lines if line.startswith("Q82_PRODUCT piece=")]
    allocation = [fields(line) for line in lines if line.startswith("Q82_REST_ALLOC ")]
    ledger = [fields(line) for line in lines if line.startswith("Q82_PRODUCT_LEDGER ")]
    if momentum[-1]["piece"] != str(pieces) or product[-1]["piece"] != str(pieces):
        raise ValueError(f"missing final piece: {path}")
    m = momentum[-1]
    p = product[-1]
    a = allocation[0] if allocation else {}
    energy = "unknown"
    if ledger:
        row = ledger[0]
        energy_change = float(m["kinetic"]) + float(m["stored"]) - float(momentum[0]["stored"])
        dissipation = float(row["cumulativeDissipation"])
        input_work = float(row["cumulativeInput"])
        residual = energy_change + dissipation - input_work
        line_sum = abs(energy_change) + abs(dissipation) + abs(input_work)
        energy = (f" cumulativeInput={row['cumulativeInput']} cumulativeDissipation={row['cumulativeDissipation']} "
                  f"cumulativeLocalEvent={row['cumulativeLocalEvent']} ledgerResidual={residual} "
                  f"ledgerLineSum={line_sum} ledgerRatio={abs(residual) / line_sum}")
    print(f"substeps={substeps} finalAngular={m['angular']} finalKinetic={m['kinetic']} "
          f"finalStored={m['stored']} finalFillMin={p.get('minFill', 'none')} "
          f"finalFillMax={p.get('maxFill', 'none')} firstRestFillMax={a.get('maxFill', 'none')} "
          f"lastEventWork={p['localEvent']}{energy} source={path.name}")


if __name__ == "__main__":
    for argument in sys.argv[1:]:
        report(Path(argument))
