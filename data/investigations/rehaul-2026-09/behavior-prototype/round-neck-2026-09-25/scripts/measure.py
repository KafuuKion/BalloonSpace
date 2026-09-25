"""Round-neck batch (RN-2026-09-25): cm readings of the round assets in the deflated, normal and max key frames.

  python3 measure.py            -> results/measurements.json, results/measurements.md
Assets: 1.x Resources/meshes/round.balloonmesh and SSF-Q67 ssf-q67-2026-09-25/assets/round.balloonmesh (both read in
the SSF-Q67 neck frame, rule 'neck'), and the nine candidates assets/<combo>/round.balloonmesh (rule 'fullneck').
Sections are material levels of the normal state (ssf_certifier_rn.region_sections): root pair, ramp top u_r - L_k
(upper end of the knot closing ramp, 扎紧段/收口过渡), 25 / 50 / 75 % of the neck region, neck top u_J, shoulder
u_J - L_b (upper edge of the shoulder band, 颈圈过渡带). Lengths: centreline from the knot pair midpoint through the
section midpoints. Body: width = lateral extent of the outer loop; height = axial extent from the top of the body to
the shoulder section midpoint; total = top to the lip midpoint. Knot: knot pair distance, lip pair distance and the
waist (narrowest section between the root pair and the ramp top, 0.25 mm steps).
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
WT = os.path.abspath(os.path.join(PROTO, '..', '..', '..', '..'))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import ssf_certifier_rn as C  # noqa: E402
from build_assets import combos  # noqa: E402

SOURCES = [('1.x', os.path.join(WT, 'Resources', 'meshes', 'round.balloonmesh'), 'neck'),
           ('SSF-Q67', os.path.join(PROTO, 'ssf-q67-2026-09-25', 'assets', 'round.balloonmesh'), 'neck')]


def sections_at(A, jn, levels):
    """material sections at given normal-state levels (for the waist scan)"""
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    u = (A.N[:n] - jn['O']) @ A.ax
    r0, r1 = A.root
    arcs = ([r0] + [(r0 - k) % n for k in range(1, n // 2 - 3)], [r1] + [(r1 + k) % n for k in range(1, n // 2 - 3)])
    out = []
    for lev in levels:
        sec = []
        for arc in arcs:
            c = None
            for k in range(len(arc) - 1):
                i, j = arc[k], arc[k + 1]
                if (u[i] - lev) * (u[j] - lev) <= 0 and u[i] != u[j]:
                    c = (i, j, (lev - u[i]) / (u[j] - u[i]))
                    break
            sec.append(c)
        if None not in sec:
            out.append(sec)
    return out


def width(X, sec):
    (i, j, t), (k, l, s) = sec
    return float(np.linalg.norm(((1 - t) * X[i] + t * X[j]) - ((1 - s) * X[k] + s * X[l])))


def measure(path, rule):
    A = C.Asset(path)
    jn = C.junction(A, C.FRAME_DEFAULTS['beta_J'], rule=rule)
    secs = C.region_sections(A, jn)
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    waist_secs = sections_at(A, jn, np.arange(jn['u_r'], jn['u_r'] - jn['Lk'], -0.00025))
    k0, k1 = A.noz['knot']
    l0, l1 = A.noz['lips']
    out = dict(frame=dict(rule=rule, uJ_mm=jn['uJ'] * 1e3, Lb_mm=jn['Lb'] * 1e3, Lk_mm=jn['Lk'] * 1e3, u_r_mm=jn['u_r'] * 1e3,
                          a1_mm=jn['a1'] * 1e3, h_k_mm=jn['h_k'] * 1e3), states={})
    for s, X in (('D', A.D), ('N', A.N), ('M', A.M)):
        L, W = C.region_read(A, X, secs)
        B = X[:n]
        knot = (X[k0] + X[k1]) / 2
        c = B.mean(0)
        ax = knot - c
        ax /= np.linalg.norm(ax)
        lat = np.array([-ax[1], ax[0]])
        uu = (B - c) @ ax
        ww = (B - c) @ lat
        # shoulder section midpoint on the axis
        (i, j, t), (k, l, q) = dict(secs)['shoulder']
        shm = (((1 - t) * X[i] + t * X[j]) + ((1 - q) * X[k] + q * X[l])) / 2
        lipm = (X[l0] + X[l1]) / 2
        top = float(uu.min())
        st = dict(
            bodyWidth=float(ww.max() - ww.min()), bodyHeight=float((shm - c) @ ax - top), totalHeight=float((lipm - c) @ ax - top),
            lengthFromKnot={k_: v for k_, v in L.items()}, widths=W,
            segments=dict(knotToRoot=L['root'], closingRamp=L['ramp'] - L['root'], neckRegion=L['top'] - L['ramp'],
                          band=L['shoulder'] - L['top'], neckIncludingClosing=L['top'], neckToShoulder=L['shoulder']),
            knotWidth=float(np.linalg.norm(X[k0] - X[k1])), lipWidth=float(np.linalg.norm(X[l0] - X[l1])),
            waist=min(width(X, sc) for sc in waist_secs) if waist_secs else None)
        out['states'][s] = {k_: (np.round(np.array(v) * 1e3, 2).tolist() if isinstance(v, float) else
                                 {kk: round(vv * 1e3, 2) for kk, vv in v.items()} if isinstance(v, dict) else v)
                            for k_, v in st.items()}
    return out


def main():
    res = {}
    for name, path, rule in SOURCES:
        res[name] = measure(path, rule)
    for name, _, _ in combos():
        res[name] = measure(os.path.join(BASE, 'assets', name, 'round.balloonmesh'), 'fullneck')
    os.makedirs(os.path.join(BASE, 'results'), exist_ok=True)
    with open(os.path.join(BASE, 'results', 'measurements.json'), 'w') as f:
        json.dump(res, f, indent=1, ensure_ascii=False)
    # tables (cm)
    lines = ['# 三态尺寸（cm）', '', '单位cm；口径见`scripts/measure.py`文件头。「颈长」为结口（结对中点）沿中线到肩部（颈圈过渡带上缘）；'
             '「颈部区域」为结口到u_J；1.x与SSF-Q67按SSF-Q67颈框（rule neck）读，候选按fullneck读。', '']
    hdr = '|资产|态|球身宽|球身高|总高|颈长（到肩部）|颈部区域（到u_J）|结块（结口到颈根）|收口过渡|颈身|颈圈过渡带|颈宽：收口上缘/50%/u_J/肩部|结对宽|唇宽|腰宽|'
    lines += [hdr, '|' + '---|' * 15]
    for name, r in res.items():
        for s in ('D', 'N', 'M'):
            q = r['states'][s]
            sg, W = q['segments'], q['widths']
            cm = lambda v: '%.1f' % (v / 10) if v is not None else '无'  # noqa: E731
            lines.append(f"|{name}|{dict(D='放气', N='标准', M='极限')[s]}|{cm(q['bodyWidth'])}|{cm(q['bodyHeight'])}|{cm(q['totalHeight'])}|"
                         f"{cm(sg['neckToShoulder'])}|{cm(sg['neckIncludingClosing'])}|{cm(sg['knotToRoot'])}|{cm(sg['closingRamp'])}|"
                         f"{cm(sg['neckRegion'])}|{cm(sg['band'])}|{cm(W['ramp'])}/{cm(W['q50'])}/{cm(W['top'])}/{cm(W['shoulder'])}|"
                         f"{cm(q['knotWidth'])}|{cm(q['lipWidth'])}|{cm(q['waist'])}|")
    with open(os.path.join(BASE, 'results', 'measurements.md'), 'w') as f:
        f.write('\n'.join(lines) + '\n')
    print('\n'.join(lines))


if __name__ == '__main__':
    main()
