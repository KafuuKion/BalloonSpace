"""Round-neck batch (RN-2026-09-25): normal-state outlines of the round candidates as balloonc inputs.

A candidate = body x neck. Everything is built in millimetres with y up and the nozzle axis pointing down, then written
as balloon-assets style SVG (1 px = 0.1 mm, y down) with a knot decal below the neck end and an overrides JSON
(metersPerPixel 1e-4, so the SVG is not rescaled by area; neck and knot parameters of NozzleSynthesis).

Right half of the outline, from the neck end upwards:
  tube    straight segment from (r_root, 0) to (a_top, L_t), r_root = 10.75 mm (the 21.5 mm unified neck root width of
          the 1.x overrides, 2026-09-18), a_top = flare x r_root;
  fillet  cubic Bezier from the tube top (tangent = tube direction) to the body point P_b whose half-width is
          a_top + fillet_w (tangent = body tangent), handles 0.5 |P_b - tube top|; the body is placed so that its
          surface at half-width a_top lies fillet_d above the tube top;
  body    the body profile from P_b to the top pole.
Bodies (all scaled to a normal width of 304.8 mm, 12 in):
  'cur'    the 1.x round SVG body path (balloon-assets/round-ice-front.svg, the teardrop), cubic segments sampled;
  'egg'    x = R sin t (1 + k cos t), y = B cos t (t = 0 top, pi bottom): a latex-round silhouette, widest above the
           centre and narrowing gently towards the neck (k > 0), aspect B/R;
  'sphere' the same with k and aspect close to a circle.
The knot block (NozzleSynthesis: root width 21.5 mm, waist 0.35, lip 0.9) is placed by the overrides: neckLength =
closing + flare, nozzleKnotPosition = closing / neckLength, so the waist and the lip flare keep the 1.x round sizes
(waist 7.5 mm, lip 19.35 mm, flare 6.3 mm) and only the tube-to-waist closing is short.
"""
import json
import math
import os

import numpy as np

R_ROOT = 10.75
FLARE_MM = 6.3          # 1.x round: lip at 42 mm, waist at 0.85 x 42 = 35.7 mm
WIDTH = 304.8
CUR_PATH = [((1710, 683), (1728, 683), (1739, 666), (1758, 644)),
            ((1758, 644), (1800, 598), (1843, 542), (1840, 471)),
            ((1840, 471), (1837, 401), (1782, 350), (1710, 350))]   # right half of the 1.x round body path


def bez(p0, p1, p2, p3, m):
    t = np.linspace(0, 1, m)[:, None]
    p0, p1, p2, p3 = map(np.asarray, (p0, p1, p2, p3))
    return (1 - t) ** 3 * p0 + 3 * (1 - t) ** 2 * t * p1 + 3 * (1 - t) * t ** 2 * p2 + t ** 3 * p3


def body_profile(kind, k=0.0, aspect=1.0, m=1200):
    """right half of the body, bottom (pole or tip) to top, x >= 0, y up, bottom at y = 0, width scaled to WIDTH"""
    if kind == 'cur':
        pts = [bez(*seg, 400)[(1 if i else 0):] for i, seg in enumerate(CUR_PATH)]
        P = np.vstack(pts).astype(float)
        P[:, 0] -= 1710
        P[:, 1] = 683 - P[:, 1]
    else:
        t = np.linspace(math.pi, 0, m)
        P = np.stack([np.sin(t) * (1 + k * np.cos(t)), aspect * (np.cos(t) + 1)], 1)
    s = (WIDTH / 2) / P[:, 0].max()
    return P * s


def resample_polyline(P, step):
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    s = np.linspace(0, d[-1], max(2, int(d[-1] / step) + 1))
    return np.stack([np.interp(s, d, P[:, 0]), np.interp(s, d, P[:, 1])], 1)


