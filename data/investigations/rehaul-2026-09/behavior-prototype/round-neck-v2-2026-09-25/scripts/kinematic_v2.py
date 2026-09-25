"""RN2-2026-09-25: kinematic timing preview of the v2 round (keyframe interpolation, not physics; P3-D2 local fill is not
implemented yet).

  python3 kinematic_v2.py --out DIR      -> DIR/kin.json (manifest) and DIR/kin.bin (float32 frames), read by
                                            dynamics/KinRenderMain.swift (render_kin.sh)
Geometry: the round's deflated and max key frames are the frame-'cylneck' maps D and F_M of the normal key frame
(ssf_generator_rn2.CylNeckMap; for the round the max is F_M + a constant, the source flow being a similarity). A state
with a body progress f_b and a neck progress f_n (0 deflated, 0.5 normal, 1 max) is built row by row along the nozzle
axis: every normal level u gets the progress f(u) = f_b + (f_n - f_b) nu(u), nu = 1 on the neck, the ramp and the knot
block (u >= u_J), 0 on the body rows (u <= u_B), smoothstep across the band; the axial derivative h'_f and the lateral
scale s_f are the key-frame values interpolated as the Kernel replays the key frames (f <= 0.5: D -> N, else N -> M), and
X_f = O + int_0^u h'_f a + s_f(u) w p. With a uniform f this is exactly the Kernel's replay of the three key frames
(checked on every run: deflated, normal and max reproduced within 1e-7 m), so only the split between neck and body is invented.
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
        self.K = {k: np.array([[p['x'], p['y']] for p in a['keyframes'][k]]) for k in ('deflated', 'standard', 'max')}
        P = self.nm.P
        R = P - self.dm.O
        self.u, self.w = R @ self.nm.ax, R @ self.nm.pp
        lo, hi = self.u.min() - 1e-3, self.u.max() + 1e-3
        self.grid = np.unique(np.r_[np.linspace(lo, hi, 40001), 0.0])
        self.i0 = int(np.searchsorted(self.grid, 0.0))
        hD, sD = self.dm.scales(self.grid, 'D')
        hM, sM = self.dm.scales(self.grid, 'M')
        g = self.grid
        self.dD, self.dM = np.gradient(hD, g), np.gradient(hM, g)
        self.sD, self.sM = sD, sM
        dm = self.dm
        self.nu_grid = S((g - dm.u_B) / dm.Lb)

    def state(self, fb, fn):
        f = fb + (fn - fb) * self.nu_grid
        lo = f <= 0.5
        t = np.where(lo, 2 * f, 2 * f - 1)
        hp = np.where(lo, self.dD + (1 - self.dD) * t, 1 + (self.dM - 1) * t)
        s = np.where(lo, self.sD + (1 - self.sD) * t, 1 + (self.sM - 1) * t)
        g = self.grid
        H = np.r_[0, np.cumsum(0.5 * (hp[1:] + hp[:-1]) * np.diff(g))]
        H -= H[self.i0]
        h_v = np.interp(self.u, g, H)
        s_v = np.interp(self.u, g, s)
        return self.dm.O + h_v[:, None] * self.nm.ax + (s_v * self.w)[:, None] * self.nm.pp

    def check(self):
        """uniform progress reproduces the key frames (D exactly, N exactly, M up to a translation)"""
        out = {}
        for f, k in ((0.0, 'deflated'), (0.5, 'standard'), (1.0, 'max')):
            X = self.state(f, f)
            d = X - self.K[k]
            d -= d.mean(0) if k == 'max' else 0
            out[k] = float(np.abs(d).max())
        return out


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
    for i in range(n):
        tt = i / FPS
        t = float(np.clip((tt - HOLD0) / T_INFL, 0, 1))
        pr = timelines(t)
        row = []
        for (fb, fn), x in zip(pr, xs):
            X = K.state(fb, fn)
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
               caption='进度 0 = 放气、0.5 = 标准、1 = 极限；颈部与球身之间的颈圈过渡带按轴向平滑混合；'
                       '局部充盈（P3-D2）尚未实现，时序只示意Q72与Q71描述的三档',
               progress=prog, stills=stills, keyframeCheck=chk, hold=[HOLD0, T_INFL, HOLD1])
    with open(os.path.join(a.out, 'kin.json'), 'w') as f:
        json.dump(man, f, ensure_ascii=False)
    print(n, 'frames ->', a.out)


if __name__ == '__main__':
    main()
