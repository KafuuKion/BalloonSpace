#!/bin/bash
# newton-budget 2026-09-24 (task NB): builds the prototype binaries of one arm on a $TMPDIR copy of the sources of
# SOURCE_COMMIT (default 479169a, head of claude/v2-integ-p3acd-2026-09-24). Nothing in the checkout's working tree is
# compiled: Kernel.swift, World.swift, WorldGas.swift, P3ContactMath.swift, P3GasMediumMath.swift,
# PortableSparseCholesky.swift, WorldTests.swift, the probe and adapters, the P3-A runner FrictionMain.swift, the meshes,
# mass files and WorldTests fixtures are extracted with `git archive` into $TMPDIR/balloon-v2-newton-budget/src-<commit>.
# The P-STRUCT harness ProfileMain.swift and ProfilerStub.swift come from main (PSTRUCT_COMMIT, default 615b860, the
# P-STRUCT commit), unchanged.
# Arms: base (unchanged sources), nb (arms/nb.py: census and policies, knobs by environment, see nb.py), ra13 and nb-ra13
# (the same with the P3-A red control RA13 applied first: slip-state prediction off, only the exact Newton direction).
# Usage: [SOURCE_COMMIT=...] build.sh <arm>   -> $TMPDIR/balloon-v2-newton-budget/build-<arm>/{friction,profile,world-tests}
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
PROTO_REL="data/investigations/rehaul-2026-09/behavior-prototype"
SOURCE_COMMIT="${SOURCE_COMMIT:-479169a}"
PSTRUCT_COMMIT="${PSTRUCT_COMMIT:-615b860}"
ARM="$1"
S="${TMPDIR:-/tmp}/balloon-v2-newton-budget"
SRC="$S/src-$SOURCE_COMMIT"
if [ ! -f "$SRC/.complete" ]; then
  rm -rf "$SRC"; mkdir -p "$SRC"
  git -C "$ROOT" archive "$SOURCE_COMMIT" -- "$PROTO_REL"/*.swift "$PROTO_REL/probe" \
    "$PROTO_REL/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTO_REL/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$PROTO_REL/world-contact-phase2-2026-09-23/mass" "$PROTO_REL/physics-1x-mass-drag-audit/notes-normal-asset-values.json" \
    "$PROTO_REL/phase3-p3d1-gas-2026-09-24/oracle" "$PROTO_REL/phase3-p3a-friction-2026-09-24/dynamic/FrictionMain.swift" \
    Resources/meshes | tar -x -C "$SRC"
  git -C "$ROOT" show "$PSTRUCT_COMMIT:$PROTO_REL/perf-struct-2026-09-24/ProfileMain.swift" > "$SRC/ProfileMain.swift"
  git -C "$ROOT" show "$PSTRUCT_COMMIT:$PROTO_REL/perf-struct-2026-09-24/ProfilerStub.swift" > "$SRC/ProfilerStub.swift"
  touch "$SRC/.complete"
fi
P="$SRC/$PROTO_REL"
B="$S/build-$ARM"
rm -rf "$B"; mkdir -p "$B/src" "$B/module-cache"
for f in Kernel.swift World.swift WorldGas.swift P3ContactMath.swift P3GasMediumMath.swift PortableSparseCholesky.swift; do cp "$P/$f" "$B/src/"; done
case "$ARM" in
  base) ;;
  nb) python3 "$HERE/arms/nb.py" "$B/src" ;;
  ra13) (cd "$B/src" && patch -s -p1 < "$HERE/../phase3-integration-acd-2026-09-24/math/red-RA13.diff") ;;
  nb-ra13) (cd "$B/src" && patch -s -p1 < "$HERE/../phase3-integration-acd-2026-09-24/math/red-RA13.diff"); python3 "$HERE/arms/nb.py" "$B/src" ;;
  *) echo "unknown arm $ARM"; exit 2 ;;
esac
(cd "$B/src" && diff -u "$P/World.swift" World.swift || true) > "$B/arm.diff"
common=("$B/src/Kernel.swift" "$B/src/PortableSparseCholesky.swift" "$B/src/P3ContactMath.swift" "$B/src/P3GasMediumMath.swift"
        "$B/src/WorldGas.swift" "$B/src/World.swift" "$P/probe/AssetAdapter.swift" "$P/probe/Metrics.swift"
        "$P/candidate-local-inflation/CandidateLocalInflationAdapter.swift"
        "$P/candidate-shared-inflation-reference/SharedInflationAdapter.swift")
flags=(-swift-version 6 -warnings-as-errors -O -framework Accelerate -module-cache-path "$B/module-cache")
swiftc "${flags[@]}" "${common[@]}" "$P/phase3-p3a-friction-2026-09-24/dynamic/FrictionMain.swift" -o "$B/friction"
swiftc "${flags[@]}" "${common[@]}" "$SRC/ProfilerStub.swift" "$SRC/ProfileMain.swift" -o "$B/profile"
swiftc "${flags[@]}" "${common[@]}" "$P/WorldTests.swift" -o "$B/world-tests"
ls -la "$B/friction" "$B/profile" "$B/world-tests" > /dev/null
echo "built $ARM from $SOURCE_COMMIT in $B"
