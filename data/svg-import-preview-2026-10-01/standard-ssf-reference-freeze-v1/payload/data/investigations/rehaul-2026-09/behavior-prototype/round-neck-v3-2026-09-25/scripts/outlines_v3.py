"""Round-neck v3 (RN3-2026-09-25, Q74): copy of round-neck-v2-2026-09-25/scripts/outlines_v3.py. Changes: the neck
constants follow the v3 generator (ssf_generator_rn3.V3_DEFAULTS: knot block = nozzle rows, uniform deflated neck, the
'shoulder' closing law with c_H 3.5), the effective sigma_lat = sigma_n r_root / a_c, the ramp spacing follows the
shoulder law from the root pair (ramp_turning), and the band constants are keys of DESIGN (beta_B, c_b; the fillet arc is
solved as in v2).

Round-neck v2 (RN2-2026-09-25, Q72): normal-state outline of the round as balloonc input, designed backwards from the
max silhouette.

Q72 reading used here (numbers in mm, normal state unless said otherwise):
  * the neck skin rest is the deflated key frame and is almost the normal neck: axial scale sigma_ax = 1 (same length),
    lateral sigma_lat = 1/1.15 (normal width = deflated + 15 %, the gas rounds the tube, the material is not opened);
  * max: the whole neck reaches the same lambda_ref as the body (Q67), so above the knot closing the max outline is
    exactly lambda_ref x the deflated outline (body rows: S_B x normal = lambda_ref x sigma_b x normal);
  * body: the B0 teardrop of RN-2026-09-25 (1.x round body path, 304.8 mm wide at normal), max = S_B x normal.
Right half of the normal outline, from the neck end (SVG base, y = 0) upwards:
  taper    cubic from half-width r_root (slope s_close, continuing the synthesized closing) to the cylinder a_c (vertical);
  cylinder x = a_c; its lower part carries the knot closing ramp of the generator (frame 'cylneck'), then the neck;
  band     the flare, obtained by inverting the band law of the generator for a target max flare: the target is a curve
           from the max cylinder (half-width X_c = lambda_ref sigma_lat a_c, vertical) to the S_B-scaled body, with the
           tangent angle a smoothstep of the arc length (zero curvature at both ends), joining the body where the max
           half-width is X_j = beta_B beta_J a_c S_B (so that the generator's band end, normal half-width beta_B a1,
           a1 = beta_J a_c, falls on the join); the band law is h' = sigma_b + (sigma_ax - sigma_b) T_a(xi),
           s = sigma_b (sigma_lat/sigma_b)^T_l(xi), xi = 1 at u_J and 0 at the band end, T_a = S((xi - 1 + r_a)/r_a),
           T_l = S(xi)^p_l; between the cylinder top and u_J (normal half-width below beta_J a_c) the neck law holds;
  body     the B0 profile above the join.
Knot block (NozzleSynthesis, overrides): root width 2 r_root, closing length (r_root - waist/2)/s_close to the waist,
flare 6.3 mm to the lip (as 1.x), waist 7.5 mm (as 1.x), lip ratio 0.9 (as 1.x).
The overrides also carry the vertex count and the neck spacing profile of the patched balloonc (build_balloonc_rn3.py).
"""
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
PROTO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(PROTO, 'round-neck-2026-09-25', 'scripts'))
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import outlines as OL1  # noqa: E402  (RN-2026-09-25: B0 body profile)

LSTD = 4.354285714285713
LMAX = 5.805714285714285
LFRAC = 0.995
LREF = LFRAC * LMAX
S_B = LREF / LSTD
SIG_B = 1.0 / LSTD
FLARE_MM = 6.3          # lip -> waist (1.x round)
WAIST_MM = 7.5          # 1.x round waist

# design of the v2 round (see README section 2); law constants are mirrored in ssf_generator_rn3.CYLNECK_DEFAULTS
DESIGN = dict(
    a_c=7.25,            # cylinder half-width (normal width 14.5 mm)
    sigma_ax=0.98, sigma_lat=1 / 1.15,
    r_root=6.5,          # NozzleSynthesis root half-width (lip 0.9 x 13 = 11.7 mm)
    s_close=0.7,         # closing slope (35 deg) = taper end slope
    L_cyl=14.3,          # normal cylinder length (taper top -> flare start), tuned by build_v3.py
    beta_J=1.02, beta_B=6.5, c_b=7.25, r_a=0.15, p_l=2.0, c_H=4.0, eta_R=0.5, beta_u=0.89,
    h_min=0.9, turn_per_vertex=9.5, h_neck=2.0,   # RN2 fix round: ramp spacing (render sliver threshold, kink gate)
    taper='arc',         # RN2 fix round: 'arc' (taper_arc) or 'cubic' (the previous taper)
    flare='fillet',      # RN2 fix round: 'fillet' (monotone flare, band_normal_fillet) or 'law' (the previous inverted flare)
)


