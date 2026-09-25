"""RN3-2026-09-25 (Q74): front model of the round neck chain -- a kinematic specification (key-frame interpolation, NOT
physics; P3-D2 local fill is not implemented) and the P3-D2 shape target.

  python3 kinematic_v3.py --out DIR [--asset PATH] [--delta-zeta 4.0] [--fault NAME]
      -> DIR/kin.json (manifest, per-frame labels), DIR/kin.bin (float32 frames, three panels), DIR/checks.json
         (per-frame gates and readings), DIR/fronts.json (front sequences for the figures)

Chain and coordinates. Each side of the outline is walked from its lip vertex away from the nozzle to the top pole
(knot block -> closing -> tube -> transition band -> body). xi = deflated arc length from the lip vertex; the front
coordinate is zeta = int dxi / max(w_D, W_D), w_D the deflated half-width of the vertex (W_D = sigma_lat a_c the deflated
tube half-width, so the knot block counts as tube): zeta counts local deflated tube radii, so the same front length in
zeta is short in the tube and long in the widening body tail ("front length by the local tube diameter").

Local state. Every vertex i has a progress P_i in [0, 1] (0 deflated, 0.5 normal, 1 max) and its position is the v2
per-vertex interpolation (lateral coordinate and axial edge increments through the three key frames by the monotone C1
cubic in P, kinematic_v2.Kin.lerp3); at uniform P = 0, 0.5, 1 this reproduces the key frames (checked on every run).
The front is written in the vertex's normalised width growth G = (w(P) - w_D)/(w_M - w_D), monotone in P (so the
silhouette, not the progress, has the S shape):
    G_i = G_U,i + (G_B,i - G_U,i) F(x_i),   G_U,i = g_i(P_U), G_B,i = g_i(P_B),   P_i = g_i^-1(G_i)
    F(x) = 6 x^5 - 15 x^4 + 10 x^3 on [0, 1] (C2 smootherstep, the S of the propagating-bulge front), clipped outside,
    x_i = (zeta_f - zeta_i)/dzeta + 1/2 when the bulged part is on the knot side (very soft neck),
    x_i = (zeta_i - zeta_f)/dzeta + 1/2 when it is on the body side (default and lowered softness),
with zeta_f the front centre, dzeta the front length in local tube radii, P_U the unbulged progress and P_B the bulged
one. Since g_i is monotone and P_U, P_B, zeta_f move monotonically, every P_i is monotone in time (only stretch in time,
checked per frame), and continuous along the chain (the outline stays C0 in P, and C1/C2 of the shape follow the key
frames).
Three timelines (control parameter s in [0, 1], retimed so that the enclosed area grows linearly in video time, i.e. a
constant gas inflow; the relation front position <-> global progress g = (A - A_D)/(A_M - A_D) is written to
checks.json):
  (a) default: q_b = s; P_U = min(q_b, 1/2) (the neck only rounds up to normal), P_B = q_b, bulge on the body side;
      zeta_f = zeta_start (band top + dzeta/2) for q_b <= Q_A0 and then linear in q_b to zeta_end (below the lip, the
      whole chain passed) at q_b = 1: the front runs from the body side through the band to the knot in the second half
      of normal -> max;
  (b) lowered softness: the same, zeta_f moves from q_b = 1/2 and reaches zeta_end at q_b = Q_B1 (0.8): the front starts
      earlier and the neck is at the body's progress for the last part;
  (c) very soft: s <= S_C1: all at q_b 0 -> Q_C0 (body and neck slightly inflated); S_C1 <= s <= S_C2: the front runs
      from the knot (zeta_f from -dzeta/2) to zeta_stop = band top + dzeta/2 (the neck and the band at max, the foot
      of the front in the lower body), bulge on the knot side with P_B = 1 and P_U = q_b creeping Q_C0 -> Q_C1;
      s >= S_C2: the body goes from Q_C1 to 1 (P_U = q_b), the front stays: the lower body rows between the front foot
      and the body follow the larger of the two by the same G blend.
Checks per frame (checks.json, gates marked): outline simple (no self-intersection, gate); all triangles positively
oriented (gate); edges and triangles against the deflated key frame (edge ratio >= 1 and <= lambda_max, triangle
smaller principal stretch >= 1 or >= 0.98 for tube triangles, sqrt area ratio <= lambda_max; gate); time monotone (every
edge non-decreasing frame to frame, gate); per-vertex turning (max over the chain outside the knot block, reported per
frame; gate: no vertex turns more than max(its turning in the three key frames) + TURN_EXTRA_DEG); straight inclined
runs of the chain above the closing (the "cone slope" reading: longest run with angle >= 12 deg to the axis and per-vertex
turning < 0.5 deg, relative to the local width, gate <= SLOPE_RUN_MAX); waist depth (largest local minimum of the width
profile above the closing, relative to the smaller neighbouring maximum; reported, gate <= WAIST_MAX for (c) after the
band is at max and for (a), (b) throughout).
Also gated: progressMonotone (no vertex's progress P decreases frame to frame).
Faults (red controls, --fault): 'linear_front' (F(x) = x, a cone front), 'progress_front' (the S profile on P instead of
G; a variant, not a red control), 'v2_partition' (the v2 timeline (c): neck and body progress blended by a v2-style neck
weight, the band counted with the body), 'no_cap' ((c) without the capped fill of the body tail), 'nonmonotone' (zeta_f
moves back in the middle of (c)).
"""
import argparse
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
sys.path.insert(0, os.path.join(PROTO, 'round-neck-v2-2026-09-25', 'scripts'))
import kinematic_v2 as K2  # noqa: E402  (lerp3 only)

