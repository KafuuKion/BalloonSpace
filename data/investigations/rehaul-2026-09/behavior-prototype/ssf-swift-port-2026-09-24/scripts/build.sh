#!/bin/bash
# Build the Swift SSF port (Foundation only, no Accelerate) into $TMPDIR/ssf-swift-port/ssf, and type-check that the
# certifier builds without SSFGenerator.swift (independence of the certifier).
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$(dirname "$HERE")/swift"
OUT="${TMPDIR:-/tmp}/ssf-swift-port"
mkdir -p "$OUT"
swiftc -swift-version 6 -O -warnings-as-errors -parse-as-library -typecheck "$SRC"/SSFJSON.swift "$SRC"/SSFMath.swift \
  "$SRC"/SSFShared.swift "$SRC"/SSFCertifier.swift "$SRC"/SSFNeckChecks.swift "$SRC"/SSFCertifierTests.swift
swiftc -swift-version 6 -O -warnings-as-errors "$SRC"/SSFJSON.swift "$SRC"/SSFMath.swift "$SRC"/SSFShared.swift \
  "$SRC"/SSFHoleBEM.swift "$SRC"/SSFGenerator.swift "$SRC"/SSFCertifier.swift "$SRC"/SSFNeckChecks.swift "$SRC"/SSFCertifierTests.swift \
  "$SRC"/SSFFlowTests.swift "$SRC"/main.swift -o "$OUT/ssf"
echo "$OUT/ssf"
