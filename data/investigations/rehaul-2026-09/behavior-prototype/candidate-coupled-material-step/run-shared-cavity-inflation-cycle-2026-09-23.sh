#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/shared-cavity-inflation-cycle-2026-09-23"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-shared-cavity-cycle-2026-09-23"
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
  "$PROTOTYPE/candidate-coupled-material-step/CoupledExpandedMain.swift" \
  "$OUTPUT/SharedCavityInflationCycleMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/shared-cavity-cycle"

"$SCRATCH/shared-cavity-cycle" \
  --assets "$ROOT/Resources/meshes" \
  --output "$OUTPUT" \
  --commit "$SOURCE_COMMIT" | tee "$OUTPUT/run.log"
