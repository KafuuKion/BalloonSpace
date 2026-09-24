#!/bin/bash
# Boundary drag addendum A (task BFD-ADD-A, docs/handoff/v2-boundary-drag-design-2026-09-24.md addendum A). Scratch only:
# Kernel.swift, World.swift and the P3-B HandDynamicsMain.swift are taken from SOURCE_COMMIT, the batch-1 bfd-scratch.diff
# and then visc-scratch.diff (the low-speed viscous BFD term a/(2h) [v_n s_n^2 + v_t s_t^2] and the runner flags
# --visc-n/--visc-t) are applied to the copies under $TMPDIR; nothing in the worktree sources changes. Single-threaded
# Accelerate. Every run writes results-<run>.ndjson (gzipped at the end) and run-<run>.log here; analyze-visc.py compares
# them with the batch-1 records (phi_f = 1 without the viscous term, and phi_f = 0, decision 270 only) and writes
# visc-summary.json.
# Usage: SOURCE_COMMIT=<commit> run-visc.sh [run ...]   (default: all runs)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
BP=data/investigations/rehaul-2026-09/behavior-prototype
PROTOTYPE="$ROOT/$BP"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to a commit whose Kernel.swift and World.swift equal d92ca16 (for example 9770cc8)}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-bfd-add-a/$SOURCE_COMMIT"
rm -rf "$SCRATCH/tree"
mkdir -p "$SCRATCH/tree/$BP/phase3-p3b-grab-2026-09-24/dynamics" "$SCRATCH/module-cache"
for file in Kernel.swift World.swift phase3-p3b-grab-2026-09-24/dynamics/HandDynamicsMain.swift; do
  git -C "$ROOT" show "$SOURCE_COMMIT:$BP/$file" > "$SCRATCH/tree/$BP/$file"
done
patch -d "$SCRATCH/tree" -p1 --quiet < "$PROTOTYPE/boundary-drag-b1-2026-09-24/bfd-scratch.diff"
patch -d "$SCRATCH/tree" -p1 --quiet < "$HERE/visc-scratch.diff"
T="$SCRATCH/tree/$BP"
if [ ! -x "$SCRATCH/bfd-visc" ] || [ "$HERE/visc-scratch.diff" -nt "$SCRATCH/bfd-visc" ]; then
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$T/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$T/World.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$T/phase3-p3b-grab-2026-09-24/dynamics/HandDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/bfd-visc"
fi

export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then
  # Chosen coefficients v_n = 0.02, v_t = 0.2 m/s on the batch-1 scenarios; the post-stop spin also for the trade-off
  # candidates (0.02, 0.1), (0.02, 0.3) and (0, 0.2). Also the zero-coefficient reproduction check against batch 1.
  RUNS=(spin-move-round-1.0-v0-0 spin-move-round-1.0-v0.02-0.2 spin-move-notes-1.0-v0.02-0.2
        vane-move-round-1.0-v0.02-0.2 vane-move-notes-1.0-v0.02-0.2 vane-move-round-110deg-v0.02-0.2
        bd1-move-notes-1.0-v0.02-0.2 bd1-move-notes-3.0-v0.02-0.2 bd1-move-round-1.0-v0.02-0.2
        bd4-drop-round-v0.02-0.2 bd4-drop-bunny-v0.02-0.2 bd3-throw-round-1.0-v0.02-0.2 bd3-throw-notes-1.0-v0.02-0.2
        vane-follow-round-1.0-v0.02-0.2 bd7-follow-round-deflated-1.0-v0.02-0.2)
  for c in 0.02-0.1 0.02-0.3 0-0.2; do RUNS+=(spin-move-round-1.0-v$c spin-move-notes-1.0-v$c); done
fi
COMMON=(--assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" --task BFD-ADD-A --commit "$SOURCE_COMMIT+bfd-scratch.diff+visc-scratch.diff" --form-share 1)
run_one() {
  local run="$1"
  local coeff="${run##*-v}"
  local base="${run%-v*}"
  local vn="${coeff%-*}" vt="${coeff#*-}"
  local args=(--visc-n "$vn" --visc-t "$vt")
  case "$base" in
    spin-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    spin-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    vane-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 15 --hold 5 --record-every 4) ;;
    vane-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 15 --hold 5 --record-every 4) ;;
    vane-move-round-110deg) args+=(--mode move --shape round --state normal --speed 1.0 --travel 15 --hold 5 --direction 110 --record-every 4) ;;
    bd1-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0) ;;
    bd1-move-notes-3.0) args+=(--mode move --shape notes --state normal --speed 3.0) ;;
    bd1-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0) ;;
    # 2.5 s so that the bunny also falls 1 m with the viscous term.
    bd4-drop-round) args+=(--mode drop --shape round --state normal --hold 2.5) ;;
    bd4-drop-bunny) args+=(--mode drop --shape bunny --state normal --hold 2.5) ;;
    bd3-throw-round-1.0) args+=(--mode throw --shape round --state normal --speed 1.0 --travel 0.5 --after 2 --gravity 0) ;;
    bd3-throw-notes-1.0) args+=(--mode throw --shape notes --state normal --speed 1.0 --travel 0.5 --after 2 --gravity 0) ;;
    vane-follow-round-1.0) args+=(--mode follow --shape round --state normal --speed 1.0 --travel 5 --hold 5 --record-every 4) ;;
    bd7-follow-round-deflated-1.0) args+=(--mode follow --shape round --state deflated --speed 1.0) ;;
    *) echo "unknown run $run"; return 2 ;;
  esac
  "$SCRATCH/bfd-visc" "${COMMON[@]}" --output "$HERE/results-$run.ndjson" "${args[@]}" > "$HERE/run-$run.log"
  gzip -9 -f "$HERE/results-$run.ndjson"
  echo "$run: $(tail -1 "$HERE/run-$run.log")"
}
# Batches of four (each run is single-threaded; /bin/bash 3.2 has no wait -n). CPU per step is only read as a ratio.
n=0
for run in "${RUNS[@]}"; do
  run_one "$run" &
  n=$((n + 1))
  if [ $((n % 4)) -eq 0 ]; then wait; fi
done
wait
python3 "$HERE/analyze-visc.py" "$HERE" > "$HERE/analyze.log"
echo "summary: $HERE/visc-summary.json"
