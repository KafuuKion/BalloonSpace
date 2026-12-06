#!/bin/bash
# build-rebased.sh : build and freeze each rebased commit (r1..r4), then return to the branch
P3=$TMPDIR/balloonspace-claude/perf3
W=~/Documents/Dev/BalloonSpace/data/worktrees/perf3
cd $W
for pair in r1:ef726d50 r2:2770b2ec r3:cb65b950 r4:43af0c94; do
  l=${pair%%:*}; c=${pair##*:}
  git switch -q --detach $c || exit 1
  bash $P3/tools/buildfreeze.sh $l 2>&1 | tail -2
done
git switch -q claude/2d-perf3
git log --oneline -1; git status --short
