#!/bin/bash
# timing-chain2.sh : each merged commit vs its predecessor on the old frozen chain (c1..c4), interleaved pairs
P3=$TMPDIR/balloonspace-claude/perf3
run() { echo "### $1 ($(date +%H:%M), load $(sysctl -n vm.loadavg))"; bash $P3/tools/timing.sh "$@" | grep -v "^pair"; }
run step-c2 $P3/frozen/c1/sidepress-probe $P3/frozen/c2/sidepress-probe 6
run step-c3 $P3/frozen/c2/sidepress-probe $P3/frozen/c3/sidepress-probe 6
run step-c4 $P3/frozen/c3/sidepress-probe $P3/frozen/c4/sidepress-probe 8
echo "### end $(date +%H:%M), load $(sysctl -n vm.loadavg)"
