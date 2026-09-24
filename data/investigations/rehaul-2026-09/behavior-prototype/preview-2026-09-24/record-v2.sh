#!/bin/bash
# 2.x preview sequences (task V2-PREVIEW). Every data-prototype input (Kernel.swift, World.swift, P3ContactMath.swift,
# PortableSparseCholesky.swift, probe/AssetAdapter.swift, probe/Metrics.swift and the two inflation adapters) is taken
# from SOURCE_COMMIT (default 32e8405, decision 279, no friction), resolved to its full SHA once; the recorder driver
# V2SequenceMain.swift comes from the working tree. The binary is cached under a SHA-256 of all staged source files, so a
# moving ref (main) or an edited driver never reuses a stale build, and the manifest carries the resolved SHA and that
# hash. Single-threaded Accelerate. Each scene writes <SEQ_DIR>/v2-<scene>.json (manifest) and .bin (float32 frames)
# plus a log; the manifest and the log are also copied to EVIDENCE_DIR/sequences and EVIDENCE_DIR/logs (default this
# directory, the files the README cites; the float32 frames stay in SEQ_DIR).
# Usage: [SOURCE_COMMIT=<commit>] [SEQ_DIR=<dir>] [EVIDENCE_DIR=<dir>] record-v2.sh [scene ...]   (default: all scenes)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
HERE="$PROTOTYPE/preview-2026-09-24"
SOURCE_SHA="$(git -C "$ROOT" rev-parse --verify "${SOURCE_COMMIT:-32e8405}^{commit}")"
CACHE="${TMPDIR:-/tmp}/bs-preview-2026-09-24"
SEQ_DIR="${SEQ_DIR:-$CACHE/seq}"
EVIDENCE_DIR="${EVIDENCE_DIR:-$HERE}"
mkdir -p "$CACHE" "$SEQ_DIR" "$EVIDENCE_DIR/sequences" "$EVIDENCE_DIR/logs"

# Stage the exact inputs, then key the build on their content.
STAGE="$(mktemp -d "$CACHE/stage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
PROTOTYPE_FILES=(Kernel.swift PortableSparseCholesky.swift P3ContactMath.swift World.swift probe/AssetAdapter.swift probe/Metrics.swift
  candidate-local-inflation/CandidateLocalInflationAdapter.swift candidate-shared-inflation-reference/SharedInflationAdapter.swift)
STAGED=()
for file in "${PROTOTYPE_FILES[@]}"; do
  name="$(basename "$file")"
  git -C "$ROOT" show "$SOURCE_SHA:data/investigations/rehaul-2026-09/behavior-prototype/$file" > "$STAGE/$name"
  STAGED+=("$name")
done
cp "$HERE/V2SequenceMain.swift" "$STAGE/V2SequenceMain.swift"
STAGED+=(V2SequenceMain.swift)
INPUTS_SHA="$(cd "$STAGE" && shasum -a 256 "${STAGED[@]}" | shasum -a 256 | cut -c1-64)"
SCRATCH="$CACHE/v2-${INPUTS_SHA:0:16}"
if [ ! -x "$SCRATCH/v2-sequence" ]; then
  mkdir -p "$SCRATCH/module-cache"
  for name in "${STAGED[@]}"; do cp "$STAGE/$name" "$SCRATCH/$name"; done
  (cd "$SCRATCH" && swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate "${STAGED[@]}" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/v2-sequence.tmp") && mv "$SCRATCH/v2-sequence.tmp" "$SCRATCH/v2-sequence"
fi
echo "source $SOURCE_SHA, inputs sha256 $INPUTS_SHA, binary $SCRATCH/v2-sequence"

export VECLIB_MAXIMUM_THREADS=1
SCENES=("$@")
[ ${#SCENES[@]} -gt 0 ] || SCENES=(drop throw move squeeze stack inflate lineup)
for scene in "${SCENES[@]}"; do
  "$SCRATCH/v2-sequence" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --scene "$scene" --output "$SEQ_DIR/v2-$scene" --commit "$SOURCE_SHA" --inputs-sha256 "$INPUTS_SHA" > "$SEQ_DIR/v2-$scene.log"
  cp "$SEQ_DIR/v2-$scene.json" "$EVIDENCE_DIR/sequences/v2-$scene.json"
  cp "$SEQ_DIR/v2-$scene.log" "$EVIDENCE_DIR/logs/record-v2-$scene.log"
  echo "$scene: $(tail -1 "$SEQ_DIR/v2-$scene.log")"
done
