#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-local-inflation"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
INSTRUMENTED="$SCRATCH/InstrumentedKernel.swift"

mkdir -p "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"
cp "$PROTOTYPE/Kernel.swift" "$INSTRUMENTED"
cat "$OUTPUT/LocalAreaInstrumentation.inc.swift" >> "$INSTRUMENTED"
swiftc -warnings-as-errors -O "$INSTRUMENTED" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" "$PROTOTYPE/probe/ProbeOutput.swift" "$OUTPUT/CandidateLocalInflationAdapter.swift" "$OUTPUT/FirstBadStageMain.swift" -o "$SCRATCH/first-bad-stage"
"$SCRATCH/first-bad-stage" --assets "$ROOT/Resources/meshes" --output "$OUTPUT" --commit "$SOURCE_COMMIT"
