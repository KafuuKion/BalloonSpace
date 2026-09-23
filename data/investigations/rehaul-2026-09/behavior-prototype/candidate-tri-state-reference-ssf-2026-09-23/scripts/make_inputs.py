"""Write the synthetic and new SVG inputs (design doc 10.1) into ../inputs/svg/ as <name>-ice-front.svg,
plus the rabbit-cookie neck-length sweep override files into ../inputs/necksweep-overrides/L<mm>/rabbit-cookie.json.
Geometry is written in math coordinates (y up, 1 px about 1 mm after balloonc's 12-inch area scaling) and flipped to SVG.
Every shape except new-cloud-nodecal carries a small knot decal below its base point, which is how balloonc
(Sources/balloonc/SVGOutline.swift:191-225) finds the nozzle; new-cloud-nodecal has none, so balloonc falls back to the
lowest point without a synthesized neck."""
import json
import math
import os

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
SVG_DIR = os.path.join(BASE, 'inputs', 'svg')
SWEEP_DIR = os.path.join(BASE, 'inputs', 'necksweep-overrides')
CX, CY = 500.0, 500.0


def circle(r, c=(0.0, 0.0), n=240, a0=0.0):
    t = a0 + np.linspace(0, 2 * np.pi, n, endpoint=False)
    return np.stack([c[0] + r * np.cos(t), c[1] + r * np.sin(t)], 1)


def ellipse(a, b, c=(0.0, 0.0), n=240):
    t = np.linspace(0, 2 * np.pi, n, endpoint=False)
    return np.stack([c[0] + a * np.cos(t), c[1] + b * np.sin(t)], 1)


def polar(fun, n=360):
    t = np.linspace(0, 2 * np.pi, n, endpoint=False)
    r = fun(t)
    return np.stack([r * np.cos(t), r * np.sin(t)], 1)


def arc(c, r, a, b, n):
    t = np.linspace(a, b, n)
    return np.stack([c[0] + r * np.cos(t), c[1] + r * np.sin(t)], 1)


def c_hole(ro, ri, gap_deg, n=60):
    """Annular-sector (C) hole opening to +x, rounded ends; not star-shaped."""
    g = math.radians(gap_deg / 2)
    rc = 0.5 * (ro - ri)
    rm = 0.5 * (ro + ri)
    pts = [arc((0, 0), ro, g, 2 * np.pi - g, 3 * n)]
    e1 = (rm * math.cos(-g), rm * math.sin(-g))
    pts.append(arc(e1, rc, -g, -g + np.pi, n)[1:-1])
    pts.append(arc((0, 0), ri, 2 * np.pi - g, g, 2 * n))
    e0 = (rm * math.cos(g), rm * math.sin(g))
    pts.append(arc(e0, rc, g + np.pi, g + 2 * np.pi, n)[1:-1])
    return np.vstack(pts)


def u_arm_outline(R=130.0, leg=(45.0, 75.0), bottom=-200.0):
    """Circle body with two legs hanging down on both sides of the (future) neck: the neck sits in a U-shaped bay."""
    xi, xo = leg
    yi, yo = -math.sqrt(R * R - xi * xi), -math.sqrt(R * R - xo * xo)
    rc = 0.5 * (xo - xi)
    cyb = bottom + rc
    pts = []
    # right leg: from inner-right body point down, round bottom, up outer side
    pts.append(np.array([[xi, yi]]))
    pts.append(np.stack([np.full(30, xi), np.linspace(yi, cyb, 30)], 1)[1:])
    pts.append(arc(((xi + xo) / 2, cyb), rc, np.pi, 2 * np.pi, 20)[1:])
    pts.append(np.stack([np.full(30, xo), np.linspace(cyb, yo, 30)], 1)[1:])
    a_r = math.atan2(yo, xo)            # about -35 deg
    a_l = math.atan2(yo, -xo)           # about -145 deg
    pts.append(arc((0, 0), R, a_r, a_l + 2 * np.pi, 200)[1:])
    # left leg: down outer side, round bottom, up inner side
    pts.append(np.stack([np.full(30, -xo), np.linspace(yo, cyb, 30)], 1)[1:])
    pts.append(arc((-(xi + xo) / 2, cyb), rc, np.pi, 2 * np.pi, 20)[1:])
    pts.append(np.stack([np.full(30, -xi), np.linspace(cyb, yi, 30)], 1)[1:])
    # body bottom between the legs (the neck base), from -xi to +xi
    a0 = math.atan2(yi, -xi)
    a1 = math.atan2(yi, xi)
    pts.append(arc((0, 0), R, a0, a1, 40)[1:-1])
    return np.vstack(pts)


