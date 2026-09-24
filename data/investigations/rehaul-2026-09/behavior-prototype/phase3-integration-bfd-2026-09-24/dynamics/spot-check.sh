#!/bin/bash
# Dynamic spot checks of the boundary drag integration (task P3-INTEG-BFD): one boundary drag run and one ACD integration
# run on the merged working-tree sources (Kernel, World, WorldGas, P3ContactMath, P3GasMediumMath), single-threaded
# Accelerate, then a value-by-value comparison with the original branch results (compare-results.py of the ACD
# integration: exact JSON text of every shared key except run-identifying and CPU timing keys).
#   bd12-spin-move-round-1.0__def: BD12 of the boundary drag branch (round moved 0.5 m at 1 m/s, then held 10 s, World
#     default drag), its HandDynamicsMain.swift unchanged; compared with its results-spin-move-round-1.0__def.ndjson.gz.
#   ball-phi0: GD7 with the default friction of the ACD integration (IntegrationDynamicsMain.swift copied with one added
#     option --form-share, which sets WorldConfiguration.boundaryDrag; the ACD runner predates it, so on the merged
#     sources it would run with the World default phi_f = 1), at phi_f = 0; compared with the ACD results-ball.ndjson.
#   ball: the same at the World default (BFD, low-speed terms, D_w), the reading of the combination.
# analyze-spot.py writes spot-summary.json. Every run writes results-<run>.ndjson and run-<run>.log here.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$HERE/../.." && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-bfd/dynamics"
mkdir -p "$SCRATCH/module-cache"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet -- "$PROTOTYPE"/*.swift || echo +dirty)"
BFD="$PROTOTYPE/boundary-drag-impl-2026-09-24/dynamics"
ACD="$PROTOTYPE/phase3-integration-acd-2026-09-24/dynamics"
SOURCES=("$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3GasMediumMath.swift"
  "$PROTOTYPE/WorldGas.swift" "$PROTOTYPE/World.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift"
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift")
python3 - "$ACD/IntegrationDynamicsMain.swift" "$SCRATCH/IntegrationDynamicsMain.swift" <<'PY'
import sys
text = open(sys.argv[1]).read()
old = "        var configuration = WorldConfiguration()\n"
assert text.count(old) == 1
new = old + ("        // P3-INTEG-BFD: --form-share sets the boundary drag (0: decision 270; omitted: the World default).\n"
             "        if let share = argument(\"--form-share\").flatMap(Double.init) {\n"
             "            configuration.boundaryDrag = share == 0.0 ? .decision270 : BoundaryDragConfiguration(formDragShare: share)\n"
             "        }\n")
open(sys.argv[2], "w").write(text.replace(old, new))
PY
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate "${SOURCES[@]}" "$BFD/HandDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/hand-dynamics"
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate "${SOURCES[@]}" "$SCRATCH/IntegrationDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/integration-dynamics"
export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
mu() { awk -v s="$1" 'BEGIN { f = (s > 99 ? 99 : s) / 100.0; printf "%.17g", 0.25 * f / (1.0 - f) }'; }
"$SCRATCH/hand-dynamics" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" --task P3-INTEG-BFD --commit "$COMMIT" \
  --output "$HERE/results-bd12-spin-move-round-1.0__def.ndjson" --form-share 1 --mode move --shape round --state normal --speed 1.0 --travel 0.5 --hold 10 --record-every 4 \
  > "$HERE/run-bd12-spin-move-round-1.0__def.log" &
for run in ball-phi0 ball; do
  share=(); [ "$run" = ball-phi0 ] && share=(--form-share 0)
  "$SCRATCH/integration-dynamics" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --output "$HERE/results-$run.ndjson" --task P3-INTEG-BFD --commit "$COMMIT" --balloon-mu "$(mu 80)" --window-mu "$(mu 60)" --mode ball ${share[@]+"${share[@]}"} \
    > "$HERE/run-$run.log" &
done
wait
for run in bd12-spin-move-round-1.0__def ball-phi0 ball; do echo "$run: $(tail -1 "$HERE/run-$run.log")"; done
gunzip -c "$BFD/results-spin-move-round-1.0__def.ndjson.gz" > "$SCRATCH/bfd-spin-move-round-1.0__def.ndjson"
python3 "$ACD/compare-results.py" \
  "BD12 spin-move-round-1.0__def vs boundary drag branch" "$SCRATCH/bfd-spin-move-round-1.0__def.ndjson" "$HERE/results-bd12-spin-move-round-1.0__def.ndjson" \
  "GD7 ball phi_f = 0 vs ACD integration" "$ACD/results-ball.ndjson" "$HERE/results-ball-phi0.ndjson" | tee "$HERE/spot-check.log"
python3 "$HERE/analyze-spot.py" "$HERE" | tee -a "$HERE/spot-check.log"
