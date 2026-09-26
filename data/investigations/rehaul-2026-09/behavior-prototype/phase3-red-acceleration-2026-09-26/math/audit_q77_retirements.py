#!/usr/bin/env python3
"""Verify Q77 water-content retirement marks and archive the five-row review list."""

import csv
from pathlib import Path

from red_runner import PROTOTYPE, Q77_RETIRED_MARKER, registry_rows


EXPECTED = {"RD26", "RD27", "RD28", "RD29", "RD37"}


def main() -> None:
    registry = PROTOTYPE / "phase3-integration-bfd-2026-09-24/math"
    rows = registry_rows(registry)
    by_id = {row["新编号"]: row for row in rows}
    assert len(by_id) == len(rows), "duplicate control IDs"
    retired = {row["新编号"] for row in rows if row["状态"] == "retired"}
    assert retired == EXPECTED, f"unexpected retired controls: {sorted(retired)}"
    assert by_id["RD30"]["状态"] == "active" and by_id["RD30"]["预定变红的门"] == "GS7 GS14"
    audit = []
    for name in sorted(retired, key=lambda value: int(value[2:])):
        row = by_id[name]
        assert row["预定变红的门"] == "GS14" and Q77_RETIRED_MARKER in row["diff重生"]
        assert (registry / f"red-{name}.diff").exists(), f"historical diff missing for {name}"
        audit.append({"编号": name, "原编号": row["原编号"], "故障": row["故障"],
                      "预定门": row["预定变红的门"], "状态": row["状态"],
                      "退役原因": row["diff重生"].split(Q77_RETIRED_MARKER, 1)[1]})
    path = Path(__file__).resolve().parent.parent / "data/q77-retired-controls.tsv"
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(audit[0]), delimiter="\t", lineterminator="\n")
        writer.writeheader()
        writer.writerows(audit)
    print(f"total={len(rows)} active={len(rows) - len(retired)} retired={len(retired)} ids={' '.join(row['编号'] for row in audit)} RD30=active")
    print(f"review_list={path.relative_to(PROTOTYPE)}")


if __name__ == "__main__":
    main()
