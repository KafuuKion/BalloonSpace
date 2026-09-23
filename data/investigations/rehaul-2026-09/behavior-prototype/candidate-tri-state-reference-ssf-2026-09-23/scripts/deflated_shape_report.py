"""Report-only: how far the generated deflated outline departs from a pure similarity of normal (design doc 6, stop rule 3).

For each generated asset: fit a similarity (Umeyama) of the deflated body vertices (outer ring, u < u_J - L_b in the
generator's neck frame, read from the sidecar) onto normal, map the whole deflated outer ring back with it, and report the
residual of the non-neck outer vertices in normal-scale mm and in actual deflated mm, plus the neck-frame numbers that set
the band (root width, L_b, a1) and the deflated net-area ratio. Writes results/stageA-deflated-shape.json.
"""
import glob
import json
import os

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
GA = os.path.join(BASE, 'generated-assets')


def simfit(A, B):
    ca, cb = A.mean(0), B.mean(0)
    a, b = A - ca, B - cb
    U, S, Vt = np.linalg.svd(a.T @ b)
    D = np.diag([1, np.sign(np.linalg.det(Vt.T @ U.T))])
    R = Vt.T @ D @ U.T
    s = np.trace(np.diag(S) @ D) / np.sum(a * a)
    return s, R, cb - s * (R @ ca)


def main():
    out = {}
    for p in sorted(glob.glob(os.path.join(GA, '*.balloonmesh'))):
        name = os.path.basename(p)[:-len('.balloonmesh')]
        a = json.load(open(p))
        sc = json.load(open(os.path.join(GA, name + '.ssf.json')))
        nk = sc['neck']
        n = [l for l in a['loops'] if l['kind'] == 'outer'][0]['count']
        D = np.array([[q['x'], q['y']] for q in a['keyframes']['deflated']])[:n]
        N = np.array([[q['x'], q['y']] for q in a['keyframes']['standard']])[:n]
        ax = np.array([a['nozzle']['axis']['x'], a['nozzle']['axis']['y']], float)
        ax /= np.linalg.norm(ax)
        O = np.array(nk['O'])
        u = (N - O) @ ax
        body = np.nonzero(u < nk['uJ'] - nk['Lb'])[0]
        s, R, t = simfit(D[body], N[body])
        back = (s * (R @ D.T)).T + t
        keep = np.array([i for i in range(n) if i not in set(nk['neckVertices'])])
        res = np.linalg.norm(back[keep] - N[keep], axis=1)
        H = N[:n]
        height = float(np.ptp(H @ ax))
        out[name] = dict(bodyVertices=int(len(body)), outerVertices=n, bandOrNeckShareOfOuter=1 - len(body) / n,
                         maxResidualNormalScale_mm=float(res.max() * 1e3), rmsResidualNormalScale_mm=float(np.sqrt(np.mean(res ** 2)) * 1e3),
                         maxResidualDeflated_mm=float(res.max() / s * 1e3), rootWidth_mm=2 * nk['hwr'] * 1e3, Lb_mm=nk['Lb'] * 1e3,
                         a1_mm=nk['a1'] * 1e3, uJ_mm=nk['uJ'] * 1e3, LbOverAxialHeight=nk['Lb'] / height,
                         deflatedNetRatio=None)
        # deflated net ratio (outer minus holes)
        def net(B):
            v = 0.0
            for L in a['loops']:
                Q = B[L['start']:L['start'] + L['count']]
                ar = abs(0.5 * np.sum(Q[:, 0] * np.roll(Q[:, 1], -1) - np.roll(Q[:, 0], -1) * Q[:, 1]))
                v += ar if L['kind'] == 'outer' else -ar
            return v
        Df = np.array([[q['x'], q['y']] for q in a['keyframes']['deflated']])
        Nf = np.array([[q['x'], q['y']] for q in a['keyframes']['standard']])
        out[name]['deflatedNetRatio'] = net(Df) / net(Nf)
        r = out[name]
        print(f"{name:20s} body {r['bodyVertices']:3d}/{n} maxRes {r['maxResidualNormalScale_mm']:7.1f} mm (defl {r['maxResidualDeflated_mm']:5.1f}) "
              f"rms {r['rmsResidualNormalScale_mm']:6.1f} root {r['rootWidth_mm']:5.1f} Lb {r['Lb_mm']:6.1f} ({r['LbOverAxialHeight']:.2f} of height) "
              f"a1 {r['a1_mm']:5.1f} netD {r['deflatedNetRatio']:.4f}")
    with open(os.path.join(BASE, 'results', 'stageA-deflated-shape.json'), 'w') as f:
        json.dump(out, f, indent=1)


if __name__ == '__main__':
    main()
