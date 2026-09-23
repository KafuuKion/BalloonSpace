#!/bin/bash
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTO="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUT="$PROTO/candidate-coupled-material-step/notes-release-inertia-air-drag-2026-09-23"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-release-inertia-drag-2026-09-23"
KERNEL_COMMIT=42215ac3f2b2a36c775535513724ed5e8b1a5524
mkdir -p "$SCRATCH/cache"
git -C "$ROOT" show "$KERNEL_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel-270.swift"
swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
  -module-cache-path "$SCRATCH/cache" \
  "$SCRATCH/Kernel-270.swift" \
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
