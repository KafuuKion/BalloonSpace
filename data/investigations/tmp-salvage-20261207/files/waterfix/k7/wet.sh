#!/usr/bin/env bash
# wet.sh: clean-fix press dumps + spike scan, then water and extra wet suites (tests2 scratch)
W=$TMPDIR/balloonspace-claude/waterfix
O=$W/outlines/k7-final; rm -rf $O; mkdir -p $O
WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k7-final 'WaterfixDiagnosticTests/dumpPressRoute' tests2
(cd $O && $TMPDIR/balloonspace-claude/tools/visible-spike scan *.bsol --csv $O > $O/scan.txt 2>&1)
rm -f $O/*.bsol
echo press > $W/k7/wet.progress
$W/scripts/run_filter.sh tests-k7 'WaterPuffReproTests|ProductionReproTests|HydrostaticsTests|LiquidCommandTests|LiquidOutflowTests|WaterGrabTests' tests2
echo water >> $W/k7/wet.progress
$W/scripts/run_filter.sh extra-k7 'GasRegistryTests|OwnedRestoreBirthCapTests|GasNetworkTests' tests2
echo WETDONE >> $W/k7/wet.progress
