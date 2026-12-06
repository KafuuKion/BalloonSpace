#!/bin/bash
# final-dry.sh: build the final probe (bound + exact jet request) and rerun ident against the dea3b802 probe
W=$TMPDIR/balloonspace-claude/waterfix
cd ~/Documents/Dev/BalloonSpace/data/worktrees/waterfix
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --scratch-path $W/build -j 3 > $W/k7/final-build.log 2>&1 || { echo BUILDFAIL > $W/k7/final-dry.done; exit 1; }
cp $W/build/release/sidepress-probe $W/k7/final-probe
bash $TMPDIR/balloonspace-claude/perf20b/tools/ident-g.sh k7final $W/k7/base-probe $W/k7/final-probe > $W/k7/final-ident.txt 2>&1
echo done > $W/k7/final-dry.done
