#!/bin/bash
# Decision 273 dynamic A/B: the existing D2 two-ball, D1 wall-push and SSF tri-state cycle runners, compiled against the
# working-tree Kernel.swift, World.swift and PortableSparseCholesky.swift, each run once with Accelerate
# (VECLIB_MAXIMUM_THREADS=1) and twice with the portable backend without VECLIB_MAXIMUM_THREADS. The runners are copied
# to scratch and patched with runner-records.diff, which only adds every frame's positions (and a per-frame clock() CPU
# time to the tri-state runner); the physics code is untouched. Full NDJSON stays in scratch; analyze-dynamic-ab.py
# writes dynamic-ab.json and position-difference.png here. About 1.5 min on an idle machine (3 compiles, 21 runs).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$HERE/../.." && pwd)"
ROOT="$(git -C "$PROTOTYPE" rev-parse --show-toplevel)"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet HEAD -- "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/World.swift" "$PROTOTYPE/PortableSparseCholesky.swift" || echo '+dirty')"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-portable-cholesky/dynamic"
rm -rf "$SCRATCH" && mkdir -p "$SCRATCH/src" "$SCRATCH/module-cache" "$SCRATCH/runs"
cp "$PROTOTYPE/world-contact-2026-09-23/two-ball/TwoBallMain.swift" "$PROTOTYPE/world-contact-2026-09-23/wall-push/WallPushMain.swift" \
  "$PROTOTYPE/candidate-tri-state-reference-ssf-2026-09-23/dynamic/TriStateCycleMain.swift" "$SCRATCH/src/"
(cd "$SCRATCH/src" && patch -s -p1 < "$HERE/runner-records.diff")

FLAGS=(-swift-version 6 -O -warnings-as-errors -framework Accelerate -module-cache-path "$SCRATCH/module-cache")
ADAPTERS=("$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift"
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift"
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift")
CORE=("$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift")
swiftc "${FLAGS[@]}" "${CORE[@]}" "$PROTOTYPE/World.swift" "${ADAPTERS[@]}" "$SCRATCH/src/TwoBallMain.swift" -o "$SCRATCH/two-ball"
swiftc "${FLAGS[@]}" "${CORE[@]}" "$PROTOTYPE/World.swift" "${ADAPTERS[@]}" "$SCRATCH/src/WallPushMain.swift" -o "$SCRATCH/wall-push"
swiftc "${FLAGS[@]}" "${CORE[@]}" "${ADAPTERS[@]}" "$PROTOTYPE/probe/ProbeOutput.swift" "$PROTOTYPE/probe/ProbeMain.swift" \
  "$SCRATCH/src/TriStateCycleMain.swift" -o "$SCRATCH/tri-state-cycle"

ASSETS="$ROOT/Resources/meshes"
MASS="$PROTOTYPE/world-contact-2026-09-23/two-ball/round-normal-asset-values.json"
DOMAINS="$PROTOTYPE/candidate-face-only-neck-2026-09-23"
RUNNER_SHA="$(shasum -a 256 "$SCRATCH/src/TriStateCycleMain.swift" | cut -d' ' -f1)"

# One run of one case with one arm: accelerate is single-threaded, portable-1 and portable-2 leave the thread count unset.
run_case() {
  local arm="$1" case="$2" out="$SCRATCH/runs/$1" backend=portable
  mkdir -p "$out"
  local environment=(env -u VECLIB_MAXIMUM_THREADS)
  if [ "$arm" = accelerate ]; then backend=accelerate; environment=(env VECLIB_MAXIMUM_THREADS=1); fi
  environment+=(BALLOON_SPARSE_BACKEND=$backend)
  local start end
  start=$(python3 -c 'import time;print(time.time())')
  case "$case" in
    two-ball-*)
      "${environment[@]}" "$SCRATCH/two-ball" --assets "$ASSETS" --mass-input "$MASS" --variant "${case#two-ball-}" \
        --output "$out/$case.ndjson" --failure-output "$out/$case-failure.json" --commit "$COMMIT" > "$out/$case.log" ;;
    wall-push-*)
      "${environment[@]}" "$SCRATCH/wall-push" --assets "$ASSETS" --mass-input "$MASS" --speed "${case#wall-push-}" \
        --output "$out/$case.ndjson" --failure-output "$out/$case-failure.json" --commit "$COMMIT" > "$out/$case.log" ;;
    tri-state-*)
      local shape="${case#tri-state-}" domain=()
      if [ -f "$DOMAINS/domain-$shape.json" ]; then domain=(--domain "$DOMAINS/domain-$shape.json"); fi
      "${environment[@]}" "$SCRATCH/tri-state-cycle" --mode full --arm legacy --shape "$shape" --assets "$ASSETS" ${domain[@]+"${domain[@]}"} \
        --output "$out/$case.jsonl" --failure-output "$out/$case-first-failure-entry.json" \
        --commit "$COMMIT" --kernel-commit "$COMMIT" --runner-sha256 "$RUNNER_SHA" > "$out/$case.log" ;;
  esac
  end=$(python3 -c 'import time;print(time.time())')
  python3 -c "print('WALL seconds=%.3f (runner only, excludes compile)' % ($end-$start))" >> "$out/$case.log"
  echo "$arm $case: $(grep -E '^(TWO-BALL|WALL-PUSH|TRI-STATE-CYCLE)' "$out/$case.log" | tail -1) $(tail -1 "$out/$case.log")"
}

{
  echo "date $(date '+%Y-%m-%d %H:%M:%S %z'), code $COMMIT, load $(uptime | sed 's/.*load averages*: //'), concurrent with the other track unless the machine was idle"
  for case in two-ball-a two-ball-b wall-push-0.3 wall-push-1.0 tri-state-round tri-state-treble tri-state-donut; do
    for arm in accelerate portable-1 portable-2; do run_case "$arm" "$case"; done
  done
  echo "load at end $(uptime | sed 's/.*load averages*: //')"
} | tee "$HERE/run.log"
python3 "$HERE/analyze-dynamic-ab.py" "$SCRATCH/runs"
