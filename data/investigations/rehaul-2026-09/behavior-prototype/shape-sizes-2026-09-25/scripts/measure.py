#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Q70 尺寸核查测量脚本。只读 .balloonmesh，不写任何资产。
用法: python3 measure.py > results.json
"""
import json, math, os

REPO = '~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-round-neck-2026-09-25'
LEGACY_DIR = os.path.join(REPO, 'Resources/meshes')
SSF_DIR = os.path.join(REPO, 'data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets')

SHAPES = ['round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie', 'donut']
STATES = ['deflated', 'standard', 'max']
M2CM = 100.0
M2IN = 39.37007874015748

# 每形状的部位（顶点区间，闭区间，可跨越96/144回绕；索引均对外环loop[0]，起点0）。
# 依据：width_profile.py 的宽度剖面（同批data/investigations/.../shape-sizes-2026-09-25/scripts/width_profile.py）
# 与throats元数据（bunny/rabbit-cookie），heart按结口与顶部凹点的对称切分（idx48为凹点，93-2为结口）。
PARTS = {
    'bunny': {
        'ear1': ('range', 24, 44),
        'ear2': ('range', 51, 70),
    },
    'rabbit-cookie': {
        'ear': ('range', 22, 46),
    },
    'heart': {
        'lobe_right': ('range', 2, 48),
        'lobe_left': ('range', 48, 93),
    },
    'notes': {
        # 68..13 环绕结口；14..32含横梁下缘豁口；34..50第二音符头（近似）；51..74横梁（近似）
        'head1': ('wrap', 75, 13),
        'gap': ('range', 14, 32),
        'head2': ('range', 34, 50),
        'beam': ('range', 51, 74),
    },
    'treble': {
        'tailcurl': ('range', 78, 90),
    },
}

def load(path):
    with open(path) as f:
        return json.load(f)

def idx_range(a, b, n):
    if a <= b:
        return list(range(a, b + 1))
    return list(range(a, n)) + list(range(0, b + 1))

def loop_points(d, state, loop):
    pts = d['keyframes'][state]
    s, c = loop['start'], loop['count']
    n = len(pts)
    return [(pts[(s + i) % n]['x'], pts[(s + i) % n]['y']) for i in range(c)], s, c, n

def bbox(points):
    xs = [p[0] for p in points]; ys = [p[1] for p in points]
    w = max(xs) - min(xs); h = max(ys) - min(ys)
    return {'minx': min(xs), 'miny': min(ys), 'maxx': max(xs), 'maxy': max(ys),
            'width_m': w, 'height_m': h, 'long_m': max(w, h)}

def poly_area(points):
    s = 0.0
    n = len(points)
    for i in range(n):
        x1, y1 = points[i]; x2, y2 = points[(i + 1) % n]
        s += x1 * y2 - x2 * y1
    return abs(s) / 2.0

def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])

NECK_STATIONS = [1, 2, 3, 4, 5, 6, 7, 8]

def neck_geometry(d, state):
    pts_all = d['keyframes'][state]
    n = len(pts_all)
    positions = [(p['x'], p['y']) for p in pts_all]
    lipA, lipB = d['nozzle']['lips']
    def station(j):
        return ((lipA - j) % n, (lipB + j) % n)
    def mid(j):
        a, b = station(j)
        return ((positions[a][0] + positions[b][0]) / 2.0, (positions[a][1] + positions[b][1]) / 2.0)
    lip_mid = mid(0)
    root_mid = mid(2)
    nozzle_length = dist(lip_mid, root_mid)
    # nozzle width: 垂直于lip-root轴的跨度，取nozzle.vertices中的顶点
    ax = (root_mid[0] - lip_mid[0], root_mid[1] - lip_mid[1])
    axn = math.hypot(*ax)
    axis = (ax[0] / axn, ax[1] / axn) if axn > 1e-12 else (0, 1)
    side = (-axis[1], axis[0])
    lo = float('inf'); hi = -float('inf')
    for v in d['nozzle']['vertices']:
        if 0 <= v < n:
            dd = positions[v][0] * side[0] + positions[v][1] * side[1]
            lo = min(lo, dd); hi = max(hi, dd)
    nozzle_width = hi - lo
    lengths = []; widths = []
    run = 0.0
    prev = lip_mid
    maxj = max(NECK_STATIONS)
    for j in range(1, maxj + 1):
        m = mid(j)
        run += dist(prev, m)
        prev = m
        if j in NECK_STATIONS:
            a, b = station(j)
            lengths.append(run)
            widths.append(dist(positions[a], positions[b]))
    knot_width = widths[0]  # station 1 == nozzle.knot
    root_width = widths[1]  # station 2 == root
    return {
        'nozzleLength_m': nozzle_length,
        'nozzleWidth_m': nozzle_width,
        'knotWidth_m': knot_width,
        'rootWidth_m': root_width,
        'stationLengths_m': lengths,   # station1..8 沿颈中线累计弧长（从唇算起）
        'stationWidths_m': widths,     # 对应station的宽度
    }

def part_bbox(d, state, spec, n):
    kind = spec[0]
    pts_all = d['keyframes'][state]
    if kind == 'range':
        idxs = idx_range(spec[1], spec[2], n)
    else:  # wrap同range，只是语义标注
        idxs = idx_range(spec[1], spec[2], n)
    points = [(pts_all[i]['x'], pts_all[i]['y']) for i in idxs]
    return bbox(points)

def measure_asset(shape, path):
    d = load(path)
    n = d['vertexCount']
    outer_loop = [l for l in d['loops'] if l['kind'] == 'outer'][0]
    hole_loops = [l for l in d['loops'] if l['kind'] == 'hole']
    out = {'shape': shape, 'vertexCount': n,
           'chambers': [{k: v for k, v in c.items() if k != 'vertexIDs'} for c in d['chambers']],
           'lambdaMax': d.get('lambdaMax')}
    for state in STATES:
        pts, s, c, nn = loop_points(d, state, outer_loop)
        st = {'outer_bbox': bbox(pts)}
        net_area = poly_area(pts)
        if hole_loops:
            hpts, hs, hc, _ = loop_points(d, state, hole_loops[0])
            st['hole_bbox'] = bbox(hpts)
            net_area -= poly_area(hpts)
        st['netArea_m2'] = net_area
        st['equivDiameter_m'] = 2.0 * math.sqrt(max(net_area, 0.0) / math.pi)
        st['neck'] = neck_geometry(d, state)
        parts = {}
        for name, spec in PARTS.get(shape, {}).items():
            parts[name] = part_bbox(d, state, spec, n)
        if parts:
            st['parts'] = parts
        out[state] = st
    return out

def main():
    results = {'legacy': {}, 'ssfq67': {}}
    for shape in SHAPES:
        results['legacy'][shape] = measure_asset(shape, os.path.join(LEGACY_DIR, f'{shape}.balloonmesh'))
        results['ssfq67'][shape] = measure_asset(shape, os.path.join(SSF_DIR, f'{shape}.balloonmesh'))
    print(json.dumps(results, indent=1, ensure_ascii=False))

if __name__ == '__main__':
    main()
