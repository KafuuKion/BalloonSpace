#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
DIAGNOSTIC="$PROTOTYPE/candidate-coupled-material-step/expanded/stall-diagnostic"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/stall-diagnostic"

mkdir -p "$SCRATCH/module-cache"
cp "$PROTOTYPE/Kernel.swift" "$SCRATCH/InstrumentedKernel.swift"
patch "$SCRATCH/InstrumentedKernel.swift" < "$DIAGNOSTIC/instrumentation.patch"

swiftc -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/InstrumentedKernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$PROTOTYPE/candidate-coupled-material-step/CoupledExpandedMain.swift" \
  "$DIAGNOSTIC/StallDiagnosticMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/stall-diagnostic"

"$SCRATCH/stall-diagnostic" \
  --assets "$ROOT/Resources/meshes" \
  --output "$DIAGNOSTIC/results.json" | tee "$DIAGNOSTIC/run.log"
