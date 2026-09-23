#!/usr/bin/env python3
"""Markdown tables of the README from profile-summary.json and opt-summary.json (perf profile 2026-09-24).

Usage: tables.py > tables.md
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = ["cost-1", "cost-2", "cost-3", "cost-5", "drop-round-normal", "drop-treble-normal", "rebound-0.04-2"]
LABEL = {"cost-1": "1只", "cost-2": "2只", "cost-3": "3只", "cost-5": "5只", "drop-round-normal": "round落地",
         "drop-treble-normal": "treble落地", "rebound-0.04-2": "两球相撞"}
CATEGORY = [
    ("pattern and symbolic", "稀疏pattern构建与符号分析"),
    ("Newton assembly", "Newton装配"),
    ("line-search assembly", "线搜索装配"),
    ("ledger", "账本"),
    ("factorization and solves", "数值分解、右端求解与Schur"),
    ("prediction and seed", "预测与seed"),
    ("line-search CCD and triangles", "线搜索CCD与三角可行"),
    ("acceptance", "接受检查"),
    ("diagnostics", "段诊断"),
    ("islands", "island构建与合并"),
    ("other", "其余"),
]
ITEMS = [
    ("pattern and symbolic", "pattern build (Set/Dictionary)", "pattern构建（Set/Dictionary）"),
    ("pattern and symbolic", "symbolic analysis", "符号分析"),
    ("Newton assembly", "material (shape+dissipation)", "Newton装配：材料（形状加耗散）"),
    ("Newton assembly", "biContact", "Newton装配：边界积分接触核"),
    ("Newton assembly", "self contact", "Newton装配：自接触其余"),
    ("Newton assembly", "island merge of body systems", "Newton装配：多球系统合并"),
    ("Newton assembly", "inertia+drag", "Newton装配：惯性与阻力"),
    ("Newton assembly", "area row", "Newton装配：面积行"),
    ("Newton assembly", "ground contact", "Newton装配：地面"),
    ("line-search assembly", "material (shape+dissipation)", "线搜索装配：材料"),
    ("line-search assembly", "lineEnergy exclusive", "线搜索装配：其余"),
    ("ledger", "dissipation assemblies", "账本：耗散分解的两次装配"),
    ("ledger", "ledger exclusive", "账本：其余"),
    ("factorization and solves", "numeric factorization", "数值分解"),
    ("factorization and solves", "low-rank right-hand sides", "低秩右端求解"),
    ("factorization and solves", "dense right-hand side", "稠密右端求解"),
    ("factorization and solves", "value scatter", "K0数值散射"),
    ("factorization and solves", "small Schur build and solve", "小Schur装配与求解"),
    ("factorization and solves", "Schur update", "Schur回代"),
    ("factorization and solves", "residual check", "残差核对"),
    ("prediction and seed", "seed space-time CCD", "seed时空CCD"),
    ("prediction and seed", "seed NNLS projection", "seed NNLS投影"),
    ("prediction and seed", "seed triangle check", "seed三角可行"),
    ("prediction and seed", "inertial prediction y", "惯性预测y"),
    ("line-search CCD and triangles", "line-search CCD", "线搜索CCD"),
    ("line-search CCD and triangles", "material-scale triangles", "线搜索三角可行"),
    ("acceptance", "end state", "接受：终态"),
    ("acceptance", "chord ccd", "接受：直弦CCD"),
    ("acceptance", "chord triangle", "接受：直弦三角"),
    ("acceptance", "polyline ccd", "接受：折线CCD"),
    ("diagnostics", "segment diagnostic (contact state, momentum)", "段诊断（接触状态、动量）"),
    ("other", "solveIsland exclusive", "solveIsland其余"),
    ("other", "pre-step state check", "step前状态检查"),
]


def main():
    profile = json.load(open(os.path.join(HERE, "profile-summary.json")))
    for arm in ["instr-portable", "instr-accelerate", "instr-opt-pattern+reuse+ccd+material+diagoff-portable"]:
        if arm not in profile["arms"]:
            continue
        a = profile["arms"][arm]
        print(f"\n{arm}: 分类占比（%，step墙钟）\n")
        print("|分类|" + "|".join(LABEL[r] for r in RUNS) + "|")
        print("|---|" + "---|" * len(RUNS))
        for key, name in CATEGORY:
            print(f"|{name}|" + "|".join(f"{a[r]['categories'].get(key, {'share': 0})['share'] * 100:.1f}" for r in RUNS) + "|")
        print(f"\n{arm}: 分项占比（%）\n")
        print("|分项|" + "|".join(LABEL[r] for r in RUNS) + "|")
        print("|---|" + "---|" * len(RUNS))
        for cat, item, name in ITEMS:
            vals = [a[r]["categories"].get(cat, {"items": {}})["items"].get(item, {"share": 0})["share"] * 100 for r in RUNS]
            if max(vals) < 0.3:
                continue
            print(f"|{name}|" + "|".join(f"{v:.1f}" for v in vals) + "|")
    base = profile["arms"].get("base-portable")
    acc = profile["arms"].get("base-accelerate")
    instr = profile["arms"].get("instr-portable")
    if base and instr:
        print("\n每帧工作量与调用次数（portable）\n")
        print("|场景|base指令/帧（百万）|插桩指令/帧|每子步outer（中位/90分位/最大/均值）|单岛最大DOF|每帧island求解|每帧pattern构建|每帧Newton装配|每帧线搜索装配|每帧全部装配|每帧CCD调用|每帧三角检查|")
        print("|---|---|---|---|---|---|---|---|---|---|---|---|")
        for r in RUNS:
            b, i = base[r], instr[r]
            o = i["outerPerSubstep"]
            c = i["callsPerFrame"]
            print(f"|{LABEL[r]}|{b['instructionsPerFrame']['median'] * 1e-6:.0f}|{i['instructionsPerFrame']['median'] * 1e-6:.0f}|{o['median']:.0f}/{o['p90']:.0f}/{o['max']}/{o['mean']:.2f}|{i['maxIslandDOF']}|{c['islandSolves']:.1f}|{c['patternBuilds']:.1f}|{c['newtonAssemblies']:.1f}|{c['lineSearchAssemblies']:.1f}|{c['allAssemblies']:.1f}|{c['ccdCalls']:.1f}|{c['triangleChecks']:.1f}|")
    if base and acc:
        print("\n未插桩每帧thread CPU（ms，中位/99分位）与频率（GHz，周期/CPU时间）\n")
        print("|场景|portable|portable GHz|Accelerate单线程|Accelerate GHz|指令比A/P|")
        print("|---|---|---|---|---|---|")
        for r in RUNS:
            p, q = base[r], acc[r]
            ghz = lambda s: s["cyclesPerFrame"]["median"] / s["threadCPUSecondsPerFrame"]["median"] * 1e-9
            print(f"|{LABEL[r]}|{p['threadCPUSecondsPerFrame']['median'] * 1e3:.1f}/{p['threadCPUSecondsPerFrame']['p99'] * 1e3:.1f}|{ghz(p):.2f}|{q['threadCPUSecondsPerFrame']['median'] * 1e3:.1f}/{q['threadCPUSecondsPerFrame']['p99'] * 1e3:.1f}|{ghz(q):.2f}|{q['totalInstructions'] / p['totalInstructions']:.3f}|")
    path = os.path.join(HERE, "opt-summary.json")
    if os.path.exists(path):
        opt = json.load(open(path))
        arms = list(next(iter(opt["runs"].values())).keys())
        print("\n优化臂：总指令比（相对base，同一代码路径的工作量，不受负载与核心类型影响）\n")
        print("|臂|" + "|".join(LABEL[r] for r in RUNS) + "|")
        print("|---|" + "---|" * len(RUNS))
        for arm in arms:
            cells = []
            for r in RUNS:
                rounds = opt["runs"][r][arm]["rounds"]
                v = next(iter(rounds.values()), None)
                cells.append("" if v is None else f"{v['instructionRatioToBase']:.3f}")
            print(f"|{arm}|" + "|".join(cells) + "|")
        print("\n优化臂：性能核上的每帧线程CPU（全部轮合并：每帧取它在性能核上运行的各轮的中位；ms为这些帧的中位，p99为其99分位，比为与base同帧配对之比的中位，括号内为配对帧数；「-」为不足20帧）\n")
        print("|臂|" + "|".join(LABEL[r] for r in RUNS) + "|")
        print("|---|" + "---|" * len(RUNS))
        for arm in arms:
            cells = []
            for r in RUNS:
                pl = opt["runs"][r][arm]["pooled"]
                ms = "-" if pl["performanceCoreMedianMs"] is None else f"{pl['performanceCoreMedianMs']:.1f}ms（p99 {pl['performanceCoreP99Ms']:.1f}）"
                ratio = "-" if pl["pairedRatio"] is None else f"{pl['pairedRatio']:.2f}"
                cells.append(f"{ms}，{ratio}（{pl['pairedFrames']}）")
            print(f"|{arm}|" + "|".join(cells) + "|")
        print("\n逐帧一致性（相对results/base-portable：recordHash为去掉计时字段的帧记录，stateHash为全部位置与速度的位模式）\n")
        print("|臂|" + "|".join(LABEL[r] for r in RUNS) + "|")
        print("|---|" + "---|" * len(RUNS))
        for arm in arms:
            cells = []
            for r in RUNS:
                rounds = list(opt["runs"][r][arm]["rounds"].values())
                if not rounds:
                    cells.append("")
                    continue
                rec = all(v["recordIdentical"] for v in rounds)
                st = all(v["stateIdentical"] for v in rounds)
                cells.append(("记录同" if rec else "记录异") + "、" + ("状态同" if st else "状态异"))
            print(f"|{arm}|" + "|".join(cells) + "|")


if __name__ == "__main__":
    main()
