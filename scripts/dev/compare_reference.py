#!/usr/bin/env python3
"""把Swift参考试验输出与Python参考结果按开发指引§3.3的容差逐项对照，输出对照表（Markdown）与判定。

用法：
    python3 scripts/dev/compare_reference.py [swift_json] [python_json] [-o report.md]

默认：
    swift_json  = data/tests/swift-reference-run-latest.json（若不存在则取data/tests/下最新的swift-reference-run-*.json）
    python_json = data/physics/xpbd-experiment-results.json

容差（开发指引§3.3）：
    A  每次充气后面积与平衡压差相对误差 ≤ 0.5%
    B  左腔到60%、喉道λ>2、右腔到60%三个时刻之差 ≤ 1.0 s，且先后顺序一致
    C  面积最小比值 ≥ 0.93（Python参考0.9425）、穿透 ≤ 12 mm、动能 ≤ 1e-3 J，各标量相对误差 ≤ 5%
    D  最大边λ ≤ λ_max×1.01、平均λ相对误差 ≤ 0.5%、稳定判定一致
    E  0.5 s过渡下最大顶点速度 ≤ 1.5 m/s；各标量相对误差 ≤ 5%（0 s阶跃的极值只要求同量级）
"""
from __future__ import annotations

import argparse
import glob
import json
import math
import os
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]


def rel(a: float, b: float) -> float:
    if a == b:
        return 0.0
    den = max(abs(a), abs(b), 1e-300)
    return abs(a - b) / den


def fmt(x) -> str:
    if x is None:
        return "None"
    if isinstance(x, bool):
        return str(x)
    if isinstance(x, (int,)):
        return str(x)
    if isinstance(x, float):
        if x == 0:
            return "0"
        if abs(x) >= 1e4 or abs(x) < 1e-3:
            return f"{x:.4e}"
        return f"{x:.5g}"
    return str(x)


