#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-shared-reference"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
COMMON=("$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" "$PROTOTYPE/probe/ProbeOutput.swift" "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" "$OUTPUT/SharedInflationAdapter.swift" "$OUTPUT/SharedFirstStepMain.swift")

mkdir -p "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"

swiftc -warnings-as-errors -O "$PROTOTYPE/Kernel.swift" "${COMMON[@]}" -o "$SCRATCH/shared-first-step"
"$SCRATCH/shared-first-step" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/shared-X-first-step.json" --reference-mode shared-X --commit "$SOURCE_COMMIT"

python3 "$OUTPUT/make-normal-dm-control.py" "$PROTOTYPE/Kernel.swift" "$SCRATCH/NormalDmControlKernel.swift"
swiftc -warnings-as-errors -O "$SCRATCH/NormalDmControlKernel.swift" "${COMMON[@]}" -o "$SCRATCH/normal-dm-control-first-step"
"$SCRATCH/normal-dm-control-first-step" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/normal-Dm-control-first-step.json" --reference-mode normal-Dm-control --commit "$SOURCE_COMMIT"
