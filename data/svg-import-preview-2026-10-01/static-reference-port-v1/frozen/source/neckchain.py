"""NC7-2026-09-26 (Q75 scheme A): the shape-independent "neck chain" module, extracted from the round v3.2 model
(round-neck-v32-2026-09-25/scripts/model_v32.py, whose header describes the model; the formulas below are that model's,
unchanged). Kinematic specification (key-frame interpolation, NOT physics).

The chain: knot block (rows 0..3), closing (4..k_e), tube (k_e..22), waist (the rows above the tube top; not a fixed set of
rows: at every instant cmax_sigma(body's current half-width, tube's current half-width), module constants (2)), then the body.
A shape is a ShapeSpec:
  * the outline has NV vertices; rows k = 0..NROW-1 are the vertex pairs (k, NV-1-k) (the neck chain, the waist rows and as many
    body rows as the shape allows); the NV - 2 NROW vertices between row NROW-1 on side A and on side B are "free" body
    vertices (round: none; heart: the lobes and the top notch);
  * rows use the v3.2 row machinery (per-row progress p, PCHIP lateral / axial interpolation of the three key frames, the
    front, the waist, the edge ratchet);
  * a free vertex follows the shape's own three-state interpolation: its key-frame coordinates in the frame of the last row
    (origin at the pair midpoint, x along the pair) are PCHIP-interpolated (interp3, pi = 1/2) at its own progress p_v and
    placed in the current frame of that row, so the body rides on the neck chain rows below it;
  * per-shape landmarks (k_e, tube top 22, band top 48, the dome rows, the c-ii height fraction eta or a distance field, the
    convex-gate mode) are fields of the spec; the round spec reproduces v3.2 frame by frame (compare_v32.py).
Gate adaptations for non-convex shapes (convex_mode 'no_new_concave'): above the widest row no vertex turns more inward than
its most inward key-frame turning (0 for vertices convex in every key frame) minus CONVEX_TOL: no concavity beyond the key
frames. Curvature zones: c = min(C_TARGET, C_KF_MARGIN x key-frame minimum) outside the knot block and closing (the round
values are unchanged since its key-frame minima exceed C_TARGET / C_KF_MARGIN); an extra zone 'notch' for concave corners.
"""
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
RV32 = os.path.join(PROTO, 'round-neck-v32-2026-09-25')
# task 2: the round's final max closing (80 deg, README section 2): closing_nc.dome with these parameters
ROUND_FINAL = dict(theta0=80.0, q=1.2, k_e=17, W_rule='top', sm_pow=6.0)
ROUND_FINAL_ASSET = os.path.join(BASE, 'assets', 'round-final', 'round.balloonmesh')
sys.path.insert(0, os.path.join(RV32, 'scripts'))
sys.path.insert(0, HERE)
import closing_v32 as CL  # noqa: E402

MESH_ASSET = os.path.join(RV32, 'assets', 'round-v32', 'round.balloonmesh')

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
ZONES = ('knot', 'closing', 'tube', 'band', 'body', 'dome', 'notch')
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


def rows_of(X, nv, nrow):
    """per row k (pair k, nv-1-k): centre x, half-width w, mean height h (relative to the lip pair midpoint), half height
    difference e (closing_v32.rows_of for any vertex count)"""
    A = X[:nrow]
    B = X[nv - 1 - np.arange(nrow)]
    O = (X[0] + X[nv - 1]) / 2
    c = (A[:, 0] + B[:, 0]) / 2
    w = (A[:, 0] - B[:, 0]) / 2
    h = ((A[:, 1] + B[:, 1]) / 2) - O[1]
    e = (A[:, 1] - B[:, 1]) / 2
    return c, w, h, e, O


def from_rows(c, w, h, e, O, nv, nrow):
    X = np.zeros((nv, 2))
    k = np.arange(nrow)
    X[k, 0] = c + w
    X[k, 1] = O[1] + h + e
    X[nv - 1 - k, 0] = c - w
    X[nv - 1 - k, 1] = O[1] + h - e
    return X


def row_frame(X, nv, nrow):
    """frame of the last row: origin (pair midpoint), unit lateral u (side B -> side A), unit normal v (toward the body)"""
    a, b = X[nrow - 1], X[nv - nrow]
    o = 0.5 * (a + b)
    u = (a - b) / np.linalg.norm(a - b)
    return o, u, np.array([-u[1], u[0]])


