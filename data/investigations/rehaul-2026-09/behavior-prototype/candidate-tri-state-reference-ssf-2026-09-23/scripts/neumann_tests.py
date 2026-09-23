"""Flow-only verification of the exterior Neumann hole flow (second-round decision 3), before it is used on assets.

Every case is a bare boundary (outer ring plus hole rings, no nozzle, no knot window, no neck frame, no mean-value
weights): all boundary vertices are advected by the same field as in ssf_generator.SourceFlow with RK4 from s = 0 to
s_m = ln(rho_A) (no net-area correction), kappa = -ln(0.72)/s_m per hole. Cases:
  * annuli q0 = 0.1 and 0.5 (q = a^2/(R^2 - a^2)) and the treble / donut equal-area annuli: the Neumann flow must
    reduce to the round-1 uniform sink (point sink outside a disc) and to the closed form a = a0 e^{-kappa s/2},
    R^2 = a0^2 e^{-kappa s} + (R0^2 - a0^2) e^s;
  * ellipse holes of aspect 2.5 and 5 in a disc, the C-shaped (non-star-shaped) hole of make_inputs.c_hole in a disc,
    two circular holes, and the treble hole inside the treble outer ring (normal keyframe of Resources/meshes).
Two realisations of the Neumann flow on the hole vertices:
  * slip='flow': the literal flow, hole vertices move with v = v_sim + tau t (tangential slip of the BEM potential);
  * slip='none': the generator default, hole vertices move with v_sim (the same normal velocity, no tangential slip),
    so every hole is an exact similar copy of itself at every s and only the outer ring and the knot feel the BEM field.
    At the continuous level the two differ only by a re-parametrisation of each hole boundary (a homeomorphism of the
    material supported in a collar of the hole), which does not change any boundary curve.
Measured per case and discretisation:
  * holeLawDev: |hole area ratio - e^{-kappa s_m}|, netRatioDev: |net ratio / e^{s_m} - 1|;
  * hole shape against a similar copy of the initial hole (hole_bem.similarity_residual): curve residual (ICP, slip
    removed) and vertex residual (includes the tangential slip), relative to sqrt(hole area); the round-1 uniform sink
    is run on the same case as the comparison;
  * Neumann residual of the BEM solve on the initial and on the final hole (L2 and max relative to max|g|, flux error);
  * div v in the material: central differences (h = 1e-5 m) of the field at 200 random material points of the initial
    geometry at least 1 mm from every boundary segment (must be 1);
convergence: RK4 steps 30/60/120/240/480 at the base resolution; hole vertex count 48/96/192 (synthetic holes) at 240
steps (slip='flow', the only realisation with a nonzero hole shape residual); BEM sub-panels 1/2/4 at 240 steps
(slip='none': outer-ring endpoint and Neumann residual). Writes results/stageA-neumann.json incrementally.

`python3 neumann_tests.py edge` (second-round review N3 and N4) writes results/stageA-neumann-edge.json:
  * edge normal-velocity check: on every hole edge, the normal component of v = 0.5 (x - c) + grad phi evaluated just
    outside the edge (offset 1e-6 x edge length, 8 Gauss points per edge) against the hole motion of decision 3,
    v_sim_j . n = [0.5 (c_j - c) - (kappa_j / 2)(x - c_j)] . n, coded here independently of hole_bem (own centroid,
    own normals, not the BEM data g); edge-averaged residual relative to max|g| (RMS gated at EDGE_RMS_TOL; the
    point values are reported, they are dominated by the polygon corners). Run on the bare cases above, an off-centre
    circular hole (c_j != c) and the normal holes of every holed generator input (c = material area centroid);
  * off-centre circle: the exact exterior field of a circular hole with this data is the point sink
    q/(2 pi) (x - c_j)/|x - c_j|^2, q = -(1 + kappa) A (48-gon: multipoles of order 48 only), compared on the outer ring
    and on circles of radius 1.5a and 3a about c_j (relative max gated at SINK_TOL);
  * red controls: F6 (Neumann data centred on c instead of c_j, i.e. g = -(1+kappa)/2 (x - c) . n) and F8 (midpoint
    collocation, outer Gauss order 1) must fail these checks;
  * multi-hole thin web (N4): two rectangular windows of share 0.377 each in a 0.4 x 0.2 m rectangle; the flow with
    the per-hole rule rho_H_eff = max(rho_H, rho_tube(f_j)) against rho_tube of the total share, outer-loop area ratio
    at s_m against the area-law prediction sum_j f_j rho_j + (1 - sum f) rho_A.
"""
import json
import math
import os
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from hole_bem import HoleSystem, sarea, similarity_residual  # noqa: E402
from ssf_generator import RHO_A, hole_velocity, NormalInput  # noqa: E402
from make_inputs import c_hole  # noqa: E402

