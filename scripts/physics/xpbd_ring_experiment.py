#!/usr/bin/env python3
"""
BalloonBoard 2D 软体气球算法数值试验（纯 Python，不是产品代码）。

目的：在写 Swift 之前，用最小实现验证 docs/physics-algorithm-design.md 中的核心公式在
60 Hz × 4 子步、每子步 1 次约束投影（XPBD 小步长方案）下是否稳定，并能否复现需求描述的行为。

约束集合（v4，见设计文档 5.3 节）：
  - 腔面积硬约束（零柔度）：目标 A_eq 由「气体压差 = 膜张力压差」的 1D 平衡方程求解，张力的非线性律、
    有限拉伸硬上限和气体可压缩性都体现在 A_eq 里，不再作为独立动态约束；形状匹配目标同样取 A_eq；
  - 逐边「拉伸均匀化」约束（目标 = L0_e * 腔平均拉伸比），只做腔内再分配，不与面积约束竞争；
  - 逐边极限拉伸硬上限（保护性，正常情况由 A_eq 保证不触发）；
  - 按腔分簇的形状匹配（设计形状先验，同时是短波长稳定性的必要条件）；
  - 腔压差读数用均匀张力 virial：dP = T(lam) * P / A（平衡时与气体定律 nRT/V - P_env 一致）。
演进记录（保留在 data/physics/xpbd-experiment-results.json 与设计文档附录）：
  v1 把非线性张力放在逐边约束上：各边割线刚度不同，在 240 Hz 子步、每子步 1 轮投影的刚性区间里，
     残差按相对硬度而不是按力平衡分配，腔内拉伸比极不均匀并触顶爆炸。
  v2 改为腔级周长约束承载张力，与面积约束顺序或 2x2 联立求解：光滑模态精确（乘子压差 = 解析值），
     但标量周长约束在折角处过度修正，锯齿模态 4 个子步内发散。
  v3 张力只通过 A_eq 与压差读数进入，形状恢复交给形状匹配；试验 A/B/C 通过。
  v4 按 2026-09-14 审阅意见修正：面积约束改零柔度（原柔度 ∝ 1/P_env，低气压下失效）；形状匹配目标由
     A_free 改为 A_eq（原方案在试验 A 中造成 2% 压差偏差并在低气压下把环拉过极限）；A_eq 搜索上界加入
     A_max；试验 B 两腔共享喉道顶点并对目标取平均；新增试验 D（环境气压下降）与 E（气量一步到位对比过渡）。

三个试验：
  A. 单腔圆形气球逐次充气：比较模拟得到的腔内压差（virial 估计）与解析球形气球压力曲线；
     同时验证时间步稳定性（面积、能量不发散）。
  B. 双腔哑铃形气球从左腔充气：验证「先充左侧，再经喉道流向右侧」的顺序充气现象，
     以及 N 形压力曲线带来的两腔不对称平衡。
  C. 圆形气球被移动墙壁挤向固定墙壁：验证面积近似守恒（气体不可凭空消失）、不爆炸，
     以及挤压量指标随间隙变化；同时记录接触下逐边拉伸比可能超过 lam_max 的程度。
  D. 环境气压从 1 atm 线性降到 50 kPa / 10 kPa / 1 kPa / 0：验证低气压下气球停在极限形态而不发散。
  E. 气量一步到位与 0.2 s / 0.5 s 线性过渡对比：给「完全充气」「标准充气」「完全放气」定过渡时长口径。

输出：data/physics/plots/*.png 与 data/physics/xpbd-experiment-results.json。
运行：python3 scripts/physics/xpbd_ring_experiment.py
"""
from __future__ import annotations

import json
import math
import time
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
PLOTS = ROOT / "data" / "physics" / "plots"
PLOTS.mkdir(parents=True, exist_ok=True)
DEFAULTS = json.loads((ROOT / "data" / "physics" / "derived-defaults.json").read_text(encoding="utf-8"))

R_GAS = DEFAULTS["constants"]["R_J_per_mol_K"]
G = DEFAULTS["constants"]["g_m_s2"]
P_ENV = DEFAULTS["constants"]["P_atm_Pa"]
T_ENV = DEFAULTS["constants"]["T_env_K"]
RHO_ENV = DEFAULTS["constants"]["rho_air_20C_1atm_kg_m3"]
C_VOL = DEFAULTS["constants"]["area_to_volume_coeff_c"]
M_LATEX = 2.8e-3
M_AIR = 28.97e-3

GUESS = DEFAULTS["guesses"]
LAM_STD = GUESS["lam_std"]
LAM_MAX = GUESS["lam_max"]
C1 = GUESS["C1_Pa"]
C2 = C1 * GUESS["C2_over_C1"]
M_H = GUESS["harden_exponent_m"]
T0 = GUESS["t0_unstretched_thickness_mm"] * 1e-3

FPS = 60
SUBSTEPS = 4
DT = 1.0 / (FPS * SUBSTEPS)
BLOCK_ITERS = 2   # 腔级块约束每子步迭代次数（带乘子累计，仅 v2 遗留代码使用）
EQUALIZE_TO_EQUILIBRIUM = True  # v5：逐边均匀化目标取平衡拉伸比 lam_eq（False 则取当前周长的 lam，v3/v4 行为）


# ---------------------------------------------------------------------------
# 材料律
# ---------------------------------------------------------------------------
def harden(lam: float) -> float:
    x = (lam * lam - 1.0) / (LAM_MAX * LAM_MAX - 1.0)
    if x <= 0:
        return 1.0
    x = min(x, 0.999)
    return 1.0 / (1.0 - x ** M_H)


def tension(lam: float) -> float:
    """3D 膜张力 T(lam) [N/m]，单调递增。"""
    if lam <= 1.0:
        return 0.0
    return 2.0 * T0 * (C1 + C2 * lam * lam) * (1.0 - lam ** -6) * harden(lam)


def sphere_dp(lam: float, r0: float) -> float:
    return 2.0 * tension(lam) / (lam * r0)


# ---------------------------------------------------------------------------
# 几何工具
# ---------------------------------------------------------------------------
def poly_area(pts) -> float:
    a = 0.0
    n = len(pts)
    for i in range(n):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % n]
        a += x1 * y2 - x2 * y1
    return 0.5 * a


