#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/shared-cavity-first3/crossing-replay"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/shared-cavity-crossing-replay"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"

mkdir -p "$SCRATCH/module-cache"

swiftc -warnings-as-errors -O -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
  "$SHARED/SharedInflationAdapter.swift" \
  "$OUTPUT/SharedCavityCrossingReplayMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/shared-cavity-crossing-replay"

"$SCRATCH/shared-cavity-crossing-replay" \
  --assets "$ROOT/Resources/meshes" \
  --output "$OUTPUT/replay.json" \
  --commit "$SOURCE_COMMIT" | tee "$OUTPUT/run.log"

python3 "$OUTPUT/analyze.py" | tee "$OUTPUT/analysis.log"
