#!/bin/bash
# Decision 273 portable sparse Cholesky: mathematical gates P1-P11, red controls R1-R6, cross-process determinism,
# KernelTests/WorldTests under both backends against the base commit, backend routing controls, and the bitwise gates
# without the single-thread setting. Rebuilds everything from the working tree; about 6 min on an idle machine.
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
  for file in PortableSparseCholesky.swift PortableCholeskyTests.swift; do
    echo "$file imports: $(grep -E '^import ' "$PROTOTYPE/$file" | tr '\n' ' ')"
  done
  hits="$(grep -nE 'Dictionary|Set<|Set\(|Thread|Dispatch|fma|addingProduct|Accelerate|Darwin|Glibc' "$PROTOTYPE/PortableSparseCholesky.swift" | grep -vE '^[0-9]+: *//' || true)"
  echo "PortableSparseCholesky.swift code lines using Dictionary, Set, Thread, Dispatch, fma, addingProduct, Accelerate, Darwin or Glibc: $(printf '%s' "$hits" | grep -c . || true)"
  printf '%s\n' "$hits"
} > "$MATH/static-check.log"
cat "$MATH/static-check.log"

# 2. Green gates, built without Accelerate; the linked libraries are recorded.
build_portable_tests() {
  swiftc "${FLAGS[@]}" "$1" "$PROTOTYPE/PortableCholeskyTests.swift" -o "$2"
}
build_portable_tests "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/portable-tests"
otool -L "$SCRATCH/portable-tests" | sed "s#$SCRATCH#<scratch>#" > "$MATH/linked-libraries.log"
status=0
"$SCRATCH/portable-tests" > "$MATH/green.log" 2>&1 || status=$?
echo "EXIT status=$status" >> "$MATH/green.log"
echo "green: $(grep '^RESULT' "$MATH/green.log") exit=$status"

# 3. Two processes dump every factor value and solution bit pattern of the determinism set; the files must be identical.
"$SCRATCH/portable-tests" --dump "$SCRATCH/dump-1.txt" > /dev/null
"$SCRATCH/portable-tests" --dump "$SCRATCH/dump-2.txt" > /dev/null
if cmp -s "$SCRATCH/dump-1.txt" "$SCRATCH/dump-2.txt"; then same=identical; else same=different; fi
echo "two processes: $(wc -l < "$SCRATCH/dump-1.txt" | tr -d ' ') lines of bit patterns, $same, sha256 $(shasum -a 256 "$SCRATCH/dump-1.txt" | cut -c1-16)" | tee "$MATH/determinism.log"

# 4. Red controls: each fault must turn at least one gate red (a FAIL line, failed>0 and a nonzero exit).
for fault in R1 R2 R3 R4 R5 R6; do
  mkdir -p "$SCRATCH/$fault"
  cp "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/$fault/PortableSparseCholesky.swift"
  (cd "$SCRATCH/$fault" && patch -s -p1 < "$MATH/red-$fault.diff")
  build_portable_tests "$SCRATCH/$fault/PortableSparseCholesky.swift" "$SCRATCH/$fault/portable-tests"
  status=0
  "$SCRATCH/$fault/portable-tests" > "$MATH/red-$fault.log" 2>&1 || status=$?
  echo "EXIT status=$status" >> "$MATH/red-$fault.log"
  if [ "$status" -ne 0 ] && grep -q '^FAIL' "$MATH/red-$fault.log"; then verdict=red; else verdict=NOT-RED; fi
  echo "$fault: $verdict $(grep -c '^FAIL' "$MATH/red-$fault.log") FAIL lines, $(grep '^RESULT' "$MATH/red-$fault.log" || echo 'no RESULT'), exit=$status"
done | tee "$MATH/red-summary.log"

# 5. KernelTests and WorldTests: base commit, working tree with the default (accelerate) backend, and portable.
# SWIFT_DETERMINISTIC_HASHING fixes the Dictionary seed that the legacy contact evaluation in W2 depends on, so the
# logs can be compared line by line without masking. Swift prints doubles in shortest round-trip form, so an equal
# line means equal bits of every printed number. KernelTests prints only PASS/FAIL names, no numbers.
mkdir -p "$SCRATCH/base"
# Test sources locate fixtures and assets from #filePath; copies outside the prototype point it back at the prototype.
anchor() { sed "s|URL(fileURLWithPath: #filePath).deletingLastPathComponent()|URL(fileURLWithPath: \"$PROTOTYPE\")|"; }
for file in Kernel.swift World.swift KernelTests.swift WorldTests.swift; do
  git -C "$ROOT" show "$BASE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" | anchor > "$SCRATCH/base/$file"
