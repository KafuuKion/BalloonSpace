#!/bin/bash
set -uo pipefail

ROOT="~/Documents/Dev/BalloonSpace"
OUT="$ROOT/data/investigations/startup-2026-09-30/solver-fix-regression/2.1-product/runner"
cd "$ROOT"
mkdir -p "$OUT"
if [[ -e "$OUT/run-metadata.txt" || -e "$OUT/release-build.log" || -e "$OUT/targeted.log" || -e "$OUT/parallel.log" || -e "$OUT/gui-serial.log" ]]; then
  printf 'Refusing to overwrite existing run evidence in %s\n' "$OUT" >&2
  exit 2
fi

timestamp() { date -u '+%Y-%m-%dT%H:%M:%SZ'; }
START_UTC="$(timestamp)"
TASK_REVISION="$(git rev-parse HEAD)"
if [[ "$(git rev-parse --short=7 HEAD)" != "1046f02" ]]; then
  printf 'Expected baseline HEAD 1046f02, found %s; refusing to snapshot or run.\n' "$(git rev-parse --short=7 HEAD)" >&2
  exit 2
fi
printf 'start_utc=%s\nhead=%s\n' "$START_UTC" "$TASK_REVISION" > "$OUT/run-metadata.txt"
git status --short > "$OUT/worktree-status-at-start.txt"
git diff HEAD --binary > "$OUT/tracked-worktree-at-start.diff"
shasum -a 256 "$OUT/tracked-worktree-at-start.diff" >> "$OUT/run-metadata.txt"

# Snapshot every changed tracked Swift file plus all untracked Swift files while preserving paths.
{
  git diff HEAD --name-only -- Sources Tests | rg '\.swift$' || true
  git ls-files --others --exclude-standard Sources Tests | rg '\.swift$' || true
} | sort -u > "$OUT/source-at-start-files.txt"
while IFS= read -r source_path; do
  [[ -n "$source_path" ]] || continue
  if [[ ! -f "$source_path" ]]; then
    printf 'Expected changed Swift source is missing: %s\n' "$source_path" >&2
    exit 2
  fi
  mkdir -p "$OUT/source-at-start/$(dirname "$source_path")"
  cp "$source_path" "$OUT/source-at-start/$source_path"
done < "$OUT/source-at-start-files.txt"
if [[ -s "$OUT/source-at-start-files.txt" ]]; then
  shasum -a 256 $(sed "s#^#$OUT/source-at-start/#" "$OUT/source-at-start-files.txt") > "$OUT/source-at-start-sha256.txt"
else
  : > "$OUT/source-at-start-sha256.txt"
fi

required_sources=(
  "Sources/BalloonSpace/AppDelegate.swift"
  "Sources/BalloonSpace/IPCCommands.swift"
  "Sources/BalloonSpace/World2BackendCandidate.swift"
  "Sources/BalloonSpace/World2ProductSmoke.swift"
  "Tests/BalloonSpaceTests/IslandParallelProductConfigurationTests.swift"
)
for source_path in "${required_sources[@]}"; do
  if [[ ! -f "$OUT/source-at-start/$source_path" ]]; then
    printf 'Required source is absent from frozen snapshot: %s\n' "$source_path" >&2
    exit 2
  fi
done
PRODUCT_TEST_SOURCE="$OUT/source-at-start/Tests/BalloonSpaceTests/IslandParallelProductConfigurationTests.swift"
PRODUCT_TEST_METHODS="$(rg -c '^\s*func test' "$PRODUCT_TEST_SOURCE" || true)"
if [[ "$PRODUCT_TEST_METHODS" != 3 ]]; then
  printf 'Expected three IslandParallelProductConfigurationTests methods, found %s\n' "${PRODUCT_TEST_METHODS:-0}" >&2
  exit 2
fi
printf 'required_source_snapshot=%s\nisland_parallel_product_configuration_test_method_count=%s\n' "${required_sources[*]}" "$PRODUCT_TEST_METHODS" >> "$OUT/run-metadata.txt"

printf 'build=swift build -c release --build-tests --jobs 4 -Xswiftc -enable-testing\n' >> "$OUT/run-metadata.txt"
printf 'targeted_workers=9\ntargeted_filter=IslandParallelProductConfigurationTests|IslandParallelismTests|PreparedFrozenDampingTests|FeasibleAreaAllocationTests|LocalCurvatureSparseSolveTests|WorldContactRowReadbackTests|AcceleratedSchurSolveTests|SchurForceBalanceTests|StaticBoundaryBoundsTests|TrialEnergyOnlyTests|WindowTrackerSessionTests|WindowTrackerLayoutTests|DockGeometryTests|ClickThroughLayerTests|InputRouterTests|WindowContactRenderGeometryTests\n' >> "$OUT/run-metadata.txt"
printf 'slow=BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1\nparallel_workers=9\n' >> "$OUT/run-metadata.txt"
printf 'parallel_exclusions=DisplayRebuildTests ClickFlickerTests SameFrameSkipTests VerticalDualDisplayTests RenderSurfaceTests FrameLoopProbeTests WindowContactRendererGeometryTests\n' >> "$OUT/run-metadata.txt"
printf 'serial_filter=DisplayRebuildTests|ClickFlickerTests|SameFrameSkipTests|VerticalDualDisplayTests|RenderSurfaceTests|FrameLoopProbeTests|WindowContactRendererGeometryTests\n' >> "$OUT/run-metadata.txt"

