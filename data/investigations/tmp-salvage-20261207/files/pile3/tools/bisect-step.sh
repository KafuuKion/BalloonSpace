#!/bin/bash
# bisect-step.sh <sha>: detached checkout of <sha> in the pile3 worktree, build the probe into
# bisect-build, freeze it as frozen/p-<sha>, run the 10-ball pile (layouts 0-5, 60 s), print summary.
# The worktree is left detached; the caller returns it to claude/2d-pile3.
S=$1; P=$TMPDIR/balloonspace-claude/pile3; W=~/Documents/Dev/BalloonSpace/data/worktrees/pile3
cd $W || exit 1
git checkout -q --detach $S || exit 1
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe \
  --scratch-path $P/bisect-build -j 3 > $P/build-$S.log 2>&1 || { echo "BUILD FAIL $S"; tail -5 $P/build-$S.log; exit 1; }
cp $P/bisect-build/release/sidepress-probe $P/frozen/p-$S
if [ "${NORUN:-0}" = 1 ]; then echo "built $S"; exit 0; fi
SETTLE=60 bash $P/tools/pileab.sh $P/frozen/p-$S $P/r/b-$S "0 1 2 3 4 5" "$S=-" | tail -1
