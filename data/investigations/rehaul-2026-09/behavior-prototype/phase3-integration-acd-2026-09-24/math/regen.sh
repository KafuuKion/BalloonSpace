#!/bin/bash
# Regenerates every red-control diff of this integration against the working-tree sources and rewrites red-registry.tsv:
# tools/regen.py applies each origin diff (P3-B, P3-A, P3-C1, P3-D1 versions) with fuzz 0 and keeps it when its removed and
# added lines are unchanged, otherwise anchors each change group on its removed lines alone; RA16 and RC24 are re-anchored
# by hand (tools/manual/RA16.py, RC24.py) and RX1-RX17 are written from tools/manual/RX*.py. regen-status.log lists the
# outcome per control.
set -euo pipefail
MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
OUT="${TMPDIR:-/tmp}/balloon-v2-integ-acd/regen"
rm -rf "$OUT" && mkdir -p "$OUT"
python3 "$MATH/tools/regen.py" "$PROTOTYPE" "$MATH/tools/regen-table.txt" "$OUT" > "$MATH/regen-status.log"
for name in RA16 RC24 RX1 RX2 RX3 RX4 RX5 RX6 RX7 RX8 RX9 RX10 RX11 RX12 RX13 RX14 RX15 RX16 RX17; do
  python3 "$MATH/tools/mkdiff.py" "$PROTOTYPE" World.swift "$OUT/red-$name.diff" "$MATH/tools/manual/$name.py"
done
cp "$OUT"/red-*.diff "$MATH/"
python3 "$MATH/tools/registry.py" "$PROTOTYPE" "$MATH/regen-status.log" "$MATH/red-registry.tsv"
echo "$(ls "$MATH"/red-*.diff | wc -l | tr -d ' ') diffs; $(cut -d'|' -f4 "$MATH/regen-status.log" | sort | uniq -c | tr '\n' ' ')"
