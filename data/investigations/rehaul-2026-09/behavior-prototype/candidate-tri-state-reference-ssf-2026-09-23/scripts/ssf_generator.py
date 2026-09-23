"""SSF tri-state reference generator (design doc docs/handoff/v2-tri-state-reference-ssf-design-2026-09-23.md, section 3).

max endpoint: source-divergence flow v_b = 0.5 (x - c) + sum_H grad N_H, density -(1+kappa) on the current hole polygon,
              with the knot block blended towards a similarity about k (section 0 decision 1, section 3.2).
deflated endpoint: lower-triangular map in the neck frame (section 3.3).
Everything except keyframes.deflated / keyframes.max / areaTables is copied from the normal compile (section 3.4).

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

LSTD = 4.354285714285713          # LatexLaw.calibrated lambda_std (asset chambers[].lambdaStd)
LMAX = 5.805714285714285          # LatexLaw.calibrated lambda_max (asset lambdaMax)
RHO_A = (0.985 * LMAX / LSTD) ** 2
SIGMA_B = 1.0 / LSTD

DEFAULTS = dict(rho_H=0.72, beta_J=1.5, Lb_factor=3.0, rk4_steps=240, chi_factor=1.5, sigma_n=0.98, sink=True)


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
    def __init__(self, nm, kappa, chi_factor, sink=True):
        self.nm = nm
        self.kappa = kappa
        self.sink = sink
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
        v = 0.5 * (X - self.c)
        if self.sink:
            for st, cn in self.nm.holes:
                v = v + hole_velocity(X, Pb[st:st + cn], -(1.0 + self.kappa))
        return v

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
        V = self.v_body(X, Pb)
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
    def __init__(self, nm, beta_J, Lb_factor, sigma_b, sigma_n):
        self.nm = nm
        self.sb = sigma_b
        self.sn = sigma_n
        P = nm.P
        n = nm.outer['count']
        self.O = (P[nm.lip[0]] + P[nm.lip[1]]) / 2
        u = (P[:n] - self.O) @ nm.ax
        w = (P[:n] - self.O) @ nm.pp
        r0, r1 = nm.root
        self.hwr = 0.5 * np.linalg.norm(P[r0] - P[r1])
        chains = []
        uJs = []
        for start, step in ((r0, -1), (r1, +1)):
            j = start
            ch = []
            found = False
            for _ in range(n // 4):
                j = (j + step) % n
                if abs(w[j]) >= beta_J * self.hwr:
                    uJs.append(float(u[j]))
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
        self.Lb = Lb_factor * 2 * self.hwr

    def t(self, u):
        return S((u - (self.uJ - self.Lb)) / self.Lb)

    def g(self, r):
        a1, a2 = self.a1, self.a2
        D = a2 - a1
        z = np.clip((r - a1) / D, 0, 1)
        intS = D * (z ** 3 - z ** 4 / 2) + np.maximum(r - a2, 0)
        return self.sn * r + (self.sb - self.sn) * intS

    def h(self, u):
        lo = self.uJ - self.Lb
        D = self.Lb

        def H(x):
            z = np.clip((x - lo) / D, 0, 1)
            return self.sb * x + (self.sn - self.sb) * (D * (z ** 3 - z ** 4 / 2) + np.maximum(x - self.uJ, 0))

        return H(u) - H(0.0)

    def apply(self, X):
        R = X - self.O
        u = R @ self.nm.ax
        w = R @ self.nm.pp
        t = self.t(u)
        G = np.sign(w) * ((1 - t) * self.sb * np.abs(w) + t * self.g(np.abs(w)))
        return self.O + self.h(u)[:, None] * self.nm.ax + G[:, None] * self.nm.pp


# ---------------------------------------------------------------- generation
def generate(normal_path, params=None, cache=None):
    """Returns (asset_dict, sidecar_dict, context). Raises GenerationFailure.
    cache: optional dict reused across calls by the constant sweep; the max endpoint only depends on
    (normal_path, rho_H, rk4_steps, chi_factor, sink), so it is computed once per such key."""
    p = dict(DEFAULTS)
    if params:
        p.update(params)
    nm = NormalInput(normal_path)
    rhoA = RHO_A
    s0 = math.log(rhoA)
    kappa = -math.log(p['rho_H']) / s0
    dm = NeckFrameMap(nm, p['beta_J'], p['Lb_factor'], SIGMA_B, p['sigma_n'])
    D = dm.apply(nm.P)
    flow = SourceFlow(nm, kappa, p['chi_factor'], sink=p['sink'])
    An = nm.net_area(nm.P)
    key = (normal_path, p['rho_H'], p['rk4_steps'], p['chi_factor'], p['sink'])
    if cache is not None and key in cache:
        M, kfin, s_m = cache[key]
    else:
        M0, _, _ = flow.integrate(s0, p['rk4_steps'])
        s_m = s0 + math.log(rhoA * An / nm.net_area(M0))
        M, kfin, _ = flow.integrate(s_m, p['rk4_steps'])
        if cache is not None:
            cache[key] = (M, kfin, s_m)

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
    Hn = nm.hole_areas(nm.P)
    Hm = nm.hole_areas(M)
    sidecar = dict(
        generator='ssf_generator.py', normalSource=normal_path, params=p,
        rho_A=rhoA, sigma_b=SIGMA_B, kappa=kappa, s_m0=s0, s_m=s_m,
        netRatioMax=nm.net_area(M) / An, holeRatioMax=[m / n for m, n in zip(Hm, Hn)],
        lambdaCheck=nm.lambda_check,
        knot=dict(u_k=flow.u_k, u_r=flow.u_r, h_k=flow.h_k, k0=flow.k0.tolist(), k_final=kfin.tolist(), c=flow.c.tolist()),
        neck=dict(O=dm.O.tolist(), uJ=dm.uJ, a1=dm.a1, a2=dm.a2, Lb=dm.Lb, hwr=dm.hwr, neckVertices=[int(v) for v in dm.neckv]),
    )
    ctx = dict(nm=nm, flow=flow, dm=dm, D=D, M=M, s_m=s_m, params=p)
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
    Ssym = 0.5 * (J + np.swapaxes(J, 1, 2))
    lam = np.linalg.eigvalsh(Ssym)[:, 0]
    det = np.linalg.det(J)
    i = int(np.argmin(lam))
    return dict(advectedVsMVC_max_mm=dev_max * 1e3, mappedVsMVC_deflated_mm=dev_defl * 1e3,
                passiveBoundaryVsMain_m=boundary_same,
                symDPhi=dict(grid=f'{grid_n}x{grid_n} over normal bbox +5%', fd_h_m=fd_h, lambdaMin=float(lam.min()),
                             lambdaMinAt_mm=(G[i] * 1e3).tolist(), negativeCount=int((lam <= 0).sum()), detMin=float(det.min()),
                             positiveDefinite=bool((lam > 0).all())),
                grid=G, lam=lam)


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
