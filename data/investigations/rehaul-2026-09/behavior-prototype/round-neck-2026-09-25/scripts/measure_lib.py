"""Round-neck batch (RN-2026-09-25): geometry readings of a tri-state round asset in cm-level units.

Frame: the SSF neck frame of the normal key frame (O = lip midpoint, a = nozzle axis pointing out of the body, p lateral,
u = (x - O).a so u < 0 inside the body). A level u of the normal state is turned into two material points, one on
each side arc (the outer-loop arcs that start at the root pair and walk away from the nozzle), so that the same section
can be read in the deflated, normal and max key frames. Section width = distance of the two points, section midpoint =
their mean, centreline = polyline through the midpoints (the 1.x scripts/dev/neck_main.swift midline idea on material
sections instead of vertex stations, so meshes with different vertex counts are comparable).
"""
import json
import math

import numpy as np


class A:
    def __init__(self, path):
        d = json.load(open(path)) if isinstance(path, str) else path
        self.d = d
        kf = d['keyframes']
        self.D = np.array([[p['x'], p['y']] for p in kf['deflated']], float)
        self.N = np.array([[p['x'], p['y']] for p in kf['standard']], float)
        self.M = np.array([[p['x'], p['y']] for p in kf['max']], float)
        self.n = [L for L in d['loops'] if L['kind'] == 'outer'][0]['count']
        self.noz = d['nozzle']
        nzt = [t for t in d['throats'] if t['isNozzle']][0]
        self.root = (nzt['vertexIDs'][0], nzt['vertexIDs'][-1])
        ax = np.array([self.noz['axis']['x'], self.noz['axis']['y']], float)
        self.ax = ax / np.linalg.norm(ax)
        self.pp = np.array([-self.ax[1], self.ax[0]])
        la, lb = self.noz['lips']
        self.O = (self.N[la] + self.N[lb]) / 2
        n = self.n
        r0, r1 = self.root
        self.arcs = ([r0] + [(r0 - k) % n for k in range(1, n // 2 - 3)], [r1] + [(r1 + k) % n for k in range(1, n // 2 - 3)])

    def state(self, s):
        return dict(D=self.D, N=self.N, M=self.M)[s]

    def uw(self, X=None):
        X = self.N if X is None else X
        R = X[:self.n] - self.O
        return R @ self.ax, R @ self.pp

    def crossing(self, arc, u0):
        """first edge of the arc (from the root) that crosses level u0 of the normal state: (i, j, t) with
        point = (1-t) X[i] + t X[j]"""
        u, _ = self.uw()
        for k in range(len(arc) - 1):
            i, j = arc[k], arc[k + 1]
            a, b = u[i], u[j]
            if (a - u0) * (b - u0) <= 0 and a != b:
                return (i, j, (u0 - a) / (b - a))
        return None

    def section(self, u0):
        c = [self.crossing(arc, u0) for arc in self.arcs]
        return None if None in c else c

    @staticmethod
    def point(X, c):
        i, j, t = c
        return (1 - t) * X[i] + t * X[j]

    def section_read(self, X, sec):
        pl, pr = self.point(X, sec[0]), self.point(X, sec[1])
        return (pl + pr) / 2, float(np.linalg.norm(pl - pr))

    def knot_mid(self, X):
        k0, k1 = self.noz['knot']
        return (X[k0] + X[k1]) / 2

    def centreline(self, X, u_levels):
        """centreline length from the knot pair midpoint through the sections at u_levels (descending u: knot to body)"""
        prev = self.knot_mid(X)
        run = 0.0
        out = []
        for u0 in u_levels:
            sec = self.section(u0)
            if sec is None:
                out.append((u0, None, None))
                continue
            m, w = self.section_read(X, sec)
            run += float(np.linalg.norm(m - prev))
            prev = m
            out.append((u0, run, w))
        return out

    def extents(self, X):
        """width (lateral extent of the outer loop) and axial extents in the state's own best-fit frame"""
        B = X[:self.n]
        # the state's axis: from the body centroid to the knot midpoint (the key frames keep the axis, but be safe)
        c = B.mean(0)
        a = self.knot_mid(X) - c
        a = a / np.linalg.norm(a)
        p = np.array([-a[1], a[0]])
        uu, ww = B @ a, B @ p
        return dict(width=float(ww.max() - ww.min()), height=float(uu.max() - uu.min()), axis=a, lat=p,
                    top=float(uu.min()), bottom=float(uu.max()))

    def concave_shoulder(self, X, smooth=1):
        """per side arc the vertex of largest concave turning between the root and the widest body vertex; returns
        (vertex left, vertex right, angles deg). Concave = turning against the loop orientation."""
        B = X[:self.n]
        n = self.n
        a = B - np.roll(B, 1, axis=0)
        b = np.roll(B, -1, axis=0) - B
        th = np.arctan2(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0], (a * b).sum(1))
        area = 0.5 * np.sum(B[:, 0] * np.roll(B[:, 1], -1) - np.roll(B[:, 0], -1) * B[:, 1])
        conc = -th * np.sign(area)   # positive where concave
        if smooth:
            conc = (np.roll(conc, 1) + conc + np.roll(conc, -1)) / 3 if smooth == 1 else conc
        ex = self.extents(X)
        res = []
        for arc in self.arcs:
            ww = np.abs((B[arc] - B[arc].mean(0)) @ ex['lat'])
            # stop at the widest vertex of the arc
            kmax = int(np.argmax(np.abs((B[arc] - self.knot_mid(X)) @ ex['lat'])))
            seg = arc[1:kmax]
            k = int(np.argmax(conc[seg]))
            res.append((int(seg[k]), float(np.degrees(conc[seg][k]))))
        return res
