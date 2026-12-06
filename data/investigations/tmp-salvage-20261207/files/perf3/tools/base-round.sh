#!/bin/bash
# base-round.sh: dcec7678 base probe (frozen/h0) + base six suites + extra wet suites on tbuild-base
P3=$TMPDIR/balloonspace-claude/perf3
bash $P3/tools/buildfreeze.sh h0 > $P3/h0-build.log 2>&1 &
bash $P3/tools/tsuites.sh base h0six
SUITES="WetOutlineValidatorTests|GasNetworkTests|GasRegistryTests|OwnedRestoreBirthCapTests|FoldThroughTests" bash $P3/tools/tsuites.sh base h0extra
wait
cat $P3/h0-build.log