ASSET = os.path.join(BASE, 'assets', 'round-v3', 'round.balloonmesh')
FPS, HOLD0, T_INFL, HOLD1 = 60, 0.6, 12.0, 1.6
LMAX = 5.805714285714285
DZETA = 6.0            # front length in local deflated tube radii (README: about 1.0-1.3 bulged tube diameters in the tube)
Q_A0 = 0.6             # (a): the front leaves the band top at this body progress
Q_B1 = 0.8             # (b): the front reaches the knot at this body progress
Q_C0, Q_C1 = 0.03, 0.04  # (c): slight inflation before the front starts, and at its end
S_C1, S_C2 = 0.06, 0.45
TURN_EXTRA_DEG = 3.0    # reported: turning above the key frames' at the same vertex
TURN_ABS_DEG = 23.5     # gate: per-vertex turning of the chain at most max(key frames + TURN_KF_TOL, this); the sharpest
                        # chain vertex of the normal key frame turns 21.5 deg (closing-taper join), + 2 deg
TURN_KF_TOL = 1.0
EDGE_PATH_TOL = 1e-3    # edges against deflated on the interpolation path (a direction change between key frames)
CAP_EPS = 0.02          # softness of the positive part (normalised width growth)
CAP_EXTRA = 0.10        # (c): the fill width is at least this much wider than the band-top max width
CAP_SOFT = 0.06         # (c): softness of the fill cap (log-sum-exp scale), fraction of the fill half-width
CAP_SMAX = 0.15         # (c): scale of the soft maximum between the body's own width and the fill (fraction of W_f0)
EQ_DECAY = 1.0          # (c): the fill decays over this many zeta units above the deflated equator
SLOPE_RUN_MAX = 0.25
WAIST_MAX = 0.05
TUBE_STRETCH_MIN = 0.98
PEAR_MAX = 1.15         # (c): widest lower-body row at most this x max(body equator at q_b, fill width); the soft
                        # maximum of the fill adds up to CAP_SMAX ln 2 = 10 %
NG = 1001