BASE = os.path.dirname(HERE)
WT = os.path.abspath(os.path.join(BASE, '..', '..', '..', '..', '..'))
OUT = os.path.join(BASE, 'results', 'stageA-neumann.json')
S_M = math.log(RHO_A)
KAPPA = -math.log(0.72) / S_M


def ring(fun, n):
    t = np.linspace(0, 2 * np.pi, n, endpoint=False)
    return fun(t)


def circle(r, c=(0.0, 0.0)):
    return lambda t: np.stack([c[0] + r * np.cos(t), c[1] + r * np.sin(t)], 1)


def ellipse(a, b):
    return lambda t: np.stack([a * np.cos(t), b * np.sin(t)], 1)


def resample_closed(Q, n):
    """equal arc-length resampling of a closed polygon (for the C hole at several vertex counts)."""
    Qc = np.vstack([Q, Q[:1]])
    seg = np.linalg.norm(np.diff(Qc, axis=0), axis=1)
    s = np.r_[0, np.cumsum(seg)]
    t = np.linspace(0, s[-1], n, endpoint=False)
    return np.stack([np.interp(t, s, Qc[:, 0]), np.interp(t, s, Qc[:, 1])], 1)


class Case:
    def __init__(self, outer, holes, c=None):
        self.outer = np.asarray(outer, float)
        self.holes = [np.asarray(h, float) for h in holes]
        self.P = np.vstack([self.outer] + self.holes)
        self.slices = []
        st = len(self.outer)
        for h in self.holes:
            self.slices.append((st, len(h)))
            st += len(h)
        if c is None:
            # material area centroid: outer centroid weighted minus holes
            def cen(Q):
                x, y = Q[:, 0], Q[:, 1]
                xn, yn = np.roll(x, -1), np.roll(y, -1)
                cr = x * yn - xn * y
                return np.array([((x + xn) * cr).sum(), ((y + yn) * cr).sum()]) / (3 * cr.sum()), abs(0.5 * cr.sum())
            co, ao = cen(self.outer)
            num, den = co * ao, ao
            for h in self.holes:
                ch, ah = cen(h)
                num, den = num - ch * ah, den - ah
            c = num / den
        self.c = np.asarray(c, float)

    def net(self, P):
        v = abs(sarea(P[:len(self.outer)]))
        return v - sum(abs(sarea(P[st:st + cn])) for st, cn in self.slices)

    def velocity(self, P, flow, sub, slip='flow'):
        no = len(self.outer)
        if flow == 'uniform':
            V = 0.5 * (P - self.c)
            for st, cn in self.slices:
                V = V + hole_velocity(P, P[st:st + cn], -(1.0 + KAPPA))
            return V
        hs = HoleSystem([P[st:st + cn] for st, cn in self.slices], [KAPPA] * len(self.slices), self.c, sub=sub)
        V = np.empty_like(P)
        V[:no] = hs.velocity_offboundary(P[:no])
        for j, (st, cn) in enumerate(self.slices):
            V[st:st + cn] = hs.hole_vertex_velocity(j)[0] if slip == 'flow' else hs.v_sim(j, P[st:st + cn])
        return V

    def run(self, flow='neumann', steps=240, sub=1, slip='flow'):
        P = self.P.copy()
        h = S_M / steps
        for _ in range(steps):
            k1 = self.velocity(P, flow, sub, slip)
            k2 = self.velocity(P + 0.5 * h * k1, flow, sub, slip)
            k3 = self.velocity(P + 0.5 * h * k2, flow, sub, slip)
            k4 = self.velocity(P + h * k3, flow, sub, slip)
            P = P + h / 6 * (k1 + 2 * k2 + 2 * k3 + k4)
        return P

    def measure(self, P, flow, sub):
        out = dict(netRatioDev=float(abs(self.net(P) / self.net(self.P) / math.exp(S_M) - 1)), holes=[])
        law = math.exp(-KAPPA * S_M)
        for st, cn in self.slices:
            H0, H1 = self.P[st:st + cn], P[st:st + cn]
            r = abs(sarea(H1)) / abs(sarea(H0))
            sim = similarity_residual(H0, H1)
            out['holes'].append(dict(holeRatio=r, holeLawDev=abs(r - law), curveRms=sim['curveRms'], curveMax=sim['curveMax'],
                                     vertexRms=sim['vertexRms'], vertexMax=sim['vertexMax'], simScale=sim['scale'],
                                     aspect0=aspect(H0), aspect1=aspect(H1)))
        if flow == 'neumann':
            for lab, Q in (('initial', self.P), ('final', P)):
                hs = HoleSystem([Q[st:st + cn] for st, cn in self.slices], [KAPPA] * len(self.slices), self.c, sub=sub)
                out['neumann_' + lab] = hs.neumann_residual()
        return out

    def divergence(self, flow, sub, npts=200, seed=0, fd=1e-5):
        rng = np.random.default_rng(seed)
        lo, hi = self.outer.min(0), self.outer.max(0)
        pts = []
        from matplotlib.path import Path
        po = Path(self.outer)
        ph = [Path(h) for h in self.holes]
        while len(pts) < npts:
            x = lo + (hi - lo) * rng.random(2)
            if not po.contains_point(x):
                continue
            # at least 1 mm from every boundary segment: the single layer is exactly harmonic off the boundary, the test
            # only checks the implementation, and closer points measure the finite-difference error of the log kernel
            d = min(seg_dist(x, Q) for Q in [self.outer] + self.holes)
            if any(p.contains_point(x) for p in ph) or d < 1e-3:
                continue
            pts.append(x)
        X = np.array(pts)
        hs = HoleSystem([self.P[st:st + cn] for st, cn in self.slices], [KAPPA] * len(self.slices), self.c, sub=sub)
        f = (lambda Y: hs.velocity_offboundary(Y)) if flow == 'neumann' else \
            (lambda Y: 0.5 * (Y - self.c) + sum(hole_velocity(Y, self.P[st:st + cn], -(1.0 + KAPPA)) for st, cn in self.slices))
        ex, ey = np.array([fd, 0]), np.array([0, fd])
        div = (f(X + ex)[:, 0] - f(X - ex)[:, 0] + f(X + ey)[:, 1] - f(X - ey)[:, 1]) / (2 * fd)
        return dict(points=npts, maxAbsDev=float(np.max(np.abs(div - 1))), meanDev=float(np.mean(div - 1)))


