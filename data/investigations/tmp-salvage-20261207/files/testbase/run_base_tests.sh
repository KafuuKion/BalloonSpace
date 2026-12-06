#!/usr/bin/env bash
# Mirrors scripts/dev/run_release_tests.sh, but builds only the package test bundle
# (the base app target does not compile with this toolchain), then runs with --skip-build.
# Usage: run_base_tests.sh <worktree> [extra swift test args]
set -euo pipefail
cd "$1"; shift
CLT=""
if [[ "$(xcode-select -p 2>/dev/null)" == */CommandLineTools ]]; then
  CLT="$(xcode-select -p)"
  if [[ -z "${SDKROOT:-}" && -d "$CLT/SDKs/MacOSX26.sdk" ]]; then export SDKROOT="$CLT/SDKs/MacOSX26.sdk"; fi
fi
SCRATCH_PATH="$TMPDIR/balloonspace-claude/testbase/build"
PLUGIN_ARGS=()
PLUGIN_DIR="${CLT:-/Library/Developer/CommandLineTools}/usr/lib/swift/host/plugins/testing"
if [[ -n "$CLT" && -d "$PLUGIN_DIR" ]]; then PLUGIN_ARGS=(-Xswiftc -plugin-path -Xswiftc "$PLUGIN_DIR"); fi
swift build -c release --scratch-path "$SCRATCH_PATH" -j 3 -Xswiftc -enable-testing ${PLUGIN_ARGS[@]+"${PLUGIN_ARGS[@]}"} \
  --product BalloonSpaceLiquidPackageTests
exec swift test -c release --scratch-path "$SCRATCH_PATH" -j 3 --no-parallel --skip-build \
  ${PLUGIN_ARGS[@]+"${PLUGIN_ARGS[@]}"} "$@"
