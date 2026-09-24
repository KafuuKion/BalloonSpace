#!/usr/bin/env python3
"""Readings of the second preview batch (task V2-PREVIEW2) from the recorded sequences.

2.x: SEQ_DIR/v2-<scene>.json (manifest), .bin (balloon-seq/2 float32 frames), .readings.ndjson (gas, area row, hands).
1.x: SEQ_DIR/legacy-<scene>.ndjson (per-frame vertices and gas readings dumped by `seqrender legacy --dump`).
Assets: the SSF-Q67 assets for 2.x, Resources/meshes for 1.x (neck stations and the standard keyframe).

Neck (1.x scripts/dev/neck_main.swift `neckGeometry`, the neck-max-reference-2026-09-24 `neckref.neck_main`): station j is
the outer-loop pair (lipA - j, lipB + j); C8 is the polyline from the lip midpoint over the station midpoints 1..8; W_j is
the distance of the pair. Body scale s: |k| of the complex least-squares similarity from the standard keyframe to the
current points on the outer loop without stations 0..12. Isotropic baseline: C8(standard keyframe) * s; e_L = C8 / (C8_N s)
- 1, e_W_j = W_j / (W_j,N s) - 1 (on the SSF round keyframes this gives e_L = +0.881, the table of ssf-q67-2026-09-25).

Squeeze: centroid distance, contact length (boundary edges of one body whose both ends lie within 2 mm of the other body's
outer polygon; mean of the two bodies), compression of each body along the centroid line (projected width over its value
at the press), rotation of each body (similarity angle against frame 0), and the contact slip: at the first frame with
contact, the vertex of each body nearest the other body is fixed as a material point; slip = tangential component (normal
= centroid line) of their separation minus its value at first contact. Slip onset = first time |slip| > 2 mm.

Usage: analyze.py SEQ_DIR OUT_DIR [--repo ROOT]
"""
import json
import math
import os
import struct
import sys

import numpy as np
from matplotlib.path import Path

CONTACT = 2e-3
SLIP = 2e-3
WINDOW = 12


class Asset:
    def __init__(self, path):
        a = json.load(open(path))
        self.shape = a['shape']
        outer = next(l for l in a['loops'] if l['kind'] == 'outer')
        self.n = outer['count']
        self.lips = tuple(a['nozzle']['lips'])
        self.std = np.array([[v['x'], v['y']] for v in a['keyframes']['standard']])
        self.max = np.array([[v['x'], v['y']] for v in a['keyframes']['max']])
        excluded = set()
        for j in range(WINDOW + 1):
            excluded |= {(self.lips[0] - j) % self.n, (self.lips[1] + j) % self.n}
        self.fit = [i for i in range(self.n) if i not in excluded]
        W = self.neck_raw(self.std)['W']
        shoulder = next((j for j in range(3, 13) if W[j] >= 2 * W[2]), 8)
        self.mid = (2 + shoulder + 1) // 2
        self.neck_std = self.neck_raw(self.std)

    def station(self, j):
        return (self.lips[0] - j) % self.n, (self.lips[1] + j) % self.n

    def neck_raw(self, X):
        mid = lambda j: (X[self.station(j)[0]] + X[self.station(j)[1]]) / 2
        run, prev, C = 0.0, mid(0), {}
        for j in range(1, 9):
            m = mid(j)
            run += float(np.linalg.norm(m - prev))
            prev = m
            C[j] = run
        W = {j: float(np.linalg.norm(X[self.station(j)[0]] - X[self.station(j)[1]])) for j in range(0, 13)}
        return dict(C8=C[8], W=W)

    def similarity(self, X, ref=None):
        ref = self.std if ref is None else ref
        A, B = ref[self.fit], X[self.fit]
        a, b = A - A.mean(0), B - B.mean(0)
        za, zb = a[:, 0] + 1j * a[:, 1], b[:, 0] + 1j * b[:, 1]
        k = np.vdot(za, zb) / np.vdot(za, za)
        return abs(k), math.degrees(np.angle(k))

    def neck(self, X):
        r = self.neck_raw(X)
        s, _ = self.similarity(X)
        N = self.neck_std
        m = self.mid
        return dict(C8=r['C8'], W2=r['W'][2], W5=r['W'][m], W8=r['W'][8], s=s, base=N['C8'] * s,
                    eL=r['C8'] / (N['C8'] * s) - 1, eW2=r['W'][2] / (N['W'][2] * s) - 1, eW5=r['W'][m] / (N['W'][m] * s) - 1,
                    eW8=r['W'][8] / (N['W'][8] * s) - 1)