done
build_kernel_tests() {
  swiftc "${FLAGS[@]}" -framework Accelerate "$PROTOTYPE/Kernel.swift" "$1" "$PROTOTYPE/KernelTests.swift" -o "$2"
}
build_world_tests() {
  swiftc "${FLAGS[@]}" -framework Accelerate "$PROTOTYPE/Kernel.swift" "$1" "$PROTOTYPE/World.swift" "$3" "${ADAPTERS[@]}" -o "$2"
}
swiftc "${FLAGS[@]}" -framework Accelerate "$SCRATCH/base/Kernel.swift" "$SCRATCH/base/KernelTests.swift" -o "$SCRATCH/base/kernel-tests"
swiftc "${FLAGS[@]}" -framework Accelerate "$SCRATCH/base/Kernel.swift" "$SCRATCH/base/World.swift" "$SCRATCH/base/WorldTests.swift" "${ADAPTERS[@]}" -o "$SCRATCH/base/world-tests"
build_kernel_tests "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/kernel-tests"
build_world_tests "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/world-tests" "$PROTOTYPE/WorldTests.swift"
export SWIFT_DETERMINISTIC_HASHING=1
# KernelTests reads fixtures relative to the prototype directory.
(cd "$PROTOTYPE" && "$SCRATCH/base/kernel-tests") > "$MATH/kernel-base.log" 2>&1 || true
(cd "$PROTOTYPE" && "$SCRATCH/kernel-tests") > "$MATH/kernel-accelerate.log" 2>&1 || true
(cd "$PROTOTYPE" && BALLOON_SPARSE_BACKEND=portable "$SCRATCH/kernel-tests") > "$MATH/kernel-portable.log" 2>&1 || true
"$SCRATCH/base/world-tests" > "$MATH/world-base.log" 2>&1 || true
"$SCRATCH/base/world-tests" > "$SCRATCH/world-base-again.log" 2>&1 || true
"$SCRATCH/world-tests" > "$MATH/world-accelerate.log" 2>&1 || true
BALLOON_SPARSE_BACKEND=portable "$SCRATCH/world-tests" > "$MATH/world-portable.log" 2>&1 || true
differing() { diff "$1" "$2" | grep -c '^<' || true; }
{
  echo "all runs with SWIFT_DETERMINISTIC_HASHING=1"
  echo "KernelTests base: $(tail -1 "$MATH/kernel-base.log")"
  echo "KernelTests accelerate: $(tail -1 "$MATH/kernel-accelerate.log"), differing lines against base: $(differing "$MATH/kernel-base.log" "$MATH/kernel-accelerate.log")"
  echo "KernelTests portable: $(tail -1 "$MATH/kernel-portable.log"), differing lines against base: $(differing "$MATH/kernel-base.log" "$MATH/kernel-portable.log")"
  echo "WorldTests base: $(tail -1 "$MATH/world-base.log"), a second base run differs in $(differing "$MATH/world-base.log" "$SCRATCH/world-base-again.log") lines"
  echo "WorldTests accelerate: $(tail -1 "$MATH/world-accelerate.log"), differing lines against base: $(differing "$MATH/world-base.log" "$MATH/world-accelerate.log")"
  echo "WorldTests portable: $(tail -1 "$MATH/world-portable.log"), differing lines against base: $(differing "$MATH/world-base.log" "$MATH/world-portable.log") ($(diff "$MATH/world-base.log" "$MATH/world-portable.log" | grep '^<' | cut -d' ' -f2 | tr '\n' ' '))"
} | tee "$MATH/backend-comparison.log"
unset SWIFT_DETERMINISTIC_HASHING

