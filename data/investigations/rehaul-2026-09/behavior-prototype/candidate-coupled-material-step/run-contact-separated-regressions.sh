#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/notes-contact-separated-solve/regressions"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
RADIAL_SOURCE="$PROTOTYPE/candidate-coupled-material-step/compression-material-round-radial/CompressionRoundRadialMain.swift"
FIRST3_SOURCE="$PROTOTYPE/candidate-coupled-material-step/compression-material-first3/CompressionFirst3Main.swift"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/contact-separated-regressions"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
RUN_KIND="${1:-}"

mkdir -p "$OUTPUT" "$SCRATCH/module-cache"

compile() {
  local main_source="$1"
  local executable="$2"
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" \
    "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/probe/ProbeOutput.swift" \
    "$PROTOTYPE/probe/ProbeMain.swift" \
    "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
    "$SHARED/SharedInflationAdapter.swift" \
    "$main_source" \
    -module-cache-path "$SCRATCH/module-cache" \
    -o "$executable"
}

case "$RUN_KIND" in
  round-radial)
    compile "$RADIAL_SOURCE" "$SCRATCH/radial"
    "$SCRATCH/radial" --compression-only --shape round --assets "$ROOT/Resources/meshes" --output "$OUTPUT/round-radial-results.json" --commit "$SOURCE_COMMIT" | tee "$OUTPUT/round-radial-run.log"
    ;;
  treble-radial)
    compile "$RADIAL_SOURCE" "$SCRATCH/radial"
    "$SCRATCH/radial" --compression-only --shape treble --assets "$ROOT/Resources/meshes" --output "$OUTPUT/treble-radial-results.json" --commit "$SOURCE_COMMIT" | tee "$OUTPUT/treble-radial-run.log"
    ;;
  first3)
    compile "$FIRST3_SOURCE" "$SCRATCH/first3"
    "$SCRATCH/first3" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/first3-results.json" --commit "$SOURCE_COMMIT" | tee "$OUTPUT/first3-run.log"
    ;;
  *)
    echo "usage: $0 [round-radial|treble-radial|first3]" >&2
    exit 2
    ;;
esac