def neck_curve(neck):
    """right-half neck profile (half-width, height) from the neck end (0) upwards.
    kind 'tube': straight or power flare from R_ROOT to flare x R_ROOT at L_t.
    kind 'horn': W(y) = R_ROOT + c (exp(kappa y) - 1) with W(L_t) = flare x R_ROOT, continued up to W = horn_end x R_ROOT
    (the neck widens slowly first and then opens exponentially into the body, the trumpet of a real latex neck)."""
    a_top = neck['flare'] * R_ROOT
    L_t = neck['L_t']
    if neck.get('kind', 'tube') == 'horn':
        kap = neck['kappa']
        c = (a_top - R_ROOT) / math.expm1(kap * L_t)
        y_end = math.log1p((neck['horn_end'] * R_ROOT - R_ROOT) / c) / kap
        yy = np.linspace(0, y_end, 400)
        return np.stack([R_ROOT + c * np.expm1(kap * yy), yy], 1)
    pw = neck.get('power', 1.0)
    yy = np.linspace(0, L_t, 200)
    return np.stack([R_ROOT + (a_top - R_ROOT) * (yy / L_t) ** pw, yy], 1)


def outline(body, neck):
    """body: dict(kind, k, aspect); neck: dict(kind, L_t, flare, [power | kappa, horn_end], fillet_w, fillet_d, handle).
    The body is placed so that its surface at the half-width of the neck curve's end lies fillet_d above that end; a
    cubic Bezier (tangents of the neck end and of the body) joins the neck end to the body point of half-width
    end + fillet_w. Returns (right half polyline from the neck-end corner up to the top pole, info)."""
    Bp = body_profile(body['kind'], body.get('k', 0.0), body.get('aspect', 1.0))
    tube = neck_curve(neck)
    T0 = tube[-1]
    a_end = float(T0[0])
    i0 = int(np.argmax(Bp[:, 0] >= a_end))
    y_at = np.interp(a_end, Bp[i0 - 1:i0 + 1, 0], Bp[i0 - 1:i0 + 1, 1]) if i0 > 0 else Bp[0, 1]
    shift = T0[1] + neck['fillet_d'] - y_at
    B = Bp + np.array([0.0, shift])
    ib = int(np.argmax(B[:, 0] >= a_end + neck['fillet_w']))
    Pb = B[ib]
    tb = B[ib + 1] - B[ib - 1]
    tb /= np.linalg.norm(tb)
    t0 = tube[-1] - tube[-2]
    t0 /= np.linalg.norm(t0)
    h = neck.get('handle', 0.5) * np.linalg.norm(Pb - T0)
    fil = bez(T0, T0 + h * t0, Pb - h * tb, Pb, 80)
    right = np.vstack([tube, fil[1:], B[ib + 1:]])
    right = resample_polyline(right, 0.5)
    right[-1, 0] = 0.0
    info = dict(neckEnd=T0.tolist(), bodyShift=float(shift), filletEnd=Pb.tolist(), bodyTop=float(right[-1, 1]),
                bodyBottomPole=float(B[0, 1]), bodyWidth=float(2 * B[:, 0].max()))
    return right, info


def write_svg(right, path):
    """full loop (counter-clockwise in y-up) + decal; 1 px = 0.1 mm, y down (SVG)"""
    left = right[::-1] * np.array([-1.0, 1.0])
    loop = np.vstack([np.array([[0.0, 0.0]]), right, left[1:]])   # bottom centre, right side up, left side down
    # SVG: x_px = 10 x + 2000, y_px = 5000 - 10 y
    X = 10 * loop[:, 0] + 2000
    Y = 5000 - 10 * loop[:, 1]
    d = 'M' + ' L'.join(f'{x:.3f} {y:.3f}' for x, y in zip(X, Y)) + ' Z'
    # knot decal (only its box matters to balloonc: centre below the neck end; sizes are overridden)
    dx0, dx1, dy0, dy1 = 2000 - 107.5, 2000 + 107.5, 5000 + 20, 5000 + 220
    decal = f'M{dx0} {dy0} L{dx1} {dy0} L{dx1 - 40} {dy1} L{dx0 + 40} {dy1} Z'
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="4000" height="6000"><path d="{d}" fill="#BBDDE3"/>'
           f'<path d="{decal}" fill="#90AFB5"/></svg>\n')
    with open(path, 'w') as f:
        f.write(svg)


def overrides(closing_mm, note):
    L = closing_mm + FLARE_MM
    return dict(metersPerPixel=1e-4, neckWidth=0.0215, neckLength=L / 1000, nozzleKnotPosition=closing_mm / L,
                nozzleKnotWidthRatio=0.35, nozzleLipWidthRatio=0.9, maxLambdaFraction=0.995, deflatedEllipseAxisRatio=1.35,
                note=note)
