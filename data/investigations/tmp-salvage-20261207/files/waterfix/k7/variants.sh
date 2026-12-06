#!/usr/bin/env bash
# variants.sh: press dumps (notes, rabbit-cookie x water, air) under each K7 knob set, spike scan, summary.
W=$TMPDIR/balloonspace-claude/waterfix
for v in base bound keep bound-keep; do
  O=$W/outlines/k7-$v; rm -rf $O; mkdir -p $O
  WATERFIX_K7=$v WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k7-$v 'WaterfixDiagnosticTests/dumpPressRoute' tests2
  (cd $O && $TMPDIR/balloonspace-claude/tools/visible-spike scan *.bsol --csv $O > $O/scan.txt 2>&1)
  rm -f $O/*.bsol
done
echo done > $W/k7/variants.done
