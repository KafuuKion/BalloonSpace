#!/bin/bash
# usage: run.sh <probe> <tag> <knobs>
P=$1; TAG=$2; KN=$3; R=$TMPDIR/balloonspace-claude/rcjump; REPO=~/Documents/Dev/BalloonSpace/data/worktrees/rcjump
run() { fam=$1; tr=$2; g=$3; name=$4
  env BS_KNOBS="$KN" BS_WS_TRACE=1 BS_WS_FAMILIES=$fam BS_WS_MOTION=edge BS_WS_DIR=1 BS_WS_X=2.05 BS_WS_TRAVEL=$tr BS_WS_HEIGHT=full BS_WS_GRAVITY=$g $EXTRA \
    $P $REPO $R/trace/o-$TAG-$name 0.6 0.4 3 0 wsweep > $R/trace/$TAG-$name.txt 2> $R/trace/$TAG-$name.err; rm -rf $R/trace/o-$TAG-$name; }
run round 0.05,0.1 1 round &
run heart 0.1 1 heart &
run treble 0.02,0.05 0 treble &
run notes 0.05,0.1 0,1 notes &
wait
