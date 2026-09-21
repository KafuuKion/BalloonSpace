#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
SOURCE="$PROTOTYPE/candidate-coupled-material-step/compression-material-round-radial"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/compression-material-treble-radial"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/compression-treble-radial"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"

mkdir -p "$OUTPUT" "$SCRATCH/module-cache"
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
  "$SHARED/SharedInflationAdapter.swift" \
  "$SOURCE/CompressionRoundRadialMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/compression-treble-radial"

"$SCRATCH/compression-treble-radial" \
  --shape treble \
  --assets "$ROOT/Resources/meshes" \
  --output "$OUTPUT/results.json" \
  --commit "$SOURCE_COMMIT" | tee "$OUTPUT/run.log"
