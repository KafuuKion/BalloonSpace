#!/bin/bash
# merge U (thread U options off): probe identity vs p-ebd55070, feel, edge matrix with rext, retreat suites.
S=$TMPDIR/balloonspace-claude; W=$S/merge-u; R=~/Documents/Dev/BalloonSpace
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
cd $R
SDKROOT=$SDK swift build -c release --product sidepress-probe --scratch-path $S/mainprobe > $W/probe-build.log 2>&1 || { echo "PROBE BUILD FAILED"; tail -20 $W/probe-build.log; exit 1; }
H=$(git rev-parse --short=8 HEAD); cp $S/mainprobe/release/sidepress-probe $S/mainprobe-frozen/p-$H; NEW=$S/mainprobe-frozen/p-$H
bash $S/perf20b/tools/ident-g.sh mergeU $S/mainprobe-frozen/p-ebd55070 $NEW > $W/ident.txt 2>&1; tail -10 $W/ident.txt
PROBE=$NEW bash $S/emptynotch/bin/feelknobs.sh "" > $W/feel.txt 2>&1; echo "feel:"; tail -1 $W/feel.txt
PROBE=$NEW bash $S/emptynotch/bin/feelknobs.sh "rext=1" > $W/feel-on.txt 2>&1; echo "feel rext:"; tail -1 $W/feel-on.txt
for v in off on; do K=""; [ $v = on ] && K="rext=1"
  ( env BS_KNOBS="$K" BS_WS_MOTION=edge BS_WS_DIR=1 BS_WS_X=2.05 BS_WS_TRAVEL=0.1 BS_WS_HEIGHT=full $NEW $R $W/edge-$v 0.6 0.4 3 0 wsweep > $W/edge-$v.csv 2>&1 ) &
  ( env BS_KNOBS="$K" BS_WS_FAMILIES=bunny BS_WS_MOTION=cover BS_WS_DIR=1 BS_WS_HEIGHT=full BS_WS_GRAVITY=1 BS_WS_TRAVEL=0.4 BS_OUTLINES=$W/ol-$v $NEW $R $W/cover-$v 0.6 0.4 3 0 wsweep > $W/cover-$v.csv 2>&1 ) &
done; wait
echo EDGE-DONE
BALLOON_SWIFTPM_SCRATCH_PATH=$S/testbase BALLOON_TEST_JOBS=3 SDKROOT=$SDK scripts/dev/run_release_tests.sh --filter 'RetreatReturnTests|Retreat|SqueezeReleaseThresholdTests' > $W/tests.log 2>&1; echo "tests exit $?"
grep -E 'Test run with|failed after|recorded .*known issue' $W/tests.log | tail -12 | cut -c1-220
echo VERIFYDONE
