#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-constant-shear"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
FEASIBLE="$PROTOTYPE/candidate-feasible-step"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-constant-shear"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"

mkdir -p "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"
swiftc -warnings-as-errors -O "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" "$PROTOTYPE/probe/ProbeOutput.swift" "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" "$FEASIBLE/FeasibleFirstStepMain.swift" -o "$SCRATCH/first-step"
"$SCRATCH/first-step" --assets "$ROOT/Resources/meshes" --output "$OUTPUT" --commit "$SOURCE_COMMIT"
