"""Round-neck batch copy (RN-2026-09-25, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/) of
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
    dm = NeckFrameMap(nm, p['beta_J'], p['Lb_factor'], SIGMA_B, p['sigma_n'], p['sigma_neck'], p['frame'], p['Lk_factor'],
                      p['flank_rule'], p['knot_ramp'], **{k: p[k] for k in FULLNECK_KEYS})
    # red control only (RN-2026-09-25): the fullneck frame with the frame='neck' additive lateral window
    dm.fault_additive = p.get('fault_lateral_additive', False)
    D = dm.apply(nm.P)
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
        delta, neck_info = neck_displacement(nm, p, dm, rhoA)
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
    if delta is not None:
        asset['maxNeckDisplacement'] = [dict(x=float(q[0]), y=float(q[1])) for q in delta]
        asset = dict(sorted(asset.items()))
    Hn = nm.hole_areas(nm.P)
    Hm = nm.hole_areas(M)
    sidecar = dict(
        generator='round-neck-2026-09-25/scripts/ssf_generator_rn.py', normalSource=normal_path, params=p,
        rho_A=rhoA, lambdaFraction=p['lambda_fraction'], lambdaRef=math.sqrt(rhoA) * LSTD, S_B=math.sqrt(rhoA),
        sigma_b=SIGMA_B, sigma_neck=p['sigma_neck'], kappa=kappa, s_m0=s0, s_m=s_m,
        holeShare=hole_share, rhoTube=tubes, rhoHEff=rho_eff,
        netRatioMax=nm.net_area(M) / An, netRatioMaxSSF=nm.net_area(M_ssf) / An, holeRatioMax=[m / n for m, n in zip(Hm, Hn)],
        lambdaCheck=nm.lambda_check,
        knot=dict(u_k=flow.u_k, u_r=flow.u_r, h_k=flow.h_k, k0=flow.k0.tolist(), k_final=kfin.tolist(), c=flow.c.tolist()),
        neck=dict(frame=dm.frame, O=dm.O.tolist(), uJ=dm.uJ, a1=dm.a1, a2=dm.a2, Lb=dm.Lb, Lb_geom=dm.Lb_geom, hwr=dm.hwr, h_k=dm.h_k, u_k=dm.u_k,
                  u_r=dm.u_r, Lk=dm.Lk, uJ_walk=dm.uJ_walk, u_flank=dm.u_flank, neckVertices=[int(v) for v in dm.neckv]),
        neckMax=neck_info, restEdges=rest_info,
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