class Chamber:
    """腔：一段边界顶点序列 + 闭合用的喉道线段（自动由首尾顶点连成）。"""

    def __init__(self, name, vertex_ids, a_defl, a_std, n_mol):
        self.name = name
        self.ids = list(vertex_ids)
        self.a_defl = a_defl
        self.a_std = a_std
        self.v_std = C_VOL * a_std ** 1.5                      # 等效球体积
        self.c_prime = self.v_std / (a_std - a_defl) ** 1.5      # V = c'(A - A_defl)^(3/2)
        self.n = n_mol
        self.area = a_std
        self.dp_virial = 0.0
        self.dp_multiplier = 0.0   # 由面积约束拉格朗日乘子换算的压差（子步内累计后平均）
        self._dp_mult_acc = 0.0
        self._dp_mult_cnt = 0
        self.lam_mean = 1.0
        self.perimeter0 = 0.0      # 未拉伸周长（膜边 L0 之和）
        self.perimeter = 0.0
        self.is_throat = False     # 喉道区：不记自己的气体，目标面积由相邻腔施加的压差决定
        self.imposed_dp = 0.0
        self.lam_std = LAM_STD     # 该腔在标准状态下的预拉伸比（由标准压强标定，细的区域更小）
        self.cluster_ids = list(self.ids)  # 形状匹配簇：腔顶点 + 相邻喉道区顶点

    def volume(self, a=None):
        a = self.area if a is None else a
        return self.c_prime * max(a - self.a_defl, 0.0) ** 1.5

    def depth(self, a=None):
        """有效深度 D = dV/dA，用于把压差换成边上的力，并给张力乘以深度。

        团块腔（叶）：等效球模型 V = c'(A - A_defl)^(3/2)，D = 1.5 c' sqrt(A - A_defl)。
        管状腔（喉道区）：绕骨架旋转体模型 V = (π/4) w² ℓ，w = 剪影宽度，D = (π/2) w；
        以 w ≈ 2A/P（P 为两侧膜边总长，ℓ ≈ P/2）估计得 D = π A / P。
        等效球模型对细管给出的 D 偏小一个量级，会让细管的膜力在与相邻腔硬面积约束的拉扯中失守。
        """
        a = self.area if a is None else a
        if self.is_throat and self.perimeter > 0:
            d = math.pi * max(a, 1e-9) / self.perimeter
            d_floor = 0.1 * math.pi * self.a_std / max(self.perimeter0 * LAM_STD, 1e-9)
            return max(d, d_floor)
        d = 1.5 * self.c_prime * math.sqrt(max(a - self.a_defl, 0.0))
        d_floor = 0.1 * 1.5 * self.c_prime * math.sqrt(self.a_std - self.a_defl)
        return max(d, d_floor)

    def area_free(self):
        """气体在环境压强下自由占据的体积对应的面积。P_env -> 0 时为无限大。"""
        if P_ENV <= 0:
            return float("inf")
        v_free = self.n * R_GAS * T_ENV / P_ENV
        return self.a_defl + (v_free / self.c_prime) ** (2.0 / 3.0)

    def area_at_lambda(self, lam, perimeter_now, area_now):
        """当前形状自相似缩放到腔平均拉伸比 lam 时的面积。"""
        if perimeter_now <= 0 or self.perimeter0 <= 0:
            return area_now
        return area_now * (lam * self.perimeter0 / perimeter_now) ** 2

    def area_equilibrium(self, perimeter_now, area_now):
        """1D 平衡解：气体压差 = 膜张力压差（均匀张力 virial：dP = T(lam) * P / A）。

        以当前形状自相似缩放：P(A) = P_now * sqrt(A / A_now)，lam = P(A) / P0。
        返回平衡面积 A_eq；lam -> lam_max 时膜压差趋于无限大，A_eq 自然停在极限之下（硬上限由此产生）。
        """
        if self.n <= 0 or self.perimeter0 <= 0:
            return self.a_defl
        n_rt = self.n * R_GAS * T_ENV

        def f(a):
            v = self.volume(a)
            if v <= 1e-12:
                return float("inf")
            p_gas = n_rt / v - P_ENV
            per = perimeter_now * math.sqrt(a / area_now)
            lam = per / self.perimeter0
            dp_mem = tension(lam) * per / a if lam > 1.0 else 0.0
            return p_gas - dp_mem

        lo = self.a_defl * (1.0 + 1e-6)
        a_max = self.area_at_lambda(LAM_MAX, perimeter_now, area_now)
        hi = min(self.area_free() * 1.05, a_max * 1.02) + 1e-9
        if f(hi) > 0:
            return hi  # 膜完全不阻碍（不应发生，保护）
        for _ in range(40):
            mid = 0.5 * (lo + hi)
            if f(mid) > 0:
                lo = mid
            else:
                hi = mid
        return 0.5 * (lo + hi)

    def lambda_at_pressure(self, dp):
        """喉道区：给定施加压差 dp，用未充气参考几何均匀缩放求膜拉伸比（上升分支第一个根；超过峰值则取高分支）。

        不能用当前多边形做自相似缩放：喉道区面积由与相邻腔共享的角点决定，可能瞬时退化，
        由它推出的目标会失真并把中间顶点甩出去。
        """
        if self.perimeter0 <= 0 or dp <= 0:
            return 1.0
        k0 = self.perimeter0 / self.a_defl  # dp_mem(lam) = T(lam) * P0 lam / (A_defl lam^2) = T(lam) k0 / lam

        def dp_mem(lam):
            return tension(lam) * k0 / lam if lam > 1.0 else 0.0

        lo, hi = 1.0 + 1e-6, LAM_MAX * 0.98
        if dp_mem(hi) < dp:
            return hi
        steps = 64
        prev_l, prev_v = lo, dp_mem(lo) - dp
        if prev_v >= 0:
            # 施加压差小于 λ=1+1e-6 处的膜张力压差：根在 [1, lo] 内，取 λ≈1（否则扫描找不到变号而误取高分支）
            return lo
        found = None
        for k in range(1, steps + 1):
            lam = lo + (hi - lo) * k / steps
            v = dp_mem(lam) - dp
            if prev_v < 0 <= v:
                found = (prev_l, lam)
                break
            prev_l, prev_v = lam, v
        if found is None:
            return hi
        lo, hi = found
        for _ in range(30):
            mid = 0.5 * (lo + hi)
            if dp_mem(mid) - dp < 0:
                lo = mid
            else:
                hi = mid
        return 0.5 * (lo + hi)

    def area_at_pressure(self, dp, perimeter_now=None, area_now=None):
        """喉道区目标面积 = A_defl · lam_eq²（参考几何均匀缩放）。"""
        return self.a_defl * self.lambda_at_pressure(dp) ** 2

    def gas_stiffness(self):
        """等温气体作为面积约束的刚度 k = P_env (dV/dA)^2 / V。"""
        a = max(self.area, self.a_defl + 1e-6)
        v = max(self.volume(a), 1e-9)
        return P_ENV * self.depth(a) ** 2 / v

    def pressure_gas_law(self):
        """用当前实际面积代入气体定律。注意：面积约束 0.2% 的残差会被放大成约 280 Pa，只作诊断。"""
        v = max(self.volume(), 1e-9)
        return self.n * R_GAS * T_ENV / v - P_ENV

    def pressure_equilibrium(self):
        """平衡压差：n R T / V(A_eq) - P_env，A_eq 由当前形状（周长）求得。平衡时等于 virial；
        受挤压时周长变长、A_eq 变小、压差升高。这是腔间流动、喷射与显示统一使用的读数。"""
        if self.is_throat:
            return self.imposed_dp
        a_eq = self.area_equilibrium(max(self.perimeter, 1e-9), max(self.area, 1e-9))
        v = max(self.volume(a_eq), 1e-12)
        return self.n * R_GAS * T_ENV / v - P_ENV


