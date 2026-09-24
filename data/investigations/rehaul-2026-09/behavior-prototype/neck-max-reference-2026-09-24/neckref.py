"""Shared helpers for the Q67 neck max-reference checks (task NECK-MAX-REF-2026-09-24).

Only reads assets; never writes Resources/. Units: metres internally, mm in reports.
Asset sets:
  legacy  Resources/meshes/<shape>.balloonmesh (1.x keyframes, the ones the 2.x data prototype loads today)
  ssf     candidate-tri-state-reference-ssf-2026-09-23/generated-assets/<shape>.balloonmesh (decision 274, round 2)
The neck frame (O, axis, u_J, L_b, a1, u_r, L_k, neck vertex set) is taken from the SSF sidecar of the same shape;
the standard keyframe of both sets is bitwise identical, so the frame applies to both.
"""
import json
import math
import os
import sys

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..', '..', '..'))
BP = os.path.join(ROOT, 'data/investigations/rehaul-2026-09/behavior-prototype')
SSF_DIR = os.path.join(BP, 'candidate-tri-state-reference-ssf-2026-09-23')
GEN = os.path.join(SSF_DIR, 'generated-assets')
LEGACY = os.path.join(ROOT, 'Resources/meshes')
sys.path.insert(0, os.path.join(SSF_DIR, 'scripts'))

SHAPES = ['round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie', 'donut']
LSTD = 4.354285714285713
LMAX = 5.805714285714285
LREF = 0.985 * LMAX          # SSF rho_A = (LREF / LSTD)^2: body stretch of the existing max relative to deflated
S_BODY = LREF / LSTD         # 1.31345, body similarity factor normal -> max
NOTES_STEM_MM = 100.0        # notes: boundary edges whose inward chord is narrower than this are stems/beam


def load(path):
    with open(path) as f:
        return json.load(f)


def kf(a, name):
    return np.array([[p['x'], p['y']] for p in a['keyframes'][name]], dtype=float)


def sarea(Q):
    x, y = Q[:, 0], Q[:, 1]
    return 0.5 * float(np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y))


