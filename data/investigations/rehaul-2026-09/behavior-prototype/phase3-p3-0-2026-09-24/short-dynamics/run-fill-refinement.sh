#!/bin/bash
# P3-0 review check (task P3-0-D6): the round fill ramp of run-input-ramp.sh (ramp schedule) at 2, 4, 8, 16 and 32
# substeps, with the committed input work (stored energy only) and with red control R73 (the fill derivative of the whole
# incremental potential, i.e. including the 271 material dissipation). Kernel.swift and World.swift come from
# SOURCE_COMMIT (the working tree when unset); single-threaded Accelerate. The ndjson stay in the scratch directory; the
# summary line of every run is written to fill-refinement.log.
# Usage: [SOURCE_COMMIT=<commit>] run-fill-refinement.sh
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/phase3-p3-0-2026-09-24/short-dynamics"
COMMIT="${SOURCE_COMMIT:-working-tree}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3-0/fill-refinement-$COMMIT"
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/R73"
if [ -n "${SOURCE_COMMIT:-}" ]; then
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/World.swift" > "$SCRATCH/World.swift"
else
  cp "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/World.swift" "$SCRATCH/"
fi
cp "$SCRATCH/World.swift" "$SCRATCH/R73/World.swift"
(cd "$SCRATCH/R73" && patch -s -p1 < "$PROTOTYPE/phase3-p3-0-2026-09-24/math/red-R73.diff")
for variant in committed R73; do
  world="$SCRATCH/World.swift"; if [ "$variant" = R73 ]; then world="$SCRATCH/R73/World.swift"; fi
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$SCRATCH/Kernel.swift" "$world" \
    "$PROTOTYPE/probe/AssetAdapter.swift" \
    "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$OUTPUT/InputRampMain.swift" \
    -module-cache-path "$SCRATCH/module-cache" \
    -o "$SCRATCH/input-ramp-$variant"
done

export VECLIB_MAXIMUM_THREADS=1
echo "commit=$COMMIT task=P3-0-D6 run=fill-ramp" > "$OUTPUT/fill-refinement.log"
for variant in committed R73; do
  for k in 2 4 8 16 32; do
    "$SCRATCH/input-ramp-$variant" \
      --assets "$ROOT/Resources/meshes" \
      --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
      --mode fill --hold 0 --substeps "$k" \
      --output "$SCRATCH/results-fill-ramp-k$k-$variant.ndjson" \
      --task "P3-0-D6" --commit "$COMMIT" > "$SCRATCH/run-fill-ramp-k$k-$variant.log"
    echo "variant=$variant substeps=$k $(tail -1 "$SCRATCH/run-fill-ramp-k$k-$variant.log")" >> "$OUTPUT/fill-refinement.log"
  done
done
cat "$OUTPUT/fill-refinement.log"
