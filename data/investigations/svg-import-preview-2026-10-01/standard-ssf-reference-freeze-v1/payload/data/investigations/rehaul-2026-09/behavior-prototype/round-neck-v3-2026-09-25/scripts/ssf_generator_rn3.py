"""Round-neck v3 copy (RN3-2026-09-25, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/) of
round-neck-v2-2026-09-25/scripts/ssf_generator_rn2.py at main f1252e9. Changes (Q74), all in frame 'cylneck' and selected
by keys that default to the v3 rules (V3_DEFAULTS; V2_RULES restores the v2 frame, red controls only):
  * knot-scale block (sigma_n / S_B similarity) = the rows u >= u_c with u_c at |w| = beta_u a_c, beta_u 0.89 (v2 0.95): the
    top of the synthesized 35 deg closing (the knot, the lip flare, the waist and the closing), not the taper (key knot_block
    'taper' is the level rule of v2, kept);
  * deflated_lateral 'closing_blend' (v2 'smoothstep'): the deflated lateral scale is sigma_lat on every row below u_c (taper,
    tube: the deflated neck is the normal taper and tube x sigma_lat, uniform tube width W_D = sigma_lat a_c, narrowing
    slightly into the taper) and blends sigma_lat -> sigma_n by a smoothstep over the synthesized closing u_c .. u_k (key
    blend_top 'knot'; 'root' blends only to the root pair level and shears the lip-flare triangle below 0.98): the deflated
    neck never widens towards the knot (v2: sigma_n on the taper rows blending to sigma_lat over the ramp, 12 % wider at
    the knot end, Q74 item 5);
  * ramp_law 'angle' (v2 'v2'; 'shoulder' is an intermediate family, kept): the max closing from u_c (eta = 0) to the ramp
    top (eta = 1) has the slope angle phi(eta) = phi_0 + (phi_pk - phi_0) S(eta/eta_pk) below the peak and
    phi_pk (1 - S((eta - eta_pk)/(1 - eta_pk))) above (ramp_phi0 35 deg = the synthesized closing's direction, ramp_eta_pk
    0.4, phi_pk solved so that H int tan(phi) = X_c - X_r, X_r = S_B w_N(u_c), X_c = LREF sigma_lat a_c, H = c_H a_c,
    c_H 4): a short concave foot and a convex rounded shoulder into the tube (Q74 item 2: a rounded end as at the blow end
    of a long balloon, not an early funnel); the max half-width of a row is X(eta), its lateral scale X / w_N(u) (w_N the
    normal half-width at the level, mean of the sides); the row axial stretch a(eta) = S_B R + A (1 - R),
    R = S((eta_R - eta)/eta_R), A the smooth minimum (power ramp_p) of LREF sigma_ax cos(phi) (every boundary edge
    <= lambda_ref) and K H / |phi'(eta)| with K = ramp_turn deg per normal mm (11: with the 0.9 mm vertex spacing every max
    vertex stays below the 12 deg kink gate); q(eta) = H int_0^eta de / a, L_k = q(1).
  The band rule 'arc', the body rows, the Q67 term, the row weights and the 0.995 fraction are those of v2.

Round-neck v2 copy (RN2-2026-09-25, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/) of
round-neck-2026-09-25/scripts/ssf_generator_rn.py at main fd158f2. Only change: the neck frame frame='cylneck' (new
default, Q72), class CylNeckMap; frames 'fullneck', 'neck' and 'rootwidth' are kept unchanged.

frame='cylneck' (Q72: the neck skin rest is the deflated key frame and is almost the normal neck; max per Q67, the whole
neck at the same lambda_ref as the body; the neck is a flare, a near cylinder and a rounded closing to the knot):
  * frame (normal key frame, O lip midpoint, u along the nozzle axis towards the knot, w lateral): u_r, h_k, u_k as
    before; cylinder: walking each side arc from the root pair away from the nozzle, the first vertex whose |w| is at
    least beta_c (1.3) x the smallest |w| walked so far (past the waist) and whose outgoing edge makes less than theta_c
    (3 deg) with the axis; a_c = mean |w| of the two stop vertices (the cylinder half-width); u_c (closing top, ramp
    bottom) = mean over the two sides of the level where |w| first reaches beta_u a_c (0.95) past the waist (on the
    steep upper taper, linear on the crossing edge); band end u_B = mean over the sides of the level where |w| first
    reaches beta_B a1, a1 = beta_J a_c (keys beta_Jc 1.02, beta_Bc 6.5), on the 40 deg body tail; L_b = c_b a1 (4.5) and
    u_J = u_B + L_b (well conditioned levels only: the flare start itself is nearly vertical, a width threshold there
    moves by millimetres with the vertex placement); neck set = the six nozzle vertices and the walked vertices with
    u >= u_J; generation fails with neck_order when u_J >= u_c - L_k and neck_flanked when a vertex outside the neck set
    with |w| > 2 max|w|(neck set) lies above u_J.
  * the map is F(u, w) = O + h(u) a + s(u) w p (the lateral scale depends on u only; round has no flanking material);
    deflated key frame (h' and s):
      u >= u_c (knot block and the closing below the cylinder)   sigma_n, sigma_n (0.98 similarity)
      ramp [u_c - L_k, u_c], xi = (u_c - u)/L_k                  sigma_ax, sigma_n + (sigma_lat - sigma_n) S(xi)
      neck [u_J, u_c - L_k]                                      sigma_ax, sigma_lat
      band [u_J - L_b, u_J], xi = (u - u_J + L_b)/L_b           sigma_b + (sigma_ax - sigma_b) T_a(xi), sigma_b (sigma_lat/sigma_b)^T_l(xi)
      body u <= u_J - L_b                                        sigma_b, sigma_b
    with sigma_ax = sigma_n = 0.98 (deflated and normal neck of the same length), sigma_lat = 1/1.15 (normal width = deflated
    + 15 %), T_a = S((xi - 1 + r_a)/r_a) (r_a 0.15), T_l = S(xi)^p_l (p_l 2);
    max key frame F_M: LREF x the deflated h' and s above the ramp (so there max = LREF x deflated, the neck and band at
    the same lambda_ref as the body), S_B on u >= u_c (the knot block and the closing, 1.33 x normal, stays small), and
    the rounded closing on the ramp: with eta in [0, 1] (0 at u_c) the max half-width is a_c b(eta),
    b = S_B + (LREF sigma_lat - S_B) F(eta), F = 6 eta^2 - 8 eta^3 + 3 eta^4 (F' = 12 eta (1 - eta)^2: a short concave
    foot, the steepest slope at eta = 1/3 and a long convex rounding with zero curvature at the top), the max height above
    u_c is H_c eta (H_c = c_H a_c, c_H 5), and the axial stretch a(eta) = S_B R + LREF sigma_ax cos(phi) (1 - R),
    tan(phi) = (LREF sigma_lat - S_B) F'(eta)/c_H the slope of the max closing, R = S((eta_R - eta)/eta_R) (eta_R 0.5); the normal distance from u_c is q(eta) = H_c int_0^eta de/a,
    L_k = q(1); so every boundary edge of the ramp stays at or below lambda_ref (a / cos(phi) <= LREF sigma_ax) and the
    closing is a smooth convex rounding into a cone and a concave foot on the knot block (no corner at the ramp top).
  * the Q67 term (Delta = F_M - A_body, 0 on the body rows u <= u_J - L_b), the source flow, the rest lengths (deflated
    key frame, knot-block edges kept) and the 0.995 fraction are unchanged.
  Red-control fault (params, never in DEFAULTS): fault_ramp='smoothstep_hk' (the max ramp of frame 'fullneck': a and b
  smoothsteps over L_k = h_k).
Header of the RN-2026-09-25 copy:
Round-neck batch copy (RN-2026-09-25, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/) of
candidate-tri-state-reference-ssf-2026-09-23/scripts/ssf_generator.py at main 84be7d4. Only change: the neck frame
frame='fullneck' (new default, Q69): the neck region is the whole segment from the body shoulder down to the knot tie,
one deflated scale sigma_neck along it (Q57 reading), the short closing ramp L_k at the knot, and the shoulder band on
the fillet between neck and body:
  * junction u_J: walk each side arc from the root pair away from the nozzle; vertices inside the closing ramp
    (u >= u_r - L_k) always belong to the neck; above it the walk stops at the first vertex whose outgoing edge makes an
    angle >= theta_J (default 25 deg) with the nozzle axis (the outline leaves the neck tube and turns into the fillet);
    u_J = the larger u of the two stop vertices (as in frame='neck'), the walked vertices plus the six nozzle points are
    the neck set, a1 = largest |w| of the neck set, a2 = 2 a1 (unchanged);
  * band L_b: continue each walk from its stop vertex until the outline half-width reaches beta_B a1 (default 4, level
    interpolated on the crossing edge); L_b = u_J - the lower of the two levels, clipped to [Lb_min_factor, Lb_max_factor]
    x a1 (0.5 and 6): the band covers exactly the widening from the neck to the body, not the body above it (the
    frame='neck' band 3 a1 reached into the teardrop tail of the SSF-Q67 round);
  * lateral law (the axial h(u), t(u) and the ramp sigma_z(u) are unchanged): G(u, w) = sgn(w) [(1 - tau) sigma_b |w|
    + tau g(|w|)], tau(u) = S((u - u_J + 2 L_b)/L_b) (1 on the neck and band rows), g(r) = s(r) r with
    ln s = ln sigma_z + (ln sigma_b - ln sigma_z) S(ln(max(r, a1)/a1) / ln beta_B). On the band outline (a1 <= |w| <=
    beta_B a1) G is then an increasing function of |w| alone (ln beta_B = 1.39 > 1.5 ln(sigma_neck lambda_std) = 1.10),
    so the widening from neck to body stays monotone and smooth at max whatever the fillet slope; the additive window of
    frame='neck' (slope sz on [0, a1] blending to sigma_b on [a1, 2 a1], rows blended by t(u)) turns a moderate fillet
    slope into a plateau or a notch at max (the bulge of the SSF-Q67 round). Body rows below u_J - 2 L_b are the exact
    sigma_b similarity; rows between u_J - 2 L_b and u_J - L_b are too wherever the outline is wider than beta_B a1.
  * ramp L_k = Lk_factor x h_k (default 1.0), the flank rule, the Q67 neck term (Delta = F_M - A_body, 0 on the body
    rows u <= u_J - L_b), the rest lengths and the max source flow are unchanged.
frame='neck' and frame='rootwidth' are kept as they were (frame='neck' with the SSF-Q67 defaults reproduces the SSF-Q67
assets to 6e-16 m; checked in this batch).

SSF tri-state reference generator (design doc docs/handoff/v2-tri-state-reference-ssf-design-2026-09-23.md, section 3,
with the second-round decisions 3 to 5 of section 0).

max endpoint: v_b = 0.5 (x - c) + hole field, with the knot block blended towards a similarity about k (decision 1).
  hole_flow='neumann' (default, decision 3): exterior Neumann flow of hole_bem.py, every hole contracts as a similar copy
      of itself about its own centroid and translates with the body; material div v = 1.
  hole_flow='uniform' (round 1, kept only as the comparison and red-control entry of the scripts): uniform sink of
      density -(1+kappa_j) on the current hole polygon.
  Per-hole max hole ratio rho_H_eff = max(rho_H, rho_tube(f)) (decision 4), f = hole area / outer-loop area at normal,
  rho_tube = (((1+t) - rho_A (1-t)) / (2t))^2 clipped at 0, t = sqrt(f): the equal-area annulus whose centre-line
  circumference is kept while all the net-area growth goes into the ring thickness (the design formula a'/a is the
  hole-radius ratio). tube=False (red control only) uses rho_H for every hole.
deflated endpoint: lower-triangular map in the neck frame (section 3.3), frame='neck' (default, decision 5):
  knot block (knot and lip points) sigma_n = 0.98, inflatable neck body sigma_neck = lambda_std^(-1/2), body sigma_b;
  junction, band length and lateral window from the synthesized neck itself (see NeckFrameMap).
  frame='rootwidth' (round 1, red control only): sigma_n on the whole neck set, junction at beta_J x root half-width,
  L_b = Lb_factor x root width.
Everything except keyframes.deflated / keyframes.max / areaTables is copied from the normal compile (section 3.4).

SSF-Q67 batch (2026-09-25; Q57 ruling, Q67, Q68; SSF design addendum "按Q67的max颈部项"):
  * lambda_fraction (default LAMBDA_FRACTION = 0.995, Q68): rho_A = (lambda_fraction lambda_max / lambda_std)^2, the
    reference stretch LREF = lambda_fraction lambda_max, S_B = sqrt(rho_A) = LREF / lambda_std;
  * neck_max (default True, Q67): max = M_SSF + Delta, Delta = F_M(x) - A_body(x) with
    F_M = NeckFrameMap(sigma_b -> S_B, sigma_neck -> LREF sigma_neck, sigma_n -> S_B) in the same neck frame and A_body
    the similarity F_M applies to the body rows (u <= u_J - L_b), where Delta is set to exactly 0; the asset gets the new
    field maxNeckDisplacement (Delta per boundary vertex, {x, y}), so that M_SSF = max - maxNeckDisplacement;
  * rest_edges (default 'deflated'): unstretchedEdgeLength[i] = |D[next(i)] - D[i]| (the deflated key frame is the skin
    rest, Q57 ruling), except the knot-block edges (both end points nozzle vertices), which keep the compiled value;
    'normal' keeps the compiled field (decision 274 round 2).
  lambda_fraction=0.985, neck_max=False, rest_edges='normal' reproduce the decision-274 round-2 generator exactly.
  Red-control faults of the SSF-Q67 batch (params, never in DEFAULTS, read with .get): fault_neck_sigma_max (the F_M
  neck scale instead of LREF sigma_neck; R-LF13b 0.8 LREF sigma_neck, R-LF13c 1.2 S_B), fault_knot_sigma_max (the F_M
  knot scale instead of S_B; R-LF13d LREF sigma_n), fault_neck_ramp_Lk (Lk_factor of F_M only, the sidecar keeps the
  declared Lk_factor; R-LF13e 0.05), fault_area_rescale (R-LF14d: the Q67 max scaled about the body centroid to the
  whole net-area ratio rho_A, maxNeckDisplacement unchanged).

Provenance: seg_logint / hole_velocity and the closed forms of h and g are carried over from the design-phase draft
design-phase/tri-state-A/srcflow.py (originally in the session temp dir). Changes versus that draft:
  * knot window blends to v_sim(x) = v_b(k) + 0.5 (x - k) instead of the rigid v_b(k) (section 0 decision 1);
  * the window coordinates u, w are measured in the frame that co-moves with that similarity (scaled by e^{-s/2}),
    so the material that starts in the chi=1 core stays in it for every s;
  * constants are parameters (for the sweep), no tau family, no advected-sample path.
No shape names, no per-shape constants.
"""
import copy
import json
import math

