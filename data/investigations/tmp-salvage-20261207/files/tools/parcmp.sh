#!/bin/bash
# usage: parcmp.sh <knobs> -> runs every listed probe mode with BS_HASH=1, default vs <knobs>; compares non-timing output and output CSVs.
K=$1; P=${PROBE:-$TMPDIR/balloonspace-claude/par-test/release/sidepress-probe}; O=$TMPDIR/balloonspace-claude/sidepress/pc
FX=$TMPDIR/balloonspace-claude/sidepress/mg-fx/fixtures/recipe-donut-dry.ckpt
rm -rf $O; mkdir -p $O
one() { # name knobs args...
  local n=$1 k=$2; shift 2; local d=$O/$n-$([ -z "$k" ] && echo a || echo b)
  mkdir -p $d; for last; do :; done; [ "$last" = fixturerestore ] && { mkdir -p $d/fixtures; cp $FX $d/fixtures/; }
  env BS_HASH=1 BS_KNOBS="$k" ${REQJ:+BS_REQJ_FAMILIES=$REQJ} ${SCEN:+BS_REQJ_SCEN=$SCEN} $P ~/Documents/Dev/BalloonSpace $d "$@" > $d.raw 2>&1; echo "rc=$?" >> $d.raw
  grep -v -E 'ms/frame|ms per|[0-9] ms\b| in [0-9.]+ s;|elapsed|wall|cost|seconds|knobs:' $d.raw | sed -E 's/checkpoint [0-9a-f]+/checkpoint X/' > $d.out
  (cd $d && find . -name '*.csv' -exec md5 -r {} \; | sort) >> $d.out
}
pair() { local n=$1; shift; one $n "" "$@"; one $n "$K" "$@"; if cmp -s $O/$n-a.out $O/$n-b.out; then echo "SAME $n ($(wc -l < $O/$n-a.out) lines)"; else echo "DIFF $n"; diff $O/$n-a.out $O/$n-b.out | head -4; fi; }
pair rh60 0.6 0.4 3 0.42 heart &
pair rh85 0.85 0.4 3 0.42 heart &
pair gd60 0.6 0.4 3 0.42 gdonut-press &
pair gd75 0.75 0.4 3 0.42 gdonut-press &
wait
for m in refuse fixturerestore many3 many10 feel; do pair $m 0.6 0.4 3 0 $m & done; wait
for m in drag10 sleepwake pinjump pintest birthfit l3crowd wgone commands; do pair $m 0.6 0.4 3 0 $m & done; wait
for sc in cycle inject injecthold; do SCEN=$sc REQJ=round,heart,donut,bunny,notes,rabbit-cookie,treble pair reqj-$sc 0.6 0.4 3 0 reqj & done; wait
