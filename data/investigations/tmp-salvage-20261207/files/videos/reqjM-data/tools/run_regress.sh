#!/bin/bash
# usage: run_regress.sh <probe> <outdir>   (BS_KNOBS passes through)
probe=$1; outdir=$2
repo=~/Documents/Dev/BalloonSpace/.claude/worktrees/agent-a7301ab048f09a218
mkdir -p "$outdir"
"$probe" "$repo" "$outdir/heart085" 0.85 0.4 3 0.42 heart > "$outdir/heart085.txt" 2>&1 &
"$probe" "$repo" "$outdir/heart060" 0.6 0.4 3 0.42 heart > "$outdir/heart060.txt" 2>&1 &
"$probe" "$repo" "$outdir/donut075" 0.75 0.4 3 0.42 gdonut-press > "$outdir/donut075.txt" 2>&1 &
"$probe" "$repo" "$outdir/donut060" 0.6 0.4 3 0.42 gdonut-press > "$outdir/donut060.txt" 2>&1 &
wait
"$probe" "$repo" "$outdir/feel" 0.6 0.4 3 0 feel > "$outdir/feel.txt" 2>&1
for f in heart085 heart060 donut075 donut060; do echo "== $f"; grep -E "big|> 10 pt|seam jag|peak same-layer|physics step" "$outdir/$f.txt"; done
echo "== feel"; grep -E "landing:|drop:" "$outdir/feel.txt"
