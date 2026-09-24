#!/bin/bash
# SSF-Q67: AdapterCheckMain.swift against the working-tree probe/AssetAdapter.swift. Usage: run-adapter-check.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
P="$(cd "$HERE/../.." && pwd)"
WT="$(cd "$P/../../../.." && pwd)"
S="${TMPDIR:-/tmp}/ssf-q67-adapter"; mkdir -p "$S/mc"
swiftc -swift-version 6 -O -warnings-as-errors -parse-as-library -framework Accelerate "$P/Kernel.swift" "$P/PortableSparseCholesky.swift" \
  "$P/probe/AssetAdapter.swift" "$P/probe/Metrics.swift" "$P/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$P/candidate-shared-inflation-reference/SharedInflationAdapter.swift" "$HERE/AdapterCheckMain.swift" -module-cache-path "$S/mc" -o "$S/adapter-check"
"$S/adapter-check" "$HERE/../assets" "$WT/Resources/meshes"
