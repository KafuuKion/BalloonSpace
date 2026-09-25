#!/bin/bash
# newton-budget implementation NB-I1 (2026-09-25): builds the binaries of one arm on a $TMPDIR copy of the sources of a
# commit, as ../newton-budget-2026-09-24/build.sh did for the design (only the source commit, the arms and the scratch
# directory change). Nothing in the working tree is compiled: Kernel.swift, World.swift, WorldGas.swift,
# P3ContactMath.swift, P3GasMediumMath.swift, PortableSparseCholesky.swift, WorldTests.swift, the probe and adapters, the
# P3-A runner FrictionMain.swift, the meshes, mass files and fixtures are extracted with `git archive` into
# $TMPDIR/balloon-v2-newton-impl/src-<commit>; the P-STRUCT harness ProfileMain.swift and ProfilerStub.swift come from
# main 615b860 (the P-STRUCT commit), unchanged.
# Arms (SOURCE_COMMIT picks the sources):
#   base    the sources unchanged (SOURCE_COMMIT=7ba0d24: the NB-I1 base point, outer budget 8, unconverged commits);
#   proto   the design's prototype arm ../newton-budget-2026-09-24/arms/nb.py redone on SOURCE_COMMIT (7ba0d24, after the
#           boundary drag merge; nb.py applies unchanged), knobs NB_POLICY, NB_CAP, ... as in the design;
#   impl    the implementation unchanged (SOURCE_COMMIT = the NB-I1 commit);
#   census  the implementation with arms/census.py (census lines and the knobs NB_CAP, NB_COMMIT_AT_CAP).
# Usage: SOURCE_COMMIT=<commit> build.sh <arm>   -> $TMPDIR/balloon-v2-newton-impl/build-<arm>/{friction,profile,world-tests}
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
PROTO_REL="data/investigations/rehaul-2026-09/behavior-prototype"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT}"
PSTRUCT_COMMIT="${PSTRUCT_COMMIT:-615b860}"
ARM="$1"
S="${TMPDIR:-/tmp}/balloon-v2-newton-impl"
SRC="$S/src-$SOURCE_COMMIT"
if [ ! -f "$SRC/.complete" ]; then
  rm -rf "$SRC"; mkdir -p "$SRC"
  git -C "$ROOT" archive "$SOURCE_COMMIT" -- "$PROTO_REL"/*.swift "$PROTO_REL/probe" \
    "$PROTO_REL/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTO_REL/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$PROTO_REL/world-contact-phase2-2026-09-23/mass" "$PROTO_REL/physics-1x-mass-drag-audit/notes-normal-asset-values.json" \
    "$PROTO_REL/phase3-p3d1-gas-2026-09-24/oracle" "$PROTO_REL/phase3-p3a-friction-2026-09-24/dynamic/FrictionMain.swift" \
    "$PROTO_REL/ssf-q67-2026-09-25/assets" Resources/meshes | tar -x -C "$SRC"
  git -C "$ROOT" show "$PSTRUCT_COMMIT:$PROTO_REL/perf-struct-2026-09-24/ProfileMain.swift" > "$SRC/ProfileMain.swift"
  git -C "$ROOT" show "$PSTRUCT_COMMIT:$PROTO_REL/perf-struct-2026-09-24/ProfilerStub.swift" > "$SRC/ProfilerStub.swift"
  touch "$SRC/.complete"
fi
P="$SRC/$PROTO_REL"
B="$S/build-$ARM"
rm -rf "$B"; mkdir -p "$B/src" "$B/module-cache"
for f in Kernel.swift World.swift WorldGas.swift P3ContactMath.swift P3GasMediumMath.swift PortableSparseCholesky.swift; do cp "$P/$f" "$B/src/"; done
case "$ARM" in
  base|impl) ;;
  proto) python3 "$HERE/../newton-budget-2026-09-24/arms/nb.py" "$B/src" ;;
  census) python3 "$HERE/arms/census.py" "$B/src" ;;
  *) echo "unknown arm $ARM"; exit 2 ;;
esac
(cd "$B/src" && diff -u "$P/World.swift" World.swift || true) > "$B/arm.diff"
echo "$SOURCE_COMMIT" > "$B/source-commit"
common=("$B/src/Kernel.swift" "$B/src/PortableSparseCholesky.swift" "$B/src/P3ContactMath.swift" "$B/src/P3GasMediumMath.swift"
        "$B/src/WorldGas.swift" "$B/src/World.swift" "$P/probe/AssetAdapter.swift" "$P/probe/Metrics.swift"
        "$P/candidate-local-inflation/CandidateLocalInflationAdapter.swift"
        "$P/candidate-shared-inflation-reference/SharedInflationAdapter.swift")
flags=(-swift-version 6 -warnings-as-errors -O -framework Accelerate -module-cache-path "$B/module-cache")
swiftc "${flags[@]}" "${common[@]}" "$P/phase3-p3a-friction-2026-09-24/dynamic/FrictionMain.swift" -o "$B/friction"
swiftc "${flags[@]}" "${common[@]}" "$SRC/ProfilerStub.swift" "$SRC/ProfileMain.swift" -o "$B/profile"
[ "${SKIP_WORLD_TESTS:-0}" = 1 ] || swiftc "${flags[@]}" "${common[@]}" "$P/WorldTests.swift" -o "$B/world-tests"
echo "built $ARM from $SOURCE_COMMIT in $B"
