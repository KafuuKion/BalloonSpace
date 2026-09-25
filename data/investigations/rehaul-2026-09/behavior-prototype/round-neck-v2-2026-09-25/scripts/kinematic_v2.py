"""RN2-2026-09-25: kinematic timing preview of the v2 round (keyframe interpolation, not physics; P3-D2 local fill is not
implemented yet).

  python3 kinematic_v2.py --out DIR      -> DIR/kin.json (manifest) and DIR/kin.bin (float32 frames), read by
                                            dynamics/KinRenderMain.swift (render_kin.sh)
Geometry (RN2 fix round, RN2-V4: per vertex instead of per row, because the band rule 'arc' maps the flare along its arc
and has no rows): every outer vertex i gets a progress f_i = f_b + (f_n - f_b) nu_i (0 deflated, 0.5 normal, 1 max) with
the neck weight nu_i a smooth partition of unity along the flare: nu = S(x), x the fraction of the log width ratio
max/normal between S_B (body) and LREF sigma_lat (tube), so 1 on the neck tube and knot, 0 on the body, smooth across the
band (no hard boundary at u_J; the material that inflates like the tube goes with the tube). Each key frame is read in
its own nozzle frame (origin its lip midpoint, the common nozzle axis a): the lateral coordinate w_i and the axial
increments dh_e of the edges along the two side chains (from the lip pair up to the body top) are the key-frame values
interpolated through the three key frames with a monotone C1 cubic in f (Kin.lerp3; the Kernel's replay is piecewise
linear, whose slope break at f = 0.5 made the corner of the previous (c) timeline; an edge takes the mean progress of its
end points), and X_i = O + h_i a + w_i p with h_i the sum of the increments from the lip. At f = 0, 0.5 and 1 (uniform)
this reproduces the three key frames up to a translation (checked on every run), so only the split between neck and body
and the path between the key frames are invented. The interior is rebuilt from the asset weights by the renderer; this script also checks every
frame's triangles (orientation) with the same weights.
Three timelines (Q72, Q71), time t in [0, 1] of the inflation:
  (a) default neck softness: f_b = t; the neck follows the body to normal (it only rounds: +15 % width, same length),
      then from normal on stays near normal and bulges in the middle-to-late part: q_n = S((q_b - 0.45)/0.55),
      q = 2 f - 1 on [normal, max];
  (b) neck softness lowered: f_b = t; from normal the neck starts at once and leads: q_n = 1 - (1 - min(q_b / 0.8, 1))^2;
  (c) neck softness very low: 0 <= t <= 0.1 both bulge a little (f_b to 0.08, f_n to 0.12); 0.1 <= t <= 0.45 the neck goes
      all the way to max (smoothstep) while the body stays near deflated (0.08 -> 0.10); 0.45 <= t <= 1 the body goes from
      near deflated through normal to max (smoothstep).
"""
import argparse
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import ssf_generator_rn2 as G  # noqa: E402

ASSET = os.path.join(BASE, 'assets', 'round-v2', 'round.balloonmesh')
FPS, HOLD0, T_INFL, HOLD1 = 60, 0.6, 11.0, 1.6


def S(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3 - 2 * x)


