#!/bin/bash
set -uo pipefail

ROOT="~/Documents/Dev/BalloonSpace"
OUT="$ROOT/data/investigations/startup-2026-09-30/solver-fix-regression/full-gradient-render"
cd "$ROOT"
mkdir -p "$OUT"
if [[ -e "$OUT/run-metadata.txt" || -e "$OUT/release-build.log" || -e "$OUT/targeted.log" || -e "$OUT/parallel.log" || -e "$OUT/gui-serial.log" ]]; then
  printf 'Refusing to overwrite existing run evidence in %s\n' "$OUT" >&2
  exit 2
fi

timestamp() { date -u '+%Y-%m-%dT%H:%M:%SZ'; }
START_UTC="$(timestamp)"
TASK_REVISION="$(git rev-parse HEAD)"
printf 'start_utc=%s\nhead=%s\n' "$START_UTC" "$TASK_REVISION" > "$OUT/run-metadata.txt"
git status --short > "$OUT/worktree-status-at-start.txt"
git diff --binary > "$OUT/tracked-worktree-at-start.diff"
shasum -a 256 "$OUT/tracked-worktree-at-start.diff" >> "$OUT/run-metadata.txt"
git ls-files --others --exclude-standard Sources Tests | rg '\.swift$' > "$OUT/source-at-start-files.txt" || true
while IFS= read -r source_path; do
  [[ -n "$source_path" ]] || continue
  mkdir -p "$OUT/source-at-start/$(dirname "$source_path")"
  cp "$source_path" "$OUT/source-at-start/$source_path"
done < "$OUT/source-at-start-files.txt"
if [[ -s "$OUT/source-at-start-files.txt" ]]; then
  shasum -a 256 $(sed "s#^#$OUT/source-at-start/#" "$OUT/source-at-start-files.txt") > "$OUT/source-at-start-sha256.txt"
else
  : > "$OUT/source-at-start-sha256.txt"
fi

printf 'build=swift build -c release --build-tests --jobs 4 -Xswiftc -enable-testing\n' >> "$OUT/run-metadata.txt"
printf 'targeted_workers=9\ntargeted_filter=WorldContactRowReadbackTests|AcceleratedSchurSolveTests|SchurForceBalanceTests|StaticBoundaryBoundsTests|TrialEnergyOnlyTests|WindowTrackerSessionTests|WindowTrackerLayoutTests|DockGeometryTests|ClickThroughLayerTests|InputRouterTests|WindowContactRenderGeometryTests\n' >> "$OUT/run-metadata.txt"
printf 'slow=BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1\nparallel_workers=9\n' >> "$OUT/run-metadata.txt"
printf 'parallel_exclusions=DisplayRebuildTests ClickFlickerTests SameFrameSkipTests VerticalDualDisplayTests RenderSurfaceTests FrameLoopProbeTests WindowContactRendererGeometryTests\n' >> "$OUT/run-metadata.txt"
printf 'serial_filter=DisplayRebuildTests|ClickFlickerTests|SameFrameSkipTests|VerticalDualDisplayTests|RenderSurfaceTests|FrameLoopProbeTests|WindowContactRendererGeometryTests\n' >> "$OUT/run-metadata.txt"

BUILD_START="$(timestamp)"
printf 'build_start_utc=%s\n' "$BUILD_START" | tee -a "$OUT/run-metadata.txt"
swift build -c release --build-tests --jobs 4 -Xswiftc -enable-testing 2>&1 | tee "$OUT/release-build.log"
BUILD_STATUS=${PIPESTATUS[0]}
BUILD_END="$(timestamp)"
printf 'build_exit=%s\nbuild_end_utc=%s\n' "$BUILD_STATUS" "$BUILD_END" | tee -a "$OUT/run-metadata.txt"
if [[ "$BUILD_STATUS" != 0 ]]; then
  printf 'overall_exit=%s\nrun_end_utc=%s\n' "$BUILD_STATUS" "$(timestamp)" | tee -a "$OUT/run-metadata.txt"
  exit "$BUILD_STATUS"
fi

export BALLOON_SLOW_TESTS=1
export VECLIB_MAXIMUM_THREADS=1

TARGETED_START="$(timestamp)"
printf 'targeted_start_utc=%s\n' "$TARGETED_START" | tee -a "$OUT/run-metadata.txt"
swift test -c release --skip-build --disable-sandbox --parallel --num-workers 9 \
  --filter 'WorldContactRowReadbackTests|AcceleratedSchurSolveTests|SchurForceBalanceTests|StaticBoundaryBoundsTests|TrialEnergyOnlyTests|WindowTrackerSessionTests|WindowTrackerLayoutTests|DockGeometryTests|ClickThroughLayerTests|InputRouterTests|WindowContactRenderGeometryTests' \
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
