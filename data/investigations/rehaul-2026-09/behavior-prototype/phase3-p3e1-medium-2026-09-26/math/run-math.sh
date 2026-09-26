#!/bin/bash
# P3-E1 (environment medium, task P3-E1-RED): copy of ../../phase3-p3h-hold-2026-09-25/math/run-math.sh with the build
# directory $TMPDIR/balloon-v2-p3e1/red, the logs here and compare-green.py here (against the P3-H follow-up logs of the
# base 488bad3 plus the nine P3-E1 gates); WorldTests has 157 gates and the registry 327 red controls (316 plus RE1, RE3,
# RE5, RE7-RE14). The header of the copied script follows.
# P3-H follow-up (rigid-mode hold, task P3-HOLD-RED): copy of ../../phase3-p3h-retreat-2026-09-25/math/run-math.sh with the
# build directory $TMPDIR/balloon-v2-p3e1/red, the logs here and compare-green.py here (against the P3-H logs on main plus
# HD7); WorldTests has 147 gates and the registry 311 red controls (304 plus RH23-RH29). The header of the copied script
# follows.
# P3-H retreat (task P3-H-RED): the full red run of claude/v2-p3h-2026-09-25. Copied from
# ../../newton-budget-impl-2026-09-25/math-i3/run-math.sh; P3RetreatController.swift is added to SOURCES and to both
# WorldTests builds (RH1, RH4 and RH8 patch it), the directories, the default build directory ($TMPDIR/balloon-v2-p3e1/red)
# and the green comparison (compare-green.py here, against math-rv plus the 12 P3-H gates) change; WorldTests has 146 gates
# and the registry 304 red controls (283 plus RH1-RH4, RH6-RH17 and, after the independent review H1-H4, RH18-RH22). The
# header of the copied script follows.
# Newton outer cap, NB-I3 (task P3-NEWTON-RED): the full red run of the implementation (claude/v2-newton-impl-2026-09-25).
# Copied from phase3-integration-ssf-2026-09-25/math/run-math.sh; only the directories, the default build directory and the
# green comparison change:
# - the red registry and the red diffs stay the single table of phase3-integration-bfd-2026-09-24/math (REG below,
#   red-registry.tsv and red-<name>.diff), regenerated there by its regen.sh against the implemented sources in NB-I3
#   (283 controls: the 273 before plus RN1-RN5 of the design 5.3 and RN6-RN10 of the independent review N1-N3);
# - the green logs, compare-green.log and every red log red-<name>.log are written here (MATH);
# - the default build directory is $TMPDIR/balloon-v2-newton-impl/math-i3 (MATH_SCRATCH overrides it; two runs must never
#   share it);
# - compare-green.py here compares the green logs with those of the review fixes in ../math-rv (same sources).
# The four WorldTests runs go two at a time (each single-threaded, VECLIB_MAXIMUM_THREADS=1). WorldTests has 134 gates
# (W58 removed, NB1-NB6 added; GS6 and GS7 each print a second reading line, GS6-Q67 and GS7-Q67). The P3-M gas unit gates
# (37) and their red controls on P3GasMediumMath.swift are run by ../../phase3-integration-ssf-2026-09-25/math/p3m-gas.sh.
# A red control passes only when its log contains at least one FAIL and a "FAIL <gate> " line for every named gate of
# the registry (not the exit code). Optional: RED_LIST, SKIP_GREEN, SKIP_RED, NAMED_ONLY, JOBS (default 4), MATH_SCRATCH,
# as in the copied script. Full run: 283 red controls of about 3 to 3.5 minutes each, about 3.5 to 4 hours with JOBS=4.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
ROOT="$(cd "$PROTOTYPE/../../../.." && pwd)"
# MATH_SCRATCH overrides the build directory. Two runs must never share it: red() deletes and rebuilds $SCRATCH/<name>
# for every control, so a second run on the same directory overwrites the other run's patched sources and binaries.
SCRATCH="${MATH_SCRATCH:-${TMPDIR:-/tmp}/balloon-v2-p3e1/red}"
# The single red registry and its diffs (phase3-integration-bfd-2026-09-24/math).
REG="$PROTOTYPE/phase3-integration-bfd-2026-09-24/math"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1
SOURCES="Kernel.swift P3ContactMath.swift P3GasMediumMath.swift P3RetreatController.swift WorldGas.swift World.swift"

# build_world_tests <dir with the patched sources> <WorldTests.swift> <output>
build_world_tests() {
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$1/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1/P3ContactMath.swift" "$1/P3GasMediumMath.swift" "$1/P3RetreatController.swift" "$1/WorldGas.swift" \
    "$1/World.swift" "$2" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$3"
}

