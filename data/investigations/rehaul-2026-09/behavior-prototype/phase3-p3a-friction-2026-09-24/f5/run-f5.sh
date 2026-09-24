#!/bin/bash
# F5 zero-friction regression (task P3-A-F5): the phase 2 runner GroundHoleMain.swift (unchanged, from the working tree)
# compiled against Kernel.swift, World.swift, P3ContactMath.swift and PortableSparseCholesky.swift of SOURCE_COMMIT, with
# the default (zero) friction, runs the phase 2 D5 (drop, 3 s) and D6 (ground-push) inputs; compare-f5.py compares every
# frame record with the committed phase 2 results (world-contact-phase2-2026-09-23/ground-hole) except the CPU fields.
# Usage: SOURCE_COMMIT=<commit> run-f5.sh
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
HERE="$PROTOTYPE/phase3-p3a-friction-2026-09-24/f5"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3a/f5-$SOURCE_COMMIT"
mkdir -p "$SCRATCH/module-cache"
for file in Kernel.swift World.swift P3ContactMath.swift PortableSparseCholesky.swift; do
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" > "$SCRATCH/$file"
done
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$SCRATCH/PortableSparseCholesky.swift" "$SCRATCH/P3ContactMath.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$PROTOTYPE/world-contact-phase2-2026-09-23/ground-hole/GroundHoleMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/ground-hole"
export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
for mode in drop ground-push; do
  task="P3-A-F5-$mode"
  "$SCRATCH/ground-hole" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --mode "$mode" --output "$HERE/results-$mode.ndjson" --failure-output "$HERE/failure-$mode.json" \
    --task "$task" --commit "$SOURCE_COMMIT" > "$HERE/run-$mode.log"
  echo "$mode: $(tail -1 "$HERE/run-$mode.log")"
done
python3 "$HERE/compare-f5.py" | tee "$HERE/compare-f5.log"