def load_v2(seq, scene):
    stem = os.path.join(seq, 'v2-%s' % scene)
    man = json.load(open(stem + '.json'))
    raw = open(stem + '.bin', 'rb').read()
    floats = np.frombuffer(raw, dtype='<f4')
    per = 7 + sum(4 + 2 * b['vertexCount'] for b in man['bodies'])
    assert floats.size == per * man['frameCount']
    F = floats.reshape(man['frameCount'], per)
    frames = []
    for row in F:
        k = 7
        bodies = []
        for b in man['bodies']:
            fill, flags, dp, nr = row[k:k + 4]
            k += 4
            X = row[k:k + 2 * b['vertexCount']].astype(float).reshape(-1, 2)
            k += 2 * b['vertexCount']
            bodies.append(dict(X=X, fill=float(fill), dP=float(dp), nStd=float(nr)))
        frames.append(bodies)
    readings = [json.loads(l) for l in open(stem + '.readings.ndjson')]
    times = [i * man['frameInterval'] for i in range(man['frameCount'])]
    return man, times, frames, readings


def load_legacy(seq, scene):
    L = [json.loads(l) for l in open(os.path.join(seq, 'legacy-%s.ndjson' % scene))]
    times = [f['time'] for f in L]
    frames = [[dict(X=np.array(b['vertices']), dP=b['pressureDeltaPa'], nStd=b['fillRatio'], layer=b['layer'],
                    grabbed=b['isGrabbed'], pinned=b['isPinned']) for b in f['balloons']] for f in L]
    return times, frames


def point_segment(p, a, b):
    ab = b - a
    t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-30), 0, 1)
    return np.linalg.norm(p - (a + t[:, None] * ab), axis=1) if p.ndim == 2 else None


def distance_to_polygon(P, Q):
    """Distance of every point of P to the closed polyline Q."""
    d = np.full(len(P), np.inf)
    for i in range(len(Q)):
        a, b = Q[i], Q[(i + 1) % len(Q)]
        ab = b - a
        t = np.clip(((P - a) @ ab) / max(ab @ ab, 1e-30), 0, 1)
        d = np.minimum(d, np.linalg.norm(P - (a + t[:, None] * ab), axis=1))
    return d


def contact_length(A, B):
    dA = distance_to_polygon(A, B) < CONTACT
    n = len(A)
    return sum(float(np.linalg.norm(A[(i + 1) % n] - A[i])) for i in range(n) if dA[i] and dA[(i + 1) % n])


def polygon_area(X):
    x, y = X[:, 0], X[:, 1]
    return 0.5 * abs(float(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1))))


def projected_width(X, u):
    p = X @ u
    return float(p.max() - p.min())


