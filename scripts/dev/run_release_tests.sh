#!/usr/bin/env bash
# Run the Swift Testing suites (BalloonCoreTests, BalloonMeshKitTests, BalloonSpaceAppTests) in release.
# Usage: scripts/dev/run_release_tests.sh [extra swift test args, e.g. --filter WorldTests]
# BALLOON_SLOW_TESTS=1 also runs the slow CoveredScreenTests suite.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

# Same SDK choice as scripts/build_app.sh: with only Command Line Tools, use the
# CLT macOS 26 SDK (the macOS 27 SDK needs Xcode-only macro plugins).
CLT=""
if [[ "$(xcode-select -p 2>/dev/null)" == */CommandLineTools ]]; then
  CLT="$(xcode-select -p)"
  if [[ -z "${SDKROOT:-}" ]]; then
    CLT_SDK26="$CLT/SDKs/MacOSX26.sdk"
    [[ -d "$CLT_SDK26" ]] && export SDKROOT="$CLT_SDK26" && echo "SDK: $SDKROOT"
  fi
fi

# Build intermediates stay outside the project tree.
SCRATCH_PATH="${BALLOON_SWIFTPM_SCRATCH_PATH:-${TMPDIR:-/tmp}/balloonspace-release-tests}"

# CLT ships the Swift Testing macro plugin outside the default search path.
PLUGIN_ARGS=()
PLUGIN_DIR="${CLT:-/Library/Developer/CommandLineTools}/usr/lib/swift/host/plugins/testing"
if [[ -n "$CLT" && -d "$PLUGIN_DIR" ]]; then
  PLUGIN_ARGS=(-Xswiftc -plugin-path -Xswiftc "$PLUGIN_DIR")
fi

# --no-parallel: several suites toggle static solver/registry switches in init/deinit,
# which is only safe when tests run one at a time (as XCTest did).
exec swift test -c release --scratch-path "$SCRATCH_PATH" -j "${BALLOON_TEST_JOBS:-3}" \
  --no-parallel ${PLUGIN_ARGS[@]+"${PLUGIN_ARGS[@]}"} "$@"
