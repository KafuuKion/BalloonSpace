#!/bin/bash
# 2.x preview sequences, second batch (task V2-PREVIEW2). Every data-prototype input (Kernel.swift, World.swift,
# WorldGas.swift, P3ContactMath.swift, P3GasMediumMath.swift, PortableSparseCholesky.swift, probe/AssetAdapter.swift,
# probe/Metrics.swift and the two inflation adapters) is taken from SOURCE_COMMIT (default d3dbe8b: P3-A friction, P3-C1
# layers, P3-D1 gas and the SSF-Q67 batch; no boundary drag), resolved to its full SHA once; the recorder driver
# V2SequenceMain.swift comes from the working tree, the SSF-Q67 assets from SOURCE_COMMIT too (staged, hashed into the
# manifest). The binary is cached under a SHA-256 of all staged source files, so a moving ref or an edited driver never
# reuses a stale build. Single-threaded Accelerate. Each scene writes <SEQ_DIR>/v2-<scene>.json (manifest), .bin (float32
# frames), .readings.ndjson (gas, area row and hand readings per frame) and a log; manifest, readings and log are copied
# to EVIDENCE_DIR/sequences and EVIDENCE_DIR/logs (default this directory).
# Usage: [SOURCE_COMMIT=<commit>] [SEQ_DIR=<dir>] [EVIDENCE_DIR=<dir>] record-v2.sh [scene ...]   (default: all scenes)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
HERE="$PROTOTYPE/preview-2026-09-25"
SOURCE_SHA="$(git -C "$ROOT" rev-parse --verify "${SOURCE_COMMIT:-d3dbe8b}^{commit}")"
CACHE="${TMPDIR:-/tmp}/bs-preview-2026-09-25"
SEQ_DIR="${SEQ_DIR:-$CACHE/seq}"
EVIDENCE_DIR="${EVIDENCE_DIR:-$HERE}"
mkdir -p "$CACHE" "$SEQ_DIR" "$EVIDENCE_DIR/sequences" "$EVIDENCE_DIR/logs"

# Stage the exact inputs, then key the build on their content.
STAGE="$(mktemp -d "$CACHE/stage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
PROTOTYPE_FILES=(Kernel.swift PortableSparseCholesky.swift P3ContactMath.swift P3GasMediumMath.swift WorldGas.swift World.swift
  probe/AssetAdapter.swift probe/Metrics.swift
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
  (cd "$SCRATCH" && swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate -parse-as-library "${STAGED[@]}" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/v2-sequence.tmp") && mv "$SCRATCH/v2-sequence.tmp" "$SCRATCH/v2-sequence"
fi
# The SSF-Q67 assets of the same commit.
ASSETS="$CACHE/assets-${SOURCE_SHA:0:12}"
if [ ! -d "$ASSETS" ]; then
  mkdir -p "$ASSETS.tmp"
  for shape in round notes; do
    git -C "$ROOT" show "$SOURCE_SHA:data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets/$shape.balloonmesh" > "$ASSETS.tmp/$shape.balloonmesh"
  done
  mv "$ASSETS.tmp" "$ASSETS"
fi
echo "source $SOURCE_SHA, inputs sha256 $INPUTS_SHA, binary $SCRATCH/v2-sequence, assets $ASSETS"

export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
SCENES=("$@")
[ ${#SCENES[@]} -gt 0 ] || SCENES=(squeeze squeeze-mu0 squeeze-max inflate)
for scene in "${SCENES[@]}"; do
  "$SCRATCH/v2-sequence" --assets "$ASSETS" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --scene "$scene" --output "$SEQ_DIR/v2-$scene" --commit "$SOURCE_SHA" --inputs-sha256 "$INPUTS_SHA" > "$SEQ_DIR/v2-$scene.log"
  cp "$SEQ_DIR/v2-$scene.json" "$EVIDENCE_DIR/sequences/v2-$scene.json"
  cp "$SEQ_DIR/v2-$scene.readings.ndjson" "$EVIDENCE_DIR/sequences/v2-$scene.readings.ndjson"
  cp "$SEQ_DIR/v2-$scene.log" "$EVIDENCE_DIR/logs/record-v2-$scene.log"
  echo "$scene: $(tail -1 "$SEQ_DIR/v2-$scene.log")"
done