import numpy as np

from areatable_replica import build as build_area_tables
from hole_bem import HoleSystem

LSTD = 4.354285714285713          # LatexLaw.calibrated lambda_std (asset chambers[].lambdaStd)
LMAX = 5.805714285714285          # LatexLaw.calibrated lambda_max (asset lambdaMax)
LAMBDA_FRACTION = 0.995           # Q68: limit stretch fraction of every shape (decision 274 round 2: 0.985)
RHO_A = (LAMBDA_FRACTION * LMAX / LSTD) ** 2
SIGMA_B = 1.0 / LSTD
SIGMA_NECK = LSTD ** -0.5          # decision 5 / Q57: inflatable neck body in the deflated state

DEFAULTS = dict(rho_H=0.72, beta_J=1.3, Lb_factor=1.5, rk4_steps=240, chi_factor=1.5, sigma_n=0.98, sigma_neck=SIGMA_NECK,
                sink=True, hole_flow='neumann', tube=True, bem_sub=1, frame='fullneck', hole_slip='none', Lk_factor=1.0,
                flank_rule=True, knot_ramp='below_root', lambda_fraction=LAMBDA_FRACTION, neck_max=True, rest_edges='deflated',
                theta_J=25.0, beta_B=4.0, Lb_min_factor=0.5, Lb_max_factor=6.0)
# RN2-2026-09-25 frame 'cylneck' (Q72), the new default
# (keys beta_Jc and beta_Bc, so that beta_J and beta_B keep their meaning for the frames 'neck' and 'fullneck')
CYLNECK_KEYS = ('sigma_ax', 'sigma_lat', 'theta_c', 'beta_c', 'beta_u', 'beta_Jc', 'beta_Bc', 'c_b', 'r_a', 'p_l', 'c_H', 'eta_R',
                'band_rule', 'm_f', 'interior_rule')
# RN2 fix round (RN2-V1..V5): band_rule 'arc' (new default, see ARC_BAND_DOC) with the flare lateness m_f; the constants
# beta_Bc, c_b are those of the fixed outline (outlines_v2.DESIGN); band_rule 'law' with the previous constants
# (PREV_CYLNECK) reproduces the previous round's asset (red control RN2-R6 input)
CYLNECK_DEFAULTS = dict(frame='cylneck', sigma_ax=0.98, sigma_lat=1 / 1.15, theta_c=3.0, beta_c=1.3, beta_u=0.95, beta_Jc=1.02,
                        beta_Bc=6.5, c_b=7.25, r_a=0.15, p_l=2.0, c_H=6.0, eta_R=0.5, band_rule='arc', m_f=1.5,
                        interior_rule='rows')
PREV_CYLNECK = dict(beta_Bc=6.5, c_b=4.5, c_H=5.0, band_rule='law', interior_rule='mvc')
# RN3-2026-09-25 (Q74): v3 rules of frame 'cylneck' (see the header); V2_RULES reproduce the v2 frame (red controls)
V3_KEYS = ('ramp_eta_pk', 'ramp_phi0', 'blend_top', 'knot_block', 'deflated_lateral', 'ramp_law', 'ramp_alpha', 'ramp_beta', 'ramp_k0', 'ramp_turn', 'ramp_p')
V3_DEFAULTS = dict(knot_block='taper', beta_u=0.89, deflated_lateral='closing_blend', ramp_law='angle', c_H=4.0, ramp_alpha=1.5,
                   ramp_beta=1.5, ramp_k0=0.1, ramp_turn=11.0, ramp_p=6.0, blend_top='knot', ramp_eta_pk=0.4, ramp_phi0=35.0)
V2_RULES = dict(knot_block='taper', beta_u=0.95, deflated_lateral='smoothstep', ramp_law='v2', c_H=6.0, sigma_lat=1 / 1.15)
CYLNECK_DEFAULTS = dict(CYLNECK_DEFAULTS, **V3_DEFAULTS)
CYLNECK_KEYS = CYLNECK_KEYS + V3_KEYS
DEFAULTS = dict(DEFAULTS, **CYLNECK_DEFAULTS)
FULLNECK_FRAME = dict(frame='fullneck')
# the SSF-Q67 frame (frame='neck'), for the comparison runs of this batch
SSF_Q67_FRAME = dict(frame='neck')
FULLNECK_KEYS = ('theta_J', 'beta_B', 'Lb_min_factor', 'Lb_max_factor')
# round-1 deflated frame (red control): sigma_n on the whole neck set, junction at beta_J x root half-width, L_b = Lb x root width
ROUND1_FRAME = dict(frame='rootwidth', beta_J=1.5, Lb_factor=3.0)


def rho_tube(f, rho_A):
    """Decision 4: hole-area ratio of the equal-area annulus (radius ratio t = sqrt(f)) whose centre-line length is kept and
    whose ring thickness takes all of the net-area growth rho_A; 0 when the hole would close."""
    if f <= 0:
        return 0.0
    t = math.sqrt(f)
    r = ((1.0 + t) - rho_A * (1.0 - t)) / (2.0 * t)
    return max(r, 0.0) ** 2


class GenerationFailure(Exception):
    def __init__(self, code, detail):
        super().__init__(f"{code}: {detail}")
        self.code = code
        self.detail = detail


def S(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def cross2(u, v):
    return u[..., 0] * v[..., 1] - u[..., 1] * v[..., 0]


def sarea(Q):
    x, y = Q[:, 0], Q[:, 1]
    return 0.5 * np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y)


# ---------------------------------------------------------------- input
class NormalInput:
    """The balloonc normal compile: boundary, loops, interior triangles, mean-value weights, nozzle roles."""

    def __init__(self, path):
        self.path = path
        with open(path) as f:
            self.raw = json.load(f)
        d = self.raw
        self.nb = d['vertexCount']
        self.P = np.array([[p['x'], p['y']] for p in d['keyframes']['standard']], dtype=float)
        self.loops = d['loops']
        W = d['interior']['meanValueWeights']
        self.Wm = np.zeros((len(W), self.nb))
        for i, m in enumerate(W):
            self.Wm[i, m['indices']] = m['weights']
        self.tris = np.array(d['interior']['triangles'], dtype=int)
        noz = [t for t in d['throats'] if t['isNozzle']][0]
        self.root = (noz['vertexIDs'][0], noz['vertexIDs'][-1])
        self.lip = tuple(d['nozzle']['lips'])
        self.knot = tuple(d['nozzle']['knot'])
        self.nozzle_vertices = list(d['nozzle']['vertices'])
        ax = np.array([d['nozzle']['axis']['x'], d['nozzle']['axis']['y']], dtype=float)
        self.ax = ax / np.linalg.norm(ax)
        self.pp = np.array([-self.ax[1], self.ax[0]])
        self.outer = [L for L in self.loops if L['kind'] == 'outer'][0]
        self.holes = [(L['start'], L['count']) for L in self.loops if L['kind'] == 'hole']
        self.Xn = np.vstack([self.P, self.Wm @ self.P])
        lstd = {c['lambdaStd'] for c in d['chambers']}
        self.lambda_check = dict(lambdaMax=d.get('lambdaMax'), chamberLambdaStd=sorted(lstd),
                                 matchesGlobal=bool(abs(d.get('lambdaMax', 0) - LMAX) < 1e-12 and all(abs(v - LSTD) < 1e-12 for v in lstd)))

    def net_area(self, B):
        o = abs(sarea(B[self.outer['start']:self.outer['start'] + self.outer['count']]))
        h = sum(abs(sarea(B[s:s + c])) for s, c in self.holes)
        return o - h

    def hole_areas(self, B):
        return [abs(sarea(B[s:s + c])) for s, c in self.holes]


