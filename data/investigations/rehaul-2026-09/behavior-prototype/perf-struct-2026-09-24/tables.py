#!/usr/bin/env python3
"""perf-struct: the README tables from results/ (python3 tables.py > tables.md; also writes summary.json)."""
import collections, json, math, os, statistics as st, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from compare import load, summary, compare, lines as raw_lines  # noqa: E402

SCENES = ["cost-1", "cost-2", "cost-3", "cost-5", "rebound-0.04-2", "squeeze"]
NAMES = {"cost-1": "1只", "cost-2": "2只", "cost-3": "3只", "cost-5": "5只", "rebound-0.04-2": "两球相撞", "squeeze": "挤压"}
TRACE = ["island", "dof", "lowrank", "outer", "maxCorr", "matScale", "ccd", "feas", "acc", "halv", "bound", "gnorm",
         "eB", "eA", "kind", "cross", "ground", "self", "rows"]
out = {}


def table(header, rows):
    print("|" + "|".join(header) + "|")
    print("|" + "|".join("---" for _ in header) + "|")
    for r in rows:
        print("|" + "|".join(str(c) for c in r) + "|")
    print()


def buckets(arm, scene):
    lines = [json.loads(l) for l in raw_lines(os.path.join(HERE, "results", arm, f"profile-{scene}.ndjson"))]
    nodes = lines[-1]
    frames = [l for l in lines if l.get("kind") == "frame"]
    names, parents = nodes["names"], nodes["parents"]
    total = collections.Counter()
    calls = collections.Counter()
    for f in frames:
        for i, v in enumerate(f["nanoseconds"]):
            if i:
                p, j = [], i
                while j > 0:
                    p.append(names[j]); j = parents[j]
                total["/".join(reversed(p))] += v
        for i, v in enumerate(f["calls"]):
            if i:
                p, j = [], i
                while j > 0:
                    p.append(names[j]); j = parents[j]
                calls["/".join(reversed(p))] += v
    return total, calls, len(frames)


CATEGORIES = [
    ("材料装配（形状加耗散）", lambda p: p.endswith("/material")),
    ("其余逐球装配（惯性、阻力、面积、自接触）", lambda p: "bodySystem" in p and not p.endswith("/material")),
    ("跨球接触、地面与合并", lambda p: any(p.endswith(s) for s in ["/cross", "/ground", "/merge"]) or (p.endswith("Assemble") and "solveSegment" in p)),
    ("K0值散射", lambda p: p.endswith("/scatter")),
    ("数值分解", lambda p: p.endswith("/factor")),
    ("低秩右端求解", lambda p: p.endswith("/lowRankRHS")),
    ("稠密右端求解", lambda p: p.endswith("/denseRHS")),
    ("Schur小系统与回代", lambda p: p.endswith("/schurSmall") or p.endswith("/schurBack") or p.endswith("/linear")),
    ("三角可行（Newton、seed、接受）", lambda p: "triangle" in p),
    ("CCD（Newton）", lambda p: p.endswith("solveSegment/ccd")),
    ("布局", lambda p: p.endswith("/layout")),
    ("seed（除三角与布局）", lambda p: p == "step/seed" or (p.startswith("step/seed/") and not p.endswith("layout") and "triangle" not in p)),
    ("接受检查（除三角与布局）", lambda p: p == "step/acceptance" or (p.startswith("step/acceptance/") and not p.endswith("layout") and "triangle" not in p)),
    ("段诊断（除布局）", lambda p: p == "step/segDiag" or (p.startswith("step/segDiag/") and not p.endswith("layout"))),
    ("step前状态检查", lambda p: p.startswith("step/stepCheck")),
    ("solveIsland其余（含trace计算）", lambda p: p == "step/solveSegment"),
]


def categorize(total):
    s = sum(total.values())
    result = collections.OrderedDict((name, 0) for name, _ in CATEGORIES)
    result["其余"] = 0
    for path, v in total.items():
        for name, test in CATEGORIES:
            if test(path):
                result[name] += v
                break
        else:
            result["其余"] += v
    return {k: 100.0 * v / s for k, v in result.items()}


