#!/bin/bash
# round-c.sh: committed state (C) on ae66b163: test build + wet hashes + equivalence test, probe h2, suites, ident-g/drag h1 vs h2
P3=$TMPDIR/balloonspace-claude/perf3
X="WetOutlineValidatorTests|GasNetworkTests|GasRegistryTests|OwnedRestoreBirthCapTests|FoldThroughTests"
bash $P3/tools/buildfreeze.sh h2 > $P3/h2-build.log 2>&1 &
B=$!
bash $P3/tools/tbuild2.sh C > $P3/tbuild2-C.summary 2>&1; echo "== C build"; grep -E "rc=|\[p3wet\]|\[wet-topology\]|Test run with|error:" $P3/tbuild2-C.summary | cut -c1-200
wait $B; echo "== h2 probe"; tail -2 $P3/h2-build.log
( bash $P3/tools/ident-g.sh h2 $P3/frozen/h1/sidepress-probe $P3/frozen/h2/sidepress-probe > $P3/ident-h2.txt 2>&1
  bash $P3/tools/ident-drag.sh h2 $P3/frozen/h1/sidepress-probe $P3/frozen/h2/sidepress-probe > $P3/ident-drag-h2.txt 2>&1 ) &
I=$!
bash $P3/tools/tsuites.sh new C-six
SUITES=$X bash $P3/tools/tsuites.sh new C-extra
wait $I; echo "== ident-g h1 vs h2"; tail -3 $P3/ident-h2.txt; echo "== drag"; tail -4 $P3/ident-drag-h2.txt
