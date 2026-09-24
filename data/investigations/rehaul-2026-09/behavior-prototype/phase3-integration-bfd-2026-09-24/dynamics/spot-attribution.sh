#!/bin/bash
# Attribution runs of the GD7 ball reading of spot-check.sh (review I2 of task P3-INTEG-BFD): the same runner and scenario
# at two more boundary drag settings between phi_f = 0 and the World default, so the differences of the BFD-on reading
# can be split into the cubic outer ring, the linear low-speed terms and D_w.
#   ball-cubic: phi_f = 1 with v_n = v_t = 0 and k_w = 0 (the BFD cubic term alone);
#   ball-kw0: phi_f = 1 with the default linear terms (0.003, 0.003) m/s and k_w = 0 (everything but D_w).
# The ACD IntegrationDynamicsMain.swift is copied with --form-share (as in spot-check.sh) plus --viscous-speed and
# --rotational-damping, which set BoundaryDragConfiguration.viscousNormalSpeed and viscousTangentialSpeed, and
# rotationalDampingRate. Without the two new options the runner is that of spot-check.sh, so ball-phi0 and ball of
# spot-check.sh are the two ends. analyze-spot.py writes spot-attribution.json over the four runs.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$HERE/../.." && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-bfd/dynamics"
mkdir -p "$SCRATCH/module-cache"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet -- "$PROTOTYPE"/*.swift || echo +dirty)"
ACD="$PROTOTYPE/phase3-integration-acd-2026-09-24/dynamics"
SOURCES=("$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3GasMediumMath.swift"
  "$PROTOTYPE/WorldGas.swift" "$PROTOTYPE/World.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift"
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift")
python3 - "$ACD/IntegrationDynamicsMain.swift" "$SCRATCH/IntegrationDynamicsAttribution.swift" <<'PY'
import sys
text = open(sys.argv[1]).read()
old = "        var configuration = WorldConfiguration()\n"
assert text.count(old) == 1
new = old + ("        // P3-INTEG-BFD: --form-share sets the boundary drag (0: decision 270; omitted: the World default).\n"
             "        if let share = argument(\"--form-share\").flatMap(Double.init) {\n"
             "            configuration.boundaryDrag = share == 0.0 ? .decision270 : BoundaryDragConfiguration(formDragShare: share)\n"
             "        }\n"
             "        // P3-INTEG-BFD review I2: the low-speed terms one by one.\n"
             "        if let speed = argument(\"--viscous-speed\").flatMap(Double.init) {\n"
             "            configuration.boundaryDrag!.viscousNormalSpeed = speed\n"
             "            configuration.boundaryDrag!.viscousTangentialSpeed = speed\n"
             "        }\n"
             "        if let rate = argument(\"--rotational-damping\").flatMap(Double.init) {\n"
             "            configuration.boundaryDrag!.rotationalDampingRate = rate\n"
             "        }\n")
open(sys.argv[2], "w").write(text.replace(old, new))
PY
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate "${SOURCES[@]}" "$SCRATCH/IntegrationDynamicsAttribution.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/integration-dynamics-attribution"
export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
mu() { awk -v s="$1" 'BEGIN { f = (s > 99 ? 99 : s) / 100.0; printf "%.17g", 0.25 * f / (1.0 - f) }'; }
for run in ball-cubic ball-kw0; do
  options=(--rotational-damping 0); [ "$run" = ball-cubic ] && options+=(--viscous-speed 0)
  "$SCRATCH/integration-dynamics-attribution" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --output "$HERE/results-$run.ndjson" --task P3-INTEG-BFD --commit "$COMMIT" --balloon-mu "$(mu 80)" --window-mu "$(mu 60)" --mode ball "${options[@]}" \
    > "$HERE/run-$run.log" &
done
wait
for run in ball-cubic ball-kw0; do echo "$run: $(tail -1 "$HERE/run-$run.log")"; done | tee "$HERE/spot-attribution.log"
python3 "$HERE/analyze-spot.py" "$HERE" spot-attribution.json ball-phi0 ball-cubic ball-kw0 ball | tee -a "$HERE/spot-attribution.log"