def trace_rows(arm, scene):
    frames = load(arm, scene)
    recs = [dict(zip(TRACE, r)) for f in frames for r in f["trace"]]
    solves = []
    for r in recs:
        if r["outer"] == 0:
            solves.append([r])
        else:
            solves[-1].append(r)
    kinds = collections.Counter()
    for r in recs:
        if r["kind"] == 1:
            kinds["verify"] += 1
        elif r["kind"] == 2:
            kinds["stalled"] += 1
        elif r["ccd"] >= 0 and r["feas"] < 1:
            kinds["ccd"] += 1
        else:
            kinds["full"] += 1
    n = [len(s) for s in solves]
    budget = sum(1 for s in solves if len(s) == 8 and s[-1]["kind"] != 1)
    # tail contraction: ratio of consecutive corrections among full steps after the last CCD-limited step
    # tail contraction of the solves that used the whole budget: ratio of consecutive corrections over the full steps
    # after the last CCD-limited step (linear convergence shows as a ratio well above the quadratic value)
    ratios = []
    for s in solves:
        if len(s) < 8 or s[-1]["kind"] == 1:
            continue
        last_ccd = max((i for i, r in enumerate(s) if r["ccd"] >= 0 and r["feas"] < 1), default=-1)
        tail = s[last_ccd + 1:]
        for a, b in zip(tail, tail[1:]):
            if a["maxCorr"] > 0 and a["acc"] == 1.0:
                ratios.append(b["maxCorr"] / a["maxCorr"])
    multi = [s for s in solves if s[0]["dof"] > 648]
    bound = [r["bound"] / r["maxCorr"] for r in recs if r["kind"] == 1 and r["maxCorr"] > 0]
    return dict(solves=len(solves), outers=len(recs), mean=st.mean(n), max=max(n), budgetExhausted=budget,
                hist={k: sum(1 for x in n if lo <= x <= hi) for k, (lo, hi) in {"1-2": (1, 2), "3-4": (3, 4), "5-7": (5, 7), "8": (8, 8)}.items()},
                kinds=dict(kinds), tailRatioMedian=st.median(ratios) if ratios else float("nan"), tailRatios=len(ratios),
                multiSolves=len(multi), multiMean=st.mean([len(s) for s in multi]) if multi else float("nan"),
                boundRatioMin=min(bound), boundRatioMedian=st.median(bound),
                ccdFractionMedian=st.median([r["ccd"] for r in recs if r["ccd"] >= 0]) if any(r["ccd"] >= 0 for r in recs) else float("nan"))


