#!/bin/bash
set -uo pipefail

ROOT="~/Documents/Dev/BalloonSpace"
OUT="$ROOT/data/investigations/startup-2026-09-30/resume-final-regression"
cd "$ROOT"

START_UTC="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
TASK_REVISION="$(git rev-parse HEAD)"
printf 'start_utc=%s\nhead=%s\n' "$START_UTC" "$TASK_REVISION" | tee "$OUT/run-metadata.txt"
git status --short > "$OUT/worktree-status-at-start.txt"
git diff --binary > "$OUT/tracked-worktree-at-start.diff"
shasum -a 256 "$OUT/tracked-worktree-at-start.diff" >> "$OUT/run-metadata.txt"
printf 'flags=BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1; release; skip-build; disable-sandbox\n' >> "$OUT/run-metadata.txt"
printf 'parallel_workers=9\nparallel_exclusions=DisplayRebuildTests ClickFlickerTests SameFrameSkipTests VerticalDualDisplayTests RenderSurfaceTests FrameLoopProbeTests\n' >> "$OUT/run-metadata.txt"
printf 'serial_filter=DisplayRebuildTests|ClickFlickerTests|SameFrameSkipTests|VerticalDualDisplayTests|RenderSurfaceTests|FrameLoopProbeTests\n' >> "$OUT/run-metadata.txt"

export BALLOON_SLOW_TESTS=1
export VECLIB_MAXIMUM_THREADS=1

PARALLEL_START="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
printf 'parallel_start_utc=%s\n' "$PARALLEL_START" | tee -a "$OUT/run-metadata.txt"
swift test -c release --skip-build --disable-sandbox --parallel --num-workers 9 \
  --skip DisplayRebuildTests \
  --skip ClickFlickerTests \
  --skip SameFrameSkipTests \
  --skip VerticalDualDisplayTests \
  --skip RenderSurfaceTests \
  --skip FrameLoopProbeTests \
  2>&1 | tee "$OUT/parallel.log"
PARALLEL_STATUS=${PIPESTATUS[0]}
printf 'parallel_exit=%s\nparallel_end_utc=%s\n' "$PARALLEL_STATUS" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" | tee -a "$OUT/run-metadata.txt"
SERIAL_START="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
printf 'serial_start_utc=%s\n' "$SERIAL_START" | tee -a "$OUT/run-metadata.txt"
swift test -c release --skip-build --disable-sandbox \
  --filter 'DisplayRebuildTests|ClickFlickerTests|SameFrameSkipTests|VerticalDualDisplayTests|RenderSurfaceTests|FrameLoopProbeTests' \
  2>&1 | tee "$OUT/gui-serial.log"
SERIAL_STATUS=${PIPESTATUS[0]}
printf 'serial_exit=%s\nserial_end_utc=%s\n' "$SERIAL_STATUS" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" | tee -a "$OUT/run-metadata.txt"
printf 'overall_exit=%s\nrun_end_utc=%s\n' "$SERIAL_STATUS" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" | tee -a "$OUT/run-metadata.txt"
if [[ "$PARALLEL_STATUS" != 0 ]]; then
  printf 'overall_exit=%s\n' "$PARALLEL_STATUS" | tee -a "$OUT/run-metadata.txt"
  exit "$PARALLEL_STATUS"
fi
exit "$SERIAL_STATUS"
