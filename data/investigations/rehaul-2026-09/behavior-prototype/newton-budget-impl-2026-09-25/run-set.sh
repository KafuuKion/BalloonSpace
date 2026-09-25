#!/bin/bash
# newton-budget implementation NB-I1 (2026-09-25; from ../newton-budget-2026-09-24/run-set.sh, with the arm as a parameter
# and the gate list of the implementation): the census set of one arm and label, serially (one process at a time).
# Usage: [NB_* knobs] run-set.sh <arm> <label> dynamics|worldtests
#   dynamics:   the 26 P3-A runs (FD1 carry-w60, FD2 press-b80, FD4 push, FD5 squeeze-b100w100, squeeze-b80w60 and
#               squeeze-hold0-b100w100, FD6 ear-b100w100 and ear-throw-b100w100, FD7 stack-rest, pyramid-rest and wall-rest,
#               rebound-0.04-2, -0.04-8 and -0.04-2-b0, the 12 drop10 runs) and the 6 P-STRUCT scenes (32 runs), each
#               with its census (arms census and proto); about 3.5 minutes.
#   worldtests: every WorldTests gate alone (WORLD_TESTS_ONLY; the 129 gates of the base log
#               ../phase3-integration-ssf-2026-09-25/math/green-dh.log and NB1-NB5 when the binary has them),
#               Accelerate single-threaded, SWIFT_DETERMINISTIC_HASHING=1, census per gate in
#               $TMPDIR/balloon-v2-newton-impl/results/<label>-worldtests/, the concatenated gate output in
#               math/green-<label>.log; about 2 minutes.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ARM="$1"; LABEL="$2"
S="${TMPDIR:-/tmp}/balloon-v2-newton-impl"
case "$3" in
  dynamics)
    for r in carry-w60 press-b80 push squeeze-b100w100 squeeze-b80w60 squeeze-hold0-b100w100 ear-b100w100 ear-throw-b100w100 \
             stack-rest pyramid-rest wall-rest rebound-0.04-2 rebound-0.04-8 rebound-0.04-2-b0 \
             drop10-round-normal drop10-round-deflated drop10-round-max drop10-treble-normal drop10-treble-max \
             drop10-heart-normal drop10-heart-max drop10-bunny-normal drop10-bunny-max drop10-bunny-deflated \
             drop10-rabbit-cookie-normal drop10-rabbit-cookie-max \
             pstruct-cost-1 pstruct-cost-2 pstruct-cost-3 pstruct-cost-5 pstruct-rebound-0.04-2 pstruct-squeeze; do
      NB_CENSUS=1 bash "$HERE/run-nb.sh" "$ARM" "$LABEL" "$r"
    done ;;
  worldtests)
    export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate SWIFT_DETERMINISTIC_HASHING=1
    out="$S/results/$LABEL-worldtests"; mkdir -p "$out"; rm -f "$out"/*.census.ndjson
    log="$HERE/math/green-$LABEL.log"; : > "$log"
    gates="$(grep -E "^(PASS|FAIL) " "$HERE/../phase3-integration-ssf-2026-09-25/math/green-dh.log" | awk '{print $2}')"
    grep -q "NB1 squeeze" "$S/build-$ARM/world-tests" 2>/dev/null && gates="$gates NB1 NB2 NB3 NB4 NB5"
    for g in $gates; do
      NB_CENSUS="$out/$g.census.ndjson" WORLD_TESTS_ONLY="$g" "$S/build-$ARM/world-tests" 2>&1 | grep -v '^RESULT ' >> "$log" || true
    done
    echo "$LABEL worldtests: $(grep -c '^PASS ' "$log") PASS, $(grep -c '^FAIL ' "$log") FAIL" ;;
  *) echo "unknown set $3"; exit 2 ;;
esac