class ShapeSpec:
    """what the neck-chain model needs of a shape (module header). Keyword fields override the round v3.2 defaults."""
    def __init__(self, name, K, Wm, T, nrow, k_e, **kw):
        self.name, self.K, self.Wm, self.T, self.nrow, self.k_e = name, K, Wm, T, nrow, k_e
        self.nv = len(K['D'])
        self.closing_info = kw.get('closing_info', {})
        self.pi_body_row = kw.get('pi_body_row', 60)        # rows above: pi = 1/2 (body)
        self.nofront_top = kw.get('nofront_top', NOFRONT_TOP)
        self.dome_merid = kw.get('dome_merid', DOME_MERID)
        self.eq_rows = kw.get('eq_rows', 80)                # the widest deflated row is searched below this row
        self.eta_rows = kw.get('eta_rows')                  # c-ii distance fraction per row (None: v3.2 height fraction)
        self.eta_free = kw.get('eta_free')                  # ... per free vertex
        self.zone_free = kw.get('zone_free')                # curvature zone per free vertex (default 'dome')
        self.convex_mode = kw.get('convex_mode', 'convex')  # 'convex' (v3.2) or 'no_new_concave'
        self.dome_ref_from = kw.get('dome_ref_from', 1)     # dome reference half-width: max over rows >= row_eq + this
        self.cii_gamma = kw.get('cii_gamma', CII_GAMMA)     # c-ii bottom-up exponent (module constants (3))
        self.rev_split = kw.get('rev_split')                # reversal body zone split at this row (None: v3.2, one zone)
        self.c_rel = kw.get('c_rel')                        # body-side curvature zones relative to the key frames (None: v3.2)
        self.free_law = kw.get('free_law', 'offset')        # free vertices: 'offset' (heart) or 'edge' (bunny, rabbit-cookie, notes)
        self.corners = kw.get('corners')                    # 'edge': kept corner vertex ids (the gap spread keeps off them)
        self.corner_guard = kw.get('corner_guard', 0.025)   # 'edge': arclength (m) over which the spread weight ramps in
        self.guard_turn = kw.get('guard_turn')              # 'edge': also guard vertices with key-frame turning below this (deg)
        self.spread_remaining = kw.get('spread_remaining', True)  # 'edge': spread weight x the edge's remaining progress
        self.c_rel_lips = kw.get('c_rel_lips', False)       # row centres interpolated relative to the lips
        self.waist_centre = kw.get('waist_centre', False)   # waist rows' centres follow the tube's by the tube's share
        self.round_end = kw.get('round_end', False)          # narrow head may serve as the long tube's round end (Q78)


def round_spec(closing='main', maxframe=None, k_e=None, mesh='ladder', mesh_asset=None):
    """the round v3.2 spec (model_v32.Model.__init__): v3 key frames, the max closing rebuilt by closing_v32.dome"""
    asset, K, Wm, T = CL.load()
    if mesh == 'ladder':
        if mesh_asset is None and closing == ROUND_FINAL:
            mesh_asset = ROUND_FINAL_ASSET      # the final asset's ladder (top pole fix, ncmesh)
        _, _, Wm, T = CL.load(mesh_asset or MESH_ASSET)
    info = {}
    if maxframe is not None:
        M = maxframe
        k_e = k_e or 17
    elif closing == 'v3':
        M = K['max']
        k_e = 17
    elif isinstance(closing, dict):
        import closing_nc
        M, info = closing_nc.dome(K, **closing)
        k_e = closing['k_e']
    else:
        v = CL.VARIANTS[closing]
        M, info = CL.dome(K, **v)
        k_e = v['k_e']
    return ShapeSpec('round', dict(D=K['deflated'], N=K['standard'], M=M), Wm, T, CL.NROW, k_e, closing_info=info)


