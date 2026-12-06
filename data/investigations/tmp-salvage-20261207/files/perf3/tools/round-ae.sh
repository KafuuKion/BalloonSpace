#!/bin/bash
# round-ae.sh: on ae66b163. base test build + base suites + base probe h1 (+ identity vs wgx-frozen), then the A (cross-check) build
# and the A suites with BS_P3_XCHECK=1.
P3=$TMPDIR/balloonspace-claude/perf3
X="WetOutlineValidatorTests|GasNetworkTests|GasRegistryTests|OwnedRestoreBirthCapTests|FoldThroughTests"
bash $P3/tools/tbuild2.sh base > $P3/tbuild2-base-ae.summary 2>&1; echo "== base build"; cat $P3/tbuild2-base-ae.summary
( bash $P3/tools/tsuites.sh base h1six; SUITES=$X bash $P3/tools/tsuites.sh base h1extra ) > $P3/h1-suites.summary 2>&1 &
S=$!
bash $P3/tools/buildfreeze.sh h1 > $P3/h1-build.log 2>&1; echo "== h1 probe"; tail -3 $P3/h1-build.log
( bash $P3/tools/ident-g.sh h1 $TMPDIR/balloonspace-claude/wgx-frozen/sidepress-probe $P3/frozen/h1/sidepress-probe > $P3/ident-h1.txt 2>&1 ) &
I=$!
bash $P3/tools/tbuild2.sh A > $P3/tbuild2-A-ae.summary 2>&1; echo "== A build"; cat $P3/tbuild2-A-ae.summary
wait $S; echo "== base suites"; cat $P3/h1-suites.summary
bash $P3/tools/tsuites.sh new xA-six BS_P3_XCHECK=1
SUITES=$X bash $P3/tools/tsuites.sh new xA-extra BS_P3_XCHECK=1
wait $I; echo "== ident h1 vs wgx-frozen"; tail -14 $P3/ident-h1.txt
