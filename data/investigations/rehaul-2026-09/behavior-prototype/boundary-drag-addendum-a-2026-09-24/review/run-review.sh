#!/bin/bash
# Boundary drag addendum A, review X1/X2 (task BFD-ADD-A-REV). Scratch only: Kernel.swift, World.swift and the P3-B
# HandDynamicsMain.swift from SOURCE_COMMIT, then the batch-1 bfd-scratch.diff, the addendum visc-scratch.diff and
# rot-scratch.diff (rigid-rotation drag D_w = phi_f k_w I0/(2h) q^2 as one dense low-rank row, runner flags --rot-damp,
# --rot-row 0|1, --gravity-scale and --hand move for a released move hand) are applied to copies under $TMPDIR; the
# worktree sources do not change. Single-threaded Accelerate. Run names are <scenario>__<coefficients>, the
# coefficients one of
#   f0                     decision 270 only (phi_f = 0)
#   bfd                    BFD without the low-speed terms (batch 1)
#   n<vn>_<vt>_<kw>        BFD with v_n, v_t (m/s) and k_w (1/s); suffix _norow drops the D_w row (Hessian omitted,
#                          gradient on the K0 side)
# Every run writes results-<run>.ndjson (gzipped at the end) and run-<run>.log here; analyze-review.py writes
# review-summary.json and analyze-review.log.
# Usage: SOURCE_COMMIT=<commit> run-review.sh [run ...]   (default: all runs)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ADD="$(cd "$HERE/.." && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
BP=data/investigations/rehaul-2026-09/behavior-prototype
PROTOTYPE="$ROOT/$BP"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to a commit whose Kernel.swift and World.swift equal d92ca16 (for example 9770cc8)}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-bfd-add-a-rev/$SOURCE_COMMIT"
rm -rf "$SCRATCH/tree"
mkdir -p "$SCRATCH/tree/$BP/phase3-p3b-grab-2026-09-24/dynamics" "$SCRATCH/module-cache"
for file in Kernel.swift World.swift phase3-p3b-grab-2026-09-24/dynamics/HandDynamicsMain.swift; do
  git -C "$ROOT" show "$SOURCE_COMMIT:$BP/$file" > "$SCRATCH/tree/$BP/$file"
done
patch -d "$SCRATCH/tree" -p1 --quiet < "$PROTOTYPE/boundary-drag-b1-2026-09-24/bfd-scratch.diff"
patch -d "$SCRATCH/tree" -p1 --quiet < "$ADD/visc-scratch.diff"
patch -d "$SCRATCH/tree" -p1 --quiet < "$ADD/rot-scratch.diff"
T="$SCRATCH/tree/$BP"
if [ ! -x "$SCRATCH/bfd-rot" ] || [ "$ADD/rot-scratch.diff" -nt "$SCRATCH/bfd-rot" ]; then
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$T/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$T/World.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$T/phase3-p3b-grab-2026-09-24/dynamics/HandDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/bfd-rot"
fi

export VECLIB_MAXIMUM_THREADS=1
CH=n0.003_0.003_0.6
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then
  RUNS=(spin-move-round-1.0__bfd)
  for c in n0.003_0.003_0.5 $CH; do RUNS+=(spin-move-round-1.0__$c spin-move-notes-1.0__$c); done
  for s in spin-move-round-deflated-1.0 spin-move-notes-deflated-1.0 throwspin-round-deflated-1.0 throwspin-notes-deflated-1.0; do
    for c in bfd n0.02_0.2_0 n0.003_0.003_0.5 $CH; do RUNS+=(${s}__${c}); done
  done
  for s in vane-move-round-1.0 vane-move-notes-1.0 vane-move-round-110deg bd1-move-notes-1.0 bd1-move-notes-3.0 bd1-move-round-1.0 \
           bd4-drop-round bd4-drop-bunny bd3-throw-round-1.0 bd3-throw-notes-1.0 vane-follow-round-1.0 bd7-follow-round-deflated-1.0; do
    RUNS+=(${s}__${CH})
  done
  for s in glide-round-0.1 glide-round-0.3 glide-notes-0.3 neutral-round-0.3 neutral-round-0.1; do
    for c in f0 bfd n0.02_0.2_0 $CH; do RUNS+=(${s}__${c}); done
  done
  for s in spin-move-round-1.0 vane-move-round-1.0 bd1-move-round-1.0; do RUNS+=(${s}__${CH}_norow); done