class Kin:
    def __init__(self, asset_path):
        self.nm = G.NormalInput(asset_path)
        self.dm = G.CylNeckMap(self.nm, dict(G.DEFAULTS))
        a = json.load(open(asset_path))
        self.asset = a
        self.K = {k: np.array([[p['x'], p['y']] for p in a['keyframes'][k]]) for k in ('deflated', 'standard', 'max')}
        nm, dm = self.nm, self.dm
        self.n = n = nm.outer['count']
        ax, pp = nm.ax, nm.pp
        l0, l1 = nm.lip
        u = (self.K['standard'][:n] - dm.O) @ ax
        self.u = u
        # neck weight (RN2-V4): a smooth partition of unity over the band by how much the material widens from normal to
        # max, from S_B (the body similarity) to LREF sigma_lat (the neck tube): 1 on the tube and knot (u >= u_J), 0 on the
        # body (u <= u_B); smoothstep of the log width ratio fraction in between (the u-smoothstep of the previous round
        # put half-inflated band material right above the max tube: a vase with a ledge in timeline (c))
        wN = np.abs((self.K['standard'][:n] - dm.O) @ pp)
        OM = (self.K['max'][l0] + self.K['max'][l1]) / 2
        wM = np.abs((self.K['max'][:n] - OM) @ pp)
        SB, lref = dm.SB, dm.lref
        with np.errstate(divide='ignore', invalid='ignore'):
            xr = np.clip((np.log(wM / wN) - np.log(SB)) / (np.log(lref * dm.slat) - np.log(SB)), 0.0, 1.0)
        xr = np.where(np.isfinite(xr), xr, 1.0)
        xr[u >= dm.uJ] = 1.0
        xr[u <= dm.u_B] = 0.0
        self.nu = S(xr)
        # side chains from the lip pair (l1 = 0 and l0 = n - 1 on the round) up to the top vertex
        top = int(np.argmin(u))
        self.chainA = [(l1 + k) % n for k in range((top - l1) % n + 1)]
        self.chainB = [(l0 - k) % n for k in range((l0 - top) % n)]
        self.W, self.Hinc = {}, {}
        for k, X in self.K.items():
            O = (X[l0] + X[l1]) / 2
            self.W[k] = (X[:n] - O) @ pp
            self.Hinc[k] = {nmc: np.diff((X[ch] - O) @ ax) for nmc, ch in (('A', self.chainA), ('B', self.chainB))}
            self.W[k + '_h0'] = {nmc: float((X[ch[0]] - O) @ ax) for nmc, ch in (('A', self.chainA), ('B', self.chainB))}
        W = a['interior']['meanValueWeights']
        self.Wm = np.zeros((len(W), nm.nb))
        for i_, m in enumerate(W):
            self.Wm[i_, m['indices']] = m['weights']
        self.T = np.array(a['interior']['triangles'], int)
        Xn = np.vstack([self.K['standard'], self.Wm @ self.K['standard']])
        self.aN = self.tri_area(Xn)

    def tri_area(self, X):
        A, B, C = X[self.T[:, 0]], X[self.T[:, 1]], X[self.T[:, 2]]
        return 0.5 * ((B - A)[:, 0] * (C - A)[:, 1] - (B - A)[:, 1] * (C - A)[:, 0])

    smooth_f = True     # RN2-V4: C1 monotone interpolation in f (see lerp3)

    @classmethod
    def lerp3(cls, vD, vN, vM, f):
        """value at progress f through the key-frame values at 0, 0.5, 1. The Kernel replays the key frames piecewise
        linearly; with a progress that varies along the outline that path has a slope break at f = 0.5 (the N -> M widths
        grow 5 times faster than D -> N), which shows as a corner wherever the outline crosses f = 0.5 (the ledge of the
        previous round's (c) timeline). The preview therefore uses the monotone C1 cubic (Fritsch-Carlson) through the same
        three values: identical at the key frames, C1 in f, no overshoot. smooth_f = False restores the Kernel replay."""
        vD, vN, vM, f = np.broadcast_arrays(np.asarray(vD, float), np.asarray(vN, float), np.asarray(vM, float), np.asarray(f, float))
        lo = f <= 0.5
        t = np.where(lo, 2 * f, 2 * f - 1)
        if not cls.smooth_f:
            return np.where(lo, vD + (vN - vD) * t, vN + (vM - vN) * t)
        d0, d1 = vN - vD, vM - vN                 # secants per half interval (unit parameter t)
        with np.errstate(divide='ignore', invalid='ignore'):
            m1 = np.where(d0 * d1 > 0, 2 * d0 * d1 / (d0 + d1), 0.0)
        m0 = np.where(d0 * (1.5 * d0 - 0.5 * m1) > 0, 1.5 * d0 - 0.5 * m1, 0.0)
        m2 = np.where(d1 * (1.5 * d1 - 0.5 * m1) > 0, 1.5 * d1 - 0.5 * m1, 0.0)
        m0 = np.where(np.abs(m0) > 3 * np.abs(d0), 3 * d0, m0)
        m2 = np.where(np.abs(m2) > 3 * np.abs(d1), 3 * d1, m2)
        ya, yb = np.where(lo, vD, vN), np.where(lo, vN, vM)
        ma, mb = np.where(lo, m0, m1), np.where(lo, m1, m2)
        h00, h10, h01, h11 = 2 * t**3 - 3 * t**2 + 1, t**3 - 2 * t**2 + t, -2 * t**3 + 3 * t**2, t**3 - t**2
        return h00 * ya + h10 * ma + h01 * yb + h11 * mb

    def state(self, fb, fn):
        f = fb + (fn - fb) * self.nu
        n = self.n
        w = self.lerp3(self.W['deflated'], self.W['standard'], self.W['max'], f)
        h = np.zeros(n)
        for nmc, ch in (('A', self.chainA), ('B', self.chainB)):
            ch = np.array(ch)
            fe = 0.5 * (f[ch[1:]] + f[ch[:-1]])
            inc = self.lerp3(self.Hinc['deflated'][nmc], self.Hinc['standard'][nmc], self.Hinc['max'][nmc], fe)
            h0 = float(self.lerp3(np.array(self.W['deflated_h0'][nmc]), np.array(self.W['standard_h0'][nmc]),
                                  np.array(self.W['max_h0'][nmc]), np.array(f[ch[0]])))
            h[ch] = h0 + np.r_[0.0, np.cumsum(inc)]
        X = h[:, None] * self.nm.ax + w[:, None] * self.nm.pp
        if self.nm.nb > n:
            raise ValueError('holes not supported by the kinematic preview')
        return X

    def check(self):
        """uniform progress reproduces the key frames up to a translation"""
        out = {}
        for f, k in ((0.0, 'deflated'), (0.5, 'standard'), (1.0, 'max')):
            d = self.state(f, f) - self.K[k][:self.n]
            d -= d.mean(0)
            out[k] = float(np.abs(d).max())
        return out

    def min_area_ratio(self, X):
        Xa = np.vstack([X, self.Wm @ X])
        return float(np.min(self.tri_area(Xa) / self.aN))


