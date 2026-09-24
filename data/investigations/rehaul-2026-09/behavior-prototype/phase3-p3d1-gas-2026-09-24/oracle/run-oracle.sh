#!/bin/bash
# P3-D1 1.x oracle (task P3-D1-ORACLE): builds the unchanged Sources/BalloonCore as a Swift 5 module (as the P3-M gas
# run-math.sh does, -Onone) and Oracle1xGasMain.swift against it, writes registration-1x.json, cycle-1x.ndjson and
# recovery-1x.ndjson here.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3d1/oracle"
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/bc"
swiftc -swift-version 5 -Onone -parse-as-library -module-name BalloonCore -emit-module \
  -emit-module-path "$SCRATCH/bc/BalloonCore.swiftmodule" -emit-library -static -o "$SCRATCH/bc/libBalloonCore.a" \
  "$ROOT"/Sources/BalloonCore/*.swift -module-cache-path "$SCRATCH/module-cache" > "$SCRATCH/bc/build.log" 2>&1
swiftc -swift-version 5 -Onone "$HERE/Oracle1xGasMain.swift" -I "$SCRATCH/bc" -L "$SCRATCH/bc" -lBalloonCore \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/oracle"
"$SCRATCH/oracle" "$ROOT" "$HERE" | tee "$HERE/run-oracle.log"
