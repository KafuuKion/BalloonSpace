#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"

mkdir -p "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"

swiftc -warnings-as-errors -O -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
  "$SHARED/SharedInflationAdapter.swift" \
  "$OUTPUT/CoupledMaterialProbeMain.swift" \
  -o "$SCRATCH/coupled-material-probe"

"$SCRATCH/coupled-material-probe" \
  --assets "$ROOT/Resources/meshes" \
  --output "$OUTPUT/results.json" \
  --commit "$SOURCE_COMMIT"
