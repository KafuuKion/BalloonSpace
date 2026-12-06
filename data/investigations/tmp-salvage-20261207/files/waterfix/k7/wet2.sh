#!/usr/bin/env bash
# wet2.sh: translated-curve fallback: pure-water deflate, press dumps + spike scan, water and extra suites
W=$TMPDIR/balloonspace-claude/waterfix
P=$W/k7/wet2.progress; rm -f $P
$W/scripts/run_filter.sh k7b-pw 'WaterPuffReproTests/pureWaterFullDeflateEmptiesWithoutRefusal' tests2
echo pw >> $P
O=$W/outlines/k7-blend; rm -rf $O; mkdir -p $O
WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k7b-press 'WaterfixDiagnosticTests/dumpPressRoute' tests2
(cd $O && $TMPDIR/balloonspace-claude/tools/visible-spike scan *.bsol --csv $O > $O/scan.txt 2>&1)
rm -f $O/*.bsol
echo press >> $P
$W/scripts/run_filter.sh tests-k7b 'WaterPuffReproTests|ProductionReproTests|HydrostaticsTests|LiquidCommandTests|LiquidOutflowTests|WaterGrabTests' tests2
echo water >> $P
$W/scripts/run_filter.sh extra-k7b 'GasRegistryTests|OwnedRestoreBirthCapTests|GasNetworkTests' tests2
echo WETDONE >> $P
