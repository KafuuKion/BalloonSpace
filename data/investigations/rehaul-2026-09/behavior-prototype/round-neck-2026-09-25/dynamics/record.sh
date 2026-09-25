#!/bin/bash
# Round-neck batch (RN-2026-09-25): dynamic inflate preview of one round, copied from preview-2026-09-25/record-v2.sh.
# The data-prototype inputs (Kernel.swift, World.swift, WorldGas.swift, P3ContactMath.swift, P3GasMediumMath.swift,
# PortableSparseCholesky.swift, probe/AssetAdapter.swift, probe/Metrics.swift and the two inflation adapters) are taken
# from SOURCE_COMMIT (default 84be7d4, main with P3-A friction, P3-C1 layers, P3-D1 gas, boundary drag and the Q62
# rotation settings), the recorder RNSequenceMain.swift from this directory; the binary is cached under the SHA-256 of the
# staged sources. Two runs of the scene inflate-round with the same protocol and camera:
#   current   ssf-q67-2026-09-25/assets/round.balloonmesh, masses world-contact-phase2-2026-09-23/mass (the second batch)
#   <combo>   assets/<combo>/round.balloonmesh, masses dynamics/mass/<combo> (make_mass.py)
# Output: SEQ_DIR/rn-<tag>.{json,bin,readings.ndjson,log}; manifest, readings and log are copied to sequences/ and logs/.
# Usage: [SOURCE_COMMIT=<commit>] [SEQ_DIR=<dir>] [COMBO=B1-L17] record.sh
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
HERE="$PROTOTYPE/round-neck-2026-09-25/dynamics"
SOURCE_SHA="$(git -C "$ROOT" rev-parse --verify "${SOURCE_COMMIT:-84be7d4}^{commit}")"
COMBO="${COMBO:-B1-L17}"
CACHE="${TMPDIR:-/tmp}/rn-2026-09-25"
SEQ_DIR="${SEQ_DIR:-$CACHE/seq}"
mkdir -p "$CACHE" "$SEQ_DIR" "$HERE/sequences" "$HERE/logs"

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
cp "$HERE/RNSequenceMain.swift" "$STAGE/RNSequenceMain.swift"
STAGED+=(RNSequenceMain.swift)
INPUTS_SHA="$(cd "$STAGE" && shasum -a 256 "${STAGED[@]}" | shasum -a 256 | cut -c1-64)"
SCRATCH="$CACHE/v2-${INPUTS_SHA:0:16}"
if [ ! -x "$SCRATCH/rn-sequence" ]; then
  mkdir -p "$SCRATCH/module-cache"
  for name in "${STAGED[@]}"; do cp "$STAGE/$name" "$SCRATCH/$name"; done
  (cd "$SCRATCH" && swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate -parse-as-library "${STAGED[@]}" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/rn-sequence.tmp") && mv "$SCRATCH/rn-sequence.tmp" "$SCRATCH/rn-sequence"
fi
echo "source $SOURCE_SHA, inputs sha256 $INPUTS_SHA, binary $SCRATCH/rn-sequence"

export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
run() {  # tag assets-dir mass-dir label
  "$SCRATCH/rn-sequence" --assets "$2" --mass-dir "$3" --scene inflate-round --asset-label "$4" --output "$SEQ_DIR/rn-$1" \
    --commit "$SOURCE_SHA" --inputs-sha256 "$INPUTS_SHA" > "$SEQ_DIR/rn-$1.log"
  cp "$SEQ_DIR/rn-$1.json" "$HERE/sequences/rn-$1.json"
  cp "$SEQ_DIR/rn-$1.readings.ndjson" "$HERE/sequences/rn-$1.readings.ndjson"
  cp "$SEQ_DIR/rn-$1.log" "$HERE/logs/record-rn-$1.log"
  echo "$1: $(tail -1 "$SEQ_DIR/rn-$1.log")"
}
run current "$PROTOTYPE/ssf-q67-2026-09-25/assets" "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" "当前SSF-Q67 round"
run "$COMBO" "$PROTOTYPE/round-neck-2026-09-25/assets/$COMBO" "$HERE/mass/$COMBO" "新颈部候选$COMBO"
