#!/usr/bin/env bash
# smooth.sh: press dumps on tip code under area-smoothing variants, spike scans
W=$TMPDIR/balloonspace-claude/waterfix
P=$W/k8/smooth.progress; rm -f $P
run() { # label smooth asarc
  O=$W/outlines/k8-$1; rm -rf $O; mkdir -p $O
  WATERFIX_AREASMOOTH=$2 WATERFIX_ASARC=$3 WATERFIX_OUTLINES=$O $W/scripts/run_filter.sh k8-press-$1 'WaterfixDiagnosticTests/dumpPressRoute' tests2
  (cd $O && $TMPDIR/balloonspace-claude/tools/visible-spike scan *.bsol --csv $O > $O/scan.txt 2>&1)
  rm -f $O/*.bsol
  echo "$1" >> $P
}
run tip 4 0
run s8 8 0
run arc 4 1
run s8arc 8 1
echo SMOOTHDONE >> $P
