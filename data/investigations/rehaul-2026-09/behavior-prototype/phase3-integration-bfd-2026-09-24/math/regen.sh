#!/bin/bash
# Regenerates every red-control diff of this integration against the working-tree sources and rewrites red-registry.tsv:
# tools/make-table.py lists the versions (the ACD integration's regenerated diffs for R1-R110, RF, RA, RC, RD, RX, plus the
# boundary drag branch's R23, R59, R73, R94, R110; the branch's R111-R159 as RB1-RB49), tools/regen.py (copied from
# phase3-integration-acd-2026-09-24/math/tools) applies each version with fuzz 0 and keeps it when its removed and added
# lines are unchanged, otherwise anchors each change group on its removed lines alone; RB6 (difflib aligned the source diff
# differently from diff -u) and RY1-RY12 are written from
# tools/manual/RY*.py; since the Newton cap (NB-I3) R6, R15, R57 and RX7 (their fuzz-0 context no longer matches and
# R6, R57 and the first group of RX7 are pure insertions), RN1-RN5 and (after the independent review N1-N3) RN6-RN10 are
# written from tools/manual too; P3-H (phase3-p3h-retreat-2026-09-25) writes RX4, RX8 and RX11-RX14 from tools/manual (P3-H
# rewrote the first line of `ledgerInput` as `let input = ...`, the changed lines only gain that prefix) and adds RH1-RH4 and
# RH6-RH17 (RH5 of the design is the P3-M RR3), and after its independent review H1-H4 RH18-RH22; the P3-H follow-up
# (phase3-p3h-hold-2026-09-25, rigid-mode hold) adds RH23-RH29 and after its independent review F1-F5 RH30-RH34;
# Q78/F2 dead zone adds RH35. P3-E1 adds RE1, RE3, RE5, RE7-RE16 and writes R33 and RD31 from tools/manual
# (P3-E1 moved the inertial target into World.inertialTarget). regen-status.log lists the outcome per control.
set -euo pipefail
MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
# REGEN_OUT overrides the scratch directory (default unchanged); two regenerations must not share it.
OUT="${REGEN_OUT:-${TMPDIR:-/tmp}/balloon-v2-integ-bfd/regen}"
rm -rf "$OUT" && mkdir -p "$OUT"
python3 "$MATH/tools/make-table.py" "$PROTOTYPE" "$MATH/tools/regen-table.txt"
python3 "$MATH/tools/regen.py" "$PROTOTYPE" "$MATH/tools/regen-table.txt" "$OUT" > "$MATH/regen-status.log"
for name in R6 R15 R57 RX7 RB6 RY1 RY2 RY3 RY4 RY5 RY6 RY7 RY8 RY9 RY10 RY11 RY12 RN1 RN2 RN3 RN4 RN5 RN6 RN7 RN8 RN9 RN10 \
    RX4 RX8 RX11 RX12 RX13 RX14 RH1 RH2 RH3 RH4 RH6 RH7 RH8 RH9 RH10 RH11 RH12 RH13 RH14 RH15 RH16 RH17 \
    RH18 RH19 RH20 RH21 RH22 RH23 RH24 RH25 RH26 RH27 RH28 RH29 RH30 RH31 RH32 RH33 RH34 RH35 \
    RE1 RE3 RE5 RE7 RE8 RE9 RE10 RE11 RE12 RE13 RE14 RE15 RE16 R33 RD31 RS1 RS2 RS3 RS4 \
    R22 R23 R54 R72 RC24 RB5 RB8 RB11 RB16 RB17 RB18 RB34 RB42 RB47 \
    RA17 RD28 RD32 RD34 RD38 RX6 RX10; do
  python3 "$MATH/tools/mkdiff.py" "$PROTOTYPE" "$OUT/red-$name.diff" "$MATH/tools/manual/$name.py"
done
for name in RZ1 RZ2 RZ3 RZ4; do
  python3 "$MATH/tools/mkdiff.py" "$PROTOTYPE" "$OUT/red-$name.diff" "$MATH/tools/manual/$name.py"
done
for name in RD41 RD42 RD43 RD44 RD45 RD46 RD47 RD48; do
  python3 "$MATH/tools/mkdiff.py" "$PROTOTYPE" "$OUT/red-$name.diff" "$PROTOTYPE/phase3-p3d3-2026-09-26/math/red/$name.py"
done
# 本次合批只有新增编号，保留旧文件并用重生结果覆盖；如以后退役编号，
# 先将其移至项目__deprecated目录，不直接删除项目证据。
cp "$OUT"/red-*.diff "$MATH/"
python3 "$MATH/tools/registry.py" "$PROTOTYPE" "$MATH/regen-status.log" "$MATH/red-registry.tsv"
echo "$(ls "$MATH"/red-*.diff | wc -l | tr -d ' ') diffs; $(cut -d'|' -f4 "$MATH/regen-status.log" | sort | uniq -c | tr '\n' ' ')"