def S(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def body_normal():
    """B0 right half, bottom tip to top, normal state, width 304.8 mm"""
    return OL1.body_profile('cur')


def taper(d, n=60):
    if d.get('taper', 'cubic') == 'arc':
        return taper_arc(d, n)
    return taper_cubic(d, n)


def taper_arc(d, n=60):
    """RN2 fix round (RN2-V5): circular arc from (r_root, 0) with slope s_close (continuing the synthesized closing) to
    the cylinder a_c (vertical), radius R = (a_c - r_root)/(1 - cos theta_0), theta_0 = atan(s_close) (4.1 mm): the cubic
    taper turned 35 deg within 1.6 mm (radius down to 2.6 mm), sharper than the 7 mm distance to the axis points, so the
    triangulator put boundary-only ears there, whose shape the max rounded closing changes (min principal stretch 0.5)"""
    th0 = math.atan(d['s_close'])
    R = (d['a_c'] - d['r_root']) / (1.0 - math.cos(th0))
    a = np.linspace(th0, 0.0, n)
    w = d['a_c'] - R + R * np.cos(a)
    y = R * (math.sin(th0) - np.sin(a))
    return np.stack([w, y], 1), float(y[-1])


def taper_cubic(d, n=60):
    """cubic Hermite from (r_root, 0) slope s_close to (a_c, L) slope 0, L = 1.5 (a_c - r_root)/s_close (w'' = 0 at
    the bottom, concave above)"""
    dl = d['a_c'] - d['r_root']
    L = 1.5 * dl / d['s_close']
    y = np.linspace(0, L, n)
    t = y / L
    h00, h10, h01, h11 = 2 * t**3 - 3 * t**2 + 1, t**3 - 2 * t**2 + t, -2 * t**3 + 3 * t**2, t**3 - t**2
    w = h00 * d['r_root'] + h10 * L * d['s_close'] + h01 * d['a_c'] + h11 * L * 0.0
    return np.stack([w, y], 1), L


def max_flare(d, n=3000, m=1.0):
    """target max flare from the S_B body join (half-width X_j) down to the cylinder half-width X_c, tangent angle
    theta_j (1 - S((s/L)^m)) of the arc length s from the join; returns the curve (top -> bottom) in max coordinates of
    the scaled body, and the join data"""
    Bm = body_normal() * S_B
    X_c = LREF * d['sigma_lat'] * d['a_c']
    X_j = d['beta_B'] * d['beta_J'] * d['a_c'] * S_B
    j = int(np.argmax(Bm[:, 0] >= X_j))
    f = (X_j - Bm[j - 1, 0]) / (Bm[j, 0] - Bm[j - 1, 0])
    P = Bm[j - 1] + f * (Bm[j] - Bm[j - 1])
    tg = Bm[j + 1] - Bm[j - 1]
    th = math.atan2(tg[0], tg[1])

    def run(L):
        s = np.linspace(0, L, n)
        ang = th * (1 - S((s / L) ** m))
        ds = L / (n - 1)
        x = P[0] - np.r_[0, np.cumsum(0.5 * (np.sin(ang[1:]) + np.sin(ang[:-1])) * ds)]
        y = P[1] - np.r_[0, np.cumsum(0.5 * (np.cos(ang[1:]) + np.cos(ang[:-1])) * ds)]
        return x, y
    lo, hi = 1.0, 3000.0
    for _ in range(100):
        L = 0.5 * (lo + hi)
        x, _ = run(L)
        lo, hi = (L, hi) if x[-1] > X_c else (lo, L)
    x, y = run(0.5 * (lo + hi))
    return np.stack([x, y], 1), j, P, th, X_c, X_j


def band_normal(d):
    if d.get('flare', 'law') == 'fillet':
        return band_normal_fillet(d)
    return band_normal_law(d)


def band_normal_fillet(d, n=4000):
    """RN2 fix round (RN2-V1, RN2-V3): the normal flare is a monotone (single-signed curvature) curve from the cylinder
    top (half-width a_c, vertical, zero curvature) to the B0 body at the band end P_B (half-width x_B = beta_B beta_J a_c,
    on the straight 40 deg cone of the B0 tail): a fillet whose tangent angle is theta_B S(s/A_N) over its arc A_N,
    followed by the B0 tangent line at P_B (theta_B, zero curvature, so the join is G2 with the nearly straight cone). The
    fillet arc A_N is solved so that the band axial length is c_b a1 (a1 = beta_J a_c), the length the generator's frame
    'cylneck' uses (u_J = u_B + c_b a1): u_J falls exactly on the flare start. Returns the flare (w, y) from the cylinder
    top (y = 0) to P_B and info."""
    Bn = body_normal()
    a1 = d['beta_J'] * d['a_c']
    xB = d['beta_B'] * a1
    j = int(np.argmax(Bn[:, 0] >= xB))
    f = (xB - Bn[j - 1, 0]) / (Bn[j, 0] - Bn[j - 1, 0])
    PB = Bn[j - 1] + f * (Bn[j] - Bn[j - 1])
    tg = Bn[min(j + 8, len(Bn) - 1)] - Bn[max(j - 9, 0)]
    th = math.atan2(tg[0], tg[1])
    z = np.linspace(0.0, 1.0, n)
    ang = th * S(z)
    ms, mc = np.mean(0.5 * (np.sin(ang[1:]) + np.sin(ang[:-1]))), np.mean(0.5 * (np.cos(ang[1:]) + np.cos(ang[:-1])))
    Hf = d['c_b'] * a1
    # a_c + A ms + l sin th = xB, A mc + l cos th = Hf
    M = np.array([[ms, math.sin(th)], [mc, math.cos(th)]])
    A_N, ell = np.linalg.solve(M, np.array([xB - d['a_c'], Hf]))
    if not (A_N > 0 and ell >= 0):
        raise ValueError('fillet flare not reachable: A_N %.2f mm, straight %.2f mm' % (A_N, ell))
    ds = A_N / (n - 1)
    x = d['a_c'] + np.r_[0, np.cumsum(0.5 * (np.sin(ang[1:]) + np.sin(ang[:-1])) * ds)]
    y = np.r_[0, np.cumsum(0.5 * (np.cos(ang[1:]) + np.cos(ang[:-1])) * ds)]
    m2 = max(2, int(ell / 0.25) + 1)
    t = np.linspace(0.0, ell, m2)[1:]
    x2, y2 = x[-1] + t * math.sin(th), y[-1] + t * math.cos(th)
    F = np.stack([np.r_[x, x2], np.r_[y, y2]], 1)
    return F, dict(Lb=float(F[-1, 1]), neckLawHeightMax=0.0, filletArc=float(A_N), straight=float(ell), joinAngleDeg=math.degrees(th),
                   x_B=float(xB), w_end=float(F[-1, 0]), bodyJoinY=float(PB[1]), rule='fillet')


def band_normal_law(d):
    """band_normal_m with the flare exponent m solved so that the normal band length is c_b a1 (a1 = beta_J a_c), the
    band length the generator's frame 'cylneck' uses (u_J = band end + c_b a1)"""
    target = d['c_b'] * d['beta_J'] * d['a_c']
    lo, hi = 0.3, 4.0
    flo = band_normal_m(d, lo)[1]['Lb'] - target
    for _ in range(60):
        mid = 0.5 * (lo + hi)
        fm = band_normal_m(d, mid)[1]['Lb'] - target
        if (fm > 0) == (flo > 0):
            lo, flo = mid, fm
        else:
            hi = mid
    B, info = band_normal_m(d, 0.5 * (lo + hi))
    if abs(info['Lb'] - target) > 1e-3:
        raise ValueError('band length %.3f mm not reachable (target %.3f)' % (info['Lb'], target))
    info['flareExponent'] = 0.5 * (lo + hi)
    return B, info


def band_normal_m(d, m):
    """invert the band law for the target max flare. Returns the normal flare (w, y) from the cylinder top (y = 0)
    to the band end, plus info. The part of the flare whose max half-width is below beta_J X_c (normal half-width
    below beta_J a_c) is in the neck law (y_N = Y / (LREF sigma_ax), w = X / (LREF sigma_lat))."""
    F, j, P, th, X_c, X_j = max_flare(d, m=m)
    Fy = F[:, 1] - F[-1, 1]          # max height above the flare bottom
    Fx = F[:, 0]
    Fh = Fy[0]
    X_J = LREF * d['sigma_lat'] * d['beta_J'] * d['a_c']
    Y_J = float(np.interp(X_J, Fx[::-1], Fy[::-1]))
    # neck-law part: flare bottom -> Y_J
    Yn = np.linspace(0, Y_J, 200)
    Xn = np.interp(Yn, Fy[::-1], Fx[::-1])
    w1, y1 = Xn / (LREF * d['sigma_lat']), Yn / (LREF * d['sigma_ax'])
    # band part: xi from 1 (u_J) to 0 (band end)
    xi = np.linspace(1, 0, 2000)
    sig_ax, sig_lat, ra, pl = d['sigma_ax'], d['sigma_lat'], d['r_a'], d['p_l']
    Ta = S((xi - 1 + ra) / ra)
    hp = SIG_B + (sig_ax - SIG_B) * Ta
    # int_xi^1 hp dxi (xi decreasing along the array)
    I = np.r_[0, np.cumsum(0.5 * (hp[1:] + hp[:-1]) * -np.diff(xi))]
    Lb = (Fh - Y_J) / (LREF * I[-1])
    Yb = Y_J + LREF * Lb * I
    Xb = np.interp(Yb, Fy[::-1], Fx[::-1])
    s = np.exp(np.log(SIG_B) + (np.log(sig_lat) - np.log(SIG_B)) * S(xi) ** pl)
    wb = Xb / (LREF * s)
    yb = y1[-1] + Lb * (1 - xi)
    w = np.r_[w1, wb[1:]]
    y = np.r_[y1, yb[1:]]
    return np.stack([w, y], 1), dict(Lb=float(Lb), flareMaxHeight=float(Fh), neckLawHeightMax=float(Y_J), X_c=X_c, X_j=X_j,
                                     X_J=X_J, joinAngleDeg=math.degrees(th), w_end=float(wb[-1]))


def outline(d=None):
    """right half polyline (x >= 0, y up, neck end at y = 0) and info"""
    d = dict(DESIGN, **(d or {}))
    T, L_tp = taper(d)
    y0 = L_tp
    cyl = np.array([[d['a_c'], y0], [d['a_c'], y0 + d['L_cyl']]])
    Bd, info = band_normal(d)
    Bd = Bd + np.array([0.0, y0 + d['L_cyl']])
    Bn = body_normal()
    wj = Bd[-1, 0]
    k = int(np.argmax(Bn[:, 0] >= wj))
    f = (wj - Bn[k - 1, 0]) / (Bn[k, 0] - Bn[k - 1, 0])
    yk = Bn[k - 1, 1] + f * (Bn[k, 1] - Bn[k - 1, 1])
    Bs = Bn[k:] + np.array([0.0, Bd[-1, 1] - yk])
    right = np.vstack([T, cyl[1:], Bd[1:], Bs])
    right = OL1.resample_polyline(right, 0.25)
    right[-1, 0] = 0.0
    info.update(taperLength=L_tp, cylinderBottom=y0, cylinderTop=y0 + d['L_cyl'], bandEnd=float(Bd[-1, 1]),
                bodyTop=float(right[-1, 1]), design=d)
    return right, info


def closing_mm(d):
    return (d['r_root'] - WAIST_MM / 2) / d['s_close']


def ramp_turning(d, n=4001):
    if d.get('ramp_law', 'angle') in ('shoulder', 'angle'):
        return ramp_turning_v3(d, n)
    return ramp_turning_v2(d, n)


def ramp_turning_v3(d, n=4001):
    """RN3: turning of the max 'shoulder' closing per normal mm, q (normal distance above the root pair, mm) and deg/mm"""
    sys.path.insert(0, HERE)
    import ssf_generator_rn3 as G
    p = dict(G.DEFAULTS, **{k: d[k] for k in ('sigma_ax', 'c_H', 'eta_R') + G.V3_KEYS if k in d})
    ac = d['a_c'] * 1e-3
    T = G.ramp_table_v3(p, S_B * d['beta_u'] * ac, LREF * d['sigma_lat'] * ac, ac, n)
    q = T['q'] * 1e3
    ang = T['phi']
    return q, np.degrees(np.abs(np.gradient(ang, q)))


def ramp_turning_v2(d, n=4001):
    """turning of the max rounded closing per normal mm along the ramp (generator frame 'cylneck'): q (normal distance
    from u_c, mm) and deg/mm"""
    sys.path.insert(0, HERE)
    import ssf_generator_rn3 as G
    p = dict(G.DEFAULTS, **{k: d[k] for k in ('sigma_ax', 'sigma_lat', 'c_H', 'eta_R') if k in d})
    T = G.ramp_table(p, d['a_c'] * 1e-3, n)
    X = d['a_c'] * T['b']                       # max half-width, mm
    Y = T['H'] * 1e3 * T['eta']                 # max height, mm
    q = T['q'] * 1e3
    ang = np.arctan2(np.gradient(X), np.gradient(Y))
    return q, np.degrees(np.abs(np.gradient(ang, q)))


def spacing_profile(d, info, h_close=1.5, turn_per_vertex=9.0, h_min=0.5, h_neck=3.5, h_flare=1.2, h_band=3.5, h_body=14.0,
                   band_fine=0.08, band_mid=0.35):
    """[[arc_m, spacing_m], ...] around the nozzle base (lip midpoint) along the synthesized outline. Knot zone: uniform
    h_knot = lip half-width / 1.5, so that the knot pair sits on the lip corners (arc 1.5 h_knot) and the root pair on the
    lip flare (2.5 h_knot); h_close through the waist, closing and taper; on the ramp the spacing equidistributes the
    turning of the max rounded closing (turn_per_vertex degrees per vertex, at least h_min); h_neck on the cylinder,
    h_flare from just below the flare start through u_J and the axial-law layer of the band (the max outline starts to
    turn there while the edges are still at lambda_ref), h_band in the band, h_body beyond (linear blends between the
    zones)."""
    lip_half = 0.9 * d['r_root']
    h_knot = lip_half / 1.5
    flare_len = math.hypot(lip_half - WAIST_MM / 2, FLARE_MM)
    close_len = math.hypot(d['r_root'] - WAIST_MM / 2, closing_mm(d))
    a_waist = lip_half + flare_len
    a_c = a_waist + close_len + info['taperLength']          # taper top (cylinder bottom); u_c is just below
    q, t = ramp_turning(d)
    Lk = q[-1]
    if d.get('ramp_law', 'angle') in ('shoulder', 'angle'):
        # RN3: the ramp starts at the root pair (arc a_root); normal distance ~ arc along the taper and the cylinder
        a_root = a_waist + close_len
        prof = [[0.0, h_knot], [2.6 * h_knot, h_knot], [a_waist, h_close]]
        for qq in np.linspace(0, Lk, 40):
            tt = float(np.max(t[(q >= qq - 0.6) & (q <= qq + 0.6)]))
            prof.append([a_root + qq, float(np.clip(turn_per_vertex / max(tt, 1e-6), h_min, h_close if qq < 1.0 else h_neck))])
        # the shoulder turns up to the ramp top: keep the fine spacing 1 mm beyond it, then grow to h_neck
        prof.append([a_root + Lk + 1.0, prof[-1][1]])
        a_neck = a_root + Lk + 3.0
    else:
        prof = [[0.0, h_knot], [2.6 * h_knot, h_knot], [a_waist, h_close], [a_c - 1.5, h_close]]
        for qq in np.linspace(0, Lk, 25):
            tt = float(np.max(t[(q >= qq - 1.0) & (q <= qq + 1.0)]))
            prof.append([a_c - 1.0 + qq, float(np.clip(turn_per_vertex / max(tt, 1e-6), h_min, h_neck))])
        a_neck = a_c - 1.0 + Lk + 1.0
    a_band0 = a_c + d['L_cyl']                                # flare start (cylinder top)
    if info.get('rule') == 'fillet':
        # RN2 fix round: the max/normal edge ratio r falls from 5.66 at the flare start to S_B at the band end, so the
        # normal spacing grows from h_flare (first band_fine of the band arc) to h_band (from band_mid on)
        La = info['filletArc'] + info['straight']
        prof += [[a_neck, h_neck], [max(a_neck, a_band0 - 4.0), h_neck], [a_band0 - 1.5, h_flare],
                 [a_band0 + band_fine * La, h_flare], [a_band0 + band_mid * La, h_band], [a_band0 + La, h_band],
                 [a_band0 + La + 25.0, h_body]]
        return [[a * 1e-3, h * 1e-3] for a, h in prof]
    a_J = a_band0 + info['neckLawHeightMax'] / (LREF * d['sigma_ax'])   # u_J: the axial law drops from here
    a_band1 = a_J + info['Lb'] * 1.35
    prof += [[a_neck, h_neck], [max(a_neck, a_band0 - 4.0), h_neck], [a_band0 - 1.5, h_flare], [a_J + 0.5 * info['Lb'] * d['r_a'] + 2.0, h_flare],
             [a_J + 0.5 * info['Lb'] * d['r_a'] + 5.0, h_band], [a_band1, h_band], [a_band1 + 25.0, h_body]]
    return [[a * 1e-3, h * 1e-3] for a, h in prof]


def vertex_count(right, d, prof):
    """number of outer vertices so that the resampled spacing follows prof: integral of ds / spacing over the loop,
    the loop approximated by the SVG outline with the synthesized knot (lip line, flare, waist, closing)"""
    lip_half = 0.9 * d['r_root']
    knot = np.array([[0.0, -FLARE_MM - closing_mm(d)], [lip_half, -FLARE_MM - closing_mm(d)], [WAIST_MM / 2, -closing_mm(d)],
                     [d['r_root'], 0.0]])
    half = np.vstack([knot, right[1:]])
    seg = np.linalg.norm(np.diff(half, axis=0), axis=1)
    arc = np.r_[0, np.cumsum(seg)] * 1e-3
    pa = np.array([p[0] for p in prof])
    ps = np.array([p[1] for p in prof])
    sp = np.interp(0.5 * (arc[1:] + arc[:-1]), pa, ps)
    return int(round(2 * np.sum(seg * 1e-3 / sp)))


def axis_steiner(d, info, prof, h_grid, top_factor=1.6, k=1.1, h_lo=0.8, y_start=None):
    """extra interior points on the nozzle axis (compile frame, m) from y_start (default the SVG base, the top of the
    synthesized closing; mm above it) up to the band level where the normal half-width reaches top_factor x a_c; spacing
    k x the boundary spacing at the same height (at least h_lo mm)"""
    lip_half = 0.9 * d['r_root']
    flare_len = math.hypot(lip_half - WAIST_MM / 2, FLARE_MM)
    close_len = math.hypot(d['r_root'] - WAIST_MM / 2, closing_mm(d))
    arc_base = lip_half + flare_len + close_len          # arc at the SVG base (y = 0), approximately
    right, _ = outline(d)
    y_top = float(np.interp(top_factor * d['a_c'], right[:, 0][right[:, 1] > 1.0], right[:, 1][right[:, 1] > 1.0]))
    pa = np.array([p[0] for p in prof]) * 1e3
    ps = np.array([p[1] for p in prof]) * 1e3
    y = 0.0 if y_start is None else y_start
    pts = []
    while y < y_top:
        pts.append([0.2, -0.5 + y * 1e-3])
        h = max(h_lo, k * float(np.interp(arc_base + max(y, 0.0), pa, ps)))
        y += h
    return pts


def write_svg(right, path):
    OL1.write_svg(right, path)


SPACING_KEYS = ('h_close', 'turn_per_vertex', 'h_min', 'h_neck', 'h_flare', 'h_band', 'h_body', 'band_fine', 'band_mid')

STEINER_SPACING_MM = 17.0    # interior grid spacing, as the 1.x-density round (mean edge 10.5 mm x 1.6)


def overrides(d, prof, count, note, steiner=None):
    c = closing_mm(d)
    L = c + FLARE_MM
    return dict(metersPerPixel=1e-4, neckWidth=2 * d['r_root'] / 1000, neckLength=L / 1000, nozzleKnotPosition=c / L,
                nozzleKnotWidthRatio=WAIST_MM / (2 * d['r_root']), nozzleLipWidthRatio=0.9, maxLambdaFraction=LFRAC,
                deflatedEllipseAxisRatio=1.35, vertexCount=count, neckSpacing=prof, legacyThroatAreaTolerance=1.0, throatSides=[],
                steinerSpacing=STEINER_SPACING_MM * 1e-3, extraSteinerPoints=steiner or [], note=note)
