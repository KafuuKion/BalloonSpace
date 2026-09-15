#!/usr/bin/env python3
"""
BalloonSpace 默认数值推导脚本。

用途：根据需求文档 4.1.4.3 / 4.1.4.4 中「以12英寸圆形气球为基准」的各项默认值口径，
把可查证的物理常数和明确标注为推测的材料参数代入，算出应用默认值，并输出到
data/physics/derived-defaults.json 与 derived-defaults.md。

口径说明（与 docs/physics-algorithm-design.md 第 3 节一致）：
1. 「mL」一律指气体在环境压强 P_env 与 20°C 下占据的体积（充气泵口径）。
2. 2D 模拟中的等效体积 V = c * A^(3/2)，c = 4/(3*sqrt(pi))，使圆盘对应同半径球体。
3. 球皮张力采用 Mooney-Rivlin 双轴薄膜张力 + 有限拉伸硬化因子：
   T(lam) = 2*t0*(C1 + C2*lam^2)*(1 - lam^-6) * H(lam)，
   H(lam) = 1 / (1 - ((lam^2 - 1)/(lam_max^2 - 1))^m)，lam -> lam_max 时 H -> 无限大。
   H 在远离 lam_max 时接近 1，只在极限附近陡升；这保证压力曲线保留「早峰、中谷、极限陡升」形态。
   （Gent 模型 1/(1-(I1-3)/Jm) 若按 lam_max=5.5 反推 Jm，会在 lam≈2.5 起就明显硬化并抹平谷值，故不用。）
   球形气球平衡压差 dP = 2*T/r = 2*T/(lam*r0)。
4. 标注为「推测」的参数：C1、C2、硬化指数 m、乳胶密度、气嘴口径。lam_std、lam_max、t0 自 2026-09-14 起由需求方实测平铺尺寸与项目约定给出。

运行：python3 scripts/physics/derive_defaults.py
"""
from __future__ import annotations

import json
import math
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "data" / "physics"
OUT_DIR.mkdir(parents=True, exist_ok=True)

# ---------------------------------------------------------------------------
# 可查证常数（来源见 data/physics/physics-data-sources.md）
# ---------------------------------------------------------------------------
R_GAS = 8.314462618          # J/(mol K)，CODATA 2022，精确值
G_STD = 9.80665              # m/s^2，标准重力，精确值
P_ATM = 101325.0             # Pa，标准大气压，精确值
T_ENV = 293.15               # K，20°C（NTP 口径）
INCH = 0.0254                # m

# 摩尔质量 g/mol（Engineering ToolBox 气体密度表）
MOLAR_MASS = {
    "air": 28.97,
    "helium": 4.0026,
    "hydrogen": 2.016,
    "co2": 44.01,
}
RHO_WATER_20C = 998.21       # kg/m^3，20°C 液态水（Engineering ToolBox 水密度表）
CD_SPHERE = 0.47             # 球体阻力系数，Re 约 1e3 到 2e5 区间常用取值；ToolBox 表给 0.5
C_ADDED_MASS_SPHERE = 0.5    # 球体附加质量系数（经典势流结果）

# ---------------------------------------------------------------------------
# 需求文档给定值
# ---------------------------------------------------------------------------
D_STD = 12 * INCH            # 标准状态直径 12 英寸
M_LATEX = 2.8e-3             # kg，需求给定 12 英寸加厚气球球皮重量
PUFFS_TO_STD = 20            # 20 次充气到标准
PUFFS_STD_TO_EMPTY = 20      # 20 次放气到未充气
LEAK_HOURS = 1.0             # 1 小时自然漏光
AUTO_INFLATE_SECONDS = 30.0  # 30 秒自动充到标准
OVER_RECOVER_SECONDS_AT_100 = 0.2  # 过充恢复速率 100 时 0.2 秒从极限回到标准
SCREEN_SCALE = 1 / 8         # 显示比例 1:8

