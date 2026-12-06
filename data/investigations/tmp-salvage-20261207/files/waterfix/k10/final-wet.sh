#!/usr/bin/env bash
# final-wet.sh: option default on (K10-TEMP): press dumps + water/extra suites
W=$TMPDIR/balloonspace-claude/waterfix; T=$TMPDIR/balloonspace-claude; P=$W/k10/final-wet.progress; rm -f $P
O=$W/outlines/k10-final; rm -rf "${O:?}"; mkdir -p "$O"
WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k10-final-press 'WaterfixDiagnosticTests/dumpPressRoute' tests2
(cd "$O" && $T/tools/visible-spike scan *.bsol --csv "$O" > "$O"/scan.txt 2>&1); rm -f "${O:?}"/*.bsol; echo press >> $P
$W/scripts/run_filter.sh tests-k10 'WaterPuffReproTests|ProductionReproTests|HydrostaticsTests|LiquidCommandTests|LiquidOutflowTests|WaterGrabTests' tests2; echo water >> $P
$W/scripts/run_filter.sh extra-k10 'GasRegistryTests|OwnedRestoreBirthCapTests|GasNetworkTests' tests2; echo WETDONE >> $P