def main():
    base = "base-portable-diagoff"
    print("## 基线（main 32e8405，portable，诊断关（段状态开），单线程）\n")
    rows = []
    for sc in SCENES:
        s = summary(load(base, sc))
        f = load(base, sc)
        islands = st.mean(len(d) for x in f for d in x["islandDOFs"])
        rows.append([NAMES[sc], s["frames"], f"{s['insPerFrame']:.0f}", f"{s['threadMedian']:.1f}/{s['threadP99']:.1f}/{s['threadMax']:.1f}",
                     f"{s['wallMedian']:.1f}/{s['wallP99']:.1f}", f"{s['ghz']:.2f}", f"{s['outerMean']:.2f}/{s['outerMax']}", f"{islands:.2f}"])
        out.setdefault("base", {})[sc] = s
    table(["场景", "帧", "指令/帧（百万）", "线程CPU中位/p99/最大（ms）", "墙钟中位/p99（ms）", "GHz中位", "每子步outer均值/最大", "每子步island"], rows)

    print("## 插桩分类占比（%，instr臂，同一次运行内墙钟之比）\n")
    cats = {sc: categorize(buckets("instr-portable-diagoff", sc)[0]) for sc in SCENES}
    out["categories"] = cats
    keys = list(next(iter(cats.values())).keys())
    table(["分类"] + [NAMES[s] for s in SCENES], [[k] + [f"{cats[s][k]:.1f}" for s in SCENES] for k in keys])

    print("## 每次island求解的outer（instr臂的trace）\n")
    rows = []
    for sc in SCENES:
        t = trace_rows("instr-portable-diagoff", sc)
        out.setdefault("trace", {})[sc] = t
        rows.append([NAMES[sc], t["solves"], f"{t['mean']:.2f}", t["max"], t["hist"]["1-2"], t["hist"]["3-4"], t["hist"]["5-7"], t["hist"]["8"],
                     t["budgetExhausted"], t["kinds"].get("verify", 0), t["kinds"].get("full", 0), t["kinds"].get("ccd", 0),
                     f"{t['ccdFractionMedian']:.3g}", f"{t['tailRatioMedian']:.2f}（{t['tailRatios']}）", f"{t['boundRatioMin']:.0f}"])
    table(["场景", "island求解", "outer均值", "最大", "1-2次", "3-4次", "5-7次", "8次", "用尽预算未收敛", "确认收敛的outer", "整步outer", "CCD限步outer",
           "CCD分数中位", "用尽预算者CCD后相邻修正比中位（对数）", "梯度界/实际修正最小"], rows)

    print("## 不改数值的臂（相对base，portable，诊断关）\n")
    arms = [("opt-treesolve-portable-diagoff", "T 按树求低秩右端"), ("opt-scatter-portable-diagoff", "S 装配即散射"),
            ("opt-tri-portable-diagoff", "F 三角可行无临时数组"), ("opt-layout-portable-diagoff", "L 布局按精确键复用"),
            ("par-t1", "T+P（1线程）"), ("par-t4", "T+P（4线程）"), ("nochange-t1", "T+P+S+F+L（1线程）"), ("nochange-t4", "T+P+S+F+L（4线程）")]
    rows = []
    for arm, label in arms:
        if not os.path.isdir(os.path.join(HERE, "results", arm)):
            continue
        c = compare(base, arm)
        out.setdefault("arms", {})[arm] = c
        cells = []
        for sc in SCENES:
            r = c.get(sc)
            if r is None:
                cells.append("-"); continue
            same = "同" if r["identical"] else ("帧数不等" if not r["sameLength"] else "异")
            cells.append(f"{r['instructionRatio']:.3f}，{same}")
        rows.append([label] + cells)
    table(["臂"] + [NAMES[s] for s in SCENES], rows)
    print("（每格：全场景总指令比（进程全部线程），逐帧stateHash与recordHash是否全部相同）\n")
    rows = []
    for arm, label in arms:
        if arm not in out.get("arms", {}):
            continue
        c = out["arms"][arm]
        rows.append([label] + [f"{c[s]['arm']['wallMedian']:.1f}/{c[s]['arm']['wallP99']:.1f}" if s in c else "-" for s in SCENES])
    rows.insert(0, ["base"] + [f"{out['base'][s]['wallMedian']:.1f}/{out['base'][s]['wallP99']:.1f}" for s in SCENES])
    table(["臂（墙钟中位/p99，ms，全部帧，高负载下）"] + [NAMES[s] for s in SCENES], rows)

    for arm, title in [("instr-nochange", "不改数值五项之后"), ("instr-combo3fb", "不改数值五项加热启动、1e-6m与弦牛顿1e-3m之后")]:
        if not os.path.isdir(os.path.join(HERE, "results", arm)):
            continue
        print(f"## 剖析：{title}（%，{arm}，单线程插桩）\n")
        cats2 = {sc: categorize(buckets(arm, sc)[0]) for sc in SCENES}
        out.setdefault("postCategories", {})[arm] = cats2
        keys2 = [k for k in cats2[SCENES[0]].keys() if any(cats2[s][k] >= 0.5 for s in SCENES)]
        table(["分类"] + [NAMES[s] for s in SCENES], [[k] + [f"{cats2[s][k]:.1f}" for s in SCENES] for k in keys2])

    # timing rounds: results/timing-<arm>-<tag>; by default the tags r<n> of this batch, or those starting with argv[1]
    tags = sorted({d[len("timing-base-"):] for d in os.listdir(os.path.join(HERE, "results")) if d.startswith("timing-base-")})
    tags = [x for x in tags if x[:1] == "r" and x[1:].isdigit()] if len(sys.argv) < 2 else [x for x in tags if x.startswith(sys.argv[1])]
    if tags:
        print(f"## 计时轮（{'、'.join(tags)}，四臂逐场景轮换，每帧取各轮墙钟的中位）\n")
        arms_t = [("base", "base"), ("nochange-t1", "不改数值五项（1线程）"), ("nochange-t4", "不改数值五项（4线程）"),
                  ("knob-t4", "再加热启动、1e-6m与弦牛顿1e-3m（4线程）")]
        rows = []
        per = {}
        for arm, label in arms_t:
            cells = []
            for sc in SCENES:
                runs = [load(f"timing-{arm}-{tag}", sc) for tag in tags]
                runs = [r for r in runs if r]
                if not runs:
                    cells.append("-"); continue
                n = min(len(r) for r in runs)
                wall = [st.median(1e3 * r[i]["wallSeconds"] for r in runs) for i in range(n)]
                per[(arm, sc)] = wall
                over = sum(1 for w in wall if w > 1e3 / 120)
                ratio = ""
                if arm != "base" and ("base", sc) in per:
                    b = per[("base", sc)]
                    m = min(len(b), len(wall))
                    ratio = f"，比{st.median(wall[i] / b[i] for i in range(m)):.2f}"
                s = sorted(wall)
                cells.append(f"{st.median(wall):.1f}/{s[min(len(s) - 1, int(0.99 * len(s)))]:.1f}/{max(wall):.1f}，超预算{over}/{len(wall)}{ratio}")
            rows.append([label] + cells)
        table(["臂（墙钟中位/p99/最大ms，超8.33ms的帧，逐帧比中位）"] + [NAMES[s] for s in SCENES], rows)
        out["timing"] = {f"{a}|{s}": v for (a, s), v in per.items()}

    knobs = [("ref", "无旋钮"), ("tol6", "位移容差1e-6m"), ("tol5", "位移容差1e-5m"), ("d7", "能量判据δ=1e-7m"), ("d6", "能量判据δ=1e-6m"),
             ("warm", "seed热启动"), ("chord", "弦牛顿（修正<1e-5m时复用K0分解）"), ("chord3", "弦牛顿（修正<1e-3m时复用）"), ("combo", "热启动+1e-6m+弦牛顿1e-5m"),
             ("wc3", "热启动+弦牛顿1e-3m（容差不变）"), ("combo3", "热启动+1e-6m+弦牛顿1e-3m"), ("tol6c3", "1e-6m+弦牛顿1e-3m"), ("wt5c3", "热启动+1e-5m+弦牛顿1e-3m"), ("b4", "outer预算4"), ("b3", "outer预算3")]
    if os.path.isdir(os.path.join(HERE, "results", "knob-ref-diagoff")):
        print("## 改数值的旋钮：工作量（相对knob-ref，诊断关）\n")
        rows = []
        for k, label in knobs:
            arm = f"knob-{k}-diagoff"
            if not os.path.isdir(os.path.join(HERE, "results", arm)):
                continue
            c = compare("knob-ref-diagoff", arm)
            out.setdefault("knobs", {})[k] = c
            rows.append([label] + [f"{c[s]['instructionRatio']:.3f}，outer {c[s]['outerRatio']:.2f}" if s in c else "-" for s in SCENES])
        table(["旋钮（指令比，outer总数比）"] + [NAMES[s] for s in SCENES], rows)
    dyn_path = os.path.join(HERE, "dyncompare.json")
    labels = dict(knobs)
    if True:
        labels["base-accelerate"] = "底噪：base的Accelerate后端（只差舍入）"
        labels["acc"] = "更准确的解（1e-9m、预算24）"
        labels["wc3"] = "热启动+弦牛顿1e-3m（容差不变）"
        labels["base"] = "base（1e-7m、预算8）"
        order = ["base-accelerate", "acc"] + [k for k, _ in knobs if k != "ref"] + ["warmfb", "combo3fb", "wt5c3fb"]
        labels.update({"warmfb": "seed热启动，失败时退回y", "combo3fb": "热启动+1e-6m+弦牛顿1e-3m，失败时退回y", "wt5c3fb": "热启动+1e-5m+弦牛顿1e-3m，失败时退回y",
                       "chord4": "弦牛顿（修正<1e-4m时复用）", "chord3": "弦牛顿（修正<1e-3m时复用）", "combo3": "热启动+1e-6m+弦牛顿1e-3m",
                       "tol6c3": "1e-6m+弦牛顿1e-3m", "wt5c3": "热启动+1e-5m+弦牛顿1e-3m"})
        def key(spec):
            name = spec.split(":")[1]
            if name.startswith("base-accelerate"):
                return "base-accelerate"
            if name.startswith("base-portable"):
                return "base"
            if name.startswith("knobfb-"):
                return name[len("knobfb-"):].replace("-diagon", "") + "fb"
            return name.replace("knob-", "").replace("-diagon", "")
    if os.path.exists(dyn_path):
        dyn = json.load(open(dyn_path))
        rows_by = collections.defaultdict(dict)
        for r in dyn:
            rows_by[key(r["spec"])][r["scene"]] = r
        print("## 改数值的旋钮：物理对照（相对base，诊断全开）\n")
        rows = []
        for k in order:
            if k not in rows_by:
                continue
            cells = []
            for sc in SCENES:
                r = rows_by[k].get(sc)
                if r is None:
                    cells.append("-"); continue
                a, b = r["reference"], r["arm"]
                status = "完成" if b["frames"] == a["frames"] else f"第{b['frames']}帧失败"
                if b["splits"]:
                    status += f"，拆分{b['splits']}"
                if b["selfCross"] + b["crossBody"] + b["wall"] + b["inverted"]:
                    status += "，交叉或反向"
                cells.append(f"{status}；{1e3 * r['maxCentroidDiff']:.3g}mm；{b['keLast30'] / a['keLast30']:.3f}；{b['residualEnd']:.2g}J"
                             + (f"；e {r['restitution'][1]:.4f}" if "restitution" in r else ""))
            rows.append([labels.get(k, k)] + cells)
        table(["旋钮"] + [NAMES[s] for s in SCENES], rows)
        base_res = {sc: rows_by["base-accelerate"][sc]["reference"]["residualEnd"] for sc in SCENES if sc in rows_by.get("base-accelerate", {})}
        print("（每格：状态；逐帧质心差的最大值；末30帧总动能与base之比；末帧能量账本残差（负为账本未计入的损失，正为未计入的增益），base为"
              + "、".join(f"{NAMES[sc]}{v:.2g}J" for sc, v in base_res.items())
              + (f"；两球相撞另给恢复系数，base为{rows_by['base-accelerate']['rebound-0.04-2']['restitution'][0]:.4f}" if 'base-accelerate' in rows_by else "") + "）\n")
    acc_path = os.path.join(HERE, "dyncompare-acc.json")
    if os.path.exists(acc_path):
        dyn = json.load(open(acc_path))
        rows_by = collections.defaultdict(dict)
        for r in dyn:
            rows_by[key(r["spec"])][r["scene"]] = r
        print("## 相对更准确的解的偏差（逐帧质心差的最大值，mm；诊断全开）\n")
        rows = []
        for k in ["base", "warm", "chord3", "wc3", "tol6", "combo3", "tol5", "b4"]:
            if k in rows_by:
                rows.append([labels.get(k, k)] + [
                    (f"{1e3 * rows_by[k][s]['maxCentroidDiff']:.3g}" + ("" if rows_by[k][s]["arm"]["frames"] == rows_by[k][s]["reference"]["frames"] else f"（第{rows_by[k][s]['arm']['frames']}帧失败）"))
                    if s in rows_by[k] else "-" for s in SCENES])
        table(["相对acc"] + [NAMES[s] for s in SCENES], rows)
    json.dump(out, open(os.path.join(HERE, "summary.json"), "w"), indent=1, default=str)


if __name__ == "__main__":
    main()
