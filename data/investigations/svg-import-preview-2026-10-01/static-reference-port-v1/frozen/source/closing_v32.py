"""RN32-2026-09-25 (Q74, F6): the max-state closing of the round v3.1 -- a convex dome from the knot waist into the tube.

  python3 closing_v32.py [--scan]      -> prints the scan of dome parameters / the chosen variants' readings

The v3 max key frame (assets of round-neck-v3-2026-09-25) is kept everywhere except rows 3..R_J of the neck (row k = the
outline pair (k, 165 - k); rows 0..2 are the six nozzle vertices, row 3 is the knot waist): there the max outline is
rebuilt as
  * a dome from the waist (row 3) to the tube width W (row k_e): the tangent angle to the axis falls monotonically from
    theta0 at the waist to 0 at the tube, phi(sigma) = theta0 (1 - sigma / L)^q along the arc (q = 1 is a circular arc;
    q > 1 has zero curvature at the tube, a G2 join), with L fixed by the lateral rise W - w_waist = int sin(phi);
    the rows sit on the arc at the arc positions of the deflated edges times an edge stretch that rises smoothly
    (smoothstep^3) from lam0 at the waist to the tube's axial stretch a_t at the dome top (lam0 fills the arc; the
    arguments lam_a, lam_b are kept for the call signature and unused);
  * the tube rows k_e..R_J at constant width W, spaced by one axial stretch a_t chosen so that row R_J keeps its v3 max
    height (the neck length knot -> shoulder stays 17 cm before the final scale);
  * the whole max outline scaled by MAX_SCALE = 0.99 about the knot tie point (1 % headroom below lambda_max).
No concave foot: phi is monotone along the whole closing (the v3 closing rose from 35 to 62 deg and fell, F6). The knot
side is gathered latex (Q74 task F): closing-zone interior triangles may compress to a smaller principal stretch of 0.6
(outer edges still only stretch against deflated and stay below lambda_max).
"""
import argparse
import json
import math
import os

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
V3_ASSET = os.path.join(PROTO, 'round-neck-v3-2026-09-25', 'assets', 'round-v3', 'round.balloonmesh')
LMAX = 5.805714285714285
NV = 166
NROW = 83
R_J = 24          # last row that is rebuilt (the tube below u_J); rows above keep the v3 max key frame
WAIST = 3
MAX_SCALE = 0.99

# chosen variants (README section 3): 'main' is the proposal, 'round' a rounder alternative with a larger start angle
VARIANTS = {  # lam_a / lam_b unused since the edge stretch ends at the tube's axial stretch
    'main': dict(theta0=74.0, q=1.2, k_e=19, lam_a=1.6, lam_b=1.0),
    'round': dict(theta0=80.0, q=1.1, k_e=15, lam_a=1.6, lam_b=1.0),
}


def load(path=V3_ASSET):
    a = json.load(open(path))
    K = {k: np.array([[p['x'], p['y']] for p in a['keyframes'][k]]) for k in ('deflated', 'standard', 'max')}
    Wm = np.zeros((len(a['interior']['meanValueWeights']), NV))
    for i, m in enumerate(a['interior']['meanValueWeights']):
        Wm[i, m['indices']] = m['weights']
    T = np.array(a['interior']['triangles'], int)
    return a, K, Wm, T


def rows_of(X):
    """per row k: centre x, half-width w, mean height h (relative to the lip pair midpoint), half height difference e"""
    A = X[:NROW]
    B = X[NV - 1 - np.arange(NROW)]
    O = (X[0] + X[NV - 1]) / 2
    c = (A[:, 0] + B[:, 0]) / 2
    w = (A[:, 0] - B[:, 0]) / 2
    h = ((A[:, 1] + B[:, 1]) / 2) - O[1]
    e = (A[:, 1] - B[:, 1]) / 2
    return c, w, h, e, O


def from_rows(c, w, h, e, O):
    X = np.zeros((NV, 2))
    k = np.arange(NROW)
    X[k, 0] = c + w
    X[k, 1] = O[1] + h + e
    X[NV - 1 - k, 0] = c - w
    X[NV - 1 - k, 1] = O[1] + h - e
    return X


