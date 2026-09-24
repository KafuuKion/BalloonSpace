#!/bin/bash
# 2.x preview sequences (task V2-PREVIEW). Kernel.swift, World.swift and P3ContactMath.swift come from SOURCE_COMMIT
# (default 32e8405, decision 279, no friction); single-threaded Accelerate. Each scene writes <SEQ_DIR>/v2-<scene>.json
# (manifest) and .bin (float32 frames) plus a log.
# Usage: [SOURCE_COMMIT=<commit>] [SEQ_DIR=<dir>] record-v2.sh [scene ...]   (default: all scenes)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
HERE="$PROTOTYPE/preview-2026-09-24"
SOURCE_COMMIT="${SOURCE_COMMIT:-32e8405}"
SCRATCH="${TMPDIR:-/tmp}/bs-preview-2026-09-24/v2-$SOURCE_COMMIT"
SEQ_DIR="${SEQ_DIR:-${TMPDIR:-/tmp}/bs-preview-2026-09-24/seq}"
mkdir -p "$SCRATCH/module-cache" "$SEQ_DIR"
if [ ! -x "$SCRATCH/v2-sequence" ] || [ "$HERE/V2SequenceMain.swift" -nt "$SCRATCH/v2-sequence" ]; then
  for file in Kernel.swift World.swift P3ContactMath.swift PortableSparseCholesky.swift; do
    git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" > "$SCRATCH/$file"
  done
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$SCRATCH/Kernel.swift" "$SCRATCH/PortableSparseCholesky.swift" "$SCRATCH/P3ContactMath.swift" "$SCRATCH/World.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$HERE/V2SequenceMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/v2-sequence"
fi

export VECLIB_MAXIMUM_THREADS=1
SCENES=("$@")
[ ${#SCENES[@]} -gt 0 ] || SCENES=(drop throw move squeeze stack inflate lineup)
for scene in "${SCENES[@]}"; do
  "$SCRATCH/v2-sequence" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --scene "$scene" --output "$SEQ_DIR/v2-$scene" --commit "$(git -C "$ROOT" rev-parse --short=7 "$SOURCE_COMMIT")" > "$SEQ_DIR/v2-$scene.log"
  echo "$scene: $(tail -1 "$SEQ_DIR/v2-$scene.log")"
done
