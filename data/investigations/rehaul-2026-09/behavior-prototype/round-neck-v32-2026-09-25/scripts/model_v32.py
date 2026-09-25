"""RN32-2026-09-25 (Q74 and its supplement 1-4, v3.2 on v3.1): the round neck chain as "neck axis + half-width" profiles with a smooth progress field
p(zeta, t) -- a kinematic specification (key-frame interpolation, NOT physics; P3-D2 local fill is not implemented) and the
P3-D2b shape target. README sections 1 and 6 describe the same model in Chinese; the constants below are the ones used.

Rows and chain coordinate (task A). Row k (0..82) is the outline pair (k, 165 - k): 0 lips, 1 knot pair (its midpoint is the
tie point), 2 lower nozzle pair, 3 knot waist, 4..k_e closing (k_e = 19), k_e..22 tube, 22..48 transition band (u_J -> u_B),
then the body up to the top pair 82. zeta_k = deflated height of row k above the tie point along the straight neck axis.
The front runs in xi(zeta): xi' rises smoothly (smootherstep) from XI_KAPPA at the knot to 1 between XI_Z0 and XI_Z1, so
the closing inflates nearly as one piece (the rounded end of the bulge); XI_BODY = 1 (no compression of the body).

States (task B). p_k in [0, 1] (0 deflated = rest reference, 1 max); the normal key frame sits at p = pi_k, the width
ratio (w_N - w_D) / (w_M - w_D) clipped to [PI_LO, 0.5] (knot block, closing, tube about 0.03: their normal is the rest state
15 % wider and of the same length, Q72, so their p goes directly from rest to max; the band rises to 0.5; the body 0.5).
Because pi_k is the width ratio, the lateral cubic is linear in p on the neck chain and every uniform state phi_k(q)
(phi(0) = 0, phi(1/2) = pi_k, phi(1) = 1) is a row-wise linear blend of neighbouring key frames. q = 0, 1/2, 1 reproduce
the three key frames exactly.

Shape (task C). Half-width, centre offset and side height offset of every row: PCHIP in p through the key frames at
(0, pi_k, 1); axial increments per edge: the same with a secant start slope above the normal knot on the neck rows
(kick weight om_k). Inside a front the axial increments follow the meridional stretch m = sqrt(a^2 + c^2) (a axial, c lateral
slope, per deflated zeta): m runs monotonically from the unbulged to the bulged value with the leading fraction
Fm = smootherstep(g(x)), g = x + LEAD_X * lead_w * 6.75 x (1 - x)^2, a = sqrt(m^2 - c^2) clipped between the two states'
axial stretch; plus the edge ratchet of a timeline run (state(..., mem)): no outline edge gets shorter than it already
was, the axial increment takes the difference, at most RATCHET_CAP * lambda_max. Interior points: the fixed row weights of
the v3.1 asset (build_asset_v32.ladder_mesh, every interior point on a row), checked per triangle.

Front (task D). Width form: w = w_U + (w_B - w_U) F, p = W^-1(w), F = smootherstep(x^FOOT_GAMMA),
x = (xi_f - xi)/ell + 1/2 (bulge on the knot side) or (xi - xi_f)/ell + 1/2 (bulge on the body side). On the neck chain W
is linear in p, so there p = p_U + (p_B - p_U) F. ell(xi_f) is calibrated per timeline (calibrate(): measured front length
from F = 0.05 to 0.95 = ELL_TARGET (a, b) / ELL_TARGET_C (c) x the bulged diameter at the front centre), smoothed and
slope-limited (|d ell / d xi_f| <= ELL_SLOPE, so every F is monotone in time).

Timelines (task E), control s in [0, 1] = inflation time:
  (a) q_b = s; p_U = phi(min(q_b, 1/2)), p_B = phi(q_b), bulge on the body side; the front centre waits at the band top and
      from q_b = Q_A0 moves as r^FRONT_POW to below the knot at q_b = 1 (through band, tube, closing);
  (b) the same from q_b = Q_B0 to Q_B1;
  (c) s <= S_C1: micro inflation (micro(): the neck at its normal, the body at phi(0.03)); S_C1..S_C2: bulge on the knot
      side; bulged side = c_target(): knot block, closing, tube at max, above the tube top the waist between the tube at max
      (W_T) and the body's current state (module constants (2)); the front centre moves from below the knot through the
      closing, tube and waist to z_park (F >= PARK_F over the whole waist: the parked shape is the waist target, a long
      balloon ending in the barely inflated body); q_b Q_C0 -> Q_C1;
      (c-i) the front stays, q_b -> 1 uniformly; the waist opens into the shoulder with the body (sigma -> 0 as the body
      catches up with the tube, the plain maximum = the max key frame at q_b = 1);
      (c-ii) the front stays, every row above the tube top on its own q_k (module constants (3)), bottom first, without a
      front in the body.
v3.2 readings (check()): zoned curvature radius, convexity above the widest row, waist narrowing / bulge, "no visible
front" gradient (module constants (1), (4)).
Red-control faults: control(..., fault=...) (see red_controls_v32.py).
"""
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, HERE)
import closing_v32 as CL  # noqa: E402

MESH_ASSET = os.path.join(BASE, 'assets', 'round-v32', 'round.balloonmesh')

LMAX = CL.LMAX
NV, NROW = CL.NV, CL.NROW
NOZ = (163, 164, 165, 0, 1, 2)
ROW_TUBE_TOP = 22       # u_J (normal-frame level of the v3 sidecar, -28.1 mm, between rows 21 and 22)
ROW_BAND_TOP = 48       # u_B (-81.8 mm, between rows 47 and 48)
PI_LO = 0.03
PI_ROW0, PI_ROW1 = 23, 27      # pi = PI_LO up to row PI_ROW0, then blended into the width ratio by row PI_ROW1
OM_ROW0, OM_ROW1 = 20, 23      # lead weight 1 up to row OM_ROW0, 0 from row OM_ROW1 (pi = PI_LO there, no crossing)
LEAD_X = 0.15           # axial front shaping g(x) = x + LEAD_X (27/4) x (1 - x)^2: ahead of the lateral front at its foot
ELL_C, ELL_SLOPE, ELL_MIN = 1.1, 0.9, 0.014
LEAD_ROW0, LEAD_ROW1, LEAD_BODY = 46, 56, 2.0   # lead weight: 1 on the neck chain, LEAD_BODY on the body rows
CAP_TAU = 0.3          # (c): the bulge beyond the band top saturates at (1 + CAP_TAU) x the band-top max half-width
FOOT_GAMMA = 1.2
END_LEN = 9.0           # (c): length (deflated height) of the bulge's end beyond the band top
CAP_SMAX = 0.1
CAP_OPEN = 0.8          # (c-ii): the cap opens over the first half of the body run
ELL_TARGET = 0.85       # calibrated front length: measured L / bulged diameter ((a), (b))
ELL_CII_BOOST = 1.1     # (c-ii): the body front's length table x this (the calibration saturates on the opening cap)
ELL_TARGET_C = 0.9     # the same for (c-i), (c-ii)
FRONT_POW = 1.5         # (a), (b): the front centre moves as r^FRONT_POW (lingers at the band while the contrast builds)
Q_A0, Q_B0, Q_B1 = 0.6, 0.5, 0.8
Q_C0, Q_C1, Q_C2 = 0.03, 0.04, 0.10
S_C1, S_C2 = 0.05, 0.45
XI_BODY, XI_B0, XI_B1, XI_B2, XI_B3 = 1.0, -0.002, 0.008, 1.0, 1.1   # lower-body compression of xi (a bump above the band top, m)
XI_KAPPA, XI_Z0, XI_Z1 = 0.2, 0.004, 0.030   # xi' rises smoothly from XI_KAPPA (knot side) to 1 between these deflated heights
MICRO_S = 1.143          # (c) micro inflation: the tube's normal lateral stretch (Q72: rest + 15 %)
MICRO_S_BAND, MICRO_ROW0, MICRO_ROW1 = 1.143, 22, 30   # the band's micro lateral stretch (blended in over these rows)
RATCHET_CAP = 0.995
R_CATCH = 0.55          # (c-ii): the body ahead catches up from this fraction of the body run
PARK_X = 0.97           # (c): band top at x = PARK_X of the front (F = 0.991)

