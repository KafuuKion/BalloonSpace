#!/bin/bash
# SSF-Q67 gate LF0c (LF0cMain.swift) on the working-tree P3GasMediumMath.swift and WorldGas.swift.
# Usage: run-lf0c.sh [assets dir] [fraction]   -> ../results/lf0c.json (+ .head.json), log on stdout
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
P="$(cd "$HERE/../.." && pwd)"
S="${TMPDIR:-/tmp}/ssf-q67-lf0c"; mkdir -p "$S/mc"
swiftc -swift-version 6 -O -warnings-as-errors -parse-as-library -framework Accelerate "$P/Kernel.swift" "$P/PortableSparseCholesky.swift" "$P/P3ContactMath.swift" \
  "$P/P3GasMediumMath.swift" "$P/WorldGas.swift" "$P/World.swift" "$HERE/LF0cMain.swift" -module-cache-path "$S/mc" -o "$S/lf0c"
"$S/lf0c" "${1:-$HERE/../assets}" "$P/phase3-p3d1-gas-2026-09-24/oracle/registration-1x.json" "${2:-0.995}" "$HERE/../results/lf0c.json"