# ---------------------------------------------------------------- hole Newtonian field (from design-phase srcflow.py)
def seg_logint(X, A, B):
    """(N,E): int_0^L log|x - (A + t dhat)| dt, closed form z log r - z + |beta| atan(z/|beta|)."""
    d = B - A
    L = np.linalg.norm(d, axis=1)
    dh = d / L[:, None]
    R = X[:, None, :] - A[None, :, :]
    al = np.einsum('nek,ek->ne', R, dh)
    be = np.abs(cross2(dh[None, :, :], R))

    def F(t):
        z = t - al
        r2 = z * z + be * be
        with np.errstate(divide='ignore', invalid='ignore'):
            lg = np.where(r2 > 0, 0.5 * np.log(np.where(r2 > 0, r2, 1.0)), 0.0)
            at = np.where(be > 0, be * np.arctan2(z, np.where(be > 0, be, 1.0)), 0.0)
        return z * lg - z + at

    return F(L[None, :]) - F(np.zeros_like(L)[None, :])


def hole_velocity(X, H, f):
    """grad of (f/2pi) int_H log|x-y| dy = -(f/2pi) sum_e n_e int_e log|x-y| ds (divergence f inside H, 0 outside)."""
    A = H
    B = np.roll(H, -1, axis=0)
    d = B - A
    sgn = np.sign(sarea(H))
    n = np.stack([d[:, 1], -d[:, 0]], 1) * sgn
    n = n / np.linalg.norm(n, axis=1)[:, None]
    I = seg_logint(X, A, B)
    return -(f / (2 * np.pi)) * (I @ n)


# ---------------------------------------------------------------- max endpoint
class SourceFlow:
    def __init__(self, nm, kappa, chi_factor, sink=True, hole_flow='neumann', bem_sub=1, hole_slip='flow'):
        self.nm = nm
        self.hole_slip = hole_slip
        self.kappa = list(kappa)          # one per hole
        self.sink = sink
        self.hole_flow = hole_flow
        self.bem_sub = bem_sub
        hole_ids = set()
        for st, cn in nm.holes:
            hole_ids.update(range(st, st + cn))
        self.nonhole = np.array([i for i in range(nm.nb) if i not in hole_ids], dtype=int)
        T = nm.tris
        X = nm.Xn
        a, b, c = X[T[:, 0]], X[T[:, 1]], X[T[:, 2]]
        ar = 0.5 * cross2(b - a, c - a)
        self.c = ((a + b + c) / 3 * ar[:, None]).sum(0) / ar.sum()
        self.kl = list(nm.knot) + list(nm.lip)
        P = nm.P
        k0 = P[self.kl].mean(0)
        self.k0 = k0
        self.u_k = float(np.min((P[self.kl] - k0) @ nm.ax))
        self.u_r = float(np.max((P[list(nm.root)] - k0) @ nm.ax))
        self.h_k = float(np.max(np.abs((P[self.kl] - k0) @ nm.pp)))
        self.chi_factor = chi_factor
        if not self.u_k > self.u_r:
            raise GenerationFailure('knot_order', dict(u_k_mm=self.u_k * 1e3, u_r_mm=self.u_r * 1e3))

    def v_body(self, X, Pb):
        """Field at the non-hole points X (uniform sink, or no hole field). The Neumann flow is handled in field()."""
        v = 0.5 * (X - self.c)
        if self.sink and self.hole_flow == 'uniform':
            for (st, cn), kap in zip(self.nm.holes, self.kappa):
                v = v + hole_velocity(X, Pb[st:st + cn], -(1.0 + kap))
        return v

    def field(self, Pb, X):
        """Body field for the boundary Pb (hole vertices included) and extra points X (not on a hole boundary).
        Returns (V_boundary, V_X)."""
        if self.sink and self.hole_flow == 'neumann' and self.nm.holes:
            hs = HoleSystem([Pb[st:st + cn] for st, cn in self.nm.holes], self.kappa, self.c, sub=self.bem_sub)
            Vb = np.empty_like(Pb)
            Vb[self.nonhole] = hs.velocity_offboundary(Pb[self.nonhole])
            for j, (st, cn) in enumerate(self.nm.holes):
                Vb[st:st + cn] = hs.hole_vertex_velocity(j)[0] if self.hole_slip == 'flow' else hs.v_sim(j, Pb[st:st + cn])
            return Vb, hs.velocity_offboundary(X)
        if self.sink and self.hole_flow == 'uniform' or not self.sink or not self.nm.holes:
            V = self.v_body(np.vstack([Pb, X]), Pb)
            return V[:len(Pb)], V[len(Pb):]
        raise ValueError(self.hole_flow)

    def chi(self, rel, s):
        e = math.exp(-0.5 * s)
        u = (rel @ self.nm.ax) * e
        w = np.abs(rel @ self.nm.pp) * e
        a = self.chi_factor * self.h_k
        return S((u - self.u_r) / (self.u_k - self.u_r)) * (1.0 - S((w - a) / a))

    def velocity(self, s, Pb, k, Q=None):
        """Velocity of boundary Pb, knot centre k and optional passive points Q (same field)."""
        parts = [Pb, k[None, :]] + ([Q] if Q is not None else [])
        X = np.vstack(parts)
        Vb, Vx = self.field(Pb, X[len(Pb):])
        V = np.vstack([Vb, Vx])
        vk = V[len(Pb)].copy()
        rel = X - k
        ch = self.chi(rel, s)
        vsim = vk + 0.5 * rel
        V = V + ch[:, None] * (vsim - V)
        V[len(Pb)] = vk
        nb = len(Pb)
        return V[:nb], vk, (V[nb + 1:] if Q is not None else None)

    def integrate(self, s_m, steps, Q=None):
        Pb = self.nm.P.copy()
        k = self.k0.copy()
        h = s_m / steps
        for i in range(steps):
            s = i * h
            a1, b1, c1 = self.velocity(s, Pb, k, Q)
            a2, b2, c2 = self.velocity(s + 0.5 * h, Pb + 0.5 * h * a1, k + 0.5 * h * b1, None if Q is None else Q + 0.5 * h * c1)
            a3, b3, c3 = self.velocity(s + 0.5 * h, Pb + 0.5 * h * a2, k + 0.5 * h * b2, None if Q is None else Q + 0.5 * h * c2)
            a4, b4, c4 = self.velocity(s + h, Pb + h * a3, k + h * b3, None if Q is None else Q + h * c3)
            Pb = Pb + h / 6 * (a1 + 2 * a2 + 2 * a3 + a4)
            k = k + h / 6 * (b1 + 2 * b2 + 2 * b3 + b4)
            if Q is not None:
                Q = Q + h / 6 * (c1 + 2 * c2 + 2 * c3 + c4)
        return Pb, k, Q


