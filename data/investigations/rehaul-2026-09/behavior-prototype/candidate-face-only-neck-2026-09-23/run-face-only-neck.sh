#!/bin/bash
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUT="$PROTOTYPE/candidate-face-only-neck-2026-09-23"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-face-only-neck-2026-09-23"
MODE="${1:-}"
SHAPE="${2:-}"
VARIANT="${3:-}"
case "$MODE:$SHAPE:$VARIANT" in
  static:round:|static:treble:|prefix:round:uniform-face|prefix:round:soft-neck-face|prefix:treble:uniform-face|prefix:treble:soft-neck-face|full:round:uniform-face|full:round:soft-neck-face|full:treble:uniform-face|full:treble:soft-neck-face) ;;
  *) echo "usage: $0 [static|prefix|full] [round|treble] [uniform-face|soft-neck-face for dynamic]" >&2; exit 2 ;;
esac
mkdir -p "$SCRATCH/module-cache"
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$OUT/FaceOnlyNeckMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/face-only-neck"
NAME="$SHAPE-$MODE${VARIANT:+-$VARIANT}"
"$SCRATCH/face-only-neck" --mode "$MODE" --shape "$SHAPE" --variant "$VARIANT" \
  --assets "$ROOT/Resources/meshes" --domain "$OUT/domain-$SHAPE.json" \
  --output "$OUT/$NAME.json" --failure-output "$OUT/$NAME-first-failure-entry.json" \
  --commit "$(git -C "$ROOT" rev-parse HEAD)" | tee "$OUT/$NAME.log"
