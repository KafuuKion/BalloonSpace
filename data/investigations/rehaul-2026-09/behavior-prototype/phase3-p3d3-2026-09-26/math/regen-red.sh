#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
P="$(cd "$HERE/../.." && pwd)"
MKDIFF="$P/phase3-integration-bfd-2026-09-24/math/tools/mkdiff.py"
for id in RD41 RD42 RD43 RD44 RD45 RD46 RD47 RD48; do
  python3 "$MKDIFF" "$P" "$HERE/red-$id.diff" "$HERE/red/$id.py"
  (cd "$P" && patch --dry-run --fuzz=0 -p1 < "$HERE/red-$id.diff")
done