class Balloon:
    def __init__(self, pts, chambers, l0_scale):
        self.x = [list(p) for p in pts]
        self.v = [[0.0, 0.0] for _ in pts]
        self.n_v = len(pts)
        self.chambers = chambers
        # 未拉伸边长 L0：以初始形状（标准状态）除以所属腔的 lam_std（l0_scale 仅作无归属边的回退）
        self.l0 = []
        for i in range(self.n_v):
            j = (i + 1) % self.n_v
            L = math.dist(self.x[i], self.x[j])
            self.l0.append(L * l0_scale)
        self.chamber_of_vertex = {}
        for ci, ch in enumerate(chambers):
            for vid in ch.ids:
                self.chamber_of_vertex[vid] = ci
        # 每个腔的膜边列表（跳过喉道闭合段）与未拉伸周长；每条膜边恰属于一个腔
        self.edge_owner = {}
        for ci, ch in enumerate(chambers):
            ch.edge_ids = []
            for k in range(len(ch.ids)):
                i, j = ch.ids[k], ch.ids[(k + 1) % len(ch.ids)]
                if (j - i) % self.n_v == 1:
                    ch.edge_ids.append(i)
                    self.edge_owner[i] = ci
        for ci, ch in enumerate(chambers):
            for e in ch.edge_ids:
                j = (e + 1) % self.n_v
                self.l0[e] = math.dist(self.x[e], self.x[j]) / ch.lam_std
            ch.perimeter0 = sum(self.l0[e] for e in ch.edge_ids)
        # 每顶点乳胶质量按 L0 分配
        total_l0 = sum(self.l0)
        self.m_latex = [M_LATEX * (self.l0[i - 1] + self.l0[i]) / (2 * total_l0) for i in range(self.n_v)]
        self.mass = list(self.m_latex)
        self.update_chamber_geometry()
        # 形状匹配用的参考形状（标准状态），按腔分簇
        self.rest = [list(p) for p in pts]
        self.rest_area = [ch.area for ch in chambers]
        self.frame_shape_match = 1.0

    # --- 腔几何 ---
    def chamber_polygon(self, ch):
        return [self.x[i] for i in ch.ids]

    def update_chamber_geometry(self):
        for ch in self.chambers:
            ch.area = poly_area(self.chamber_polygon(ch))

    def update_masses(self):
        # 乳胶 + 内含气体 + 附加质量，按腔分配到腔顶点
        self.mass = list(self.m_latex)
        for ch in self.chambers:
            m_gas = ch.n * M_AIR
            m_added = 0.5 * RHO_ENV * ch.volume()
            share = (m_gas + m_added) / len(ch.ids)
            for vid in ch.ids:
                self.mass[vid] += share

    def edge_chamber(self, i):
        return self.edge_owner.get(i)

    # --- 一个子步 ---
    def substep(self, dt, gravity=True, buoyancy=True, drag=True, walls=(), shape_match_beta=0.0, vertex_forces=None):
        self.update_masses()
        # 1. 预测位置
        x_prev = [list(p) for p in self.x]
        for i in range(self.n_v):
            m = self.mass[i]
            fx, fy = 0.0, 0.0
            if gravity:
                # 重力只作用于乳胶与气体质量，不作用于附加质量
                ch = self.chambers[self.chamber_of_vertex[i]] if i in self.chamber_of_vertex else None
                m_grav = self.m_latex[i] + (ch.n * M_AIR / len(ch.ids) if ch else 0.0)
                fy -= m_grav * G
            if buoyancy and i in self.chamber_of_vertex:
                ch = self.chambers[self.chamber_of_vertex[i]]
                fy += RHO_ENV * ch.volume() * G / len(ch.ids)
            if vertex_forces is not None:
                fx += vertex_forces[i][0]
                fy += vertex_forces[i][1]
            self.v[i][0] += dt * fx / m
            self.v[i][1] += dt * fy / m
        if drag:
            self.apply_drag_implicit(dt)
        for i in range(self.n_v):
            self.x[i][0] += dt * self.v[i][0]
            self.x[i][1] += dt * self.v[i][1]

        # 2. 约束投影（每子步 1 轮 Gauss-Seidel）
        #    v3：腔面积目标 = 含张力平衡的 A_eq（硬约束），张力不再作为独立动态约束；
        #    逐边只做拉伸均匀化 + 极限硬上限；形状由分簇形状匹配维持。
        #    投影顺序固定为：接触 -> 腔面积 -> 逐边 -> 形状匹配。接触放在最后会让硬接触
        #    逐子步「吃掉」面积（试验 C 中面积掉到 20%），放在最前则面积守恒 98%，残余穿透约 8 mm（世界尺度）。
        self.update_chamber_geometry()
        for wall in walls:
            self.project_wall(wall, dt)
        self.project_gas_area(dt)
        self.project_edges(dt)
        if shape_match_beta > 0:
            self.project_shape_matching(shape_match_beta)

        # 3. 速度更新
        inv_dt = 1.0 / dt
        for i in range(self.n_v):
            self.v[i][0] = (self.x[i][0] - x_prev[i][0]) * inv_dt
            self.v[i][1] = (self.x[i][1] - x_prev[i][1]) * inv_dt
        self.update_chamber_geometry()
        self.update_virial_pressure()

    def apply_drag_implicit(self, dt):
        # 逐边迎风阻力，隐式更新保证任意密度下稳定：v_n <- v_n / (1 + c |v_n| dt)
        cd = 0.47
        for i in range(self.n_v):
            j = (i + 1) % self.n_v
            ex = self.x[j][0] - self.x[i][0]
            ey = self.x[j][1] - self.x[i][1]
            L = math.hypot(ex, ey)
            if L < 1e-9:
                continue
            nx, ny = ey / L, -ex / L  # 逆时针多边形的外法向
            ci = self.edge_chamber(i)
            depth = self.chambers[ci].depth() if ci is not None else 0.05
            for vid in (i, j):
                vx, vy = self.v[vid]
                vn = vx * nx + vy * ny
                if vn <= 0:
                    continue  # 只对迎风面（沿外法向运动）施加压差阻力
                c = 0.5 * RHO_ENV * cd * (0.5 * L) * depth / self.mass[vid]
                vn_new = vn / (1.0 + c * vn * dt)
                self.v[vid][0] += (vn_new - vn) * nx
                self.v[vid][1] += (vn_new - vn) * ny

    def project_chamber_block(self, dt, n_iter):
        """腔级块约束：面积（气体）与周长（乳胶张力）两条约束联立求解。

        单独顺序投影时，张力与压强这两股几乎相互抵消的大力（量级 70 N 对 30 g）会在子步内轮流
        把环猛拉猛推，导致解体；联立求解让张力的各向同性分量直接被压强乘子吸收，只剩形状恢复分量
        真正移动顶点。面积约束的乘子 / dt^2 / D 即腔内压差。
        """
        inv_dt2 = 1.0 / (dt * dt)
        for ch in self.chambers:
            ids = ch.ids
            n = len(ids)
            lam_A = 0.0
            lam_P = 0.0
            for _ in range(n_iter):
                pts = [self.x[i] for i in ids]
                A = poly_area(pts)
                ch.area = A
                a_free = ch.area_free()
                use_area = not (A > a_free and a_free <= ch.a_defl + 1e-9)
                # 面积梯度
                gA = {}
                for idx in range(n):
                    p_prev = pts[idx - 1]
                    p_next = pts[(idx + 1) % n]
                    gA[ids[idx]] = (0.5 * (p_next[1] - p_prev[1]), -0.5 * (p_next[0] - p_prev[0]))
                # 周长与梯度（只含膜边）
                P = 0.0
                gP = {}
                for e in ch.edge_ids:
                    i, j = e, (e + 1) % self.n_v
                    dx = self.x[j][0] - self.x[i][0]
                    dy = self.x[j][1] - self.x[i][1]
                    L = math.hypot(dx, dy)
                    P += L
                    if L < 1e-12:
                        continue
                    ux, uy = dx / L, dy / L
                    gi = gP.setdefault(i, [0.0, 0.0])
                    gi[0] -= ux
                    gi[1] -= uy
                    gj = gP.setdefault(j, [0.0, 0.0])
                    gj[0] += ux
                    gj[1] += uy
                ch.perimeter = P
                use_perim = P > ch.perimeter0 * (1.0 + 1e-6)

                C_A = A - a_free
                at_A = (1.0 / ch.gas_stiffness()) * inv_dt2 if use_area else 0.0
                if use_perim:
                    lam = P / ch.perimeter0
                    F = 2.0 * tension(lam) * ch.depth()
                    C_P = P - ch.perimeter0
                    at_P = (C_P / F) * inv_dt2
                else:
                    C_P = 0.0
                    at_P = 0.0

                # 2x2 系统：[wAA+atA, wAP; wAP, wPP+atP] [dlA, dlP] = [-C_A - atA*lamA, -C_P - atP*lamP]
                wAA = wAP = wPP = 0.0
                for v in set(gA) | set(gP):
                    w = 1.0 / self.mass[v]
                    ax, ay = gA.get(v, (0.0, 0.0))
                    px, py = gP.get(v, (0.0, 0.0))
                    wAA += w * (ax * ax + ay * ay)
                    wAP += w * (ax * px + ay * py)
                    wPP += w * (px * px + py * py)
                dlA = dlP = 0.0
                if use_area and use_perim:
                    m11 = wAA + at_A
                    m22 = wPP + at_P
                    m12 = wAP
                    det = m11 * m22 - m12 * m12
                    r1 = -C_A - at_A * lam_A
                    r2 = -C_P - at_P * lam_P
                    if abs(det) > 1e-30:
                        dlA = (r1 * m22 - r2 * m12) / det
                        dlP = (m11 * r2 - m12 * r1) / det
                elif use_area:
                    dlA = (-C_A - at_A * lam_A) / (wAA + at_A) if wAA > 0 else 0.0
                elif use_perim:
                    dlP = (-C_P - at_P * lam_P) / (wPP + at_P) if wPP > 0 else 0.0
                lam_A += dlA
                lam_P += dlP
                for v in set(gA) | set(gP):
                    w = 1.0 / self.mass[v]
                    ax, ay = gA.get(v, (0.0, 0.0))
                    px, py = gP.get(v, (0.0, 0.0))
                    self.x[v][0] += w * (dlA * ax + dlP * px)
                    self.x[v][1] += w * (dlA * ay + dlP * py)
            ch._dp_mult_acc += lam_A * inv_dt2 / ch.depth()
            ch._dp_mult_cnt += 1

    def project_perimeter(self, dt):
        """（v2 遗留，已由 project_chamber_block 取代，保留供对照）腔周长约束。"""
        for ch in self.chambers:
            P = sum(math.dist(self.x[e], self.x[(e + 1) % self.n_v]) for e in ch.edge_ids)
            ch.perimeter = P
            if P <= ch.perimeter0 * (1.0 + 1e-6):
                continue
            lam = P / ch.perimeter0
            depth = ch.depth()
            F = 2.0 * tension(lam) * depth
            C = P - ch.perimeter0
            alpha = C / F
            # 梯度：dP/dx_i = unit(x_i - x_{i-1}) - unit(x_{i+1} - x_i)，只对膜边的端点
            grads = {}
            for e in ch.edge_ids:
                i, j = e, (e + 1) % self.n_v
                dx = self.x[j][0] - self.x[i][0]
                dy = self.x[j][1] - self.x[i][1]
                L = math.hypot(dx, dy)
                if L < 1e-12:
                    continue
                ux, uy = dx / L, dy / L
                gi = grads.setdefault(i, [0.0, 0.0])
                gi[0] -= ux
                gi[1] -= uy
                gj = grads.setdefault(j, [0.0, 0.0])
                gj[0] += ux
                gj[1] += uy
            wsum = sum((g[0] ** 2 + g[1] ** 2) / self.mass[v] for v, g in grads.items())
            if wsum < 1e-18:
                continue
            dl = -C / (wsum + alpha / (dt * dt))
            for v, g in grads.items():
                w = 1.0 / self.mass[v]
                self.x[v][0] += w * dl * g[0]
                self.x[v][1] += w * dl * g[1]

    def project_edges(self, dt):
        """逐边：拉伸均匀化（目标 = L0_e * 腔平均拉伸比）+ 极限拉伸硬上限。"""
        for i in range(self.n_v):
            j = (i + 1) % self.n_v
            dx = self.x[j][0] - self.x[i][0]
            dy = self.x[j][1] - self.x[i][1]
            L = math.hypot(dx, dy)
            if L < 1e-12:
                continue
            l0 = self.l0[i]
            ci = self.edge_chamber(i)
            lam_ch = 1.0
            if ci is not None and self.chambers[ci].perimeter0 > 0:
                chh = self.chambers[ci]
                if chh.is_throat:
                    lam_ch = math.sqrt(max(getattr(chh, "a_target", chh.a_defl), chh.a_defl) / chh.a_defl)
                elif EQUALIZE_TO_EQUILIBRIUM and getattr(chh, "a_target", None) and chh.area > 0:
                    # v5：目标拉伸比取平衡态的 lam_eq，而不是当前周长的 lam。这样放气时膜主动收缩，
                    # 受挤压拉长时膜主动抵抗，均匀化约束就成了带均匀刚度的真实膜弹性。
                    lam_ch = chh.perimeter * math.sqrt(chh.a_target / chh.area) / chh.perimeter0
                else:
                    lam_ch = chh.perimeter / chh.perimeter0
            wi = 1.0 / self.mass[i]
            wj = 1.0 / self.mass[j]
            cap = LAM_MAX * l0 * 0.999
            if L > cap:
                C = L - cap
                alpha = 0.0
            else:
                target = l0 * max(lam_ch, 1.0)
                C = L - target
                # 均匀化刚度：取乳胶切线刚度量级 k = 2 T'(lam) D / L0，各边一致，所以残差分配均匀
                depth = self.chambers[ci].depth() if ci is not None else 0.05
                lam_a, lam_b = max(lam_ch, 1.0) + 0.01, max(lam_ch, 1.0) - 0.01
                dTdl = (tension(lam_a) - tension(max(lam_b, 1.0))) / (lam_a - max(lam_b, 1.0)) if lam_a > 1.0 else 12.0 * T0 * C1
                k = max(2.0 * dTdl * depth / l0, 1e-3)
                alpha = 1.0 / k
            denom = wi + wj + alpha / (dt * dt)
            dl = -C / denom
            gx, gy = dx / L, dy / L
            self.x[i][0] -= wi * dl * gx
            self.x[i][1] -= wi * dl * gy
            self.x[j][0] += wj * dl * gx
            self.x[j][1] += wj * dl * gy

    def project_gas_area(self, dt):
        for ch in self.chambers:
            ids = ch.ids
            n = len(ids)
            pts = [self.x[i] for i in ids]
            A = poly_area(pts)
            ch.area = A
            P = sum(math.dist(self.x[e], self.x[(e + 1) % self.n_v]) for e in ch.edge_ids)
            ch.perimeter = P
            if ch.is_throat:
                # 喉道区不记气体，也不施加面积约束（与相邻腔共享顶点的多个硬面积约束会因投影顺序
                # 产生系统性残差，经气体定律读数放大成伪压差）。它的目标面积只用于均匀化与形状匹配。
                ch.a_target = ch.area_at_pressure(ch.imposed_dp, P, max(A, 1e-9))
                continue
            a_target = ch.area_equilibrium(P, max(A, 1e-9))
            ch.a_target = a_target
            C = A - a_target
            if C > 0 and a_target <= ch.a_defl * (1.0 + 1e-5):
                continue  # 没有气体时不把面积往下拉（未充气形状由形状匹配维持）
            # v4：零柔度。A_eq 已含气体可压缩性，再加气体柔度属于重复计入，且柔度 ∝ 1/P_env 在低气压下会让约束失效。
            alpha = 0.0
            grads = []
            wsum = 0.0
            for idx in range(n):
                p_prev = pts[idx - 1]
                p_next = pts[(idx + 1) % n]
                gx = 0.5 * (p_next[1] - p_prev[1])
                gy = -0.5 * (p_next[0] - p_prev[0])
                grads.append((gx, gy))
                wsum += (gx * gx + gy * gy) / self.mass[ids[idx]]
            if wsum < 1e-18:
                continue
            dl = -C / (wsum + alpha / (dt * dt))
            for idx, vid in enumerate(ids):
                w = 1.0 / self.mass[vid]
                self.x[vid][0] += w * dl * grads[idx][0]
                self.x[vid][1] += w * dl * grads[idx][1]
            # 乘子换算压差：面积约束的广义力 = dl/dt^2 [N/m]，除以有效深度得到 Pa
            ch._dp_mult_acc += dl / (dt * dt) / ch.depth()
            ch._dp_mult_cnt += 1

    def project_shape_matching(self, beta):
        """按腔分簇的形状匹配：目标 = 标准形状按 sqrt(A_eq/A_std) 缩放后做刚体拟合。

        目标面积必须用含张力平衡的 A_eq（有上界 A_max），不能用 A_free：后者在低环境气压下无上界，
        会把环主动拉过极限（审阅意见 B1/B7）。多个腔共享的顶点取各腔目标的平均。
        """
        goal_acc = {}
        for ci, ch in enumerate(self.chambers):
            ids = ch.cluster_ids
            a_goal = getattr(ch, "a_target", None)
            if a_goal is None:
                a_goal = ch.a_defl if ch.is_throat else ch.area_equilibrium(max(ch.perimeter, 1e-9), max(ch.area, 1e-9))
            target_scale = math.sqrt(max(a_goal, ch.a_defl) / self.rest_area[ci])
            # 质量加权质心与协方差：非加权版本在各顶点质量不同时会注入净动量，导致整体缓慢平移
            m_sum = sum(self.mass[i] for i in ids)
            cx = sum(self.mass[i] * self.x[i][0] for i in ids) / m_sum
            cy = sum(self.mass[i] * self.x[i][1] for i in ids) / m_sum
            qx0 = sum(self.mass[i] * self.rest[i][0] for i in ids) / m_sum
            qy0 = sum(self.mass[i] * self.rest[i][1] for i in ids) / m_sum
            a11 = a12 = a21 = a22 = 0.0
            for i in ids:
                px, py = self.x[i][0] - cx, self.x[i][1] - cy
                qx, qy = (self.rest[i][0] - qx0) * target_scale, (self.rest[i][1] - qy0) * target_scale
                m = self.mass[i]
                a11 += m * px * qx
                a12 += m * px * qy
                a21 += m * py * qx
                a22 += m * py * qy
            # 2D 极分解：旋转角
            ang = math.atan2(a21 - a12, a11 + a22)
            c, s = math.cos(ang), math.sin(ang)
            for i in ids:
                qx, qy = (self.rest[i][0] - qx0) * target_scale, (self.rest[i][1] - qy0) * target_scale
                gx = cx + c * qx - s * qy
                gy = cy + s * qx + c * qy
                acc = goal_acc.setdefault(i, [0.0, 0.0, 0])
                acc[0] += gx
                acc[1] += gy
                acc[2] += 1
        # 形状匹配位移去掉整体质量加权平均，保证不注入净动量（多簇重叠、目标缩放不同时否则会整体漂移）
        disp = {}
        mx = my = msum = 0.0
        for i, (gx, gy, cnt) in goal_acc.items():
            dx = beta * (gx / cnt - self.x[i][0])
            dy = beta * (gy / cnt - self.x[i][1])
            disp[i] = (dx, dy)
            mx += self.mass[i] * dx
            my += self.mass[i] * dy
            msum += self.mass[i]
        if msum > 0:
            cx_shift, cy_shift = mx / msum, my / msum
            for i, (dx, dy) in disp.items():
                self.x[i][0] += dx - cx_shift
                self.x[i][1] += dy - cy_shift

    def project_wall(self, wall, dt):
        """半平面墙：wall = (nx, ny, offset, vx, vy)，满足 n·x >= offset 为自由区。含库仑摩擦。"""
        nx, ny, off, wvx, wvy, mu = wall
        for i in range(self.n_v):
            d = self.x[i][0] * nx + self.x[i][1] * ny - off
            if d >= 0:
                continue
            # 法向修正
            self.x[i][0] -= d * nx
            self.x[i][1] -= d * ny
            # 摩擦：切向相对位移限制在 mu * |法向修正| 内
            tx, ty = -ny, nx
            rel_tx = (self.v[i][0] - wvx) * tx + (self.v[i][1] - wvy) * ty
            slide = rel_tx * dt
            max_slide = mu * abs(d)
            corr = -slide if abs(slide) <= max_slide else -math.copysign(max_slide, slide)
            self.x[i][0] += corr * tx
            self.x[i][1] += corr * ty

    def update_virial_pressure(self):
        for ch in self.chambers:
            depth = ch.depth()
            P = sum(math.dist(self.x[e], self.x[(e + 1) % self.n_v]) for e in ch.edge_ids)
            ch.perimeter = P
            lam = P / ch.perimeter0 if ch.perimeter0 > 0 else 1.0
            ch.lam_mean = lam
            # 均匀张力下的 virial 压差：dP = F * P / (2 A D) = 2 T(lam) P / (2 A) = T(lam) P / A
            ch.dp_virial = tension(lam) * P / max(ch.area, 1e-9) if lam > 1.0 else 0.0
            if ch._dp_mult_cnt:
                ch.dp_multiplier = ch._dp_mult_acc / ch._dp_mult_cnt
                ch._dp_mult_acc = 0.0
                ch._dp_mult_cnt = 0

    def edge_lambdas(self):
        return [math.dist(self.x[i], self.x[(i + 1) % self.n_v]) / self.l0[i] for i in range(self.n_v)]

    def rescale_to_gas(self):
        """把整体形状绕质心均匀缩放，使总面积等于各腔自由面积之和（用于生成一致的初始状态）。"""
        self.update_chamber_geometry()
        a_now = sum(ch.area for ch in self.chambers)
        a_target = sum(max(ch.area_free(), ch.a_defl) for ch in self.chambers)
        s = math.sqrt(a_target / a_now)
        cx = sum(p[0] for p in self.x) / self.n_v
        cy = sum(p[1] for p in self.x) / self.n_v
        for p in self.x:
            p[0] = cx + (p[0] - cx) * s
            p[1] = cy + (p[1] - cy) * s
        self.v = [[0.0, 0.0] for _ in range(self.n_v)]
        self.update_chamber_geometry()
        self.update_virial_pressure()

    def kinetic_energy(self):
        return 0.5 * sum(self.mass[i] * (self.v[i][0] ** 2 + self.v[i][1] ** 2) for i in range(self.n_v))


