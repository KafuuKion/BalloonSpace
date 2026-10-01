"""NC7-2026-09-26 task 2: the round max closing dome of closing_v32.dome (v3.2) with two options for the 80 deg variant.

  W_rule 'mean' (v3.2): tube half-width W = mean of the v3 max rows k_e..R_J (with k_e = 15 this includes v3 rows still
         below the tube width, so W is 0.5 % narrower than row R_J + 1, which keeps the v3 value: the 2.25 deg slope reversal
         at row 25 of the v3.2 80 deg key frame, v3.2 README section 4);
         'top': W = the v3 max half-width of row R_J (the tube joins the kept rows above without a step).
  sm_pow: exponent of the late edge-stretch rise along the dome (v3.2: 3).
Everything else (arc law phi = theta0 (1 - s/L)^q, tube spacing, MAX_SCALE 0.99 about the knot) is closing_v32.dome.
"""
import math

import numpy as np

from . import closing_v32 as CL


def rows_nc(X, nv, nrow):
    A = X[:nrow]
    B = X[nv - 1 - np.arange(nrow)]
    O = (X[0] + X[nv - 1]) / 2
    return (A[:, 0] + B[:, 0]) / 2, (A[:, 0] - B[:, 0]) / 2, (A[:, 1] + B[:, 1]) / 2 - O[1], (A[:, 1] - B[:, 1]) / 2, O


def from_rows_nc(c, w, h, e, O, nv, nrow):
    X = np.zeros((nv, 2))
    k = np.arange(nrow)
    X[k, 0] = c + w
    X[k, 1] = O[1] + h + e
    X[nv - 1 - k, 0] = c - w
    X[nv - 1 - k, 1] = O[1] + h - e
    return X


def dome(K, theta0, q, k_e, lam_a=1.6, lam_b=1.0, R=CL.R_J, W_rule='mean', sm_pow=3.0, nrow=CL.NROW):
    """K: 'deflated', 'max' key frames with rows (k, nv-1-k) for k < nrow (any vertex count; free vertices are scaled only)"""
    D, M = K['deflated'], K['max']
    nv = len(M)
    cM, wM, hM, eM, OM = rows_nc(M, nv, nrow)
    cD, wD, hD, eD, OD = rows_nc(D, nv, nrow)
    WA = CL.WAIST
    w0, h0 = wM[WA], hM[WA]
    W = float(np.mean(wM[k_e:R + 1])) if W_rule == 'mean' else float(wM[R])
    th0 = math.radians(theta0)
    t = np.linspace(0.0, 1.0, 4001)
    phi = th0 * (1 - t) ** q
    I_s = np.trapezoid(np.sin(phi), t)
    L = (W - w0) / I_s
    cs = np.concatenate([[0.0], np.cumsum(0.5 * (np.sin(phi[1:]) + np.sin(phi[:-1])) * np.diff(t))]) * L
    cc = np.concatenate([[0.0], np.cumsum(0.5 * (np.cos(phi[1:]) + np.cos(phi[:-1])) * np.diff(t))]) * L
    eDl = np.hypot(np.diff(wD), np.diff(hD))[WA:k_e]
    xs = (np.arange(len(eDl)) + 0.5) / len(eDl)
    sm = (xs * xs * (3 - 2 * xs)) ** sm_pow
    dhD = np.diff(hD)[k_e:R]
    a_t = 4.0
    for _ in range(60):
        lam0 = (L - a_t * float(np.sum(sm * eDl))) / float(np.sum((1 - sm) * eDl))
        lam = lam0 + (a_t - lam0) * sm
        sig = np.concatenate([[0.0], np.cumsum(lam * eDl)]) / L
        h_top = h0 + float(np.interp(1.0, t, cc))
        a_t = 0.5 * a_t + 0.5 * (hM[R] - h_top) / float(np.sum(dhD))
    w_new, h_new = wM.copy(), hM.copy()
    w_new[WA:k_e + 1] = w0 + np.interp(sig, t, cs)
    h_new[WA:k_e + 1] = h0 + np.interp(sig, t, cc)
    w_new[k_e:R + 1] = W
    a_t = (hM[R] - h_new[k_e]) / float(np.sum(dhD))
    h_new[k_e + 1:R + 1] = h_new[k_e] + np.cumsum(a_t * dhD)
    X = np.array(M, float).copy()
    X[:] = M
    Xr = from_rows_nc(cM, w_new, h_new, eM, OM, nv, nrow)
    rows = np.r_[np.arange(nrow), nv - 1 - np.arange(nrow)]
    X[rows] = Xr[rows]
    kn = 0.5 * (X[1] + X[nv - 2])
    X = kn + CL.MAX_SCALE * (X - kn)
    info = dict(theta0=theta0, q=q, k_e=k_e, W_rule=W_rule, sm_pow=sm_pow, arc_cm=L * 100, lam_min=float(lam.min()),
                lam_max=float(lam.max()), a_tube=float(a_t), W_cm=W * 100, dome_height_cm=float((h_new[k_e] - h0) * 100))
    return X, info
