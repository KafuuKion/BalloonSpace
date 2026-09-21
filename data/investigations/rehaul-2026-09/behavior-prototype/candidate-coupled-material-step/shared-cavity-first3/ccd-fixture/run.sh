#!/bin/bash
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
FIXTURE="$PROTOTYPE/candidate-coupled-material-step/shared-cavity-first3/ccd-fixture"
INPUT="$PROTOTYPE/candidate-coupled-material-step/shared-cavity-first3/crossing-replay/replay.json"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-coupled-material/boundary-ccd-real-fixture"

mkdir -p "$SCRATCH/module-cache"
cp "$PROTOTYPE/Kernel.swift" "$SCRATCH/NegativeKernel.swift"
patch "$SCRATCH/NegativeKernel.swift" < "$FIXTURE/negative-control.patch"

swiftc -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/NegativeKernel.swift" "$FIXTURE/BoundaryCCDRealFixture.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/negative-fixture"
set +e
"$SCRATCH/negative-fixture" --input "$INPUT" --output "$SCRATCH/negative-result.json" > "$FIXTURE/negative-control.log" 2>&1
negative_status=$?
set -e
if [ "$negative_status" -eq 0 ]; then
  echo "negative control unexpectedly passed" >> "$FIXTURE/negative-control.log"
  exit 1
fi
echo "EXPECTED-RED exit=$negative_status: disabled BoundaryCCD returned nil and the real-contact assertion failed" >> "$FIXTURE/negative-control.log"

cp "$FIXTURE/BoundaryCCDRealFixture.swift" "$SCRATCH/HalfTauFixture.swift"
patch "$SCRATCH/HalfTauFixture.swift" < "$FIXTURE/half-tau-negative-control.patch"
swiftc -warnings-as-errors -O -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" "$SCRATCH/HalfTauFixture.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/half-tau-fixture"
set +e
"$SCRATCH/half-tau-fixture" --input "$INPUT" --output "$SCRATCH/half-tau-result.json" > "$FIXTURE/half-tau-negative-control.log" 2>&1
half_tau_status=$?
set -e
if [ "$half_tau_status" -eq 0 ]; then
  echo "half-tau negative control unexpectedly passed" >> "$FIXTURE/half-tau-negative-control.log"
  exit 1
fi
echo "EXPECTED-RED exit=$half_tau_status: 0.5*tau remains separated and the direct contact-distance assertion failed" >> "$FIXTURE/half-tau-negative-control.log"

swiftc -warnings-as-errors -O -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" "$FIXTURE/BoundaryCCDRealFixture.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/green-fixture"
"$SCRATCH/green-fixture" --input "$INPUT" --output "$FIXTURE/result.json" | tee "$FIXTURE/green.log"
