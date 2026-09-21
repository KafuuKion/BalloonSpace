#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-shared-inflation-reference/expanded"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-shared-reference"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
COMMON=("$PROTOTYPE/Kernel.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" "$PROTOTYPE/probe/ProbeOutput.swift" "$PROTOTYPE/probe/ProbeMain.swift" "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" "$SHARED/SharedInflationAdapter.swift")

mkdir -p "$OUTPUT" "$OUTPUT/anchored-drag" "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"

swiftc -warnings-as-errors -O "${COMMON[@]}" "$SHARED/SharedEntrypoint.swift" -o "$SCRATCH/shared-full"
"$SCRATCH/shared-full" --assets "$ROOT/Resources/meshes" --output "$OUTPUT" --commit "$SOURCE_COMMIT"

sed 's/asset\.makeLocalShapeReference()/asset.makeSharedInflationReference()/' "$PROTOTYPE/probe/LocalShapeAnchoredDragMain.swift" > "$SCRATCH/SharedAnchoredDragMain.swift"
swiftc -warnings-as-errors -O "${COMMON[@]}" "$SCRATCH/SharedAnchoredDragMain.swift" -o "$SCRATCH/shared-anchored-drag"
"$SCRATCH/shared-anchored-drag" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/anchored-drag" --commit "$SOURCE_COMMIT"