fi
COMMON=(--assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" --task BFD-ADD-A-REV --commit "$SOURCE_COMMIT+bfd-scratch.diff+visc-scratch.diff+rot-scratch.diff")
run_one() {
  local run="$1"
  local base="${run%%__*}" coeff="${run#*__}"
  local args=()
  case "$coeff" in
    f0) args+=(--form-share 0) ;;
    bfd) args+=(--form-share 1) ;;
    n*) local c="${coeff#n}"; local row=1
        if [[ "$c" == *_norow ]]; then row=0; c="${c%_norow}"; fi
        IFS=_ read -r vn vt kw <<< "$c"
        args+=(--form-share 1 --visc-n "$vn" --visc-t "$vt" --rot-damp "$kw" --rot-row "$row") ;;
    *) echo "unknown coefficients $coeff"; return 2 ;;
  esac
  case "$base" in
    spin-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    spin-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    spin-move-notes-deflated-1.0) args+=(--mode move --shape notes --state deflated --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    spin-move-round-deflated-1.0) args+=(--mode move --shape round --state deflated --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    # Grab the top vertex, move 0.5 m at 1 m/s, release and watch 10 s without gravity (post-release spin).
    throwspin-notes-deflated-1.0) args+=(--mode throw --shape notes --state deflated --speed 1.0 --travel 0.5 --after 10 --gravity 0 --record-every 4) ;;
    throwspin-round-deflated-1.0) args+=(--mode throw --shape round --state deflated --speed 1.0 --travel 0.5 --after 10 --gravity 0 --record-every 4) ;;
    vane-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 15 --hold 5 --record-every 4) ;;
    vane-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 15 --hold 5 --record-every 4) ;;
    vane-move-round-110deg) args+=(--mode move --shape round --state normal --speed 1.0 --travel 15 --hold 5 --direction 110 --record-every 4) ;;
    bd1-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0) ;;
    bd1-move-notes-3.0) args+=(--mode move --shape notes --state normal --speed 3.0) ;;
    bd1-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0) ;;
    bd4-drop-round) args+=(--mode drop --shape round --state normal --hold 2.5) ;;
    bd4-drop-bunny) args+=(--mode drop --shape bunny --state normal --hold 2.5) ;;
    bd3-throw-round-1.0) args+=(--mode throw --shape round --state normal --speed 1.0 --travel 0.5 --after 2 --gravity 0) ;;
    bd3-throw-notes-1.0) args+=(--mode throw --shape notes --state normal --speed 1.0 --travel 0.5 --after 2 --gravity 0) ;;
    vane-follow-round-1.0) args+=(--mode follow --shape round --state normal --speed 1.0 --travel 5 --hold 5 --record-every 4) ;;
    bd7-follow-round-deflated-1.0) args+=(--mode follow --shape round --state deflated --speed 1.0) ;;
    # Low-speed push and glide without gravity: the move hand (mass centroid) pushes 0.5 s at the push speed, releases,
    # 5 s of glide (--hand move keeps the pendulum of a top-vertex grab out of the release speed).
    glide-round-0.1) args+=(--mode throw --hand move --shape round --state normal --speed 0.1 --travel 0.05 --after 5 --gravity 0 --record-every 4) ;;
    glide-round-0.3) args+=(--mode throw --hand move --shape round --state normal --speed 0.3 --travel 0.15 --after 5 --gravity 0 --record-every 4) ;;
    glide-notes-0.3) args+=(--mode throw --hand move --shape notes --state normal --speed 0.3 --travel 0.15 --after 5 --gravity 0 --record-every 4) ;;
    # Near-neutral buoyancy: gravity scaled so that the decision-270 terminal speed of round is 0.3 or 0.1 m/s,
    # s = V0^2 (C/M) / (ratio g) with C/M = 0.6790 and ratio 0.116963.
    neutral-round-0.3) args+=(--mode drop --shape round --state normal --hold 20 --gravity-scale 0.053281 --record-every 4) ;;
    neutral-round-0.1) args+=(--mode drop --shape round --state normal --hold 40 --gravity-scale 0.0059201 --record-every 8) ;;
    *) echo "unknown run $run"; return 2 ;;
  esac
  "$SCRATCH/bfd-rot" "${COMMON[@]}" --output "$HERE/results-$run.ndjson" "${args[@]}" > "$HERE/run-$run.log"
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
python3 "$HERE/analyze-review.py" "$HERE" > "$HERE/analyze-review.log"
echo "summary: $HERE/review-summary.json"
