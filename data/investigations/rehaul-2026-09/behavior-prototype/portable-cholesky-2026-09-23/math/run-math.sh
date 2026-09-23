#!/bin/bash
# Decision 273 portable sparse Cholesky: mathematical gates, red controls R1-R5, cross-process determinism, and
# KernelTests/WorldTests under both backends against the base commit. Rebuilds everything from the working tree.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
ROOT="$(git -C "$PROTOTYPE" rev-parse --show-toplevel)"
BASE_COMMIT="517ffbc"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-portable-cholesky/math"
rm -rf "$SCRATCH" && mkdir -p "$SCRATCH/module-cache"
FLAGS=(-swift-version 6 -O -warnings-as-errors -module-cache-path "$SCRATCH/module-cache")
ADAPTERS=("$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift"
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift"
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift")

# 1. The portable file imports only Foundation and uses no hashed containers, threads, fma or addingProduct.
{
  echo "imports: $(grep -E '^import ' "$PROTOTYPE/PortableSparseCholesky.swift" | tr '\n' ' ')"
  hits="$(grep -nE 'Dictionary|Set<|Set\(|Thread|Dispatch|fma|addingProduct|Accelerate|Darwin|Glibc' "$PROTOTYPE/PortableSparseCholesky.swift" | grep -vE '^[0-9]+: *//' || true)"
  echo "code lines using Dictionary, Set, Thread, Dispatch, fma, addingProduct, Accelerate, Darwin or Glibc: $(printf '%s' "$hits" | grep -c . || true)"
  printf '%s\n' "$hits"
} > "$MATH/static-check.log"
cat "$MATH/static-check.log"

# 2. Green gates, built without Accelerate; the linked libraries are recorded.
build_portable_tests() {
  swiftc "${FLAGS[@]}" "$1" "$PROTOTYPE/PortableCholeskyTests.swift" -o "$2"
}
build_portable_tests "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/portable-tests"
otool -L "$SCRATCH/portable-tests" | sed "s#$SCRATCH#<scratch>#" > "$MATH/linked-libraries.log"
"$SCRATCH/portable-tests" > "$MATH/green.log" 2>&1 || true
tail -1 "$MATH/green.log"

# 3. Two processes dump every factor value and solution bit pattern of the determinism set; the files must be identical.
"$SCRATCH/portable-tests" --dump "$SCRATCH/dump-1.txt" > /dev/null
"$SCRATCH/portable-tests" --dump "$SCRATCH/dump-2.txt" > /dev/null
if cmp -s "$SCRATCH/dump-1.txt" "$SCRATCH/dump-2.txt"; then same=identical; else same=different; fi
echo "two processes: $(wc -l < "$SCRATCH/dump-1.txt" | tr -d ' ') lines of bit patterns, $same" | tee "$MATH/determinism.log"

# 4. Red controls: each fault must turn at least one gate red.
for fault in R1 R2 R3 R4 R5; do
  mkdir -p "$SCRATCH/$fault"
  cp "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/$fault/PortableSparseCholesky.swift"
  (cd "$SCRATCH/$fault" && patch -s -p1 < "$MATH/red-$fault.diff")
  build_portable_tests "$SCRATCH/$fault/PortableSparseCholesky.swift" "$SCRATCH/$fault/portable-tests"
  status=0
  "$SCRATCH/$fault/portable-tests" > "$MATH/red-$fault.log" 2>&1 || status=$?
  echo "EXIT status=$status" >> "$MATH/red-$fault.log"
  echo "$fault: $(grep -E '^(FAIL|RESULT)' "$MATH/red-$fault.log" | tr '\n' ' ')exit=$status"
done

# 5. KernelTests and WorldTests: base commit, working tree with the default (accelerate) backend, and portable.
mkdir -p "$SCRATCH/base"
# Test sources locate fixtures and assets from #filePath; copies outside the prototype point it back at the prototype.
anchor() { sed "s|URL(fileURLWithPath: #filePath).deletingLastPathComponent()|URL(fileURLWithPath: \"$PROTOTYPE\")|"; }
for file in Kernel.swift World.swift KernelTests.swift WorldTests.swift; do
  git -C "$ROOT" show "$BASE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" | anchor > "$SCRATCH/base/$file"
done
swiftc "${FLAGS[@]}" -framework Accelerate "$SCRATCH/base/Kernel.swift" "$SCRATCH/base/KernelTests.swift" -o "$SCRATCH/base/kernel-tests"
swiftc "${FLAGS[@]}" -framework Accelerate "$SCRATCH/base/Kernel.swift" "$SCRATCH/base/World.swift" "$SCRATCH/base/WorldTests.swift" "${ADAPTERS[@]}" -o "$SCRATCH/base/world-tests"
swiftc "${FLAGS[@]}" -framework Accelerate "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/KernelTests.swift" -o "$SCRATCH/kernel-tests"
swiftc "${FLAGS[@]}" -framework Accelerate "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/World.swift" "$PROTOTYPE/WorldTests.swift" "${ADAPTERS[@]}" -o "$SCRATCH/world-tests"
# KernelTests reads fixtures relative to the prototype directory.
(cd "$PROTOTYPE" && "$SCRATCH/base/kernel-tests") > "$MATH/kernel-base.log" 2>&1 || true
(cd "$PROTOTYPE" && "$SCRATCH/kernel-tests") > "$MATH/kernel-accelerate.log" 2>&1 || true
(cd "$PROTOTYPE" && BALLOON_SPARSE_BACKEND=portable "$SCRATCH/kernel-tests") > "$MATH/kernel-portable.log" 2>&1 || true
"$SCRATCH/base/world-tests" > "$MATH/world-base.log" 2>&1 || true
"$SCRATCH/world-tests" > "$MATH/world-accelerate.log" 2>&1 || true
BALLOON_SPARSE_BACKEND=portable "$SCRATCH/world-tests" > "$MATH/world-portable.log" 2>&1 || true
# W2 prints two fields that depend on the per-process Dictionary seed of the legacy contact evaluation; mask only those.
mask() { sed -E 's/bitwiseThisCall=(true|false)/bitwiseThisCall=<seed>/g; s/legacyRowOrdersOver40=[0-9]+/legacyRowOrdersOver40=<seed>/g' "$1"; }
{
  echo "KernelTests base: $(tail -1 "$MATH/kernel-base.log")"
  echo "KernelTests accelerate: $(tail -1 "$MATH/kernel-accelerate.log"), differing lines against base: $(diff "$MATH/kernel-base.log" "$MATH/kernel-accelerate.log" | grep -c '^<' || true)"
  echo "KernelTests portable: $(tail -1 "$MATH/kernel-portable.log"), differing lines against base: $(diff "$MATH/kernel-base.log" "$MATH/kernel-portable.log" | grep -c '^<' || true)"
  echo "WorldTests base: $(tail -1 "$MATH/world-base.log")"
  echo "WorldTests accelerate: $(tail -1 "$MATH/world-accelerate.log"), differing lines against base after masking the W2 seed fields: $(diff <(mask "$MATH/world-base.log") <(mask "$MATH/world-accelerate.log") | grep -c '^<' || true)"
  echo "WorldTests portable: $(tail -1 "$MATH/world-portable.log"), differing lines against base after masking: $(diff <(mask "$MATH/world-base.log") <(mask "$MATH/world-portable.log") | grep -c '^<' || true)"
} | tee "$MATH/backend-comparison.log"

# 6. WorldTests with its VECLIB_MAXIMUM_THREADS=1 line removed: the portable bitwise gates need no single-thread setting.
mkdir -p "$SCRATCH/threads"
grep -v 'setenv("VECLIB_MAXIMUM_THREADS", "1", 1)' "$PROTOTYPE/WorldTests.swift" | anchor > "$SCRATCH/threads/WorldTests.swift"
swiftc "${FLAGS[@]}" -framework Accelerate "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/World.swift" "$SCRATCH/threads/WorldTests.swift" "${ADAPTERS[@]}" -o "$SCRATCH/threads/world-tests"
{
  for backend in portable accelerate; do
    for run in 1 2; do
      env -u VECLIB_MAXIMUM_THREADS BALLOON_SPARSE_BACKEND=$backend "$SCRATCH/threads/world-tests" > "$SCRATCH/threads/$backend-$run.log" 2>&1 || true
      echo "no single-thread setting, $backend run $run: $(tail -1 "$SCRATCH/threads/$backend-$run.log"); $(grep -E '^(PASS|FAIL) W1 ' "$SCRATCH/threads/$backend-$run.log")"
    done
    echo "$backend: runs 1 and 2 differing lines after masking the W2 seed fields: $(diff <(mask "$SCRATCH/threads/$backend-1.log") <(mask "$SCRATCH/threads/$backend-2.log") | grep -c '^<' || true)"
  done
} | tee "$MATH/without-single-thread.log"
