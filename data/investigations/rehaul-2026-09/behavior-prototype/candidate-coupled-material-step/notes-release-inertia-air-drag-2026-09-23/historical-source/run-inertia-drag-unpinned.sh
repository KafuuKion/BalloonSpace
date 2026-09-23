#!/bin/bash
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTO="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUT="$PROTO/candidate-coupled-material-step/notes-release-inertia-air-drag-2026-09-23"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-release-inertia-drag-2026-09-23"
mkdir -p "$SCRATCH/cache"
swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
  -module-cache-path "$SCRATCH/cache" \
  "$PROTO/Kernel.swift" \
  "$PROTO/probe/AssetAdapter.swift" \
  "$PROTO/probe/Metrics.swift" \
  "$PROTO/probe/ProbeOutput.swift" \
  "$PROTO/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTO/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUT/ReleaseInertiaDragMain.swift" \
  -o "$SCRATCH/release-inertia-drag"
for variant in A B C D; do
  "$SCRATCH/release-inertia-drag" "$variant" "$ROOT/Resources/meshes" \
    "$OUT/input/f264-entry.json" "$OUT/input/notes-normal-asset-values.json" \
    "$OUT/$variant-substeps.json" | tee "$OUT/$variant-run.log"
done
