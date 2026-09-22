#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
SOURCE="$PROTOTYPE/candidate-coupled-material-step/notes-contact-separated-solve"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/notes-contact-distance-precision"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/notes-contact-distance-precision"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
RUN_KIND="${1:-prefix}"

mkdir -p "$OUTPUT" "$SCRATCH/module-cache"
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
  "$SHARED/SharedInflationAdapter.swift" \
  "$SOURCE/NotesContactSeparatedSolveMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/notes-contact-distance-precision"

case "$RUN_KIND" in
  prefix)
    "$SCRATCH/notes-contact-distance-precision" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/prefix-results.json" --failure-output "$OUTPUT/prefix-failure-replay.json" --last-frame 12 --commit "$SOURCE_COMMIT" | tee "$OUTPUT/prefix-run.log"
    ;;
  full)
    "$SCRATCH/notes-contact-distance-precision" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/full-results.json" --failure-output "$OUTPUT/full-failure-replay.json" --last-frame 384 --commit "$SOURCE_COMMIT" | tee "$OUTPUT/full-run.log"
    ;;
  *)
    echo "usage: $0 [prefix|full]" >&2
    exit 2
    ;;
esac
