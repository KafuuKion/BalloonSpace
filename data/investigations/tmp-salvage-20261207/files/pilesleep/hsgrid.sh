#!/bin/bash
# hsgrid.sh <probe> <knobs> <"gap/speed ..."> : heart seam jag mean per grid point (4 parallel)
B=$1; K=$2; PTS=$3; P=$TMPDIR/balloonspace-claude/pilesleep; R=~/Documents/Dev/BalloonSpace
i=0; out=""
for gv in $PTS; do g=${gv%/*}; v=${gv#*/}
  ( d=$P/hs/g-$$-$g-$v; rm -rf $d; mkdir -p $d; BS_KNOBS="$K" $B $R $d $g $v 3 0.42 ${SCENE:-heart} > $d.log 2>&1
    echo "$g/$v $(grep -o 'seam jag (hold) mean [0-9.]*' $d.log | awk '{print $NF}')" > $d.res; rm -rf $d $d.log ) &
  i=$((i+1)); if [ $((i % 4)) -eq 0 ]; then wait; fi
done; wait
printf '%-42s' "[$K]"; for gv in $PTS; do g=${gv%/*}; v=${gv#*/}; printf ' %s' "$(cat $P/hs/g-$$-$g-$v.res)"; rm -f $P/hs/g-$$-$g-$v.res; done; echo
