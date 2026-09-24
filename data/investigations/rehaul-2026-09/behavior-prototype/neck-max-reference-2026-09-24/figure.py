"""Overlay figure: normal, SSF max (proportional) and Q67 max, whole shape and neck close-up (results/q67-*.png)."""
import json
import os

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import numpy as np

from neckref import SHAPES, Shape

HERE = os.path.dirname(__file__)
res = json.load(open(os.path.join(HERE, 'results/q67.json')))
fig, axes = plt.subplots(2, len(SHAPES), figsize=(3.2 * len(SHAPES), 7.5))
for k, s in enumerate(SHAPES):
    sh = Shape(s, 'ssf')
    Q = np.array(res[s]['Q67maxBoundary'])
    # align SSF max and Q67 at the body centroid for display (Q67 differs by a rigid translation on the body)
    ids = [i for (i, j, c) in sh.ecls if c in ('body', 'ear', 'stem')]
    Q = Q - Q[ids].mean(0) + sh.M[ids].mean(0)
    n = sh.outer['count']
    for row, lim in ((0, None), (1, 0.12)):
        ax = axes[row, k]
        for X, col, lab in ((sh.N, '#888888', 'normal'), (sh.M, '#3b7dd8', 'SSF max (proportional)'), (Q, '#d8553b', 'Q67 max')):
            B = np.vstack([X[:n], X[:1]])
            ax.plot(B[:, 0] * 1e3, B[:, 1] * 1e3, color=col, lw=1.0, label=lab)
            for h0, hc in sh.holes:
                H = np.vstack([X[h0:h0 + hc], X[h0:h0 + 1]])
                ax.plot(H[:, 0] * 1e3, H[:, 1] * 1e3, color=col, lw=0.8)
        ax.set_aspect('equal')
        if lim:
            c = (Q[sh.lips[0]] + Q[sh.lips[1]]) / 2 * 1e3 - sh.ax * 40
            ax.set_xlim(c[0] - 70, c[0] + 70)
            ax.set_ylim(c[1] - 70, c[1] + 70)
        ax.set_title(s if row == 0 else s + ' neck (mm)', fontsize=9)
        ax.tick_params(labelsize=6)
axes[0, 0].legend(fontsize=6, loc='upper left')
fig.tight_layout()
fig.savefig(os.path.join(HERE, 'results/q67-overlay.png'), dpi=110)