def squeeze_metrics(asset, times, frames, press, ramp_end, release, hands=None):
    n = asset.n
    X0 = [frames[0][b]['X'][:n] for b in range(2)]
    ip = min(range(len(times)), key=lambda i: abs(times[i] - press))
    first = None
    rows = []
    for i, t in enumerate(times):
        A, B = frames[i][0]['X'][:n], frames[i][1]['X'][:n]
        cA, cB = A.mean(0), B.mean(0)
        d = float(np.linalg.norm(cB - cA))
        u = (cB - cA) / d
        tang = np.array([-u[1], u[0]])
        cl = 0.5 * (contact_length(A, B) + contact_length(B, A))
        if first is None and cl > 0 and t >= press - 1e-9:
            dA = distance_to_polygon(A, B)
            dB = distance_to_polygon(B, A)
            first = dict(i=i, t=t, a=int(np.argmin(dA)), b=int(np.argmin(dB)))
            first['s0'] = float((A[first['a']] - B[first['b']]) @ tang)
        slip = float((A[first['a']] - B[first['b']]) @ tang) - first['s0'] if first else 0.0
        angle = [asset.similarity(X, ref=X0[k])[1] for k, X in enumerate((A, B))]
        uP = frames[ip][1]['X'][:n].mean(0) - frames[ip][0]['X'][:n].mean(0)
        uP /= np.linalg.norm(uP)
        width = [projected_width(X, u) / projected_width(frames[ip][k]['X'][:n], uP) for k, X in enumerate((A, B))]
        necks = [asset.neck(X) for X in (A, B)]
        # 1.x switches a pair whose centroid distance is below 0.85 (r_A + r_B) (equal-area circle radii) to its deep-overlap
        # whole-body separation and drops the vertex contacts (PhysicsWorld.deepOverlapRatio); vertices inside the other
        # body measure the resulting interpenetration.
        radii = [math.sqrt(polygon_area(X) / math.pi) for X in (A, B)]
        inside = [int(Path(B).contains_points(A).sum()), int(Path(A).contains_points(B).sum())]
        row = dict(t=t, d=d, contact=cl, slip=slip, angle=angle, width=width, necks=necks, inside=inside, deep=d / sum(radii),
                   dP=[frames[i][k]['dP'] for k in range(2)])
        if hands is not None:
            h = hands[i]
            row['force'] = [max([x['forceMagnitude'] for x in h['hands'] if x['body'] == k] or [0.0]) for k in range(2)]
            row['dA'] = [x['area'] / x['areaGoal'] - 1 for x in h['bodies']]
            row['pA'] = [x['areaPressure'] for x in h['bodies']]
        rows.append(row)
    onset = next((r['t'] for r in rows if first and r['t'] >= first['t'] and abs(r['slip']) > SLIP), None)
    hold = [r for r in rows if ramp_end - 1e-9 <= r['t'] <= release + 1e-9]
    active = [r for r in rows if press - 1e-9 <= r['t'] <= release + 1e-9]
    before = [r for r in rows if r['t'] < press + 1e-9]
    after = rows[-1]
    out = dict(
        firstContact=first['t'] if first else None, slipOnset=onset,
        slipAtRelease=next(r['slip'] for r in reversed(rows) if r['t'] <= release + 1e-9),
        slipMaxHold=max(abs(r['slip']) for r in active),
        contactMax=max(r['contact'] for r in active), contactHoldMean=float(np.mean([r['contact'] for r in hold])),
        dPress=next(r['d'] for r in rows if r['t'] >= press - 1e-9), dMin=min(r['d'] for r in active),
        widthMin=[min(r['width'][k] for r in active) for k in range(2)],
        insideMax=max(max(r['inside']) for r in rows), deepMin=min(r['deep'] for r in rows),
        angleAtRelease=[next(r['angle'][k] for r in reversed(rows) if r['t'] <= release + 1e-9) for k in range(2)],
        angleEnd=after['angle'], dEnd=after['d'],
        dP=dict(before=[before[-1]['dP'][k] for k in range(2)], holdMin=[min(r['dP'][k] for r in hold) for k in range(2)],
                holdMax=[max(r['dP'][k] for r in hold) for k in range(2)]),
        neck=dict(
            press=[{q: before[-1]['necks'][k][q] for q in ('C8', 'W5', 'W2', 'eL', 'eW5', 's')} for k in range(2)],
            holdMaxC8=[max(r['necks'][k]['C8'] for r in hold) for k in range(2)],
            holdMaxEL=[max(r['necks'][k]['eL'] for r in hold) for k in range(2)],
            holdMaxW5=[max(r['necks'][k]['W5'] for r in hold) for k in range(2)],
            holdMaxEW5=[max(r['necks'][k]['eW5'] for r in hold) for k in range(2)],
            holdMaxW2=[max(r['necks'][k]['W2'] for r in hold) for k in range(2)],
            end=[{q: after['necks'][k][q] for q in ('C8', 'W5', 'eL', 'eW5')} for k in range(2)]))
    if hands is not None:
        out['forceMax'] = [max(r['force'][k] for r in active) for k in range(2)]
        out['forceBeforeSlip'] = [max([r['force'][k] for r in active if onset is None or r['t'] < onset] or [0.0]) for k in range(2)]
        out['forceAtOnset'] = [next((r['force'][k] for r in rows if onset is not None and r['t'] >= onset - 1e-9), None) for k in range(2)]
        out['forceHoldMean'] = [float(np.mean([r['force'][k] for r in hold])) for k in range(2)]
        out['dAmin'] = [min(r['dA'][k] for r in active) for k in range(2)]
        out['pAmax'] = [max(r['pA'][k] for r in active) for k in range(2)]
    series = [dict(t=round(r['t'], 4), d=r['d'], contact=r['contact'], slip=r['slip'], angle=r['angle'], width=r['width'],
                   C8=[x['C8'] for x in r['necks']], W5=[x['W5'] for x in r['necks']], eL=[x['eL'] for x in r['necks']],
                   dP=r['dP'], **({'force': r['force'], 'dA': r['dA']} if hands is not None else {})) for r in rows[::6]]
    return out, series


