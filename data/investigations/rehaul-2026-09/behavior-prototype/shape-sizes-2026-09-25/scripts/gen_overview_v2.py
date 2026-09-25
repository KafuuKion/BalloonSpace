#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Q70 尺寸核查追加图：七形状 normal / max 两态同比例总图，统一比例尺与5cm网格，
尺寸线（非互相重叠方框）标注整体宽高与主要部位，单位cm(英寸)。
只读两套既有 .balloonmesh 资产（legacy Resources/meshes 用于 normal 态；
ssf-q67-2026-09-25 assets 用于 max 态，是当前七形状唯一都测过max态的2.x候选批，
本图仅供需求方判断整体缩放比例，不代表round颈部最终方案，round的max候选见
round-neck-2026-09-25/），不改任何已有文件；输出写入本目录 figures-v2/。
用法: python3 scripts/gen_overview_v2.py
"""
import json, math, os
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import matplotlib.font_manager as fm

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # .../shape-sizes-2026-09-25
REPO = os.path.abspath(os.path.join(HERE, '..', '..', '..', '..', '..'))  # worktree root
LEGACY_DIR = os.path.join(REPO, 'Resources/meshes')
SSF_DIR = os.path.join(REPO, 'data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets')
OUT_DIR = os.path.join(HERE, 'figures-v2')
os.makedirs(OUT_DIR, exist_ok=True)

SHAPES = ['round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie', 'donut']
SHAPE_CN = {
    'round': 'round 圆形', 'notes': 'notes 音符', 'bunny': 'bunny 兔头+双耳',
    'heart': 'heart 心形', 'treble': 'treble 高音谱号',
    'rabbit-cookie': 'rabbit-cookie 兔饼干', 'donut': 'donut 甜甜圈',
}
M2CM = 100.0
M2IN = 39.37007874015748
GRID_M = 0.05  # 5cm网格

for fname in ['PingFang.ttc', 'STHeiti Medium.ttc', 'Hiragino Sans GB.ttc']:
    p = f'/System/Library/Fonts/{fname}'
    if os.path.exists(p):
        fm.fontManager.addfont(p)
        plt.rcParams['font.family'] = fm.FontProperties(fname=p).get_name()
        break
plt.rcParams['axes.unicode_minus'] = False

# 部位顶点区间，与scripts/measure.py、scripts/gen_figures.py的PARTS表一致（同批人工核对结果，
# 拷贝而非import，避免依赖已有脚本内部实现细节；跨态顶点区间不变，因为顶点数与拓扑三态相同）。
PARTS = {
    'bunny': {'ear1': ('range', 24, 44), 'ear2': ('range', 51, 70)},
    'rabbit-cookie': {'ear': ('range', 22, 46)},
    'heart': {'lobe_right': ('range', 2, 48), 'lobe_left': ('range', 48, 93)},
    'notes': {'head1': ('wrap', 75, 13), 'gap': ('range', 14, 32),
              'head2': ('range', 34, 50), 'beam': ('range', 51, 74)},
    'treble': {'tailcurl': ('range', 78, 90)},
}
PART_LABEL_CN = {
    'ear1': '耳1', 'ear2': '耳2', 'ear': '耳',
    'lobe_right': '右瓣', 'lobe_left': '左瓣',
    'head1': '音符头1', 'head2': '音符头2', 'beam': '横梁', 'gap': '豁口',
    'tailcurl': '尾卷',
}
APPROX = {'gap', 'head1', 'head2', 'beam', 'tailcurl'}  # README 1.3节标注的近似部位


def idx_range(a, b, n):
    if a <= b:
        return list(range(a, b + 1))
    return list(range(a, n)) + list(range(0, b + 1))


def load(shape, source):
    d = LEGACY_DIR if source == 'legacy' else SSF_DIR
    with open(os.path.join(d, f'{shape}.balloonmesh')) as f:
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


def bbox(points):
    xs = [p[0] for p in points]; ys = [p[1] for p in points]
    return min(xs), max(xs), min(ys), max(ys)


def cm_in(v_m):
    return f'{v_m*M2CM:.1f}cm({v_m*M2IN:.2f}in)'


def neck_length_station8(d, state):
    """站1至站8累计弧长（README 1.2节口径），作为颈部延伸读数，标注为约。"""
    pts_all = d['keyframes'][state]
    n = len(pts_all)
    lipA, lipB = d['nozzle']['lips']
    def mid(j):
        a, b = (lipA - j) % n, (lipB + j) % n
        return ((pts_all[a]['x'] + pts_all[b]['x']) / 2.0, (pts_all[a]['y'] + pts_all[b]['y']) / 2.0)
    run = 0.0
    prev = mid(0)
    for j in range(1, 9):
        m = mid(j)
        run += math.hypot(m[0] - prev[0], m[1] - prev[1])
        prev = m
    return run


def body_bbox_excl_nozzle(d, state):
    """本体外接框：外环顶点去掉nozzle.vertices六点（README 2.1节round本体口径，此处对七形状通用）。"""
    pts = d['keyframes'][state]
    n = len(pts)
    outer = [l for l in d['loops'] if l['kind'] == 'outer'][0]
    s, c = outer['start'], outer['count']
    idxs = [(s + i) % n for i in range(c)]
    excl = set(d['nozzle']['vertices'])
    body_idxs = [i for i in idxs if i not in excl]
    points = [(pts[i]['x'], pts[i]['y']) for i in body_idxs]
    return bbox(points)


def draw_dim_h(ax, x0, x1, y, text, color='#333333', dy_text=0.012, va='bottom'):
    ax.annotate('', xy=(x1, y), xytext=(x0, y),
                arrowprops=dict(arrowstyle='<->', color=color, lw=1.1))
    ax.plot([x0, x0], [y - 0.006, y + 0.006], '-', color=color, lw=1.0)
    ax.plot([x1, x1], [y - 0.006, y + 0.006], '-', color=color, lw=1.0)
    ax.text((x0 + x1) / 2, y + (dy_text if va == 'bottom' else -dy_text), text,
            color=color, fontsize=7.2, ha='center', va=va,
            bbox=dict(boxstyle='round,pad=0.1', fc='white', ec='none', alpha=0.82))


def draw_dim_v(ax, x, y0, y1, text, color='#333333', dx_text=0.012, ha='left'):
    ax.annotate('', xy=(x, y1), xytext=(x, y0),
                arrowprops=dict(arrowstyle='<->', color=color, lw=1.1))
    ax.plot([x - 0.006, x + 0.006], [y0, y0], '-', color=color, lw=1.0)
    ax.plot([x - 0.006, x + 0.006], [y1, y1], '-', color=color, lw=1.0)
    ax.text(x + (dx_text if ha == 'left' else -dx_text), (y0 + y1) / 2, text,
            color=color, fontsize=7.2, ha=ha, va='center', rotation=90,
            bbox=dict(boxstyle='round,pad=0.1', fc='white', ec='none', alpha=0.82))


def make_overview(state_label, source, out_name, title_suffix):
    """state_label: 'standard'(normal) 或 'max'；source对应资产口径。"""
    fig, ax = plt.subplots(figsize=(30, 12))
    x_cursor = 0.0
    gap = 0.10
    all_shapes_extent = []

    for shape in SHAPES:
        d = load(shape, source)
        op, holes, pts, n = outer_hole(d, state_label)
        minx, maxx, miny, maxy = bbox(op)
        w, h = maxx - minx, maxy - miny
        dx = x_cursor - minx
        dy = 0.0 - maxy  # 顶端（颈部/结口附近）对齐到 y=0，向下为负

        def T(p):
            return (p[0] + dx, p[1] + dy)

        xs = [T(p)[0] for p in op] + [T(op[0])[0]]
        ys = [T(p)[1] for p in op] + [T(op[0])[1]]
        ax.plot(xs, ys, '-', color='#2A6F97', lw=1.5)
        ax.fill(xs, ys, color='#BBDDE3', alpha=0.45)
        for hp in holes:
            hxs = [T(p)[0] for p in hp] + [T(hp[0])[0]]
            hys = [T(p)[1] for p in hp] + [T(hp[0])[1]]
            ax.plot(hxs, hys, '-', color='#2A6F97', lw=1.1)
            ax.fill(hxs, hys, color='white')

        ax.text((x_cursor + x_cursor + w) / 2, 0.03, SHAPE_CN.get(shape, shape),
                 fontsize=11, ha='center', va='bottom', fontweight='bold')

        # 整体宽高尺寸线（下方画宽，右侧画高，均为箭头线，不用互相重叠的方框）
        y_bottom = dy + miny
        draw_dim_h(ax, x_cursor, x_cursor + w, y_bottom - 0.035,
                    f'宽 width {cm_in(w)}', color='#333333')
        draw_dim_v(ax, x_cursor + w + 0.025, y_bottom, 0.0,
                    f'高 height {cm_in(h)}', color='#333333')

        # 部位尺寸线
        parts = PARTS.get(shape, {})
        colors = ['#C1666B', '#7A9E7E', '#D8A03D', '#7B6D8D', '#4C8577']
        row_offset = 0.05
        for i, (name, spec) in enumerate(parts.items()):
            idxs = idx_range(spec[1], spec[2], n)
            pp = [T((pts[j]['x'], pts[j]['y'])) for j in idxs]
            pxs = [p[0] for p in pp]; pys = [p[1] for p in pp]
            pminx, pmaxx, pminy, pmaxy = min(pxs), max(pxs), min(pys), max(pys)
            c = colors[i % len(colors)]
            approx_tag = '约' if name in APPROX else ''
            label = f'{PART_LABEL_CN.get(name, name)}({approx_tag}) {cm_in(pmaxx-pminx)}×{cm_in(pmaxy-pminy)}'
            yy = pminy - 0.045 - i * 0.05
            draw_dim_h(ax, pminx, pmaxx, yy, label, color=c, dy_text=0.008)
            ax.plot([pminx, pminx], [pminy, yy], ':', color=c, lw=0.8)
            ax.plot([pmaxx, pmaxx], [pminy, yy], ':', color=c, lw=0.8)

        # round: 本体（不含气嘴）宽高 + 颈部延伸长度（约，station1-8口径）
        if shape == 'round':
            bminx, bmaxx, bminy, bmaxy = body_bbox_excl_nozzle(d, state_label)
            Tbminx, Tbminy = bminx + dx, bminy + dy
            Tbmaxx, Tbmaxy = bmaxx + dx, bmaxy + dy
            ax.plot([Tbminx, Tbmaxx, Tbmaxx, Tbminx, Tbminx],
                     [Tbminy, Tbminy, Tbmaxy, Tbmaxy, Tbminy], '--', color='#7A9E7E', lw=1.0)
            draw_dim_v(ax, Tbminx - 0.02, Tbminy, Tbmaxy,
                        f'球身高 {cm_in(bmaxy-bminy)}', color='#7A9E7E', ha='right', dx_text=0.008)
            draw_dim_h(ax, Tbminx, Tbmaxx, Tbmaxy - 0.02,
                        f'球身宽 {cm_in(bmaxx-bminx)}', color='#7A9E7E', dy_text=0.008)
            neck_len = neck_length_station8(d, state_label)
            draw_dim_v(ax, x_cursor + w + 0.07, dy + maxy, 0.0,
                        f'颈长(约) {cm_in(neck_len)}', color='#B33A3A', dx_text=0.008)

        # donut: 内孔径 + 环宽（近似）标注
        if shape == 'donut' and holes:
            hp = holes[0]
            hminx = min(T(p)[0] for p in hp); hmaxx = max(T(p)[0] for p in hp)
            hminy = min(T(p)[1] for p in hp); hmaxy = max(T(p)[1] for p in hp)
            draw_dim_h(ax, hminx, hmaxx, (hminy + hmaxy) / 2, f'内孔径 {cm_in(hmaxx-hminx)}', color='#7B6D8D', dy_text=0.005)
            ring_w = (w - (hmaxx - hminx)) / 2.0
            ax.text(x_cursor + w * 0.5, dy + (miny + maxy) / 2 + 0.06,
                     f'环宽(约,半径差) {cm_in(ring_w)}', color='#4C8577', fontsize=7.2, ha='center',
                     bbox=dict(boxstyle='round,pad=0.1', fc='white', ec='none', alpha=0.82))

        n_parts = len(parts)
        all_shapes_extent.append((x_cursor, x_cursor + w, dy + miny - 0.20 - n_parts * 0.05, dy + maxy + 0.05))
        x_cursor += w + gap

    xmin = min(e[0] for e in all_shapes_extent) - 0.05
    xmax = max(e[1] for e in all_shapes_extent) + 0.05
    ymin = min(e[2] for e in all_shapes_extent) - 0.06
    ymax = max(e[3] for e in all_shapes_extent) + 0.05

    # 5cm 网格（统一比例尺，横跨整张图）
    gx = GRID_M * math.floor(xmin / GRID_M)
    while gx <= xmax:
        ax.plot([gx, gx], [ymin, ymax], '-', color='#DDDDDD', lw=0.5, zorder=0)
        gx += GRID_M
    gy = GRID_M * math.floor(ymin / GRID_M)
    while gy <= ymax:
        ax.plot([xmin, xmax], [gy, gy], '-', color='#DDDDDD', lw=0.5, zorder=0)
        gy += GRID_M

    # 30cm 与 12英寸 比例尺（画在最左下角）
    sb_x0 = xmin + 0.03
    sb_y0 = ymin + 0.03
    ax.plot([sb_x0, sb_x0 + 0.30], [sb_y0, sb_y0], '-', color='black', lw=2.5)
    ax.plot([sb_x0, sb_x0], [sb_y0 - 0.01, sb_y0 + 0.01], '-', color='black', lw=2.5)
    ax.plot([sb_x0 + 0.30, sb_x0 + 0.30], [sb_y0 - 0.01, sb_y0 + 0.01], '-', color='black', lw=2.5)
    ax.text(sb_x0 + 0.15, sb_y0 - 0.025, '30 cm', ha='center', fontsize=9)
    in12 = 12 * 0.0254
    sb_y1 = sb_y0 - 0.06
    ax.plot([sb_x0, sb_x0 + in12], [sb_y1, sb_y1], '-', color='#555555', lw=2.5)
    ax.plot([sb_x0, sb_x0], [sb_y1 - 0.01, sb_y1 + 0.01], '-', color='#555555', lw=2.5)
    ax.plot([sb_x0 + in12, sb_x0 + in12], [sb_y1 - 0.01, sb_y1 + 0.01], '-', color='#555555', lw=2.5)
    ax.text(sb_x0 + in12 / 2, sb_y1 - 0.025, '12 in (30.48 cm)', ha='center', fontsize=9, color='#555555')

    ax.set_aspect('equal')
    ax.set_xlim(xmin, xmax)
    ax.set_ylim(ymin, ymax)
    ax.axis('off')
    ax.set_title(f'七形状 {title_suffix} 态同比例总图（统一比例尺、5cm网格；单位cm，括号内英寸；标「约」为近似部位识别，见README 1.3节限制）\n'
                 f'数据源：{"legacy Resources/meshes" if source=="legacy" else "SSF-Q67 2026-09-25 assets（Q68统一0.995极限拉伸分数）"}；'
                 f'颈部读数为需求方要求的比例参考，非round颈部最终方案（round颈部候选见round-neck-2026-09-25/）',
                 fontsize=11)
    fig.tight_layout()
    out = os.path.join(OUT_DIR, out_name)
    fig.savefig(out, dpi=150)
    plt.close(fig)
    print('wrote', out)


if __name__ == '__main__':
    make_overview('standard', 'legacy', 'overview-7-shapes-normal-v2.png', 'normal(standard)')
    make_overview('max', 'ssfq67', 'overview-7-shapes-max-v2.png', 'max')
