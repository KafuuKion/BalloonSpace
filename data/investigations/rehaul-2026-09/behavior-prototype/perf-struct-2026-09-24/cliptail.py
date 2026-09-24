#!/usr/bin/env python3
"""perf-struct: does the projected contact Hessian explain the linear tail? (README「审查与修复」P2)

Reads the trace of an arm built with arms/clipstat.py (default results/instr-clip) and splits it into island solves as
tables.py does. For the solves that used the whole budget of 8 without converging, the tail is the full-step outers
after the last CCD-limited one; the adjacent correction ratios (as in tables.py) are split by whether the earlier outer
had cross-body rows (only those groups are projected in these scenes; self contact clipped nothing), and reported next
to the clipped cross-body modes of those outers: their count, r = max clipped |eigenvalue| / min m/h^2, and the sum of
clipped |eigenvalues| over the sum of kept ones. The solves with cross-body rows that converged within 3 outers are
counted with how many of them also had clipped modes.
Usage: cliptail.py [<result name>]
"""
import os, statistics as st, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from compare import load  # noqa: E402
from tables import SCENES, NAMES, TRACE  # noqa: E402

FIELDS = TRACE + ["crossR", "crossNegSum", "crossPosSum", "otherR", "crossClipped"]


def q(values, p):
    s = sorted(values)
    return s[min(len(s) - 1, int(p * len(s)))] if s else float("nan")


def med(values):
    return f"{st.median(values):.2f}（{len(values)}）" if values else "-"


def main(arm):
    print("|场景|用尽预算者尾部相邻对：无跨球行|同：有跨球行|有跨球行者被剪模态数中位|有跨球行者r中位|被剪与保留跨球曲率之和的比中位|3次outer内收敛且有跨球行的求解（其中有被剪模态）|")
    print("|---|---|---|---|---|---|---|")
    for sc in SCENES:
        frames = load(arm, sc)
        recs = [dict(zip(FIELDS, r)) for f in frames for r in f["trace"]]
        solves = []
        for r in recs:
            if r["outer"] == 0:
                solves.append([r])
            else:
                solves[-1].append(r)
        nocross, cross, clipped, rs, share = [], [], [], [], []
        for s in solves:
            if len(s) < 8 or s[-1]["kind"] == 1:
                continue
            share += [r["crossNegSum"] / r["crossPosSum"] for r in s if r["crossPosSum"] > 0]
            last_ccd = max((i for i, r in enumerate(s) if r["ccd"] >= 0 and r["feas"] < 1), default=-1)
            tail = s[last_ccd + 1:]
            for a, b in zip(tail, tail[1:]):
                if a["maxCorr"] > 0 and a["acc"] == 1.0:
                    ratio = b["maxCorr"] / a["maxCorr"]
                    if a["cross"] == 0:
                        nocross.append(ratio)
                    else:
                        cross.append(ratio); clipped.append(a["crossClipped"]); rs.append(a["crossR"])
        fast = [s for s in solves if s[-1]["kind"] == 1 and len(s) <= 3 and any(r["cross"] > 0 for r in s)]
        fast_clipped = sum(1 for s in fast if any(r["crossClipped"] > 0 for r in s))
        print(f"|{NAMES[sc]}|{med(nocross)}|{med(cross)}|{q(clipped, 0.5):.0f}|{q(rs, 0.5):.3g}|{q(share, 0.5):.2g}|{len(fast)}（{fast_clipped}）|")
    print()
    print("（相邻修正比格式为「中位（对数）」；r为被剪跨球模态的最大|特征值|与island最小惯性m/h²之比；无跨球行的尾部是只有地面行的island（多数为单球），"
          "这些outer里没有被剪的跨球模态，自接触与外部几何在6个场景的全部outer里没有被剪的负模态）")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "instr-clip")
