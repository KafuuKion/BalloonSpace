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

PREV_COMMIT = '761a90b'   # the previous round's v2 (RN2-V1..V5 were raised on it)


def prev_asset():
    """the previous round's v2 asset, extracted from git into $TMPDIR (read in its own frame, CYL_PREV)"""
    import subprocess
    dst = os.path.join(os.environ.get('TMPDIR', '/tmp'), 'rn2-prev', PREV_COMMIT, 'round.balloonmesh')
    if not os.path.exists(dst):
        root = os.path.abspath(os.path.join(BASE, *(['..'] * 4)))
        rel = 'data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/assets/round-v2/round.balloonmesh'
        r = subprocess.run(['git', '-C', root, 'show', f'{PREV_COMMIT}:{rel}'], capture_output=True, check=True)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, 'wb') as f:
            f.write(r.stdout)
    return dst


# (name, path, frame rule, cylneck constants override)
ASSETS = [('v2', os.path.join(BASE, 'assets', 'round-v2', 'round.balloonmesh'), 'cylneck', None),
          ('v2-prev', None, 'cylneck', 'prev'),
          ('B0-L17', os.path.join(PROTO, 'round-neck-2026-09-25', 'assets', 'B0-L17', 'round.balloonmesh'), 'fullneck', None)]


def asset_path(name):
    e = [a for a in ASSETS if a[0] == name][0]
    return prev_asset() if e[3] == 'prev' else e[1]


def asset_fd(name):
    e = [a for a in ASSETS if a[0] == name][0]
    return C.CYL_PREV if e[3] == 'prev' else None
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


def frame(A, rule, fd=None):
    if rule == 'cylneck':
        jn = C.junction(A, C.FRAME_DEFAULTS['beta_J'], fd=fd)
        top = jn['ramp_top']
        levels = [('closing', jn['u_c']), ('rampTop', top)]
    else:
        jn = C1.junction(A, C1.FRAME_DEFAULTS['beta_J'], rule=rule)
        top = jn['u_r'] - jn['Lk']
        levels = [('rampTop', top)]
    uJ, Lb = jn['uJ'], jn['Lb']
    levels += [('q25', top + 0.25 * (uJ - top)), ('q50', top + 0.5 * (uJ - top)), ('q75', top + 0.75 * (uJ - top)), ('top', uJ),
               ('flare25', uJ - 0.25 * Lb), ('flareMid', uJ - 0.5 * Lb), ('flare75', uJ - 0.75 * Lb), ('shoulder', uJ - Lb)]
    return jn, levels, (jn['u_c'] if rule == 'cylneck' else top)


def near_cylinder(A, jn, X, top, uB, rel=1.05):
    """centreline length from the closing top (ramp top) up to the first level where the section width exceeds rel x
    the width at the cylinder middle (the part of the neck that reads as a cylinder in state X; 0.25 mm normal steps)"""
    uJ = jn['uJ']
    s50 = section(A, jn, top + 0.5 * (uJ - top))
    w50 = float(np.linalg.norm(np.subtract(*pts(X, s50))))
    prev, run = None, 0.0
    for lev in np.arange(top, uB, -2.5e-4):
        sc = section(A, jn, lev)
        a, b = pts(X, sc)
        m = (a + b) / 2
        if prev is not None:
            run += float(np.linalg.norm(m - prev))
        prev = m
        if float(np.linalg.norm(a - b)) > rel * w50:
            return run
    return run


def measure(path, rule, fd=None):
    A = C.Asset(path)
    jn, levels, waist_top = frame(A, rule, fd)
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
            # RN2 fix round: the part above the closing that reads as a cylinder (width within +5 % of the cylinder middle)
            seg['nearCylinderAboveClosing'] = near_cylinder(A, jn, X, jn['ramp_top'], jn['u_B'])

        st = dict(bodyWidth=float(ww.max() - ww.min()), bodyHeight=float((shm - c) @ ax - topb), totalHeight=float((lipm - c) @ ax - topb),
                  lengthFromKnot=L, widths=W, segments=seg, knotWidth=float(np.linalg.norm(X[k0] - X[k1])),
                  lipWidth=float(np.linalg.norm(X[l0] - X[l1])),
                  waist=min(float(np.linalg.norm(np.subtract(*pts(X, sc)))) for sc in waist_secs) if waist_secs else None)
        res['states'][s] = {k: (round(v * 1e3, 2) if isinstance(v, float) else {kk: round(vv * 1e3, 2) for kk, vv in v.items()}
                                if isinstance(v, dict) else v) for k, v in st.items()}
    return res


