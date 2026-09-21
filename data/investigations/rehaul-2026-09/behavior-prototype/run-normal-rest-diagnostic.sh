#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/diagnostics-normal-rest"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-behavior-probe"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"

mkdir -p "$OUTPUT" "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"
swiftc -warnings-as-errors -O "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" "$PROTOTYPE/probe/ProbeOutput.swift" "$PROTOTYPE/probe/NormalRestDiagnosticMain.swift" -o "$SCRATCH/normal-rest-diagnostic"
"$SCRATCH/normal-rest-diagnostic" --assets "$ROOT/Resources/meshes" --output "$OUTPUT" --commit "$SOURCE_COMMIT"
