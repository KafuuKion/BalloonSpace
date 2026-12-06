#!/bin/bash
# timing-chain.sh : final before/after on the new base (d-frozen vs r4), then each commit vs its predecessor on the old base
P3=$TMPDIR/balloonspace-claude/perf3; F=$TMPDIR/balloonspace-claude/f-frozen/release/sidepress-probe; D=$TMPDIR/balloonspace-claude/d-frozen/sidepress-probe
run() { echo "### $1 ($(date +%H:%M), load $(sysctl -n vm.loadavg))"; bash $P3/tools/timing.sh "$@" | grep -v "^pair"; }
run final-d-r4 $D $P3/frozen/r4/sidepress-probe 8
run step-c1 $F $P3/frozen/c1/sidepress-probe 6
run step-c2 $P3/frozen/c1/sidepress-probe $P3/frozen/c2/sidepress-probe 6
run step-c3 $P3/frozen/c2/sidepress-probe $P3/frozen/c3/sidepress-probe 6
run step-c4 $P3/frozen/c3/sidepress-probe $P3/frozen/c4/sidepress-probe 8
echo "### end $(date +%H:%M), load $(sysctl -n vm.loadavg)"
