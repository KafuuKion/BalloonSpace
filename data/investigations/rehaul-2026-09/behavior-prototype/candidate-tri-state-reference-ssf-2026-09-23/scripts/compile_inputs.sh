#!/bin/bash
# Compile the synthetic and new SVGs with this worktree's balloonc (no override files: --overrides points at an empty
# directory), and the rabbit-cookie neck-length sweep (only neckWidth/neckLength overrides, one directory per length).
# Outputs: inputs/compiled/<name>.balloonmesh, inputs/compiled/necksweep/L<mm>/rabbit-cookie.balloonmesh,
# balloonc stdout/stderr logs next to them. Legacy preview PNGs go to a scratch directory (not evidence).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
BASE="$(dirname "$HERE")"
WT="$(cd "$BASE/../../../../.." && pwd)"
BC="$WT/.build/release/balloonc"
OUT="$BASE/inputs/compiled"
EMPTY="$BASE/inputs/no-overrides"
SCR="${TMPDIR:-/tmp}/ssf-preview-$$"
mkdir -p "$OUT" "$EMPTY" "$SCR"
cd "$WT"
[ -x "$BC" ] || swift build -c release --product balloonc
NAMES=$(ls "$BASE/inputs/svg" | sed -n 's/-ice-front\.svg$//p')
for n in $NAMES; do
  "$BC" "$n" --assets "$BASE/inputs/svg" --overrides "$EMPTY" --out "$OUT" --preview "$SCR" --report "$OUT/$n.report.md" \
    > /dev/null 2> "$OUT/$n.stderr.txt"
  echo "$n exit=$?"
done
for d in "$BASE"/inputs/necksweep-overrides/L*; do
  L=$(basename "$d")
  mkdir -p "$OUT/necksweep/$L"
  "$BC" rabbit-cookie --assets "$WT/balloon-assets" --overrides "$d" --out "$OUT/necksweep/$L" --preview "$SCR" \
    --report "$OUT/necksweep/$L/report.md" > /dev/null 2> "$OUT/necksweep/$L/stderr.txt"
  echo "necksweep $L exit=$?"
done
rm -rf "$SCR"
