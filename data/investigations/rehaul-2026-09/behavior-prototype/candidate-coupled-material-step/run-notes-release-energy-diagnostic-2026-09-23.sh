#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
DIAGNOSTIC="$PROTOTYPE/candidate-coupled-material-step/notes-contact-release-energy-diagnostic-2026-09-23"
NOTES="$PROTOTYPE/candidate-coupled-material-step/notes-contact-geometric-curvature"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-release-energy-2026-09-23"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"

mkdir -p "$SCRATCH/module-cache"
python3 "$DIAGNOSTIC/make-instrumented-kernel.py" "$PROTOTYPE/Kernel.swift" "$SCRATCH/InstrumentedKernel.swift"
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/InstrumentedKernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
  "$SHARED/SharedInflationAdapter.swift" \
  "$NOTES/NotesContactGeometricCurvatureMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/notes-release-energy"

export BALLOON_RELEASE_ENERGY_JSONL="$DIAGNOSTIC/substeps-f263-284.jsonl"
"$SCRATCH/notes-release-energy" \
  --assets "$ROOT/Resources/meshes" \
  --output "$DIAGNOSTIC/replay-through-f284.json" \
  --failure-output "$DIAGNOSTIC/first-failure-entry.json" \
  --last-frame 284 \
  --commit "$SOURCE_COMMIT" | tee "$DIAGNOSTIC/replay-run.log"
