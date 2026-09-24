#!/bin/bash
# Faults that the recorded red controls did not detect, rebuilt on copies in <tmp>/mutants and run against the review
# regressions. The evidence sources are not modified.
#   slit:      certifier C5 slit threshold 0.6 -> 0.1, on cases-review-cross.json
#   lin:       certifier CCD linear root r3 removed, `ssf selftest`
#   c3dn:      certifier C3 verdict ignores the D->N contacts, on cases-dn.json and on the recorded cases-red.json
#   rule2drop: generator keeps kappa0 in the flow while declaring the corrected kappa (rule 2 silently dropped), product
#              generation and product rules on jobs-rule2drop.json
# Usage: review_mutants.sh <tmp>
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$(dirname "$HERE")/swift"
TMP="$1"
FILES="SSFJSON.swift SSFMath.swift SSFShared.swift SSFHoleBEM.swift SSFGenerator.swift SSFCertifier.swift SSFCertifierTests.swift SSFFlowTests.swift main.swift"
KINDS="slit lin c3dn rule2drop"
for k in $KINDS; do
  mkdir -p "$TMP/mutants/$k"; cp "$SRC"/*.swift "$TMP/mutants/$k/"
done
python3 - "$TMP/mutants" <<'PY'
import sys
m = sys.argv[1]
for k, f, old, new in (
        ('slit', 'SSFCertifier.swift', 'contains { $0 < 0.6 || $1 < 0.6 }', 'contains { $0 < 0.1 || $1 < 0.1 }'),
        ('lin', 'SSFCertifier.swift', 'let r3 = lin ? -c0 / c1 : Double.nan', 'let r3 = Double.nan'),
        ('c3dn', 'SSFCertifier.swift', 'passed["C3"] = hitsDN.isEmpty && hitsNM.isEmpty && base > 0', 'passed["C3"] = hitsNM.isEmpty && base > 0'),
        ('rule2drop', 'SSFGenerator.swift', '        flow = try SourceFlow(nm, kappa: kappa, params: p)\n', '')):
    p = f'{m}/{k}/{f}'
    s = open(p).read()
    assert s.count(old) == 1, (k, old)
    open(p, 'w').write(s.replace(old, new))
PY
for k in $KINDS; do
  (cd "$TMP/mutants/$k" && swiftc -swift-version 6 -O $FILES -o ssf 2> build.log)
done
export VECLIB_MAXIMUM_THREADS=1
"$TMP/mutants/slit/ssf" certcases "$TMP/cases-review-cross.json" "$TMP/mutants/slit/out"
"$TMP/mutants/lin/ssf" selftest "$TMP/mutants/lin/selftest.json" || true
"$TMP/mutants/c3dn/ssf" certcases "$TMP/cases-dn.json" "$TMP/mutants/c3dn/dn"
"$TMP/mutants/c3dn/ssf" certcases "$TMP/cases-red.json" "$TMP/mutants/c3dn/red"
"$TMP/mutants/rule2drop/ssf" batch "$TMP/jobs-rule2drop.json" "$TMP/mutants/rule2drop/out" > "$TMP/mutants/rule2drop/batch.log"
