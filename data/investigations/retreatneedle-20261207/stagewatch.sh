#!/bin/bash
# stagewatch.sh <frames f0-f1> <vertices a/b/c> <out file> [extra env...]: replays Treble, cover, right, no gravity, D 0.4,
# slow leave (BS_RP_LEAVE=0.003) with the per-frame trace and a per-vertex solver-stage dump; the drawn outline goes to
# $O/ol for scripts/dev/visible-spike. Add BS_RP_NOPROJ=1 to draw without the display projection out of windows.
# P: a sidepress-probe built from 1fdba67c's successor (BS_RP_STAGES vertex watch and BS_RP_NOPROJ in RetreatPop.swift).
set -e
REPO=$(cd "$(dirname "$0")/../../.." && pwd)
P=${P:-$TMPDIR/balloonspace-claude/main/frozen/p-stagewatch}
O=${O:-$TMPDIR/balloonspace-claude/main/rp/sw}
mkdir -p $O
FR=$1; V=$2; OUT=$3; shift 3
env BS_KNOBS="" BS_RP_TRACE=1 "$@" BS_RP_FAMILIES=treble BS_RP_MOTION=cover BS_RP_DIR=1 BS_RP_GRAVITY=0 BS_RP_D_cover=0.4 \
  BS_RP_LEAVE=0.003 BS_RP_STAGES="$FR:$V" BS_OUTLINES=$O/ol "$P" "$REPO" $O/x 0.6 0.4 3 0 rpop > "$OUT" 2> $O/err.txt
echo "stage lines: $(grep -c '^stage' "$OUT" || true)"; grep '^C,' "$OUT" | tail -1
