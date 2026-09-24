#!/bin/bash
# Build the Swift SSF port (Foundation only, no Accelerate) into $TMPDIR/ssf-swift-port/ssf.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$(dirname "$HERE")/swift"
OUT="${TMPDIR:-/tmp}/ssf-swift-port"
mkdir -p "$OUT"
swiftc -swift-version 6 -O -warnings-as-errors "$SRC"/SSFJSON.swift "$SRC"/SSFMath.swift "$SRC"/SSFHoleBEM.swift \
  "$SRC"/SSFGenerator.swift "$SRC"/SSFCertifier.swift "$SRC"/SSFFlowTests.swift "$SRC"/main.swift -o "$OUT/ssf"
echo "$OUT/ssf"