def inflate_metrics(assets, times, frames, t_std, t_max, t_end, shapes, extra=None):
    out = {}
    for k, shape in enumerate(shapes):
        a = assets[shape]
        def at(t):
            i = min(range(len(times)), key=lambda j: abs(times[j] - t))
            f = frames[i][k]
            r = a.neck(f['X'][:a.n])
            r.update(t=times[i], dP=f['dP'], nStd=f['nStd'])
            if 'fill' in f:
                r['fill'] = f['fill']
            return r
        S, M, E = at(t_std), at(t_max), at(t_end)
        kN, kM = a.neck_raw(a.std), a.neck_raw(a.max)
        sM, _ = a.similarity(a.max)
        out[shape] = dict(standard=S, max=M, end=E,
                          ratioC8=M['C8'] / S['C8'], ratioScale=M['s'] / S['s'],
                          dynamicBaselineC8=S['C8'] * M['s'] / S['s'],
                          keyframes=dict(C8N=kN['C8'], C8M=kM['C8'], sM=sM, baseM=kN['C8'] * sM, eL=kM['C8'] / (kN['C8'] * sM) - 1,
                                         W5N=kN['W'][a.mid], W5M=kM['W'][a.mid], eW5=kM['W'][a.mid] / (kN['W'][a.mid] * sM) - 1, mid=a.mid,
                                         W2N=kN['W'][2], W2M=kM['W'][2]),
                          series=[dict(t=round(times[i], 3), **{q: v for q, v in a.neck(frames[i][k]['X'][:a.n]).items() if q in ('C8', 'W5', 's', 'eL')},
                                       dP=frames[i][k]['dP'], nStd=frames[i][k]['nStd']) for i in range(0, len(times), 15)])
    return out


