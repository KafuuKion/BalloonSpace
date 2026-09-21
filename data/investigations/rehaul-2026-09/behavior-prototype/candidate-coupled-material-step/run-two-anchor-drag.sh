#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/expanded"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"

mkdir -p "$OUTPUT" "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"

swiftc -warnings-as-errors -O -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
  "$SHARED/SharedInflationAdapter.swift" \
  "$PROTOTYPE/candidate-coupled-material-step/CoupledExpandedMain.swift" \
  "$PROTOTYPE/candidate-coupled-material-step/CoupledTwoAnchorDragMain.swift" \
  -o "$SCRATCH/coupled-two-anchor-drag"

"$SCRATCH/coupled-two-anchor-drag" \
  --assets "$ROOT/Resources/meshes" \
  --output "$OUTPUT" \
  --commit "$SOURCE_COMMIT"

python3 "$PROTOTYPE/candidate-coupled-material-step/rebuild-expanded-manifest.py"
