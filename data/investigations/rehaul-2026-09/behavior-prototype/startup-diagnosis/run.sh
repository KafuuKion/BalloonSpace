#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
DIAG="$PROTOTYPE/startup-diagnosis"
OUTPUT="$DIAG/results"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-startup-diagnosis"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"

mkdir -p "$OUTPUT" "$SCRATCH/module-cache"
bash "$DIAG/prepare-instrumented-kernel.sh"
swiftc -warnings-as-errors -O -module-cache-path "$SCRATCH/module-cache" \
    "$SCRATCH/InstrumentedKernel.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" \
    "$PROTOTYPE/probe/Metrics.swift" \
    "$DIAG/StartupDiagnosticMain.swift" \
    -o "$SCRATCH/startup-diagnostic"
"$SCRATCH/startup-diagnostic" --assets "$ROOT/Resources/meshes" --output "$OUTPUT" --commit "$SOURCE_COMMIT"