def dome(K, theta0, q, k_e, lam_a, lam_b, R=R_J):
    """max outline with the rebuilt closing (module header); returns (X, info)"""
    D, M = K['deflated'], K['max']
    cM, wM, hM, eM, OM = rows_of(M)
    cD, wD, hD, eD, OD = rows_of(D)
    w0, h0 = wM[WAIST], hM[WAIST]
    W = float(np.mean(wM[k_e:R + 1]))
    th0 = math.radians(theta0)
    # arc length L from the lateral rise: int_0^L sin(th0 (1 - s/L)^q) ds = W - w0
    t = np.linspace(0.0, 1.0, 4001)
    phi = th0 * (1 - t) ** q
    I_s, I_c = np.trapezoid(np.sin(phi), t), np.trapezoid(np.cos(phi), t)
    L = (W - w0) / I_s
    # cumulative lateral / axial along the arc (fraction t of L)
    cs = np.concatenate([[0.0], np.cumsum(0.5 * (np.sin(phi[1:]) + np.sin(phi[:-1])) * np.diff(t))]) * L
    cc = np.concatenate([[0.0], np.cumsum(0.5 * (np.cos(phi[1:]) + np.cos(phi[:-1])) * np.diff(t))]) * L
    # deflated edge lengths of the dome edges (rows WAIST..k_e); edge stretch rises smoothly (smoothstep^3) from lam0 at the
    # waist to the tube's axial stretch a_t at the dome top (continuous edge stretch along the chain: at every partial state
    # the rows keep their spacing ratio across the dome/tube join); lam0 fills the arc, a_t fills the tube to row R
    eDl = np.hypot(np.diff(wD), np.diff(hD))[WAIST:k_e]
    xs = (np.arange(len(eDl)) + 0.5) / len(eDl)
    sm = (xs * xs * (3 - 2 * xs)) ** 3     # late rise: the edges near the waist keep a stretch well above 2
    dhD = np.diff(hD)[k_e:R]
    a_t = 4.0
    for _ in range(60):
        lam0 = (L - a_t * float(np.sum(sm * eDl))) / float(np.sum((1 - sm) * eDl))
        lam = lam0 + (a_t - lam0) * sm
        sig = np.concatenate([[0.0], np.cumsum(lam * eDl)]) / L
        h_top = h0 + float(np.interp(1.0, t, cc))
        a_t = 0.5 * a_t + 0.5 * (hM[R] - h_top) / float(np.sum(dhD))
    w_new, h_new = wM.copy(), hM.copy()
    w_new[WAIST:k_e + 1] = w0 + np.interp(sig, t, cs)
    h_new[WAIST:k_e + 1] = h0 + np.interp(sig, t, cc)
    w_new[k_e:R + 1] = W
    a_t = (hM[R] - h_new[k_e]) / float(np.sum(dhD))
    h_new[k_e + 1:R + 1] = h_new[k_e] + np.cumsum(a_t * dhD)
    # centre / height offsets: keep the v3 values (the asset is symmetric to 1e-5 m)
    X = from_rows(cM, w_new, h_new, eM, OM)
    # the whole max key frame scaled by MAX_SCALE about the knot tie point: 1 % headroom below lambda_max for the partial
    # states between key frames (the v3 max sits at 0.995 lambda_max on every body edge and triangle)
    kn = 0.5 * (X[1] + X[NV - 2])
    X = kn + MAX_SCALE * (X - kn)
    info = dict(theta0=theta0, q=q, k_e=k_e, lam_a=lam_a, lam_b=lam_b, arc_cm=L * 100, lam_min=float(lam.min()), lam_max=float(lam.max()),
                a_tube=float(a_t), W_cm=W * 100, dome_height_cm=float((h_new[k_e] - h0) * 100))
    return X, info


# ---------------------------------------------------------------------------- readings of one max outline
def principal(X0, X1, T):
    E0 = np.stack([X0[T[:, 1]] - X0[T[:, 0]], X0[T[:, 2]] - X0[T[:, 0]]], -1)
    E1 = np.stack([X1[T[:, 1]] - X1[T[:, 0]], X1[T[:, 2]] - X1[T[:, 0]]], -1)
    F = E1 @ np.linalg.inv(E0)
    return np.linalg.svd(F, compute_uv=False)


