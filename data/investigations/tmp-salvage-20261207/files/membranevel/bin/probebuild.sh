#!/bin/bash
# probebuild.sh <frozen-name>: release sidepress-probe from the membranevel worktree, frozen copy to frozen/<name>
M=$TMPDIR/balloonspace-claude/membranevel
cd ~/Documents/Dev/BalloonSpace/data/worktrees/membranevel
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
swift build -c release --product sidepress-probe --scratch-path $M/probebuild > $M/logs/probebuild-$1.log 2>&1 || { echo "build failed"; tail -30 $M/logs/probebuild-$1.log; exit 1; }
cp $M/probebuild/release/sidepress-probe $M/frozen/$1 && echo "frozen $M/frozen/$1"