# ---------------------------------------------------------------------------
# 需求方实测（2026-09-14，12 英寸气球未充气平铺，两张带尺照片，尺寸由需求方读出）
# 项目约定：「12 英寸」= 主体充到标准时的剪影宽度 30.48 cm，对应平铺宽 7.0 cm；极限状态主体宽度 16 英寸。
# ---------------------------------------------------------------------------
MEASURED = {
    "flat_total_length_cm": 13.5,   # 可充气部分含气嘴全长
    "flat_body_length_cm": 7.5,     # 主体长度
    "flat_body_width_cm": 7.0,      # 主体最宽处
    "flat_neck_length_cm": 6.0,     # 13.5 - 7.5
    "flat_neck_width_cm": 2.4,      # 照片估读，约 2.3 到 2.5 cm
    "standard_body_width_in": 12.0,
    "max_body_width_in": 16.0,
}
# 剪影方向（2D 模型用）拉伸比：充气宽度 / 平铺宽度。注意平铺是扁平双层，材料周向拉伸比约为其 π/2 倍（约 6.8），
# 2D 模型只用剪影方向的比值，周向张力偏低的部分由推测参数 C1 吸收。
LAM_STD_MEASURED = MEASURED["standard_body_width_in"] * INCH * 100 / MEASURED["flat_body_width_cm"]
LAM_MAX_MEASURED = MEASURED["max_body_width_in"] * INCH * 100 / MEASURED["flat_body_width_cm"]

# ---------------------------------------------------------------------------
# 推测参数（无可信来源，允许近似模拟；后续可实测替换）
# ---------------------------------------------------------------------------
GUESS = {
    "lam_std": LAM_STD_MEASURED,   # 已由实测替换：30.48 / 7.0 = 4.354（v1.2 之前为推测 3.5）
    "lam_max": LAM_MAX_MEASURED,   # 已由需求方约定替换：40.64 / 7.0 = 5.806（v1.2 之前为推测 5.5）
    "C1_Pa": 0.18e6,         # Mooney-Rivlin C1，天然橡胶量级 0.15 到 0.2 MPa
    "C2_over_C1": 0.10,      # C2/C1，天然橡胶常见量级
    "harden_exponent_m": 4.0,  # 有限拉伸硬化因子指数，越大则硬化越集中在极限附近
    "rho_latex": 930.0,      # kg/m^3，天然橡胶密度量级 0.91 到 0.95
    "nozzle_diameter_m": 0.008,  # 解开气嘴时有效出口直径 8 mm
    "discharge_coeff": 0.6,  # 孔口流量系数
}


_CJK = "\u4e00-\u9fff\u3000-\u303f\uff00-\uffef「」（）：，。"


def tighten(text: str) -> str:
    """去掉中文与英文/数字之间的空格（项目文档排版约定）。"""
    text = re.sub(rf"([{_CJK}]) +([A-Za-z0-9(\[])", r"\1\2", text)
    text = re.sub(rf"([A-Za-z0-9)\]%²³]) +([{_CJK}])", r"\1\2", text)
    return text


def c_vol() -> float:
    """2D 面积到等效体积的系数：V = c A^(3/2)，使圆盘对应同半径球。"""
    return 4.0 / (3.0 * math.sqrt(math.pi))


def harden_factor(lam: float, lam_max: float, m: float) -> float:
    """有限拉伸硬化因子 H(lam)，lam -> lam_max 时趋于无限大。"""
    x = (lam * lam - 1.0) / (lam_max * lam_max - 1.0)
    if x >= 1.0:
        return float("inf")
    if x <= 0.0:
        return 1.0
    return 1.0 / (1.0 - x ** m)


def membrane_tension(lam: float, t0: float, c1: float, c2: float, lam_max: float, m: float) -> float:
    """3D 双轴薄膜张力 T(lam) [N/m]。"""
    if lam <= 1.0:
        return 0.0
    return 2.0 * t0 * (c1 + c2 * lam * lam) * (1.0 - lam ** -6) * harden_factor(lam, lam_max, m)