# ---------------------------------------------------------------- deflated endpoint
class NeckFrameMap:
    """Lower-triangular deflated map F(u, w) = O + h(u) a + G(u, w) p in the neck frame (O lip midpoint, a nozzle axis).

    frame='neck' (decision 5):
      * knot block: the knot and lip points; h_k = their largest |w| (the lip half-width of the synthesized neck),
        u_k = their smallest u, u_r = the larger u of the root pair (the lower edge of the nozzle region);
      * junction: walk from each root point away from the nozzle until |w| >= beta_J h_k (the body leaves the synthesized
        neck); u_J = the larger u of the two first body vertices, the walked vertices plus the six nozzle points are the
        neck set; a1 = largest |w| of the neck set (the synthesized neck root half-width), a2 = 2 a1;
      * flank rule: if a boundary vertex outside the neck set with |w| > a2 lies above that junction (body material
        beside the neck at the neck level, e.g. the second note head of notes), u_J is raised to the highest such u,
        so that the neck-body axial scale never applies to flanking body material (the triangular map's axial scale
        is the same for every w); generation fails with 'neck_flanked' when no neck body is left (u_J >= u_r - L_k);
      * band L_b = Lb_factor x 2 a1 (a multiple of the synthesized neck width, not of the nozzle root pair);
      * axial scale sigma_z(u) = sigma_neck + (sigma_n - sigma_neck) S((u - u_r + L_k)/L_k), L_k = Lk_factor x h_k:
        sigma_n on the whole nozzle region (u >= u_r, the knot and lip points and the root pair of the asset), ramping
        down to sigma_neck over L_k below the root pair. (Ramping between the root pair and the knot points instead
        folds the lip flare: in balloonc assets the root pair sits on the flare just below the knot points and often
        laterally outside the lip points, so a root pair at sigma_neck under a lip at sigma_n inverts the boundary
        triangle root-lip-waist; round-2 finding on syn-disc, triangle [92, 93, 95].)
      * t(u) = S((u - u_J + L_b)/L_b); h' = sigma_b + (sigma_z - sigma_b) t, h(0) = 0 (piecewise polynomial,
        integrated exactly by Gauss-Legendre between its breakpoints);
      * G = sgn(w) [(1 - t) sigma_b |w| + t g_u(|w|)], g_u' = sigma_z(u) + (sigma_b - sigma_z(u)) S((r - a1)/(a2 - a1)).
      Requires u_J < u_r < u_k.
      Bijectivity: h' >= min(sigma_b, sigma_neck, sigma_n) > 0, dG/dw >= the same bound > 0 for every u, G(u, .) odd
      and asymptotically sigma_b |w|: h and every G(u, .) are increasing bijections of R, so F is a global C1
      diffeomorphism; (1 - t) id + t F keeps the same triangular form (design 4.3), so the D->N chord is too.
      Exact similarities: u >= u_r, |w| <= a1 (nozzle region, contains the knot block) sigma_n; u_J <= u <= u_r - L_k,
      |w| <= a1 (neck body) sigma_neck; u <= u_J - L_b (body) sigma_b.
    frame='rootwidth' (round 1, red control): sigma_z = sigma_n everywhere, junction at beta_J x root half-width,
      L_b = Lb_factor x root width.
    """

    def __init__(self, nm, beta_J, Lb_factor, sigma_b, sigma_n, sigma_neck=None, frame='neck', Lk_factor=1.0, flank_rule=True,
                 knot_ramp='below_root', theta_J=25.0, beta_B=4.0, Lb_min_factor=0.5, Lb_max_factor=6.0):
        self.nm = nm
        self.frame = frame
        self.beta_B = beta_B
        self.sb = sigma_b
        self.sn = sigma_n
        self.sk = sigma_n if (frame == 'rootwidth' or sigma_neck is None) else sigma_neck
        P = nm.P
        n = nm.outer['count']
        self.O = (P[nm.lip[0]] + P[nm.lip[1]]) / 2
        u = (P[:n] - self.O) @ nm.ax
        w = (P[:n] - self.O) @ nm.pp
        r0, r1 = nm.root
        self.hwr = 0.5 * np.linalg.norm(P[r0] - P[r1])
        kl = list(nm.knot) + list(nm.lip)
        self.h_k = float(np.max(np.abs(w[kl])))
        self.u_k = float(np.min(u[kl]))
        self.u_r = float(max(u[r0], u[r1]))
        ref = self.hwr if frame == 'rootwidth' else self.h_k
        chains = []
        uJs = []
        self.Lk = Lk_factor * self.h_k
        stops = []
        if frame == 'fullneck':
            def edge_angle(i, j):
                d = P[j] - P[i]
                return math.degrees(math.atan2(abs(float(d @ nm.pp)), abs(float(d @ nm.ax))))
            ramp_lo0 = self.u_r - self.Lk
        for start, step in ((r0, -1), (r1, +1)):
            j = start
            ch = []
            found = False
            for _ in range(n // 4):
                j = (j + step) % n
                if frame == 'fullneck':
                    stop = u[j] < ramp_lo0 and edge_angle(j, (j + step) % n) >= theta_J
                else:
                    stop = abs(w[j]) >= beta_J * ref
                if stop:
                    uJs.append(float(u[j]))
                    stops.append((j, step))
                    found = True
                    break
                ch.append(j)
            if not found:
                raise GenerationFailure('junction_not_found', dict(start=int(start), step=step, walked=len(ch)))
            chains.append(ch)
        self.uJ = max(uJs)
        self.neckv = list(nm.nozzle_vertices) + chains[0] + chains[1]
        self.a1 = float(np.max(np.abs(w[self.neckv])))
        self.a2 = 2 * self.a1
        self.Lb_geom = None
        if frame == 'fullneck':
            uBs = []
            wB = beta_B * self.a1
            for j, step in stops:
                uB = None
                for _ in range(n // 4):
                    k = (j + step) % n
                    if abs(w[k]) >= wB:
                        f = (wB - abs(w[j])) / (abs(w[k]) - abs(w[j])) if abs(w[j]) < wB else 0.0
                        uB = float(u[j] + f * (u[k] - u[j]))
                        break
                    j = k
                if uB is None:
                    raise GenerationFailure('band_end_not_found', dict(step=step))
                uBs.append(uB)
            self.Lb_geom = self.uJ - min(uBs)
            self.Lb = float(np.clip(self.Lb_geom, Lb_min_factor * self.a1, Lb_max_factor * self.a1))
        else:
            self.Lb = Lb_factor * (2 * self.hwr if frame == 'rootwidth' else 2 * self.a1)
        # knot ramp [ramp_lo, ramp_lo + ramp_len]: design 'below_root' = [u_r - L_k, u_r]; 'root_to_knot' = [u_r, u_k]
        # (the first round-2 attempt, kept only as a red control: it folds the lip flare)
        if knot_ramp == 'root_to_knot':
            self.ramp_lo, self.ramp_len = self.u_r, self.u_k - self.u_r
        else:
            self.ramp_lo, self.ramp_len = self.u_r - self.Lk, self.Lk
        self.uJ_walk = self.uJ
        self.u_flank = None
        if frame != 'rootwidth' and flank_rule:
            Pa = P[:nm.nb]
            ua = (Pa - self.O) @ nm.ax
            wa = np.abs((Pa - self.O) @ nm.pp)
            neckset = set(self.neckv)
            fl = [float(ua[i]) for i in range(nm.nb) if i not in neckset and wa[i] > self.a2 and ua[i] > self.uJ]
            if fl:
                self.u_flank = max(fl)
                self.uJ = self.u_flank
                if self.uJ >= self.ramp_lo:
                    raise GenerationFailure('neck_flanked', dict(u_flank_mm=self.u_flank * 1e3, neck_body_top_mm=(self.u_r - self.Lk) * 1e3))
        if frame != 'rootwidth' and not (self.uJ < self.u_r < self.u_k):
            raise GenerationFailure('neck_order', dict(uJ_mm=self.uJ * 1e3, u_r_mm=self.u_r * 1e3, u_k_mm=self.u_k * 1e3))

    @staticmethod
    def _intS(x, lo, D):
        """int_{-inf}^{x} S((y - lo)/D) dy (0 below lo)."""
        z = np.clip((x - lo) / D, 0, 1)
        return D * (z ** 3 - z ** 4 / 2) + np.maximum(x - (lo + D), 0)

    def t(self, u):
        return S((u - (self.uJ - self.Lb)) / self.Lb)

    def sigma_z(self, u):
        if self.frame == 'rootwidth':
            return np.full_like(np.asarray(u, float), self.sn)
        return self.sk + (self.sn - self.sk) * S((u - self.ramp_lo) / self.ramp_len)

    def g(self, r, sz):
        a1, a2 = self.a1, self.a2
        D = a2 - a1
        z = np.clip((r - a1) / D, 0, 1)
        intS = D * (z ** 3 - z ** 4 / 2) + np.maximum(r - a2, 0)
        return sz * r + (self.sb - sz) * intS

    def hprime(self, u):
        return self.sb + (self.sigma_z(u) - self.sb) * self.t(u)

    def h(self, u):
        """h(u) = int_0^u h'. h' is a polynomial of degree <= 6 between the breakpoints (two cubic smoothsteps and
        their product), so 5-point Gauss-Legendre per piece is exact."""
        u = np.atleast_1d(np.asarray(u, float))
        bp = np.array(sorted({self.uJ - self.Lb, self.uJ, self.ramp_lo, self.ramp_lo + self.ramp_len}))
        xg, wg = np.polynomial.legendre.leggauss(5)

        def integ(a, b):
            if a == b:
                return 0.0
            lo_, hi_ = min(a, b), max(a, b)
            pts = np.r_[lo_, bp[(bp > lo_) & (bp < hi_)], hi_]
            tot = 0.0
            for p0, p1 in zip(pts[:-1], pts[1:]):
                x = 0.5 * (p1 - p0) * xg + 0.5 * (p1 + p0)
                tot += 0.5 * (p1 - p0) * np.sum(wg * self.hprime(x))
            return tot if b >= a else -tot

        return np.array([integ(0.0, x) for x in u])

    def tau(self, u):
        """fullneck: lateral-law weight, 1 on the neck and the band (u >= u_J - L_b), 0 on the body rows below
        u_J - 2 L_b"""
        return S((u - (self.uJ - 2 * self.Lb)) / self.Lb)

    def g_log(self, r, sz):
        """fullneck lateral law: g(r) = s(r) r, s = sz for r <= a1, sigma_b for r >= beta_B a1, ln s blended by the
        smoothstep in ln(r / a1) / ln(beta_B) (G stays increasing in r where ln beta_B > 1.5 |ln(sz / sigma_b)|, i.e.
        on the neck and band rows; the knot rows carry no material beyond a1)"""
        r = np.asarray(r, float)
        z = np.log(np.maximum(r, self.a1) / self.a1) / math.log(self.beta_B)
        ls = np.log(sz) + (math.log(self.sb) - np.log(sz)) * S(z)
        return r * np.exp(ls)

    def apply(self, X):
        R = X - self.O
        u = R @ self.nm.ax
        w = R @ self.nm.pp
        sz = self.sigma_z(u)
        if self.frame == 'fullneck' and not getattr(self, 'fault_additive', False):
            tau = self.tau(u)
            G = np.sign(w) * ((1 - tau) * self.sb * np.abs(w) + tau * self.g_log(np.abs(w), sz))
        else:
            t = self.t(u)
            G = np.sign(w) * ((1 - t) * self.sb * np.abs(w) + t * self.g(np.abs(w), sz))
        return self.O + self.h(u)[:, None] * self.nm.ax + G[:, None] * self.nm.pp


# ---------------------------------------------------------------- RN2-2026-09-25 frame 'cylneck' (Q72)
def _intS(z):
    """int_0^z S, z clipped to [0, 1] (J(1) = 1/2), plus the linear continuation beyond 1"""
    zc = np.clip(z, 0.0, 1.0)
    return zc ** 3 - zc ** 4 / 2 + np.maximum(z - 1.0, 0.0)


def ramp_angle_phi(p, eta, H, Xr, Xc):
    """ramp law 'angle': slope angle phi(eta) = phi_0 + (phi_pk - phi_0) S(eta/eta_pk) up to the peak, phi_pk (1 - S((eta -
    eta_pk)/(1 - eta_pk))) above (a concave foot from the closing direction phi_0 and a convex shoulder whose curvature is
    spread over 1 - eta_pk of the height), phi_pk solved by bisection so that H int tan(phi) = Xc - Xr"""
    e0, ph0 = p['ramp_eta_pk'], math.radians(p['ramp_phi0'])

    def phi(pk):
        return np.where(eta <= e0, ph0 + (pk - ph0) * S(eta / e0), pk * (1.0 - S((eta - e0) / (1.0 - e0))))
    lo, hi = ph0, math.radians(89.0)
    for _ in range(80):
        pk = 0.5 * (lo + hi)
        f = np.tan(phi(pk))
        I = H * float(np.sum(0.5 * (f[1:] + f[:-1]) * np.diff(eta)))
        lo, hi = (pk, hi) if I < Xc - Xr else (lo, pk)
    return phi(0.5 * (lo + hi))


def ramp_table_v3(p, Xr, Xc, a_c, n=4001):
    """ramp law 'shoulder' (file header): eta grid, normal distance q(eta) above the root row, axial stretch a(eta), max
    half-width X(eta) (absolute), slope angle phi(eta), H = c_H a_c"""
    SB = LMAX * p['lambda_fraction'] / LSTD
    lref = SB * LSTD
    eta = np.linspace(0.0, 1.0, n)
    H = p['c_H'] * a_c
    if p['ramp_law'] == 'angle':
        phi = ramp_angle_phi(p, eta, H, Xr, Xc)
        tn = np.tan(phi)
        F = np.r_[0.0, np.cumsum(0.5 * (tn[1:] + tn[:-1]) * np.diff(eta))] * H / (Xc - Xr)
        F /= F[-1]
    else:
        Fp = (p['ramp_k0'] + eta ** p['ramp_alpha']) * (1.0 - eta) ** p['ramp_beta']
        F = np.r_[0.0, np.cumsum(0.5 * (Fp[1:] + Fp[:-1]) * np.diff(eta))]
        Fp, F = Fp / F[-1], F / F[-1]
        phi = np.arctan((Xc - Xr) * Fp / H)
    dphi = np.abs(np.gradient(phi, eta))
    A1 = lref * p['sigma_ax'] * np.cos(phi)
    K = math.radians(p['ramp_turn']) / 1e-3
    with np.errstate(divide='ignore'):
        A2 = np.where(dphi > 1e-12, K * H / np.maximum(dphi, 1e-300), np.inf)
    pw = p['ramp_p']
    A = (A1 ** -pw + A2 ** -pw) ** (-1.0 / pw)
    R = S((p['eta_R'] - eta) / p['eta_R'])
    a = SB * R + A * (1.0 - R)
    inv = 1.0 / a
    q = H * np.r_[0.0, np.cumsum(0.5 * (inv[1:] + inv[:-1]) * np.diff(eta))]
    X = Xr + (Xc - Xr) * F
    return dict(eta=eta, q=q, a=a, X=X, phi=phi, H=H, Lk=float(q[-1]), law='shoulder', rampLaw=p['ramp_law'])


def ramp_table(p, a_c, n=4001):
    """rounded-closing ramp of the max key frame (see the file header): eta grid, normal distance q(eta) from u_c,
    axial stretch a(eta), lateral scale b(eta); H_c = c_H a_c"""
    SB = LMAX * p['lambda_fraction'] / LSTD
    lref = SB * LSTD
    A_top, B_top = lref * p['sigma_ax'], lref * p['sigma_lat']
    eta = np.linspace(0.0, 1.0, n)
    Fp = 12.0 * eta * (1.0 - eta) ** 2
    tanphi = (B_top - SB) * Fp / p['c_H']
    R = S((p['eta_R'] - eta) / p['eta_R'])
    a = SB * R + A_top * (1.0 - R) / np.sqrt(1.0 + tanphi ** 2)
    H = p['c_H'] * a_c
    inv = 1.0 / a
    q = H * np.r_[0.0, np.cumsum(0.5 * (inv[1:] + inv[:-1]) * np.diff(eta))]
    b = SB + (B_top - SB) * (6.0 * eta ** 2 - 8.0 * eta ** 3 + 3.0 * eta ** 4)
    return dict(eta=eta, q=q, a=a, b=b, H=H, Lk=float(q[-1]))


ARC_BAND_DOC = """band rule 'arc' (RN2 fix round, RN2-V1/V3/V5): the band [u_B, u_J] is mapped per side along its arc
instead of by rows. Per side the normal band is the outline polyline from the u_J point P_J to the u_B point P_B (both
linear on the crossing edges), normal arc s in [0, L]. The max flare is a curve from the max cylinder top (half-width
X_J = LREF sigma_lat |w(P_J)|, vertical) to the S_B-similar body at P_B (half-width X_B = S_B |w(P_B)|, tangent angle
theta_B of the crossing edge at u_B, so the body joins with the same direction), tangent angle theta_B S(z^m_f) of its
arc fraction z (zero curvature at both ends; m_f > 1 keeps the curve steep longer, a horn), arc length
Sigma = (X_B - X_J) / int_0^1 sin(theta_B S(z^m_f)) dz. The material correspondence is sigma(s) = int_0^s r, the edge
ratio max/normal r(s) = S_B + (r_0 - S_B) (1 - S(s/L))^q, r_0 = LREF sigma_ax (the cylinder's axial ratio; so r is smooth
into the neck and into the body), q solved so that sigma(L) = Sigma (generation fails with band_infeasible when Sigma is not
in (S_B L, r_0 L)). Deflated = max / LREF about the u_J point. Hence along the band normal/deflated = LREF / r lies in
[1/sigma_ax, lambda_std] and max/normal = r in [S_B, LREF sigma_ax]: every band edge only stretches from deflated to normal
to max and stays below lambda_max; the max curve is a single-signed (monotone angle) flare. The body rows u <= u_B hang
below the flare end (h = h_B - sigma (u_B - u))."""


def arc_band_curve(thB, m, XJ, XB, L, r0, SB, n=6001):
    """max flare curve and material correspondence of the band rule 'arc' (ARC_BAND_DOC); None when infeasible"""
    z = np.linspace(0.0, 1.0, n)
    th = thB * S(z ** m)
    dz = np.diff(z)
    cs = np.r_[0.0, np.cumsum(0.5 * (np.sin(th[1:]) + np.sin(th[:-1])) * dz)]
    cc = np.r_[0.0, np.cumsum(0.5 * (np.cos(th[1:]) + np.cos(th[:-1])) * dz)]
    if not XB > XJ:
        return None
    Sig = (XB - XJ) / cs[-1]
    Jt = (Sig / L - SB) / (r0 - SB)
    if not 0.0 < Jt < 1.0:
        return None
    x = np.linspace(0.0, 1.0, n)

    def Jq(q):
        f = (1.0 - S(x)) ** q
        return float(np.sum(0.5 * (f[1:] + f[:-1]) * np.diff(x)))
    lo, hi = -12.0, 12.0          # log q
    for _ in range(200):
        mid = 0.5 * (lo + hi)
        if Jq(math.exp(mid)) > Jt:
            lo = mid
        else:
            hi = mid
    q = math.exp(0.5 * (lo + hi))
    f = (1.0 - S(x)) ** q
    Fi = np.r_[0.0, np.cumsum(0.5 * (f[1:] + f[:-1]) * np.diff(x))]
    sig = L * (SB * x + (r0 - SB) * Fi)          # sigma at s = x L
    zz = sig / Sig
    zz[-1] = 1.0
    return dict(q=q, J=Jt, Sigma=Sig, H1=float(Sig * cc[-1]),
                z_of_s=lambda s: np.interp(np.asarray(s) / L, x, zz),
                X=lambda zq: XJ + Sig * np.interp(zq, z, cs), H=lambda zq: Sig * np.interp(zq, z, cc),
                r=lambda s: SB + (r0 - SB) * (1.0 - S(np.asarray(s) / L)) ** q, theta=lambda zq: thB * S(np.asarray(zq) ** m))


class CylNeckMap:
    """frame 'cylneck': deflated (which='D') and max (which='M') lower-triangular maps F = O + h(u) a + s(u) w p of the
    normal key frame; see the file header"""

    def __init__(self, nm, p):
        self.nm = nm
        self.p = p
        self.frame = 'cylneck'
        P = nm.P
        n = nm.outer['count']
        self.O = (P[nm.lip[0]] + P[nm.lip[1]]) / 2
        u = (P[:n] - self.O) @ nm.ax
        w = (P[:n] - self.O) @ nm.pp
        r0, r1 = nm.root
        self.hwr = 0.5 * np.linalg.norm(P[r0] - P[r1])
        kl = list(nm.knot) + list(nm.lip)
        self.h_k = float(np.max(np.abs(w[kl])))
        self.u_k = float(np.min(u[kl]))
        self.u_r = float(max(u[r0], u[r1]))
        self.sn, self.sb = p['sigma_n'], SIGMA_B
        self.sax, self.slat = p['sigma_ax'], p['sigma_lat']
        self.v3 = dict(knot_block=p.get('knot_block', 'taper'), deflated_lateral=p.get('deflated_lateral', 'smoothstep'),
                       ramp_law=p.get('ramp_law', 'v2'))

        def angle(i, j):
            d = P[j] - P[i]
            return math.degrees(math.atan2(abs(float(d @ nm.pp)), abs(float(d @ nm.ax))))

        def level(j, step, target):
            """from vertex j, walking by step, the level where |w| first reaches target (linear on the crossing edge)"""
            for _ in range(n // 3):
                k = (j + step) % n
                if abs(w[k]) >= target:
                    f = (target - abs(w[j])) / (abs(w[k]) - abs(w[j])) if abs(w[j]) < target else 0.0
                    return float(u[j] + f * (u[k] - u[j]))
                j = k
            raise GenerationFailure('level_not_found', dict(target_mm=target * 1e3))
        stops, waists = [], []
        for start, step in ((r0, -1), (r1, +1)):
            j, wmin, jmin, found = start, abs(w[start]), start, False
            for _ in range(n // 3):
                j = (j + step) % n
                if abs(w[j]) < wmin:
                    wmin, jmin = abs(w[j]), j
                if abs(w[j]) >= p['beta_c'] * wmin and angle(j, (j + step) % n) < p['theta_c']:
                    found = True
                    break
            if not found:
                raise GenerationFailure('cylinder_not_found', dict(start=int(start), step=step))
            stops.append((j, step))
            waists.append(jmin)
        self.a_c = float(np.mean([abs(w[j]) for j, _ in stops]))
        self.a1_band = p['beta_Jc'] * self.a_c
        self.u_c = float(np.mean([level(jm, st, p['beta_u'] * self.a_c) for jm, (_, st) in zip(waists, stops)]))
        if self.v3['knot_block'] == 'root':
            self.u_c = float(min(u[r0], u[r1]))
        elif self.v3['knot_block'] != 'taper':
            raise ValueError(self.v3['knot_block'])
        self.u_B = float(np.mean([level(j, st, p['beta_Bc'] * self.a1_band) for j, st in stops]))
        self.Lb = p['c_b'] * self.a1_band
        self.Lb_geom = self.Lb
        self.uJ = self.u_B + self.Lb
        neck = set(nm.nozzle_vertices)
        for start, step in ((r0, -1), (r1, +1)):
            j = start
            for _ in range(n // 3):
                j = (j + step) % n
                if u[j] < self.uJ:
                    break
                neck.add(j)
        self.neckv = list(nm.nozzle_vertices) + sorted(neck - set(nm.nozzle_vertices))
        self.a1 = float(np.max(np.abs(w[self.neckv])))
        self.a2 = 2 * self.a1
        self._init_wN(u, w, n)
        self.W_D = self.slat * self.a_c
        if self.v3['deflated_lateral'] not in ('closing_blend', 'smoothstep'):
            raise ValueError(self.v3['deflated_lateral'])
        if self.v3['ramp_law'] in ('shoulder', 'angle'):
            SB0 = LMAX * p['lambda_fraction'] / LSTD
            self.tab = ramp_table_v3(p, SB0 * float(self.wN(np.array([self.u_c]))[0]), SB0 * LSTD * self.slat * self.a_c, self.a_c)
        elif self.v3['ramp_law'] == 'v2':
            self.tab = ramp_table(p, self.a_c)
        else:
            raise ValueError(self.v3['ramp_law'])
        self.Lk = self.tab['Lk']
        self.ramp_lo = self.u_c - self.Lk
        self.uJ_walk = self.uJ
        self.u_flank = None
        if not self.uJ < self.ramp_lo:
            raise GenerationFailure('neck_order', dict(uJ_mm=self.uJ * 1e3, ramp_top_mm=self.ramp_lo * 1e3))
        Pa = P[:nm.nb]
        ua = (Pa - self.O) @ nm.ax
        wa = np.abs((Pa - self.O) @ nm.pp)
        ns = set(self.neckv)
        fl = [float(ua[i]) for i in range(nm.nb) if i not in ns and wa[i] > self.a2 and ua[i] > self.uJ]
        if fl:
            raise GenerationFailure('neck_flanked', dict(u_flank_mm=max(fl) * 1e3))
        SB = LMAX * p['lambda_fraction'] / LSTD
        self.SB, self.lref = SB, SB * LSTD
        self.fault_ramp = p.get('fault_ramp')
        self.band_rule = p.get('band_rule', 'law')
        self.band = None
        if self.band_rule == 'arc':
            self._init_band(u, w, n)
        elif self.band_rule != 'law':
            raise ValueError(self.band_rule)

    def blend_top(self):
        """upper level of the deflated closing blend (key blend_top: 'root' the root-pair level u_r, 'knot' u_k)"""
        return {'root': self.u_r, 'knot': self.u_k}[self.p.get('blend_top', 'root')]

    # ------------------------------------------------ RN3: normal half-width of the neck rows
    def _init_wN(self, u, w, n):
        """w_N(u): mean over the two sides of the normal outline half-width at the level u, for the rows from the root
        pair up to past u_J (each side walked from its root vertex, linear on the edges; the side outlines are monotone
        in u there)"""
        r0, r1 = self.nm.root
        sides = []
        for start, step in ((r0, -1), (r1, +1)):
            j = start
            us, ws = [u[start]], [abs(w[start])]
            for _ in range(n // 3):
                j = (j + step) % n
                us.append(u[j])
                ws.append(abs(w[j]))
                if u[j] < self.u_B - 1e-3:
                    break
            us, ws = np.array(us), np.array(ws)
            if np.any(np.diff(us) >= 0):
                raise GenerationFailure('neck_not_monotone', dict(start=int(start)))
            # extend the root side upwards (towards the knot) along the closing edge, so that both sides cover u_c..u_r
            k = (start - step) % n
            us = np.r_[u[k], us]
            ws = np.r_[abs(w[k]), ws]
            sides.append((us[::-1], ws[::-1]))
        self._wN_sides = sides

    def wN(self, uq):
        uq = np.asarray(uq, float)
        return 0.5 * sum(np.interp(uq, us, ws) for us, ws in self._wN_sides)

    # ------------------------------------------------ RN2 fix round: band rule 'arc' (see ARC_BAND_DOC)
    def _init_band(self, u, w, n):
        P, nm, p = self.nm.P, self.nm, self.p
        r0, r1 = nm.root
        uJ, uB = self.uJ, self.u_B
        lref, SB = self.lref, self.SB
        r_top = lref * self.sax                      # max/normal edge ratio of the cylinder (axial)
        hJ_D = float(self.scales(np.array([uJ]), 'D')[0][0])
        hJ_M = float(self.scales(np.array([uJ]), 'M')[0][0])
        sides = []
        for start, step in ((r0, -1), (r1, +1)):
            seq = [start]
            j = start
            for _ in range(n // 2):
                j = (j + step) % n
                seq.append(j)
                if u[j] < uB:
                    break
            else:
                raise GenerationFailure('band_walk', dict(start=int(start)))
            kJ = next(k for k in range(1, len(seq)) if u[seq[k]] < uJ)
            kB = len(seq) - 1
            def cross(k, lev):
                a, b = seq[k - 1], seq[k]
                t = (lev - u[a]) / (u[b] - u[a])
                return P[a] + t * (P[b] - P[a])
            PJ, PB = cross(kJ, uJ), cross(kB, uB)
            ids = [seq[k] for k in range(kJ, kB)]
            poly = np.vstack([PJ] + [P[i] for i in ids] + [PB])
            sarc = np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(poly, axis=0), axis=1))]
            L = float(sarc[-1])
            d = P[seq[kB]] - P[seq[kB - 1]]          # crossing edge at u_B, towards the body
            sg = float(np.sign((PB - self.O) @ nm.pp))
            thB = math.atan2(sg * float(d @ nm.pp), -float(d @ nm.ax))
            wJ, wB = abs(float((PJ - self.O) @ nm.pp)), abs(float((PB - self.O) @ nm.pp))
            cv = arc_band_curve(thB, p['m_f'], lref * self.slat * wJ, SB * wB, L, r_top, SB)
            if cv is None:
                raise GenerationFailure('band_infeasible', dict(L_mm=L * 1e3, wJ_mm=wJ * 1e3, wB_mm=wB * 1e3, thB_deg=math.degrees(thB)))
            z = cv['z_of_s'](sarc[1:-1])
            X, H = cv['X'](z), cv['H'](z)
            sides.append(dict(ids=ids, s=sarc[1:-1], z=z, L=L, sign=sg, thB=thB, wJ=wJ, wB=wB, q=cv['q'], Sigma=cv['Sigma'],
                              H1=cv['H1'], X=X, H=H, J=cv['J']))
        self.band = sides
        self.band_ids = {i: (k, m) for k, sd in enumerate(sides) for m, i in enumerate(sd['ids'])}
        H1 = float(np.mean([sd['H1'] for sd in sides]))
        self.band_H1_spread = float(abs(sides[0]['H1'] - sides[1]['H1']))
        # the two sides' curves differ by the mesh asymmetry (u_J widths differ by about 0.03 mm, H1 by about 0.4 mm):
        # each side's axial run is scaled to the common end H1, so both sides meet the body rows (h_B) without a step
        for sd in sides:
            sd['H'] = sd['H'] * (H1 / sd['H1'])
            sd['axialScaleToCommonEnd'] = H1 / sd['H1']
        self.hJ = dict(D=hJ_D, M=hJ_M)
        self.hB = dict(D=hJ_D - H1 / lref, M=hJ_M - H1)

    def band_position(self, i, which):
        """deflated or max position of band vertex i (rule 'arc'): the max flare curve at the vertex's material parameter,
        the deflated one 1/LREF of it about the u_J point"""
        k, m = self.band_ids[i]
        sd = self.band[k]
        lam = 1.0 if which == 'D' else self.lref
        h = self.hJ[which] - sd['H'][m] / (self.lref / lam)
        ww = sd['sign'] * sd['X'][m] / (self.lref / lam)
        return self.O + h * self.nm.ax + ww * self.nm.pp

    def apply_boundary(self, which='D'):
        X = self.apply(self.nm.P, which)
        if self.band is not None:
            for i in self.band_ids:
                X[i] = self.band_position(i, which)
        return X

    # deflated (lam = 1) and the max above the ramp (lam = LREF): h' and s of the rows u < u_c - L_k
    def _upper(self, u, lam):
        sb, sax, slat, Lb, uJ = self.sb, self.sax, self.slat, self.Lb, self.uJ
        xi = np.clip((u - (uJ - Lb)) / Lb, 0.0, 1.0)
        ra = self.p['r_a']
        Tl = S(xi) ** self.p['p_l']
        s = np.where(u >= uJ, slat, sb * (slat / sb) ** Tl)
        return lam * s

    def _h_upper(self, u, lam):
        """lam x int_{u}^{ramp_lo} h'_D (u <= ramp_lo), h'_D = sigma_ax on the neck, the T_a law on the band, sigma_b below"""
        sb, sax, Lb, uJ, ra = self.sb, self.sax, self.Lb, self.uJ, self.p['r_a']
        lo = self.ramp_lo
        u = np.minimum(u, lo)
        neck = sax * (lo - np.maximum(u, uJ))
        # band: int_{max(u, uJ-Lb)}^{uJ} [sb + (sax - sb) S((xi - 1 + ra)/ra)] du, xi = (u - uJ + Lb)/Lb
        ub = np.clip(u, uJ - Lb, uJ)
        xi = (ub - (uJ - Lb)) / Lb
        z = (xi - 1 + ra) / ra
        band = sb * (uJ - ub) + (sax - sb) * Lb * ra * (0.5 - _intS(z) * (z > 0))
        body = sb * np.maximum((uJ - Lb) - u, 0.0)
        return lam * (neck + band + body)

    def scales(self, u, which):
        """(h(u), s(u)) of the deflated (D) or max (M) map at the normal levels u"""
        u = np.asarray(u, float)
        uc, Lk = self.u_c, self.Lk
        k = self.sn if which == 'D' else self.SB
        h = np.empty_like(u)
        s = np.empty_like(u)
        knot = u >= uc
        h[knot] = k * u[knot]
        s[knot] = k
        ramp = (u < uc) & (u >= uc - Lk)
        up = u < uc - Lk
        cb = self.v3['deflated_lateral'] == 'closing_blend'
        if which == 'D':
            xi = (uc - u[ramp]) / Lk
            h[ramp] = k * uc - self.sax * (uc - u[ramp])
            s[ramp] = self.slat if cb else self.sn + (self.slat - self.sn) * S(xi)
            if cb:
                # RN3: the synthesized closing between u_c and the root-pair level u_r blends sigma_lat -> sigma_n
                ub = self.blend_top()
                cl = knot & (u < ub)
                s[cl] = self.slat + (self.sn - self.slat) * S((u[cl] - uc) / (ub - uc))
            h_lo = k * uc - self.sax * Lk
            h[up] = h_lo - self._h_upper(u[up], 1.0)
            s[up] = self._upper(u[up], 1.0)
            self._arc_rows(u, h, s, 'D')
        else:
            if self.fault_ramp == 'smoothstep_hk':
                return self._scales_fault(u)
            T = self.tab
            eta = np.interp(uc - u[ramp], T['q'], T['eta'])
            h[ramp] = k * uc - T['H'] * eta
            if T.get('law') == 'shoulder':
                s[ramp] = np.interp(eta, T['eta'], T['X']) / self.wN(u[ramp])
            else:
                s[ramp] = np.interp(eta, T['eta'], T['b'])
            h_lo = k * uc - T['H']
            h[up] = h_lo - self._h_upper(u[up], self.lref)
            s[up] = self._upper(u[up], self.lref)
            self._arc_rows(u, h, s, 'M')
        return h, s

    def _arc_rows(self, u, h, s, which):
        """rule 'arc': body rows u <= u_B hang below the flare curve end (sigma_b / S_B similarity); band rows
        u_B < u < u_J are not rows (NaN: the band is mapped per vertex along the arc, band_position)"""
        if getattr(self, 'band', None) is None:
            return
        sc = self.sb if which == 'D' else self.SB
        b = u <= self.u_B + 1e-12
        h[b] = self.hB[which] - sc * (self.u_B - u[b])
        s[b] = sc
        mid = (u > self.u_B + 1e-12) & (u < self.uJ)
        h[mid] = np.nan
        s[mid] = np.nan

    def _scales_fault(self, u):
        """red control: the frame-'fullneck' max ramp (smoothsteps of the axial and lateral scale over L_k = h_k,
        xi = 0 at u_c) in place of the rounded closing"""
        uc, Lk = self.u_c, self.h_k
        SB, A, B = self.SB, self.lref * self.sax, self.lref * self.slat
        h = np.empty_like(u)
        s = np.empty_like(u)
        knot = u >= uc
        h[knot] = SB * u[knot]
        s[knot] = SB
        ramp = (u < uc) & (u >= uc - Lk)
        xi = (uc - u[ramp]) / Lk
        h[ramp] = SB * uc - Lk * (SB * xi + (A - SB) * _intS(xi))
        s[ramp] = SB + (B - SB) * S(xi)
        up = u < uc - Lk
        h_lo = SB * uc - Lk * (SB + (A - SB) * 0.5)
        lo, self.ramp_lo = self.ramp_lo, uc - Lk
        h[up] = h_lo - self._h_upper(u[up], self.lref)
        s[up] = self._upper(u[up], self.lref)
        self.ramp_lo = lo
        return h, s

    def apply(self, X, which='D'):
        R = X - self.O
        u = R @ self.nm.ax
        w = R @ self.nm.pp
        h, s = self.scales(u, which)
        return self.O + h[:, None] * self.nm.ax + (s * w)[:, None] * self.nm.pp


def neck_displacement_cyl(nm, p, dm, rhoA):
    """Delta = F_M(N) - A_body(N) for frame 'cylneck' (0 on the body rows u <= u_J - L_b); A_body(x) = O + (S_B u + C) a +
    S_B w p with C = h_M(u_b) - S_B u_b"""
    SB = math.sqrt(rhoA)
    X = nm.P
    ub = dm.uJ - dm.Lb
    hb, _ = dm.scales(np.array([ub]), 'M')
    C = float(hb[0]) - SB * ub
    R = X - dm.O
    u = R @ nm.ax
    w = R @ nm.pp
    body = dm.O + (SB * u + C)[:, None] * nm.ax + (SB * w)[:, None] * nm.pp
    delta = dm.apply_boundary('M') - body
    delta[u <= ub] = 0.0
    mag = np.linalg.norm(delta, axis=1)
    info = dict(S_B=SB, lambdaRef=SB * LSTD, neckScalesMax=[SB * LSTD * p['sigma_ax'], SB * LSTD * p['sigma_lat']], bodyRowU=ub,
                bodyAffineC=C, nonzeroVertices=int(np.count_nonzero(mag > 0)), maxNorm=float(mag.max()),
                knotBlockDelta=[float(v) for v in delta[nm.lip[0]]], rampLength=dm.Lk, rampMaxHeight=dm.tab['H'])
    return delta, info


# ---------------------------------------------------------------- Q67 neck term and rest lengths (SSF-Q67 batch)
def neck_displacement(nm, p, dm, rhoA):
    """Delta = F_M(N) - A_body(N) on every boundary vertex (0 on the body rows u <= u_J - L_b), SSF design addendum.
    F_M is the deflated map of the same frame with sigma_b -> S_B, sigma_neck -> LREF sigma_neck, sigma_n -> S_B, so on
    the inflatable region (u <= u_r - L_k) F_M o F^-1 is the LREF similarity; A_body(x) = O + (S_B u + C) a + S_B w p with
    C = h_M(u_b) - S_B u_b at u_b = u_J - L_b (h_M' = S_B below u_b)."""
    SB = math.sqrt(rhoA)
    lref = SB * LSTD
    s_neck = p.get('fault_neck_sigma_max', lref * p['sigma_neck'])
    s_knot = p.get('fault_knot_sigma_max', SB)
    fM = NeckFrameMap(nm, p['beta_J'], p['Lb_factor'], SB, s_knot, s_neck, p['frame'], p.get('fault_neck_ramp_Lk', p['Lk_factor']),
                      p['flank_rule'], p['knot_ramp'], **{k: p[k] for k in FULLNECK_KEYS})
    fM.fault_additive = p.get('fault_lateral_additive', False)
    if abs(fM.uJ - dm.uJ) > 0 or abs(fM.a1 - dm.a1) > 0:
        raise GenerationFailure('neck_frame_mismatch', dict(uJ=fM.uJ, uJ_deflated=dm.uJ))
    X = nm.P
    ub = fM.uJ - fM.Lb
    C = float(fM.h(np.array([ub]))[0]) - SB * ub
    R = X - fM.O
    u = R @ nm.ax
    w = R @ nm.pp
    body = fM.O + (SB * u + C)[:, None] * nm.ax + (SB * w)[:, None] * nm.pp
    delta = fM.apply(X) - body
    rows = u <= ub
    delta[rows] = 0.0
    mag = np.linalg.norm(delta, axis=1)
    info = dict(S_B=SB, lambdaRef=lref, sigmaNeckMax=lref * p['sigma_neck'], bodyRowU=ub, bodyAffineC=C,
                nonzeroVertices=int(np.count_nonzero(mag > 0)), maxNorm=float(mag.max()), knotBlockDelta=[float(v) for v in delta[nm.lip[0]]])
    return delta, info


def row_weights(nm, frame_O, u_min=-np.inf):
    """RN2 fix round (RN2-V1, RN2-V5): interior weights by material rows (all interior points above u_min; default all):
    the point x at the normal level u_x (nozzle frame) is the linear interpolation between the nearest
    outer-loop crossings of that level on its two sides, each linear on its crossing edge, so 4 boundary vertices with
    weights that sum to 1 and reproduce the normal position exactly. Any key-frame map of the row form
    O + h(u) a + s(u) w p (knot block, closing, neck) then carries the interior point exactly with its row (up to the edge
    linearisation), while the global mean-value weights mix in the far body and knot vertices, whose key-frame maps are
    other similarities (the source of the sub-unit principal stretches and the triangles above lambda_max of the
    previous round). Returns (list of {indices, weights} or None to keep, count replaced)."""
    P = nm.P
    st, cn = nm.outer['start'], nm.outer['count']
    ids = np.arange(st, st + cn)
    nxt = np.r_[ids[1:], ids[:1]]
    ub = (P[ids] - frame_O) @ nm.ax
    wb = (P[ids] - frame_O) @ nm.pp
    un, wn = ub[np.r_[1:cn, 0]], wb[np.r_[1:cn, 0]]
    Xi = nm.Xn[nm.nb:]
    out = []
    cnt = 0
    for x in Xi:
        ux, wx = float((x - frame_O) @ nm.ax), float((x - frame_O) @ nm.pp)
        if ux <= u_min or nm.holes:
            out.append(None)
            continue
        c = np.where(((ub - ux) * (un - ux) <= 0) & (ub != un))[0]
        a = (ux - ub[c]) / (un[c] - ub[c])
        wc = wb[c] + a * (wn[c] - wb[c])
        left, right = wc < wx, wc > wx
        if not left.any() or not right.any():
            out.append(None)
            continue
        kl = int(np.argmax(np.where(left, wc, -np.inf)))
        kr = int(np.argmin(np.where(right, wc, np.inf)))
        t = (wx - wc[kl]) / (wc[kr] - wc[kl])
        el, er = c[kl], c[kr]
        w = {}
        for idx, val in ((ids[el], (1 - t) * (1 - a[kl])), (nxt[el], (1 - t) * a[kl]), (ids[er], t * (1 - a[kr])), (nxt[er], t * a[kr])):
            w[int(idx)] = w.get(int(idx), 0.0) + float(val)
        ii = sorted(w)
        out.append(dict(indices=ii, weights=[w[i] for i in ii]))
        cnt += 1
    return out, cnt


def deflated_rest_lengths(nm, D):
    """unstretchedEdgeLength from the deflated key frame (edge i -> next(i) of its loop); the knot-block edges (both end
    points among the six nozzle vertices) keep the compiled value (Q57 ruling: the deflated key frame is the skin rest)."""
    old = list(nm.raw['unstretchedEdgeLength'])
    noz = set(nm.nozzle_vertices)
    out = list(old)
    kept = []
    for L in nm.loops:
        st, cn = L['start'], L['count']
        for k in range(cn):
            i, j = st + k, st + (k + 1) % cn
            if i in noz and j in noz:
                kept.append(i)
                continue
            out[i] = float(np.linalg.norm(D[j] - D[i]))
    ratio = [o / n for o, n in zip(out, old)]
    return out, dict(rule='deflated key frame edge, knot-block edges kept', keptEdges=kept, maxRatioToCompiled=max(ratio),
                     minRatioToCompiled=min(ratio))


# ---------------------------------------------------------------- generation
def generate(normal_path, params=None, cache=None):
    """Returns (asset_dict, sidecar_dict, context). Raises GenerationFailure.
    cache: optional dict reused across calls by the constant sweep; the max endpoint only depends on
    (normal_path, rho_H, rk4_steps, chi_factor, sink), so it is computed once per such key."""
    p = dict(DEFAULTS)
    if params:
        p.update(params)
    nm = NormalInput(normal_path)
    # RHO_A stays a module constant so that the red controls that patch gen.RHO_A keep working
    rhoA = RHO_A if p['lambda_fraction'] == LAMBDA_FRACTION else (p['lambda_fraction'] * LMAX / LSTD) ** 2
    s0 = math.log(rhoA)
    A_outer = abs(sarea(nm.P[nm.outer['start']:nm.outer['start'] + nm.outer['count']]))
    hole_share = [h / A_outer for h in nm.hole_areas(nm.P)]
    tubes = [rho_tube(f, rhoA) for f in hole_share]
    rho_eff = [max(p['rho_H'], rt) if p['tube'] else p['rho_H'] for rt in tubes]
    kappa = [-math.log(r) / s0 for r in rho_eff]
    if p['frame'] == 'cylneck':
        dm = CylNeckMap(nm, p)
    else:
        dm = NeckFrameMap(nm, p['beta_J'], p['Lb_factor'], SIGMA_B, p['sigma_n'], p['sigma_neck'], p['frame'], p['Lk_factor'],
                          p['flank_rule'], p['knot_ramp'], **{k: p[k] for k in FULLNECK_KEYS})
        # red control only (RN-2026-09-25): the fullneck frame with the frame='neck' additive lateral window
        dm.fault_additive = p.get('fault_lateral_additive', False)
    D = dm.apply_boundary('D') if p['frame'] == 'cylneck' else dm.apply(nm.P)
    flow = SourceFlow(nm, kappa, p['chi_factor'], sink=p['sink'], hole_flow=p['hole_flow'], bem_sub=p['bem_sub'],
                      hole_slip=p['hole_slip'])
    An = nm.net_area(nm.P)
    key = (normal_path, p['rho_H'], p['rk4_steps'], p['chi_factor'], p['sink'], p['hole_flow'], p['tube'], p['bem_sub'], p['hole_slip'],
           rhoA)
    if cache is not None and key in cache:
        M, kfin, s_m = cache[key]
    else:
        M0, _, _ = flow.integrate(s0, p['rk4_steps'])
        s_m = s0 + math.log(rhoA * An / nm.net_area(M0))
        M, kfin, _ = flow.integrate(s_m, p['rk4_steps'])
        if cache is not None:
            cache[key] = (M, kfin, s_m)

    M_ssf = M
    neck_info = None
    delta = None
    if p['neck_max']:
        delta, neck_info = (neck_displacement_cyl if p['frame'] == 'cylneck' else neck_displacement)(nm, p, dm, rhoA)
        M = M_ssf + delta
        if p.get('fault_area_rescale'):
            # R-LF14d: align the whole net area of the Q67 max to rho_A (shrinks the body), Delta left as it was
            k = math.sqrt(rhoA * An / nm.net_area(M))
            M = flow.c + k * (M - flow.c)
    d = nm.raw
    chambers = [(c['name'], c['vertexIDs']) for c in d['chambers']]
    throats = [(t['name'], t['vertexIDs']) for t in d['throats']]
    Dl = [tuple(map(float, q)) for q in D]
    Nl = [tuple(map(float, q)) for q in nm.P]
    Ml = [tuple(map(float, q)) for q in M]
    tables, err = build_area_tables(chambers, throats, Dl, Nl, Ml)
    if err is not None:
        raise GenerationFailure('area_table', err)
    asset = copy.deepcopy(d)
    asset['keyframes']['deflated'] = [dict(x=q[0], y=q[1]) for q in Dl]
    asset['keyframes']['max'] = [dict(x=q[0], y=q[1]) for q in Ml]
    by_name = {t['regionName']: t['values'] for t in tables}
    asset['areaTables'] = [dict(regionName=a['regionName'], values=by_name[a['regionName']]) for a in d['areaTables']]
    rest_info = None
    if p['rest_edges'] == 'deflated':
        asset['unstretchedEdgeLength'], rest_info = deflated_rest_lengths(nm, D)
    elif p['rest_edges'] != 'normal':
        raise ValueError(p['rest_edges'])
    weights_info = None
    if p.get('interior_rule', 'mvc') == 'rows' and p['frame'] == 'cylneck':
        # RN2 fix round: row weights on every interior point (a point whose row has no crossing on one side keeps its
        # mean-value weights; none on the round)
        new_w, cnt = row_weights(nm, dm.O)
        W = asset['interior']['meanValueWeights']
        asset['interior']['meanValueWeights'] = [nw if nw is not None else ow for nw, ow in zip(new_w, W)]
        Xchk = np.array([[sum(wt * nm.P[i][0] for i, wt in zip(m['indices'], m['weights'])),
                          sum(wt * nm.P[i][1] for i, wt in zip(m['indices'], m['weights']))] for m in asset['interior']['meanValueWeights']])
        weights_info = dict(rule='rows (row_weights); balloonc mean-value weights kept where a row is not simple', replaced=cnt,
                            interiorPoints=len(W), normalReproductionMaxDev_m=float(np.abs(Xchk - nm.Xn[nm.nb:]).max()))
    elif p.get('interior_rule', 'mvc') != 'mvc':
        raise ValueError(p['interior_rule'])
    if delta is not None:
        asset['maxNeckDisplacement'] = [dict(x=float(q[0]), y=float(q[1])) for q in delta]
        asset = dict(sorted(asset.items()))
    Hn = nm.hole_areas(nm.P)
    Hm = nm.hole_areas(M)
    sidecar = dict(
        generator='round-neck-v3-2026-09-25/scripts/ssf_generator_rn3.py', normalSource=normal_path, params=p,
        rho_A=rhoA, lambdaFraction=p['lambda_fraction'], lambdaRef=math.sqrt(rhoA) * LSTD, S_B=math.sqrt(rhoA),
        sigma_b=SIGMA_B, sigma_neck=p['sigma_neck'], kappa=kappa, s_m0=s0, s_m=s_m,
        holeShare=hole_share, rhoTube=tubes, rhoHEff=rho_eff,
        netRatioMax=nm.net_area(M) / An, netRatioMaxSSF=nm.net_area(M_ssf) / An, holeRatioMax=[m / n for m, n in zip(Hm, Hn)],
        lambdaCheck=nm.lambda_check,
        knot=dict(u_k=flow.u_k, u_r=flow.u_r, h_k=flow.h_k, k0=flow.k0.tolist(), k_final=kfin.tolist(), c=flow.c.tolist()),
        neck=dict(frame=dm.frame, O=dm.O.tolist(), uJ=dm.uJ, a1=dm.a1, a2=dm.a2, Lb=dm.Lb, Lb_geom=dm.Lb_geom, hwr=dm.hwr, h_k=dm.h_k, u_k=dm.u_k,
                  u_r=dm.u_r, Lk=dm.Lk, uJ_walk=dm.uJ_walk, u_flank=dm.u_flank, neckVertices=[int(v) for v in dm.neckv],
                  **(dict(u_c=dm.u_c, a_c=dm.a_c, a1_band=dm.a1_band, rampTop=dm.ramp_lo, rampMaxHeight=dm.tab['H'],
                          v3Rules=dm.v3, W_D=dm.W_D, sigmaLatEffective=dm.slat)
                     if dm.frame == 'cylneck' else {}),
                  **(dict(bandRule=dm.band_rule, u_B=dm.u_B,
                          bandSides=[dict(vertices=[int(i) for i in sd['ids']], L=sd['L'], Sigma=sd['Sigma'], q=sd['q'], J=sd['J'],
                                          thetaB_deg=math.degrees(sd['thB']), wJ=sd['wJ'], wB=sd['wB'], H1=sd['H1'],
                                          axialScaleToCommonEnd=sd['axialScaleToCommonEnd']) for sd in dm.band],
                          bandH1Spread=dm.band_H1_spread)
                     if dm.frame == 'cylneck' and dm.band is not None else {})),
        neckMax=neck_info, restEdges=rest_info, interiorWeights=weights_info,
    )
    ctx = dict(nm=nm, flow=flow, dm=dm, D=D, M=M, M_ssf=M_ssf, delta=delta, s_m=s_m, params=p)
    return asset, sidecar, ctx


def passive_report(ctx, grid_n=41, fd_h=5e-4):
    """Advect interior points and a bounding-box stencil grid through the same flow (reports only, not written).
    Returns max |advected interior - MVC interior| at max and at deflated (F on interior), and sym(D Phi) on the grid."""
    nm, flow, dm = ctx['nm'], ctx['flow'], ctx['dm']
    Xi = nm.Xn[nm.nb:]
    lo = nm.P.min(0)
    hi = nm.P.max(0)
    mg = 0.05 * (hi - lo)
    gx = np.linspace(lo[0] - mg[0], hi[0] + mg[0], grid_n)
    gy = np.linspace(lo[1] - mg[1], hi[1] + mg[1], grid_n)
    G = np.array([[x, y] for y in gy for x in gx])
    offs = np.array([[fd_h, 0], [-fd_h, 0], [0, fd_h], [0, -fd_h]])
    St = np.vstack([G + o for o in offs])
    Q = np.vstack([Xi, St])
    Pb, _, Qf = flow.integrate(ctx['s_m'], ctx['params']['rk4_steps'], Q)
    boundary_same = float(np.max(np.abs(Pb - ctx['M'])))
    Xi_adv = Qf[:len(Xi)]
    Xi_mvc = nm.Wm @ ctx['M']
    if len(Xi):
        dev_max = float(np.max(np.linalg.norm(Xi_adv - Xi_mvc, axis=1)))
        dev_defl = float(np.max(np.linalg.norm(dm.apply(Xi) - nm.Wm @ ctx['D'], axis=1)))
    else:
        dev_max = dev_defl = 0.0  # no Steiner points: interior is empty, nothing to compare
    ng = len(G)
    Sf = Qf[len(Xi):]
    xp, xm, yp, ym = Sf[:ng], Sf[ng:2 * ng], Sf[2 * ng:3 * ng], Sf[3 * ng:]
    J = np.stack([(xp - xm) / (2 * fd_h), (yp - ym) / (2 * fd_h)], -1)  # columns d/dx, d/dy
    # the Neumann realisation moves hole interiors by v_sim and the material by the BEM field: the plane map has a
    # tangential slip across every hole edge, so a stencil that straddles a hole edge is not a derivative; drop those
    straddle = np.zeros(ng, bool)
    if nm.holes and ctx['params'].get('hole_flow') == 'neumann' and ctx['params'].get('sink', True):
        hs0 = HoleSystem([nm.P[st:st + cn] for st, cn in nm.holes], flow.kappa, flow.c)
        ins = np.stack([hs0.inside_hole(G + o) for o in offs], 1)
        straddle = ~np.all(ins == ins[:, :1], axis=1)
    keep = ~straddle
    J = J[keep]
    G = G[keep]
    Ssym = 0.5 * (J + np.swapaxes(J, 1, 2))
    lam = np.linalg.eigvalsh(Ssym)[:, 0]
    det = np.linalg.det(J)
    i = int(np.argmin(lam))
    sym = dict(grid=f'{grid_n}x{grid_n} over normal bbox +5%', fd_h_m=fd_h, straddlingStencilsDropped=int(straddle.sum()),
               lambdaMin=float(lam.min()),
               lambdaMinAt_mm=(G[i] * 1e3).tolist(), negativeCount=int((lam <= 0).sum()), detMin=float(det.min()),
               detNonPositiveCount=int((det <= 0).sum()), positiveDefinite=bool((lam > 0).all()))
    if nm.holes:
        # second-round review E2: in the material div v = 1, so a smooth flow has det D Phi = e^s > 0; non-positive
        # values can only be discretisation error. Split the grid by the distance to the nearest normal hole edge, in
        # units of the longest hole edge h_e (the BEM panel length).
        segs = [(nm.P[st:st + cn], np.roll(nm.P[st:st + cn], -1, 0)) for st, cn in nm.holes]
        h_e = max(float(np.max(np.linalg.norm(b - a, axis=1))) for a, b in segs)
        dist = np.full(len(G), np.inf)
        for a, b in segs:
            ab = b - a
            tt = np.clip(np.einsum('nek,ek->ne', G[:, None, :] - a[None], ab) / np.einsum('ek,ek->e', ab, ab), 0, 1)
            dist = np.minimum(dist, np.min(np.linalg.norm(G[:, None, :] - (a[None] + tt[..., None] * ab[None]), axis=2), axis=1))
        bad = (lam <= 0) | (det <= 0)
        sym['holeEdgeLength_mm'] = h_e * 1e3
        sym['nonPositiveDistanceToHole_mm'] = [float(dist[bad].min() * 1e3), float(dist[bad].max() * 1e3)] if bad.any() else None
        sym['awayFromHoles'] = {}
        for m in (1, 2):
            keep_d = dist >= m * h_e
            sym['awayFromHoles'][f'>={m}h_e'] = dict(points=int(keep_d.sum()), lambdaMin=float(lam[keep_d].min()), detMin=float(det[keep_d].min()),
                                                     negativeCount=int((lam[keep_d] <= 0).sum()))
    return dict(advectedVsMVC_max_mm=dev_max * 1e3, mappedVsMVC_deflated_mm=dev_defl * 1e3,
                passiveBoundaryVsMain_m=boundary_same, symDPhi=sym, grid=G, lam=lam)


def write_asset(asset, path):
    with open(path, 'w') as f:
        json.dump(asset, f, separators=(',', ':'))


def write_sidecar(sidecar, path):
    with open(path, 'w') as f:
        json.dump(sidecar, f, indent=1, default=float)


if __name__ == '__main__':
    import sys
    # usage: python3 ssf_generator.py <normal.balloonmesh> <out.balloonmesh> [<out.ssf.json>]
    a, sc, _ = generate(sys.argv[1])
    write_asset(a, sys.argv[2])
    if len(sys.argv) > 3:
        write_sidecar(sc, sys.argv[3])