# ---------------------------------------------------------------------------
# 试验 A：单腔圆形气球逐次充气
# ---------------------------------------------------------------------------
def make_circle(n, r, cx=0.0, cy=0.0):
    return [(cx + r * math.cos(2 * math.pi * k / n), cy + r * math.sin(2 * math.pi * k / n)) for k in range(n)]


def experiment_a():
    n_v = 64
    r_std = 0.1524
    pts = make_circle(n_v, r_std)
    a_std = poly_area(pts)
    a_defl = a_std / LAM_STD ** 2
    r0 = r_std / LAM_STD
    ch = Chamber("body", range(n_v), a_defl, a_std, n_mol=1e-4)
    b = Balloon(pts, [ch], l0_scale=1.0 / LAM_STD)
    # 从小体积开始，先让形状收缩到与气体量一致
    puff_mol = P_ENV * (DEFAULTS["derived_defaults"]["single_inflate_mL"] * 1e-6) / (R_GAS * T_ENV)
    ch.n = puff_mol * 1.0
    b.rescale_to_gas()
    settle_frames = 90
    records = []
    trace_area, trace_ke = [], []
    t_start = time.perf_counter()
    for puff in range(1, 29):  # 28 次：20 次到标准，再过充 8 次
        ch.n = puff_mol * puff
        for f in range(settle_frames):
            for _ in range(SUBSTEPS):
                b.substep(DT, gravity=False, buoyancy=False, drag=True, shape_match_beta=0.02)
            trace_area.append(ch.area)
            trace_ke.append(b.kinetic_energy())
        lam = math.sqrt(ch.area / a_defl)  # 等效均匀拉伸比
        lams = b.edge_lambdas()
        records.append({
            "puff": puff,
            "n_mol": ch.n,
            "area_m2": ch.area,
            "area_free_m2": ch.area_free(),
            "lam_equiv": lam,
            "lam_edge_mean": ch.lam_mean,
            "lam_edge_min": min(lams),
            "lam_edge_max": max(lams),
            "dP_virial_Pa": ch.dp_virial,
            "dP_multiplier_Pa": ch.dp_multiplier,
            "dP_gas_law_Pa": ch.pressure_gas_law(),
            "dP_equilibrium_Pa": ch.pressure_equilibrium(),
            "dP_analytic_Pa": sphere_dp(lam, r0),
            "volume_L": ch.volume() * 1e3,
        })
    elapsed = time.perf_counter() - t_start
    total_substeps = 28 * settle_frames * SUBSTEPS
    per_substep_us = elapsed / total_substeps * 1e6

    # 图 1：压力曲线对比
    lams = [x / 1000 for x in range(1050, int(LAM_MAX * 1000) - 60, 5)]
    fig, ax = plt.subplots(1, 2, figsize=(12, 4.5))
    ax[0].plot(lams, [sphere_dp(l, r0) for l in lams], label="analytic sphere dP(lambda)")
    ax[0].plot([r["lam_edge_mean"] for r in records], [r["dP_virial_Pa"] for r in records], "o", label="XPBD ring, virial estimate")
    ax[0].plot([r["lam_edge_mean"] for r in records], [r["dP_gas_law_Pa"] for r in records], "x", label="XPBD ring, gas law (nRT/V - Penv)")
    ax[0].axvline(LAM_STD, ls="--", c="gray", lw=0.8)
    ax[0].set_xlabel("stretch ratio lambda")
    ax[0].set_ylabel("overpressure (Pa)")
    ax[0].set_ylim(0, 4000)
    ax[0].legend(fontsize=8)
    ax[0].set_title("A: pressure curve, 28 puffs (20 to standard)")
    ax[1].plot([i / FPS for i in range(len(trace_area))], [a * 1e4 for a in trace_area])
    ax[1].set_xlabel("time (s)")
    ax[1].set_ylabel("area (cm^2)")
    ax[1].set_title("A: area trace, dt=1/240 s, 1 iteration per substep")
    fig.tight_layout()
    fig.savefig(PLOTS / "exp_a_pressure_curve.png", dpi=130)
    plt.close(fig)
    return {"records": records, "python_us_per_substep_64v": per_substep_us, "max_kinetic_energy_J": max(trace_ke)}


