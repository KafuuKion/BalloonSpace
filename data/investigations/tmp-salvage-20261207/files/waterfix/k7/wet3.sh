#!/usr/bin/env bash
# wet2.sh: translated-curve fallback: pure-water deflate, press dumps + spike scan, water and extra suites
W=$TMPDIR/balloonspace-claude/waterfix
P=$W/k7/wet3.progress; rm -f $P
$W/scripts/run_filter.sh k7c-pw 'WaterPuffReproTests/pureWaterFullDeflateEmptiesWithoutRefusal' tests2
echo pw >> $P
O=$W/outlines/k7-final2; rm -rf $O; mkdir -p $O
WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k7c-press 'WaterfixDiagnosticTests/dumpPressRoute' tests2
(cd $O && $TMPDIR/balloonspace-claude/tools/visible-spike scan *.bsol --csv $O > $O/scan.txt 2>&1)
rm -f $O/*.bsol
echo press >> $P
$W/scripts/run_filter.sh tests-k7c 'WaterPuffReproTests|ProductionReproTests|HydrostaticsTests|LiquidCommandTests|LiquidOutflowTests|WaterGrabTests' tests2
echo water >> $P
$W/scripts/run_filter.sh extra-k7c 'GasRegistryTests|OwnedRestoreBirthCapTests|GasNetworkTests' tests2
echo WETDONE >> $P