def smootherstep(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * x * (x * (6 * x - 15) + 10)


class Chain:
    def __init__(self, asset_path, sidecar_path=None, dzeta=DZETA):
        a = json.load(open(asset_path))
        self.asset = a
        self.n = n = [L for L in a['loops'] if L['kind'] == 'outer'][0]['count']
        if a['vertexCount'] != n:
            raise ValueError('holes not supported')
        self.K = {k: np.array([[p['x'], p['y']] for p in a['keyframes'][k]]) for k in ('deflated', 'standard', 'max')}
        ax = np.array([a['nozzle']['axis']['x'], a['nozzle']['axis']['y']], float)
        self.ax = ax / np.linalg.norm(ax)
        self.pp = np.array([-self.ax[1], self.ax[0]])
        l0, l1 = a['nozzle']['lips']
        self.l0, self.l1 = l0, l1
        self.knot = a['nozzle']['knot']
        self.noz = set(a['nozzle']['vertices'])
        N = self.K['standard']
        O = (N[l0] + N[l1]) / 2
        u = (N - O) @ self.ax
        top = int(np.argmin(u))
        self.chainA = [(l1 + k) % n for k in range((top - l1) % n + 1)]
        self.chainB = [(l0 - k) % n for k in range((l0 - top) % n)]
        self.W, self.Hinc, self.H0 = {}, {}, {}
        for k, X in self.K.items():
            Ok = (X[l0] + X[l1]) / 2
            self.W[k] = (X - Ok) @ self.pp
            self.Hinc[k] = {c: np.diff((X[ch] - Ok) @ self.ax) for c, ch in (('A', self.chainA), ('B', self.chainB))}
            self.H0[k] = {c: float((X[ch[0]] - Ok) @ self.ax) for c, ch in (('A', self.chainA), ('B', self.chainB))}
        Wt = a['interior']['meanValueWeights']
        self.Wm = np.zeros((len(Wt), n))
        for i, m in enumerate(Wt):
            self.Wm[i, m['indices']] = m['weights']
        self.T = np.array(a['interior']['triangles'], int)
        self.XD = np.vstack([self.K['deflated'], self.Wm @ self.K['deflated']])
        # lateral growth curves g_i(P) on a grid (normalised |w| growth), for the G <-> P maps
        self.Pg = np.linspace(0.0, 1.0, NG)
        wD, wN, wM = (np.abs(self.W[k]) for k in ('deflated', 'standard', 'max'))
        Wg = np.abs(K2.Kin.lerp3(wD[None, :], wN[None, :], wM[None, :], self.Pg[:, None]))   # NG x n
        den = wM - wD
        self.gdeg = np.abs(den) < 1e-7
        self.g = np.where(self.gdeg[None, :], self.Pg[:, None], (Wg - wD[None, :]) / np.where(self.gdeg, 1.0, den)[None, :])
        if not np.all(np.diff(self.g, axis=0) >= -1e-12):
            raise ValueError('lateral growth not monotone in P')
        # front coordinate zeta per vertex (deflated arc from the lip vertex, in local deflated tube radii)
        sc = json.load(open(sidecar_path or asset_path.replace('.balloonmesh', '.ssf.json')))
        nk = sc['neck']
        self.W_D = float(nk['a_c']) * float(sc['params']['sigma_lat'])
        self.zeta = np.zeros(n)
        self.xi = np.zeros(n)
        D = self.K['deflated']
        OD = (D[l0] + D[l1]) / 2
        for ch in (self.chainA, self.chainB):
            ch = np.array(ch)
            seg = np.linalg.norm(np.diff(D[ch], axis=0), axis=1)
            wd = np.maximum(np.abs((D[ch] - OD) @ self.pp), self.W_D)
            wm = 0.5 * (wd[1:] + wd[:-1])
            self.xi[ch] = np.r_[0.0, np.cumsum(seg)]
            self.zeta[ch] = np.r_[0.0, np.cumsum(seg / wm)]
        # landmarks (normal levels of the generator frame, mapped to zeta by interpolation along each side, mean of sides)
        self.levels = dict(closingTop=nk['u_c'], rampTop=nk['rampTop'], uJ=nk['uJ'], bandTop=nk['u_B'])
        uN = (N - np.array(nk['O'])) @ self.ax
        self.uN = uN
        # the knot block and the synthesized closing (normal level u >= u_c) inflate as one piece: zeta = 0 there, and the
        # chain coordinate starts at the closing top (a front inside the 4 mm closing would shorten its edges)
        for ch in (self.chainA, self.chainB):
            ch = np.array(ch)
            uu = uN[ch]
            k = int(np.argmax(uu < nk['u_c']))
            t = (nk['u_c'] - uu[k - 1]) / (uu[k] - uu[k - 1])
            z0 = self.zeta[ch[k - 1]] + t * (self.zeta[ch[k]] - self.zeta[ch[k - 1]])
            self.zeta[ch] = np.maximum(self.zeta[ch] - z0, 0.0)
        self.land = {}
        for name, lev in self.levels.items():
            zz = []
            for ch in (self.chainA, self.chainB):
                ch = np.array(ch)
                uu = uN[ch]
                k = int(np.argmax(uu < lev))
                t = (lev - uu[k - 1]) / (uu[k] - uu[k - 1])
                zz.append(self.zeta[ch[k - 1]] + t * (self.zeta[ch[k]] - self.zeta[ch[k - 1]]))
            self.land[name] = float(np.mean(zz))
        self.dzeta = dzeta
        self.zeta_end = -0.5 * dzeta - 1e-9
        self.zeta_start = self.land['bandTop'] - 0.5 * dzeta   # (a), (b): F = 1 at the band top, the body rows follow q_b
        self.zeta_stop = self.land['bandTop'] + 0.5 * dzeta
        self.aN = self.tri_area(np.vstack([N, self.Wm @ N]))
        self.aD = self.tri_area(self.XD)
        cen = np.vstack([N, self.Wm @ N])
        cen = (cen[self.T[:, 0]] + cen[self.T[:, 1]] + cen[self.T[:, 2]]) / 3
        self.tube_tri = ((cen - np.array(nk['O'])) @ self.ax) >= nk['uJ']
        self.turnK = np.max(np.abs(np.stack([self.turning(self.K[k]) for k in ('deflated', 'standard', 'max')])), axis=0)
        # chain zone for the turning gate: outside the six nozzle vertices and their two neighbours
        self.zone = np.array([i for i in range(n) if all(((i + d) % n) not in self.noz for d in (-1, 0, 1))])

    # ---------------------------------------------------------------- geometry
    def tri_area(self, X):
        A, B, C = X[self.T[:, 0]], X[self.T[:, 1]], X[self.T[:, 2]]
        return 0.5 * ((B - A)[:, 0] * (C - A)[:, 1] - (B - A)[:, 1] * (C - A)[:, 0])

    @staticmethod
    def turning(B):
        a = B - np.roll(B, 1, axis=0)
        b = np.roll(B, -1, axis=0) - B
        return np.degrees(np.arctan2(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0], (a * b).sum(1)))

    def state(self, P):
        """boundary positions for per-vertex progress P (v2 interpolation, per vertex; edges take the mean progress)"""
        L3 = K2.Kin.lerp3
        w = L3(self.W['deflated'], self.W['standard'], self.W['max'], P)
        h = np.zeros(self.n)
        for c, ch in (('A', self.chainA), ('B', self.chainB)):
            ch = np.array(ch)
            fe = 0.5 * (P[ch[1:]] + P[ch[:-1]])
            inc = L3(self.Hinc['deflated'][c], self.Hinc['standard'][c], self.Hinc['max'][c], fe)
            h0 = float(L3(np.array(self.H0['deflated'][c]), np.array(self.H0['standard'][c]), np.array(self.H0['max'][c]), np.array(P[ch[0]])))
            h[ch] = h0 + np.r_[0.0, np.cumsum(inc)]
        return h[:, None] * self.ax + w[:, None] * self.pp

    def G_of_P(self, P):
        """normalised width growth of every vertex at the (scalar or per-vertex) progress P"""
        P = np.broadcast_to(np.asarray(P, float), (self.n,))
        idx = P * (NG - 1)
        i0 = np.clip(np.floor(idx).astype(int), 0, NG - 2)
        t = idx - i0
        cols = np.arange(self.n)
        return (1 - t) * self.g[i0, cols] + t * self.g[i0 + 1, cols]

    def P_of_G(self, G):
        out = np.empty(self.n)
        for i in range(self.n):
            out[i] = np.interp(G[i], self.g[:, i], self.Pg) if not self.gdeg[i] else G[i]
        return out

    # ---------------------------------------------------------------- the front field
    def field(self, PU, PB, zf, side, prof='G', shape='smooth', cap=None):
        """per-vertex progress: bulge on the 'knot' side or the 'body' side (module header); cap: the bulged width of the
        body rows is capped at the band-top max width (G_B = max(G_cap, G_U))"""
        # (c): the closing and the rounded end (up to the ramp top) inflate as one cap, the front starts at the ramp top
        zk = np.maximum(self.zeta, self.land['rampTop'])
        x = ((zf - zk) if side == 'knot' else (self.zeta - zf)) / self.dzeta + 0.5
        F = np.clip(x, 0.0, 1.0) if shape == 'linear' else smootherstep(x)
        if side == 'body':
            F = np.where(self.zeta > self.land['bandTop'], 1.0, F)   # the body rows are the bulged side: they follow q_b
        if prof == 'P':
            return PU + (PB - PU) * F, F
        GU, GB = self.G_of_P(PU), self.G_of_P(PB)
        if cap is not None:
            # (c) body rows in width space: W = w(q_b) + FB(t) H_eq (smax(w(q_b), capmin) - w(q_b)), capmin = soft minimum of
            # the own max width and the fill width W_f0, smax = log-sum-exp soft maximum (scale CAP_SMAX of W_f0); FB(t) = the
            # front's F at the band top (continuous across it), H_eq = 1 up to the deflated equator
            capmin, Wf = cap
            FB = float(smootherstep((zf - self.land['bandTop']) / self.dzeta + 0.5))
            Heq = smootherstep((self.zeta_eq + EQ_DECAY - self.zeta) / EQ_DECAY)
            wD, wM = np.abs(self.W['deflated']), np.abs(self.W['max'])
            den = np.where(self.gdeg, 1.0, wM - wD)
            wq = wD + GU * den
            c = CAP_SMAX * Wf
            sm = np.maximum(wq, capmin) + c * np.log1p(np.exp(-np.abs(wq - capmin) / c))
            Wb = wq + FB * Heq * (sm - wq)
            Gb = np.clip((Wb - wD) / den, 0.0, 1.0)
            G = np.where(self.body_rows, Gb, GU + (GB - GU) * F)
            return self.P_of_G(G), np.where(self.body_rows, FB * Heq, F)
        return self.P_of_G(GU + (GB - GU) * F), F

    def init_cap(self):
        """(c): the bulge that has passed the band top is capped in the body at the fill width W_fill(q_b) = max(body
        equator width at q_b, (1 + CAP_EXTRA) x band-top max width) (soft minimum with the row's own max width, softness
        CAP_SOFT of the half-width): it cannot bulge wider than the body. zeta_eq = the deflated equator (widest deflated
        vertex), the end of the front's run. Q_C2 = the body progress whose equator reaches the fill floor."""
        zb = self.land['bandTop']
        wM = np.abs(self.W['max'])
        caps = [float(np.interp(zb, self.zeta[np.array(ch)], wM[np.array(ch)])) for ch in (self.chainA, self.chainB)]
        self.W_B = float(np.mean(caps))
        wDa = np.abs(self.W['deflated'])
        self.zeta_eq = float(np.mean([self.zeta[ch[int(np.argmax(wDa[np.array(ch)]))]] for ch in (self.chainA, self.chainB)]))
        self.body_rows = self.zeta > zb
        lo, hi = 0.0, 0.5
        for _ in range(50):
            mid = 0.5 * (lo + hi)
            lo, hi = (mid, hi) if self.eq_half(mid) < (1 + CAP_EXTRA) * self.W_B else (lo, mid)
        self.Q_C2 = hi

    def eq_half(self, q):
        B = self.state(np.full(self.n, q))
        O = (B[self.l0] + B[self.l1]) / 2
        return 0.5 * float(np.ptp((B - O) @ self.pp))

    def G_fill(self, qb):
        """capped bulged growth of every vertex: 1 up to the band top, the soft minimum of the own max width and W_fill
        beyond"""
        Wf = (1 + CAP_EXTRA) * self.W_B
        wM, wD = np.abs(self.W['max']), np.abs(self.W['deflated'])
        c = CAP_SOFT * Wf
        tgt = Wf - c * np.logaddexp(0.0, (Wf - wM) / c)     # soft minimum of wM and Wf (log-sum-exp, error <= c ln 2)
        return tgt, Wf

    def control(self, mode, s, fault=None):
        """(P per vertex, info) of timeline mode ('a', 'b', 'c') at control s in [0, 1]"""
        prof = 'P' if fault == 'progress_front' else 'G'
        shape = 'linear' if fault == 'linear_front' else 'smooth'
        if fault == 'v2_partition' and mode == 'c':
            # red control: the v2 timeline (c) with the v2-style split, the band counted with the body (neck weight 1 up to u_J,
            # smoothstep to 0 at the band top)
            fb, fn = K2.timelines(s)[2]
            zJ, zB = self.land['uJ'], self.land['bandTop']
            nu = 1.0 - smootherstep((self.zeta - zJ) / (zB - zJ))
            P = fb + (fn - fb) * nu
            zf = self.zeta_stop if s >= 0.45 else self.land['rampTop']
            return P, dict(qb=fb, PU=fb, PB=fn, zf=zf, side='knot', F=nu, active=False)
        if mode in ('a', 'b'):
            qb = s
            q0, q1 = (Q_A0, 1.0) if mode == 'a' else (0.5, Q_B1)
            r = np.clip((qb - q0) / (q1 - q0), 0.0, 1.0)
            zf = self.zeta_start + (self.zeta_end - self.zeta_start) * r
            PU = min(qb, 0.5)
            P, F = self.field(PU, qb, zf, 'body', prof, shape)
            active = bool(qb - PU > 0.01 and zf > self.zeta_end + 1e-6)
            return P, dict(qb=qb, PU=PU, PB=qb, zf=zf, side='body', F=F, active=active)
        zJ = self.land['uJ']
        z0 = self.land['rampTop'] - 0.5 * self.dzeta
        if s <= S_C1:
            qb = Q_C0 * s / S_C1
            zf = z0
        elif s <= S_C2:
            r = (s - S_C1) / (S_C2 - S_C1)
            if fault == 'nonmonotone':
                r = r - 0.2 * math.sin(2 * math.pi * r)
            zf = z0 + (self.zeta_stop - z0) * r
            # the body creeps while the front runs through the tube, and grows to Q_C2 while it fills the band
            rb = float(np.clip((zf - zJ) / (self.land['bandTop'] + 0.5 * self.dzeta - zJ), 0.0, 1.0))
            qb = Q_C0 + (Q_C1 - Q_C0) * min(r * (self.zeta_stop - z0) / (zJ - z0), 1.0) + (self.Q_C2 - Q_C1) * float(smootherstep(rb))
        else:
            r = (s - S_C2) / (1.0 - S_C2)
            qb = self.Q_C2 + (1.0 - self.Q_C2) * r
            zf = self.zeta_stop
        cap = self.G_fill(qb) if fault != 'no_cap' else None
        Wf = cap[1] if cap is not None else None
        P, F = self.field(qb, 1.0, zf, 'knot', prof, shape, cap=cap)
        active = bool(z0 + 1e-9 < zf < self.zeta_stop - 1e-9)
        return P, dict(qb=qb, PU=qb, PB=1.0, zf=zf, side='knot', F=F, W_fill=Wf, active=active)

    def area(self, X):
        x, y = X[:, 0], X[:, 1]
        return abs(0.5 * np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y))

    # ---------------------------------------------------------------- per-frame checks
    def simple(self, B):
        """True when the outline has no crossing of non-adjacent edges"""
        A = B
        C = np.roll(B, -1, axis=0)
        n = len(B)
        d = C - A
        ok = True
        for i in range(n):
            j = np.arange(i + 2, n) if i > 0 else np.arange(2, n - 1)
            if len(j) == 0:
                continue
            p, r = A[i], d[i]
            q, s_ = A[j], d[j]
            rxs = r[0] * s_[:, 1] - r[1] * s_[:, 0]
            qp = q - p
            with np.errstate(divide='ignore', invalid='ignore'):
                t = (qp[:, 0] * s_[:, 1] - qp[:, 1] * s_[:, 0]) / rxs
                uu = (qp[:, 0] * r[1] - qp[:, 1] * r[0]) / rxs
            hit = (np.abs(rxs) > 1e-18) & (t > 1e-9) & (t < 1 - 1e-9) & (uu > 1e-9) & (uu < 1 - 1e-9)
            if hit.any():
                ok = False
                break
        return ok

    def principal(self, X0, X1):
        T = self.T
        E0 = np.stack([X0[T[:, 1]] - X0[T[:, 0]], X0[T[:, 2]] - X0[T[:, 0]]], -1)
        E1 = np.stack([X1[T[:, 1]] - X1[T[:, 0]], X1[T[:, 2]] - X1[T[:, 0]]], -1)
        F = E1 @ np.linalg.inv(E0)
        return np.linalg.svd(F, compute_uv=False)

    def readings(self, B, info):
        """silhouette readings of one state: width profile, waist depth, slope runs, front position"""
        O = (B[self.l0] + B[self.l1]) / 2
        out = {}
        # side chains in the current state: height above the lip midpoint, half-width
        sides = []
        for ch in (self.chainA, self.chainB):
            ch = np.array(ch)
            hh = -((B[ch] - O) @ self.ax)
            ww = np.abs((B[ch] - O) @ self.pp)
            sides.append((ch, hh, ww))
        # width profile on the common height grid above the closing top (monotone parts of each side only)
        top_h = min(s_[1].max() for s_ in sides)
        zc = self.land['rampTop']
        hc = max(float(np.interp(zc, self.zeta[s_[0]], s_[1])) for s_ in sides)
        grid = np.linspace(hc, 0.98 * top_h, 600)
        prof = []
        for ch, hh, ww in sides:
            m = np.r_[True, np.diff(hh) > 0]
            k = int(np.argmax(~m)) if not m.all() else len(m)
            prof.append(np.interp(grid, np.maximum.accumulate(hh[:k]), ww[:k]))
        Wp = prof[0] + prof[1]
        # waist: local minima of the width profile below the equator (widest level), relative to the smaller of the
        # largest widths below and above it
        ieq = int(np.argmax(Wp))
        depth, at = 0.0, None
        for k in range(1, ieq):
            if Wp[k] <= Wp[k - 1] and Wp[k] <= Wp[k + 1]:
                lo, hi = Wp[:k].max(), Wp[k:ieq + 1].max()
                d = 1.0 - Wp[k] / min(lo, hi)
                if d > depth:
                    depth, at = float(d), float(grid[k])
        out['waistDepth'] = depth
        out['waistAt_cm'] = at * 100 if at is not None else None
        # straight inclined runs above the closing top (per side, current arc), relative to the local width
        run_max = 0.0
        for ch, hh, ww in sides:
            sel = self.zeta[ch] >= zc
            P2 = np.stack([ww[sel], hh[sel]], 1)
            if len(P2) < 4:
                continue
            d = np.diff(P2, axis=0)
            ang = np.degrees(np.arctan2(d[:, 0], d[:, 1]))
            L = np.linalg.norm(d, axis=1)
            turn = np.abs(np.diff(ang))
            cur, curw = 0.0, 1.0
            for k in range(len(turn)):
                if abs(ang[k]) >= 12.0 and abs(ang[k + 1]) >= 12.0 and turn[k] < 0.5:
                    cur = (cur or L[k]) + L[k + 1]
                    curw = max(curw, 2 * P2[k + 1, 0])
                    run_max = max(run_max, cur / curw)
                else:
                    cur = 0.0
        out['slopeRunOverWidth'] = float(run_max)
        # front centre (F = 1/2 at zeta_f): height above the knot pair midpoint and the segment name
        kn = (B[self.knot[0]] + B[self.knot[1]]) / 2
        hf = []
        for ch, hh, ww in sides:
            z = self.zeta[ch]
            if z[0] <= info['zf'] <= z[-1]:
                pt = np.array([np.interp(info['zf'], z, B[ch][:, 0]), np.interp(info['zf'], z, B[ch][:, 1])])
                hf.append(float(-(pt - kn) @ self.ax))
        out['frontHeight_cm'] = float(np.mean(hf) * 100) if hf else None
        zf = info['zf']
        L = self.land
        seg = ('结口外' if zf < 0 else '结口至收口' if zf < L['closingTop'] else '收口' if zf < L['rampTop'] else '颈管' if zf < L['uJ']
               else '过渡段' if zf < L['bandTop'] else '球身下部')
        out['frontSegment'] = seg
        # front length: current arc of the chain where 0.05 < F < 0.95, over the bulged diameter (twice the largest
        # half-width on the bulged side of the front), mean of the sides
        F = info['F']
        lens, dias = [], []
        for ch, hh, ww in sides:
            f = F[ch]
            m = (f > 0.05) & (f < 0.95)
            if m.sum() >= 2:
                k = np.nonzero(m)[0]
                seg_ = np.linalg.norm(np.diff(B[ch][k[0]:k[-1] + 1], axis=0), axis=1).sum()
                # local bulged diameter: the width at the bulged end of the front (the F = 0.95 vertex)
                kb = k[0] - 1 if info['side'] == 'knot' else k[-1] + 1
                if 0 <= kb < len(ch) and f[kb] >= 0.95 and info['PB'] - info['PU'] > 0.05:
                    lens.append(seg_)
                    dias.append(2 * ww[kb])
        out['frontLength_cm'] = float(np.mean(lens) * 100) if lens else None
        out['frontLengthOverBulgeDiameter'] = float(np.mean(lens) / np.mean(dias)) if lens else None
        out['equatorWidth_cm'] = float(Wp.max() * 100)
        return out


