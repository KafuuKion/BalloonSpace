#!/bin/bash
set -u
set +e
ROOT="~/Documents/Dev/BalloonSpace"
OUT="$ROOT/data/investigations/startup-2026-09-30/build3-user-feedback/external-round-1"
CTL="$ROOT/.build/release/balloonctl"
printf 'start_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$OUT/run-metadata.txt"
printf 'source=955608d6356656a406f73a9c2e8a39c7d924ce54\n' >> "$OUT/run-metadata.txt"
printf 'executable=%s\n' "$CTL" >> "$OUT/run-metadata.txt"
printf 'head=%s\n' "$(git -C "$ROOT" rev-parse HEAD)" >> "$OUT/run-metadata.txt"
run() {
  name="$1"; shift
  printf '%s\n' "command=$CTL $* --raw" >> "$OUT/commands.txt"
  printf 'capture_start_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$OUT/commands.txt"
  "$CTL" "$@" --raw > "$OUT/$name.json" 2> "$OUT/$name.stderr"
  code=$?
  printf 'exit=%s\n' "$code" >> "$OUT/commands.txt"
  printf 'capture_end_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$OUT/commands.txt"
}
run ping ping
run metrics metrics
run diagnostics retreat --write false
run displays displays --write false
run balloons list
run windows windows
run settings settings.get
printf 'end_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$OUT/run-metadata.txt"
