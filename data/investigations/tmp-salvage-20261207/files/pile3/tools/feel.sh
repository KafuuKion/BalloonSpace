#!/bin/bash
# feel.sh <probe> <outdir> <label=knobs>... : feel drop+drag per knob set (parallel); prints landing/rebound/drag lines
P=$1; O=$2; shift 2; R=~/Documents/Dev/BalloonSpace
mkdir -p $O
for spec in "$@"; do L=${spec%%=*}; K=${spec#*=}; [ "$K" = "-" ] && K=""
  ( env BS_KNOBS="$K" $P $R $O/$L-d 0.6 0.4 3 0 feel > $O/$L.log 2>&1; rm -rf $O/$L-d ) &
done; wait
for spec in "$@"; do L=${spec%%=*}; f=$O/$L.log
  echo "[$L] $(grep -o 'landing: .*' $f | grep -o 'first contact [0-9.]* s, height compression [0-9.]* mm\|hops [0-9.,]* mm\|side: .*' | tr '\n' ' ')"
  echo "    $(grep -o 'rebound heights [0-9.,]* mm' $f | head -1) | $(grep -o 'drag: lag mean [0-9.]* max [0-9.]* mm, overshoot [0-9.]* mm, settle after stop [0-9.]* s' $f | head -1)"
done
