#!/bin/bash
# Follow-up of the boundary drag integration (2026-09-25, branch claude/v2-integ-bfd-fix-2026-09-25): the ACD wall hold
# (GD4/GD2, wall-round-normal) and combination (combo) dynamics with the default friction, rerun on the working-tree
# sources at phi_f = 0 (decision 270) and at the World default (BFD, low-speed terms, D_w). The runner is the ACD
# IntegrationDynamicsMain.swift with the --form-share option of spot-check.sh. The phi_f = 0 runs are compared value by
# value with the ACD results-wall-round-normal.ndjson and results-combo.ndjson (compare-results.py); the P3-B
# analyze-hand-dynamics.py (GD2 jitter criteria) and the ACD analyze-integration.py summarize the four runs of wall-combo/.
# Every run writes wall-combo/results-<run>.ndjson line by line and wall-combo/run-<run>.log.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/wall-combo"
PROTOTYPE="$(cd "$HERE/../.." && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-bfd-fix/dynamics"
mkdir -p "$SCRATCH/module-cache" "$OUT"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet HEAD -- "$PROTOTYPE"/*.swift || echo +dirty)"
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
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate "${SOURCES[@]}" "$SCRATCH/IntegrationDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/integration-dynamics"
export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
mu() { awk -v s="$1" 'BEGIN { f = (s > 99 ? 99 : s) / 100.0; printf "%.17g", 0.25 * f / (1.0 - f) }'; }
for run in wall-round-normal-phi0 wall-round-normal combo-phi0 combo; do
  share=(); [[ "$run" == *-phi0 ]] && share=(--form-share 0)
  case "${run%-phi0}" in
    wall-round-normal) args=(--mode wall --shape round --state normal) ;;
    combo) args=(--mode combo) ;;
  esac
  "$SCRATCH/integration-dynamics" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --output "$OUT/results-$run.ndjson" --task P3-INTEG-BFD-FIX --commit "$COMMIT" --balloon-mu "$(mu 80)" --window-mu "$(mu 60)" \
    "${args[@]}" ${share[@]+"${share[@]}"} > "$OUT/run-$run.log" &
done
wait
for run in wall-round-normal-phi0 wall-round-normal combo-phi0 combo; do echo "$run: $(tail -1 "$OUT/run-$run.log")"; done | tee "$OUT/wall-combo.log"
python3 "$ACD/compare-results.py" \
  "wall-round-normal phi_f = 0 vs ACD integration" "$ACD/results-wall-round-normal.ndjson" "$OUT/results-wall-round-normal-phi0.ndjson" \
  "combo phi_f = 0 vs ACD integration" "$ACD/results-combo.ndjson" "$OUT/results-combo-phi0.ndjson" | tee -a "$OUT/wall-combo.log"
python3 "$PROTOTYPE/phase3-p3b-grab-2026-09-24/dynamics/analyze-hand-dynamics.py" "$OUT" > "$OUT/analyze-hand.log"
python3 "$ACD/analyze-integration.py" "$OUT" > "$OUT/analyze-integration.log"
echo "summaries: $OUT/hand-dynamics-summary.json $OUT/integration-summary.json" | tee -a "$OUT/wall-combo.log"
