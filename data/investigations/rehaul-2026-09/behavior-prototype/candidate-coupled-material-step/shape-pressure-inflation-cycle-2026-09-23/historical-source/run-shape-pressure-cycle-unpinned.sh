#!/bin/bash
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUT="$PROTOTYPE/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-shape-pressure-cycle-2026-09-23"
MODE="${1:-}"
SHAPE="${2:-}"
case "$MODE:$SHAPE" in
  static:round|static:treble|prefix:round|prefix:treble|full:round|full:treble) ;;
  *) echo "usage: $0 [static|prefix|full] [round|treble]" >&2; exit 2 ;;
esac
mkdir -p "$SCRATCH/module-cache"
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUT/ShapePressureCycleMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/shape-pressure-cycle"
NAME="$SHAPE-$MODE"
"$SCRATCH/shape-pressure-cycle" --mode "$MODE" --shape "$SHAPE" \
  --assets "$ROOT/Resources/meshes" --domain "$OUT/domain-$SHAPE.json" \
  --output "$OUT/$NAME.json" --failure-output "$OUT/$NAME-first-failure-entry.json" \
  --commit "$(git -C "$ROOT" rev-parse HEAD)" | tee "$OUT/$NAME.log"