class Shape:
    def __init__(self, shape, aset):
        self.shape = shape
        self.aset = aset
        self.a = load(os.path.join(LEGACY if aset == 'legacy' else GEN, shape + '.balloonmesh'))
        self.sc = load(os.path.join(GEN, shape + '.ssf.json'))
        a = self.a
        self.D, self.N, self.M = kf(a, 'deflated'), kf(a, 'standard'), kf(a, 'max')
        self.nb = a['vertexCount']
        self.loops = a['loops']
        self.outer = [L for L in self.loops if L['kind'] == 'outer'][0]
        self.holes = [(L['start'], L['count']) for L in self.loops if L['kind'] == 'hole']
        W = a['interior']['meanValueWeights']
        self.Wm = np.zeros((len(W), self.nb))
        for i, m in enumerate(W):
            self.Wm[i, m['indices']] = m['weights']
        self.tris = np.array(a['interior']['triangles'], dtype=int)
        self.lips = a['nozzle']['lips']
        self.knot = a['nozzle']['knot']
        noz = [t for t in a['throats'] if t['isNozzle']][0]
        self.root = (noz['vertexIDs'][0], noz['vertexIDs'][-1])
        ax = np.array([a['nozzle']['axis']['x'], a['nozzle']['axis']['y']], dtype=float)
        self.ax = ax / np.linalg.norm(ax)
        self.pp = np.array([-self.ax[1], self.ax[0]])
        nk = self.sc['neck']
        self.O = np.array(nk['O'])
        self.uJ, self.Lb, self.a1, self.a2 = nk['uJ'], nk['Lb'], nk['a1'], nk['a2']
        self.u_r, self.Lk = nk['u_r'], nk['Lk']
        self.neckv = set(nk['neckVertices'])
        self.ears = [set(t['vertexIDs']) for t in a['throats'] if not t['isNozzle']]
        self.unstretched = np.array(a['unstretchedEdgeLength'], dtype=float) if 'unstretchedEdgeLength' in a else None
        self._classify()

    # ------------------------------------------------------------ geometry helpers
    def full(self, B):
        """Boundary plus mean-value interior points (the Kernel replay path)."""
        return np.vstack([B, self.Wm @ B])

    def net_area(self, B):
        s, c = self.outer['start'], self.outer['count']
        return abs(sarea(B[s:s + c])) - sum(abs(sarea(B[h0:h0 + hc])) for h0, hc in self.holes)

    def edges(self):
        out = []
        for L in self.loops:
            s, c = L['start'], L['count']
            for k in range(c):
                out.append((s + k, s + (k + 1) % c, L['kind']))
        return out

    def uw(self, X):
        R = X - self.O
        return R @ self.ax, R @ self.pp

    def local_width(self, i, j):
        """Inward chord length from the midpoint of outer edge (i, j) in the normal state."""
        s, c = self.outer['start'], self.outer['count']
        B = self.N[s:s + c]
        ar = sarea(B)
        m = (self.N[i] + self.N[j]) / 2
        t = self.N[j] - self.N[i]
        t = t / np.linalg.norm(t)
        nin = np.array([-t[1], t[0]]) if ar > 0 else np.array([t[1], -t[0]])
        best = math.inf
        for k in range(c):
            p, q = B[k], B[(k + 1) % c]
            d = q - p
            Mx = np.array([nin, -d]).T
            if abs(np.linalg.det(Mx)) < 1e-14:
                continue
            tt, ss = np.linalg.solve(Mx, p - m)
            if tt > 1e-6 and 0 <= ss <= 1:
                best = min(best, tt)
        return best

    def _classify(self):
        tail_set = {self.lips[0], self.lips[1], self.knot[0], self.knot[1]}
        collar = {frozenset((self.root[0], self.knot[0])), frozenset((self.root[1], self.knot[1]))}
        self.ecls = []
        for (i, j, kind) in self.edges():
            if kind == 'hole':
                c = 'hole'
            elif i in tail_set and j in tail_set:
                c = 'tail'
            elif frozenset((i, j)) in collar:
                c = 'collar'
            elif i in self.neckv and j in self.neckv:
                u, w = self.uw(((self.N[i] + self.N[j]) / 2)[None, :])
                c = 'ramp' if u[0] > self.u_r - self.Lk else 'neck'
            else:
                u, w = self.uw(((self.N[i] + self.N[j]) / 2)[None, :])
                if u[0] > self.u_r - self.Lk and abs(w[0]) <= self.a2:
                    c = 'ramp'
                elif self.uJ - self.Lb < u[0] and abs(w[0]) <= self.a2:
                    c = 'band'
                elif any(i in e and j in e for e in self.ears):
                    c = 'ear'
                elif self.shape == 'notes' and self.local_width(i, j) * 1e3 < NOTES_STEM_MM:
                    c = 'stem'
                else:
                    c = 'body'
            self.ecls.append((i, j, c))

    def tri_classes(self):
        if hasattr(self, '_tcls'):
            return self._tcls
        XN = self.full(self.N)
        T = self.tris
        cen = (XN[T[:, 0]] + XN[T[:, 1]] + XN[T[:, 2]]) / 3
        u, w = self.uw(cen)
        cls = []
        for k in range(len(T)):
            if u[k] >= self.u_r:
                c = 'tie'
            elif u[k] > self.u_r - self.Lk and abs(w[k]) <= self.a2:
                c = 'ramp'
            elif u[k] >= self.uJ and abs(w[k]) <= self.a2:
                c = 'neck'
            elif u[k] > self.uJ - self.Lb and abs(w[k]) <= self.a2:
                c = 'band'
            else:
                c = 'body'
            cls.append(c)
        self._tcls = cls
        return cls

    def tri_area_stretch(self, X, ref):
        """Per-class area stretch sqrt(sum A(X) / sum A(ref)) over interior triangles, and per-triangle min/max."""
        XA, XR = self.full(X), self.full(ref)
        T = self.tris

        def ar(P):
            a, b, c = P[T[:, 0]], P[T[:, 1]], P[T[:, 2]]
            return 0.5 * ((b - a)[:, 0] * (c - a)[:, 1] - (b - a)[:, 1] * (c - a)[:, 0])
        A, R = ar(XA), ar(XR)
        out = {}
        for c in set(self.tri_classes()):
            idx = [k for k, cc in enumerate(self.tri_classes()) if cc == c]
            r = np.sqrt(A[idx] / R[idx])
            out[c] = dict(n=len(idx), weighted=float(np.sqrt(A[idx].sum() / R[idx].sum())), min=float(r.min()), max=float(r.max()))
        return out

    def turning(self, X):
        """Exterior turning angle (rad) at every outer-loop vertex."""
        s, c = self.outer['start'], self.outer['count']
        B = X[s:s + c]
        a = B - np.roll(B, 1, axis=0)
        b = np.roll(B, -1, axis=0) - B
        return np.arctan2(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0], (a * b).sum(1))

    def edge_stretch(self, X, ref):
        """Per-class stretch of boundary edges X vs ref: length-weighted ratio, min, median, max."""
        res = {}
        for (i, j, c) in self.ecls:
            l = np.linalg.norm(X[j] - X[i])
            l0 = np.linalg.norm(ref[j] - ref[i])
            res.setdefault(c, []).append((l, l0))
        out = {}
        for c, v in res.items():
            v = np.array(v)
            r = v[:, 0] / v[:, 1]
            out[c] = dict(n=len(r), weighted=float(v[:, 0].sum() / v[:, 1].sum()), min=float(r.min()),
                          median=float(np.median(r)), max=float(r.max()))
        return out

    def body_similarity(self, X, Y):
        """Umeyama similarity Y ~ s R X + t fitted on body-class boundary vertices; returns s, rms (m)."""
        ids = sorted({i for (i, j, c) in self.ecls if c in ('body', 'ear', 'stem')} |
                     {j for (i, j, c) in self.ecls if c in ('body', 'ear', 'stem')})
        A, B = X[ids], Y[ids]
        ca, cb = A.mean(0), B.mean(0)
        a, b = A - ca, B - cb
        za = a[:, 0] + 1j * a[:, 1]
        zb = b[:, 0] + 1j * b[:, 1]
        k = np.vdot(za, zb) / np.vdot(za, za)
        pred = cb + np.c_[(k * za).real, (k * za).imag]
        rms = float(np.sqrt(np.mean(np.sum((pred - B) ** 2, 1))))
        return float(abs(k)), rms, (ca, cb, k)

    # ------------------------------------------------------------ neck metrics
    def neck_main(self, X):
        """1.x scripts/dev/neck_main.swift neckGeometry: stations j=(lipA-j, lipB+j), midline polyline from the lip."""
        n = self.outer['count']
        la, lb = self.lips

        def st(j):
            return ((la - j) % n, (lb + j) % n)

        def mid(j):
            a, b = st(j)
            return (X[a] + X[b]) / 2

        lengths, widths = {}, {}
        run, prev = 0.0, mid(0)
        for j in range(1, 9):
            m = mid(j)
            run += np.linalg.norm(m - prev)
            prev = m
            a, b = st(j)
            lengths[j] = run
            widths[j] = float(np.linalg.norm(X[a] - X[b]))
        return dict(C=lengths, W=widths)

    def upper_neck_domain(self):
        """269 root->shoulder domain (candidate-face-only-neck-2026-09-23 domain-*.json口径): inward axis = -nozzle.axis,
        arcs from the root pair away from the nozzle, shoulder = first axial level whose width is twice the root width,
        sections at 25/50/75% as fixed material points (edge, weight) on the normal state."""
        n = self.outer['count']
        P = self.N
        r0, r1 = self.root            # r0 = 93 (left arc goes 92, 91, ...), r1 = 2 (right arc goes 3, 4, ...)
        inward = -self.ax
        rm = (P[r0] + P[r1]) / 2
        wroot = float(np.linalg.norm(P[r0] - P[r1]))
        left = [r0] + [(r0 - k) % n for k in range(1, n // 4)]
        right = [r1] + [(r1 + k) % n for k in range(1, n // 4)]

        def point(arc, s):
            ss = [(P[v] - rm) @ inward for v in arc]
            for k in range(len(arc) - 1):
                a0, a1_ = ss[k], ss[k + 1]
                if (a0 - s) * (a1_ - s) <= 0 and a1_ != a0:
                    wgt = (a1_ - s) / (a1_ - a0)      # weight of arc[k]
                    return (arc[k], arc[k + 1], wgt)
            return None

        def width_at(s):
            pl, pr = point(left, s), point(right, s)
            if pl is None or pr is None:
                return None
            ql = pl[2] * P[pl[0]] + (1 - pl[2]) * P[pl[1]]
            qr = pr[2] * P[pr[0]] + (1 - pr[2]) * P[pr[1]]
            return float(np.linalg.norm(ql - qr))

        lo, hi = 1e-6, None
        s = 1e-4
        while s < 0.2:
            w = width_at(s)
            if w is not None and w >= 2 * wroot:
                hi = s
                break
            lo = s
            s += 1e-4
        if hi is None:
            return None
        for _ in range(60):
            mid = 0.5 * (lo + hi)
            w = width_at(mid)
            if w is not None and w >= 2 * wroot:
                hi = mid
            else:
                lo = mid
        sh = hi
        secs = {'root': ((r0, r0, 1.0), (r1, r1, 1.0))}
        for q, name in ((0.25, 'q25'), (0.5, 'q50'), (0.75, 'q75'), (1.0, 'shoulder')):
            secs[name] = (point(left, q * sh), point(right, q * sh))
        return dict(shoulderS=sh, rootWidth=wroot, sections=secs)

    def upper_neck(self, X, dom):
        def mp(p):
            return p[2] * X[p[0]] + (1 - p[2]) * X[p[1]]
        names = ['root', 'q25', 'q50', 'q75', 'shoulder']
        mids, widths = [], {}
        for nm_ in names:
            l, r = dom['sections'][nm_]
            ql, qr = mp(l), mp(r)
            mids.append((ql + qr) / 2)
            widths[nm_] = float(np.linalg.norm(ql - qr))
        L = float(sum(np.linalg.norm(mids[k + 1] - mids[k]) for k in range(4)))
        return dict(length=L, widths=widths)

    def tail_size(self, X):
        """Knot block: lip-lip width, knot-knot width, lip-mid to knot-mid distance."""
        la, lb = self.lips
        ka, kb = self.knot
        return dict(lip=float(np.linalg.norm(X[la] - X[lb])), knot=float(np.linalg.norm(X[ka] - X[kb])),
                    axial=float(np.linalg.norm((X[la] + X[lb]) / 2 - (X[ka] + X[kb]) / 2)))


def mm(x):
    return x * 1e3
