"""Write multi-hole thin-web SVG inputs for the product rule 1 check (rho_tube of the total hole share), in the format of
candidate-tri-state-reference-ssf-2026-09-23/scripts/make_inputs.py (write() with a knot decal below the base point):
a squircle outer loop (as new-glasses) with two large squircle windows whose shares are each below 0.497 while the
total exceeds 0.7213, so that the per-hole rule of the Python generator shrinks the max outer loop; and syn-twoport, two
smaller windows with thick webs (shares 0.175 each, total 0.350, rho_tube 0.247 per hole and 0.563 for the total), for an
asset-level check of rule 1 at a lowered rho_H (below 0.563) that the certifier can pass.
Usage: python3 make_twowindow.py <svgdir> [<name>...]   (all shapes when no name is given)"""
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.abspath(os.path.join(HERE, '..', '..', 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts')))
import make_inputs as mi  # noqa: E402


def squircle(a, b, c=(0.0, 0.0), p=0.6, n=360):
    t = np.linspace(0, 2 * np.pi, n, endpoint=False)
    return np.stack([c[0] + a * np.sign(np.cos(t)) * np.abs(np.cos(t)) ** p, c[1] + b * np.sign(np.sin(t)) * np.abs(np.sin(t)) ** p], 1)


def area(Q):
    x, y = Q[:, 0], Q[:, 1]
    return 0.5 * abs(np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y))


if __name__ == '__main__':
    mi.SVG_DIR = sys.argv[1]
    outer = squircle(170.0, 105.0)
    Ao = area(outer)
    shapes = {'syn-twowindow': (75.0, 88.0, 84.0, 0.40), 'syn-twowindow-b': (74.0, 86.0, 83.0, 0.42), 'syn-twoport': (52.0, 62.0, 80.0, 0.70)}
    for name, (ha, hb, cx, p) in shapes.items():
        if len(sys.argv) > 2 and name not in sys.argv[2:]:
            continue
        holes = [squircle(ha, hb, (-cx, 3.0), p, 240), squircle(ha, hb, (cx, 3.0), p, 240)]
        f = [area(h) / Ao for h in holes]
        print(name, 'shares', [round(v, 4) for v in f], 'total', round(sum(f), 4))
        mi.write(name, outer, holes)
