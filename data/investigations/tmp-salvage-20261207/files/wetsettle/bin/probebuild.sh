#!/usr/bin/env bash
cd ~/Documents/Dev/BalloonSpace/data/worktrees/wetsettle
W=$TMPDIR/balloonspace-claude/wetsettle
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --scratch-path $W/build -j 3 > $W/logs/probebuild.log 2>&1
echo "exit=$?" >> $W/logs/probebuild.log
mkdir -p $W/frozen && cp $W/build/release/sidepress-probe $W/frozen/ssf1-probe && echo FROZEN >> $W/logs/probebuild.log