class Report:
    def __init__(self):
        self.rows: list[tuple[str, str, str, str, str, bool]] = []
        self.fail = 0

    def check(self, section: str, name: str, swift, python, tol_desc: str, ok: bool):
        self.rows.append((section, name, fmt(swift), fmt(python), tol_desc, ok))
        if not ok:
            self.fail += 1

    def rel_check(self, section, name, s, p, tol):
        r = rel(s, p)
        self.check(section, name, s, p, f"rel {r:.2e} ≤ {tol:g}", r <= tol)

    def abs_check(self, section, name, s, p, tol, unit=""):
        d = abs(s - p)
        self.check(section, name, s, p, f"abs {d:.3g}{unit} ≤ {tol:g}{unit}", d <= tol)

    def bound_check(self, section, name, s, bound, kind="≤"):
        ok = s <= bound if kind == "≤" else s >= bound
        self.check(section, name, s, None, f"{kind} {bound:g}", ok)

    def markdown(self, title: str) -> str:
        out = [f"# {title}", "", f"判定：{'全部通过' if self.fail == 0 else str(self.fail) + '项未通过'}", "",
               "| 试验 | 指标 | Swift | Python | 容差与实际 | 结果 |", "|---|---|---|---|---|---|"]
        for sec, name, s, p, tol, ok in self.rows:
            out.append(f"| {sec} | {name} | {s} | {p} | {tol} | {'通过' if ok else '未通过'} |")
        return "\n".join(out) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("swift_json", nargs="?")
    ap.add_argument("python_json", nargs="?", default=str(ROOT / "data" / "physics" / "xpbd-experiment-results.json"))
    ap.add_argument("-o", "--output")
    args = ap.parse_args()

    sj = args.swift_json
    if not sj:
        cands = sorted(glob.glob(str(ROOT / "data" / "tests" / "swift-reference-run-*.json")))
        if not cands:
            print("no swift result json", file=sys.stderr)
            return 2
        sj = cands[-1]
    S = json.loads(pathlib.Path(sj).read_text())
    P = json.loads(pathlib.Path(args.python_json).read_text())
    R = Report()

    # ---- A ----
    if S.get("A") and "A_single_chamber_inflation" in P:
        if "records" in S["A"]:
            rows = S["A"]["records"]  # harness直接输出的对象数组
        else:
            cols = S["A"]["recordColumns"]  # 从浏览器传回时压成的列表形式
            rows = [dict(zip(cols, r)) for r in S["A"]["recordRows"]]
        prec = P["A_single_chamber_inflation"]["records"]
        worst_area = worst_p = 0.0
        for s, p in zip(rows, prec):
            worst_area = max(worst_area, rel(s["area"], p["area_m2"]))
            worst_p = max(worst_p, rel(s["pressureEquilibrium"], p["dP_equilibrium_Pa"]))
        R.check("A", "28次充气面积最大相对误差", worst_area, 0.0, f"≤ 0.005", worst_area <= 0.005)
        R.check("A", "28次充气平衡压差最大相对误差", worst_p, 0.0, f"≤ 0.005", worst_p <= 0.005)
        R.rel_check("A", "第20次(标准)面积 m²", rows[19]["area"], prec[19]["area_m2"], 0.005)
        R.rel_check("A", "第20次(标准)平衡压差 Pa", rows[19]["pressureEquilibrium"], prec[19]["dP_equilibrium_Pa"], 0.005)
        R.rel_check("A", "第28次(过充)平衡压差 Pa", rows[27]["pressureEquilibrium"], prec[27]["dP_equilibrium_Pa"], 0.005)
        R.check("A", "最大动能 J", S["A"]["maxKineticEnergy"], P["A_single_chamber_inflation"]["max_kinetic_energy_J"],
                "≤ 1e-3", S["A"]["maxKineticEnergy"] <= 1e-3)
        worst_range = max(r["lambdaEdgeMax"] - r["lambdaEdgeMin"] for r in rows)
        R.check("A", "腔内边λ极差（28点最大）", worst_range, None, "≤ 1e-3", worst_range <= 1e-3)
        worst_analytic = max(rel(r["pressureEquilibrium"], r["pressureAnalytic"]) for r in rows)
        R.check("A", "平衡压差 vs 球解析式最大相对误差", worst_analytic, None, "≤ 0.005", worst_analytic <= 0.005)

    # ---- B ----
    if S.get("B") and "B_two_chamber_flow" in P:
        s, p = S["B"], P["B_two_chamber_flow"]
        for sk, pk, label in (("timeLeftReaches60Percent", "t_left_reaches_60pct_std_area_s", "左腔到60%标准面积 s"),
                              ("timeNeckLambdaExceeds2", "t_neck_lambda_exceeds_2_s", "喉道λ超过2 s"),
                              ("timeRightReaches60Percent", "t_right_reaches_60pct_std_area_s", "右腔到60%标准面积 s")):
            if s.get(sk) is None or p.get(pk) is None:
                R.check("B", label, s.get(sk), p.get(pk), "两边都应有值", s.get(sk) is not None and p.get(pk) is not None)
            else:
                R.abs_check("B", label, s[sk], p[pk], 1.0, " s")
        R.check("B", "顺序充气判定", s["sequentialInflationObserved"], p["sequential_inflation_observed"], "一致",
                s["sequentialInflationObserved"] == p["sequential_inflation_observed"])
        R.rel_check("B", "终态左腔面积 cm²", s["finalAreaLeftCm2"], p["final_A_left_cm2"], 0.02)
        R.rel_check("B", "终态右腔面积 cm²", s["finalAreaRightCm2"], p["final_A_right_cm2"], 0.02)
        R.rel_check("B", "终态左腔平衡压差 Pa", s["finalPressureLeft"], p["final_dP_left_Pa"], 0.02)
        R.rel_check("B", "1 s后左腔峰值压差 Pa", s["peakPressureLeftAfter1s"], p["peak_dP_left_Pa_after_1s"], 0.02)
        R.check("B", "共享喉道顶点", s["sharedThroatVertices"], p["shared_throat_vertices"], "一致",
                list(s["sharedThroatVertices"]) == list(p["shared_throat_vertices"]))
        ps = [s["finalPressureLeft"], s["finalPressureNeck"], s["finalPressureRight"]]
        spread = (max(ps) - min(ps)) / max(abs(max(ps)), 1e-12)
        R.check("B", "末态三区域平衡压差两两相差", spread, None, "≤ 0.01", spread <= 0.01)

    # ---- C ----
    if S.get("C") and "C_squeeze" in P:
        s, p = S["C"], P["C_squeeze"]
        R.bound_check("C", "最小面积比", s["minAreaRatio"], 0.93, "≥")
        R.rel_check("C", "最小面积比", s["minAreaRatio"], p["min_area_ratio"], 0.05)
        R.bound_check("C", "最大穿透 mm", s["maxWallPenetrationMm"], 12.0)
        R.rel_check("C", "最大穿透 mm（对照）", s["maxWallPenetrationMm"], p["max_wall_penetration_mm_world"], 0.05)
        R.bound_check("C", "最大动能 J", s["maxKineticEnergy"], 1e-3)
        R.rel_check("C", "最大挤压度", s["maxSqueezeMetric"], p["max_squeeze_metric"], 0.05)
        R.rel_check("C", "终态顶点高度 m", s["finalTopY"], p["final_top_y_m"], 0.05)
        R.rel_check("C", "终态平衡压差 Pa", s["finalPressureEquilibrium"], p["final_dP_equilibrium_Pa"], 0.05)
        R.rel_check("C", "全程最大边λ", s["edgeLambdaMaxOverRun"], p["edge_lambda_max_over_run"], 0.05)

    # ---- D ----
    if S.get("D") and "D_ambient_pressure_drop" in P:
        lam_max = S["derived"]["lambdaMax"]
        for s, p in zip(S["D"], P["D_ambient_pressure_drop"]):
            tag = f"p_env→{p['P_env_target_Pa']:g} Pa, {p['ramp_s']:g} s"
            R.rel_check("D", f"{tag} 终态平均λ", s["finalLambdaMean"], p["final_lam_mean"], 0.005)
            R.bound_check("D", f"{tag} 最大边λ", s["maxEdgeLambda"], lam_max * 1.01)
            R.check("D", f"{tag} 稳定判定", s["stable"], p["stable"], "一致", s["stable"] == p["stable"])
            if p["ramp_s"] > 0:
                R.bound_check("D", f"{tag} 最大顶点速度 m/s", s["maxVertexSpeed"], 0.1)

    # ---- E ----
    if S.get("E") and "E_gas_step_vs_ramp" in P:
        for s, p in zip(S["E"], P["E_gas_step_vs_ramp"]):
            tag = f"{p['case']} {p['ramp_s']:g} s"
            R.rel_check("E", f"{tag} 2 s后平均λ", s["lambdaMeanAfter2s"], p["lam_mean_after_2s"], 0.005)
            if p["ramp_s"] >= 0.5:
                R.bound_check("E", f"{tag} 最大顶点速度 m/s", s["maxVertexSpeed"], 1.5)
                R.rel_check("E", f"{tag} 最大顶点速度（对照）", s["maxVertexSpeed"], p["max_vertex_speed_m_s"], 0.05)
            elif p["ramp_s"] > 0:
                R.rel_check("E", f"{tag} 最大顶点速度（对照）", s["maxVertexSpeed"], p["max_vertex_speed_m_s"], 0.05)
            else:
                same_order = 0.5 <= (s["maxVertexSpeed"] / max(p["max_vertex_speed_m_s"], 1e-12)) <= 2.0
                R.check("E", f"{tag} 最大顶点速度（阶跃，同量级）", s["maxVertexSpeed"], p["max_vertex_speed_m_s"],
                        "0.5x到2x", same_order)

    title = f"Swift内核与Python参考对照 ({os.path.basename(sj)})"
    md = R.markdown(title)
    if args.output:
        pathlib.Path(args.output).write_text(md)
        print(f"wrote {args.output}; failures={R.fail}")
    else:
        print(md)
    return 0 if R.fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
