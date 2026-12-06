#!/usr/bin/env bash
# press.sh <label>=<env assignments> ...: press dumps (notes, rabbit-cookie x water, air) per variant + spike scan
W=$TMPDIR/balloonspace-claude/waterfix
P=$W/k9/press.progress
for spec in "$@"; do
  label=${spec%%=*}; envs=${spec#*=}
  O=$W/outlines/k9-$label; rm -rf $O; mkdir -p $O
  env $envs WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k9-press-$label 'WaterfixDiagnosticTests/dumpPressRoute' tests2
  (cd $O && $TMPDIR/balloonspace-claude/tools/visible-spike scan *.bsol --csv $O > $O/scan.txt 2>&1)
  rm -f $O/*.bsol
  echo "$label" >> $P
done
echo PRESSDONE >> $P