# ---------------------------------------------------------------------------
# 试验 B：双腔哑铃形，从左腔充气
# ---------------------------------------------------------------------------
def make_dumbbell(n_per_lobe, r, neck_half_width, gap, neck_subdiv=4):
    """两圆 + 直颈，逆时针。颈部每侧细分 neck_subdiv 段，使喉道区有足够的膜边可以鼓起。

    返回 pts, left_ids, neck_ids, right_ids；两个叶腔与颈腔在四个颈角顶点上共享。
    """
    theta0 = math.asin(neck_half_width / r)
    m = n_per_lobe
    cx_r, cx_l = gap / 2 + r, -gap / 2 - r
    pts = []
    # 右圆：从颈上右角开始，顺时针（角度递减）绕到颈下右角
    right_ids = []
    for k in range(m + 1):
        ang = (math.pi - theta0) - k * (2 * math.pi - 2 * theta0) / m
        right_ids.append(len(pts))
        pts.append((cx_r + r * math.cos(ang), r * math.sin(ang)))
    # 颈下边：从右角到左角的中间点
    x_r, x_l = pts[right_ids[-1]][0], -pts[right_ids[-1]][0]
    y_bot = pts[right_ids[-1]][1]
    bottom_mid = []
    for k in range(1, neck_subdiv):
        bottom_mid.append(len(pts))
        pts.append((x_r + (x_l - x_r) * k / neck_subdiv, y_bot))
    # 左圆：从颈下左角开始绕到颈上左角
    left_ids = []
    for k in range(m + 1):
        ang = -theta0 - k * (2 * math.pi - 2 * theta0) / m
        left_ids.append(len(pts))
        pts.append((cx_l + r * math.cos(ang), r * math.sin(ang)))
    # 颈上边：从左角到右角的中间点
    y_top = pts[left_ids[-1]][1]
    top_mid = []
    for k in range(1, neck_subdiv):
        top_mid.append(len(pts))
        pts.append((x_l + (x_r - x_l) * k / neck_subdiv, y_top))
    if poly_area(pts) < 0:
        n = len(pts)
        pts = pts[::-1]
        remap = lambda ids: [n - 1 - i for i in ids][::-1]
        right_ids, left_ids, bottom_mid, top_mid = remap(right_ids), remap(left_ids), remap(bottom_mid), remap(top_mid)
    n = len(pts)

    def ring_run(id_set):
        """把一侧的顶点集合按环的行进方向排成连续序列。"""
        id_set = set(id_set)
        start = next(i for i in id_set if (i - 1) % n not in id_set)
        run = [start]
        while (run[-1] + 1) % n in id_set:
            run.append((run[-1] + 1) % n)
        return run

    # 腔多边形沿外环的每一段都按环方向行进，两段之间用喉道弦闭合，方向自然与环一致（逆时针）。
    # 每侧 = 中间点的连续段向两端各延一个顶点（即与叶腔共享的颈角）。
    def side_with_corners(mid_ids):
        run = ring_run(mid_ids)
        return [(run[0] - 1) % n] + run + [(run[-1] + 1) % n]

    side_a = side_with_corners(bottom_mid)
    side_b = side_with_corners(top_mid)
    neck_ids = side_a + side_b
    assert poly_area([pts[i] for i in neck_ids]) > 0
    return pts, left_ids, neck_ids, right_ids