def timelines(t):
    """(f_b, f_n) of the three timelines at inflation time t in [0, 1]"""
    def q_to_f(q):
        return 0.5 + 0.5 * q
    fb = t
    qb = max(0.0, 2 * fb - 1)
    a_n = fb if fb <= 0.5 else q_to_f(float(S((qb - 0.45) / 0.55)))
    b_n = fb if fb <= 0.5 else q_to_f(1 - (1 - min(qb / 0.8, 1.0)) ** 2)
    if t <= 0.1:
        c_b, c_n = 0.08 * t / 0.1, 0.12 * t / 0.1
    elif t <= 0.45:
        x = (t - 0.1) / 0.35
        c_b, c_n = 0.08 + 0.02 * x, 0.12 + 0.88 * float(S(x))
    else:
        x = (t - 0.45) / 0.55
        c_b, c_n = 0.10 + 0.90 * float(S(x)), 1.0
    return [(fb, a_n), (fb, b_n), (c_b, c_n)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    K = Kin(ASSET)
    chk = K.check()
    print('key frame check (max abs dev, m)', chk)
    assert all(v < 1e-6 for v in chk.values()), chk
    n = int(round((HOLD0 + T_INFL + HOLD1) * FPS))
    xs = [-0.5, 0.0, 0.5]
    frames, prog = [], []
    amin = [1e9, 1e9, 1e9]
    for i in range(n):
        tt = i / FPS
        t = float(np.clip((tt - HOLD0) / T_INFL, 0, 1))
        pr = timelines(t)
        row = []
        for q_, ((fb, fn), x) in enumerate(zip(pr, xs)):
            X = K.state(fb, fn)
            amin[q_] = min(amin[q_], K.min_area_ratio(X))
            k = (X[K.nm.knot[0]] + X[K.nm.knot[1]]) / 2
            X = X - k + np.array([x, 0.10])
            row.append(X)
        frames.append(np.array(row, np.float32))
        prog.append([[float(fb), float(fn)] for fb, fn in pr])
    np.array(frames, np.float32).tofile(os.path.join(a.out, 'kin.bin'))
    # key moments for the stills: per timeline the instants named in README section 5
    t_of = lambda t: int(round((HOLD0 + T_INFL * t) * FPS))  # noqa: E731
    stills = [dict(t=t, frame=t_of(t)) for t in (0.0, 0.1, 0.3, 0.45, 0.5, 0.7, 0.85, 1.0)]
    man = dict(asset=os.path.relpath(ASSET, BASE), fps=FPS, frameCount=n, vertexCount=int(K.nm.nb), bodies=3,
               camera=[-0.78, 0.0, 1.56, 0.86], panelX=xs,
               panels=['(a) 默认颈部柔软度', '(b) 颈部柔软度调低', '(c) 颈部柔软度很低'],
               title='运动学时序示意（关键帧插值，不是物理）：round v2，颈部与球身各自的充气进度',
               caption='进度 0 = 放气、0.5 = 标准、1 = 极限；颈部与球身的进度沿颈圈过渡带按平滑的单位分解权混合；'
                       '局部充盈（P3-D2）尚未实现，时序只示意Q72与Q71描述的三档',
               progress=prog, stills=stills, keyframeCheck=chk, hold=[HOLD0, T_INFL, HOLD1],
               minTriangleAreaRatioToNormal=amin, interpolation='per vertex, smooth neck weight across the band (RN2-V4)')
    print('min triangle area ratio to normal per timeline', amin)
    assert min(amin) > 0, amin
    with open(os.path.join(a.out, 'kin.json'), 'w') as f:
        json.dump(man, f, ensure_ascii=False)
    print(n, 'frames ->', a.out)


if __name__ == '__main__':
    main()
