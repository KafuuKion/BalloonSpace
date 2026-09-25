#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import json, math, os
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import matplotlib.font_manager as fm

REPO = '~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-round-neck-2026-09-25'
LEGACY_DIR = os.path.join(REPO, 'Resources/meshes')
OUT_DIR = os.path.join(REPO, 'data/investigations/rehaul-2026-09/behavior-prototype/shape-sizes-2026-09-25/figures')
os.makedirs(OUT_DIR, exist_ok=True)

SHAPES = ['round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie', 'donut']
SHAPE_CN = {
    'round': 'round（圆形）', 'notes': 'notes（音符）', 'bunny': 'bunny（兔头+双耳）',
    'heart': 'heart（心形）', 'treble': 'treble（高音谱号）',
    'rabbit-cookie': 'rabbit-cookie（兔饼干，头+单耳）', 'donut': 'donut（甜甜圈）',
}
M2CM = 100.0

# 中文字体（优先系统苹方/黑体，找不到则用默认，图中中文可能缺字，用英文兜底标签）
for fname in ['PingFang.ttc', 'STHeiti Medium.ttc', 'Hiragino Sans GB.ttc']:
    p = f'/System/Library/Fonts/{fname}'
    if os.path.exists(p):
        fm.fontManager.addfont(p)
        plt.rcParams['font.family'] = fm.FontProperties(fname=p).get_name()
        break
plt.rcParams['axes.unicode_minus'] = False

PARTS = {
    'bunny': {'ear1': ('range', 24, 44), 'ear2': ('range', 51, 70)},
    'rabbit-cookie': {'ear': ('range', 22, 46)},
    'heart': {'lobe_right': ('range', 2, 48), 'lobe_left': ('range', 48, 93)},
    'notes': {'head1': ('wrap', 75, 13), 'gap': ('range', 14, 32),
              'head2': ('range', 34, 50), 'beam': ('range', 51, 74)},
    'treble': {'tailcurl': ('range', 78, 90)},
}
PART_LABEL = {
    'ear1': 'ear1 耳1', 'ear2': 'ear2 耳2', 'ear': 'ear 耳',
    'lobe_right': 'lobe-R 右瓣', 'lobe_left': 'lobe-L 左瓣',
    'head1': 'head1 音符头1', 'head2': 'head2 音符头2', 'beam': 'beam 横梁', 'gap': 'gap 豁口(近似)',
    'tailcurl': 'tail curl 尾卷',
}

def idx_range(a, b, n):
    if a <= b:
        return list(range(a, b + 1))
    return list(range(a, n)) + list(range(0, b + 1))

def load(shape):
    with open(os.path.join(LEGACY_DIR, f'{shape}.balloonmesh')) as f:
        return json.load(f)

def outer_hole(d, state):
    pts = d['keyframes'][state]
    n = len(pts)
    outer = [l for l in d['loops'] if l['kind'] == 'outer'][0]
    s, c = outer['start'], outer['count']
    op = [(pts[(s + i) % n]['x'], pts[(s + i) % n]['y']) for i in range(c)]
    holes = []
    for hl in [l for l in d['loops'] if l['kind'] == 'hole']:
        hs, hc = hl['start'], hl['count']
        holes.append([(pts[(hs + i) % n]['x'], pts[(hs + i) % n]['y']) for i in range(hc)])
    return op, holes, pts, n

def draw_dim(ax, p0, p1, text, offset=0.0, color='#B33A3A'):
    ax.annotate('', xy=p1, xytext=p0,
                arrowprops=dict(arrowstyle='<->', color=color, lw=1.2))
    mx, my = (p0[0] + p1[0]) / 2.0, (p0[1] + p1[1]) / 2.0
    ax.text(mx, my, text, color=color, fontsize=9, ha='center', va='bottom',
             bbox=dict(boxstyle='round,pad=0.15', fc='white', ec='none', alpha=0.85))

