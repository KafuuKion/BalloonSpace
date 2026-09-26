#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../../.." && pwd)"
SCRATCH="${P3J_RENDER_SCRATCH:-${TMPDIR:-/tmp}/balloon-p3j-rabbit-render}"
mkdir -p "$SCRATCH"
ASSET_PATH=data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/assets/rabbit-cookie/rabbit-cookie.balloonmesh
git -C "$ROOT" show "317942aff76c64ebc40296459084acc86aef9b9e:$ASSET_PATH" > "$SCRATCH/rabbit-cookie-neck-chain.balloonmesh"
cd "$ROOT"
P3J_RABBIT_COOKIE_ASSET="$SCRATCH/rabbit-cookie-neck-chain.balloonmesh" swift test -j 4 --filter RenderMeshTests