def main():
    seq, outdir = sys.argv[1], sys.argv[2]
    root = sys.argv[sys.argv.index('--repo') + 1] if '--repo' in sys.argv else os.path.abspath(os.path.join(os.path.dirname(__file__), '../../../../..'))
    ssf = os.path.join(root, 'data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets')
    legacy = os.path.join(root, 'Resources/meshes')
    A2 = {s: Asset(os.path.join(ssf, s + '.balloonmesh')) for s in ('round', 'notes')}
    A1 = {s: Asset(os.path.join(legacy, s + '.balloonmesh')) for s in ('round', 'notes')}
    result, series = {}, {}
    protocols = {'squeeze': (0.0, 0.2, 0.7, 1.7), 'squeeze-mu0': (0.0, 0.2, 0.7, 1.7), 'squeeze-max': (2.0, 2.2, 2.7, 3.7)}
    for scene, (press, r0, r1, rel) in protocols.items():
        man, times, frames, readings = load_v2(seq, scene)
        assert man['status'] == ['completed'], man['status']
        m, s = squeeze_metrics(A2['round'], times, frames, press, r1, rel, hands=readings)
        m.update(cpuSeconds=man['cpuSeconds'], splitSteps=man['splitSteps'], maxOuter=man['maxOuterIterations'], frames=man['frameCount'])
        result['v2-' + scene], series['v2-' + scene] = m, s
        if scene != 'squeeze-mu0':
            times1, frames1 = load_legacy(seq, scene)
            m1, s1 = squeeze_metrics(A1['round'], times1, frames1, press, r1, rel)
            m1['layers'] = sorted({b['layer'] for f in frames1 for b in f})
            result['legacy-' + scene], series['legacy-' + scene] = m1, s1
    man, times, frames, readings = load_v2(seq, 'inflate')
    assert man['status'] == ['completed'], man['status']
    r = inflate_metrics(A2, times, frames, 3.25, 7.25, times[-1], ['round', 'notes'])
    r['run'] = dict(cpuSeconds=man['cpuSeconds'], splitSteps=man['splitSteps'], maxOuter=man['maxOuterIterations'], frames=man['frameCount'])
    result['v2-inflate'] = r
    times1, frames1 = load_legacy(seq, 'inflate')
    result['legacy-inflate'] = inflate_metrics(A1, times1, frames1, 3.25, 7.25, times1[-1], ['round', 'notes'])
    os.makedirs(outdir, exist_ok=True)
    for key in ('v2-inflate', 'legacy-inflate'):
        series[key] = {s: result[key][s].pop('series') for s in ('round', 'notes')}
    json.dump(result, open(os.path.join(outdir, 'readings.json'), 'w'), indent=1, sort_keys=True, default=float)
    json.dump(series, open(os.path.join(outdir, 'series.json'), 'w'), sort_keys=True, default=float)
    write_tables(result, os.path.join(outdir, 'tables.md'))
    print(open(os.path.join(outdir, 'tables.md')).read())


def mm(x):
    return '%.1f' % (1000 * x)