def seg_dist(x, Q):
    A_, B_ = Q, np.roll(Q, -1, 0)
    AB = B_ - A_
    t = np.clip(((x - A_) * AB).sum(1) / np.maximum((AB * AB).sum(1), 1e-300), 0, 1)
    return float(np.min(np.linalg.norm(A_ + t[:, None] * AB - x, axis=1)))


def aspect(H):
    """long/short axis ratio of the area second-moment tensor of polygon H (shape, not vertex distribution)."""
    x, y = H[:, 0], H[:, 1]
    xn, yn = np.roll(x, -1), np.roll(y, -1)
    cr = x * yn - xn * y
    A2 = cr.sum()
    cx, cy = ((x + xn) * cr).sum() / (3 * A2), ((y + yn) * cr).sum() / (3 * A2)
    a = A2 / 2
    Ixx = ((x * x + x * xn + xn * xn) * cr).sum() / 12.0 / a - cx * cx
    Iyy = ((y * y + y * yn + yn * yn) * cr).sum() / 12.0 / a - cy * cy
    Ixy = ((x * yn + 2 * x * y + 2 * xn * yn + xn * y) * cr).sum() / 24.0 / a - cx * cy
    ev = np.linalg.eigvalsh(np.array([[Ixx, Ixy], [Ixy, Iyy]]))
    if ev[0] <= 0 or a <= 0:
        return float('nan')     # self-intersecting polygon (the literal slip flow can produce one)
    return float(math.sqrt(ev[1] / ev[0]))