# ---------------------------------------------------------------------------------------------------------- v3.2 additions
# (1) zoned discrete curvature-radius gate (ruling 25): R_i = (|e_{i-1}| + |e_i|) / 2 / theta_i >= c_zone x w_ref,i
ZONES = ('knot', 'closing', 'tube', 'band', 'body', 'dome')
C_TARGET = 0.5          # tube, band, body, dome: c = C_TARGET (their key frames are >= 0.93)
C_KF_MARGIN = 0.9       # knot block, closing: c = C_KF_MARGIN x the smallest key-frame ratio of the zone
# (2) the waist (Q74 supplement 1-3): not a fixed set of rows and without a max shape of its own. At every instant its
#   half-width joins the tube's current state (below) smoothly to the body's current state (above):
#     w_k = cmax_sigma(w_body,k, W_tube)  for the rows above the tube top up to the first row where w_body >= W_tube + sigma,
#   w_body = the row's body-driven (unbulged) half-width, W_tube = the tube's current half-width at its top (row 22),
#   cmax_sigma(a, b) = max(a, b) + (sigma - |a - b|)^2 / (4 sigma) for |a - b| < sigma (C1, monotone in both arguments),
#   sigma = min(WAIST_BETA x E, WAIST_KAPPA x (max w_body - W_tube)), E = W_tube - w_body,22 (the tube's lead over the
#   body). E <= 0 ((a), (b): the tube never leads the body) gives sigma = 0 and the plain maximum, which is the identity
#   there (the rows above the tube are never narrower than it): the default and lowered timelines are unchanged.
WAIST_BETA = 0.35
WAIST_KAPPA = 0.85
PARK_F = 0.999          # (c): the parked front covers the whole waist with F >= this (the parked shape = the waist target)
# (3) (c-ii): bottom-up body without a visible front: every row above the tube top follows its own uniform path at
#   q_k(r) = Q_C1 + (1 - Q_C1) Psi(r, eta_k),  Psi = 1 - (1 - r)^(1 + CII_GAMMA (1 - eta_k)),  eta_k in [0, 1] the deflated
#   height from the tube top (0) to the top pole (1): smooth (exponential) in eta, monotone in r, all rows at 1 for r = 1
CII_GAMMA = 1.6
# (4) "no visible front" (c-ii, task 2): the body silhouette progress f_k = (w_k - w_D,k) / (w_M,k - w_D,k) on the body
#   rows above the waist (up to row NOFRONT_TOP) changes by at most NOFRONT_G per current body diameter
#   (G = max |df / dh| x 2 max w <= NOFRONT_G)
NOFRONT_G = 1.0
NOFRONT_TOP = 78
DOME_MERID = (60, 72)   # rows over which the meridional axial front fades out toward the top pole (plain axial(p) above)
WAIST_TOL = 2e-3        # waist gates: a narrowing / bulge counts beyond this fraction of the tube-top half-width
CONVEX_TOL = 0.02       # deg: above the widest row every outline vertex turns outward (convex) up to this


