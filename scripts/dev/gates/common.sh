#!/bin/bash
# Shared paths for the probe gates (sourced by the other scripts here).
#   R          repository root (from this script's location)
#   GATE_TMP   output root, default $TMPDIR/balloonspace-gates (BS_GATE_TMP overrides); ordinary
#              gate output is tmp test data (data/test-data/README.md), never committed
#   VS         visible-spike binary, built on first use from scripts/dev/visible-spike/main.swift
#              (VISIBLE_SPIKE overrides)
R=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
GATE_TMP=${BS_GATE_TMP:-${TMPDIR:-/tmp}/balloonspace-gates}
VS=${VISIBLE_SPIKE:-$GATE_TMP/tools/visible-spike}
need_vs() {
  [ -x "$VS" ] && return 0
  mkdir -p "$(dirname "$VS")"
  swiftc -O "$R/scripts/dev/visible-spike/main.swift" -o "$VS"
}
