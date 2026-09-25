"""RN2-2026-09-25: cm readings of the v2 round and of RN-2026-09-25 B0-L17 (the Q72 base) in the three key frames.

  python3 measure_v2.py            -> results/measurements.json, results/measurements.md
Sections are material levels of the normal key frame (each side arc from the root pair, linear on the crossing edge),
read in D, N and M. v2 (frame 'cylneck' of ssf_certifier_rn2): root pair, closing top u_c, ramp top u_c - L_k (upper end of
the rounded closing), 25 / 50 / 75 % of the cylinder [u_J, ramp top], neck top u_J (start of the band), flare middle
u_J - L_b / 2, shoulder u_B = u_J - L_b (band end, where the neck joins the body similarity). B0-L17 (frame 'fullneck' of
the RN-2026-09-25 certifier): root pair, ramp top u_r - L_k, 25 / 50 / 75 % of the neck region, u_J, u_J - L_b / 2, shoulder
u_J - L_b. Lengths: centreline from the knot pair midpoint through the section midpoints (the 17 cm reading of RN-2026-09-25,
confirmed by Q72). Segments: closing = knot -> ramp top (knot block, closing and the rounded closing); cylinder (neck body)
= ramp top -> u_J; flare = u_J -> shoulder. Body: width = lateral extent of the outer loop; height = axial distance from the
body top to the shoulder section midpoint; total = top to the lip midpoint. Knot: knot pair distance (lip corners), lip
pair distance, waist (narrowest section between the root pair and the closing top, 0.1 mm steps).
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import ssf_certifier_rn2 as C  # noqa: E402

sys.path.insert(0, os.path.join(PROTO, 'round-neck-2026-09-25', 'scripts'))
import ssf_certifier_rn as C1  # noqa: E402

ASSETS = [('v2', os.path.join(BASE, 'assets', 'round-v2', 'round.balloonmesh'), 'cylneck'),
          ('B0-L17', os.path.join(PROTO, 'round-neck-2026-09-25', 'assets', 'B0-L17', 'round.balloonmesh'), 'fullneck')]
STATE_CN = dict(D='放气', N='标准', M='极限')


def section(A, jn, lev):
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    u = (A.N[:n] - jn['O']) @ A.ax
    r0, r1 = A.root
    out = []
    for start, step in ((r0, -1), (r1, 1)):
        arc = [start] + [(start + step * k) % n for k in range(1, n // 2 - 3)]
        c = None
        for k in range(len(arc) - 1):
            i, j = arc[k], arc[k + 1]
            if (u[i] - lev) * (u[j] - lev) <= 0 and u[i] != u[j]:
                c = (i, j, (lev - u[i]) / (u[j] - u[i]))
                break
        if c is None:
            return None
        out.append(c)
    return tuple(out)


def pts(X, sec):
    (i, j, t), (k, l, s) = sec
    return (1 - t) * X[i] + t * X[j], (1 - s) * X[k] + s * X[l]


def frame(A, rule):
    if rule == 'cylneck':
        jn = C.junction(A, C.FRAME_DEFAULTS['beta_J'])
        top = jn['ramp_top']
        levels = [('closing', jn['u_c']), ('rampTop', top)]
    else:
        jn = C1.junction(A, C1.FRAME_DEFAULTS['beta_J'], rule=rule)
        top = jn['u_r'] - jn['Lk']
        levels = [('rampTop', top)]
    uJ, Lb = jn['uJ'], jn['Lb']
    levels += [('q25', top + 0.25 * (uJ - top)), ('q50', top + 0.5 * (uJ - top)), ('q75', top + 0.75 * (uJ - top)), ('top', uJ),
               ('flareMid', uJ - 0.5 * Lb), ('shoulder', uJ - Lb)]
    return jn, levels, (jn['u_c'] if rule == 'cylneck' else top)


def measure(path, rule):
    A = C.Asset(path)
    jn, levels, waist_top = frame(A, rule)
    secs = [('root', ((A.root[0], A.root[0], 0.0), (A.root[1], A.root[1], 0.0)))] + [(nm, section(A, jn, lv)) for nm, lv in levels]
    waist_secs = [section(A, jn, lv) for lv in np.arange(jn['u_r'], waist_top, -1e-4)]
    waist_secs = [s for s in waist_secs if s is not None]
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    k0, k1 = A.noz['knot']
    l0, l1 = A.noz['lips']
    res = dict(rule=rule, frame={k: (float(v) * 1e3 if isinstance(v, float) else None) for k, v in jn.items()
                                  if k in ('uJ', 'Lb', 'Lk', 'u_r', 'u_c', 'a_c', 'a1', 'u_B', 'ramp_top', 'h_k')}, states={})
    for s, X in (('D', A.D), ('N', A.N), ('M', A.M)):
        prev = (X[k0] + X[k1]) / 2
        run, L, W = 0.0, {}, {}
        for nm, sec in secs:
            a, b = pts(X, sec)
            m = (a + b) / 2
            run += float(np.linalg.norm(m - prev))
            prev = m
            L[nm], W[nm] = run, float(np.linalg.norm(a - b))
        B = X[:n]
        knot = (X[k0] + X[k1]) / 2
        c = B.mean(0)
        ax = knot - c
        ax /= np.linalg.norm(ax)
        lat = np.array([-ax[1], ax[0]])
        uu, ww = (B - c) @ ax, (B - c) @ lat
        a, b = pts(X, dict(secs)['shoulder'])
        shm = (a + b) / 2
        lipm = (X[l0] + X[l1]) / 2
        topb = float(uu.min())
        seg = dict(neckToShoulder=L['shoulder'], neckTube=L['top'], closing=L['rampTop'], cylinder=L['top'] - L['rampTop'],
                   flare=L['shoulder'] - L['top'])
        if 'closing' in L:
            seg['knotBlockAndClosing'] = L['closing']
            seg['roundedClosing'] = L['rampTop'] - L['closing']
        st = dict(bodyWidth=float(ww.max() - ww.min()), bodyHeight=float((shm - c) @ ax - topb), totalHeight=float((lipm - c) @ ax - topb),
                  lengthFromKnot=L, widths=W, segments=seg, knotWidth=float(np.linalg.norm(X[k0] - X[k1])),
                  lipWidth=float(np.linalg.norm(X[l0] - X[l1])),
                  waist=min(float(np.linalg.norm(np.subtract(*pts(X, sc)))) for sc in waist_secs) if waist_secs else None)
        res['states'][s] = {k: (round(v * 1e3, 2) if isinstance(v, float) else {kk: round(vv * 1e3, 2) for kk, vv in v.items()}
                                if isinstance(v, dict) else v) for k, v in st.items()}
    return res


def main():
    res = {name: measure(p, r) for name, p, r in ASSETS}
    os.makedirs(os.path.join(BASE, 'results'), exist_ok=True)
    with open(os.path.join(BASE, 'results', 'measurements.json'), 'w') as f:
        json.dump(res, f, indent=1, ensure_ascii=False)
    cm = lambda v: '%.1f' % (v / 10) if v is not None else '无'  # noqa: E731
    lines = ['# 三态尺寸（cm）', '', '口径见`scripts/measure_v2.py`文件头。颈长 = 结口（结对中点）沿中线到肩部（v2为颈圈过渡带上缘u_B，'
             'B0-L17为u_J-L_b）；收口 = 结口到圆滑收口上缘（v2含结块、收口与圆滑收口，B0-L17为扎紧段上缘）；圆柱段 = 收口上缘到u_J'
             '（B0-L17为颈身）；flare = u_J到肩部。', '',
             '|资产|态|球身宽|球身高（顶到肩部）|总高（顶到唇）|颈长（到肩部）|颈管（到u_J）|收口|圆柱段/颈身|flare|'
             '颈宽：收口上缘/圆柱25%/50%/75%/u_J/flare中/肩部|结对宽|唇宽|腰宽|', '|' + '---|' * 14]
    for name, r in res.items():
        for s in ('D', 'N', 'M'):
            q = r['states'][s]
            sg, W = q['segments'], q['widths']
            lines.append(f"|{name}|{STATE_CN[s]}|{cm(q['bodyWidth'])}|{cm(q['bodyHeight'])}|{cm(q['totalHeight'])}|{cm(sg['neckToShoulder'])}|"
                         f"{cm(sg['neckTube'])}|{cm(sg['closing'])}|{cm(sg['cylinder'])}|{cm(sg['flare'])}|"
                         f"{cm(W['rampTop'])}/{cm(W['q25'])}/{cm(W['q50'])}/{cm(W['q75'])}/{cm(W['top'])}/{cm(W['flareMid'])}/{cm(W['shoulder'])}|"
                         f"{cm(q['knotWidth'])}|{cm(q['lipWidth'])}|{cm(q['waist'])}|")
    v = res['v2']['states']
    lines += ['', 'v2的收口再分：结块加收口（结口到收口顶u_c，结口尺度，1.33倍标准）与圆滑收口（u_c到收口上缘）：',
              '', '|态|结块加收口|圆滑收口|收口顶宽|', '|---|---|---|---|']
    for s in ('D', 'N', 'M'):
        sg = v[s]['segments']
        lines.append(f"|{STATE_CN[s]}|{cm(sg['knotBlockAndClosing'])}|{cm(sg['roundedClosing'])}|{cm(v[s]['widths']['closing'])}|")
    with open(os.path.join(BASE, 'results', 'measurements.md'), 'w') as f:
        f.write('\n'.join(lines) + '\n')
    print('\n'.join(lines))


if __name__ == '__main__':
    main()
