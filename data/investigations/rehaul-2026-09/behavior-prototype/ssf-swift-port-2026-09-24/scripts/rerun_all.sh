#!/bin/bash
# Regenerate every Swift output behind results/ from the current sources, then the summaries. The Python dumps
# (python_reference_dump.py stagea|extra|cases into <tmp>/py) do not depend on the Swift code and are reused.
# Runs sequentially, single-threaded; about 15 minutes on the README machine. Usage: rerun_all.sh [<tmp>]
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="${1:-${TMPDIR:-/tmp}/ssf-swift-port}"
export VECLIB_MAXIMUM_THREADS=1
S="$(bash "$HERE/build.sh" | tail -1)"
python3 "$HERE/port_checks.py" jobs "$TMP"
cd "$TMP"
echo "start $(date)"
"$S" batch jobs-stagea-compat.json sw/stagea-compat > sw-stagea-compat.log
"$S" batch jobs-stagea-compat.json sw/stagea-compat-2 > sw-stagea-compat-2.log
"$S" batch jobs-stagea-product.json sw/stagea-product > sw-stagea-product.log
"$S" batch jobs-rule1.json sw/rule1 > sw-rule1.log
"$S" batch jobs-rule2.json sw/rule2 > sw-rule2.log
"$S" certcases cases-stagea-pyassets.json sw/certify-pyassets
"$S" certcases cases-red.json sw/red-certcases
"$S" batch jobs-red-regen.json sw/red-regen > sw-red-regen.log
"$S" edge sw/edge.json $(cat edge-inputs.txt)
"$S" poisson > sw/poisson.json
"$S" batch jobs-review.json sw/review > sw-review.log
"$S" selftest sw/review/selftest.json
"$S" certcases cases-review-cross.json sw/review-cross
"$S" certcases cases-dn.json sw/dn
echo "swift runs done $(date)"
bash "$HERE/review_mutants.sh" "$TMP"
echo "mutants done $(date)"
for k in stagea cases flow review; do python3 "$HERE/port_checks.py" $k "$TMP"; done
echo "done $(date)"
