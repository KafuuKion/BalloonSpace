# Region figure of the P3-D2a registration dump (LFDumpMain output): regions coloured, index at the centroid, neck hatched.
import json, sys, numpy as np, matplotlib
matplotlib.use('Agg'); import matplotlib.pyplot as plt
from matplotlib import cm
d = json.load(open(sys.argv[1])); out = sys.argv[2]
fig, axs = plt.subplots(2, 4, figsize=(22, 11))
for ax, s in zip(axs.flat, d):
    X = np.array(s['positions']); T = np.array(s['triangles']); L = np.array(s['labels'])
    K = s['K']; cmap = matplotlib.colormaps['tab20']
    tl = np.array([np.bincount(L[t], minlength=K).argmax() for t in T])
    for ti, t in enumerate(T):
        r = s['regions'][tl[ti]]
        ax.fill(X[t, 0], X[t, 1], color='k' if r['neck'] else cmap(tl[ti] % 20), alpha=0.55, lw=0)
    ax.triplot(X[:, 0], X[:, 1], T, lw=0.2, color='w')
    for r in s['regions']:
        c = r['centroid']; ax.text(c[0], c[1], str(r['index']), fontsize=8, ha='center', va='center', color='k',
                                   bbox=dict(fc='w', alpha=0.6, lw=0, pad=0.5))
    ax.set_aspect('equal'); ax.set_title(f"{s['shape']}  K={K} (neck={s['neckRegion']})")
for ax in axs.flat[len(d):]: ax.axis('off')
plt.tight_layout(); plt.savefig(out, dpi=70)
