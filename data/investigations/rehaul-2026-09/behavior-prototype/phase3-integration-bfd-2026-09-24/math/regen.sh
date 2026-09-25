#!/bin/bash
# Regenerates every red-control diff of this integration against the working-tree sources and rewrites red-registry.tsv:
# tools/make-table.py lists the versions (the ACD integration's regenerated diffs for R1-R110, RF, RA, RC, RD, RX, plus the
# boundary drag branch's R23, R59, R73, R94, R110; the branch's R111-R159 as RB1-RB49), tools/regen.py (copied from
# phase3-integration-acd-2026-09-24/math/tools) applies each version with fuzz 0 and keeps it when its removed and added
# lines are unchanged, otherwise anchors each change group on its removed lines alone; RB6 (difflib aligned the source diff
# differently from diff -u) and RY1-RY12 are written from
# tools/manual/RY*.py. regen-status.log lists the outcome per control.
set -euo pipefail
MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
# REGEN_OUT overrides the scratch directory (default unchanged); two regenerations must not share it.
OUT="${REGEN_OUT:-${TMPDIR:-/tmp}/balloon-v2-integ-bfd/regen}"
rm -rf "$OUT" && mkdir -p "$OUT"
python3 "$MATH/tools/make-table.py" "$PROTOTYPE" "$MATH/tools/regen-table.txt"
python3 "$MATH/tools/regen.py" "$PROTOTYPE" "$MATH/tools/regen-table.txt" "$OUT" > "$MATH/regen-status.log"
for name in RB6 RY1 RY2 RY3 RY4 RY5 RY6 RY7 RY8 RY9 RY10 RY11 RY12; do
  python3 "$MATH/tools/mkdiff.py" "$PROTOTYPE" "$OUT/red-$name.diff" "$MATH/tools/manual/$name.py"
done
rm -f "$MATH"/red-*.diff
cp "$OUT"/red-*.diff "$MATH/"
python3 "$MATH/tools/registry.py" "$PROTOTYPE" "$MATH/regen-status.log" "$MATH/red-registry.tsv"
echo "$(ls "$MATH"/red-*.diff | wc -l | tr -d ' ') diffs; $(cut -d'|' -f4 "$MATH/regen-status.log" | sort | uniq -c | tr '\n' ' ')"
