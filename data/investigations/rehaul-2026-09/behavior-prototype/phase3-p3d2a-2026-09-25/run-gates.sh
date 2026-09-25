#!/bin/bash
# P3-D2a allocation-layer gates (pure functions, no Kernel/World). Usage: run-gates.sh <group...> (see LFGatesMain.swift)
# Writes results/gates-<groups>.{json,txt}. The tie check (R-LF11) runs in two processes and compares the digests.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
P="$(cd "$HERE/.." && pwd)"
S="${TMPDIR:-/tmp}/p3d2a-gates"; mkdir -p "$S/mc"
swiftc -O -parse-as-library -framework Accelerate -module-cache-path "$S/mc" "$P/Kernel.swift" "$P/PortableSparseCholesky.swift" \
  "$P/P3GasMediumMath.swift" "$P/P3LocalFill.swift" "$HERE/LFAssets.swift" "$HERE/LFHarness.swift" "$HERE/LFGatesOrder.swift" \
  "$HERE/LFGatesDynamic.swift" "$HERE/LFGatesDynamic2.swift" "$HERE/LFGatesStatic.swift" "$HERE/LFGatesRed.swift" "$HERE/LFGatesReview.swift" \
  "$HERE/LFPreview.swift" "$HERE/LFGatesMain.swift" -o "$S/lfgates"
ASSETS="$P/ssf-q67-2026-09-25/assets"
if [ "${1:-}" = "tie" ]; then
  "$S/lfgates" "$ASSETS" "$HERE/results/phi-tables.json" "$S/out" tie > "$HERE/results/tie-run1.txt"
  "$S/lfgates" "$ASSETS" "$HERE/results/phi-tables.json" "$S/out" tie > "$HERE/results/tie-run2.txt"
  diff "$HERE/results/tie-run1.txt" "$HERE/results/tie-run2.txt" > "$HERE/results/tie-diff.txt" || true
  cat "$HERE/results/tie-run1.txt" "$HERE/results/tie-run2.txt" "$HERE/results/tie-diff.txt"
  exit 0
fi
"$S/lfgates" "$ASSETS" "$HERE/results/phi-tables.json" "$HERE/results" "$@"