def main():
    res = {name: measure(asset_path(name), r, asset_fd(name)) for name, _, r, _ in ASSETS}
    os.makedirs(os.path.join(BASE, 'results'), exist_ok=True)
    with open(os.path.join(BASE, 'results', 'measurements.json'), 'w') as f:
        json.dump(res, f, indent=1, ensure_ascii=False)
    cm = lambda v: '%.1f' % (v / 10) if v is not None else '无'  # noqa: E731
    names = dict(v2='v2（本轮修正）', **{'v2-prev': 'v2上一轮（761a90b）', 'B0-L17': 'B0-L17'})
    lines = ['# 三态尺寸（cm）', '', '口径见`scripts/measure_v2.py`文件头。颈长两种读法（RN2-V2）：「颈管」= 结口（结对中点）沿中线到u_J'
             '（flare起点，颈管上端）；「含flare」= 结口到肩部（v2为颈圈过渡带上缘u_B，B0-L17为u_J-L_b，即需求方确认的17cm量法）。'
             '收口 = 结口到圆滑收口上缘（v2含结块、收口与圆滑收口，B0-L17为扎紧段上缘）；圆柱段 = 收口上缘到u_J（B0-L17为颈身）；'
             'flare = u_J到肩部。', '',
             '## 颈长两种读法', '', '|资产|态|颈管（结口到u_J）|含flare（结口到肩部）|颈管/放气|含flare/放气|', '|---|---|---|---|---|---|']
    for name, r in res.items():
        d0 = r['states']['D']['segments']
        for s_ in ('D', 'N', 'M'):
            sg = r['states'][s_]['segments']
            lines.append(f"|{names[name]}|{STATE_CN[s_]}|{cm(sg['neckTube'])}|{cm(sg['neckToShoulder'])}|"
                         f"{sg['neckTube'] / d0['neckTube']:.2f}|{sg['neckToShoulder'] / d0['neckToShoulder']:.2f}|")
    lines += ['', '## 三态尺寸', '',
              '|资产|态|球身宽|球身高（顶到肩部）|总高（顶到唇）|颈长含flare|颈管|收口|圆柱段/颈身|flare|'
              '颈宽：收口上缘/圆柱25%/50%/75%/u_J/flare25%/flare中/flare75%/肩部|结对宽|唇宽|腰宽|', '|' + '---|' * 14]
    for name, r in res.items():
        for s_ in ('D', 'N', 'M'):
            q = r['states'][s_]
            sg, W = q['segments'], q['widths']
            lines.append(f"|{names[name]}|{STATE_CN[s_]}|{cm(q['bodyWidth'])}|{cm(q['bodyHeight'])}|{cm(q['totalHeight'])}|{cm(sg['neckToShoulder'])}|"
                         f"{cm(sg['neckTube'])}|{cm(sg['closing'])}|{cm(sg['cylinder'])}|{cm(sg['flare'])}|"
                         f"{cm(W['rampTop'])}/{cm(W['q25'])}/{cm(W['q50'])}/{cm(W['q75'])}/{cm(W['top'])}/{cm(W['flare25'])}/{cm(W['flareMid'])}/"
                         f"{cm(W['flare75'])}/{cm(W['shoulder'])}|{cm(q['knotWidth'])}|{cm(q['lipWidth'])}|{cm(q['waist'])}|")
    for name in ('v2', 'v2-prev'):
        v = res[name]['states']
        lines += ['', f'{names[name]}的收口再分：结块加收口（结口到收口顶u_c，结口尺度，1.33倍标准）与圆滑收口（u_c到收口上缘），'
                  '以及收口上缘以上读作圆柱的长度（宽度不超过圆柱中部宽度的1.05倍）：',
                  '', '|态|结块加收口|圆滑收口|收口顶宽|收口上缘以上读作圆柱|', '|---|---|---|---|---|']
        for s_ in ('D', 'N', 'M'):
            sg = v[s_]['segments']
            lines.append(f"|{STATE_CN[s_]}|{cm(sg['knotBlockAndClosing'])}|{cm(sg['roundedClosing'])}|{cm(v[s_]['widths']['closing'])}|"
                         f"{cm(sg['nearCylinderAboveClosing'])}|")
    with open(os.path.join(BASE, 'results', 'measurements.md'), 'w') as f:
        f.write('\n'.join(lines) + '\n')
    print('\n'.join(lines))


if __name__ == '__main__':
    main()
