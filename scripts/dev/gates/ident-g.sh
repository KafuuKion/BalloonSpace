#!/bin/bash
# ident-g.sh <label> <baseProbe> <newProbe>: bit-identity gate between two sidepress-probe builds.
# Writes under $GATE_TMP/ident/<label>; the last line is "ALL IDENTICAL" or "SOMETHING DIFFERS".
#  - many3/many10/many20 BS_HASH=1 vertex hashes (base vs new vs the expected constants below)
#  - many20 with BS_KNOBS="bfavg=9,deepv=2,cornerrows=1": vertex hash base vs new vs constant
#  - heart side press (0.6 0.4 3 0.42 heart): stdout (timing lines removed) and every output file byte-identical
#  - reqj cycle CSVs for heart, donut, rabbit-cookie: every output file byte-identical
# BS_KNOBS in the environment applies to both probes (wrap a probe in a script to give only one of them knobs).
# The constants hold for the defaults since 58dccac4 (2026-12-06) up to at least the 2d-milestone-20261206 tag;
# a change that is meant to alter default physics changes them (then "expected" fails and the new values are recorded).
source "$(dirname "$0")/common.sh"
L=$1; B=$2; N=$3
D=$GATE_TMP/ident/$L
rm -rf "${D:?}"; mkdir -p "$D"
filt() { grep -v "ms\b\|us\b\| ms \|time\|elapsed\|cost\|physics CPU" | sed -E "s/ in [0-9.]+ s;/ in X s;/"; }
run() { # v probe
  local v=$1 P=$2
  for m in many3 many10 many20; do
    ( env BS_HASH=1 "$P" "$R" "$D/$m-$v" 0.6 0.4 3 0 $m 2>&1 | filt > "$D/$m-$v.out" ) &
  done
  ( env BS_HASH=1 BS_KNOBS="${BS_KNOBS:+$BS_KNOBS,}bfavg=9,deepv=2,cornerrows=1" "$P" "$R" "$D/knob20-$v" 0.6 0.4 3 0 many20 2>&1 | filt > "$D/knob20-$v.out" ) &
  ( "$P" "$R" "$D/heart-$v" 0.6 0.4 3 0.42 heart 2>&1 | filt > "$D/heart-$v.out" ) &
  for f in heart donut rabbit-cookie; do
    ( env BS_REQJ_FAMILIES=$f BS_REQJ_SCEN=cycle "$P" "$R" "$D/reqj-$f-$v" 0.6 0.4 3 0 reqj 2>&1 | filt > "$D/reqj-$f-$v.out" ) &
  done
  wait
}
run base "$B"
run new "$N"
vh() { grep -o "vertices [0-9a-f]*" "$1" | head -1 | cut -d' ' -f2; }
# Defaults since 58dccac4 (heart md5set 46574ca75744). Before it: many3 025156c2ceda136b, many10 1cf59763a84bd5e3, heart e098dbf14b1f.
exp_many3=94115aa5c70af7a6; exp_many10=89d2431b9b0ad03b; exp_many20=2a8484c6ed9556b3; exp_knob20=055167a925368e57
[ -n "${BS_KNOBS:-}" ] && { exp_many3=; exp_many10=; exp_many20=; exp_knob20=; }   # constants are for the defaults only
ok=1
for m in many3 many10 many20 knob20; do
  b=$(vh "$D/$m-base.out"); n=$(vh "$D/$m-new.out")
  e=$(eval echo \${exp_$m:-}); st=OK
  [ -n "$b" ] && [ "$b" = "$n" ] || st=DIFF
  [ -z "$e" ] || [ "$n" = "$e" ] || st="$st(expected $e)"
  [ "$st" = OK ] || ok=0
  echo "$m vertices base $b new $n $st"
done
for c in heart reqj-heart reqj-donut reqj-rabbit-cookie; do
  hb=$(cd "$D/$c-base" && find . -type f | sort | xargs md5 -r | md5)
  hn=$(cd "$D/$c-new" && find . -type f | sort | xargs md5 -r | md5)
  nf=$(find "$D/$c-new" -type f | wc -l | tr -d ' ')
  so=same; cmp -s "$D/$c-base.out" "$D/$c-new.out" || so=DIFF
  st=OK; [ "$hb" = "$hn" ] && [ "$so" = same ] && [ "$nf" -gt 0 ] || { st=DIFF; ok=0; }
  echo "$c files $nf md5set base ${hb:0:12} new ${hn:0:12} stdout $so $st"
done
[ $ok = 1 ] && echo "ALL IDENTICAL" || echo "SOMETHING DIFFERS"