def experiment_b():
    r = 0.09
    pts, left_ids, neck_ids, right_ids = make_dumbbell(30, r, neck_half_width=0.025, gap=0.05)
    a_left = poly_area([pts[i] for i in left_ids])
    a_neck = poly_area([pts[i] for i in neck_ids])
    a_right = poly_area([pts[i] for i in right_ids])
    ch_l = Chamber("left", left_ids, a_left / LAM_STD ** 2, a_left, 0.0)
    ch_n = Chamber("neck", neck_ids, a_neck / LAM_STD ** 2, a_neck, 0.0)
    ch_r = Chamber("right", right_ids, a_right / LAM_STD ** 2, a_right, 0.0)
    ch_n.is_throat = True
    # 预拉伸比：全部区域取同一 lam_std（同一峰值压强）。这样充气顺序完全由气路决定：
    # 喉道区承受相邻腔压差的平均值，而远端叶腔因流动滞后压差更低，于是源腔 → 喉道 → 远端腔依次越过峰值。
    # 也可以按腔单独标定 lam_std（Chamber.lam_std），它会移动该区域的峰值压强，从而改变它在顺序中的位置；
    # 曾试过把喉道区标在上升段（lam_std≈1.57，峰值 1734 Pa 低于叶腔 2453 Pa），结果喉道区在源腔跳变之前就先鼓起，
    # 不是需求描述的顺序，故默认不这样做。
    per_l = sum(math.dist(pts[left_ids[k]], pts[left_ids[k + 1]]) for k in range(len(left_ids) - 1))
    p_std = tension(LAM_STD) * per_l / a_left
    # 形状匹配簇：叶腔簇包含相邻喉道区全部顶点，喉道区簇是自身
    ch_l.cluster_ids = list(dict.fromkeys(left_ids + neck_ids))
    ch_r.cluster_ids = list(dict.fromkeys(right_ids + neck_ids))
    chambers = [ch_l, ch_n, ch_r]
    b = Balloon(pts, chambers, l0_scale=1.0 / LAM_STD)
    # 初始气量取 0.5% 标准量（lam 约 1.1，位于压力曲线上升段的稳定区；2% 时 lam 约 1.36 已贴近峰值，
    # 初始扰动会随机决定哪个叶先鼓起，不是想验证的现象）
    for ch in (ch_l, ch_r):
        ch.n = 0.005 * P_ENV * ch.v_std / (R_GAS * T_ENV)
    b.rescale_to_gas()

    inflow_mol_s = P_ENV * (DEFAULTS["derived_defaults"]["auto_inflate_mL_per_s"] * 1e-6) / (R_GAS * T_ENV) * 0.5
    # 喉道导通率：以「500 Pa 压差下 1 秒流过四分之一个叶腔标准气量」为量级
    n_quarter = 0.25 * P_ENV * ch_l.v_std / (R_GAS * T_ENV)
    conductance = n_quarter / (500.0 * 1.0)
    pairs = ((ch_l, ch_r),)  # 气体经喉道区直接在两个叶腔之间流动；喉道区本身不记气体

    def pressure_along_equilibrium(ch, n):
        """腔在气量 n、当前形状下的平衡压差（沿 A_eq 曲线），用于线性化隐式流动。"""
        n_save = ch.n
        ch.n = n
        a_eq = ch.area_equilibrium(max(ch.perimeter, 1e-9), max(ch.area, 1e-9))
        v = max(ch.volume(a_eq), 1e-12)
        p = n * R_GAS * T_ENV / v - P_ENV
        ch.n = n_save
        return p

    def flow_step(dt):
        """腔间流动，线性化隐式：dn = C·dt·ΔP / (1 + C·dt·(S_a + S_c))，S = dP/dn 沿平衡曲线。
        显式更新对小容积喉道腔会振荡（C·dt·dP/dn 可超过 1）；用定容灵敏度松弛又过于保守（本例慢 60 倍）。
        产品实现应每帧解 K×K 隐式线性系统，这里逐对处理已足够说明问题。"""
        for a, c in pairs:
            pa, pc = pressure_along_equilibrium(a, a.n), pressure_along_equilibrium(c, c.n)
            ch_n.imposed_dp = 0.5 * (pa + pc)  # 喉道区膜承受的压差 = 相邻腔压差的平均
            eps_a, eps_c = max(1e-3 * a.n, 1e-7), max(1e-3 * c.n, 1e-7)
            sa = (pressure_along_equilibrium(a, a.n + eps_a) - pa) / eps_a
            sc = (pressure_along_equilibrium(c, c.n + eps_c) - pc) / eps_c
            dn = conductance * dt * (pa - pc) / (1.0 + conductance * dt * max(sa + sc, 0.0))
            dn = max(-0.95 * c.n, min(0.95 * a.n, dn))
            a.n -= dn
            c.n += dn

    # 预热：只做流动与施加压差的更新，不进气，让喉道区目标与叶腔状态一致后再开始
    for _ in range(FPS * 2):
        for _ in range(SUBSTEPS):
            flow_step(DT)
            b.substep(DT, gravity=False, buoyancy=False, drag=True, shape_match_beta=0.05)

    duration = 60.0
    frames = int(duration * FPS)
    n_total_target = 1.02 * P_ENV * sum(ch.v_std for ch in (ch_l, ch_r)) / (R_GAS * T_ENV)
    hist = {"t": [], "A_left": [], "A_neck": [], "A_right": [], "P_left": [], "P_neck": [], "P_right": [],
            "lam_left": [], "lam_neck": [], "lam_right": []}
    snapshots = {}
    for f in range(frames):
        t = f / FPS
        for _ in range(SUBSTEPS):
            if ch_l.n + ch_r.n < n_total_target:
                ch_l.n += inflow_mol_s * DT
            flow_step(DT)
            b.substep(DT, gravity=False, buoyancy=False, drag=True, shape_match_beta=0.05)
        hist["t"].append(t)
        for key, ch in (("left", ch_l), ("neck", ch_n), ("right", ch_r)):
            hist["A_" + key].append(ch.area * 1e4)
            hist["P_" + key].append(ch.pressure_equilibrium())
            hist["lam_" + key].append(ch.lam_mean)
        for snap_t in (3, 10, 20, 30, 45, 59):
            if f == snap_t * FPS:
                snapshots[snap_t] = [tuple(p) for p in b.x]

    fig, ax = plt.subplots(2, 2, figsize=(13, 9))
    for key in ("left", "neck", "right"):
        ax[0][0].plot(hist["t"], hist["A_" + key], label=f"{key} chamber area")
        ax[0][1].plot(hist["t"], hist["P_" + key], label=f"{key} dP (equilibrium)")
        ax[1][0].plot(hist["t"], hist["lam_" + key], label=f"{key} mean lambda")
    ax[0][0].set_ylabel("area (cm^2)")
    ax[0][0].legend()
    ax[0][0].set_title("B: gas injected into left chamber only (3 chambers, shared throat vertices)")
    ax[0][1].set_ylabel("overpressure (Pa)")
    ax[0][1].set_ylim(0, 4000)
    ax[0][1].legend()
    ax[1][0].set_xlabel("time (s)")
    ax[1][0].legend()
    for k, (snap_t, snap) in enumerate(sorted(snapshots.items())):
        xs = [p[0] for p in snap] + [snap[0][0]]
        ys = [p[1] for p in snap] + [snap[0][1]]
        ax[1][1].plot(xs, ys, lw=1.0, label=f"t={snap_t}s")
    ax[1][1].set_aspect("equal")
    ax[1][1].legend(fontsize=7)
    ax[1][1].set_title("B: outline snapshots")
    fig.tight_layout()
    fig.savefig(PLOTS / "exp_b_two_chamber_flow.png", dpi=130)
    plt.close(fig)

    def first_time(series, threshold):
        for t, v in zip(hist["t"], series):
            if v >= threshold:
                return t
        return None

    t_left = first_time(hist["A_left"], 0.6 * a_left * 1e4)
    # 喉道区面积由共享角点决定，不能作为「充起」的判据；用其膜拉伸比越过 2.0 的时刻
    t_neck = first_time(hist["lam_neck"], 2.0)
    t_right = first_time(hist["A_right"], 0.6 * a_right * 1e4)
    return {
        "t_left_reaches_60pct_std_area_s": t_left,
        "t_neck_lambda_exceeds_2_s": t_neck,
        "max_lam_neck": max(hist["lam_neck"]),
        "final_lam_left_neck_right": [hist["lam_left"][-1], hist["lam_neck"][-1], hist["lam_right"][-1]],
        "t_right_reaches_60pct_std_area_s": t_right,
        "sequential_inflation_observed": (t_left is not None and t_right is not None and t_left < t_right),
        "final_A_left_cm2": hist["A_left"][-1],
        "final_A_neck_cm2": hist["A_neck"][-1],
        "final_A_right_cm2": hist["A_right"][-1],
        "final_dP_left_Pa": hist["P_left"][-1],
        "final_dP_neck_Pa": hist["P_neck"][-1],
        "final_dP_right_Pa": hist["P_right"][-1],
        "peak_dP_left_Pa_after_1s": max(v for t, v in zip(hist["t"], hist["P_left"]) if t >= 1.0),
        "conductance_mol_per_Pa_s": conductance,
        "shared_throat_vertices": sorted((set(left_ids) | set(right_ids)) & set(neck_ids)),
        "neck_lam_std": ch_n.lam_std,
        "p_std_lobe_Pa": p_std,
        "coverage_note": "验证气体在两个叶腔间流动、N形曲线两球效应、喉道区按施加压差充起、共享喉道顶点的形状匹配平均；未包含自碰撞与附着约束",
    }


