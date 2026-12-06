#!/bin/bash
# Probe regressions after a merge.
# usage: regress.sh <repo-root> <swiftpm-scratch> <label> [quick]
# Prints each run's summary lines (non-JSON) and keeps logs under sidepress/<label>-*.
set -u
REPO=$1; SCR=$2; L=$3; QUICK=${4:-}
P=$SCR/release/sidepress-probe
O=$TMPDIR/balloonspace-claude/sidepress
FX=$O/mg-fx/fixtures/recipe-donut-dry.ckpt
run() {
  local n=$1; shift
  local d=$O/$L-$n
  mkdir -p "$d"
  if [ "$n" = fx ]; then mkdir -p "$d/fixtures"; cp "$FX" "$d/fixtures/"; fi
  "$P" "$REPO" "$d" "$@" > "$d.log" 2>&1
  echo "== $n (rc=$?)"
  grep -v '^{' "$d.log" | tail -6
}
run rh-shallow 0.85 0.4 3 0.42 heart
run rh-deep 0.6 0.4 3 0.42 heart
run gd-mod 0.75 0.4 3 0.42 gdonut-press
run gd-deep 0.6 0.4 3 0.42 gdonut-press
[ -n "$QUICK" ] && exit 0
run refuse 0.6 0.4 3 0.42 refuse
run fx 0.6 0.4 3 0.42 fixturerestore
run many3 0.6 0.4 3 0 many3
run feel 0.6 0.4 3 0 feel
