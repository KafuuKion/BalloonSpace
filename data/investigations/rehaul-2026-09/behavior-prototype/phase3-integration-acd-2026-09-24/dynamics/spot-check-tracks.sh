#!/bin/bash
# Spot check of the integration (task P3-INTEG-ACD): one dynamic run of each merged track, built from the integrated World
# sources of SOURCE_COMMIT with that track's own runner and arguments (its other-track features off: no gas registered,
# mu = 0 unless the run sets it, one layer), compared value by value with the track's committed result:
#   P3-A  carry-w60       FrictionMain.swift       --mode carry, ball mu 1.0, window mu 0.375   (phase3-p3a-friction-2026-09-24/dynamic)
#   P3-C1 exclude-rejoin  LayerDynamicsMain.swift  --mode exclude-rejoin                          (phase3-p3c1-layers-2026-09-24/dynamics)
#   P3-D1 grab            GasDynamicsMain.swift    --mode grab                                    (phase3-p3d1-gas-2026-09-24/dynamics)
#   P3-B  wall-round-normal-f0 and ball-f0 of run-integration-dynamics.sh (IntegrationDynamicsMain.swift at mu = 0, run
#         before this script) against the P3-B HandDynamicsMain results (the keys both have)
# Outputs of the three track runs go to the scratch directory; compare-results.py prints one line per run into spot-check.log.
# Usage: SOURCE_COMMIT=<commit> spot-check-tracks.sh
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/phase3-integration-acd-2026-09-24/dynamics"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-acd/spot-$SOURCE_COMMIT"
mkdir -p "$SCRATCH/module-cache"
for file in Kernel.swift World.swift WorldGas.swift P3ContactMath.swift P3GasMediumMath.swift; do
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" > "$SCRATCH/$file"
done
build() {  # build <runner source> <binary>
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$SCRATCH/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/P3ContactMath.swift" "$SCRATCH/P3GasMediumMath.swift" \
    "$SCRATCH/WorldGas.swift" "$SCRATCH/World.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$1" -module-cache-path "$SCRATCH/module-cache" -o "$2"
}
A="$PROTOTYPE/phase3-p3a-friction-2026-09-24/dynamic"
C="$PROTOTYPE/phase3-p3c1-layers-2026-09-24/dynamics"
D="$PROTOTYPE/phase3-p3d1-gas-2026-09-24/dynamics"
B="$PROTOTYPE/phase3-p3b-grab-2026-09-24/dynamics"
build "$A/FrictionMain.swift" "$SCRATCH/friction"
build "$C/LayerDynamicsMain.swift" "$SCRATCH/layer"
build "$D/GasDynamicsMain.swift" "$SCRATCH/gas"
mu() { awk -v s="$1" 'BEGIN { f = (s > 99 ? 99 : s) / 100.0; printf "%.17g", 0.25 * f / (1.0 - f) }'; }
export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
common=(--assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" --commit "$SOURCE_COMMIT")
"$SCRATCH/friction" "${common[@]}" --mode carry --ball-mu "$(mu 80)" --window-mu "$(mu 60)" --output "$SCRATCH/results-carry-w60.ndjson" \
  --failure-output "$SCRATCH/failure-carry-w60.json" --task P3-A-FD1 > "$SCRATCH/run-carry-w60.log" &
"$SCRATCH/layer" "${common[@]}" --mode exclude-rejoin --output "$SCRATCH/results-exclude-rejoin.ndjson" --task P3-C1-LD > "$SCRATCH/run-exclude-rejoin.log" &
"$SCRATCH/gas" "${common[@]}" --mode grab --output "$SCRATCH/results-grab.ndjson" --task P3-D1-GSD > "$SCRATCH/run-grab.log" &
wait
python3 "$OUTPUT/compare-results.py" \
  "P3-A carry-w60" "$A/results-carry-w60.ndjson" "$SCRATCH/results-carry-w60.ndjson" \
  "P3-C1 exclude-rejoin" "$C/results-exclude-rejoin.ndjson" "$SCRATCH/results-exclude-rejoin.ndjson" \
  "P3-D1 grab" "$D/results-grab.ndjson" "$SCRATCH/results-grab.ndjson" \
  "P3-B wall-round-normal (integration runner, mu 0)" "$B/results-wall-round-normal.ndjson" "$OUTPUT/results-wall-round-normal-f0.ndjson" \
  "P3-B ball (integration runner, mu 0)" "$B/results-ball.ndjson" "$OUTPUT/results-ball-f0.ndjson" \
  | tee "$OUTPUT/spot-check.log"