def annulus_closed_form(R0, a0):
    a = a0 * math.exp(-KAPPA * S_M / 2)
    R = math.sqrt(a0 * a0 * math.exp(-KAPPA * S_M) + (R0 * R0 - a0 * a0) * math.exp(S_M))
    return a, R


def cases(nh):
    R = 0.15
    out = {}
    for q in (0.1, 0.5):
        a0 = R * math.sqrt(q / (1 + q))
        out[f'annulus-q{q}'] = (Case(ring(circle(R), 192), [ring(circle(a0), nh)[::-1]], c=(0, 0)), dict(R0=R, a0=a0))
    for sh in ('treble', 'donut'):
        nm = NormalInput(os.path.join(WT, 'Resources', 'meshes', sh + '.balloonmesh'))
        Ao = abs(sarea(nm.P[:nm.outer['count']]))
        Ah = sum(nm.hole_areas(nm.P))
        R0, a0 = math.sqrt(Ao / math.pi), math.sqrt(Ah / math.pi)
        out[f'annulus-{sh}-equal-area'] = (Case(ring(circle(R0), 192), [ring(circle(a0), nh)[::-1]], c=(0, 0)), dict(R0=R0, a0=a0))
    out['ellipse-2.5'] = (Case(ring(circle(R), 192), [ring(ellipse(0.25 * R, 0.10 * R), nh)[::-1]]), None)
    out['ellipse-5'] = (Case(ring(circle(R), 192), [ring(ellipse(0.35 * R, 0.07 * R), nh)[::-1]]), None)
    out['C-hole'] = (Case(ring(circle(R), 192), [resample_closed(c_hole(0.50 * R, 0.28 * R, 80.0) * 1.0, nh)[::-1]]), None)
    out['two-holes'] = (Case(ring(circle(R), 192), [ring(circle(0.2 * R, (-0.45 * R, 0.1 * R)), nh)[::-1],
                                                    ring(circle(0.2 * R, (0.45 * R, 0.1 * R)), nh)[::-1]]), None)
    return out


def treble_case():
    nm = NormalInput(os.path.join(WT, 'Resources', 'meshes', 'treble.balloonmesh'))
    o = nm.outer
    holes = [nm.P[st:st + cn] for st, cn in nm.holes]
    return Case(nm.P[o['start']:o['start'] + o['count']], holes)


def save(obj):
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, 'w') as f:
        json.dump(obj, f, indent=1, default=float)


