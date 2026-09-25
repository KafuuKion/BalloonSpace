# P3-D2a quasi-static preview renderer (offscreen, matplotlib Agg + ffmpeg).
# Input: results/sequences/<name>.json from `run-gates.sh preview` (LFPreview.swift). Output: preview/<name>.mp4 and
# preview/<name>-frames.png. Kinematic only: allocation-layer fills, per-triangle tri-state local shapes stitched by least
# squares; not Kernel dynamics.
import json, sys, os, numpy as np, matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.collections import PolyCollection
from matplotlib import animation
plt.rcParams['font.family'] = ['PingFang HK', 'Hiragino Sans', 'Arial Unicode MS', 'sans-serif']
plt.rcParams['axes.unicode_minus'] = False

NOTE = '分配层准静态（运动学：按分配结果逐三角取三态局部形状、最小二乘拼接；不是核动态，未接真实气量动力学）'
SET_CN = {'baseline': '基线', 'kappa': 'κ（低分支窄度）', 'beta': 'β_k（区域厚度）'}
TIER_CN = {'default': '颈部柔软度默认', 'low': '调低', 'very-low': '很低'}

def load(path):
    d = json.load(open(path))
    T = np.array(d['triangles']); nv = T.max() + 1
    for p in d['panels']:
        for f in p['frames']:
            f['X'] = np.array(f['x']).reshape(-1, 2)
            f['tf'] = np.array(f['tf'])
    return d, T

def outline(d, X):
    return [X[np.array(l + [l[0]])] for l in d['loops']]