if [ "${SKIP_GREEN:-0}" != 1 ]; then
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/KernelTests.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/kernel-tests"
  # KernelTests reads fixtures relative to the prototype directory.
  (cd "$PROTOTYPE" && BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/kernel-tests") > "$MATH/kernel-tests.log" 2>&1 || true
  echo "kernel accelerate: $(tail -1 "$MATH/kernel-tests.log")"
  (cd "$PROTOTYPE" && BALLOON_SPARSE_BACKEND=portable "$SCRATCH/kernel-tests") > "$MATH/kernel-tests-portable.log" 2>&1 || true
  echo "kernel portable: $(tail -1 "$MATH/kernel-tests-portable.log")"

  build_world_tests "$PROTOTYPE" "$PROTOTYPE/WorldTests.swift" "$SCRATCH/world-tests"
  cd "$PROTOTYPE"
  BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/world-tests" > "$MATH/green.log" 2>&1 &
  BALLOON_SPARSE_BACKEND=portable "$SCRATCH/world-tests" > "$MATH/green-portable.log" 2>&1 &
  wait || true
  echo "world accelerate: $(tail -1 "$MATH/green.log")"
  echo "world portable: $(tail -1 "$MATH/green-portable.log")"
  BALLOON_SPARSE_BACKEND=accelerate SWIFT_DETERMINISTIC_HASHING=1 "$SCRATCH/world-tests" > "$MATH/green-dh.log" 2>&1 &
  BALLOON_SPARSE_BACKEND=portable SWIFT_DETERMINISTIC_HASHING=1 "$SCRATCH/world-tests" > "$MATH/green-portable-dh.log" 2>&1 &
  wait || true
  echo "world accelerate deterministic hashing: $(tail -1 "$MATH/green-dh.log")"
  echo "world portable deterministic hashing: $(tail -1 "$MATH/green-portable-dh.log")"

  # P3-M contact math unit gates (phase3-math-2026-09-23/contact) on the P3ContactMath.swift this build uses.
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3ContactMathTests.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/p3m-contact-tests"
  "$SCRATCH/p3m-contact-tests" > "$MATH/p3m-contact-green.log" 2>&1 || true
  p3m="$(tail -1 "$MATH/p3m-contact-green.log")"
  [ "$p3m" = "RESULT passed=12 failed=0 total=12" ] || p3m="$p3m CHECK FAILED (expected 12/12)"
  echo "p3m contact math: $p3m"
  python3 "$MATH/compare-green.py" > "$MATH/compare-green.log" 2>&1 || true
  cat "$MATH/compare-green.log"
fi
[ "${SKIP_RED:-0}" = 1 ] && exit 0

# Named gates of a red control (fifth column of the registry).
expected() {
  awk -F'\t' -v name="$1" 'NR > 1 && $1 == name { print $5 }' "$REG/red-registry.tsv"
}

red() {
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
  local log="$MATH/red-$fault.log"
  local only=""
  [ "${NAMED_ONLY:-0}" = 1 ] && only="$(expected "$fault")"
  if build_world_tests "$dir" "$tests" "$dir/world-tests" > "$dir/build.log" 2>&1; then
    if [ -n "$only" ]; then
      (cd "$PROTOTYPE" && WORLD_TESTS_ONLY="$only" BALLOON_SPARSE_BACKEND=accelerate "$dir/world-tests") > "$log" 2>&1 || true
    else
      (cd "$PROTOTYPE" && BALLOON_SPARSE_BACKEND=accelerate "$dir/world-tests") > "$log" 2>&1 || true
    fi
  else
    cp "$dir/build.log" "$log"
  fi
  local failing
  failing="$({ grep '^FAIL' "$log" || true; } | cut -d: -f1 | sed 's/^FAIL //' | cut -d' ' -f1 | tr '\n' ' ')"
  local status="ok"
  [ -n "$failing" ] || status="CHECK FAILED (no FAIL)"
  local gates
  gates="$(expected "$fault")"
  [ -n "$gates" ] || status="CHECK FAILED (no named gate in the registry)"
  for gate in $gates; do
    grep -q "^FAIL $gate " "$log" || status="CHECK FAILED (expected $gate to fail)"
  done
  echo "$fault: $(tail -1 "$log") | $failing| named: $gates | $status"
}
export -f red build_world_tests expected
export MATH REG PROTOTYPE ROOT SCRATCH SOURCES NAMED_ONLY
if [ -n "${RED_LIST:-}" ]; then
  printf '%s\n' $RED_LIST | xargs -P "${JOBS:-4}" -I{} bash -c 'red {}'
else
  awk -F'\t' 'NR > 1 { print $1 }' "$REG/red-registry.tsv" | xargs -P "${JOBS:-4}" -I{} bash -c 'red {}'
fi
