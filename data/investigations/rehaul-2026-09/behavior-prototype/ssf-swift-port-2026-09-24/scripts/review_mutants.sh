#!/bin/bash
# Review S3: the two certifier faults the recorded red controls did not detect, rebuilt on copies in <tmp>/mutants and
# run against the new regressions (slit: C5 slit threshold 0.6 -> 0.1 on cases-review-cross.json; lin: CCD linear root
# r3 removed, `ssf selftest`). The evidence sources are not modified. Usage: review_mutants.sh <tmp>
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$(dirname "$HERE")/swift"
TMP="$1"
FILES="SSFJSON.swift SSFMath.swift SSFShared.swift SSFHoleBEM.swift SSFGenerator.swift SSFCertifier.swift SSFCertifierTests.swift SSFFlowTests.swift main.swift"
for k in slit lin; do
  rm -rf "$TMP/mutants/$k"; mkdir -p "$TMP/mutants/$k"; cp "$SRC"/*.swift "$TMP/mutants/$k/"
done
python3 - "$TMP/mutants" <<'PY'
import sys
m = sys.argv[1]
for k, old, new in (('slit', 'contains { $0 < 0.6 || $1 < 0.6 }', 'contains { $0 < 0.1 || $1 < 0.1 }'),
                    ('lin', 'let r3 = lin ? -c0 / c1 : Double.nan', 'let r3 = Double.nan')):
    p = f'{m}/{k}/SSFCertifier.swift'
    s = open(p).read()
    assert s.count(old) == 1, (k, old)
    open(p, 'w').write(s.replace(old, new))
PY
for k in slit lin; do
  (cd "$TMP/mutants/$k" && swiftc -swift-version 6 -O $FILES -o ssf)
done
"$TMP/mutants/slit/ssf" certcases "$TMP/cases-review-cross.json" "$TMP/mutants/slit/out"
"$TMP/mutants/lin/ssf" selftest "$TMP/mutants/lin/selftest.json" || true
