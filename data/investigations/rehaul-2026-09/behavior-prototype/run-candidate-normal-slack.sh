#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-normal-slack"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-behavior-probe"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
COMMON=("$PROTOTYPE/Kernel.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" "$PROTOTYPE/probe/ProbeOutput.swift" "$PROTOTYPE/probe/ProbeMain.swift")

mkdir -p "$OUTPUT/preflight" "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"

swiftc -warnings-as-errors -O "${COMMON[@]}" "$PROTOTYPE/probe/CandidatePreflightMain.swift" -o "$SCRATCH/candidate-preflight"
"$SCRATCH/candidate-preflight" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/preflight"

swiftc -warnings-as-errors -O "${COMMON[@]}" "$PROTOTYPE/probe/CandidateEntrypoint.swift" -o "$SCRATCH/candidate-normal-slack"
"$SCRATCH/candidate-normal-slack" --assets "$ROOT/Resources/meshes" --output "$OUTPUT" --commit "$SOURCE_COMMIT"
