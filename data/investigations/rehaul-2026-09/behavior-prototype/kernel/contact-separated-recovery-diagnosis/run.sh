#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/kernel/contact-separated-recovery-diagnosis"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-contact-recovery-diagnosis"
KERNEL_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
PROBE_COMMIT="88e689eb4bb25f6341f634896f58e1d933fb3e6e"

mkdir -p "$SCRATCH/module-cache" "$SCRATCH/probe" "$SCRATCH/candidate-local-inflation" "$SCRATCH/candidate-shared-inflation-reference"
cp "$PROTOTYPE/Kernel.swift" "$SCRATCH/Kernel.swift"
(cd "$SCRATCH" && patch -s -p0 < "$OUTPUT/instrumentation.patch")

git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/probe/AssetAdapter.swift" > "$SCRATCH/probe/AssetAdapter.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/probe/Metrics.swift" > "$SCRATCH/probe/Metrics.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/probe/ProbeOutput.swift" > "$SCRATCH/probe/ProbeOutput.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/probe/ProbeMain.swift" > "$SCRATCH/probe/ProbeMain.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/candidate-local-inflation/CandidateLocalInflationAdapter.swift" > "$SCRATCH/candidate-local-inflation/CandidateLocalInflationAdapter.swift"
git -C "$ROOT" show "$PROBE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/candidate-shared-inflation-reference/SharedInflationAdapter.swift" > "$SCRATCH/candidate-shared-inflation-reference/SharedInflationAdapter.swift"

swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" \
  "$SCRATCH/probe/AssetAdapter.swift" \
  "$SCRATCH/probe/Metrics.swift" \
  "$SCRATCH/probe/ProbeOutput.swift" \
  "$SCRATCH/probe/ProbeMain.swift" \
  "$SCRATCH/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$SCRATCH/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/ContactSeparatedRecoveryDiagnosticMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/contact-separated-recovery-diagnostic"

"$SCRATCH/contact-separated-recovery-diagnostic" \
  --assets "$ROOT/Resources/meshes" \
  --output "$OUTPUT/results.json" \
  --kernel-commit "$KERNEL_COMMIT" \
  --probe-commit "$PROBE_COMMIT" | tee "$OUTPUT/run.log"
