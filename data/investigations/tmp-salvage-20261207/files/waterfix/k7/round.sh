#!/usr/bin/env bash
# round.sh: pure-water deflate test with the bound (instrumented) and with K7_NOBOUND
W=$TMPDIR/balloonspace-claude/waterfix
$W/scripts/run_filter.sh k7-pw-bound 'WaterPuffReproTests/pureWaterFullDeflateEmptiesWithoutRefusal' tests2
K7_NOBOUND=1 $W/scripts/run_filter.sh k7-pw-nobound 'WaterPuffReproTests/pureWaterFullDeflateEmptiesWithoutRefusal' tests2
echo done > $W/k7/round.done
