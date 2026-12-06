#!/bin/bash
# verify.sh: the 2026-12-06 default flips (ssf 3 + patch, crushhold 2, lss, vxt) on the main checkout.
# 1. probe build; 2. new default probe == old probe (p-3949e2a4) with the same options as knobs (many3/10/20, heart);
# 3. feel; 4. BalloonCoreTests in full (product default change across resting bodies).
S=$TMPDIR/balloonspace-claude; W=$S/defaults1206; R=~/Documents/Dev/BalloonSpace
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
cd $R
SDKROOT=$SDK swift build -c release --product sidepress-probe --scratch-path $S/mainprobe > $W/probe-build.log 2>&1 || { echo "PROBE BUILD FAILED"; tail -20 $W/probe-build.log; exit 1; }
cp $S/mainprobe/release/sidepress-probe $W/new-probe
OLD=$S/mainprobe-frozen/p-3949e2a4; NEW=$W/new-probe; K="ssf=3,ssfp=1,crushhold=2,lss=1,vxt=1"
filt() { grep -v "ms\b\|us\b\| ms \|time\|elapsed\|cost\|physics CPU\|^knobs" | sed -E "s/ in [0-9.]+ s;/ in X s;/"; }
vh() { grep -o "vertices [0-9a-f]*" "$1" | head -1 | cut -d' ' -f2; }
for m in many3 many10 many20; do
  ( env BS_HASH=1 BS_KNOBS="$K" $OLD $R $W/o-$m 0.6 0.4 3 0 $m 2>&1 | filt > $W/o-$m.out ) &
  ( env BS_HASH=1 $NEW $R $W/n-$m 0.6 0.4 3 0 $m 2>&1 | filt > $W/n-$m.out ) &
done
( env BS_KNOBS="$K" $OLD $R $W/o-heart 0.6 0.4 3 0.42 heart 2>&1 | filt > $W/o-heart.out ) &
( $NEW $R $W/n-heart 0.6 0.4 3 0.42 heart 2>&1 | filt > $W/n-heart.out ) &
wait
for m in many3 many10 many20; do o=$(vh $W/o-$m.out); n=$(vh $W/n-$m.out); [ -n "$o" ] && [ "$o" = "$n" ] && st=SAME || st=DIFF; echo "$m old+knobs $o new-default $n $st"; done
ho=$(cd $W/o-heart && find . -type f | sort | xargs md5 -r | md5); hn=$(cd $W/n-heart && find . -type f | sort | xargs md5 -r | md5)
cmp -s $W/o-heart.out $W/n-heart.out && so=same || so=DIFF
echo "heart old+knobs ${ho:0:12} new-default ${hn:0:12} stdout $so"
PROBE=$NEW bash $S/emptynotch/bin/feelknobs.sh "" > $W/feel.txt 2>&1; echo "feel:"; tail -4 $W/feel.txt
BALLOON_SWIFTPM_SCRATCH_PATH=$S/testbase BALLOON_TEST_JOBS=3 SDKROOT=$SDK scripts/dev/run_release_tests.sh --filter 'BalloonCoreTests' > $W/core-tests.log 2>&1; echo "core tests exit $?"
grep -E 'Test run with|failed after|recorded .*known issue|Suite .* failed' $W/core-tests.log | grep -v started | tail -30 | cut -c1-220
echo VERIFYDONE