def make_shape_figure(shape):
    d = load(shape)
    op, holes, pts, n = outer_hole(d, 'standard')
    xs = [p[0] for p in op]; ys = [p[1] for p in op]
    minx, maxx, miny, maxy = min(xs), max(xs), min(ys), max(ys)
    w, h = maxx - minx, maxy - miny

    fig, ax = plt.subplots(figsize=(7, 9))
    xs_closed = xs + [xs[0]]; ys_closed = ys + [ys[0]]
    ax.plot(xs_closed, ys_closed, '-', color='#2A6F97', lw=1.6)
    ax.fill(xs_closed, ys_closed, color='#BBDDE3', alpha=0.35)
    for hp in holes:
        hxs = [p[0] for p in hp] + [hp[0][0]]; hys = [p[1] for p in hp] + [hp[0][1]]
        ax.plot(hxs, hys, '-', color='#2A6F97', lw=1.2)
        ax.fill(hxs, hys, color='white')
        hminx, hmaxx = min(p[0] for p in hp), max(p[0] for p in hp)
        hminy, hmaxy = min(p[1] for p in hp), max(p[1] for p in hp)
        ax.text(hmaxx + 0.005, (hminy + hmaxy) / 2,
                 f'hole 孔 {(hmaxx-hminx)*M2CM:.1f}×{(hmaxy-hminy)*M2CM:.1f} cm',
                 color='#555555', fontsize=7.5, va='center')

    # 整体外接框
    pad = 0.02
    ax.plot([minx, maxx, maxx, minx, minx], [miny, miny, maxy, maxy, miny],
             '--', color='#666666', lw=0.8)
    draw_dim(ax, (minx, maxy + pad * 1.6), (maxx, maxy + pad * 1.6),
              f'width {w*M2CM:.2f} cm', color='#333333')
    draw_dim(ax, (maxx + pad * 1.6, miny), (maxx + pad * 1.6, maxy),
              f'height {h*M2CM:.2f} cm', color='#333333')

    # 部位外接框
    colors = ['#C1666B', '#7A9E7E', '#D8A03D', '#7B6D8D', '#4C8577']
    parts = PARTS.get(shape, {})
    for i, (name, spec) in enumerate(parts.items()):
        idxs = idx_range(spec[1], spec[2], n)
        pp = [(pts[j]['x'], pts[j]['y']) for j in idxs]
        pxs = [p[0] for p in pp]; pys = [p[1] for p in pp]
        pminx, pmaxx, pminy, pmaxy = min(pxs), max(pxs), min(pys), max(pys)
        c = colors[i % len(colors)]
        ax.plot([pminx, pmaxx, pmaxx, pminx, pminx], [pminy, pminy, pmaxy, pmaxy, pminy],
                 ':', color=c, lw=1.1)
        ax.text(pmaxx, (pminy + pmaxy) / 2, f'  {PART_LABEL.get(name,name)}\n  {(pmaxx-pminx)*M2CM:.1f}×{(pmaxy-pminy)*M2CM:.1f} cm',
                 color=c, fontsize=7.5, va='center')

    # 颈部/结口标注：lip, knot, root
    lipA, lipB = d['nozzle']['lips']
    knotA, knotB = d['nozzle']['knot']
    lip_mid = ((pts[lipA]['x'] + pts[lipB]['x']) / 2, (pts[lipA]['y'] + pts[lipB]['y']) / 2)
    knot_mid = ((pts[knotA]['x'] + pts[knotB]['x']) / 2, (pts[knotA]['y'] + pts[knotB]['y']) / 2)
    knot_w = math.hypot(pts[knotA]['x'] - pts[knotB]['x'], pts[knotA]['y'] - pts[knotB]['y'])
    ax.plot(*zip(pts[knotA]['x'] and (pts[knotA]['x'], pts[knotB]['x']) or (0,0)), color='none')  # no-op guard
    ax.scatter([pts[knotA]['x'], pts[knotB]['x']], [pts[knotA]['y'], pts[knotB]['y']], color='#B33A3A', s=14, zorder=5)
    ax.text(knot_mid[0] + pad, knot_mid[1], f'knot 结口 {knot_w*M2CM:.2f} cm', color='#B33A3A', fontsize=8)

    ax.set_aspect('equal')
    ax.set_title(f'{SHAPE_CN.get(shape, shape)}  normal(standard) 态标注尺寸图\n(legacy Resources/meshes, 单位cm; 部位方框为width_profile.py近似识别)', fontsize=10)
    ax.axis('off')
    xr = maxx - minx; yr = maxy - miny
    ax.set_xlim(minx - 0.12 * xr, maxx + 0.28 * xr)
    ax.set_ylim(miny - 0.08 * yr, maxy + 0.22 * yr)
    fig.tight_layout()
    out = os.path.join(OUT_DIR, f'{shape}-normal-dims.png')
    fig.savefig(out, dpi=160)
    plt.close(fig)
    print('wrote', out)

def make_overview_figure():
    fig, axes = plt.subplots(1, 7, figsize=(22, 5))
    for ax, shape in zip(axes, SHAPES):
        d = load(shape)
        op, holes, pts, n = outer_hole(d, 'standard')
        xs = [p[0] for p in op] + [op[0][0]]; ys = [p[1] for p in op] + [op[0][1]]
        ax.plot(xs, ys, '-', color='#2A6F97', lw=1.4)
        ax.fill(xs, ys, color='#BBDDE3', alpha=0.4)
        for hp in holes:
            hxs = [p[0] for p in hp] + [hp[0][0]]; hys = [p[1] for p in hp] + [hp[0][1]]
            ax.plot(hxs, hys, '-', color='#2A6F97', lw=1.0)
            ax.fill(hxs, hys, color='white')
        ax.set_title(shape, fontsize=10)
        ax.set_aspect('equal')
        ax.set_xlim(-0.05, 0.55)
        ax.set_ylim(-0.55, 0.05)
        ax.axis('off')
    # 30cm 比例尺画在第一个子图
    ax0 = axes[0]
    x0, y0 = 0.0, -0.52
    ax0.plot([x0, x0 + 0.30], [y0, y0], '-', color='black', lw=2.5)
    ax0.plot([x0, x0], [y0 - 0.008, y0 + 0.008], '-', color='black', lw=2.5)
    ax0.plot([x0 + 0.30, x0 + 0.30], [y0 - 0.008, y0 + 0.008], '-', color='black', lw=2.5)
    ax0.text(x0 + 0.15, y0 - 0.03, '30 cm', ha='center', fontsize=9)
    fig.suptitle('七形状 normal(standard) 态同比例并排总览（legacy Resources/meshes，坐标单位米，各子图坐标轴范围相同）', fontsize=12)
    fig.tight_layout()
    out = os.path.join(OUT_DIR, 'overview-7-shapes.png')
    fig.savefig(out, dpi=160)
    plt.close(fig)
    print('wrote', out)

if __name__ == '__main__':
    for shape in SHAPES:
        make_shape_figure(shape)
    make_overview_figure()