# 6. Routing controls: the environment variable must reach every sparse solve of KernelTests and WorldTests.
# routing-count logs one stderr line per portable numeric factorization; routing-fail makes every one of them fail.
for control in count fail; do
  mkdir -p "$SCRATCH/routing-$control"
  cp "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/routing-$control/PortableSparseCholesky.swift"
  (cd "$SCRATCH/routing-$control" && patch -s -p1 < "$MATH/routing-$control.diff")
  build_kernel_tests "$SCRATCH/routing-$control/PortableSparseCholesky.swift" "$SCRATCH/routing-$control/kernel-tests"
  build_world_tests "$SCRATCH/routing-$control/PortableSparseCholesky.swift" "$SCRATCH/routing-$control/world-tests" "$PROTOTYPE/WorldTests.swift"
done
{
  for backend in accelerate portable; do
    for suite in kernel world; do
      dir="$SCRATCH/routing-count"
      (cd "$PROTOTYPE" && BALLOON_SPARSE_BACKEND=$backend "$dir/$suite-tests") > "$dir/$suite-$backend.out" 2> "$dir/$suite-$backend.err" || true
      calls="$(grep -c '^PORTABLE_FACTORIZE' "$dir/$suite-$backend.err" || true)"
      sizes="$(grep '^PORTABLE_FACTORIZE' "$dir/$suite-$backend.err" | sort | uniq -c | sort -rn | head -3 | awk '{print $1"x"$3}' | tr '\n' ' ' || true)"
      echo "count $suite $backend: portable factorizations=$calls (most frequent: $sizes); $(grep '^RESULT' "$dir/$suite-$backend.out")"
      dir="$SCRATCH/routing-fail"
      (cd "$PROTOTYPE" && BALLOON_SPARSE_BACKEND=$backend "$dir/$suite-tests") > "$dir/$suite-$backend.out" 2>&1 || true
      echo "fail $suite $backend: $(grep -c '^FAIL' "$dir/$suite-$backend.out" || true) FAIL lines; $(grep '^RESULT' "$dir/$suite-$backend.out" || echo "no RESULT, the process trapped after $(grep -E '^(PASS|FAIL) ' "$dir/$suite-$backend.out" | tail -1 | cut -d: -f1)")"
    done
  done
} | tee "$MATH/routing.log"
for suite in kernel world; do
  grep '^FAIL' "$SCRATCH/routing-fail/$suite-portable.out" | cut -c1-160 > "$MATH/routing-fail-$suite-portable-failures.log" || true
done

# 7. WorldTests with its VECLIB_MAXIMUM_THREADS=1 line removed and the default random hashing seed: the portable
# bitwise gates need no single-thread setting. W2 prints two fields that depend on the per-process Dictionary seed of
# the legacy contact evaluation; only those are masked when two processes are compared.
mkdir -p "$SCRATCH/threads"
grep -v 'setenv("VECLIB_MAXIMUM_THREADS", "1", 1)' "$PROTOTYPE/WorldTests.swift" | anchor > "$SCRATCH/threads/WorldTests.swift"
build_world_tests "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/threads/world-tests" "$SCRATCH/threads/WorldTests.swift"
mask() { sed -E 's/bitwiseThisCall=(true|false)/bitwiseThisCall=<seed>/g; s/legacyRowOrdersOver40=[0-9]+/legacyRowOrdersOver40=<seed>/g; s/baseRel=[0-9.e+-]+/baseRel=<seed>/g' "$1"; }
{
  for backend in portable accelerate; do
    for run in 1 2; do
      env -u VECLIB_MAXIMUM_THREADS -u SWIFT_DETERMINISTIC_HASHING BALLOON_SPARSE_BACKEND=$backend "$SCRATCH/threads/world-tests" > "$SCRATCH/threads/$backend-$run.log" 2>&1 || true
      echo "no single-thread setting, $backend run $run: $(tail -1 "$SCRATCH/threads/$backend-$run.log"); $(grep -E '^(PASS|FAIL) W1 ' "$SCRATCH/threads/$backend-$run.log")"
    done
    echo "$backend: runs 1 and 2 differing lines after masking the W2 seed fields: $(differing <(mask "$SCRATCH/threads/$backend-1.log") <(mask "$SCRATCH/threads/$backend-2.log"))"
  done
  echo "portable without the single-thread setting against the single-threaded portable log of section 5, masked: $(differing <(mask "$MATH/world-portable.log") <(mask "$SCRATCH/threads/portable-1.log")) differing lines"
} | tee "$MATH/without-single-thread.log"
