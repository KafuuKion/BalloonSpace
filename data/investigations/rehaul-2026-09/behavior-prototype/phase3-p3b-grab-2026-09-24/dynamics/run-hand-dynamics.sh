#!/bin/bash
# P3-B hand dynamics (task P3-B-GD, design B.4 GD1-GD7; GD7 with mu = 0 because friction is another track, GD8 needs the
# liquid). Kernel.swift, World.swift and P3ContactMath.swift come from SOURCE_COMMIT; single-threaded Accelerate. Every
# run writes results-<run>.ndjson line by line (one record per piece) and run-<run>.log; analyze-hand-dynamics.py writes
# hand-dynamics-summary.json.
# Usage: SOURCE_COMMIT=<commit> run-hand-dynamics.sh [run ...]   (default: all runs)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/phase3-p3b-grab-2026-09-24/dynamics"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3b/dynamics-$SOURCE_COMMIT"
mkdir -p "$SCRATCH/module-cache"
for file in Kernel.swift World.swift P3ContactMath.swift; do
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" > "$SCRATCH/$file"
done
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/P3ContactMath.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/HandDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/hand-dynamics"

export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then
  RUNS=(follow-round-normal-0.3 follow-round-normal-1.0 follow-round-normal-1.0-frame still-round-normal wall-round-normal
        throw-round-normal follow-round-deflated-0.3 follow-round-deflated-1.0 follow-notes-deflated-0.3 follow-notes-deflated-1.0
        move-notes-normal-1.0 ball)
fi
for run in "${RUNS[@]}"; do
  args=()
  case "$run" in
    follow-*-frame) rest="${run#follow-}"; rest="${rest%-frame}"; args=(--mode follow --shape "${rest%%-*}" --state "$(echo "$rest" | cut -d- -f2)" --speed "${rest##*-}" --frame 1) ;;
    follow-*) rest="${run#follow-}"; args=(--mode follow --shape "${rest%%-*}" --state "$(echo "$rest" | cut -d- -f2)" --speed "${rest##*-}") ;;
    move-*) rest="${run#move-}"; args=(--mode move --shape "${rest%%-*}" --state "$(echo "$rest" | cut -d- -f2)" --speed "${rest##*-}") ;;
    still-*|wall-*|throw-*) mode="${run%%-*}"; rest="${run#*-}"; args=(--mode "$mode" --shape "${rest%%-*}" --state "${rest#*-}") ;;
    ball) args=(--mode ball) ;;
    *) echo "unknown run $run"; exit 2 ;;
  esac
  "$SCRATCH/hand-dynamics" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --output "$OUTPUT/results-$run.ndjson" --task "P3-B-GD" --commit "$SOURCE_COMMIT" "${args[@]}" > "$OUTPUT/run-$run.log"
  echo "$run: $(tail -1 "$OUTPUT/run-$run.log")"
done
python3 "$OUTPUT/analyze-hand-dynamics.py" "$OUTPUT" > "$OUTPUT/analyze.log"
echo "summary: $OUTPUT/hand-dynamics-summary.json"