# ---------------------------------------------------------------------------
# 试验 C：挤压
# ---------------------------------------------------------------------------
def experiment_c():
    n_v = 64
    r_std = 0.1524
    pts = make_circle(n_v, r_std, cx=0.0, cy=r_std + 0.002)
    a_std = poly_area(pts)
    ch = Chamber("body", range(n_v), a_std / LAM_STD ** 2, a_std, 0.0)
    ch.n = 1.0 * P_ENV * ch.v_std / (R_GAS * T_ENV) * 1.0
    b = Balloon(pts, [ch], l0_scale=1.0 / LAM_STD)
    b.rescale_to_gas()
    floor = (0.0, 1.0, 0.0, 0.0, 0.0, 0.6)          # y >= 0
    fixed_wall = (-1.0, 0.0, -0.20, 0.0, 0.0, 0.6)  # -x >= -0.20  即 x <= 0.20
    duration = 6.0
    frames = int(duration * FPS)
    wall_speed = 0.085  # m/s，移动墙从 x=-0.45 向右推，6 秒后间隙约 0.14 m（小于 12 英寸直径的一半）
    hist = {"t": [], "area_ratio": [], "gap": [], "squeeze": [], "ke": [], "top_y": [], "penetration_mm": []}
    a_ref = None
    snaps = {}
    for f in range(frames):
        t = f / FPS
        wall_x = -0.45 + wall_speed * t
        moving_wall = (1.0, 0.0, wall_x, wall_speed, 0.0, 0.6)  # x >= wall_x
        for _ in range(SUBSTEPS):
            b.substep(DT, gravity=True, buoyancy=True, drag=True, walls=(floor, fixed_wall, moving_wall), shape_match_beta=0.05)
        if a_ref is None and t > 1.0:
            a_ref = ch.area
        xs = [p[0] for p in b.x]
        ys = [p[1] for p in b.x]
        width = max(xs) - min(xs)
        gap = 0.20 - wall_x
        squeeze = 1.0 - width / (2 * math.sqrt(ch.area_free() / math.pi))
        hist["t"].append(t)
        hist["area_ratio"].append(ch.area / (a_ref or ch.area))
        hist["gap"].append(gap)
        hist["squeeze"].append(max(0.0, squeeze))
        hist["ke"].append(b.kinetic_energy())
        hist["top_y"].append(max(ys))
        hist["penetration_mm"].append(1000 * max(0.0, max(wall_x - x for x in xs), max(x - 0.20 for x in xs)))
        lams_now = b.edge_lambdas()
        hist.setdefault("edge_lam_max", []).append(max(lams_now))
        hist.setdefault("edge_lam_min", []).append(min(lams_now))
        for snap_t in (1, 3, 4.5, 5.8):
            if abs(t - snap_t) < 0.5 / FPS:
                snaps[snap_t] = [tuple(p) for p in b.x]
    fig, ax = plt.subplots(1, 2, figsize=(12, 4.8))
    ax[0].plot(hist["t"], hist["area_ratio"], label="area / area(t=1s)")
    ax[0].plot(hist["t"], hist["squeeze"], label="squeeze metric 1 - width/free diameter")
    ax[0].plot(hist["t"], [g / 0.3048 for g in hist["gap"]], label="gap / 12in")
    ax[0].set_xlabel("time (s)")
    ax[0].legend(fontsize=8)
    ax[0].set_title("C: squeezed between moving and fixed wall")
    for snap_t, snap in sorted(snaps.items()):
        xs = [p[0] for p in snap] + [snap[0][0]]
        ys = [p[1] for p in snap] + [snap[0][1]]
        ax[1].plot(xs, ys, lw=1.0, label=f"t={snap_t}s")
    ax[1].axvline(0.20, c="k", lw=1)
    ax[1].axhline(0.0, c="k", lw=1)
    ax[1].set_aspect("equal")
    ax[1].legend(fontsize=7)
    fig.tight_layout()
    fig.savefig(PLOTS / "exp_c_squeeze.png", dpi=130)
    plt.close(fig)
    return {
        "min_area_ratio": min(hist["area_ratio"]),
        "max_area_ratio": max(hist["area_ratio"]),
        "max_squeeze_metric": max(hist["squeeze"]),
        "final_gap_m": hist["gap"][-1],
        "final_top_y_m": hist["top_y"][-1],
        "max_kinetic_energy_J": max(hist["ke"]),
        "max_wall_penetration_mm_world": max(hist["penetration_mm"]),
        "final_dP_virial_Pa": ch.dp_virial,
        "final_dP_gas_law_Pa": ch.pressure_gas_law(),
        "final_dP_equilibrium_Pa": ch.pressure_equilibrium(),
        "edge_lambda_max_over_run": max(hist["edge_lam_max"]),
        "edge_lambda_range_final": [hist["edge_lam_min"][-1], hist["edge_lam_max"][-1]],
        "lambda_max_setting": LAM_MAX,
        "note": "area ratio near 1 means the gas volume is conserved while the outline flattens and rises; energy staying bounded means no blow-up",
    }