BUILD_START="$(timestamp)"
printf 'build_start_utc=%s\n' "$BUILD_START" | tee -a "$OUT/run-metadata.txt"
swift build -c release --build-tests --jobs 4 -Xswiftc -enable-testing 2>&1 | tee "$OUT/release-build.log"
BUILD_STATUS=${PIPESTATUS[0]}
printf 'build_exit=%s\nbuild_end_utc=%s\n' "$BUILD_STATUS" "$(timestamp)" | tee -a "$OUT/run-metadata.txt"
if [[ "$BUILD_STATUS" != 0 ]]; then
  printf 'overall_exit=%s\nrun_end_utc=%s\n' "$BUILD_STATUS" "$(timestamp)" | tee -a "$OUT/run-metadata.txt"
  exit "$BUILD_STATUS"
fi

export BALLOON_SLOW_TESTS=1
export VECLIB_MAXIMUM_THREADS=1
TARGETED_START="$(timestamp)"
printf 'targeted_start_utc=%s\n' "$TARGETED_START" | tee -a "$OUT/run-metadata.txt"
swift test -c release --skip-build --disable-sandbox --parallel --num-workers 9 \
  --filter 'IslandParallelProductConfigurationTests|IslandParallelismTests|PreparedFrozenDampingTests|FeasibleAreaAllocationTests|LocalCurvatureSparseSolveTests|WorldContactRowReadbackTests|AcceleratedSchurSolveTests|SchurForceBalanceTests|StaticBoundaryBoundsTests|TrialEnergyOnlyTests|WindowTrackerSessionTests|WindowTrackerLayoutTests|DockGeometryTests|ClickThroughLayerTests|InputRouterTests|WindowContactRenderGeometryTests' \
  2>&1 | tee "$OUT/targeted.log"
TARGETED_STATUS=${PIPESTATUS[0]}
printf 'targeted_exit=%s\ntargeted_end_utc=%s\n' "$TARGETED_STATUS" "$(timestamp)" | tee -a "$OUT/run-metadata.txt"
if [[ "$TARGETED_STATUS" != 0 ]]; then
  printf 'full_regression=not_started_targeted_failed\noverall_exit=%s\nrun_end_utc=%s\n' "$TARGETED_STATUS" "$(timestamp)" | tee -a "$OUT/run-metadata.txt"
  exit "$TARGETED_STATUS"
fi

PARALLEL_START="$(timestamp)"
printf 'parallel_start_utc=%s\n' "$PARALLEL_START" | tee -a "$OUT/run-metadata.txt"
swift test -c release --skip-build --disable-sandbox --parallel --num-workers 9 \
  --skip DisplayRebuildTests \
  --skip ClickFlickerTests \
  --skip SameFrameSkipTests \
  --skip VerticalDualDisplayTests \
  --skip RenderSurfaceTests \
  --skip FrameLoopProbeTests \
  --skip WindowContactRendererGeometryTests \
  2>&1 | tee "$OUT/parallel.log"
PARALLEL_STATUS=${PIPESTATUS[0]}
printf 'parallel_exit=%s\nparallel_end_utc=%s\n' "$PARALLEL_STATUS" "$(timestamp)" | tee -a "$OUT/run-metadata.txt"
if [[ "$PARALLEL_STATUS" != 0 ]]; then
  printf 'gui_serial=not_started_parallel_failed\noverall_exit=%s\nrun_end_utc=%s\n' "$PARALLEL_STATUS" "$(timestamp)" | tee -a "$OUT/run-metadata.txt"
  exit "$PARALLEL_STATUS"
fi

SERIAL_START="$(timestamp)"
printf 'serial_start_utc=%s\n' "$SERIAL_START" | tee -a "$OUT/run-metadata.txt"
swift test -c release --skip-build --disable-sandbox \
  --filter 'DisplayRebuildTests|ClickFlickerTests|SameFrameSkipTests|VerticalDualDisplayTests|RenderSurfaceTests|FrameLoopProbeTests|WindowContactRendererGeometryTests' \
  2>&1 | tee "$OUT/gui-serial.log"
SERIAL_STATUS=${PIPESTATUS[0]}
printf 'serial_exit=%s\nserial_end_utc=%s\n' "$SERIAL_STATUS" "$(timestamp)" | tee -a "$OUT/run-metadata.txt"
printf 'overall_exit=%s\nrun_end_utc=%s\n' "$SERIAL_STATUS" "$(timestamp)" | tee -a "$OUT/run-metadata.txt"
git status --short > "$OUT/worktree-status-at-end.txt"
exit "$SERIAL_STATUS"
