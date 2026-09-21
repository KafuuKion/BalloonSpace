#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
RESULTS="$PROTOTYPE/results"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-behavior-probe"

mkdir -p "$RESULTS" "$SCRATCH"
export CLANG_MODULE_CACHE_PATH="$SCRATCH/module-cache"
export SWIFT_MODULECACHE_PATH="$SCRATCH/module-cache"
swiftc -O "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" "$PROTOTYPE/probe/SelfCheckMain.swift" -o "$SCRATCH/metric-self-check"
"$SCRATCH/metric-self-check" --assets "$ROOT/Resources/meshes" --output "$RESULTS/metric-self-check.json" | tee "$RESULTS/metric-self-check.txt"