def run(mode, K, n_s=360, fault=None):
    """control grid, area retiming and states of one timeline"""
    ss = np.linspace(0.0, 1.0, n_s)
    A = []
    for s in ss:
        P, _ = K.control(mode, s, fault)
        A.append(K.area(K.state(P)))
    A = np.array(A)
    g = (A - A[0]) / (A[-1] - A[0])
    return ss, g


def s_of_g(ss, g, gq):
    gm = np.maximum.accumulate(g)
    return float(np.interp(gq, gm, ss))


LABELS = {'a': '(a) 默认颈部柔软度', 'b': '(b) 颈部柔软度调低', 'c': '(c) 颈部柔软度很低'}


def state_name(f):
    if f < 0.02:
        return '放气'
    if f < 0.49:
        return '放气→标准 %.0f%%' % (200 * f)
    if f < 0.51:
        return '标准'
    if f < 0.985:
        return '标准→极限 %.0f%%' % (200 * (f - 0.5))
    return '极限'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True)
    ap.add_argument('--asset', default=ASSET)
    ap.add_argument('--delta-zeta', type=float, default=DZETA)
    ap.add_argument('--fault', default=None)
    ap.add_argument('--no-frames', action='store_true')
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    K = Chain(a.asset, dzeta=a.delta_zeta)
    K.init_cap()
    chk = {}
    for f, k in ((0.0, 'deflated'), (0.5, 'standard'), (1.0, 'max')):
        d = K.state(np.full(K.n, f)) - K.K[k]
        d -= d.mean(0)
        chk[k] = float(np.abs(d).max())
    assert all(v < 1e-6 for v in chk.values()), chk
    modes = ('a', 'b', 'c') if a.fault != 'v2_partition' else ('c',)
    A_D, A_M = K.area(K.K['deflated']), K.area(K.K['max'])
    nfr = int(round((HOLD0 + T_INFL + HOLD1) * FPS))
    xs = [-0.5, 0.0, 0.5][:len(modes)] if len(modes) == 3 else [0.0]
    frames, labels, prog = [], [], []
    per = {m: dict(t=[], g=[], qb=[], zf=[], frontHeight_cm=[], frontSegment=[], waistDepth=[], slopeRunOverWidth=[],
                   turnMaxDeg=[], turnExcessDeg=[], equatorWidth_cm=[], frontLength_cm=[], frontLengthOverBulgeDiameter=[]) for m in modes}
    gate = {m: dict(simple=True, orient=True, edgeMinD=1e9, edgeMaxD=0.0, triMinD=1e9, triMinDTube=1e9, triSqrtAreaMaxD=0.0,
                    timeEdgeMin=1e9, turnExcessMax=-1e9, slopeRunMax=0.0, waistMax=0.0, waistMaxAfterBand=0.0) for m in modes}
    prevB = {m: None for m in modes}
    prevP = {m: None for m in modes}
    nT = len(K.T)
    stills_t = [0.0, 0.08, 0.2, 0.32, 0.45, 0.55, 0.7, 0.85, 1.0]
    fronts = {m: [] for m in modes}
    still_frames = {int(round((HOLD0 + T_INFL * st) * FPS)) for st in stills_t}
    for i in range(nfr):
        tt = i / FPS
        t = float(np.clip((tt - HOLD0) / T_INFL, 0, 1))
        row, lab, pr = [], [], []
        for q, m in enumerate(modes):
            s = t
            P, info = K.control(m, s, a.fault)
            B = K.state(P)
            gprog = (K.area(B) - A_D) / (A_M - A_D)
            X = np.vstack([B, K.Wm @ B])
            # gates
            G = gate[m]
            ar = K.tri_area(X)
            G['orient'] &= bool(np.all(ar > 0))
            if i % 3 == 0 or t in (0.0, 1.0):
                G['simple'] &= K.simple(B)
            nx = np.roll(np.arange(K.n), -1)
            eD = np.linalg.norm(K.K['deflated'][nx] - K.K['deflated'], axis=1)
            eB = np.linalg.norm(B[nx] - B, axis=1)
            G['edgeMinD'] = min(G['edgeMinD'], float((eB / eD).min()))
            G['edgeMaxD'] = max(G['edgeMaxD'], float((eB / eD).max()))
            sv = K.principal(K.XD, X)
            G['triMinD'] = min(G['triMinD'], float(sv[~K.tube_tri, 1].min()))
            G['triMinDTube'] = min(G['triMinDTube'], float(sv[K.tube_tri, 1].min()))
            G['triSqrtAreaMaxD'] = max(G['triSqrtAreaMaxD'], float(np.sqrt(np.abs(ar / K.aD)).max()))
            if prevB[m] is not None:
                ep = np.linalg.norm(prevB[m][nx] - prevB[m], axis=1)
                G['timeEdgeMin'] = min(G['timeEdgeMin'], float((eB / ep).min()))
            prevB[m] = B
            if prevP[m] is not None:
                G['progressDropMax'] = max(G.get('progressDropMax', 0.0), float(np.max(prevP[m] - P)))
            prevP[m] = P
            tr = np.abs(K.turning(B))
            exc = float(np.max(tr[K.zone] - K.turnK[K.zone]))
            G['turnExcessMax'] = max(G['turnExcessMax'], exc)
            G['turnAbsExcess'] = max(G.get('turnAbsExcess', -1e9), float(np.max(tr[K.zone] - np.maximum(K.turnK[K.zone] + TURN_KF_TOL, TURN_ABS_DEG))))
            G['turnMax'] = max(G.get('turnMax', 0.0), float(tr[K.zone].max()))
            rd = K.readings(B, info)
            G['slopeRunMax'] = max(G['slopeRunMax'], rd['slopeRunOverWidth'])
            if m == 'c':
                # pear reading: the widest body row below the deflated equator against the wider of the body's own equator
                # at q_b and the fill width (the lower body must not bulge beyond the body)
                O_ = (B[K.l0] + B[K.l1]) / 2
                wl = np.abs((B - O_) @ K.pp)
                low = K.body_rows & (K.zeta <= K.zeta_eq)
                ref = max(K.eq_half(info['qb']), (1 + CAP_EXTRA) * K.W_B)
                G['pearRatioMax'] = max(G.get('pearRatioMax', 0.0), float(wl[low].max() / ref))
            G['waistMax'] = max(G['waistMax'], rd['waistDepth'])
            if m != 'c' or info['zf'] >= K.zeta_stop - 1e-9:
                G['waistMaxAfterBand'] = max(G['waistMaxAfterBand'], rd['waistDepth'])
            if i % 6 == 0 or i == nfr - 1:
                pm = per[m]
                pm['t'].append(t)
                pm['g'].append(float(gprog))
                pm['qb'].append(info['qb'])
                pm['zf'].append(info['zf'])
                pm['turnMaxDeg'].append(float(tr[K.zone].max()))
                pm['turnExcessDeg'].append(exc)
                for key in ('frontHeight_cm', 'frontSegment', 'waistDepth', 'slopeRunOverWidth', 'equatorWidth_cm', 'frontLength_cm',
                            'frontLengthOverBulgeDiameter'):
                    pm[key].append(rd[key] if (info['active'] or key in ('waistDepth', 'slopeRunOverWidth', 'equatorWidth_cm')) else None)
                pm.setdefault('active', []).append(info['active'])
            kn = (B[K.knot[0]] + B[K.knot[1]]) / 2
            row.append(B - kn + np.array([xs[q], 0.10]))
            fh = rd['frontHeight_cm']
            active = info['active']
            parked = m == 'c' and info['zf'] >= K.zeta_stop - 1e-9
            if parked:
                third = '颈部与过渡段 极限，球身下部随鼓起区撑开'
            elif active and fh is not None:
                third = '鼓起前沿 %s，距结口 %.1f cm' % (rd['frontSegment'], fh)
            elif m in ('a', 'b') and info['zf'] <= K.zeta_end + 1e-6:
                third = '颈部 与球身同步'
            else:
                third = '颈部 ' + state_name(float(P[K.chainA[len(K.chainA) // 8]]))
            lab.append([LABELS.get(m, m), '球身 ' + state_name(info['qb']), third])
            pr.append([float(info['qb']), float(np.median(P[K.chainA[:len(K.chainA) // 6]]))])
            if i in still_frames:
                fronts[m].append(dict(t=t, frame=i, qb=info['qb'], zf=info['zf'], frontHeight_cm=fh if active else None, frontSegment=rd['frontSegment'],
                                      active=active, parked=bool(m == 'c' and info['zf'] >= K.zeta_stop - 1e-9),
                                      B=B.tolist(), F=info['F'].tolist(), P=P.tolist()))
        frames.append(np.array(row, np.float32))
        labels.append(lab)
        prog.append(pr)
    # gates
    for m in modes:
        G = gate[m]
        G['passed'] = dict(simple=G['simple'], orient=G['orient'], edgesStretchOnly=G['edgeMinD'] >= 1.0 - EDGE_PATH_TOL,
                           edgesBelowLambdaMax=G['edgeMaxD'] <= LMAX,
                           noCorner=G['turnAbsExcess'] <= 0.0, noConeSlope=G['slopeRunMax'] <= SLOPE_RUN_MAX,
                           progressMonotone=G.get('progressDropMax', 0.0) <= 1e-9, noPear=G.get('pearRatioMax', 0.0) <= PEAR_MAX,
                           noWaist=(G['waistMaxAfterBand'] if m == 'c' else G['waistMax']) <= WAIST_MAX)
        G['allPassed'] = bool(all(G['passed'].values()))
        # reported, not gated (interior fill of the 2D model in the moving front; time monotonicity)
        G['reported'] = dict(interiorTriangleMinPrincipalOutsideTube=G['triMinD'], interiorTriangleMinPrincipalTube=G['triMinDTube'],
                             triangleSqrtAreaMax=G['triSqrtAreaMaxD'], trianglesStretchOnly=G['triMinD'] >= 1.0 - 1e-9,
                             tubeTrianglesAllowance=G['triMinDTube'] >= TUBE_STRETCH_MIN, trianglesBelowLambdaMax=G['triSqrtAreaMaxD'] <= LMAX,
                             timeEdgeMin=G['timeEdgeMin'], timeMonotone=G['timeEdgeMin'] >= 1.0 - 1e-9)
    out = dict(asset=os.path.relpath(a.asset, BASE), fault=a.fault, dzeta=K.dzeta, landmarksZeta=K.land, W_D_mm=K.W_D * 1e3,
               zetaStart=K.zeta_start, zetaStop=K.zeta_stop, zetaEnd=K.zeta_end, keyframeCheck=chk, gates=gate, perFrame=per,
               constants=dict(Q_A0=Q_A0, Q_B1=Q_B1, Q_C0=Q_C0, Q_C1=Q_C1, S_C1=S_C1, S_C2=S_C2, TURN_EXTRA_DEG=TURN_EXTRA_DEG,
                              SLOPE_RUN_MAX=SLOPE_RUN_MAX, WAIST_MAX=WAIST_MAX, TUBE_STRETCH_MIN=TUBE_STRETCH_MIN))
    with open(os.path.join(a.out, 'checks.json'), 'w') as f:
        json.dump(out, f, ensure_ascii=False, indent=1, default=float)
    with open(os.path.join(a.out, 'fronts.json'), 'w') as f:
        json.dump(dict(modes=list(modes), fronts=fronts, zeta=K.zeta.tolist(), chainA=K.chainA, chainB=K.chainB, land=K.land,
                       dzeta=K.dzeta, knot=K.knot), f, ensure_ascii=False, default=float)
    print(json.dumps({m: dict(gate[m]['passed'], allPassed=gate[m]['allPassed']) for m in modes}, ensure_ascii=False))
    print(json.dumps({m: {k: v for k, v in gate[m].items() if not isinstance(v, dict)} for m in modes}, ensure_ascii=False, default=float))
    if a.no_frames:
        return
    np.array(frames, np.float32).tofile(os.path.join(a.out, 'kin.bin'))
    t_of = lambda t: int(round((HOLD0 + T_INFL * t) * FPS))  # noqa: E731
    stills = [dict(t=t, frame=t_of(t)) for t in stills_t]
    man = dict(asset=os.path.relpath(a.asset, BASE), fps=FPS, frameCount=nfr, vertexCount=int(K.n), bodies=len(modes),
               camera=[-0.78, 0.0, 1.56, 0.86], panelX=xs, panels=[LABELS[m] for m in modes],
               title='运动学示意（关键帧插值，不是物理）：round v3，颈部链的鼓起前沿',
               caption='颈部链 = 结口、收口、颈管、过渡段、球身下部；前沿为S形（smootherstep），长约%.1f个局部放气管半径；'
                       '(a)(b)前沿从球身一侧推进，(c)从结口一侧推进；等速充气（面积线性增长）；局部充盈（P3-D2）尚未实现' % K.dzeta,
               progress=prog, labels=labels, stills=stills, keyframeCheck=chk, hold=[HOLD0, T_INFL, HOLD1])
    with open(os.path.join(a.out, 'kin.json'), 'w') as f:
        json.dump(man, f, ensure_ascii=False)
    print(nfr, 'frames ->', a.out)


if __name__ == '__main__':
    main()