# ---------------------------------------------------------------------------
# 试验 D：环境气压下降（审阅意见 B7）
# ---------------------------------------------------------------------------
def _standard_round(n_v=64, r_std=0.1524, beta=0.05):
    pts = make_circle(n_v, r_std)
    a_std = poly_area(pts)
    ch = Chamber("body", range(n_v), a_std / LAM_STD ** 2, a_std, 0.0)
    ch.n = P_ENV * ch.v_std / (R_GAS * T_ENV)
    b = Balloon(pts, [ch], l0_scale=1.0 / LAM_STD)
    b.rescale_to_gas()
    for _ in range(FPS):
        for _ in range(SUBSTEPS):
            b.substep(DT, gravity=False, buoyancy=False, drag=True, shape_match_beta=beta)
    return b, ch


def _max_speed(b):
    return max(math.hypot(*v) for v in b.v)


def experiment_d():
    global P_ENV, RHO_ENV
    p_atm = DEFAULTS["constants"]["P_atm_Pa"]
    rho_atm = DEFAULTS["constants"]["rho_air_20C_1atm_kg_m3"]
    out = []
    for target, ramp_s in ((50e3, 1.0), (10e3, 1.0), (1e3, 1.0), (0.0, 1.0), (10e3, 0.0)):
        P_ENV, RHO_ENV = p_atm, rho_atm
        b, ch = _standard_round()
        frames_ramp = max(1, int(ramp_s * FPS))
        max_lam_e = 0.0
        max_v = 0.0
        for f in range(frames_ramp + FPS):
            frac = min(1.0, (f + 1) / frames_ramp) if ramp_s > 0 else 1.0
            P_ENV = p_atm + (target - p_atm) * frac
            RHO_ENV = rho_atm * P_ENV / p_atm
            for _ in range(SUBSTEPS):
                b.substep(DT, gravity=False, buoyancy=False, drag=True, shape_match_beta=0.05)
            max_lam_e = max(max_lam_e, max(b.edge_lambdas()))
            max_v = max(max_v, _max_speed(b))
        out.append({
            "P_env_target_Pa": target,
            "ramp_s": ramp_s,
            "final_lam_mean": ch.lam_mean,
            "max_edge_lambda": max_lam_e,
            "max_vertex_speed_m_s": max_v,
            "final_dP_virial_Pa": ch.dp_virial,
            "final_dP_gas_law_Pa": ch.pressure_gas_law() if P_ENV > 0 else None,
            "stable": max_lam_e < LAM_MAX * 1.01 and max_v < 5.0,
        })
    P_ENV, RHO_ENV = p_atm, rho_atm
    return out


# ---------------------------------------------------------------------------
# 试验 E：气量一步到位与线性过渡（审阅意见 B8）
# ---------------------------------------------------------------------------
def experiment_e():
    puff_mol = P_ENV * (DEFAULTS["derived_defaults"]["single_inflate_mL"] * 1e-6) / (R_GAS * T_ENV)
    n_std = P_ENV * (4.0 / 3.0 * math.pi * 0.1524 ** 3) / (R_GAS * T_ENV)
    n_max = DEFAULTS["standard_balloon_12in"]["max_state"]["n_max_mol"]
    cases = (
        ("standard_to_max", n_std, n_max),
        ("one_puff_to_standard", puff_mol, n_std),
        ("standard_to_empty", n_std, 1e-3 * puff_mol),
    )
    out = []
    for name, n_from, n_to in cases:
        for ramp_s in (0.0, 0.2, 0.5):
            b, ch = _standard_round()
            ch.n = n_from
            b.rescale_to_gas()
            for _ in range(FPS):
                for _ in range(SUBSTEPS):
                    b.substep(DT, gravity=False, buoyancy=False, drag=True, shape_match_beta=0.05)
            frames_ramp = max(1, int(ramp_s * FPS))
            max_v = 0.0
            max_lam_e = 0.0
            ke_max = 0.0
            for f in range(frames_ramp + 2 * FPS):
                frac = min(1.0, (f + 1) / frames_ramp) if ramp_s > 0 else 1.0
                ch.n = n_from + (n_to - n_from) * frac
                for _ in range(SUBSTEPS):
                    b.substep(DT, gravity=False, buoyancy=False, drag=True, shape_match_beta=0.05)
                max_v = max(max_v, _max_speed(b))
                max_lam_e = max(max_lam_e, max(b.edge_lambdas()))
                ke_max = max(ke_max, b.kinetic_energy())
            out.append({
                "case": name,
                "ramp_s": ramp_s,
                "max_vertex_speed_m_s": max_v,
                "max_edge_lambda": max_lam_e,
                "max_kinetic_energy_J": ke_max,
                "area_over_target_after_2s": ch.area / max(getattr(ch, "a_target", ch.area), 1e-12),
                "lam_mean_after_2s": ch.lam_mean,
            })
    return out


def main():
    out = {"fps": FPS, "substeps": SUBSTEPS, "dt_substep_s": DT, "iterations_per_substep": 1}
    print("running A ...")
    out["A_single_chamber_inflation"] = experiment_a()
    print("running B ...")
    out["B_two_chamber_flow"] = experiment_b()
    print("running C ...")
    out["C_squeeze"] = experiment_c()
    print("running D ...")
    out["D_ambient_pressure_drop"] = experiment_d()
    print("running E ...")
    out["E_gas_step_vs_ramp"] = experiment_e()
    (ROOT / "data" / "physics" / "xpbd-experiment-results.json").write_text(json.dumps(out, indent=2, ensure_ascii=False), encoding="utf-8")
    a = out["A_single_chamber_inflation"]
    print("A: python us/substep(64 vertices):", round(a["python_us_per_substep_64v"], 1))
    for r in a["records"][::3]:
        print("  puff %2d lam %.2f [%.2f..%.2f] dP_virial %6.0f dP_gas %6.0f dP_analytic %6.0f V %.1f L A/Afree %.4f" % (
            r["puff"], r["lam_edge_mean"], r["lam_edge_min"], r["lam_edge_max"], r["dP_virial_Pa"],
            r["dP_gas_law_Pa"], r["dP_analytic_Pa"], r["volume_L"], r["area_m2"] / r["area_free_m2"]))
    print("B:", json.dumps(out["B_two_chamber_flow"], indent=1))
    print("C:", json.dumps(out["C_squeeze"], indent=1))
    for r in out["D_ambient_pressure_drop"]:
        print("D: P_env->%6.0f Pa ramp %.1fs: lam_mean %.2f max_edge_lam %.2f max_v %.2f m/s stable=%s" % (
            r["P_env_target_Pa"], r["ramp_s"], r["final_lam_mean"], r["max_edge_lambda"], r["max_vertex_speed_m_s"], r["stable"]))
    for r in out["E_gas_step_vs_ramp"]:
        print("E: %-22s ramp %.1fs: max_v %6.2f m/s max_edge_lam %5.2f KE %.3f J A/target@2s %.3f" % (
            r["case"], r["ramp_s"], r["max_vertex_speed_m_s"], r["max_edge_lambda"], r["max_kinetic_energy_J"], r["area_over_target_after_2s"]))


if __name__ == "__main__":
    main()
