#!/bin/bash
# final.sh: clean probe ident off/on (no timing: deferred); then, with the clip default on (K9-TEMP), press dumps + water/extra suites
W=$TMPDIR/balloonspace-claude/waterfix; T=$TMPDIR/balloonspace-claude; K=$W/k9; P=$K/final.progress; rm -f $P
B=$W/k8/base-probe
cat > $K/finalon-probe <<'EOW'
#!/bin/bash
export BS_KNOBS="${BS_KNOBS:+$BS_KNOBS,}areafoldclip=1"
exec $TMPDIR/balloonspace-claude/waterfix/k9/final-probe "$@"
EOW
chmod +x $K/finalon-probe
( bash $T/perf20b/tools/ident-g.sh k9foff $B $K/final-probe > $K/final-ident-off.txt 2>&1
  bash $T/perf20b/tools/ident-g.sh k9fon $B $K/finalon-probe > $K/final-ident-on.txt 2>&1
  echo "ident" >> $P ) &
O=$W/outlines/k9-final; rm -rf "${O:?}"; mkdir -p "$O"
WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k9-final-press 'WaterfixDiagnosticTests/dumpPressRoute' tests2
(cd "$O" && $T/tools/visible-spike scan *.bsol --csv "$O" > "$O"/scan.txt 2>&1); rm -f "${O:?}"/*.bsol
echo press >> $P
$W/scripts/run_filter.sh tests-k9 'WaterPuffReproTests|ProductionReproTests|HydrostaticsTests|LiquidCommandTests|LiquidOutflowTests|WaterGrabTests' tests2
echo water >> $P
$W/scripts/run_filter.sh extra-k9 'GasRegistryTests|OwnedRestoreBirthCapTests|GasNetworkTests' tests2
echo extra >> $P
wait
echo FINALDONE >> $P
