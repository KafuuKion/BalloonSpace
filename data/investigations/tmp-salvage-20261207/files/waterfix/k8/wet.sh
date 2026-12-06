#!/usr/bin/env bash
# wet.sh: K8 press dumps base (BS_K8_OFF=1) and fix with spike scans, then water and extra suites with the fix
W=$TMPDIR/balloonspace-claude/waterfix
P=$W/k8/wet.progress; rm -f $P
for v in base fix; do
  O=$W/outlines/k8-$v; rm -rf $O; mkdir -p $O
  if [ $v = base ]; then
    BS_K8_OFF=1 WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k8-press-$v 'WaterfixDiagnosticTests/dumpPressRoute' tests2
  else
    WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k8-press-$v 'WaterfixDiagnosticTests/dumpPressRoute' tests2
  fi
  (cd $O && $TMPDIR/balloonspace-claude/tools/visible-spike scan *.bsol --csv $O > $O/scan.txt 2>&1)
  rm -f $O/*.bsol
  echo "press $v" >> $P
done
$W/scripts/run_filter.sh tests-k8 'WaterPuffReproTests|ProductionReproTests|HydrostaticsTests|LiquidCommandTests|LiquidOutflowTests|WaterGrabTests' tests2
echo water >> $P
$W/scripts/run_filter.sh extra-k8 'GasRegistryTests|OwnedRestoreBirthCapTests|GasNetworkTests' tests2
echo WETDONE >> $P
