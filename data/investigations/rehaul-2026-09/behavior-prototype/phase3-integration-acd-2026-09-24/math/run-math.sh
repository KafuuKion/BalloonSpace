#!/bin/bash
# Integration of phase 3 P3-A (friction), P3-C1 (layers, pair states, E_sep) and P3-D1 (single-cell gas): rebuilds
# KernelTests and WorldTests from the working tree, runs the green gates with both sparse backends (Accelerate
# single-threaded and portable; WorldTests also with SWIFT_DETERMINISTIC_HASHING=1, which fixes the one intentionally
# unstable W2 legacy line), the P3-M contact math unit gates on the working-tree P3ContactMath.swift (12/12 required) and
# every red control of red-registry.tsv (one row per control: new name, origin track and name, fault, named gates).
# Names: R1-R110 as in phase3-p3b-grab-2026-09-24/math, RF1-RF4, RF6 and RA7-RA21 as in P3-A, RC1-RC25 = P3-C1 R111-R135,
# RD1-RD40 = P3-D1 R111-R150, RX1-RX17 the combination faults of this integration (gates W62-W67). Every diff was
# regenerated against the integrated sources with the changed lines of its origin (see the registry's last column).
# A red diff patches World.swift, Kernel.swift, P3ContactMath.swift, P3GasMediumMath.swift, WorldGas.swift or
# WorldTests.swift. WorldTests.swift finds its fixtures from its own path (#filePath), so a patched copy is placed in a
# mirrored tree whose other entries link to the prototype directory. A red control passes only when its log contains at
# least one FAIL and a "FAIL <gate> " line for every named gate of the registry (not the exit code).
# Optional: RED_LIST="RX1 RC3" runs only those, SKIP_GREEN=1 skips the green runs, JOBS (default 4) sets the parallel
# red controls. Full run: about 212 red controls of about 3 minutes each, i.e. about 2.5 to 3 hours with JOBS=4.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
ROOT="$(cd "$PROTOTYPE/../../../.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-acd/math"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1
SOURCES="Kernel.swift P3ContactMath.swift P3GasMediumMath.swift WorldGas.swift World.swift"

# build_world_tests <dir with the patched sources> <WorldTests.swift> <output>
build_world_tests() {
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$1/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1/P3ContactMath.swift" "$1/P3GasMediumMath.swift" "$1/WorldGas.swift" \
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
  BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/world-tests" > "$MATH/green.log" 2>&1 || true
  echo "world accelerate: $(tail -1 "$MATH/green.log")"
  BALLOON_SPARSE_BACKEND=portable "$SCRATCH/world-tests" > "$MATH/green-portable.log" 2>&1 || true
  echo "world portable: $(tail -1 "$MATH/green-portable.log")"
  BALLOON_SPARSE_BACKEND=accelerate SWIFT_DETERMINISTIC_HASHING=1 "$SCRATCH/world-tests" > "$MATH/green-dh.log" 2>&1 || true
  echo "world accelerate deterministic hashing: $(tail -1 "$MATH/green-dh.log")"
  BALLOON_SPARSE_BACKEND=portable SWIFT_DETERMINISTIC_HASHING=1 "$SCRATCH/world-tests" > "$MATH/green-portable-dh.log" 2>&1 || true
  echo "world portable deterministic hashing: $(tail -1 "$MATH/green-portable-dh.log")"

  # P3-M contact math unit gates (phase3-math-2026-09-23/contact) on the P3ContactMath.swift this build uses.
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3ContactMathTests.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/p3m-contact-tests"
  "$SCRATCH/p3m-contact-tests" > "$MATH/p3m-contact-green.log" 2>&1 || true
  p3m="$(tail -1 "$MATH/p3m-contact-green.log")"
  [ "$p3m" = "RESULT passed=12 failed=0 total=12" ] || p3m="$p3m CHECK FAILED (expected 12/12)"
  echo "p3m contact math: $p3m"
fi

# Named gates of a red control (fifth column of the registry).
expected() {
  awk -F'\t' -v name="$1" 'NR > 1 && $1 == name { print $5 }' "$MATH/red-registry.tsv"
}

red() {
  local fault="$1"
  local dir="$SCRATCH/$fault"
  rm -rf "$dir" && mkdir -p "$dir"
  for file in $SOURCES; do cp "$PROTOTYPE/$file" "$dir/"; done
  local tests="$PROTOTYPE/WorldTests.swift"
  if grep -q '^+++ b/WorldTests.swift' "$MATH/red-$fault.diff"; then
    local mirror="$dir/data/investigations/rehaul-2026-09/behavior-prototype"
    mkdir -p "$mirror"
    ln -s "$ROOT/Resources" "$dir/Resources"
    for entry in "$PROTOTYPE"/*; do
      [ "$(basename "$entry")" = WorldTests.swift ] || ln -s "$entry" "$mirror/$(basename "$entry")"
    done
    cp "$PROTOTYPE/WorldTests.swift" "$dir/WorldTests.swift"
    tests="$mirror/WorldTests.swift"
  fi
  (cd "$dir" && patch -s -p1 < "$MATH/red-$fault.diff")
  [ "$tests" = "$PROTOTYPE/WorldTests.swift" ] || mv "$dir/WorldTests.swift" "$tests"
  local log="$MATH/red-$fault.log"
  if build_world_tests "$dir" "$tests" "$dir/world-tests" > "$dir/build.log" 2>&1; then
    BALLOON_SPARSE_BACKEND=accelerate "$dir/world-tests" > "$log" 2>&1 || true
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
export MATH PROTOTYPE ROOT SCRATCH SOURCES
if [ -n "${RED_LIST:-}" ]; then
  printf '%s\n' $RED_LIST | xargs -P "${JOBS:-4}" -I{} bash -c 'red {}'
else
  awk -F'\t' 'NR > 1 { print $1 }' "$MATH/red-registry.tsv" | xargs -P "${JOBS:-4}" -I{} bash -c 'red {}'
fi
