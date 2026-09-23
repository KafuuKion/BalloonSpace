#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/notes-objective-material-dissipation-full-2026-09-23"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/notes-objective-material-dissipation-full-2026-09-23"
SOURCE_COMMIT="56a5d4c37f6f77fa58ae9efdde4a81e452d9bcc2"
mkdir -p "$SCRATCH/module-cache"
git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"

swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
  "$SHARED/SharedInflationAdapter.swift" \
  "$OUTPUT/MaterialDissipationFullMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/material-dissipation-full"

"$SCRATCH/material-dissipation-full" \
  --assets "$ROOT/Resources/meshes" \
  --mass-input "$OUTPUT/input/notes-normal-asset-values.json" \
  --output "$OUTPUT/full-results.json" \
  --failure-output "$OUTPUT/full-failure-replay.json" \
  --last-frame 384 \
  --commit "$SOURCE_COMMIT" | tee "$OUTPUT/full-run.log"
