#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE_REL="data/investigations/rehaul-2026-09/behavior-prototype"
PROTOTYPE="$ROOT/$PROTOTYPE_REL"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/notes-face-only-contact-2026-09-23"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/notes-face-only-contact-2026-09-23"
SOURCE_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
KERNEL_COMMIT="e47f4354baefc6ebaefa3d531100c38eedb473b3"
PINNED_KERNEL="$SCRATCH/Kernel-e47f435.swift"
RUN_KIND="${1:-}"

mkdir -p "$OUTPUT" "$SCRATCH/module-cache"

compile() {
  local main_source="$1"
  local executable="$2"
  git -C "$ROOT" show "$KERNEL_COMMIT:$PROTOTYPE_REL/Kernel.swift" > "$PINNED_KERNEL"
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$PINNED_KERNEL" \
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
  static)
    compile "$OUTPUT/NotesFaceOnlyContactMain.swift" "$SCRATCH/notes-face-only"
    "$SCRATCH/notes-face-only" --static --assets "$ROOT/Resources/meshes" --output "$OUTPUT/static-results.json" --commit "$SOURCE_COMMIT" | tee "$OUTPUT/static-run.log"
    ;;
  prefix)
    compile "$OUTPUT/NotesFaceOnlyContactMain.swift" "$SCRATCH/notes-face-only"
    "$SCRATCH/notes-face-only" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/prefix-results.json" --failure-output "$OUTPUT/prefix-failure-replay.json" --last-frame 12 --commit "$SOURCE_COMMIT" | tee "$OUTPUT/prefix-run.log"
    ;;
  full)
    compile "$OUTPUT/NotesFaceOnlyContactMain.swift" "$SCRATCH/notes-face-only"
    "$SCRATCH/notes-face-only" --assets "$ROOT/Resources/meshes" --output "$OUTPUT/full-results.json" --failure-output "$OUTPUT/full-failure-replay.json" --last-frame 384 --commit "$SOURCE_COMMIT" | tee "$OUTPUT/full-run.log"
    ;;
  *)
    echo "usage: $0 [static|prefix|full]" >&2
    exit 2
    ;;
esac
