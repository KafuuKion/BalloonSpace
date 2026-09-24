#!/bin/bash
# Boundary drag implementation dynamics (task BFD-IMPL): the batch 1 and addendum A scenarios on the formal
# implementation of the working tree (Kernel.swift, World.swift), single-threaded Accelerate, four runs at a time.
# Run names are <scenario>__<coefficients>[__<settings>]:
#   coefficients  f0   decision 270 only (phi_f = 0)
#                 bfd  BFD without the low-speed terms (v_n = v_t = 0, k_w = 0; batch 1)
#                 def  the World default (phi_f = 1, v_n = v_t = 0.003 m/s, k_w = 0.6/s)
#                 iso25  phi_f = 0.75 (phi_iso = 0.25) with the default low-speed terms
#   settings      lm   "拖移过程中允许气球旋转" off (move locked), lg "抓取时允许气球自转" off (grab locked),
#                 tg   both off from 1 s to 6 s, l0 (spin mode) lambda = 0, t0 (spin mode) tau = 0, l0t0 both
# Every run writes results-<run>.ndjson (gzipped) and run-<run>.log here; BD5 (notes release, NotesReleaseMain.swift)
# writes bd5-<group>.json and run-bd5-<group>.log. analyze-dynamics.py writes dynamics-summary.json and analyze.log.
# Usage: run-dynamics.sh [run ...]   (default: all runs; about 6 minutes on this machine plus 2 minutes of compilation)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$HERE/../.." && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-bfd-impl/dynamics"
mkdir -p "$SCRATCH/module-cache"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet -- "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/World.swift" || echo +dirty)"
COMMON_SOURCES=("$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift"
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift")
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate "${COMMON_SOURCES[@]}" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/World.swift" \
  "$HERE/HandDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/hand-dynamics"
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate "${COMMON_SOURCES[@]}" "$HERE/NotesReleaseMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/notes-release"
export VECLIB_MAXIMUM_THREADS=1

RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then
  for s in bd1-move-notes-1.0 bd1-move-notes-3.0 bd1-move-round-1.0; do RUNS+=(${s}__f0 ${s}__def ${s}__def__lm); done
  for s in bd2-follow-round-0.3 bd2-follow-round-1.0 vane-follow-round-1.0; do RUNS+=(${s}__f0 ${s}__def); done
  for s in bd3-throw-round-1.0 bd3-throw-notes-1.0 bd3-throw-round-3.0 bd3-throw-notes-3.0 bd4-drop-round bd4-drop-bunny \
           bd7-follow-round-deflated-1.0 bd7-follow-notes-deflated-1.0 bd7-drop-round-deflated; do RUNS+=(${s}__f0 ${s}__def); done
  for s in spin-move-round-1.0 spin-move-notes-1.0 spin-move-round-deflated-1.0 spin-move-notes-deflated-1.0; do RUNS+=(${s}__def ${s}__def__lm); done
  RUNS+=(spin-move-round-1.0__bfd spinrel-move-round-1.0__def__lm spinrel-move-notes-1.0__def__lm spin-move-round-0.3__def spin-move-round-3.0__def)
  RUNS+=(spinrel0g-move-round-1.0__def__lm spinrel0g-move-notes-1.0__def__lm)
  RUNS+=(throwspin-round-deflated-1.0__def throwspin-notes-deflated-1.0__def)
  for s in vane-move-round-1.0 vane-move-round-110deg vane-move-notes-1.0 move-round-3.0 move-notes-3.0; do RUNS+=(${s}__def ${s}__def__lm); done
  RUNS+=(vane-move-heart-0.3__def vane-move-treble-0.3__def vane-move-round-1.0__def__tg)
  for s in ramp-follow-round-1.0 ramp-follow-notes-1.0 side-hold-round side-hold-notes; do RUNS+=(${s}__def ${s}__def__lg); done
  RUNS+=(step-follow-round-1.0__def__lg)
  for s in glide-round-0.1 glide-round-0.3 glide-notes-0.3 neutral-round-0.3 neutral-round-0.1; do RUNS+=(${s}__f0 ${s}__bfd ${s}__def); done
  for s in rel-notes-1.0; do RUNS+=(${s}__f0 ${s}__def ${s}__iso25); done
  for r in 0.1 0.25; do
    for c in def bfd; do RUNS+=(spin-bunny-${r}__${c} spin-bunny-${r}__${c}__l0 spin-bunny-${r}__${c}__t0); done
  done
  RUNS+=(spin-bunny-0__def spin-bunny-0__def__l0 spin-bunny-0__def__t0 spin-bunny-0__bfd spin-bunny-0__bfd__l0 spin-bunny-0__bfd__t0)
  RUNS+=(spin-bunny-0__bfd__l0t0 spin-bunny-0.1__bfd__l0t0 spin-bunny-0.25__bfd__l0t0)
  RUNS+=(bd5-f0-tau0 bd5-f0-tau0.04 bd5-def-tau0 bd5-def-tau0.04)
  for s in gd5-throw-round gd7-ball; do RUNS+=(${s}__f0 ${s}__def); done
  RUNS+=(bd8-collide__f0 bd8-collide__def bd8-collide-nodrag__def)
fi
COMMON=(--assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" --task BFD-IMPL --commit "$COMMIT")
run_one() {
  local run="$1"
  if [[ "$run" == bd5-* ]]; then
    local group="${run#bd5-}"
    local coeff="${group%%-tau*}" tau="${group#*-tau}"
    local share=1; [ "$coeff" = f0 ] && share=0
    "$SCRATCH/notes-release" --assets "$ROOT/Resources/meshes" \
      --mass-input "$PROTOTYPE/candidate-coupled-material-step/notes-objective-material-dissipation-full-2026-09-23/input/notes-normal-asset-values.json" \
      --output "$HERE/$run.json" --form-share "$share" --tau "$tau" > "$HERE/run-$run.log"
    echo "$run: $(tail -1 "$HERE/run-$run.log")"
    return
  fi
  local base="${run%%__*}" rest="${run#*__}"
  local coeff="${rest%%__*}" settings=""
  [[ "$rest" == *__* ]] && settings="${rest#*__}"
  local args=()
  case "$coeff" in
    f0) args+=(--form-share 0) ;;
    bfd) args+=(--form-share 1 --visc-n 0 --visc-t 0 --rot-damp 0) ;;
    def) args+=(--form-share 1) ;;
    iso25) args+=(--form-share 0.75) ;;
    *) echo "unknown coefficients $coeff"; return 2 ;;
  esac
  case "$settings" in
    "") ;; lm) args+=(--lock-move 1) ;; lg) args+=(--lock-grab 1) ;; tg) args+=(--toggle-at 1,6) ;;
    l0) args+=(--lambda 0) ;; t0) args+=(--tau 0) ;; l0t0) args+=(--lambda 0 --tau 0) ;;
    *) echo "unknown settings $settings"; return 2 ;;
  esac
  case "$base" in
    bd1-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0) ;;
    bd1-move-notes-3.0) args+=(--mode move --shape notes --state normal --speed 3.0) ;;
    bd1-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0) ;;
    bd2-follow-round-0.3) args+=(--mode follow --shape round --state normal --speed 0.3) ;;
    bd2-follow-round-1.0) args+=(--mode follow --shape round --state normal --speed 1.0) ;;
    vane-follow-round-1.0) args+=(--mode follow --shape round --state normal --speed 1.0 --travel 5 --hold 5 --record-every 4) ;;
    bd3-throw-round-1.0) args+=(--mode throw --shape round --state normal --speed 1.0 --travel 0.5 --after 2 --gravity 0) ;;
    bd3-throw-notes-1.0) args+=(--mode throw --shape notes --state normal --speed 1.0 --travel 0.5 --after 2 --gravity 0) ;;
    bd3-throw-round-3.0) args+=(--mode throw --shape round --state normal --speed 3.0 --travel 1.0 --after 2 --gravity 0) ;;
    bd3-throw-notes-3.0) args+=(--mode throw --shape notes --state normal --speed 3.0 --travel 1.0 --after 2 --gravity 0) ;;
    bd4-drop-round) args+=(--mode drop --shape round --state normal --hold 2.5) ;;
    bd4-drop-bunny) args+=(--mode drop --shape bunny --state normal --hold 2.5) ;;
    bd7-follow-round-deflated-1.0) args+=(--mode follow --shape round --state deflated --speed 1.0) ;;
    bd7-follow-notes-deflated-1.0) args+=(--mode follow --shape notes --state deflated --speed 1.0) ;;
    bd7-drop-round-deflated) args+=(--mode drop --shape round --state deflated --hold 2.5) ;;
    spin-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    spin-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    spin-move-round-deflated-1.0) args+=(--mode move --shape round --state deflated --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    spin-move-notes-deflated-1.0) args+=(--mode move --shape notes --state deflated --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    spin-move-round-0.3) args+=(--mode move --shape round --state normal --speed 0.3 --travel 0.15 --hold 10 --record-every 4) ;;
    spin-move-round-3.0) args+=(--mode move --shape round --state normal --speed 3.0 --travel 1.0 --hold 10 --record-every 4) ;;
    # BD14(a): locked move, 0.5 s at 1 m/s, held, released 2 s into the hold, 8 s more.
    spinrel-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 0.5 --hold 10 --release-after 2 --record-every 4) ;;
    spinrel-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 0.5 --hold 10 --release-after 2 --record-every 4) ;;
    # The same without gravity: after the release nothing turns the body except the release itself.
    spinrel0g-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 0.5 --hold 10 --release-after 2 --gravity 0 --record-every 4) ;;
    spinrel0g-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 0.5 --hold 10 --release-after 2 --gravity 0 --record-every 4) ;;
    throwspin-notes-deflated-1.0) args+=(--mode throw --shape notes --state deflated --speed 1.0 --travel 0.5 --after 10 --gravity 0 --record-every 4) ;;
    throwspin-round-deflated-1.0) args+=(--mode throw --shape round --state deflated --speed 1.0 --travel 0.5 --after 10 --gravity 0 --record-every 4) ;;
    vane-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 15 --hold 5 --record-every 4) ;;
    vane-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 15 --hold 5 --record-every 4) ;;
    vane-move-round-110deg) args+=(--mode move --shape round --state normal --speed 1.0 --travel 15 --hold 5 --direction 110 --record-every 4) ;;
    vane-move-heart-0.3) args+=(--mode move --shape heart --state normal --speed 0.3 --travel 4.5 --hold 2 --record-every 4) ;;
    vane-move-treble-0.3) args+=(--mode move --shape treble --state normal --speed 0.3 --travel 4.5 --hold 2 --record-every 4) ;;
    move-round-3.0) args+=(--mode move --shape round --state normal --speed 3.0 --travel 1.0 --hold 2 --record-every 2) ;;
    move-notes-3.0) args+=(--mode move --shape notes --state normal --speed 3.0 --travel 1.0 --hold 2 --record-every 2) ;;
    # BD14(b): top-vertex grab, cursor ramped to 1 m/s over 0.25 s, 5 m (5.125 s); side grab held 2 s with gravity.
    ramp-follow-round-1.0) args+=(--mode follow --shape round --state normal --speed 1.0 --travel 5 --ramp 0.25 --hold 1 --record-every 2) ;;
    ramp-follow-notes-1.0) args+=(--mode follow --shape notes --state normal --speed 1.0 --travel 5 --ramp 0.25 --hold 1 --record-every 2) ;;
    step-follow-round-1.0) args+=(--mode follow --shape round --state normal --speed 1.0 --travel 5 --hold 1 --record-every 2) ;;
    side-hold-round) args+=(--mode follow --shape round --state normal --speed 1.0 --travel 0 --hold 2 --press side --record-every 2) ;;
    side-hold-notes) args+=(--mode follow --shape notes --state normal --speed 1.0 --travel 0 --hold 2 --press side --record-every 2) ;;
    glide-round-0.1) args+=(--mode throw --hand move --shape round --state normal --speed 0.1 --travel 0.05 --after 5 --gravity 0 --record-every 4) ;;
    glide-round-0.3) args+=(--mode throw --hand move --shape round --state normal --speed 0.3 --travel 0.15 --after 5 --gravity 0 --record-every 4) ;;
    glide-notes-0.3) args+=(--mode throw --hand move --shape notes --state normal --speed 0.3 --travel 0.15 --after 5 --gravity 0 --record-every 4) ;;
    neutral-round-0.3) args+=(--mode drop --shape round --state normal --hold 20 --gravity-scale 0.053281 --record-every 4) ;;
    neutral-round-0.1) args+=(--mode drop --shape round --state normal --hold 40 --gravity-scale 0.0059201 --record-every 8) ;;
    # BD9: notes grabbed at the top vertex, moved 2 s at 1 m/s, released, 4 s without gravity (a move hand is a uniform
    # field and leaves the decision 270 body undeformed, so there would be no mode to compare).
    rel-notes-1.0) args+=(--mode throw --shape notes --state normal --speed 1.0 --travel 2.0 --after 4 --gravity 0 --record-every 1) ;;
    # BD6: bunny spinning at 1 deg/s with six ring modes of boundary RMS 0.1 / 0.25 m/s (0: spin only), 8 s, no gravity.
    spin-bunny-0.1) args+=(--mode spin --shape bunny --state normal --spin-deg 1 --mode-rms 0.1 --hold 8 --gravity 0 --record-every 2) ;;
    spin-bunny-0.25) args+=(--mode spin --shape bunny --state normal --spin-deg 1 --mode-rms 0.25 --hold 8 --gravity 0 --record-every 2) ;;
    spin-bunny-0) args+=(--mode spin --shape bunny --state normal --spin-deg 1 --mode-rms 0 --hold 8 --gravity 0 --record-every 2) ;;
    # P3-B GD5 and GD7 re-run (addendum A.1.5): the P3-B throw (gravity on, 1 s after release) and the ball scenario.
    gd5-throw-round) args+=(--mode throw --shape round --state normal --speed 1.0) ;;
    gd7-ball) args+=(--mode ball --record-every 2) ;;
    bd8-collide) args+=(--mode collide --hold 0.6 --gravity 0) ;;
    bd8-collide-nodrag) args+=(--mode collide --hold 0.6 --gravity 0 --air-scale 0) ;;
    *) echo "unknown run $run"; return 2 ;;
  esac
  "$SCRATCH/hand-dynamics" "${COMMON[@]}" --output "$HERE/results-$run.ndjson" "${args[@]}" > "$HERE/run-$run.log"
  gzip -9 -f "$HERE/results-$run.ndjson"
  echo "$run: $(tail -1 "$HERE/run-$run.log")"
}
# Batches of four (each run single-threaded; /bin/bash 3.2 has no wait -n). CPU per step is only read as a magnitude.
n=0
for run in "${RUNS[@]}"; do
  run_one "$run" &
  n=$((n + 1))
  if [ $((n % 4)) -eq 0 ]; then wait; fi
done
wait
python3 "$HERE/analyze-dynamics.py" "$HERE" > "$HERE/analyze.log"
echo "summary: $HERE/dynamics-summary.json"