def tadpole_outline():
    a, b = 120.0, 110.0
    t0, t1 = math.radians(22), math.radians(40)
    body = np.stack([a * np.cos(np.linspace(t1, t0 + 2 * np.pi, 300)), b * np.sin(np.linspace(t1, t0 + 2 * np.pi, 300))], 1)
    p0 = np.array([a * math.cos(t0), b * math.sin(t0)])
    p1 = np.array([a * math.cos(t1), b * math.sin(t1)])
    base = 0.5 * (p0 + p1)
    L = 175.0
    tau = np.linspace(0, 1, 60)
    d = np.array([math.cos(math.radians(38)), math.sin(math.radians(38))])
    nrm = np.array([-d[1], d[0]])
    cl = base[None, :] + (tau * L)[:, None] * d[None, :] + (20 * np.sin(np.pi * tau))[:, None] * nrm[None, :]
    hw0 = 0.5 * np.linalg.norm(p1 - p0)
    hw = hw0 + (7.0 - hw0) * tau
    # tangent-based normals of the curved centreline
    tg = np.gradient(cl, axis=0)
    tg /= np.linalg.norm(tg, axis=1)[:, None]
    nn = np.stack([-tg[:, 1], tg[:, 0]], 1)
    lower = cl - hw[:, None] * nn
    upper = cl + hw[:, None] * nn
    lower[0], upper[0] = p0, p1
    outside = lambda Q: (Q[:, 0] / a) ** 2 + (Q[:, 1] / b) ** 2 > 1.0 + 1e-9
    keep_l = np.r_[True, outside(lower[1:])]
    keep_u = np.r_[True, outside(upper[1:])]
    lower, upper = lower[keep_l], upper[keep_u]
    tip_c = cl[-1]
    ang = math.atan2(tg[-1, 1], tg[-1, 0])
    tip = arc(tip_c, hw[-1], ang - np.pi / 2, ang + np.pi / 2, 16)[1:-1]
    return np.vstack([body[:-1], lower, tip, upper[::-1][:-1]])


def to_svg_d(loops):
    parts = []
    for L in loops:
        q = [(CX + x, CY - y) for x, y in L]
        parts.append('M' + ' L'.join(f'{x:.3f} {y:.3f}' for x, y in q) + ' Z')
    return ' '.join(parts)


def decal_below(outline, w=20.0, h=14.0, anchor=None):
    if anchor is None:
        anchor = outline[int(np.argmin(outline[:, 1]))]
    x, y = anchor
    top = y - 2.0
    return [np.array([[x - w / 2, top], [x + w / 2, top], [x + w * 0.35, top - h], [x - w * 0.35, top - h]])]


def write(name, outer, holes=(), decal=True, anchor=None):
    loops = [outer] + list(holes)
    body = f'<path d="{to_svg_d(loops)}" fill="#BBDDE3" fill-rule="evenodd"/>'
    extra = ''
    if decal:
        extra = f'<path d="{to_svg_d(decal_below(outer, anchor=anchor))}" fill="#BBDDE3"/>'
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="1000" height="1000">{body}{extra}</svg>\n'
    with open(os.path.join(SVG_DIR, f'{name}-ice-front.svg'), 'w') as f:
        f.write(svg)


SYNTH = ['syn-disc', 'syn-ellhole25', 'syn-ellhole5', 'syn-offcentre', 'syn-thinring', 'syn-twohole', 'syn-chole', 'syn-uarm']
NEW = ['new-flower6', 'new-star5', 'new-tadpole', 'new-glasses', 'new-cloud-nodecal']
SWEEP_MM = [14.0, 14.5, 15.0, 15.5, 16.0, 16.25, 16.5, 16.75, 17.0, 17.5, 18.0, 18.5, 19.0, 19.5, 20.0, 20.5, 21.0, 21.5, 22.0, 22.5, 23.0]


def main():
    os.makedirs(SVG_DIR, exist_ok=True)
    R = 150.0
    write('syn-disc', circle(R))
    write('syn-ellhole25', circle(R), [ellipse(0.25 * R, 0.10 * R)])
    write('syn-ellhole5', circle(R), [ellipse(0.35 * R, 0.07 * R)])
    write('syn-offcentre', circle(R), [circle(0.25 * R, (0.70 * R, 0.0))])
    write('syn-thinring', circle(R), [circle(0.90 * R)])
    write('syn-twohole', circle(R), [circle(0.20 * R, (-0.45 * R, 0.10 * R)), circle(0.20 * R, (0.45 * R, 0.10 * R))])
    write('syn-chole', circle(R), [c_hole(0.50 * R, 0.28 * R, 80.0)])
    write('syn-uarm', u_arm_outline(), anchor=(0.0, -130.0))
    # new shape-like SVGs
    write('new-flower6', polar(lambda t: R * (1 + 0.22 * np.cos(6 * (t + np.pi / 2)))))
    write('new-star5', polar(lambda t: R * (1 + 0.30 * np.cos(5 * (t + np.pi / 2)))))
    write('new-tadpole', tadpole_outline())
    sq = lambda t: np.stack([170 * np.sign(np.cos(t)) * np.abs(np.cos(t)) ** 0.6, 105 * np.sign(np.sin(t)) * np.abs(np.sin(t)) ** 0.6], 1)
    tt = np.linspace(0, 2 * np.pi, 360, endpoint=False)
    write('new-glasses', sq(tt), [circle(45.0, (-78.0, 5.0)), circle(45.0, (78.0, 5.0))])
    write('new-cloud-nodecal', polar(lambda t: R * (1 + 0.10 * np.cos(5 * t + 0.4) + 0.05 * np.sin(3 * t))), decal=False)
    # neck-length sweep overrides (rabbit-cookie override file points, balloon-assets/overrides/rabbit-cookie.json note)
    for L in SWEEP_MM:
        d = os.path.join(SWEEP_DIR, f'L{L:.2f}')
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, 'rabbit-cookie.json'), 'w') as f:
            json.dump(dict(neckWidth=0.0215, neckLength=L / 1000.0), f)
    print('wrote', len(SYNTH) + len(NEW), 'svgs and', len(SWEEP_MM), 'sweep overrides')


if __name__ == '__main__':
    main()