def write_tables(R, path):
    L = []
    L.append('## 挤压\n')
    L.append('|运行|首次接触s|滑移起点s（>2mm）|保持期末滑移mm|接触长最大/保持均值mm|质心距 按下→最小mm（最小/(r_A+r_B)）|穿入对方的顶点最多|沿挤压方向宽度最小（按下=1）|松手时转角°（左、右）|抓力最大N（滑移前）|保持均值N|面积偏差最小|面积行Δp最大N/m|ΔP按下→保持kPa|')
    L.append('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|')
    for key in ('v2-squeeze', 'v2-squeeze-mu0', 'legacy-squeeze', 'v2-squeeze-max', 'legacy-squeeze-max'):
        m = R[key]
        f = lambda v: '无' if v is None else '%.2f' % v
        force = '%.2f、%.2f（%.2f、%.2f）' % (*m['forceMax'], *m['forceBeforeSlip']) if 'forceMax' in m else '无读数'
        hold = '%.2f、%.2f' % tuple(m['forceHoldMean']) if 'forceHoldMean' in m else '无'
        dA = '%+.3f%%、%+.3f%%' % tuple(100 * x for x in m['dAmin']) if 'dAmin' in m else '无'
        pA = '%.2f、%.2f' % tuple(m['pAmax']) if 'pAmax' in m else '无'
        dP = '%.1f→%.1f至%.1f' % (m['dP']['before'][0] / 1e3, min(m['dP']['holdMin']) / 1e3, max(m['dP']['holdMax']) / 1e3)
        L.append('|%s|%s|%s|%s|%s/%s|%s→%s（%.2f）|%d|%.3f、%.3f|%+.0f、%+.0f|%s|%s|%s|%s|%s|' % (
            key, f(m['firstContact']), f(m['slipOnset']), mm(m['slipAtRelease']), mm(m['contactMax']), mm(m['contactHoldMean']),
            mm(m['dPress']), mm(m['dMin']), m['deepMin'], m['insideMax'], m['widthMin'][0], m['widthMin'][1], m['angleAtRelease'][0], m['angleAtRelease'][1],
            force, hold, dA, pA, dP))
    L.append('\n### 挤压中的颈部（neck_main口径，左球、右球）\n')
    L.append('|运行|按下时C8 mm（e_L）|保持期C8最大mm（e_L最大）|按下时颈中宽W5 mm|保持期W5最大mm（e_W最大）|保持期颈根W2最大mm|结束时C8 mm（e_L）|')
    L.append('|---|---|---|---|---|---|---|')
    for key in ('v2-squeeze', 'v2-squeeze-mu0', 'legacy-squeeze', 'v2-squeeze-max', 'legacy-squeeze-max'):
        n = R[key]['neck']
        L.append('|%s|%s|%s|%s|%s|%s|%s|' % (
            key,
            '、'.join('%s（%+.3f）' % (mm(p['C8']), p['eL']) for p in n['press']),
            '、'.join('%s（%+.3f）' % (mm(c), e) for c, e in zip(n['holdMaxC8'], n['holdMaxEL'])),
            '、'.join(mm(p['W5']) for p in n['press']),
            '、'.join('%s（%+.3f）' % (mm(c), e) for c, e in zip(n['holdMaxW5'], n['holdMaxEW5'])),
            '、'.join(mm(c) for c in n['holdMaxW2']),
            '、'.join('%s（%+.3f）' % (mm(p['C8']), p['eL']) for p in n['end'])))
    L.append('\n## 充放气的颈部（neck_main口径）\n')
    L.append('颈中宽取站m：round m=5、notes m=3（根站2与宽度到根宽2倍的站之间，向上取整），下表记作W_m。\n')
    L.append('|引擎|形状|标准t=3.25s：n/n_std、ΔP kPa、C8 mm、W_m mm、s|极限t=7.25s：n/n_std、ΔP kPa、C8 mm、W_m mm、s|C8极限/标准（s极限/标准）|极限C8对动态等比基线mm|e_L极限（关键帧）|e_W_m极限（关键帧）|颈根W2标准→极限mm|放空后C8 mm|')
    L.append('|---|---|---|---|---|---|---|---|---|---|')
    for key, label in (('v2-inflate', '2.x'), ('legacy-inflate', '1.x')):
        for shape in ('round', 'notes'):
            m = R[key][shape]
            S, M, E, K = m['standard'], m['max'], m['end'], m['keyframes']
            L.append('|%s|%s|%.2f、%.1f、%s、%s、%.3f|%.2f、%.1f、%s、%s、%.3f|%.2f（%.2f）|%s对%s|%+.3f（%+.3f）|%+.3f（%+.3f）|%s→%s|%s|' % (
                label, shape, S['nStd'], S['dP'] / 1e3, mm(S['C8']), mm(S['W5']), S['s'], M['nStd'], M['dP'] / 1e3, mm(M['C8']), mm(M['W5']), M['s'],
                m['ratioC8'], m['ratioScale'], mm(M['C8']), mm(m['dynamicBaselineC8']), M['eL'], K['eL'], M['eW5'], K['eW5'],
                mm(S['W2']), mm(M['W2']), mm(E['C8'])))
    L.append('\n关键帧（静态）：')
    for key, label in (('v2-inflate', '2.x SSF-Q67'), ('legacy-inflate', '1.x')):
        for shape in ('round', 'notes'):
            K = R[key][shape]['keyframes']
            L.append('- %s %s：C8标准%s mm、极限%s mm、等比基线%s mm（s=%.4f），W_m标准%s mm、极限%s mm，颈根W2标准%s mm、极限%s mm' % (
                label, shape, mm(K['C8N']), mm(K['C8M']), mm(K['baseM']), K['sM'], mm(K['W5N']), mm(K['W5M']), mm(K['W2N']), mm(K['W2M'])))
    open(path, 'w').write('\n'.join(L) + '\n')


if __name__ == '__main__':
    main()
