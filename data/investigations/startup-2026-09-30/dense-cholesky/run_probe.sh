#!/bin/bash
set -uo pipefail
ROOT="~/Documents/Dev/BalloonSpace"
OUT="${DENSE_PROBE_OUT:-$ROOT/data/investigations/startup-2026-09-30/dense-cholesky}"
cd "$ROOT"
mkdir -p "$OUT"
if [[ -e "$OUT/run-metadata.txt" || -e "$OUT/swiftc.log" || -e "$OUT/probe-output.json" ]]; then
  printf 'Refusing to overwrite existing probe evidence in %s\n' "$OUT" >&2
  exit 2
fi
start="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
printf 'start_utc=%s\nsource_head=%s\nflags=VECLIB_MAXIMUM_THREADS=1; standalone swiftc; no SwiftPM\n' "$start" "$(git rev-parse HEAD)" > "$OUT/run-metadata.txt"
export VECLIB_MAXIMUM_THREADS=1
python3 "$ROOT/data/investigations/startup-2026-09-30/dense-cholesky/prepare_probe.py" "$OUT" > "$OUT/preparation.log" 2>&1
prep_status=$?
printf 'prepare_exit=%s\n' "$prep_status" | tee -a "$OUT/run-metadata.txt"
if [[ "$prep_status" != 0 ]]; then
  cat "$OUT/preparation.log"
  printf 'end_utc=%s\noverall_exit=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$prep_status" | tee -a "$OUT/run-metadata.txt"
  exit "$prep_status"
fi
compile_start="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
printf 'swiftc_start_utc=%s\n' "$compile_start" | tee -a "$OUT/run-metadata.txt"
mkdir -p "$OUT/module-cache"
swiftc -O -module-cache-path "$OUT/module-cache" "$OUT/dense-cholesky-probe.swift" -o "$OUT/dense-cholesky-probe" 2>&1 | tee "$OUT/swiftc.log"
compile_status=${PIPESTATUS[0]}
printf 'swiftc_exit=%s\nswiftc_end_utc=%s\n' "$compile_status" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" | tee -a "$OUT/run-metadata.txt"
if [[ "$compile_status" != 0 ]]; then
  printf 'overall_exit=%s\nend_utc=%s\n' "$compile_status" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" | tee -a "$OUT/run-metadata.txt"
  exit "$compile_status"
fi
run_start="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
printf 'probe_start_utc=%s\n' "$run_start" | tee -a "$OUT/run-metadata.txt"
"$OUT/dense-cholesky-probe" 2>&1 | tee "$OUT/probe-output.json"
run_status=${PIPESTATUS[0]}
printf 'probe_exit=%s\nprobe_end_utc=%s\noverall_exit=%s\nend_utc=%s\n' "$run_status" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$run_status" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" | tee -a "$OUT/run-metadata.txt"
exit "$run_status"