def tri_area(X, T):
    A, B, C = X[T[:, 0]], X[T[:, 1]], X[T[:, 2]]
    return 0.5 * ((B - A)[:, 0] * (C - A)[:, 1] - (B - A)[:, 1] * (C - A)[:, 0])


def turning(B):
    a = B - np.roll(B, 1, axis=0)
    b = np.roll(B, -1, axis=0) - B
    return np.degrees(np.arctan2(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0], (a * b).sum(1)))


def closing_slope(X, k_e):
    """slope angle to the axis (deg) of the closing edges rows WAIST..k_e+2, side A"""
    c, w, h, e, O = rows_of(X)
    return np.degrees(np.arctan2(np.diff(w), np.diff(h)))[WAIST:k_e + 2]


def readings(K, X, Wm, T, k_e):
    D = K['deflated']
    XD = np.vstack([D, Wm @ D])
    XX = np.vstack([X, Wm @ X])
    sv = principal(XD, XX, T)
    cD, wD, hD, eD, OD = rows_of(D)
    cen = XD[T].mean(1)
    zc = cen[:, 1] - OD[1]
    close = zc < hD[k_e]
    tube = (zc >= hD[k_e]) & (zc < hD[R_J])
    nx = np.roll(np.arange(NV), -1)
    er = np.linalg.norm(X[nx] - X, axis=1) / np.linalg.norm(D[nx] - D, axis=1)
    tr = np.abs(turning(X))
    zone = [i for i in range(NV) if all(((i + d) % NV) not in (163, 164, 165, 0, 1, 2) for d in (-1, 0, 1))]
    zone_close = [i for i in zone if (i <= k_e + 2 or i >= NV - 1 - (k_e + 2))]
    ph = closing_slope(X, k_e)
    rise = max([ph[j] - ph[:j].min() for j in range(1, len(ph))] + [0.0])
    area, areaD = tri_area(XX, T), tri_area(XD, T)
    return dict(closeTriMin=float(sv[close, 1].min()), tubeTriMin=float(sv[tube, 1].min()), otherTriMin=float(sv[~close & ~tube, 1].min()),
                sqrtAreaMax=float(np.sqrt(area / areaD).max()), edgeMin=float(er.min()), edgeMax=float(er.max()),
                turnMaxZone=float(tr[zone].max()), turnMaxClosing=float(tr[zone_close].max()), closingRiseDeg=float(rise),
                phiStartDeg=float(ph[1]) if len(ph) > 1 else None)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--scan', action='store_true')
    a = ap.parse_args()
    asset, K, Wm, T = load()
    print('v3 max:', json.dumps(readings(K, K['max'], Wm, T, 17)))
    if a.scan:
        for th in (55, 60, 62, 65, 68, 71, 74, 78):
            for q in (1.0, 1.2, 1.35, 1.6):
                for k_e in (17, 19, 21):
                    for la in (1.0, 1.6, 2.2):
                        X, inf = dome(K, th, q, k_e, la, 1.0)
                        r = readings(K, X, Wm, T, k_e)
                        ok = r['closeTriMin'] >= 0.6 and r['edgeMin'] >= 1 and r['edgeMax'] <= LMAX and 1 <= inf['a_tube'] <= LMAX
                        print('%s th %2d q %.2f ke %d la %.1f | close %.3f tube %.3f edge %.3f..%.3f turnC %.1f a_t %.2f H %.2f %s' % (
                            'OK ' if ok else '-- ', th, q, k_e, la, r['closeTriMin'], r['tubeTriMin'], r['edgeMin'], r['edgeMax'],
                            r['turnMaxClosing'], inf['a_tube'], inf['dome_height_cm'], ''))
    for name, v in VARIANTS.items():
        X, inf = dome(K, **v)
        print(name, json.dumps(inf), json.dumps(readings(K, X, Wm, T, v['k_e'])))


if __name__ == '__main__':
    main()
