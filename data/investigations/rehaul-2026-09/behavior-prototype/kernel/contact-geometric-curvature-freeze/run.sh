#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/kernel/contact-geometric-curvature-freeze"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-contact-curvature-freeze"
FORMAL_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
PROBE_COMMIT="a2e96d884c670481c855878f2b4d901724461b80"

mkdir -p "$SCRATCH/module-cache" "$SCRATCH/probe" "$SCRATCH/candidate-local-inflation" "$SCRATCH/candidate-shared-inflation-reference"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/probe/AssetAdapter.swift" > "$SCRATCH/probe/AssetAdapter.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/probe/Metrics.swift" > "$SCRATCH/probe/Metrics.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/probe/ProbeOutput.swift" > "$SCRATCH/probe/ProbeOutput.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/probe/ProbeMain.swift" > "$SCRATCH/probe/ProbeMain.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/candidate-local-inflation/CandidateLocalInflationAdapter.swift" > "$SCRATCH/candidate-local-inflation/CandidateLocalInflationAdapter.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/candidate-shared-inflation-reference/SharedInflationAdapter.swift" > "$SCRATCH/candidate-shared-inflation-reference/SharedInflationAdapter.swift"

build_and_run() {
  local mode="$1"
  cp "$PROTOTYPE/Kernel.swift" "$SCRATCH/Kernel.swift"
  (cd "$SCRATCH" && patch -s -p0 < "$OUTPUT/instrumentation.patch")
  if [[ "$mode" == "candidate" ]]; then
    (cd "$SCRATCH" && patch -s -p0 < "$OUTPUT/candidate.patch")
  fi
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$SCRATCH/Kernel.swift" \
    "$SCRATCH/probe/AssetAdapter.swift" \
    "$SCRATCH/probe/Metrics.swift" \
    "$SCRATCH/probe/ProbeOutput.swift" \
    "$SCRATCH/probe/ProbeMain.swift" \
    "$SCRATCH/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$SCRATCH/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$OUTPUT/F42ReplayMain.swift" \
    -module-cache-path "$SCRATCH/module-cache" \
    -o "$SCRATCH/f42-$mode"
  "$SCRATCH/f42-$mode" \
    --assets "$ROOT/Resources/meshes" \
    --input "$OUTPUT/f42-input.json" \
    --output "$OUTPUT/$mode-results.json" \
    --mode "$mode" \
    --formal-commit "$FORMAL_COMMIT" | tee "$OUTPUT/$mode-run.log"
}

build_and_run base
build_and_run candidate
