#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/notes-objective-material-dissipation-short-2026-09-23"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/notes-objective-material-dissipation-short-2026-09-23"
KERNEL_COMMIT="56a5d4c37f6f77fa58ae9efdde4a81e452d9bcc2"
mkdir -p "$SCRATCH/module-cache"
git -C "$ROOT" show "$KERNEL_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"

swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
  "$SHARED/SharedInflationAdapter.swift" \
  "$OUTPUT/MaterialDissipationShortMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/material-dissipation-short"

"$SCRATCH/material-dissipation-short" \
  "$ROOT/Resources/meshes" \
  "$OUTPUT/input/f264-full-d.json" \
  "$OUTPUT/input/notes-normal-asset-values.json" \
  "$OUTPUT/tau-004-substeps.json" | tee "$OUTPUT/tau-004-run.log"
