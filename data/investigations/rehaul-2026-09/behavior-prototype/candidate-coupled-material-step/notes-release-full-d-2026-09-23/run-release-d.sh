#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/candidate-coupled-material-step/notes-release-full-d-2026-09-23"
SHARED="$PROTOTYPE/candidate-shared-inflation-reference"
LOCAL_AREA="$PROTOTYPE/candidate-local-inflation"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/notes-release-full-d-2026-09-23"
SOURCE_COMMIT=d183bc4928086bab0aed2925c93e3a7968ae56f1
KERNEL_COMMIT=42215ac3f2b2a36c775535513724ed5e8b1a5524
RUN_KIND="${1:-}"
mkdir -p "$OUTPUT" "$SCRATCH/module-cache"
git -C "$ROOT" show "$KERNEL_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel-270.swift"

swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel-270.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/probe/ProbeMain.swift" \
  "$LOCAL_AREA/CandidateLocalInflationAdapter.swift" \
  "$SHARED/SharedInflationAdapter.swift" \
  "$OUTPUT/NotesReleaseDMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/notes-release-d"

case "$RUN_KIND" in
  prefix) LAST_FRAME=12 ;;
  full) LAST_FRAME=384 ;;
  *) echo "usage: $0 [prefix|full]" >&2; exit 2 ;;
esac
"$SCRATCH/notes-release-d" \
  --assets "$ROOT/Resources/meshes" \
  --mass-input "$OUTPUT/notes-normal-asset-values.json" \
  --output "$OUTPUT/$RUN_KIND-results.json" \
  --failure-output "$OUTPUT/$RUN_KIND-failure-replay.json" \
  --last-frame "$LAST_FRAME" \
  --commit "$SOURCE_COMMIT" | tee "$OUTPUT/$RUN_KIND-run.log"
