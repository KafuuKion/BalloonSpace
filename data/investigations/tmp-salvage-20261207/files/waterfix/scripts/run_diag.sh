#!/usr/bin/env bash
# Usage: run_diag.sh <label>  -> outlines in $TMPDIR/balloonspace-claude/waterfix/outlines/<label>
set -uo pipefail
label="$1"
WT=~/Documents/Dev/BalloonSpace/data/worktrees/waterfix
OUT=$TMPDIR/balloonspace-claude/waterfix
cd "$WT"
export WATERFIX_OUTLINES=$OUT/outlines/$label
swift test -c release --scratch-path $OUT/tests --skip-build --no-parallel --filter WaterfixDiagnosticTests > "$OUT/logs/diag-$label.log" 2>&1
echo "exit=$?" >> "$OUT/logs/diag-$label.log"
