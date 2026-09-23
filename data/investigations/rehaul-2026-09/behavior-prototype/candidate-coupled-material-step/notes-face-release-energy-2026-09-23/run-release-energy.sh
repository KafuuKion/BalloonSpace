#!/bin/bash
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
DIR="$PROTOTYPE/candidate-coupled-material-step/notes-face-release-energy-2026-09-23"
FACE="$PROTOTYPE/candidate-coupled-material-step/notes-face-only-contact-2026-09-23/full-results.json"
BASELINE="$PROTOTYPE/candidate-coupled-material-step/notes-boundary-integrated-contact-2026-09-23/full-results.json"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-notes-release-energy-2026-09-23"
KERNEL_COMMIT=e47f4354baefc6ebaefa3d531100c38eedb473b3
mkdir -p "$SCRATCH/module-cache"
git -C "$ROOT" show "$KERNEL_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel-268-source.swift"
swiftc -swift-version 6 -O -warnings-as-errors \
  "$SCRATCH/Kernel-268-source.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/probe/ProbeOutput.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$DIR/ReleaseEnergyMain.swift" -framework Accelerate \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/release-energy"
"$SCRATCH/release-energy" "$ROOT/Resources/meshes" "$FACE" "$BASELINE" "$DIR/release-substeps-replay.json"
