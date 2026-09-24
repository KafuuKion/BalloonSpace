#!/bin/bash
# Boundary drag batch 1 (task BFD-B1, design docs/handoff/v2-boundary-drag-design-2026-09-24.md section 11). Scratch only:
# Kernel.swift, World.swift and the P3-B HandDynamicsMain.swift are taken from SOURCE_COMMIT, bfd-scratch.diff is applied
# to the copies under $TMPDIR, nothing in the worktree sources changes. Single-threaded Accelerate. Every run writes
# results-<run>.ndjson line by line (gzipped when the run ends) and run-<run>.log; analyze-bfd-b1.py writes
# bfd-b1-summary.json.
# Usage: SOURCE_COMMIT=<commit> run-bfd-b1.sh [run ...]   (default: all runs; "table" is the BM9 table)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
BP=data/investigations/rehaul-2026-09/behavior-prototype
PROTOTYPE="$ROOT/$BP"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the base commit of the scratch diff}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-bfd-b1/$SOURCE_COMMIT"
rm -rf "$SCRATCH/tree"
mkdir -p "$SCRATCH/tree/$BP/phase3-p3b-grab-2026-09-24/dynamics" "$SCRATCH/module-cache"
for file in Kernel.swift World.swift phase3-p3b-grab-2026-09-24/dynamics/HandDynamicsMain.swift; do
  git -C "$ROOT" show "$SOURCE_COMMIT:$BP/$file" > "$SCRATCH/tree/$BP/$file"
done
patch -d "$SCRATCH/tree" -p1 --quiet < "$HERE/bfd-scratch.diff"
T="$SCRATCH/tree/$BP"
if [ ! -x "$SCRATCH/bfd-b1" ] || [ "$HERE/bfd-scratch.diff" -nt "$SCRATCH/bfd-b1" ]; then
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$T/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$T/World.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$T/phase3-p3b-grab-2026-09-24/dynamics/HandDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/bfd-b1"
fi

export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then
  RUNS=(table)
  for f in 1 0; do
    RUNS+=(bd1-move-notes-1.0-f$f bd1-move-notes-3.0-f$f bd1-move-round-1.0-f$f
           vane-move-notes-1.0-f$f vane-move-round-1.0-f$f vane-move-round-110deg-f$f spin-move-notes-1.0-f$f spin-move-round-1.0-f$f
           bd2-follow-round-0.3-f$f bd2-follow-round-1.0-f$f vane-follow-round-1.0-f$f vane-follow-notes-1.0-f$f
           bd3-throw-round-1.0-f$f bd3-throw-round-3.0-f$f bd3-throw-notes-1.0-f$f bd3-throw-notes-3.0-f$f
           bd4-drop-round-f$f bd4-drop-bunny-f$f
           bd7-follow-round-deflated-1.0-f$f bd7-follow-notes-deflated-1.0-f$f bd7-drop-round-deflated-f$f)
  done
  # phi_iso fallback probe for the G2 material (partial BFD shares).
  for f in 0.25 0.5; do RUNS+=(bd1-move-notes-1.0-f$f bd1-move-round-1.0-f$f spin-move-round-1.0-f$f vane-move-round-1.0-f$f); done
