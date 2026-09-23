#!/bin/bash
# I3 dynamic runs: squeeze-release (I3-D8), stacking (I3-D9), seven shapes in three states dropped on the ground (I3-D10),
# seven shapes pushed by a wall into a resting round (I3-D11), loose piles of 1/2/3/5 rounds (I3-D12, cost) and the D2
# rebound protocol over tau and substeps (I3-D13). Kernel.swift and World.swift come from the fixed code commit;
# single-threaded Accelerate. Masses from ../mass (normal-state 1.x construction of every shape).
# Usage: SOURCE_COMMIT=<commit> run-multi-asset.sh <run> [<run> ...]
#   runs: squeeze squeeze-hold0 squeeze-30mm stack drop-<shape>-<state> drop10s-<shape>-<state> push-<shape> cost-<n>
#         rebound-<tau>-<substeps>
# CHORD_ONLY=1 builds World.swift with ../math/red-R41.diff of the same commit (acceptance by the straight chord only,
# the rule before the solver-polyline certificate) and writes to multi-asset/chord-only/; it reproduces the chord
# failures of the fa184f5 runs and re-examines each frozen acceptPathContact piece (chordAnalysis in the failure file).
# OUTPUT_DIR=<dir> writes to multi-asset/<dir>/ instead (reruns at a later code commit, compared with compare-rerun.py).
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
SOURCE="$PROTOTYPE/world-contact-phase2-2026-09-23/multi-asset"
OUTPUT="$SOURCE"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-world-phase2/multi-asset-$SOURCE_COMMIT"
if [ "${CHORD_ONLY:-0}" = 1 ]; then
  OUTPUT="$SOURCE/chord-only"
  SCRATCH="$SCRATCH-chord-only"
fi
[ -z "${OUTPUT_DIR:-}" ] || OUTPUT="$SOURCE/$OUTPUT_DIR"
mkdir -p "$SCRATCH/module-cache" "$OUTPUT"
if [ ! -x "$SCRATCH/multi-asset" ] || [ "$SOURCE/MultiAssetMain.swift" -nt "$SCRATCH/multi-asset" ]; then
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/World.swift" > "$SCRATCH/World.swift"
  if [ "${CHORD_ONLY:-0}" = 1 ]; then
    git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/world-contact-phase2-2026-09-23/math/red-R41.diff" \
      | (cd "$SCRATCH" && patch -s -p1)
  fi
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$SCRATCH/Kernel.swift" "$SCRATCH/World.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" \
    "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$SOURCE/MultiAssetMain.swift" \
    -module-cache-path "$SCRATCH/module-cache" \
    -o "$SCRATCH/multi-asset"
fi

export VECLIB_MAXIMUM_THREADS=1
for run in "$@"; do
    args=()
    case "$run" in
        squeeze) task="I3-D8"; args=(--mode squeeze) ;;
        squeeze-hold0) task="I3-D8"; args=(--mode squeeze --hold 0) ;;
        squeeze-30mm) task="I3-D8"; args=(--mode squeeze --approach 0.030) ;;
        stack) task="I3-D9"; args=(--mode stack) ;;
        drop10s-*) task="I3-D10"; rest="${run#drop10s-}"; state="${rest##*-}"; shape="${rest%-*}"; args=(--mode drop --shape "$shape" --state "$state" --seconds 10) ;;
        drop-*) task="I3-D10"; rest="${run#drop-}"; state="${rest##*-}"; shape="${rest%-*}"; args=(--mode drop --shape "$shape" --state "$state") ;;
        push-*) task="I3-D11"; args=(--mode push --shape "${run#push-}") ;;
        cost-*) task="I3-D12"; args=(--mode cost --count "${run#cost-}") ;;
        rebound-*) task="I3-D13"; rest="${run#rebound-}"; args=(--mode rebound --tau "${rest%-*}" --substeps "${rest##*-}") ;;
        *) echo "unknown run $run"; exit 2 ;;
    esac
    rm -f "$OUTPUT/failure-$run.json"
    "$SCRATCH/multi-asset" \
      --assets "$ROOT/Resources/meshes" \
      --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
      "${args[@]}" \
      --output "$OUTPUT/results-$run.ndjson" \
      --failure-output "$OUTPUT/failure-$run.json" \
      --task "$task" --commit "$SOURCE_COMMIT" > "$OUTPUT/run-$run.log"
    echo "$run: $(tail -1 "$OUTPUT/run-$run.log")"
done
