#!/bin/bash
# The limit matrix of one fraction: every single-chamber shape (round notes bunny heart treble rabbit-cookie) in tomax,
# tomax10 and cycle, on the nb arm with the base policy (bitwise the base solver, census on) and with the cap-32 prototype
# (NB_POLICY=extend NB_CAP=32), one process at a time.
# Usage: run-set.sh <label> [assets dir]   -> $TMPDIR/ssf-q67-dyn/results/<label>-{base,extend32}/
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
LABEL="$1"; ASSETS="${2:-$HERE/../assets}"
for s in round notes bunny heart treble rabbit-cookie; do
  for m in tomax tomax10 cycle; do
    env -u NB_POLICY -u NB_CAP bash "$HERE/run.sh" nb "$LABEL-base" "$s" "$m" "$ASSETS"
    NB_POLICY=extend NB_CAP=32 bash "$HERE/run.sh" nb "$LABEL-extend32" "$s" "$m" "$ASSETS"
  done
done
