#!/bin/bash
# One limit run: run.sh <arm> <label> <shape> <mode> [assets dir]   (NB_POLICY / NB_CAP passed through; census always on
# for the nb arm). Output: $TMPDIR/ssf-q67-dyn/results/<label>/<shape>-<mode>.{ndjson,census.ndjson,log}.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
P="$(cd "$HERE/../.." && pwd)"
ARM="$1"; LABEL="$2"; SHAPE="$3"; MODE="$4"; ASSETS="${5:-$HERE/../assets}"
B="${TMPDIR:-/tmp}/ssf-q67-dyn/$ARM"
OUT="${TMPDIR:-/tmp}/ssf-q67-dyn/results/$LABEL"; mkdir -p "$OUT"
export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
if [ "$ARM" = nb ]; then export NB_CENSUS="$OUT/$SHAPE-$MODE.census.ndjson"; rm -f "$NB_CENSUS"; fi
"$B/limit" --shape "$SHAPE" --mode "$MODE" --assets "$ASSETS" --mass-dir "$P/world-contact-phase2-2026-09-23/mass" \
  --output "$OUT/$SHAPE-$MODE.ndjson" > "$OUT/$SHAPE-$MODE.log"
echo "$LABEL $SHAPE $MODE $(tail -1 "$OUT/$SHAPE-$MODE.log")"