def render(path, outdir):
    d, T = load(path)
    name = d['name']
    panels = d['panels']
    tiers = sorted({p['tier'] for p in panels}, key=['default', 'low', 'very-low'].index)
    settings = ['baseline', 'kappa', 'beta']
    rows = len(tiers)
    grid = [[next(p for p in panels if p['tier'] == t and p['setting'] == s) for s in settings] for t in tiers]
    groups = d['groups']
    single = rows == 1
    nfr = min(len(p['frames']) for p in panels)
    allX = np.vstack([f['X'] for p in panels for f in p['frames']])
    lo, hi = allX.min(0), allX.max(0)
    pad = 0.03 * (hi - lo).max()
    fig_h = 4.2 * rows + (3.0 if single else 0) + 0.8
    fig = plt.figure(figsize=(15, fig_h), dpi=80)
    gs = fig.add_gridspec(rows + (1 if single else 0), 3, height_ratios=[4.2] * rows + ([3.0] if single else []),
                          left=0.04, right=0.99, top=1 - 0.8 / fig_h, bottom=0.05, hspace=0.25, wspace=0.08)
    cmap = matplotlib.colormaps['viridis']
    polys, lines, texts = {}, {}, {}
    for r, t in enumerate(tiers):
        for c, s in enumerate(settings):
            ax = fig.add_subplot(gs[r, c])
            ax.set_xlim(lo[0] - pad, hi[0] + pad); ax.set_ylim(lo[1] - pad, hi[1] + pad)
            ax.set_aspect('equal'); ax.set_xticks([]); ax.set_yticks([])
            f0 = grid[r][c]['frames'][0]
            pc = PolyCollection(f0['X'][T], array=f0['tf'], cmap=cmap, clim=(0, 1), edgecolors='none')
            ax.add_collection(pc)
            ls = [ax.plot(*o.T, 'k-', lw=0.8)[0] for o in outline(d, f0['X'])]
            title = SET_CN[s] + ('' if single else '，' + TIER_CN[t] + f"（m={grid[r][c]['m']:.3g}）")
            ax.set_title(title, fontsize=11)
            tx = ax.text(0.02, 0.98, '', transform=ax.transAxes, va='top', fontsize=9, family='monospace')
            polys[(r, c)] = pc; lines[(r, c)] = ls; texts[(r, c)] = tx
    curves = {}
    if single:
        for c, s in enumerate(settings):
            ax = fig.add_subplot(gs[rows, c])
            fr = grid[0][c]['frames']
            t = np.array([f['t'] for f in fr]); G = np.array([f['g'] for f in fr])
            for gi, gname in enumerate(groups):
                ax.plot(t, G[:, gi], lw=1.2, label=gname)
            ax.set_ylim(0, 0.75); ax.set_xlim(t[0], t[-1]); ax.grid(alpha=0.3)
            ax.set_xlabel('t (s)'); ax.set_ylabel('f^λ（区域λ线性fill）' if c == 0 else '')
            if c == 0: ax.legend(fontsize=7, ncol=4, loc='upper left')
            curves[c] = ax.axvline(t[0], color='k', lw=0.8)
    fig.suptitle(f'{name}：{NOTE}', fontsize=10)
    cb = fig.add_axes([0.992, 0.35, 0.006, 0.3]); fig.colorbar(polys[(0, 0)], cax=cb)
    def update(i):
        for (r, c), pc in polys.items():
            f = grid[r][c]['frames'][i]
            pc.set_verts(f['X'][T]); pc.set_array(f['tf'])
            for ln, o in zip(lines[(r, c)], outline(d, f['X'])): ln.set_data(o[:, 0], o[:, 1])
            g = dict(zip(groups, f['g']))
            extra = f"  颈 {g['NECK']:.2f}" if 'NECK' in g else ''
            texts[(r, c)].set_text(f"t {f['t']:5.2f} s  F {f['F']:.3f}  Λ {f['L']:.3f}{extra}")
        for c, ln in curves.items():
            t = grid[0][c]['frames'][i]['t']; ln.set_xdata([t, t])
        return []
    os.makedirs(outdir, exist_ok=True)
    # key frame strip
    Fs = np.array([f['F'] for f in grid[0][0]['frames'][:nfr]])
    qs = (0.04, 0.1, 0.2, 0.3, 0.4, 0.47, 0.5, 0.55) if single else (0.05, 0.3, 0.5, 0.6, 0.75, 0.85, 0.95, 1.0 - 1e-6)
    keys = np.array([int(np.argmax(Fs >= q)) if (Fs >= q).any() else nfr - 1 for q in qs])
    fk, axk = plt.subplots(rows * 3, len(keys), figsize=(3 * len(keys), 3.0 * rows * 3), dpi=70)
    axk = np.atleast_2d(axk)
    for r, t in enumerate(tiers):
        for c, s in enumerate(settings):
            for j, i in enumerate(keys):
                ax = axk[r * 3 + c, j]; f = grid[r][c]['frames'][i]
                ax.add_collection(PolyCollection(f['X'][T], array=f['tf'], cmap=cmap, clim=(0, 1), edgecolors='none'))
                for o in outline(d, f['X']): ax.plot(*o.T, 'k-', lw=0.6)
                ax.set_xlim(lo[0] - pad, hi[0] + pad); ax.set_ylim(lo[1] - pad, hi[1] + pad); ax.set_aspect('equal')
                ax.set_xticks([]); ax.set_yticks([])
                lab = SET_CN[s] + ('' if single else ' ' + TIER_CN[t])
                ax.set_title(f"{lab}  t={f['t']:.1f}s F={f['F']:.2f}", fontsize=8)
    fk.suptitle(f'{name} 关键帧：{NOTE}', fontsize=10)
    fk.tight_layout(); fk.savefig(os.path.join(outdir, f'{name}-frames.png')); plt.close(fk)
    if os.environ.get('SKIP_VIDEO'):
        plt.close(fig); print('stills only', name); return
    ani = animation.FuncAnimation(fig, update, frames=nfr, blit=False)
    ani.save(os.path.join(outdir, f'{name}.mp4'), writer=animation.FFMpegWriter(fps=30, bitrate=2400))
    plt.close(fig)
    print('wrote', name, nfr, 'frames')

if __name__ == '__main__':
    for p in sys.argv[2:]:
        render(p, sys.argv[1])
