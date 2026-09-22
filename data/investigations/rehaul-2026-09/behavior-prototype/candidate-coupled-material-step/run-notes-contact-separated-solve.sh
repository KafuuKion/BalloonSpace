#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/notes-contact-separated-solve"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/notes-contact-separated-solve"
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
  "$OUTPUT/NotesContactSeparatedSolveMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/notes-contact-separated-solve"

case "$RUN_KIND" in
  prefix)
    "$SCRATCH/notes-contact-separated-solve" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/separated-prefix-results.json" --failure-output "$OUTPUT/separated-prefix-failure-replay.json" --last-frame 12 --commit "$SOURCE_COMMIT" | tee "$OUTPUT/separated-prefix-run.log"
    ;;
  full)
    "$SCRATCH/notes-contact-separated-solve" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/separated-full-results.json" --failure-output "$OUTPUT/separated-full-failure-replay.json" --last-frame 384 --commit "$SOURCE_COMMIT" | tee "$OUTPUT/separated-full-run.log"
    ;;
  replay-prefix)
    "$SCRATCH/notes-contact-separated-solve" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/separated-prefix-replay-results.json" --replay-input "$OUTPUT/separated-prefix-failure-replay.json" --commit "$SOURCE_COMMIT" | tee "$OUTPUT/separated-prefix-replay-run.log"
    ;;
  replay-full)
    "$SCRATCH/notes-contact-separated-solve" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/separated-full-replay-results.json" --replay-input "$OUTPUT/separated-full-failure-replay.json" --commit "$SOURCE_COMMIT" | tee "$OUTPUT/separated-full-replay-run.log"
    ;;
  *)
    echo "usage: $0 [prefix|full|replay-prefix|replay-full]" >&2
    exit 2
    ;;
esac
