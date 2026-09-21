#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-startup-diagnosis"

mkdir -p "$SCRATCH"
cp "$PROTOTYPE/Kernel.swift" "$SCRATCH/InstrumentedKernel.swift"
cat "$PROTOTYPE/startup-diagnosis/KernelInstrumentation.inc.swift" >> "$SCRATCH/InstrumentedKernel.swift"