def smootherstep(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * x * (x * (6 * x - 15) + 10)


def smoothstep(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3 - 2 * x)


def herm(t, y0, y1, m0, m1):
    t2 = t * t
    t3 = t2 * t
    return (2 * t3 - 3 * t2 + 1) * y0 + (t3 - 2 * t2 + t) * m0 + (-2 * t3 + 3 * t2) * y1 + (t3 - t2) * m1


def interp3(p, pi, v0, v1, v2, kick=None):
    """monotone C1 (PCHIP) cubic through (0, v0), (pi, v1), (1, v2), per element. kick (0..1, per element): the upper piece
    starts with the slope of its own secant instead of the PCHIP knot slope (a C0 knot: used for the axial increments of the
    neck rows, whose normal has the rest length, so that PCHIP would start flat above the normal knot)"""
    p = np.asarray(p, float)
    h0, h1 = pi, 1.0 - pi
    d0 = (v1 - v0) / h0
    d1 = (v2 - v1) / h1
    same = d0 * d1 > 0
    w1, w2 = 2 * h1 + h0, h1 + 2 * h0
    m1 = np.where(same, (w1 + w2) / (w1 / np.where(same, d0, 1.0) + w2 / np.where(same, d1, 1.0)), 0.0)
    m0 = ((2 * h0 + h1) * d0 - h0 * d1) / (h0 + h1)
    m0 = np.where(np.sign(m0) != np.sign(d0), 0.0, m0)
    m0 = np.where((np.sign(d0) != np.sign(d1)) & (np.abs(m0) > np.abs(3 * d0)), 3 * d0, m0)
    m2 = ((2 * h1 + h0) * d1 - h1 * d0) / (h0 + h1)
    m2 = np.where(np.sign(m2) != np.sign(d1), 0.0, m2)
    m2 = np.where((np.sign(d1) != np.sign(d0)) & (np.abs(m2) > np.abs(3 * d1)), 3 * d1, m2)
    m1R = m1 if kick is None else m1 + kick * (np.where(np.abs(d1) > np.abs(m1), d1, m1) - m1)
    left = p <= pi
    tl = np.clip(p / h0, 0.0, 1.0)
    tr = np.clip((p - pi) / h1, 0.0, 1.0)
    yL = herm(tl, v0, v1, m0 * h0, m1 * h0)
    yR = herm(tr, v1, v2, m1R * h1, m2 * h1)
    return np.where(left, yL, yR)


class Model:
    def __init__(self, closing='main', ell_c=None, lead_x=None, kick=True, cap=True, maxframe=None, k_e=None, mesh='ladder'):
        ell_c = ELL_C if ell_c is None else ell_c
        lead_x = LEAD_X if lead_x is None else lead_x
        self.asset, K, self.Wm, self.T = CL.load()
        self.mesh = mesh
        if mesh == 'ladder':
            # the v3.1 interior (row ladder, build_asset_v32.ladder_mesh); the keyframes stay those built below
            _, _, self.Wm, self.T = CL.load(MESH_ASSET)
        if maxframe is not None:
            M = maxframe
            self.k_e = k_e or 17
        elif closing == 'v3':
            M = K['max']
            self.k_e = 17
        else:
            v = CL.VARIANTS[closing]
            M, self.closing_info = CL.dome(K, **v)
            self.k_e = v['k_e']
        self.closing = closing
        self.fault = None
        self.K = dict(D=K['deflated'], N=K['standard'], M=M)
        self.ell_c, self.lead_x, self.use_kick, self.use_cap = ell_c, lead_x, kick, cap
        R = {k: CL.rows_of(X) for k, X in self.K.items()}
        self.c = {k: R[k][0] for k in R}
        self.w = {k: R[k][1] for k in R}
        self.h = {k: R[k][2] for k in R}
        self.e = {k: R[k][3] for k in R}
        self.dh = {k: np.diff(self.h[k]) for k in R}
        hD = self.h['D']
        self.zeta = hD - hD[1]                    # deflated height above the knot tie point (m)
        self.zeta[0] = min(self.zeta[0], 0.0)
        k = np.arange(NROW)
        wD, wN, wM = self.w['D'], self.w['N'], self.w['M']
        # pi_k = the width ratio of the normal key frame on the rest -> max width path: the lateral cubic is then exactly linear
        # in p (d0 = d1), so every uniform state is a linear blend of neighbouring key frames row by row (monotone, smooth)
        ratio = (wN - wD) / np.maximum(wM - wD, 1e-9)
        self.pi = np.clip(ratio, PI_LO, 0.5)
        self.pi[k > 60] = 0.5
        # axial kick weight: the neck rows (pi well below 1/2) take a linear upper piece for the axial increments
        self.om = 1.0 - smoothstep((self.pi - 0.3) / 0.2)
        # the axial lead acts on the neck rows (knot block, closing, tube, lower band), fading out over the upper band
        self.lead_w = 1.0 + (LEAD_BODY - 1.0) * smoothstep((np.arange(NROW) - LEAD_ROW0) / (LEAD_ROW1 - LEAD_ROW0))
        self.pie = 0.5 * (self.pi[1:] + self.pi[:-1])
        self.ome = 0.5 * (self.om[1:] + self.om[:-1])
        aM = np.r_[self.dh['M'], self.dh['M'][-1]] / np.maximum(np.r_[self.dh['D'], self.dh['D'][-1]], 1e-6)
        self.aM = np.clip(0.5 * (aM + np.r_[aM[0], aM[:-1]]), 1.0, LMAX)
        # front coordinate xi(zeta): the knot side is compressed by XI_KAPPA (the closing inflates nearly as one piece, the
        # rounded end of the bulge), the slope xi' rising smoothly (smootherstep) to 1 over the closing and the tube
        zg = np.linspace(-0.01, float(self.zeta[-1]) + 0.01, 4001)
        slope = XI_KAPPA + (1 - XI_KAPPA) * smootherstep((zg - XI_Z0) / (XI_Z1 - XI_Z0))
        # the body rows (sparse in deflated height) are compressed too: a front's foot there spans more rows
        zb = float(self.zeta[ROW_BAND_TOP])
        bump = smootherstep((zg - zb - XI_B0) / (XI_B1 - XI_B0)) * (1 - smootherstep((zg - zb - XI_B2) / (XI_B3 - XI_B2)))
        slope = slope * (1 - (1 - XI_BODY) * bump)
        xg = np.concatenate([[0.0], np.cumsum(0.5 * (slope[1:] + slope[:-1]) * np.diff(zg))])
        self.xi = np.interp(self.zeta, zg, xg)
        self.xi -= self.xi[1]
        # landmarks (front coordinate xi)
        self.z_close = float(self.xi[self.k_e])
        self.z_J = float(self.xi[ROW_TUBE_TOP])
        self.z_B = float(self.xi[ROW_BAND_TOP])
        self.row_eq = int(np.argmax(wD[:80]))
        self.z_top = float(self.xi[-1])
        # (c): bulged width of the body rows beyond the band top, W_B + tau tanh((w_M - W_B)/tau) (C1 with the band flare,
        # saturating at W_B + tau: the rounded end of the bulge); p_B of those rows by inverting the lateral cubic
        self.W_B = float(wM[ROW_BAND_TOP])
        self.body_rows = k > ROW_BAND_TOP
        self.zz = np.linspace(-0.03, self.xi[-1] + 0.03, 1200)
        self.ell_tabs = {}
        self.ell_tabs['neck'] = self._ell_table(wM)
        # triangle zones by deflated centroid height
        D = self.K['D']
        self.XD = np.vstack([D, self.Wm @ D])
        O = (D[0] + D[NV - 1]) / 2
        zc = self.XD[self.T].mean(1)[:, 1] - O[1] - hD[1]
        self.tri_close = zc < self.zeta[self.k_e]
        self.tri_tube = (zc >= self.zeta[self.k_e]) & (zc < self.zeta[ROW_TUBE_TOP])
        self.aD = CL.tri_area(self.XD, self.T)
        nx = np.roll(np.arange(NV), -1)
        self.nx = nx
        self.eD = np.linalg.norm(D[nx] - D, axis=1)
        self.zone = np.array([i for i in range(NV) if all(((i + d) % NV) not in NOZ for d in (-1, 0, 1))])
        self.turnK = {k: float(np.max(np.abs(CL.turning(X))[self.zone])) for k, X in self.K.items()}
        self.turn_allow = max(self.turnK.values()) + 2.0
        self.revK = {k: self.reversal(X, np.zeros(NROW, bool)) for k, X in self.K.items()}
        self.rev_allow = dict(body=max(v['body'] for v in self.revK.values()) + 2.0, closing=max(v['closing'] for v in self.revK.values()) + 2.0)
        self.pgrid = np.linspace(0.0, 1.0, 2001)
        self.Wgrid = interp3(self.pgrid[:, None], self.pi[None, :], wD[None, :], wN[None, :], wM[None, :])   # 2001 x NROW
        # v3.2 curvature zones (rows): knot block 0..3, closing 4..k_e, tube k_e+1..22, band 23..48, body 49..equator, dome above
        rz = np.zeros(NROW, int)
        for kk in range(NROW):
            rz[kk] = 0 if kk <= 3 else 1 if kk <= self.k_e else 2 if kk <= ROW_TUBE_TOP else 3 if kk <= ROW_BAND_TOP else \
                4 if kk <= self.row_eq else 5
        self.row_zone = rz
        self.vrow = np.array([i if i < NROW else NV - 1 - i for i in range(NV)])
        self.vzone = rz[self.vrow]
        self.curvK = {k: self.curv_zone_min(X - 0.5 * (X[0] + X[NV - 1])) for k, X in self.K.items()}
        kfmin = [min(self.curvK[k][z][0] for k in self.curvK) for z in range(len(ZONES))]
        self.c_zone = np.array([C_KF_MARGIN * kfmin[z] if ZONES[z] in ('knot', 'closing') else C_TARGET for z in range(len(ZONES))])
        tk = CL.turning(self.K['M'])
        self.convex_sign = 1.0 if np.median(tk[60:106]) > 0 else -1.0
        self.dmerid = 1.0 - smoothstep((np.arange(NROW) - DOME_MERID[0]) / (DOME_MERID[1] - DOME_MERID[0]))
        # v3.2: tube max half-width (the long balloon's width), c-ii height fraction eta, the (c) bulged target at the park
        self.W_T = float(wM[ROW_TUBE_TOP])
        zt, zp = self.zeta[ROW_TUBE_TOP], self.zeta[-1]
        self.eta = np.clip((self.zeta - zt) / (zp - zt), 0.0, 1.0)
        self.ell_tabs['cap'] = self._ell_table(self.c_target(self.lateral(np.maximum(self.micro(Q_C0), self.phi(Q_C1)))[0])[0])
        self.z_a0 = self.z_B
        self._set_constants()

    @staticmethod
    def _fix(f, z):
        for _ in range(40):
            z = f(z)
        return z

    # ------------------------------------------------------------------------------------------------ v3.2 curvature gate
    def curvature(self, B):
        """per outline vertex: discrete curvature radius R = (|e_prev| + |e_next|) / 2 / |turning| (rad), the reference
        half-width w_ref (the vertex row's current half-width; in the dome zone the largest current half-width of the dome
        rows, so the pole is measured against the dome it closes), ratio R / w_ref and the turning (deg)"""
        a = B - np.roll(B, 1, axis=0)
        b = np.roll(B, -1, axis=0) - B
        th = np.abs(np.arctan2(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0], (a * b).sum(1)))
        L = 0.5 * (np.linalg.norm(a, axis=1) + np.linalg.norm(b, axis=1))
        R = L / np.maximum(th, 1e-12)
        (xa, _), (xb, _) = self.sides(B)
        w = 0.5 * (xa + xb)
        wref = w[self.vrow].copy()
        dome = self.vzone == 5
        wref[dome] = float(np.max(w[self.row_eq + 1:]))
        return R / np.maximum(wref, 1e-9), R, wref, np.degrees(th)

    def curv_zone_min(self, B):
        """per zone: (smallest ratio, vertex, turning deg)"""
        ratio, R, wref, th = self.curvature(B)
        out = []
        for z in range(len(ZONES)):
            idx = np.where(self.vzone == z)[0]
            j = int(idx[np.argmin(ratio[idx])])
            out.append((float(ratio[j]), j, float(th[j])))
        return out

    # ------------------------------------------------------------------------------------------------ v3.2 waist
    @staticmethod
    def cmax(a, b, sigma):
        d = np.abs(a - b)
        if sigma <= 0:
            return np.maximum(a, b)
        return np.maximum(a, b) + np.where(d < sigma, (sigma - d) ** 2 / (4 * sigma), 0.0)

    def waist(self, wbody, WT, lead=None):
        """the waist construction (module header, (2)): half-widths of all rows given the body-driven half-widths wbody and
        the tube's current half-width WT at its top; returns (w, sigma, k_top) with k_top the last row the waist changed
        (ROW_TUBE_TOP when nothing changed). lead = the tube's lead E (default WT - wbody[tube top])"""
        E = WT - float(wbody[ROW_TUBE_TOP]) if lead is None else lead
        k0 = ROW_TUBE_TOP + 1
        top = float(np.max(wbody[k0:]))
        sigma = max(0.0, min(WAIST_BETA * E, WAIST_KAPPA * (top - WT))) if E > 0 else 0.0
        w = np.array(wbody, float).copy()
        k_top = ROW_TUBE_TOP
        for k in range(k0, NROW):
            if wbody[k] >= WT + sigma:
                break
            w[k] = float(self.cmax(wbody[k], WT, sigma))
            if w[k] > wbody[k] + 1e-12:
                k_top = k
        return w, sigma, k_top

    def c_target(self, wU):
        """(c) bulged side of the front: the knot block, closing and tube at max, above the tube top the waist between the
        tube at max (W_T) and the body's current (unbulged) state, never beyond a row's max; returns (w, sigma, k_top)"""
        wM = self.w['M']
        wb = np.array(wU, float).copy()
        wb[:ROW_TUBE_TOP + 1] = wM[:ROW_TUBE_TOP + 1]
        w, sg, kt = self.waist(wb, self.W_T, lead=self.W_T - float(wU[ROW_TUBE_TOP]))
        return np.clip(w, wU, wM), sg, kt

    def _ell_table_raw(self, wref):
        return self.ell_c * 2 * np.interp(self.zz, self.xi, wref) / np.interp(self.zz, self.xi, self.aM)

    def _ell_table(self, wref):
        zz = self.zz
        raw = self._ell_table_raw(wref)
        ker = np.exp(-0.5 * (np.arange(-60, 61) / 20.0) ** 2)
        e = np.maximum(np.convolve(np.pad(raw, 60, mode='edge'), ker / ker.sum(), 'valid'), ELL_MIN)
        dz = zz[1] - zz[0]
        for i in range(1, len(zz)):
            e[i] = min(max(e[i], e[i - 1] - ELL_SLOPE * dz), e[i - 1] + ELL_SLOPE * dz)
        for i in range(len(zz) - 2, -1, -1):
            e[i] = min(e[i], e[i + 1] + ELL_SLOPE * dz)
        return e

    # ------------------------------------------------------------------------------------------------ geometry
    def ell(self, zf, kind='neck'):
        return float(np.interp(zf, self.zz, self.ell_tabs[kind]))

    def phi(self, q):
        q = float(q)
        return 2 * q * self.pi if q <= 0.5 else self.pi + (1 - self.pi) * (2 * q - 1)

    def blend(self, pU, pB, F):
        """row progress inside the front: the S profile F on the half-width, w = w_U + (w_B - w_U) F, p = W^-1(w). On the neck
        chain rows W is linear in p (pi_k = the width ratio), so there p = p_U + (p_B - p_U) F exactly; on body rows the lateral
        cubic is strongly concave and the S is kept on the silhouette"""
        pU = np.broadcast_to(np.asarray(pU, float), (NROW,))
        pB = np.broadcast_to(np.asarray(pB, float), (NROW,))
        wU, wB = self.lateral(pU)[0], self.lateral(pB)[0]
        p = self.p_of_w(wU + (wB - wU) * F) if self.fault != 'undershoot' else pU + (pB - pU) * F
        return np.clip(p, np.minimum(pU, pB), np.maximum(pU, pB)) if self.fault != 'undershoot' else np.clip(p, 0.0, 1.0)

    def p_of_w(self, wt):
        """per row the progress whose lateral cubic gives half-width wt (monotone inversion on the grid)"""
        out = np.empty(NROW)
        for i in range(NROW):
            out[i] = np.interp(wt[i], self.Wgrid[:, i], self.pgrid)
        return out

    def lateral(self, p):
        K = ('D', 'N', 'M')
        return [interp3(p, self.pi, *[getattr(self, q)[k] for k in K]) for q in ('w', 'c', 'e')]

    def axial(self, p):
        """axial increment per edge (per deflated zeta) of the edge progress (mean of the two rows)"""
        K = ('D', 'N', 'M')
        pe = 0.5 * (p[1:] + p[:-1])
        return interp3(pe, self.pie, *[self.dh[k] for k in K], kick=self.ome if self.use_kick else None)

    def state(self, p, info=None, mem=None):
        """outline (166 x 2, lip pair midpoint at the origin) of the row progress p. Inside a front (info with the unbulged
        and bulged progress pU, pB and the meridional fraction Fm per row) the axial increments follow from the meridional
        stretch m = sqrt(a^2 + c^2) (a axial, c lateral slope, both per deflated zeta): m runs monotonically from the
        unbulged to the bulged value, m = m_U + (m_B - m_U) Fm, and a = sqrt(m^2 - c^2) -- every outline edge then only
        lengthens while the front passes (task G) and the axial stretch leads the widening at the foot (Fm ahead of F)"""
        w, c, e = self.lateral(p)
        if info is not None and info.get('neg_lateral'):
            w = w.copy()
            w[12:15] *= -0.3                  # red control: a sign error in the lateral interpolation of three rows
        if info is not None and info.get('overshoot'):
            w = w * (1.0 + 0.05 * np.clip(p, 0, 1) ** 2)   # red control: the bulged state 5 % beyond the max key frame
        dz = np.diff(self.zeta)
        dh = self.axial(p)
        if info is not None and not info.get('no_axial_front') and (info.get('active', False) or info.get('stage') in ('parked', 'rise')):
            pU = np.broadcast_to(np.asarray(info['pU'], float), (NROW,))
            pB = np.broadcast_to(np.asarray(info['pB'], float), (NROW,))
            wU, wB = self.lateral(pU)[0], self.lateral(pB)[0]
            aU, aB = self.axial(pU) / dz, self.axial(pB) / dz
            cU, cB, cc = np.diff(wU) / dz, np.diff(wB) / dz, np.diff(w) / dz
            mU, mB = np.hypot(aU, cU), np.hypot(aB, cB)
            Fm = 0.5 * (info['pax'][1:] + info['pax'][:-1])
            mm = mU + (mB - mU) * Fm
            amin = np.minimum(aU, aB)
            a = np.sqrt(np.maximum(mm * mm - cc * cc, 0.0))
            # never beyond the key frames' axial stretch (the meridional length a lateral slope gives up is not turned into
            # axial stretch past the bulged state's)
            a = np.clip(a, amin, np.maximum(aU, aB))
            inside = np.abs(pB - pU)[1:] + np.abs(pB - pU)[:-1] > 1e-9
            # v3.2 (task 3): toward the top pole the meridional front fades into the plain axial(p) (dmerid 1 -> 0 over
            # DOME_MERID rows): near the pole the lateral slope is almost the whole meridian, and a small leading Fm there
            # turned into a large axial stretch (the pointed c-ii dome of v3.1, vertices 82 and 83)
            dm = 0.5 * (self.dmerid[1:] + self.dmerid[:-1]) if not info.get('no_dome_fade') else 1.0
            dh = np.where(inside, dm * a * dz + (1 - dm) * dh, dh)
        if mem is not None:
            # ratchet (a timeline run in time order): no outline edge (either side) gets shorter than it already was; the
            # axial increment takes up the difference when the lateral slope relaxes behind the front
            dxA, dxB, de = np.diff(c + w), np.diff(c - w), np.diff(e)
            if 'LA' in mem:
                need = np.maximum(np.sqrt(np.maximum(mem['LA'] ** 2 - dxA ** 2, 0.0)) - de,
                                  np.sqrt(np.maximum(mem['LB'] ** 2 - dxB ** 2, 0.0)) + de)
                # the axial stretch of a row never exceeds lambda_max through the ratchet (triangle area gate)
                dh = np.maximum(dh, np.minimum(need, np.maximum(dh, RATCHET_CAP * LMAX * dz)))
            mem['LA'] = np.hypot(dxA, dh + de)
            mem['LB'] = np.hypot(dxB, dh - de)
        h = np.r_[0.0, np.cumsum(dh)]
        return CL.from_rows(c - c[0], w, h, e, np.zeros(2))

    def interior(self, B):
        return np.vstack([B, self.Wm @ B])

    # ------------------------------------------------------------------------------------------------ front field
    def front(self, zf, side, ell):
        sgn = 1.0 if side == 'knot' else -1.0
        x = np.clip(sgn * (zf - self.xi) / ell + 0.5, 0.0, 1.0)
        self._x = x
        # axial front: leads at the foot, meets the lateral one at the head (g(0) = 0, g(1) = 1, g'(1) = 1, monotone for
        # lead_x < 4/9)
        g = np.clip(x + self.lead_x * self.lead_w * 6.75 * x * (1.0 - x) ** 2, 0.0, 1.0)
        # the lateral S: smootherstep of x^FOOT_GAMMA (FOOT_GAMMA > 1: a longer, gentler foot on the unbulged side)
        if self.fault == 'linear_front':
            return x, x
        F = smootherstep(x ** FOOT_GAMMA)
        if self.fault == 'undershoot':
            F = F - 0.25 * np.sin(np.pi * x) * (x < 0.5)          # an S that dips below the unbulged state at its foot
        return F, smootherstep(g)

    def micro(self, q):
        """(c) micro inflation of global progress q (0 -> Q_C0): every row at least MICRO_S x its rest half-width times
        q / Q_C0 of the way (the knot block, closing and tube reach their normal, rest + 15 %, Q72), and at least the uniform
        state phi(q) (the body: q = 0.03 is 6 % of rest -> normal); smooth maximum of the two widths, p by inversion"""
        wD = self.w['D']
        k = np.arange(NROW)
        sfac = MICRO_S + (MICRO_S_BAND - MICRO_S) * smootherstep((k - MICRO_ROW0) / (MICRO_ROW1 - MICRO_ROW0))
        w1 = wD + (np.minimum(sfac * wD, self.w['N']) - wD) * q / Q_C0
        w2 = self.lateral(self.phi(q))[0]
        w1 = np.where(self.pi >= 0.5 - 1e-9, np.minimum(w1, w2), w1)
        sc = 0.005 * wD
        wt = np.maximum(w1, w2) + sc * np.log1p(np.exp(-np.abs(w1 - w2) / sc)) - sc * np.log(2.0) * np.exp(-0.0 * wD)
        wt = np.maximum(wt, np.maximum(w1, w2))
        return np.maximum(self.p_of_w(wt), self.phi(q))

    def table_of(self, mode, stage):
        if mode in ('a', 'b'):
            return mode if mode in self.ell_tabs else 'neck'
        return 'c' if 'c' in self.ell_tabs else 'cap'

    def calibrate(self, target=None, rounds=2):
        """per mode, the front length table ell(zeta_f) that makes the measured front length (F = 0.05 -> 0.95, current
        axial) = target x the bulged diameter wherever it is measurable (else the heuristic table), smoothed and slope-limited"""
        for _ in range(rounds):
            new = {}
            for mode, tab, stages in (('a', 'a', ('front',)), ('b', 'b', ('front',)), ('ci', 'c', ('front',))):
                zs, es = [], []
                for s_ in np.linspace(0.0, 1.0, 121):
                    p, info = self.control(mode, s_)
                    if info['stage'] not in stages:
                        continue
                    zf = info['zf']

                    tgt = (ELL_TARGET if mode in ('a', 'b') else ELL_TARGET_C) if target is None else target

                    def ratio(ell):
                        p2, i2 = self.control(mode, s_, ell_override=ell)
                        fl = self.front_length(self.state(p2, i2), i2)
                        return None if fl is None else fl['ratio']
                    grid = np.geomspace(0.003, 0.12, 28)
                    rr = [ratio(e) for e in grid]
                    hit = None
                    for j in range(len(grid) - 1):
                        if rr[j] is not None and rr[j + 1] is not None and rr[j] <= tgt < rr[j + 1]:
                            lo, hi = grid[j], grid[j + 1]
                            for _k in range(12):
                                mid = 0.5 * (lo + hi)
                                rm = ratio(mid)
                                if rm is None:
                                    break
                                lo, hi = (mid, hi) if rm < tgt else (lo, mid)
                            hit = 0.5 * (lo + hi)
                            break
                    if hit is None:
                        continue
                    zs.append(zf)
                    es.append(hit)
                base = self.ell_tabs['neck' if mode in ('a', 'b') else 'cap']
                if len(zs) >= 3:
                    o = np.argsort(zs)
                    zs, es = np.array(zs)[o], np.array(es)[o]
                    raw = np.interp(self.zz, zs, es)
                    # outside the calibrated range: keep the heuristic table scaled to meet the calibrated end values
                    lo_m, hi_m = self.zz < zs[0], self.zz > zs[-1]
                    raw[lo_m] = base[lo_m] * es[0] / np.interp(zs[0], self.zz, base)
                    raw[hi_m] = base[hi_m] * es[-1] / np.interp(zs[-1], self.zz, base)
                else:
                    raw = base.copy()
                new[tab] = self._limit(raw)
                self.calib = getattr(self, 'calib', {})
                self.calib[tab] = dict(z=list(map(float, zs)), ell=list(map(float, es)))
            self.ell_tabs.update(new)
            self._set_constants()

    def _limit(self, raw):
        zz = self.zz
        ker = np.exp(-0.5 * (np.arange(-60, 61) / 20.0) ** 2)
        e = np.maximum(np.convolve(np.pad(raw, 60, mode='edge'), ker / ker.sum(), 'valid'), ELL_MIN)
        dz = zz[1] - zz[0]
        for i in range(1, len(zz)):
            e[i] = min(max(e[i], e[i - 1] - ELL_SLOPE * dz), e[i - 1] + ELL_SLOPE * dz)
        for i in range(len(zz) - 2, -1, -1):
            e[i] = min(e[i], e[i + 1] + ELL_SLOPE * dz)
        return e

    def _set_constants(self):
        ta, tc = self.table_of('a', 'front'), self.table_of('ci', 'front')
        self.z_end = self._fix(lambda z: -0.5 * max(self.ell(z, ta), self.ell(z, self.table_of('b', 'front'))) - 1e-4, 0.0)
        self.z_c0 = self._fix(lambda z: -0.5 * self.ell(z, tc) - 1e-4, 0.0)
        # v3.2: the parked front covers the whole waist (F >= PARK_F at the waist's top row k_top of the parked target), so the
        # parked shape is the waist target itself (c_target), not the product of the front S with it
        xg = np.linspace(0.0, 1.0, 20001)
        x_req = float(xg[np.argmax(smootherstep(xg ** FOOT_GAMMA) >= PARK_F)])
        wU = self.lateral(np.maximum(self.micro(Q_C0), self.phi(Q_C1)))[0]
        _, self.sigma_park, self.k_waist_park = self.c_target(wU)
        xi_end = float(self.xi[self.k_waist_park + 1])
        self.z_park = self._fix(lambda z: xi_end + (x_req - 0.5) * self.ell(z, tc), self.z_B)

    def control(self, mode, s, fault=None, ell_override=None):
        """timeline state with the red-control faults of run_v32 --fault applied (module header of red_controls_v32)"""
        self.fault = fault
        if fault == 'nonmonotone' and 0.3 < s < 0.7:
            s = s - 0.2 * np.sin(np.pi * (s - 0.3) / 0.4)
        p, info = self._control(mode, s, fault, ell_override)
        if fault in ('overshoot', 'neg_lateral', 'no_axial_front'):
            info[fault] = True
        return p, info

    def _control(self, mode, s, fault=None, ell_override=None):
        """(p per row, info) of timeline mode 'a', 'b', 'ci', 'cii' at control s in [0, 1]; info['pax'] is the axial front"""
        if mode in ('a', 'b'):
            qb = s
            q0, q1 = (Q_A0, 1.0) if mode == 'a' else (Q_B0, Q_B1)
            z0 = self.z_J - 0.3 * self.ell(self.z_J) if fault == 'start_in_tube' else self.z_a0
            r = float(np.clip((qb - q0) / (q1 - q0), 0.0, 1.0))
            zf = z0 + (self.z_end - z0) * r ** FRONT_POW
            ell = ell_override or self.ell(zf, self.table_of(mode, 'front')) * (0.3 if fault == 'short_front' else 1.0)
            pU, pB = self.phi(min(qb, 0.5)), self.phi(qb)
            F, Fa = self.front(zf, 'body', ell)
            p = self.blend(pU, pB, F)
            # the waist construction (module header (2)) with the tube's current width: the tube never leads the body here
            # (E <= 0, sigma = 0, plain maximum), so it changes nothing; the change is recorded (waistChange, m)
            w0 = self.lateral(p)[0]
            w1, sg, kt = self.waist(w0, float(w0[ROW_TUBE_TOP]))
            wchg = float(np.max(np.abs(w1 - w0)))
            if wchg > 0:
                chg = np.abs(w1 - w0) > 0
                p = np.where(chg, self.p_of_w(w1), p)
            pax = Fa
            ell0 = self.ell(z0, self.table_of(mode, 'front'))
            x0 = np.clip((self.xi - z0) / ell0 + 0.5, 0.0, 1.0)
            stage = 'front' if 0 < r < 1 else ('pre' if r == 0 else 'done')
            return p, dict(qb=qb, zf=zf, z0=z0, ell=ell, side='body', F=F, pU=pU, pB=pB, pax=pax, x=self._x.copy(), x0=x0, active=bool(qb > 0.5 + 1e-6 and r < 1.0), stage=stage,
                           kWaist=kt, sigma=sg, waistChange=wchg)
        if s <= S_C1:
            q = Q_C0 * s / S_C1
            p = self.micro(q)
            return p, dict(qb=q, zf=self.z_c0, ell=self.ell(self.z_c0, 'cap'), side='knot', F=np.zeros(NROW), pU=p.copy(), pB=p.copy(),
                           pax=np.zeros(NROW), active=False, stage='micro', kWaist=ROW_TUBE_TOP, sigma=0.0)
        qk = None
        if s <= S_C2:
            r = (s - S_C1) / (S_C2 - S_C1)
            zf = self.z_c0 + (self.z_park - self.z_c0) * r
            qb = Q_C0 + (Q_C1 - Q_C0) * r
            if fault == 'body_creeps':
                qb = Q_C0 + (0.13 - Q_C0) * r
            stage = 'front'
        else:
            zf = self.z_park
            r = (s - S_C2) / (1.0 - S_C2)
            if mode == 'ci':
                qb = Q_C1 + (1.0 - Q_C1) * r
                stage = 'parked'
            else:
                # (c-ii) bottom-up without a visible front (module header (3)): every row on its own uniform path at q_k
                gam = CII_GAMMA * (4.0 if fault == 'steep_cii' else 1.0)
                qk = Q_C1 + (1.0 - Q_C1) * (1.0 - (1.0 - r) ** (1.0 + gam * (1.0 - self.eta)))
                qb = float(qk[ROW_TUBE_TOP])
                stage = 'rise'
        ell = self.ell(zf, self.table_of(mode, 'front'))
        if ell_override:
            ell = ell_override
        if fault == 'short_front':
            ell = 0.3 * ell
        F, Fa = self.front(zf, 'knot', ell)
        # unbulged side: the larger of the micro-inflation value (neck rows at their normal) and the uniform state of q_b
        # (per row q_k in c-ii)
        ph = self.phi(qb) if qk is None else self.phi_rows(qk)
        pU = np.maximum(self.micro(Q_C0), ph)
        wU = self.lateral(pU)[0]
        if fault == 'no_waist':
            # red control: the v3.1 bulged side (band and knot side at max, the body at its own state): the band flare at max
            wb = np.where(np.arange(NROW) <= ROW_BAND_TOP, self.w['M'], wU)
            sg, kt = 0.0, ROW_BAND_TOP
        else:
            wb, sg, kt = self.c_target(wU)
            if fault == 'sharp_waist':
                wb, sg, kt = self._c_target_sigma(wU, 0.0)
        pB = np.maximum(np.minimum(self.p_of_w(wb), 1.0), pU)
        p = self.blend(pU, pB, F)
        if fault == 'no_fade' and stage == 'parked':
            # red control: the parked front's rows are frozen at their park-time progress while the body grows (the
            # junction cannot open into the shoulder)
            if getattr(self, '_p_park', None) is None:
                self._p_park = p.copy()
            p = np.where((F > 0.02) & (np.arange(NROW) > ROW_TUBE_TOP), np.minimum(p, self._p_park), p)
        elif stage != 'parked':
            self._p_park = None
        pax = Fa
        active = stage == 'front'
        return p, dict(qb=qb, zf=zf, ell=ell, side='knot', F=F, pU=pU, pB=pB, pax=pax, x=self._x.copy(), active=active, stage=stage,
                       kWaist=kt, sigma=sg, wU=wU, qk=qk)

    def phi_rows(self, q):
        q = np.asarray(q, float)
        return np.where(q <= 0.5, 2 * q * self.pi, self.pi + (1 - self.pi) * (2 * q - 1))

    def _c_target_sigma(self, wU, sigma):
        wM = self.w['M']
        wb = np.array(wU, float).copy()
        wb[:ROW_TUBE_TOP + 1] = wM[:ROW_TUBE_TOP + 1]
        w = wb.copy()
        kt = ROW_TUBE_TOP
        for k in range(ROW_TUBE_TOP + 1, NROW):
            if wb[k] >= self.W_T + sigma:
                break
            w[k] = float(self.cmax(wb[k], self.W_T, sigma))
            kt = k
        return np.clip(w, wU, wM), sigma, kt

    # ------------------------------------------------------------------------------------------------ readings
    def sides(self, B):
        """per side (A, B): rows' outward lateral coordinate and height (relative to the lip midpoint)"""
        k = np.arange(NROW)
        A = B[k]
        Bb = B[NV - 1 - k]
        cx = 0.5 * (A[0, 0] + Bb[0, 0])
        return (A[:, 0] - cx, A[:, 1]), (cx - Bb[:, 0], Bb[:, 1])

    def reversal(self, B, exempt):
        """slope-angle reversal (deg) per zone: closing (rows 4..k_e + 2: the angle to the axis must fall monotonically,
        any rise counts) and body (rows k_e.. equator: rise then fall, the depth of any dip counts); edges with an exempt
        end row are left out"""
        out = dict(closing=0.0, body=0.0, bodyAt=None)
        for x, y in self.sides(B):
            phi = np.degrees(np.arctan2(np.diff(x), np.diff(y)))
            ex = exempt[1:] | exempt[:-1]
            keq = int(np.argmax(x[:80]))
            cl = [j for j in range(4, self.k_e + 2) if not ex[j]]
            if len(cl) > 1:
                ph = phi[cl]
                rise = float(np.max(ph - np.minimum.accumulate(ph)))
                out['closing'] = max(out['closing'], rise)
            bd = [j for j in range(self.k_e, keq) if not ex[j]]
            if len(bd) > 2:
                ph = phi[bd]
                pre = np.maximum.accumulate(ph)
                suf = np.maximum.accumulate(ph[::-1])[::-1]
                dip = np.minimum(pre, suf) - ph
                j = int(np.argmax(dip))
                if dip[j] > out['body']:
                    out['body'] = float(dip[j])
                    out['bodyAt'] = int(bd[j])
        return out

    def front_length(self, B, info):
        """current axial length between the F = 0.05 and F = 0.95 levels of the front over the bulged diameter at the front
        centre (2 x the half-width of the bulged state p_B there); None when a level is outside the chain or the width
        contrast at the centre (bulged / unbulged) is below 1.3"""
        F = info['F']
        if not info['active']:
            return None
        K = ('D', 'N', 'M')
        wB = interp3(np.broadcast_to(info['pB'], (NROW,)), self.pi, *[self.w[k] for k in K])
        wU = interp3(np.broadcast_to(info['pU'], (NROW,)), self.pi, *[self.w[k] for k in K])
        zf = info['zf']
        if not (self.xi[0] <= zf <= self.xi[-1]):
            return None
        wBc, wUc = float(np.interp(zf, self.xi, wB)), float(np.interp(zf, self.xi, wU))
        if wBc / max(wUc, 1e-9) < 1.3:
            return None
        (xa, ya), (xb, yb) = self.sides(B)
        y = 0.5 * (ya + yb)
        order = np.arange(NROW) if info['side'] == 'body' else np.arange(NROW)[::-1]
        Fo = F[order]

        def level(f):
            if Fo.max() < f:
                return None
            k = int(np.argmax(Fo >= f))
            if k == 0:
                return None
            t = (f - Fo[k - 1]) / (Fo[k] - Fo[k - 1])
            return (1 - t) * y[order[k - 1]] + t * y[order[k]]
        a, b = level(0.05), level(0.95)
        if a is None or b is None:
            return None
        return dict(L=abs(b - a), D=2 * wBc, ratio=abs(b - a) / (2 * wBc), contrast=wBc / wUc)

    def simple(self, B):
        A = B
        d = np.roll(B, -1, axis=0) - A
        n = len(B)
        for i in range(n - 2):
            j = np.arange(i + 2, n if i > 0 else n - 1)
            p, r = A[i], d[i]
            q, s_ = A[j], d[j]
            rxs = r[0] * s_[:, 1] - r[1] * s_[:, 0]
            qp = q - p
            with np.errstate(divide='ignore', invalid='ignore'):
                t = (qp[:, 0] * s_[:, 1] - qp[:, 1] * s_[:, 0]) / rxs
                u = (qp[:, 0] * r[1] - qp[:, 1] * r[0]) / rxs
            if np.any((np.abs(rxs) > 1e-18) & (t > 1e-9) & (t < 1 - 1e-9) & (u > 1e-9) & (u < 1 - 1e-9)):
                return False
        return True

    def check(self, B, info, prev=None):
        """per-frame gate readings of outline B with front info"""
        X = self.interior(B)
        ar = CL.tri_area(X, self.T)
        sv = CL.principal(self.XD, X, self.T)
        eB = np.linalg.norm(B[self.nx] - B, axis=1)
        # the moving front: the support of its S profile (0 < F < 1) where the contrast p_B - p_U exceeds 0.02
        # v3.2: only a moving front is exempt (no exemption once the (c) front is parked, task 2)
        exempt = (info['F'] > 1e-6) & (info['F'] < 1 - 1e-6) & ((np.asarray(info['pB']) - np.asarray(info['pU'])) > 0.02) & \
            bool(info['active'])
        if not info.get('exemptFront', True):
            exempt[:] = False
        rev = self.reversal(B, exempt)
        revAll = self.reversal(B, np.zeros(NROW, bool))
        tr = np.abs(CL.turning(B))
        r = dict(orient=bool(np.all(ar > 0)), minArea=float((ar / self.aD).min()),
                 edgeMinD=float((eB / self.eD).min()), edgeMaxD=float((eB / self.eD).max()),
                 triSqrtAreaMax=float(np.sqrt(np.abs(ar / self.aD)).max()),
                 triMinClose=float(sv[self.tri_close, 1].min()), triMinTube=float(sv[self.tri_tube, 1].min()),
                 triMinOther=float(sv[~self.tri_close & ~self.tri_tube, 1].min()),
                 turnMax=float(tr[self.zone].max()), turnAt=int(self.zone[int(np.argmax(tr[self.zone]))]),
                 revClosing=rev['closing'], revBody=rev['body'], revBodyAt=rev['bodyAt'],
                 revBodyAll=revAll['body'], revClosingAll=revAll['closing'])
        if prev is not None:
            ep = np.linalg.norm(prev[self.nx] - prev, axis=1)
            r['timeEdgeMin'] = float((eB / ep).min())
        # v3.2: zoned curvature-radius gate (ratio / c_zone >= 1 passes), body area and width
        ratio, R, wref, th = self.curvature(B)
        q = ratio / self.c_zone[self.vzone]
        r['curvQ'] = q
        r['curvRatio'] = ratio
        r['curvZone'] = [(float(ratio[idx].min()), int(idx[np.argmin(ratio[idx])])) for idx in
                         (np.where(self.vzone == z)[0] for z in range(len(ZONES)))]
        r['curvWorst'] = float(q.min())
        r['curvWorstAt'] = int(np.argmin(q))
        r.update(self.body_readings(B))
        r.update(self.convexity(B))
        r.update(self.waist_readings(B))
        r.update(self.nofront(B, int(info.get('kWaist', ROW_TUBE_TOP))))
        return r

    def convexity(self, B):
        """above the widest row of the body (rows > 22): the most inward turning (deg, < 0 = concave) of the outline vertices of
        the rows above it and the top pole (the convex sign from the max key frame)"""
        (xa, _), (xb, _) = self.sides(B)
        w = 0.5 * (xa + xb)
        kw = ROW_TUBE_TOP + 1 + int(np.argmax(w[ROW_TUBE_TOP + 1:]))
        tr = CL.turning(B) * self.convex_sign
        rows = np.arange(kw + 1, NROW)
        idx = np.r_[rows, NV - 1 - rows]
        j = int(idx[np.argmin(tr[idx])])
        return dict(convexMin=float(tr[j]), convexAt=j, widestRow=kw)

    def waist_readings(self, B, to_equator=False):
        """between the tube top (row 22) and the widest row (to_equator: the body equator row of the key frames, the parked-
        moment gate 'from the tube to the body equator'): the deepest local minimum of the half-width (narrowing, relative
        to the smaller of the maxima on both sides, / tube-top half-width) and the largest interior local maximum (a row
        wider than both neighbours with a lower row after it) over the tube-top half-width"""
        (xa, _), (xb, _) = self.sides(B)
        w = 0.5 * (xa + xb)
        k0 = ROW_TUBE_TOP
        kw = self.row_eq if to_equator else k0 + 1 + int(np.argmax(w[k0 + 1:]))
        seg = w[k0:kw + 1]
        pre = np.maximum.accumulate(seg)
        suf = np.maximum.accumulate(seg[::-1])[::-1]
        dip = np.minimum(pre, suf) - seg
        WT = float(w[k0])
        j = int(np.argmax(dip))
        # interior local maxima (a bulge): a row higher than every row after it up to a later rise
        bump = 0.0
        bumpAt = None
        for i in range(1, len(seg) - 1):
            if seg[i] > seg[i - 1] and seg[i] >= seg[i + 1] and np.min(seg[i + 1:]) < seg[i] - WAIST_TOL * WT:
                if seg[i] / WT > bump:
                    bump, bumpAt = float(seg[i] / WT), k0 + i
        return dict(waistDip=float(dip[j] / WT), waistDipAt=k0 + j, waistBump=bump, waistBumpAt=bumpAt, tubeTopW=WT, waistEnd=kw)

    def nofront(self, B, k_waist):
        """(module header (4)): largest |d f / d h| x the body diameter on the rows above the waist (f = the silhouette progress)
        and the 10-90 % span of f along the current height over the body diameter"""
        (xa, ya), (xb, yb) = self.sides(B)
        w = 0.5 * (xa + xb)
        h = 0.5 * (ya + yb)
        k0 = max(ROW_BAND_TOP, k_waist + 1)
        k = np.arange(k0, NOFRONT_TOP + 1)
        f = (w[k] - self.w['D'][k]) / (self.w['M'][k] - self.w['D'][k])
        D = 2 * float(w[ROW_TUBE_TOP + 1:].max())
        g = np.abs(np.diff(f)) / np.maximum(np.abs(np.diff(h[k])), 1e-9) * D
        return dict(frontG=float(g.max()), frontGAt=int(k[int(np.argmax(g))]), frontDf=float(f.max() - f.min()))

    def body_readings(self, B):
        """body (rows above the band top) area of the outline polygon 48..117, its largest half-width, and the half-widths"""
        P = B[ROW_BAND_TOP:NV - ROW_BAND_TOP]
        x, y = P[:, 0], P[:, 1]
        area = 0.5 * abs(float(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1))))
        (xa, _), (xb, _) = self.sides(B)
        w = 0.5 * (xa + xb)
        return dict(bodyArea=area, bodyWMax=float(w[ROW_BAND_TOP + 1:].max()), bodyWMaxRow=int(ROW_BAND_TOP + 1 + np.argmax(w[ROW_BAND_TOP + 1:])))