def sphere_overpressure(lam: float, r0: float, t0: float, c1: float, c2: float, lam_max: float, m: float) -> float:
    """球形气球平衡压差 dP = 2T/(lam r0)。"""
    return 2.0 * membrane_tension(lam, t0, c1, c2, lam_max, m) / (lam * r0)


def local_extrema(curve):
    """返回 (峰值列表, 谷值列表)，用于核对压力曲线是否为 N 形。"""
    peaks, dips = [], []
    for i in range(1, len(curve) - 1):
        a, b, c = curve[i - 1][1], curve[i][1], curve[i + 1][1]
        if b > a and b >= c:
            peaks.append(curve[i])
        if b < a and b <= c:
            dips.append(curve[i])
    return peaks, dips


def main() -> None:
    lam_std = GUESS["lam_std"]
    lam_max = GUESS["lam_max"]
    c1 = GUESS["C1_Pa"]
    c2 = c1 * GUESS["C2_over_C1"]
    m_h = GUESS["harden_exponent_m"]

    r_std = D_STD / 2
    v_std = 4.0 / 3.0 * math.pi * r_std ** 3            # m^3
    area_std_3d = 4.0 * math.pi * r_std ** 2            # m^2
    # 未拉伸乳胶面积：直接用实测平铺尺寸（主体按椭圆、气嘴按矩形，双层），不再用 A_3D / lam^2 反推
    body_flat = math.pi / 4 * MEASURED["flat_body_length_cm"] * MEASURED["flat_body_width_cm"] * 1e-4
    neck_flat = MEASURED["flat_neck_length_cm"] * MEASURED["flat_neck_width_cm"] * 1e-4
    area_unstretched = 2.0 * (body_flat + neck_flat)   # m^2，双层
    t0 = M_LATEX / GUESS["rho_latex"] / area_unstretched  # 未拉伸厚度
    r0 = r_std / lam_std
    lam_circumferential = math.pi * D_STD / (2 * MEASURED["flat_body_width_cm"] * 1e-2)  # 材料周向拉伸比，仅记录

    dp_std = sphere_overpressure(lam_std, r0, t0, c1, c2, lam_max, m_h)
    # 找压力曲线峰值与谷值（用于验证 N 形）
    lams = [1.0 + i * 0.005 for i in range(1, int((lam_max - 1.0) / 0.005) - 1)]
    curve = [(l, sphere_overpressure(l, r0, t0, c1, c2, lam_max, m_h)) for l in lams]
    peaks, dips = local_extrema(curve)
    if not peaks or not dips:
        raise SystemExit("压力曲线不是 N 形，请检查材料参数：peaks=%r dips=%r" % (peaks[:2], dips[:2]))
    peak, dip = peaks[0], dips[0]
    (OUT_DIR / "pressure-curve.csv").write_text(
        "lambda,dP_Pa,T_N_per_m\n" + "\n".join(
            f"{l:.3f},{p:.3f},{membrane_tension(l, t0, c1, c2, lam_max, m_h):.5f}" for l, p in curve),
        encoding="utf-8")

    # 标准状态内含气体摩尔数（气体在球内压强 P_atm + dP）
    p_in_std = P_ATM + dp_std
    n_std = p_in_std * v_std / (R_GAS * T_ENV)
    # 极限状态
    r_max = r0 * lam_max
    v_max = 4.0 / 3.0 * math.pi * r_max ** 3
    dp_max_ref = sphere_overpressure(lam_max * 0.985, r0, t0, c1, c2, lam_max, m_h)  # 极限附近趋于无限大，取 98.5% 处参考
    n_max = (P_ATM + dp_max_ref) * v_max / (R_GAS * T_ENV)

    def mol_to_ml_ambient(n: float) -> float:
        return n * R_GAS * T_ENV / P_ATM * 1e6

    puff_ml = mol_to_ml_ambient(n_std) / PUFFS_TO_STD
    puff_ml_no_pressure = v_std * 1e6 / PUFFS_TO_STD
    deflate_ml = mol_to_ml_ambient(n_std) / PUFFS_STD_TO_EMPTY
    leak_ml_s = mol_to_ml_ambient(n_std) / (LEAK_HOURS * 3600.0)
    auto_ml_s = mol_to_ml_ambient(n_std) / AUTO_INFLATE_SECONDS
    over_recover_ml_s_at_100 = mol_to_ml_ambient(n_max - n_std) / OVER_RECOVER_SECONDS_AT_100

    # 气体质量、浮力、净升力、末速度（12 英寸标准球在空气中）
    rho_air = P_ATM * MOLAR_MASS["air"] * 1e-3 / (R_GAS * T_ENV)
    gases = {}
    frontal = math.pi * r_std ** 2
    for key, mm in MOLAR_MASS.items():
        rho_gas_inside = p_in_std * mm * 1e-3 / (R_GAS * T_ENV)
        m_gas = n_std * mm * 1e-3
        buoy = rho_air * v_std * G_STD
        weight = (M_LATEX + m_gas) * G_STD
        net_up = buoy - weight
        m_inertial = M_LATEX + m_gas + C_ADDED_MASS_SPHERE * rho_air * v_std
        a0 = net_up / m_inertial
        v_term = math.sqrt(abs(net_up) / (0.5 * rho_air * CD_SPHERE * frontal))
        gases[key] = {
            "molar_mass_g_per_mol": mm,
            "density_in_balloon_kg_m3": rho_gas_inside,
            "gas_mass_g": m_gas * 1e3,
            "net_lift_g": net_up / G_STD * 1e3,
            "initial_accel_with_added_mass_m_s2": a0,
            "terminal_speed_m_s": v_term,
            "terminal_direction": "up" if net_up > 0 else "down",
        }
    # 液态水做内容物
    m_water = RHO_WATER_20C * v_std
    gases["water_liquid"] = {
        "density_kg_m3": RHO_WATER_20C,
        "content_mass_kg": m_water,
        "net_lift_g": (rho_air * v_std - m_water - M_LATEX) * 1e3,
        "note": "12英寸球体积的液态水质量约14.8kg，等体积替换会得到极重的水球，见开放问题",
    }

    # 解开气嘴的喷射（空气，标准状态压差）
    a_noz = math.pi * (GUESS["nozzle_diameter_m"] / 2) ** 2
    rho_in = p_in_std * MOLAR_MASS["air"] * 1e-3 / (R_GAS * T_ENV)
    v_jet = math.sqrt(2 * dp_std / rho_in)
    q_jet = GUESS["discharge_coeff"] * a_noz * v_jet           # m^3/s
    thrust = rho_in * q_jet * v_jet
    empty_time = v_std / q_jet
    m_total_air = M_LATEX + n_std * MOLAR_MASS["air"] * 1e-3 + C_ADDED_MASS_SPHERE * rho_air * v_std

    # 屏幕比例：12 英寸球在屏幕上的直径
    on_screen_m = D_STD * SCREEN_SCALE

    result = {
        "constants": {
            "R_J_per_mol_K": R_GAS,
            "g_m_s2": G_STD,
            "P_atm_Pa": P_ATM,
            "T_env_K": T_ENV,
            "rho_air_20C_1atm_kg_m3": rho_air,
            "rho_water_20C_kg_m3": RHO_WATER_20C,
            "Cd_sphere": CD_SPHERE,
            "added_mass_coeff_sphere": C_ADDED_MASS_SPHERE,
            "area_to_volume_coeff_c": c_vol(),
        },
        "measured_flat_balloon": MEASURED | {"lam_std_silhouette": LAM_STD_MEASURED, "lam_max_silhouette": LAM_MAX_MEASURED,
                                              "lam_circumferential_material": lam_circumferential,
                                              "unstretched_area_two_layers_cm2": area_unstretched * 1e4},
        "guesses": GUESS | {"t0_unstretched_thickness_mm": t0 * 1e3, "r0_unstretched_radius_m": r0},
        "standard_balloon_12in": {
            "diameter_m": D_STD,
            "volume_L": v_std * 1e3,
            "overpressure_std_Pa": dp_std,
            "pressure_curve_peak": {"lam": peak[0], "dP_Pa": peak[1]},
            "pressure_curve_dip": {"lam": dip[0], "dP_Pa": dip[1]},
            "n_std_mol": n_std,
            "gas_volume_at_ambient_L": mol_to_ml_ambient(n_std) / 1e3,
            "max_state": {"lam": lam_max, "diameter_m": 2 * r_max, "volume_L": v_max * 1e3, "n_max_mol": n_max,
                            "overpressure_ref_Pa_at_98_5pct": dp_max_ref},
            "on_screen_diameter_m_at_1_8": on_screen_m,
            "on_screen_diameter_inch_at_1_8": on_screen_m / INCH,
        },
        "derived_defaults": {
            "single_inflate_mL": puff_ml,
            "single_inflate_mL_ignoring_overpressure": puff_ml_no_pressure,
            "single_deflate_mL": deflate_ml,
            "skin_leak_mL_per_s": leak_ml_s,
            "nozzle_leak_mL_per_s": leak_ml_s,
            "auto_inflate_mL_per_s": auto_ml_s,
            "over_inflation_recovery_mL_per_s_at_slider_100": over_recover_ml_s_at_100,
        },
        "gas_behaviour_12in_in_air": gases,
        "nozzle_jet_air_std": {
            "nozzle_diameter_mm": GUESS["nozzle_diameter_m"] * 1e3,
            "jet_speed_m_s": v_jet,
            "volume_flow_L_s": q_jet * 1e3,
            "thrust_N": thrust,
            "empty_time_s_at_constant_dp": empty_time,
            "initial_accel_m_s2_with_added_mass": thrust / m_total_air,
        },
    }

    (OUT_DIR / "derived-defaults.json").write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding="utf-8")

    md = []
    md.append("# BalloonSpace 默认数值推导结果\n")
    md.append("生成脚本：`scripts/physics/derive_defaults.py`。数值随脚本参数变化，本文件由脚本覆盖生成，不要手工编辑。\n")
    md.append("口径：mL 指环境压强与20°C下的气体体积；2D 面积到体积映射 V = c·A^(3/2)；材料参数中标注「推测」的项无可信来源。\n")
    md.append("## 标准 12 英寸气球\n")
    md.append("| 项目 | 数值 | 性质 |\n|---|---|---|")
    md.append(f"| 直径 | {D_STD:.4f} m | 需求给定 |")
    md.append(f"| 球体体积 | {v_std*1e3:.2f} L | 几何推导 |")
    md.append(f"| 球皮重量 | {M_LATEX*1e3:.1f} g | 需求给定 |")
    md.append(f"| 平铺尺寸（需求方实测） | 全长{MEASURED['flat_total_length_cm']} cm，主体{MEASURED['flat_body_length_cm']}×{MEASURED['flat_body_width_cm']} cm，气嘴约{MEASURED['flat_neck_length_cm']}×{MEASURED['flat_neck_width_cm']} cm | 实测（气嘴宽为照片估读） |")
    md.append(f"| 未拉伸乳胶面积（双层） | {area_unstretched*1e4:.0f} cm² | 由平铺尺寸推导 |")
    md.append(f"| 未拉伸厚度t0 | {t0*1e3:.3f} mm | 由重量、密度(推测)与平铺面积推导 |")
    md.append(f"| 标准拉伸比λ_std（剪影方向） | {lam_std:.3f} | 项目约定：12英寸宽 / 平铺宽7 cm |")
    md.append(f"| 极限拉伸比λ_max（剪影方向） | {lam_max:.3f} | 项目约定：极限主体宽16英寸 |")
    md.append(f"| 材料周向拉伸比（参考） | {lam_circumferential:.2f} | 平铺双层展开为管周长14 cm，2D模型不直接使用 |")
    md.append(f"| Mooney-Rivlin C1 / C2 | {c1/1e6:.3f} MPa / {c2/1e6:.4f} MPa | 推测（天然橡胶量级） |")
    md.append(f"| 硬化指数 m | {m_h} | 推测（控制极限附近陡升范围） |")
    md.append(f"| 标准状态内外压差 | {dp_std:.0f} Pa | 模型推导 |")
    md.append(f"| 压力曲线峰值 | λ={peak[0]:.3f}，{peak[1]:.0f} Pa | 模型推导（James-Guth 理论峰值在 7^(1/6)≈1.383） |")
    md.append(f"| 压力曲线谷值 | λ={dip[0]:.3f}，{dip[1]:.0f} Pa | 模型推导 |")
    md.append(f"| 标准状态气体量 | {n_std:.4f} mol，折合环境条件 {mol_to_ml_ambient(n_std)/1e3:.2f} L | 模型推导 |")
    md.append(f"| 极限状态直径 / 体积 | {2*r_max:.3f} m / {v_max*1e3:.1f} L | 模型推导 |")
    md.append(f"| 1:8 显示时屏幕直径 | {on_screen_m/INCH:.2f} 英寸 | 需求给定比例 |")
    md.append("\n## 应用默认值\n")
    md.append("| 设置项 | 默认值 | 需求口径 |\n|---|---|---|")
    md.append(f"| 单次充气量 | {puff_ml:.1f} mL | 20 次到标准，含压差修正（不修正为 {puff_ml_no_pressure:.1f} mL） |")
    md.append(f"| 单次放气量 | {deflate_ml:.1f} mL | 20 次从标准到未充气 |")
    md.append(f"| 球皮自然漏气速率 | {leak_ml_s:.2f} mL/s | 1 小时从标准漏到未充气 |")
    md.append(f"| 气嘴自然漏气速率 | {leak_ml_s:.2f} mL/s | 同上 |")
    md.append(f"| 自动充气速率 | {auto_ml_s:.0f} mL/s | 30 秒从未充气到标准 |")
    md.append(f"| 过充恢复速率=100 对应 | {over_recover_ml_s_at_100:.0f} mL/s | 0.2 秒从极限回到标准 |")
    md.append("\n## 12 英寸球在空气中的运动特性（含附加质量）\n")
    md.append("| 内容物 | 气体质量 | 净升力 | 初始加速度 | 末速度 |\n|---|---|---|---|---|")
    for key in ("air", "helium", "hydrogen", "co2"):
        g = gases[key]
        md.append(f"| {key} | {g['gas_mass_g']:.2f} g | {g['net_lift_g']:.2f} g | {g['initial_accel_with_added_mass_m_s2']:.2f} m/s² | {g['terminal_speed_m_s']:.2f} m/s（{g['terminal_direction']}） |")
    md.append(f"| 液态水 | {m_water:.2f} kg | {gases['water_liquid']['net_lift_g']/1e3:.2f} kg（向下） | - | - |")
    md.append("\n## 解开气嘴喷射（空气，标准压差，气嘴直径 %.0f mm 推测）\n" % (GUESS["nozzle_diameter_m"] * 1e3))
    md.append(f"喷口速度 {v_jet:.1f} m/s，体积流量 {q_jet*1e3:.2f} L/s，推力 {thrust:.3f} N，恒压差下排空约 {empty_time:.1f} s，初始加速度约 {thrust/m_total_air:.1f} m/s²。\n")
    (OUT_DIR / "derived-defaults.md").write_text(tighten("\n".join(md)) + "\n", encoding="utf-8")
    print(json.dumps(result["derived_defaults"], indent=2))
    print("std dP Pa:", round(dp_std), "peak:", peak, "dip:", dip, "t0 mm:", round(t0 * 1e3, 3))


if __name__ == "__main__":
    main()