def main():
    res = dict(task='TSR-SSF-R2-2026-09-23 Neumann flow verification', started=time.strftime('%Y-%m-%d %H:%M:%S'), s_m=S_M,
               kappa=KAPPA, rho_A=RHO_A, cases={})
    if len(sys.argv) > 1 and sys.argv[1] == 'resume' and os.path.exists(OUT):
        res = json.load(open(OUT))          # keep finished cases (the file is written after every case)
        res['resumed'] = time.strftime('%Y-%m-%d %H:%M:%S')
    base = cases(48)
    base['treble-hole-in-treble'] = (treble_case(), None)
    for name, (cs, ann) in base.items():
        if name in res['cases']:
            continue
        t0 = time.time()
        e = dict()
        Pn = cs.run('neumann', 240, 1, 'flow')
        P0 = cs.run('neumann', 240, 1, 'none')
        Pu = cs.run('uniform', 240, 1)
        e['neumannFlow'] = cs.measure(Pn, 'neumann', 1)
        e['neumannNoSlip'] = cs.measure(P0, 'neumann', 1)
        e['uniform'] = cs.measure(Pu, 'uniform', 1)
        no = len(cs.outer)
        e['outerRingDiff_mm'] = dict(flowVsNoSlip=float(np.max(np.linalg.norm(Pn[:no] - P0[:no], axis=1)) * 1e3),
                                     noSlipVsUniform=float(np.max(np.linalg.norm(P0[:no] - Pu[:no], axis=1)) * 1e3))
        e['div'] = dict(neumann=cs.divergence('neumann', 1), uniform=cs.divergence('uniform', 1))
        if ann:
            a, R = annulus_closed_form(ann['R0'], ann['a0'])
            e['closedForm'] = dict(a=a, R=R)
            for lab, P in (('neumannFlow', Pn), ('neumannNoSlip', P0), ('uniform', Pu)):
                e['closedForm'][lab] = dict(holeRadiusRelErr=float(np.linalg.norm(P[no:], axis=1).mean() / a - 1),
                                            outerRadiusRelErr=float(np.linalg.norm(P[:no], axis=1).mean() / R - 1))
        # RK4 convergence (reference 960 steps), both realisations
        e['rk4'] = {}
        for slip, Pb in (('flow', Pn), ('none', P0)):
            ref = cs.run('neumann', 960, 1, slip)
            e['rk4'][slip] = {}
            for st in (30, 60, 120, 240, 480):
                P = Pb if st == 240 else cs.run('neumann', st, 1, slip)
                m = cs.measure(P, 'neumann', 1)
                e['rk4'][slip][st] = dict(endpointDiffVs960_mm=float(np.max(np.linalg.norm(P - ref, axis=1)) * 1e3),
                                          curveMax=[h['curveMax'] for h in m['holes']], holeLawDev=[h['holeLawDev'] for h in m['holes']])
        # BEM sub-panel convergence (generator realisation)
        e['sub'] = {}
        Psub = {1: P0}
        for sb in (1, 2, 4):
            P = Psub.setdefault(sb, cs.run('neumann', 240, sb, 'none'))
            m = cs.measure(P, 'neumann', sb)
            e['sub'][sb] = dict(neumannInitial=m['neumann_initial'], neumannFinal=m['neumann_final'],
                                outerRingDiffVsSub1_mm=float(np.max(np.linalg.norm(P[:no] - P0[:no], axis=1)) * 1e3),
                                netRatioDev=m['netRatioDev'])
        # sub-panel 8 reference for the single-hole non-annulus cases (768 panels for two holes would take about 10 min per run)
        if not name.startswith('annulus') and len(cs.slices) == 1:
            P8 = cs.run('neumann', 240, 8, 'none')
            for sb in (1, 2, 4):
                P = Psub[sb]
                e['sub'][sb]['outerRingDiffVsSub8_mm'] = float(np.max(np.linalg.norm(P[:no] - P8[:no], axis=1)) * 1e3)
        e['seconds'] = time.time() - t0
        res['cases'][name] = e
        hn, h0, hu = e['neumannFlow']['holes'][0], e['neumannNoSlip']['holes'][0], e['uniform']['holes'][0]
        print(f"{name:26s} flow curve {hn['curveMax']:.2e} vtx {hn['vertexRms']:.2e} | noslip curve {h0['curveMax']:.1e} law {h0['holeLawDev']:.1e} "
              f"| unif curve {hu['curveMax']:.2e} asp {hu['aspect0']:.2f}->{hu['aspect1']:.2f} | outer {e['outerRingDiff_mm']} | div {e['div']['neumann']['maxAbsDev']:.1e} "
              f"| {e['seconds']:.0f}s", flush=True)
        save(res)
    # vertex-count convergence on the synthetic holes (the asset holes have a fixed vertex count)
    res.setdefault('vertexCount', {})
    for nh in (48, 96, 192):
        for name, (cs, ann) in cases(nh).items():
            if str(nh) in res['vertexCount'].get(name, {}) or nh in res['vertexCount'].get(name, {}):
                continue
            if name.startswith('annulus-q0.5') or name.startswith('annulus-treble') or name.startswith('annulus-donut'):
                continue
            P = cs.run('neumann', 240, 1, 'flow')
            try:
                with np.errstate(all='ignore'):
                    m = cs.measure(P, 'neumann', 1)
            except (ValueError, np.linalg.LinAlgError) as err:
                # the literal slip flow at this vertex count and 240 steps left a self-intersecting hole polygon
                res['vertexCount'].setdefault(name, {})[nh] = dict(measureFailed=str(err),
                                                                   selfIntersecting=True)
                print('vertexCount', nh, name, 'measure failed', err, flush=True)
                save(res)
                continue
            res['vertexCount'].setdefault(name, {})[nh] = dict(curveMax=[h['curveMax'] for h in m['holes']],
                                                               curveRms=[h['curveRms'] for h in m['holes']],
                                                               vertexRms=[h['vertexRms'] for h in m['holes']],
                                                               holeLawDev=[h['holeLawDev'] for h in m['holes']],
                                                               neumannFinalL2=m['neumann_final']['relL2'], netRatioDev=m['netRatioDev'])
            print('vertexCount', nh, name, res['vertexCount'][name][nh]['curveMax'], flush=True)
            save(res)
    res['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    save(res)


EDGE_RMS_TOL = 1e-2
SINK_TOL = 1e-3
EDGE_OUT = os.path.join(BASE, 'results', 'stageA-neumann-edge.json')


class HoleSystemF6(HoleSystem):
    """red control F6: Neumann data centred on the body centre c instead of the hole centroid c_j."""

    def __init__(self, holes, kappa, c, sub=1, gauss=16):
        super().__init__(holes, kappa, c, sub, gauss)
        kap = np.array([self.kappa[j] for j in self.owner])
        self.g = -(1.0 + kap) / 2.0 * np.einsum('ij,ij->i', self.mid - self.c, self.n)
        self.sigma = np.linalg.solve(0.5 * np.eye(len(self.g)) + self.K, self.g)


def hole_system_f8(holes, kappa, c, sub=1):
    """red control F8: midpoint collocation (outer Gauss order 1) instead of the 16-point Galerkin projection."""
    return HoleSystem(holes, kappa, c, sub=sub, gauss=1)


def _own_centroid(Q):
    x, y = Q[:, 0], Q[:, 1]
    xn, yn = np.roll(x, -1), np.roll(y, -1)
    cr = x * yn - xn * y
    return np.array([((x + xn) * cr).sum(), ((y + yn) * cr).sum()]) / (3.0 * cr.sum())


def edge_check(holes, kappas, c, make=HoleSystem, npts=8, eps_rel=1e-6):
    """edge-averaged residual of (0.5 (x - c) + grad phi) . n just outside each hole edge against v_sim_j . n."""
    c = np.asarray(c, float)
    hs = make(holes, kappas, c)
    xq, wq = np.polynomial.legendre.leggauss(npts)
    xq, wq = 0.5 * (xq + 1.0), 0.5 * wq
    avg, pts, gmax = [], [], 0.0
    for j, H in enumerate(holes):
        H = np.asarray(H, float)
        cj = _own_centroid(H)
        Hn = np.roll(H, -1, 0)
        d = Hn - H
        L = np.linalg.norm(d, axis=1)
        orient = 1.0 if np.sum(H[:, 0] * Hn[:, 1] - Hn[:, 0] * H[:, 1]) > 0 else -1.0
        n = orient * np.stack([d[:, 1], -d[:, 0]], 1) / L[:, None]      # out of the hole, into the material
        res = np.zeros((len(H), npts))
        for q, x_ in enumerate(xq):
            X = H + x_ * d
            Xo = X + (eps_rel * L)[:, None] * n
            V = 0.5 * (Xo - c) + hs.grad_phi(Xo)
            target = 0.5 * (cj - c)[None, :] - 0.5 * kappas[j] * (X - cj)
            res[:, q] = np.einsum('ij,ij->i', V - target, n)
            gmax = max(gmax, float(np.max(np.abs((1.0 + kappas[j]) / 2.0 * np.einsum('ij,ij->i', X - cj, n)))))
        avg.append(res @ wq)
        pts.append(res.ravel())
    avg, pts = np.concatenate(avg), np.concatenate(pts)
    rms = float(np.sqrt(np.mean(avg ** 2)) / gmax)
    return dict(edgeAvgRelRms=rms, edgeAvgRelMax=float(np.abs(avg).max() / gmax), pointRelRms=float(np.sqrt(np.mean(pts ** 2)) / gmax),
                pointRelMax=float(np.abs(pts).max() / gmax), passed=bool(rms <= EDGE_RMS_TOL))


def asset_hole_case(path):
    """normal holes of a generator input and its material area centroid (boundary plus mean-value interior, recomputed)."""
    nm = NormalInput(path)
    X = nm.Xn
    T = nm.tris
    ar = 0.5 * ((X[T[:, 1], 0] - X[T[:, 0], 0]) * (X[T[:, 2], 1] - X[T[:, 0], 1])
                - (X[T[:, 1], 1] - X[T[:, 0], 1]) * (X[T[:, 2], 0] - X[T[:, 0], 0]))
    c = ((X[T[:, 0]] + X[T[:, 1]] + X[T[:, 2]]) / 3.0 * ar[:, None]).sum(0) / ar.sum()
    return [nm.P[st:st + cn] for st, cn in nm.holes], c, nm


def main_edge():
    global KAPPA        # Case.velocity reads the module constant; the multi-hole case sets it per rule and restores it
    from ssf_generator import rho_tube
    res = dict(task='TSR-SSF-R2-2026-09-23 review fixes: Neumann edge and point-sink checks', started=time.strftime('%Y-%m-%d %H:%M:%S'),
               kappa=KAPPA, edgeRmsTol=EDGE_RMS_TOL, sinkTol=SINK_TOL, edge={})
    variants = (('correct', HoleSystem), ('F6_dataAboutC', HoleSystemF6), ('F8_collocation', hole_system_f8))
    R = 0.15
    a = 0.2 * R
    oc = Case(ring(circle(R), 192), [ring(circle(a, (0.45 * R, 0.1 * R)), 48)[::-1]])
    base = cases(48)
    base['treble-hole-in-treble'] = (treble_case(), None)
    base['offcentre-circle'] = (oc, None)
    for name, (cs, _) in base.items():
        res['edge'][name] = dict(kind='bare', centroidOffset_mm=[float(np.linalg.norm(_own_centroid(h) - cs.c) * 1e3) for h in cs.holes],
                                 **{lab: edge_check(cs.holes, [KAPPA] * len(cs.holes), cs.c, mk) for lab, mk in variants})
    comp = os.path.join(BASE, 'inputs', 'compiled')
    assets = [(n, os.path.join(WT, 'Resources', 'meshes', n + '.balloonmesh')) for n in ('treble', 'donut')] + \
             [(n, os.path.join(comp, n + '.balloonmesh')) for n in ('new-glasses', 'syn-chole', 'syn-ellhole25', 'syn-ellhole5',
                                                                     'syn-offcentre', 'syn-thinring')]
    for name, path in assets:
        holes, c, nm = asset_hole_case(path)
        Ao = abs(sarea(nm.P[:nm.outer['count']]))
        kap = [-math.log(max(0.72, rho_tube(abs(sarea(h)) / Ao, RHO_A))) / S_M for h in holes]
        res['edge'][name] = dict(kind='generator input (normal)', centroidOffset_mm=[float(np.linalg.norm(_own_centroid(h) - c) * 1e3) for h in holes],
                                 **{lab: edge_check(holes, kap, c, mk) for lab, mk in variants})
    for name, e in res['edge'].items():
        print(f"{name:26s} " + ' | '.join(f"{lab} {e[lab]['edgeAvgRelRms']:.2e} {'ok' if e[lab]['passed'] else 'FAIL'}" for lab, _ in variants), flush=True)
    # off-centre circle: point sink
    H = oc.holes[0]
    Ap = abs(sarea(H))
    cjp = _own_centroid(H)
    q = -(1.0 + KAPPA) * Ap
    th = np.linspace(0, 2 * np.pi, 96, endpoint=False)
    pts = np.vstack([oc.outer] + [cjp + r * np.stack([np.cos(th), np.sin(th)], 1) for r in (1.5 * a, 3 * a)])
    exact = q / (2 * np.pi) * (pts - cjp) / np.sum((pts - cjp) ** 2, 1)[:, None]
    res['pointSink'] = dict(holeCentre=cjp.tolist(), bodyCentre=oc.c.tolist(), centroidOffset_mm=float(np.linalg.norm(cjp - oc.c) * 1e3))
    for lab, mk in variants:
        g = mk(oc.holes, [KAPPA], oc.c).grad_phi(pts)
        rel = float(np.max(np.linalg.norm(g - exact, axis=1)) / np.max(np.linalg.norm(exact, axis=1)))
        res['pointSink'][lab] = dict(relMax=rel, passed=bool(rel <= SINK_TOL))
        print('point sink', lab, rel, flush=True)
    # multi-hole thin web (N4)
    def rect(x0, x1, y0, y1, n):
        per = 2 * ((x1 - x0) + (y1 - y0))
        t = np.linspace(0, per, n, endpoint=False)
        out = []
        for s_ in t:
            if s_ < x1 - x0:
                out.append((x0 + s_, y0))
            elif s_ < (x1 - x0) + (y1 - y0):
                out.append((x1, y0 + s_ - (x1 - x0)))
            elif s_ < 2 * (x1 - x0) + (y1 - y0):
                out.append((x1 - (s_ - (x1 - x0) - (y1 - y0)), y1))
            else:
                out.append((x0, y1 - (s_ - 2 * (x1 - x0) - (y1 - y0))))
        return np.array(out)
    outer = rect(-0.2, 0.2, -0.1, 0.1, 240)
    holes = [rect(-0.192, -0.008, -0.082, 0.082, 48)[::-1], rect(0.008, 0.192, -0.082, 0.082, 48)[::-1]]
    Ao = abs(sarea(outer))
    fs = [abs(sarea(h)) / Ao for h in holes]
    mh = dict(holeShare=fs, totalShare=sum(fs), rhoTubePerHole=[rho_tube(f, RHO_A) for f in fs], rhoTubeTotal=rho_tube(sum(fs), RHO_A))
    k_saved = KAPPA
    for lab, rhos in (('perHole', [max(0.72, rho_tube(f, RHO_A)) for f in fs]), ('totalShare', [max(0.72, rho_tube(sum(fs), RHO_A))] * 2)):
        cs = Case(outer, holes)
        assert abs(rhos[0] - rhos[1]) < 1e-15
        KAPPA = -math.log(rhos[0]) / S_M
        try:
            P = cs.run('neumann', 240, 1, 'none')
        finally:
            KAPPA = k_saved
        no = len(outer)
        gap = min(seg_dist(p, Q) for Q in [P[st:st + cn] for st, cn in cs.slices] for p in P[:no])
        mh[lab] = dict(rhoHEff=rhos, outerLoopAreaRatio=float(abs(sarea(P[:no])) / Ao),
                       predicted=float(sum(f * r for f, r in zip(fs, rhos)) + (1 - sum(fs)) * RHO_A),
                       holeRatios=[float(abs(sarea(P[st:st + cn])) / abs(sarea(h))) for (st, cn), h in zip(cs.slices, holes)],
                       netRatio=float(cs.net(P) / cs.net(cs.P)), minOuterToHoleVertexGap_mm=float(gap * 1e3))
        print('multi-hole', lab, mh[lab], flush=True)
    res['multiHoleThinWeb'] = mh
    res['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    with open(EDGE_OUT, 'w') as f:
        json.dump(res, f, indent=1, default=float)


if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == 'edge':
        main_edge()
    else:
        main()
