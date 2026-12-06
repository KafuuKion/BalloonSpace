#!/bin/bash
# buildprobe.sh <out>: release sidepress-probe from the waterfix worktree into waterfix/build, copy to <out>
W=$TMPDIR/balloonspace-claude/waterfix
cd ~/Documents/Dev/BalloonSpace/data/worktrees/waterfix || exit 1
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --scratch-path $W/build -j 3 2>&1 | grep -E "error|Build complete|Linking" | tail -8
cp $W/build/release/sidepress-probe "$1" && shasum -a 256 "$1"
