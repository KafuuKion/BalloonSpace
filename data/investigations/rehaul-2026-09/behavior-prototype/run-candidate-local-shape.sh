#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-local-shape"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-local-shape"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
COMMON=("$PROTOTYPE/Kernel.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" "$PROTOTYPE/probe/ProbeOutput.swift" "$PROTOTYPE/probe/ProbeMain.swift")

mkdir -p "$OUTPUT/preflight" "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"

swiftc -warnings-as-errors -O "${COMMON[@]}" "$PROTOTYPE/probe/LocalShapePreflightMain.swift" -o "$SCRATCH/local-shape-preflight"
"$SCRATCH/local-shape-preflight" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/preflight"

swiftc -warnings-as-errors -O "${COMMON[@]}" "$PROTOTYPE/probe/LocalShapeEntrypoint.swift" -o "$SCRATCH/local-shape-full"
"$SCRATCH/local-shape-full" --assets "$ROOT/Resources/meshes" --output "$OUTPUT" --commit "$SOURCE_COMMIT"
