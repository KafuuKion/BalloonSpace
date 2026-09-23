#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/notes-boundary-integrated-contact-2026-09-23"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/notes-boundary-integrated-contact-2026-09-23"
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
  prefix)
    compile "$OUTPUT/NotesBoundaryIntegratedContactMain.swift" "$SCRATCH/notes-boundary-integrated"
    "$SCRATCH/notes-boundary-integrated" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/prefix-results.json" --failure-output "$OUTPUT/prefix-failure-replay.json" --last-frame 12 --commit "$SOURCE_COMMIT" | tee "$OUTPUT/prefix-run.log"
    ;;
  full)
    compile "$OUTPUT/NotesBoundaryIntegratedContactMain.swift" "$SCRATCH/notes-boundary-integrated"
    "$SCRATCH/notes-boundary-integrated" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/full-results.json" --failure-output "$OUTPUT/full-failure-replay.json" --last-frame 384 --commit "$SOURCE_COMMIT" | tee "$OUTPUT/full-run.log"
    ;;
  round-radial)
    compile "$OUTPUT/BoundaryContactRoundRadialMain.swift" "$SCRATCH/radial"
    "$SCRATCH/radial" --compression-only --shape round --assets "$ROOT/Resources/meshes" --output "$OUTPUT/round-radial-results.json" --commit "$SOURCE_COMMIT" | tee "$OUTPUT/round-radial-run.log"
    ;;
  treble-radial)
    compile "$OUTPUT/BoundaryContactRoundRadialMain.swift" "$SCRATCH/radial"
    "$SCRATCH/radial" --compression-only --shape treble --assets "$ROOT/Resources/meshes" --output "$OUTPUT/treble-radial-results.json" --commit "$SOURCE_COMMIT" | tee "$OUTPUT/treble-radial-run.log"
    ;;
  first3)
    compile "$OUTPUT/BoundaryContactFirst3Main.swift" "$SCRATCH/first3"
    "$SCRATCH/first3" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/first3-results.json" --commit "$SOURCE_COMMIT" | tee "$OUTPUT/first3-run.log"
    ;;
  *)
    echo "usage: $0 [prefix|full|round-radial|treble-radial|first3]" >&2
    exit 2
    ;;
esac
