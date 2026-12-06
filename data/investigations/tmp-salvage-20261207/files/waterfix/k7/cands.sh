#!/usr/bin/env bash
# cands.sh: log every conflict-local-curve candidate (no bound) in the press dumps and the pure-water deflate
W=$TMPDIR/balloonspace-claude/waterfix
O=$TMPDIR/balloonspace-claude/waterfix/outlines/k7-cands; rm -rf $O; mkdir -p $O
K7_NOBOUND=1 WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k7-cands-press 'WaterfixDiagnosticTests/dumpPressRoute' tests2
rm -f $O/*.bsol
K7_NOBOUND=1 $W/scripts/run_filter.sh k7-cands-pw 'WaterPuffReproTests/pureWaterFullDeflateEmptiesWithoutRefusal' tests2
echo done > $W/k7/cands.done
