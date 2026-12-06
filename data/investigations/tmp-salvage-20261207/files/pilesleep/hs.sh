#!/bin/bash
# hs.sh <probe> <gap> <speed> <knobs...> : heart side press per knob set (parallel, max 4), seam jag line
B=$1; G=$2; V=$3; shift 3
P=$TMPDIR/balloonspace-claude/pilesleep; R=~/Documents/Dev/BalloonSpace
i=0
for K in "$@"; do
  ( d=$P/hs/r-$G-$V-$(echo "$K" | tr ',=' '_-'); rm -rf $d; mkdir -p $d
    BS_KNOBS="$K" $B $R $d $G $V 3 0.42 ${SCENE:-heart} > $d.log 2>&1
    printf '%-40s %s | %s\n' "[$K]" "$(grep -o 'seam jag (hold) mean [0-9.]* mm, max [0-9.]* mm over [0-9]*' $d.log)" "$(grep -o 'max per-frame centroid jump [0-9.]* m' $d.log)"
    [ -n "$KEEP" ] || rm -rf $d $d.log ) &
  i=$((i+1)); if [ $((i % 4)) -eq 0 ]; then wait; fi
done
wait
