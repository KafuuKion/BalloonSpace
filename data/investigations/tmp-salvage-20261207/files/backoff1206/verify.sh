#!/bin/bash
# verify.sh: windowSweepCarryOnBackoff default on (2026-12-06). New default probe == p-58dccac4-edge with wsweepbo=1
# (many3/10/20, heart, reqj cycle heart/donut/RC, wsweep flick+edge for donut/treble); feel; window-related suites.
S=$TMPDIR/balloonspace-claude; W=$S/backoff1206; R=~/Documents/Dev/BalloonSpace
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
cd $R
SDKROOT=$SDK swift build -c release --product sidepress-probe --scratch-path $S/mainprobe > $W/probe-build.log 2>&1 || { echo "PROBE BUILD FAILED"; tail -20 $W/probe-build.log; exit 1; }
cp $S/mainprobe/release/sidepress-probe $W/new-probe
OLD=$S/mainprobe-frozen/p-58dccac4-edge; NEW=$W/new-probe; K="wsweepbo=1"
filt() { grep -v "ms\b\|us\b\| ms \|time\|elapsed\|cost\|physics CPU\|^knobs" | sed -E "s/ in [0-9.]+ s;/ in X s;/"; }
vh() { grep -o "vertices [0-9a-f]*" "$1" | head -1 | cut -d' ' -f2; }
for m in many3 many10 many20; do
  ( env BS_HASH=1 BS_KNOBS="$K" $OLD $R $W/o-$m 0.6 0.4 3 0 $m 2>&1 | filt > $W/o-$m.out ) &
  ( env BS_HASH=1 $NEW $R $W/n-$m 0.6 0.4 3 0 $m 2>&1 | filt > $W/n-$m.out ) &
done
( env BS_KNOBS="$K" $OLD $R $W/o-heart 0.6 0.4 3 0.42 heart 2>&1 | filt > $W/o-heart.out ) &
( $NEW $R $W/n-heart 0.6 0.4 3 0.42 heart 2>&1 | filt > $W/n-heart.out ) &
for f in heart donut rabbit-cookie; do
  ( env BS_KNOBS="$K" BS_REQJ_FAMILIES=$f BS_REQJ_SCEN=cycle $OLD $R $W/o-reqj-$f 0.6 0.4 3 0 reqj 2>&1 | filt > $W/o-reqj-$f.out ) &
  ( env BS_REQJ_FAMILIES=$f BS_REQJ_SCEN=cycle $NEW $R $W/n-reqj-$f 0.6 0.4 3 0 reqj 2>&1 | filt > $W/n-reqj-$f.out ) &
done
( env BS_KNOBS="$K" BS_WS_FAMILIES=donut,treble,round BS_WS_MOTION=flick,edge BS_WS_TRAVEL=0.4,0.9 $OLD $R $W/o-ws 0.6 0.4 3 0 wsweep 2>&1 | filt > $W/o-ws.out ) &
( env BS_WS_FAMILIES=donut,treble,round BS_WS_MOTION=flick,edge BS_WS_TRAVEL=0.4,0.9 $NEW $R $W/n-ws 0.6 0.4 3 0 wsweep 2>&1 | filt > $W/n-ws.out ) &
wait
for m in many3 many10 many20; do o=$(vh $W/o-$m.out); n=$(vh $W/n-$m.out); [ -n "$o" ] && [ "$o" = "$n" ] && st=SAME || st=DIFF; echo "$m old+knob $o new-default $n $st"; done
for c in heart reqj-heart reqj-donut reqj-rabbit-cookie; do
  ho=$(cd $W/o-$c && find . -type f | sort | xargs md5 -r | md5); hn=$(cd $W/n-$c && find . -type f | sort | xargs md5 -r | md5)
  cmp -s $W/o-$c.out $W/n-$c.out && so=same || so=DIFF
  [ "$ho" = "$hn" ] && st=SAME || st=DIFF
  echo "$c old+knob ${ho:0:12} new-default ${hn:0:12} files $st stdout $so"
done
cmp -s $W/o-ws.out $W/n-ws.out && echo "wsweep csv same" || echo "wsweep csv DIFF"
PROBE=$NEW bash $S/emptynotch/bin/feelknobs.sh "" > $W/feel.txt 2>&1; echo "feel:"; tail -2 $W/feel.txt
BALLOON_SWIFTPM_SCRATCH_PATH=$S/testbase BALLOON_TEST_JOBS=3 SDKROOT=$SDK scripts/dev/run_release_tests.sh --filter 'WorldTests|CollapseResistanceTests|SqueezeReleaseThresholdTests|Retreat|NozzleSqueezeTests|NeckRootStretchTests|prodWindow|windowPress' > $W/tests.log 2>&1; echo "tests exit $?"
grep -E 'Test run with|failed after|recorded .*known issue|Suite .* failed' $W/tests.log | grep -v started | tail -30 | cut -c1-220
echo VERIFYDONE
