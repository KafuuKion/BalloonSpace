#!/bin/bash
# GS6/GS7 scan of red controls on the merged sources (task P3-INTEG-SSF, review Q1). In the full mode every red control
# runs GS6 and GS7, and both gates now run the SSF-Q67 assets after the legacy ones (GS6-Q67, GS7-Q67). A control that
# passes the legacy part and traps in the SSF-Q67 part would stop the gates after GS6 and GS7 (W62 to W73, BM). This script
# patches each listed control exactly as run-math.sh red() does, builds it on its own, runs only GS6 and GS7
# (WORLD_TESTS_ONLY="GS6 GS7", Accelerate, single-threaded) and classifies the result:
# - "legacy FAIL": the gate failed before its SSF-Q67 line (the SSF-Q67 part does not run, in the full mode either);
# - "Q67 ran": the -Q67 line was printed (its PASS or FAIL is reported);
# - "Q67 threw": the legacy line was printed, the -Q67 line was not, and the process finished (a FAIL, not a trap);
# - "TRAP": no RESULT line (the process did not finish).
# Required: RED_LIST. Optional: JOBS (default 4), MATH_SCRATCH (default $TMPDIR/balloon-v2-integ-ssf/gs-q67-scan).
# Logs: gs-q67-scan/red-<name>.log in this directory, one status line per control on stdout.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
ROOT="$(cd "$PROTOTYPE/../../../.." && pwd)"
SCRATCH="${MATH_SCRATCH:-${TMPDIR:-/tmp}/balloon-v2-integ-ssf/gs-q67-scan}"
REG="$PROTOTYPE/phase3-integration-bfd-2026-09-24/math"
OUT="$MATH/gs-q67-scan"
mkdir -p "$SCRATCH/module-cache" "$OUT"
export VECLIB_MAXIMUM_THREADS=1
SOURCES="Kernel.swift P3ContactMath.swift P3GasMediumMath.swift WorldGas.swift World.swift"
[ -n "${RED_LIST:-}" ] || { echo "RED_LIST is required"; exit 2; }

build_world_tests() {
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$1/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1/P3ContactMath.swift" "$1/P3GasMediumMath.swift" "$1/WorldGas.swift" \
    "$1/World.swift" "$2" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$3"
}

gate_status() {
  # gate_status <log> <gate>: the classification of one gate.
  local log="$1" gate="$2"
  if grep -q "^$gate-Q67 " "$log"; then
    if grep -q "^PASS $gate " "$log"; then echo "$gate Q67 ran PASS"; else echo "$gate Q67 ran FAIL"; fi
  elif grep -q "^FAIL $gate " "$log"; then
    if grep -q "^$gate " "$log"; then echo "$gate Q67 threw"; else echo "$gate legacy FAIL"; fi
  else
    echo "$gate no result"
  fi
}

scan() {
  local fault="$1"
  local dir="$SCRATCH/$fault"
  rm -rf "$dir" && mkdir -p "$dir"
  for file in $SOURCES; do cp "$PROTOTYPE/$file" "$dir/"; done
  local tests="$PROTOTYPE/WorldTests.swift"
  if grep -q '^+++ b/WorldTests.swift' "$REG/red-$fault.diff"; then
    local mirror="$dir/data/investigations/rehaul-2026-09/behavior-prototype"
    mkdir -p "$mirror"
    ln -s "$ROOT/Resources" "$dir/Resources"
    for entry in "$PROTOTYPE"/*; do
      [ "$(basename "$entry")" = WorldTests.swift ] || ln -s "$entry" "$mirror/$(basename "$entry")"
    done
    cp "$PROTOTYPE/WorldTests.swift" "$dir/WorldTests.swift"
    tests="$mirror/WorldTests.swift"
  fi
  (cd "$dir" && patch -s -p1 < "$REG/red-$fault.diff")
  [ "$tests" = "$PROTOTYPE/WorldTests.swift" ] || mv "$dir/WorldTests.swift" "$tests"
  local log="$OUT/red-$fault.log"
  if ! build_world_tests "$dir" "$tests" "$dir/world-tests" > "$dir/build.log" 2>&1; then
    cp "$dir/build.log" "$log"
    echo "$fault: BUILD FAILED"
    return 0
  fi
  local code=0
  (cd "$PROTOTYPE" && WORLD_TESTS_ONLY="GS6 GS7" BALLOON_SPARSE_BACKEND=accelerate "$dir/world-tests") > "$log" 2>&1 || code=$?
  local finished="finished"
  grep -q '^RESULT ' "$log" || finished="TRAP (exit $code)"
  echo "$fault: $(gate_status "$log" GS6) | $(gate_status "$log" GS7) | $finished | exit $code"
  rm -rf "$dir"
}
export -f scan build_world_tests gate_status
export MATH REG PROTOTYPE ROOT SCRATCH SOURCES OUT
printf '%s\n' $RED_LIST | xargs -P "${JOBS:-4}" -I{} bash -c 'scan {}'
