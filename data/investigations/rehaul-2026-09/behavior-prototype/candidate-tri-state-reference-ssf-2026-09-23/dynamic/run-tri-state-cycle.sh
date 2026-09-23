#!/bin/bash
# Limited stage B dynamic runs of the SSF candidate (task TSR-SSF-B-2026-09-23).
# usage: run-tri-state-cycle.sh [static|prefix|full] <arm>:<shape> [<arm>:<shape> ...]
#   arm: legacy (Resources/meshes), generated (../generated-assets), nosink (assets-nosink)
# Kernel and probe sources are extracted with git show from KERNEL_COMMIT into a scratch directory;
# only the runner (TriStateCycleMain.swift) is compiled from the working tree, its sha256 is recorded.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
PROTOTYPE_REL="data/investigations/rehaul-2026-09/behavior-prototype"
CAND="$ROOT/$PROTOTYPE_REL/candidate-tri-state-reference-ssf-2026-09-23"
DOMAINS="$ROOT/$PROTOTYPE_REL/candidate-face-only-neck-2026-09-23"
KERNEL_COMMIT="$(git -C "$ROOT" rev-parse e38e58d)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-tri-state-ssf-b-2026-09-23"
OUT="$HERE/runs"
MODE="${1:-}"; shift || true
case "$MODE" in static|prefix|full) ;; *) echo "usage: $0 [static|prefix|full] arm:shape ..." >&2; exit 2 ;; esac
[ "$#" -ge 1 ] || { echo "no runs given" >&2; exit 2; }
mkdir -p "$SCRATCH/src/probe" "$SCRATCH/module-cache" "$OUT"
for f in Kernel.swift probe/AssetAdapter.swift probe/Metrics.swift probe/ProbeOutput.swift probe/ProbeMain.swift \
         candidate-local-inflation/CandidateLocalInflationAdapter.swift candidate-shared-inflation-reference/SharedInflationAdapter.swift; do
  git -C "$ROOT" show "$KERNEL_COMMIT:$PROTOTYPE_REL/$f" > "$SCRATCH/src/$(echo "$f" | tr '/' '_')"
done
RUNNER="$HERE/TriStateCycleMain.swift"
RUNNER_SHA="$(shasum -a 256 "$RUNNER" | cut -d' ' -f1)"
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH"/src/*.swift "$RUNNER" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/tri-state-cycle"
for spec in "$@"; do
  ARM="${spec%%:*}"; SHAPE="${spec#*:}"
  case "$ARM" in
    legacy) ASSETS="$ROOT/Resources/meshes" ;;
    generated) ASSETS="$CAND/generated-assets" ;;
    nosink) ASSETS="$HERE/assets-nosink" ;;
    *) echo "unknown arm $ARM" >&2; exit 2 ;;
  esac
  DOMAIN_ARGS=()
  if [ -f "$DOMAINS/domain-$SHAPE.json" ]; then DOMAIN_ARGS=(--domain "$DOMAINS/domain-$SHAPE.json"); fi
  NAME="$ARM-$SHAPE-$MODE"
  EXT=jsonl; [ "$MODE" = static ] && EXT=json
  T0=$(python3 -c 'import time;print(time.time())')
  "$SCRATCH/tri-state-cycle" --mode "$MODE" --arm "$ARM" --shape "$SHAPE" --assets "$ASSETS" ${DOMAIN_ARGS[@]+"${DOMAIN_ARGS[@]}"} \
    --output "$OUT/$NAME.$EXT" --failure-output "$OUT/$NAME-first-failure-entry.json" \
    --commit "$(git -C "$ROOT" rev-parse HEAD)" --kernel-commit "$KERNEL_COMMIT" --runner-sha256 "$RUNNER_SHA" | tee "$OUT/$NAME.log"
  T1=$(python3 -c 'import time;print(time.time())')
  python3 -c "print('WALL seconds=%.3f (runner only, excludes compile)' % ($T1-$T0))" | tee -a "$OUT/$NAME.log"
done
