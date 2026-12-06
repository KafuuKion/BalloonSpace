#!/bin/bash
# usage: buildfreeze.sh <label>   builds the perf3 worktree probe (release) and freezes it into frozen/<label>
set -e
P3=$TMPDIR/balloonspace-claude/perf3
W=~/Documents/Dev/BalloonSpace/data/worktrees/perf3
cd $W
start=$(date +%s)
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --scratch-path $P3/build -j 3 2>&1 | grep -E "error|warning: unre|Compiling|Build complete|Linking" | grep -v "^.*Compiling.*Swift Module" | tail -15
mkdir -p $P3/frozen/$1
cp $P3/build/release/sidepress-probe $P3/frozen/$1/sidepress-probe
echo "built $1 in $(( $(date +%s) - start )) s; HEAD $(git rev-parse --short HEAD); diff $(git diff --stat | tail -1)"
shasum -a 256 $P3/frozen/$1/sidepress-probe