class Model:
    def __init__(self, closing='main', ell_c=None, lead_x=None, kick=True, cap=True, maxframe=None, k_e=None, mesh='ladder',
                 spec=None):
        ell_c = ELL_C if ell_c is None else ell_c
        lead_x = LEAD_X if lead_x is None else lead_x
        if spec is None:
            spec = round_spec(closing, maxframe, k_e, mesh)
        self.spec = spec
        self.NV, self.NROW = spec.nv, spec.nrow
        self.NOZ = (self.NV - 3, self.NV - 2, self.NV - 1, 0, 1, 2)
        self.free = np.arange(self.NROW, self.NV - self.NROW)
        self.nofront_top, self.dome_merid = spec.nofront_top, spec.dome_merid
        self.Wm, self.T, self.k_e = spec.Wm, spec.T, spec.k_e
        self.closing_info = spec.closing_info
        self.mesh = mesh
        self.closing = closing if spec.name == 'round' else spec.name
        self.fault = None
        self.K = dict(spec.K)
        self.ell_c, self.lead_x, self.use_kick, self.use_cap = ell_c, lead_x, kick, cap
        R = {k: rows_of(X, self.NV, self.NROW) for k, X in self.K.items()}
        # row centres: absolute (v3.2), or relative to the frame's lip centre (spec.c_rel_lips; the key frames are placed apart in
        # the asset, and PCHIP is homogeneous but not additive: an off-axis row centre on a similar body is then interpolated
        # exactly only relative to the lips, rabbit-cookie 0.1 mm / 0.09 deg at a uniform state otherwise)
        self.c = {k: (R[k][0] - R[k][0][0] if spec.c_rel_lips else R[k][0]) for k in R}
        self.w = {k: R[k][1] for k in R}
        self.h = {k: R[k][2] for k in R}
        self.e = {k: R[k][3] for k in R}
        self.dh = {k: np.diff(self.h[k]) for k in R}
        hD = self.h['D']
        self.zeta = hD - hD[1]                    # deflated height above the knot tie point (m)
        self.zeta[0] = min(self.zeta[0], 0.0)
        k = np.arange(self.NROW)
        wD, wN, wM = self.w['D'], self.w['N'], self.w['M']
        # pi_k = the width ratio of the normal key frame on the rest -> max width path: the lateral cubic is then exactly linear
        # in p (d0 = d1), so every uniform state is a linear blend of neighbouring key frames row by row (monotone, smooth)
        ratio = (wN - wD) / np.maximum(wM - wD, 1e-9)
        self.pi = np.clip(ratio, PI_LO, 0.5)
        self.pi[k > spec.pi_body_row] = 0.5
        # axial kick weight: the neck rows (pi well below 1/2) take a linear upper piece for the axial increments
        self.om = 1.0 - smoothstep((self.pi - 0.3) / 0.2)
        # the axial lead acts on the neck rows (knot block, closing, tube, lower band), fading out over the upper band
        self.lead_w = 1.0 + (LEAD_BODY - 1.0) * smoothstep((np.arange(self.NROW) - LEAD_ROW0) / (LEAD_ROW1 - LEAD_ROW0))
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
        self.row_eq = int(np.argmax(wD[:spec.eq_rows]))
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
        O = (D[0] + D[self.NV - 1]) / 2
        zc = self.XD[self.T].mean(1)[:, 1] - O[1] - hD[1]
        self.tri_close = zc < self.zeta[self.k_e]
        self.tri_tube = (zc >= self.zeta[self.k_e]) & (zc < self.zeta[ROW_TUBE_TOP])
        self.aD = CL.tri_area(self.XD, self.T)
        nx = np.roll(np.arange(self.NV), -1)
        self.nx = nx
        self.eD = np.linalg.norm(D[nx] - D, axis=1)
        self.zone = np.array([i for i in range(self.NV) if all(((i + d) % self.NV) not in self.NOZ for d in (-1, 0, 1))])
        self.turnK = {k: float(np.max(np.abs(CL.turning(X))[self.zone])) for k, X in self.K.items()}
        self.turn_allow = max(self.turnK.values()) + 2.0
        self.revK = {k: self.reversal(X, np.zeros(self.NROW, bool)) for k, X in self.K.items()}
        self.rev_allow = dict(body=max(v['body'] for v in self.revK.values()) + 2.0, closing=max(v['closing'] for v in self.revK.values()) + 2.0)
        self.pgrid = np.linspace(0.0, 1.0, 2001)
        self.Wgrid = interp3(self.pgrid[:, None], self.pi[None, :], wD[None, :], wN[None, :], wM[None, :])   # 2001 x self.NROW
        # v3.2 curvature zones (rows): knot block 0..3, closing 4..k_e, tube k_e+1..22, band 23..48, body 49..equator, dome above
        rz = np.zeros(self.NROW, int)
        for kk in range(self.NROW):
            rz[kk] = 0 if kk <= 3 else 1 if kk <= self.k_e else 2 if kk <= ROW_TUBE_TOP else 3 if kk <= ROW_BAND_TOP else \
                4 if kk <= self.row_eq else 5
        self.row_zone = rz
        self.vrow = np.array([i if i < self.NROW else self.NV - 1 - i if i >= self.NV - self.NROW else self.NROW - 1
                              for i in range(self.NV)])
        self.vzone = rz[self.vrow]
        if len(self.free):
            self.vzone[self.free] = 5 if spec.zone_free is None else np.asarray(spec.zone_free)
        # free vertices: key-frame coordinates in the last row's frame (readings), and the row-consistent offsets used by state():
        # lateral from the last row's centre c_K, height from the last row's mean height h_K (module header)
        self.Lfree, self.FX, self.FY = {}, {}, {}
        for kk, X in self.K.items():
            o, u, v = row_frame(X, self.NV, self.NROW)
            R_ = X[self.free] - o
            self.Lfree[kk] = np.stack([R_ @ u, R_ @ v], 1)
            O_ = 0.5 * (X[0] + X[self.NV - 1])
            self.FX[kk] = X[self.free, 0] - self.c[kk][-1] - (O_[0] if spec.c_rel_lips else 0.0)
            self.FY[kk] = X[self.free, 1] - O_[1] - self.h[kk][-1]
        self.curvK = {k: self.curv_zone_min(X - 0.5 * (X[0] + X[self.NV - 1])) for k, X in self.K.items()}
        kfmin = [min(self.curvK[k][z][0] for k in self.curvK) for z in range(len(ZONES))]
        self.c_zone = np.array([C_KF_MARGIN * kfmin[z] if ZONES[z] in ('knot', 'closing') else min(C_TARGET, C_KF_MARGIN * kfmin[z])
                                for z in range(len(ZONES))])
        if spec.c_rel is not None:
            # transplanted shapes: the body-side zones may tighten to the same fraction of their own sharpest key-frame bend as
            # the round's body zone (c / key-frame minimum = 0.5 / 1.27, README "方法")
            for z in range(4, len(ZONES)):
                self.c_zone[z] = min(C_TARGET, spec.c_rel * kfmin[z])
        tk = CL.turning(self.K['M'])
        if spec.name == 'round':
            self.convex_sign = 1.0 if np.median(tk[60:106]) > 0 else -1.0
        else:
            Nn = self.K['N']
            self.convex_sign = 1.0 if np.sum(Nn[:, 0] * np.roll(Nn[:, 1], -1) - np.roll(Nn[:, 0], -1) * Nn[:, 1]) > 0 else -1.0
        # 'no_new_concave': per vertex the most inward key-frame turning (<= 0), the allowance of the convex gate
        self.kf_concave = np.minimum(0.0, np.min([CL.turning(X) * self.convex_sign for X in self.K.values()], axis=0))
        self.dmerid = 1.0 - smoothstep((np.arange(self.NROW) - self.dome_merid[0]) / (self.dome_merid[1] - self.dome_merid[0]))
        # v3.2: tube max half-width (the long balloon's width), c-ii height fraction eta, the (c) bulged target at the park
        self.W_T = float(wM[ROW_TUBE_TOP])
        zt, zp = self.zeta[ROW_TUBE_TOP], self.zeta[-1]
        self.eta = np.clip((self.zeta - zt) / (zp - zt), 0.0, 1.0) if spec.eta_rows is None else np.asarray(spec.eta_rows, float)
        self.eta_free = np.ones(len(self.free)) if spec.eta_free is None else np.asarray(spec.eta_free, float)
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
        dome = self.vzone >= 5          # dome and notch: against the largest current half-width of the dome rows
        wref[dome] = float(np.max(w[min(self.row_eq + self.spec.dome_ref_from, self.NROW - 1):]))
        return R / np.maximum(wref, 1e-9), R, wref, np.degrees(th)

    def curv_zone_min(self, B):
        """per zone: (smallest ratio, vertex, turning deg)"""
        ratio, R, wref, th = self.curvature(B)
        out = []
        for z in range(len(ZONES)):
            idx = np.where(self.vzone == z)[0]
            if len(idx) == 0:
                out.append((9.0, -1, 0.0))
                continue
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
        # tau: the tube's share of each waist row (d cmax / d WT, 0..1), for the waist centre line (spec.waist_centre)
        self._tau = np.zeros(self.NROW)
        for k in range(k0, self.NROW):
            if wbody[k] >= WT + sigma:
                break
            w[k] = float(self.cmax(wbody[k], WT, sigma))
            self._tau[k] = float(np.clip(0.5 + (WT - wbody[k]) / (2 * sigma), 0.0, 1.0)) if sigma > 0 else float(WT > wbody[k])
            if w[k] > wbody[k] + 1e-12:
                k_top = k
        if len(self.free) and k_top >= self.NROW - 2 and not self.spec.round_end:
            raise ValueError('waist reaches the last row (the free body cannot follow the waist): add body rows')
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
        pU = np.broadcast_to(np.asarray(pU, float), (self.NROW,))
        pB = np.broadcast_to(np.asarray(pB, float), (self.NROW,))
        wU, wB = self.lateral(pU)[0], self.lateral(pB)[0]
        p = self.p_of_w(wU + (wB - wU) * F) if self.fault != 'undershoot' else pU + (pB - pU) * F
        return np.clip(p, np.minimum(pU, pB), np.maximum(pU, pB)) if self.fault != 'undershoot' else np.clip(p, 0.0, 1.0)

    def p_of_w(self, wt):
        """per row the progress whose lateral cubic gives half-width wt (monotone inversion on the grid)"""
        out = np.empty(self.NROW)
        for i in range(self.NROW):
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
        if self.spec.waist_centre and info is not None and info.get('tau') is not None:
            # spec.waist_centre: a waist row's centre follows the tube's (row 22) by the tube's share tau of its width (the waist
            # continues the tube: its rows at the tube's width keep the tube's straight axis instead of the body's centre line,
            # whose sub-mm offsets on the deflated row spacing read as a +-3 deg sway, rabbit-cookie c-ii)
            tau = np.asarray(info['tau'], float)
            c = c + tau * (c[ROW_TUBE_TOP] - c)
        if info is not None and info.get('neg_lateral'):
            w = w.copy()
            w[12:15] *= -0.3                  # red control: a sign error in the lateral interpolation of three rows
        if info is not None and info.get('overshoot'):
            w = w * (1.0 + 0.05 * np.clip(p, 0, 1) ** 2)   # red control: the bulged state 5 % beyond the max key frame
        dz = np.diff(self.zeta)
        dh = self.axial(p)
        if info is not None and not info.get('no_axial_front') and (info.get('active', False) or info.get('stage') in ('parked', 'rise')):
            pU = np.broadcast_to(np.asarray(info['pU'], float), (self.NROW,))
            pB = np.broadcast_to(np.asarray(info['pB'], float), (self.NROW,))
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
            # self.dome_merid rows): near the pole the lateral slope is almost the whole meridian, and a small leading Fm there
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
        X = from_rows(c - c[0], w, h, e, np.zeros(2), self.NV, self.NROW)
        if len(self.free):
            # free vertices (module header): the shape's own three-state interpolation of their offsets from the last row
            # (lateral from its centre, height from its mean height), placed on the last row's current centre and height, the
            # same PCHIP the rows use for w and dh (for similar key frames every offset scales alike: no kink at the join)
            pf = self.pfree_of(p, info)
            half = np.full(len(pf), 0.5)
            if self.spec.free_law == 'edge':
                X[self.free] = self.free_edge_chain(X, pf, float(p[-1]))
            else:
                X[self.free, 0] = (c[-1] - c[0]) + interp3(pf, half, self.FX['D'], self.FX['N'], self.FX['M'])
                X[self.free, 1] = h[-1] + interp3(pf, half, self.FY['D'], self.FY['N'], self.FY['M'])
        return X

    def free_edge_chain(self, X, pf, pK):
        """free-vertex law 'edge' (NC7 second executor, README 2.5): the chain row K side A -> free vertices -> row K side B is
        integrated from side A edge by edge, each edge the PCHIP (pi = 1/2) of its three key-frame edge vectors at the edge's
        progress (mean of its two ends; the row-K ends at the last row's progress), and the closing gap to row K side B spread along the chain (weights below). With similar key frames every edge keeps its key-frame direction, so the local turning is
        the key frames' whatever the progress differences along the chain (the 'offset' law places each vertex at its own scale
        about the last row's centre: a progress difference of 0.004 between the neighbours of a concave ear root, 20 cm from the
        last row, turned the corner 6 deg); for a uniform progress both laws coincide (similar frames, PCHIP homogeneous)"""
        if not hasattr(self, '_chainE'):
            ids = np.r_[self.NROW - 1, self.free, self.NV - self.NROW]
            self._chainIds = ids
            self._chainE = {k: np.diff(self.K[k][ids], axis=0) for k in ('D', 'N', 'M')}
        q = np.r_[pK, np.asarray(pf, float), pK]
        qe = 0.5 * (q[1:] + q[:-1])
        E = np.stack([interp3(qe, np.full(len(qe), 0.5), self._chainE['D'][:, j], self._chainE['N'][:, j], self._chainE['M'][:, j])
                      for j in range(2)], 1)
        if self.spec.round_end:
            # Component-wise interpolation can sharpen a retained corner between key frames. Project the free edge
            # directions onto the per-vertex key-frame turn bounds. Subtracting the cumulative lower bounds turns the
            # constraints into a monotone sequence, whose nearest fit is the pooled-adjacent-violators projection.
            # Edge lengths stay exactly as interpolated, and at a key frame the projection is the identity.
            angle = np.unwrap(np.arctan2(E[:, 1], E[:, 0])) * self.convex_sign
            lower = np.deg2rad(self.kf_concave[self._chainIds[1:-1]])
            base = np.r_[0.0, np.cumsum(lower)]
            x = angle - base
            if np.any(np.diff(x) < -1e-12):
                blocks = []
                for i, value in enumerate(x):
                    blocks.append([i, i + 1, float(value), 1])
                    while len(blocks) > 1 and blocks[-2][2] / blocks[-2][3] > blocks[-1][2] / blocks[-1][3]:
                        right = blocks.pop()
                        left = blocks[-1]
                        left[1], left[2], left[3] = right[1], left[2] + right[2], left[3] + right[3]
                projected = np.empty_like(x)
                for start, stop, total, count in blocks:
                    projected[start:stop] = total / count
                delta = (projected + base - angle) * self.convex_sign
                co, si = np.cos(delta), np.sin(delta)
                E = np.stack([co * E[:, 0] - si * E[:, 1], si * E[:, 0] + co * E[:, 1]], axis=1)
        A0, B0 = X[self.NROW - 1], X[self.NV - self.NROW]
        le = np.linalg.norm(self._chainE['N'], axis=1)      # standard-state arclength (the fade region is fixed on the shape)
        u = np.cumsum(le) - 0.5 * le
        # closing: the gap to row K side B spread along the chain by standard-state arclength (a uniform shear of the chain)
        P = A0 + np.cumsum(E, axis=0)
        gap = B0 - P[-1]
        self._chainGap = gap
        if not hasattr(self, '_chainW0'):
            # spread weights: standard edge length, faded out (smoothstep over spec.corner_guard of standard arclength) toward
            # the kept corner vertices (spec.corners), so the corners keep their key-frame turning exactly
            wgt = le.copy()
            guard = [] if self.spec.corners is None else list(self.spec.corners)
            if self.spec.guard_turn is not None:
                # also every chain vertex whose key-frame turning is below guard_turn (deg: concave or nearly straight): its two
                # edges keep their direction, so the spread only turns vertices with a convex margin
                tN = CL.turning(self.K['N']) * self.convex_sign
                guard += [int(v) for v in self._chainIds[1:-1] if tN[v] < self.spec.guard_turn]
            if len(guard):
                pos = np.r_[0.0, np.cumsum(le)]              # arclength of the chain vertices
                cpos = pos[[int(np.where(self._chainIds == c)[0][0]) for c in sorted(set(guard))]]
                # distance from the nearer end of each edge (0 on the two edges of a corner: they keep their direction)
                d = np.minimum(np.min(np.abs(pos[:-1, None] - cpos[None, :]), axis=1), np.min(np.abs(pos[1:, None] - cpos[None, :]), axis=1))
                wgt = wgt * smoothstep(d / self.spec.corner_guard)
            self._chainW0 = wgt
        # ... times the edge's remaining progress 1 - q_e: the gap (which closes as the last, farthest edges finish) is carried by
        # the edges still inflating, so a nearly finished edge never gives back length it got from the gap (only stretch in time)
        wgt = self._chainW0 * (np.maximum(1.0 - qe, 1e-9) if self.spec.spread_remaining else 1.0)
        W = np.cumsum(wgt) / np.sum(wgt)
        P = P + W[:, None] * gap[None, :]
        return P[:-1]

    def pfree_of(self, p, info):
        pf = None if info is None else info.get('pfree')
        return np.full(len(self.free), float(p[-1])) if pf is None else np.asarray(pf, float)

    def free_positions(self, X, pf):
        """free vertices (module header): the shape's own three-state interpolation in the last row's current frame"""
        o, u, v = row_frame(X, self.NV, self.NROW)
        q = np.asarray(pf, float)[:, None]
        L = interp3(np.broadcast_to(q, self.Lfree['D'].shape), np.full(self.Lfree['D'].shape, 0.5),
                    self.Lfree['D'], self.Lfree['N'], self.Lfree['M'])
        return o + L[:, :1] * u + L[:, 1:] * v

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
        k = np.arange(self.NROW)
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
        xi_end = (float(self.xi[self.k_waist_park + 1]) if self.k_waist_park + 1 < self.NROW
                  else float(self.xi[-1] + self.xi[-1] - self.xi[-2]))
        self.z_park = self._fix(lambda z: xi_end + (x_req - 0.5) * self.ell(z, tc), self.z_B)

    def control(self, mode, s, fault=None, ell_override=None):
        """timeline state with the red-control faults of run_v32 --fault applied (module header of red_controls_v32)"""
        self.fault = fault
        if fault == 'nonmonotone' and 0.3 < s < 0.7:
            s = s - 0.2 * np.sin(np.pi * (s - 0.3) / 0.4)
        p, info = self._control(mode, s, fault, ell_override)
        if self.spec.round_end and len(self.free):
            # When the waist consumes the last body row, that row is the base of a partly inflated head.  Its free
            # contour must reach at least the same key-frame progress; otherwise the old skinny head is sheared to the
            # tube-width row by the free-chain closing gap and folds back over itself.
            info['pfree'] = np.maximum(np.asarray(info['pfree'], float), float(p[-1]))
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
                           kWaist=kt, sigma=sg, waistChange=wchg, pfree=np.full(len(self.free), float(p[-1])))
        if s <= S_C1:
            q = Q_C0 * s / S_C1
            p = self.micro(q)
            return p, dict(qb=q, zf=self.z_c0, ell=self.ell(self.z_c0, 'cap'), side='knot', F=np.zeros(self.NROW), pU=p.copy(), pB=p.copy(),
                           pax=np.zeros(self.NROW), active=False, stage='micro', kWaist=ROW_TUBE_TOP, sigma=0.0,
                           pfree=np.full(len(self.free), float(p[-1])))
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
                gam = self.spec.cii_gamma * (4.0 if fault == 'steep_cii' else 1.0)
                qk = Q_C1 + (1.0 - Q_C1) * (1.0 - (1.0 - r) ** (1.0 + gam * (1.0 - self.eta)))
                qfree = Q_C1 + (1.0 - Q_C1) * (1.0 - (1.0 - r) ** (1.0 + gam * (1.0 - self.eta_free)))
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
        pmic = self.micro(Q_C0)
        pU = np.maximum(pmic, ph)
        # free vertices (pi = 1/2, phi(q) = q): the uniform body state or their own c-ii q, never below the last row's micro value
        pfree = np.maximum(float(pmic[-1]), np.full(len(self.free), qb) if qk is None else qfree)
        wU = self.lateral(pU)[0]
        if fault == 'no_waist':
            # red control: the v3.1 bulged side (band and knot side at max, the body at its own state): the band flare at max
            wb = np.where(np.arange(self.NROW) <= ROW_BAND_TOP, self.w['M'], wU)
            sg, kt = 0.0, ROW_BAND_TOP
        else:
            wb, sg, kt = self.c_target(wU)
            if fault == 'sharp_waist':
                wb, sg, kt = self._c_target_sigma(wU, 0.0)
        tauB = getattr(self, '_tau', np.zeros(self.NROW)).copy() if fault != 'no_waist' else np.zeros(self.NROW)
        pB = np.maximum(np.minimum(self.p_of_w(wb), 1.0), pU)
        p = self.blend(pU, pB, F)
        if fault == 'no_fade' and stage == 'parked':
            # red control: the parked front's rows are frozen at their park-time progress while the body grows (the
            # junction cannot open into the shoulder)
            if getattr(self, '_p_park', None) is None:
                self._p_park = p.copy()
            p = np.where((F > 0.02) & (np.arange(self.NROW) > ROW_TUBE_TOP), np.minimum(p, self._p_park), p)
        elif stage != 'parked':
            self._p_park = None
        pax = Fa
        active = stage == 'front'
        return p, dict(qb=qb, zf=zf, ell=ell, side='knot', F=F, pU=pU, pB=pB, pax=pax, x=self._x.copy(), active=active, stage=stage,
                       kWaist=kt, sigma=sg, wU=wU, qk=qk, pfree=pfree, tau=F * tauB)

    def phi_rows(self, q):
        q = np.asarray(q, float)
        return np.where(q <= 0.5, 2 * q * self.pi, self.pi + (1 - self.pi) * (2 * q - 1))

    def _c_target_sigma(self, wU, sigma):
        wM = self.w['M']
        wb = np.array(wU, float).copy()
        wb[:ROW_TUBE_TOP + 1] = wM[:ROW_TUBE_TOP + 1]
        w = wb.copy()
        kt = ROW_TUBE_TOP
        for k in range(ROW_TUBE_TOP + 1, self.NROW):
            if wb[k] >= self.W_T + sigma:
                break
            w[k] = float(self.cmax(wb[k], self.W_T, sigma))
            kt = k
        self._tau = np.where((np.arange(self.NROW) > ROW_TUBE_TOP) & (np.arange(self.NROW) <= kt), 1.0, 0.0)
        return np.clip(w, wU, wM), sigma, kt

    # ------------------------------------------------------------------------------------------------ readings
    def sides(self, B):
        """per side (A, B): rows' outward lateral coordinate and height (relative to the lip midpoint)"""
        k = np.arange(self.NROW)
        A = B[k]
        Bb = B[self.NV - 1 - k]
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
            keq = int(np.argmax(x[:self.spec.eq_rows]))
            cl = [j for j in range(4, self.k_e + 2) if not ex[j]]
            if len(cl) > 1:
                ph = phi[cl]
                rise = float(np.max(ph - np.minimum.accumulate(ph)))
                out['closing'] = max(out['closing'], rise)
            segs = [(self.k_e, keq)] if self.spec.rev_split is None or keq <= self.spec.rev_split else \
                [(self.k_e, self.spec.rev_split), (self.spec.rev_split, keq)]
            for s0, s1 in segs:
                bd = [j for j in range(s0, s1) if not ex[j]]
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
        wB = interp3(np.broadcast_to(info['pB'], (self.NROW,)), self.pi, *[self.w[k] for k in K])
        wU = interp3(np.broadcast_to(info['pU'], (self.NROW,)), self.pi, *[self.w[k] for k in K])
        zf = info['zf']
        if not (self.xi[0] <= zf <= self.xi[-1]):
            return None
        wBc, wUc = float(np.interp(zf, self.xi, wB)), float(np.interp(zf, self.xi, wU))
        if wBc / max(wUc, 1e-9) < 1.3:
            return None
        (xa, ya), (xb, yb) = self.sides(B)
        y = 0.5 * (ya + yb)
        order = np.arange(self.NROW) if info['side'] == 'body' else np.arange(self.NROW)[::-1]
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
        revAll = self.reversal(B, np.zeros(self.NROW, bool))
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
        r['curvZone'] = [(float(ratio[idx].min()), int(idx[np.argmin(ratio[idx])])) if len(idx) else (9.0, -1) for idx in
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
        if self.spec.convex_mode == 'no_new_concave':
            tr = tr - self.kf_concave          # inward turning beyond the key frames' own concavity (0 where convex)
        rows = np.arange(kw + 1, self.NROW)
        idx = np.r_[rows, self.free, self.NV - 1 - rows].astype(int)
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
        k = np.arange(k0, self.nofront_top + 1)
        f = (w[k] - self.w['D'][k]) / (self.w['M'][k] - self.w['D'][k])
        D = 2 * float(w[ROW_TUBE_TOP + 1:].max())
        g = np.abs(np.diff(f)) / np.maximum(np.abs(np.diff(h[k])), 1e-9) * D
        out = (dict(frontG=float(g.max()), frontGAt=int(k[int(np.argmax(g))]), frontDf=float(f.max() - f.min()))
               if len(g) else dict(frontG=0.0, frontGAt=-1, frontDf=0.0))
        if len(self.free) and self.nofront_top >= self.NROW - 1:
            # free vertices: the silhouette progress of each vertex (distance moved from its deflated position in the last row's
            # frame over the deflated -> max distance), along the outline from row NROW-1 side A over the top to side B
            o, u, v = row_frame(B, self.NV, self.NROW)
            R_ = B - o
            Lc = np.stack([R_ @ u, R_ @ v], 1)
            ids = np.r_[self.NROW - 1, self.free, self.NV - self.NROW]
            hD_, hM_ = (float(np.hypot(self.w[s_][-1], self.e[s_][-1])) for s_ in ('D', 'M'))
            LD = np.vstack([[hD_, 0.0], self.Lfree['D'], [-hD_, 0.0]])
            LM = np.vstack([[hM_, 0.0], self.Lfree['M'], [-hM_, 0.0]])
            if self.spec.free_law == 'edge':
                # 'edge' law: a vertex's place is integrated along the chain, so its local inflation state is the stretch of its
                # edges: f per chain edge = (|e| - |e_D|) / (|e_M| - |e_D|), its gradient between consecutive edge midpoints
                eL = np.linalg.norm(np.diff(B[ids], axis=0), axis=1)
                eD_ = np.linalg.norm(np.diff(self.K['D'][ids], axis=0), axis=1)
                eM_ = np.linalg.norm(np.diff(self.K['M'][ids], axis=0), axis=1)
                ff = (eL - eD_) / np.maximum(eM_ - eD_, 1e-12)
                ds = 0.5 * (eL[1:] + eL[:-1])
                gf = np.abs(np.diff(ff)) / np.maximum(ds, 1e-9) * D
            else:
                ff = np.linalg.norm(Lc[ids] - LD, axis=1) / np.maximum(np.linalg.norm(LM - LD, axis=1), 1e-9)
                ds = np.linalg.norm(np.diff(B[ids], axis=0), axis=1)
                gf = np.abs(np.diff(ff)) / np.maximum(ds, 1e-9) * D
            jf = int(np.argmax(gf))
            if gf[jf] > out['frontG']:
                out.update(frontG=float(gf[jf]), frontGAt=int(ids[jf]))
            if len(f) == 0:
                out['frontDf'] = float(ff.max() - ff.min())
        return out

    def body_readings(self, B):
        """body (rows above the band top) area of the outline polygon 48..117, its largest half-width, and the half-widths"""
        P = B[ROW_BAND_TOP:self.NV - ROW_BAND_TOP]
        x, y = P[:, 0], P[:, 1]
        area = 0.5 * abs(float(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1))))
        (xa, _), (xb, _) = self.sides(B)
        w = 0.5 * (xa + xb)
        return dict(bodyArea=area, bodyWMax=float(w[ROW_BAND_TOP + 1:].max()), bodyWMaxRow=int(ROW_BAND_TOP + 1 + np.argmax(w[ROW_BAND_TOP + 1:])))