fi
COMMON=(--assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" --task BFD-B1 --commit "$SOURCE_COMMIT+bfd-scratch.diff")
for run in "${RUNS[@]}"; do
  f="${run##*-f}"
  base="${run%-f*}"
  args=(--form-share "$f")
  case "$base" in
    table) args=(--mode table --form-share 1) ;;
    # BD1: GD6 move scenario (0.5 m, held 0.5 s), gravity on.
    bd1-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0) ;;
    bd1-move-notes-3.0) args+=(--mode move --shape notes --state normal --speed 3.0) ;;
    bd1-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0) ;;
    # BD1 (5) turning readings: 15 s of steady 1 m/s move, then held 5 s (60 Hz records). The 110 deg run starts about
    # 20 deg off the round's stable direction (89.4 deg) for the small-angle period and damping comparison.
    vane-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 15 --hold 5 --record-every 4) ;;
    vane-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 15 --hold 5 --record-every 4) ;;
    vane-move-round-110deg) args+=(--mode move --shape round --state normal --speed 1.0 --travel 15 --hold 5 --direction 110 --record-every 4) ;;
    # Turning after a short move: the BD1 scenario (0.5 m at 1 m/s) with the anchor then held 10 s (60 Hz records).
    spin-move-notes-1.0) args+=(--mode move --shape notes --state normal --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    spin-move-round-1.0) args+=(--mode move --shape round --state normal --speed 1.0 --travel 0.5 --hold 10 --record-every 4) ;;
    # BD2: GD1 follow scenario (grab at the top vertex, 0.5 m, held 0.5 s); long variants for the turning readings.
    bd2-follow-round-0.3) args+=(--mode follow --shape round --state normal --speed 0.3) ;;
    bd2-follow-round-1.0) args+=(--mode follow --shape round --state normal --speed 1.0) ;;
    vane-follow-round-1.0) args+=(--mode follow --shape round --state normal --speed 1.0 --travel 5 --hold 5 --record-every 4) ;;
    vane-follow-notes-1.0) args+=(--mode follow --shape notes --state normal --speed 1.0 --travel 5 --hold 5 --record-every 4) ;;
    # BD3: throw in zero gravity, released at the end of the travel, 2 s of free flight.
    bd3-throw-round-1.0) args+=(--mode throw --shape round --state normal --speed 1.0 --travel 0.5 --after 2 --gravity 0) ;;
    bd3-throw-round-3.0) args+=(--mode throw --shape round --state normal --speed 3.0 --travel 1.0 --after 2 --gravity 0) ;;
    bd3-throw-notes-1.0) args+=(--mode throw --shape notes --state normal --speed 1.0 --travel 0.5 --after 2 --gravity 0) ;;
    bd3-throw-notes-3.0) args+=(--mode throw --shape notes --state normal --speed 3.0 --travel 1.0 --after 2 --gravity 0) ;;
    # BD4: free fall from rest in the asset orientation (knot down), 2 s.
    bd4-drop-round) args+=(--mode drop --shape round --state normal --hold 2) ;;
    bd4-drop-bunny) args+=(--mode drop --shape bunny --state normal --hold 2) ;;
    # BD7: deflated follow at 1 m/s (GD3 scenario) and deflated round free fall.
    bd7-follow-round-deflated-1.0) args+=(--mode follow --shape round --state deflated --speed 1.0) ;;
    bd7-follow-notes-deflated-1.0) args+=(--mode follow --shape notes --state deflated --speed 1.0) ;;
    bd7-drop-round-deflated) args+=(--mode drop --shape round --state deflated --hold 2) ;;
    *) echo "unknown run $run"; exit 2 ;;
  esac
  if [ "$base" = table ]; then
    "$SCRATCH/bfd-b1" "${COMMON[@]}" --output "$HERE/bm9-table.json" "${args[@]}" > "$HERE/run-table.log"
    echo "table: $HERE/bm9-table.json"
    continue
  fi
  "$SCRATCH/bfd-b1" "${COMMON[@]}" --output "$HERE/results-$run.ndjson" "${args[@]}" > "$HERE/run-$run.log"
  gzip -9 -f "$HERE/results-$run.ndjson"
  echo "$run: $(tail -2 "$HERE/run-$run.log" | tr '\n' ' ')"
done
# CPU repeat (BD7 CPU rule): the BD1 move pairs and the BD7 deflated follows alternating phi_f = 1 and 0 three times; only
# the TOTALS lines are kept (the machine is shared, so a single pair is noisy).
if [ "${CPU_REPEAT:-1}" = 1 ] && [ $# -eq 0 ]; then
  : > "$HERE/cpu-repeat.log"
  for rep in 1 2 3; do
    for scenario in "move notes normal 1.0" "move round normal 1.0" "follow round deflated 1.0" "follow notes deflated 1.0"; do
      set -- $scenario
      for f in 1 0; do
        line=$("$SCRATCH/bfd-b1" "${COMMON[@]}" --output "$SCRATCH/cpu-repeat.ndjson" --mode "$1" --shape "$2" --state "$3" --speed "$4" --form-share "$f" | grep TOTALS)
        echo "rep=$rep mode=$1 shape=$2 state=$3 speed=$4 formShare=$f $line" >> "$HERE/cpu-repeat.log"
      done
    done
  done
  set --
fi
python3 "$HERE/analyze-bfd-b1.py" "$HERE" > "$HERE/analyze.log"
echo "summary: $HERE/bfd-b1-summary.json"
