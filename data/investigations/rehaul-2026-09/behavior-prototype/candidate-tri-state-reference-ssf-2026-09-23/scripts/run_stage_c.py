"""Stage C (design doc 10.3): hand-authored tri-states through the certifier only (C1, C3-C6, C5 reduced to hole area > 0).
Round 2 (decision 7): in manual mode C6 gates only the nozzle identity, order and axis; the knot-block similarity is
reported (knotSimDev) but not gated. The 'knotRescaled' variant is kept for the edits whose raw knot similarity misses
the generator-mode 1e-3 line, as a report.

Inputs: the legacy seven assets as existing author tri-states (Resources/meshes, read only), local edits of the generated
tri-states (generated-assets/*.balloonmesh from run_stage_a.py default), and red control R7 (closed hole).
Each edit is applied once as a user would apply it ('raw'); the ones that change the net area are also certified with the
knot block re-scaled to the new body scale ('knotRescaled'), which separates the edit itself from the C6 knot semantic
(269 normalises max by sqrt(A_n/A_raw), so the knot block must scale with the body to stay at normal size in X_mat).
Writes results/stageC.json.
"""
import json
import math
import os
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import ssf_certifier as cert  # noqa: E402
from run_stage_a import endpoint_view  # noqa: E402

BASE = os.path.dirname(HERE)
WT = os.path.abspath(os.path.join(BASE, '..', '..', '..', '..', '..'))
GA = os.path.join(BASE, 'generated-assets')
SEVEN = ['round', 'treble', 'notes', 'bunny', 'donut', 'heart', 'rabbit-cookie']
R = lambda sh: os.path.join(WT, 'Resources', 'meshes', sh + '.balloonmesh')


def load(path):
    with open(path) as f:
        return json.load(f)


def get(a, key):
    return np.array([[p['x'], p['y']] for p in a['keyframes'][key]], float)


def put(a, key, B):
    a = json.loads(json.dumps(a))
    a['keyframes'][key] = [dict(x=float(x), y=float(y)) for x, y in B]
    return a


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def scale_hole(a, target_ratio):
    N, M = get(a, 'standard'), get(a, 'max')
    L = [l for l in a['loops'] if l['kind'] == 'hole'][0]
    ids = np.arange(L['start'], L['start'] + L['count'])
    hn = abs(cert.shoelace(N[ids]))
    hm = abs(cert.shoelace(M[ids]))
    alpha = math.sqrt(target_ratio * hn / hm)
    c = M[ids].mean(0)
    M = M.copy()
    M[ids] = c + alpha * (M[ids] - c)
    return put(a, 'max', M), dict(alpha=alpha, fromRatio=hm / hn, toRatio=target_ratio)


def ear_edit(a, key, mode):
    """bunny: the outer vertex farthest along -axis is an ear tip. 'lengthen': Gaussian outward bump (12 mm at normal scale,
    sigma 20 mm, both times the key-frame scale). 'bend': rotate the ear by 25 degrees about a point 45 mm (scaled) below the tip,
    weight smoothstep along the ear."""
    B = get(a, key)
    N = get(a, 'standard')
    n = [l for l in a['loops'] if l['kind'] == 'outer'][0]['count']
    ax = np.array([a['nozzle']['axis']['x'], a['nozzle']['axis']['y']])
    tip = int(np.argmin(N[:n] @ ax))
    scl = math.sqrt(abs(cert.shoelace(B[:n])) / abs(cert.shoelace(N[:n])))
    B = B.copy()
    if mode == 'lengthen':
        c = B[:n].mean(0)
        d = (B[tip] - c) / np.linalg.norm(B[tip] - c)
        r = np.linalg.norm(B[:n] - B[tip], axis=1)
        w = np.exp(-0.5 * (r / (0.020 * scl)) ** 2)
        B[:n] += (0.012 * scl) * w[:, None] * d[None, :]
    else:
        pivot = B[tip] + ax * 0.045 * scl
        r = np.linalg.norm(B[:n] - B[tip], axis=1)
        w = 1 - smooth((r - 0.02 * scl) / (0.03 * scl))
        th = math.radians(25) * w
        rel = B[:n] - pivot
        B[:n] = pivot + np.stack([np.cos(th) * rel[:, 0] - np.sin(th) * rel[:, 1], np.sin(th) * rel[:, 0] + np.cos(th) * rel[:, 1]], 1)
    return put(a, key, B), dict(tipVertex=tip, mode=mode, key=key)


def neck_edit(a, key, delta_mm):
    """Lengthen the neck of one key frame: outer vertices with u > u_J move by delta along the axis, a smoothstep over the band
    [u_J - L_b, u_J] of that key frame (u_J from the certifier's own junction rule on normal, scaled to the key frame)."""
    A = cert.Asset(a)
    jn = cert.junction(A, cert.BETA_J_DEFAULT)
    B = get(a, key)
    N = get(a, 'standard')
    n = [l for l in a['loops'] if l['kind'] == 'outer'][0]['count']
    lip = a['nozzle']['lips']
    O = (B[lip[0]] + B[lip[1]]) / 2
    scl = np.linalg.norm(B[a['nozzle']['knot'][0]] - B[a['nozzle']['knot'][1]]) / np.linalg.norm(N[a['nozzle']['knot'][0]] - N[a['nozzle']['knot'][1]])
    u = (B[:n] - O) @ A.ax
    uJ = jn['uJ'] * scl
    Lb = 1.5 * 2 * jn['a1'] * scl          # round 2: band = 1.5 x synthesized neck width (round 1: 3 x root width)
    w = smooth((u - (uJ - Lb)) / Lb)
    B = B.copy()
    B[:n] += (delta_mm * 1e-3) * w[:, None] * A.ax[None, :]
    return put(a, key, B), dict(key=key, delta_mm=delta_mm, uJ_mm=uJ * 1e3, Lb_mm=Lb * 1e3)


def rescale_knot(a):
    """Re-scale the max knot block (knot + lip) about its centre to the edited body scale sqrt(A_M/A_N), keeping its rotation."""
    A = cert.Asset(a)
    s = math.sqrt(A.net(A.M) / A.net(A.N))
    kl = list(a['nozzle']['knot']) + list(a['nozzle']['lips'])
    P, Q = A.N[kl] - A.N[kl].mean(0), A.M[kl] - A.M[kl].mean(0)
    U, _, Vt = np.linalg.svd(P.T @ Q)
    Rm = (U @ Vt).T
    M = A.M.copy()
    M[kl] = A.M[kl].mean(0) + s * (P @ Rm.T)
    return put(a, 'max', M)


def brief(r):
    ck = r['checks']
    return dict(passed=r['passedAll'], failed=r['failed'],
                C1=dict(DN=ck['C1']['DN']['minTri_mm2'], NM=ck['C1']['NM']['minTri_mm2'], nonPos=[ck['C1']['DN']['nonPositive'], ck['C1']['NM']['nonPositive']],
                        worstDN=dict(tri=ck['C1']['DN']['triangle'], fill=ck['C1']['DN']['fill']), worstNM=dict(tri=ck['C1']['NM']['triangle'], fill=ck['C1']['NM']['fill'])),
                C2=[ck['C2']['DN']['lambdaMin'], ck['C2']['NM']['lambdaMin']],
                C3=dict(DN=ck['C3']['contactsDN']['count'], NM=ck['C3']['contactsNM']['count'], firstDN=ck['C3']['contactsDN']['first'][:2],
                        firstNM=ck['C3']['contactsNM']['first'][:2], minNonAdjGap_mm=ck['C3']['minNonAdjacentGap_mm'], minRing5Gap_mm=ck['C3']['minRingSep5Gap_mm']),
                C4=dict(passed=ck['C4']['passed'], netRatio_D_M=ck['C4']['netRatio_D_M'], areaTableError=ck['C4']['areaTableError'],
                        chords={k: v['monotoneIncreasing'] for k, v in ck['C4']['chords'].items()}),
                C5=dict(passed=ck['C5']['passed'], holes=[dict(ratioD=h['holeRatio_D'], ratioM=h['holeRatio_M'], minPathArea_mm2=h['minPathArea_mm2']) for h in ck['C5']['holes']]),
                C6=dict(passed=ck['C6']['passed'], roles=ck['C6']['rolesUnchanged'], knotSimDev=ck['C6']['knotBlockSimilarityDev'],
                        knotPairRatios=ck['C6']['knotBlockPairRatios'], bodyScale=ck['C6']['bodyScale'], order=ck['C6']['orderOK'], axis=ck['C6']['axisOK']),
                deflTriRatioMin=r['report']['deflatedTriAreaRatio']['min'], deflatedKnotRestRatio=r['report']['deflatedKnotRestRatio'],
                X_mat_knotWidth=r['report']['authorContribution']['knotWidth'],
                X_mat_lipWidth=r['report']['authorContribution']['lipWidth'])


def main():
    out = dict(task='TSR-SSF-R2-2026-09-23 stage C (C6 manual: identity, order and axis gated, knot similarity reported)', started=time.strftime('%Y-%m-%d %H:%M:%S'), legacy={}, edits={}, R7={})
    for sh in SEVEN:
        r = cert.certify(R(sh), 'manual', None, R(sh), sigma_b=1 / 4.354285714285713)
        out['legacy'][sh] = brief(r)
        print('legacy', sh, out['legacy'][sh]['failed'], flush=True)
    G = lambda sh: load(os.path.join(GA, sh + '.balloonmesh'))
    edits = []
    for sh in ('treble', 'donut'):
        edits.append((f'{sh}-expand-hole-1.00', sh, lambda a: scale_hole(a, 1.00)))
        edits.append((f'{sh}-shrink-hole-0.45', sh, lambda a: scale_hole(a, 0.45)))
    edits.append(('bunny-ear-lengthen-max', 'bunny', lambda a: ear_edit(a, 'max', 'lengthen')))
    edits.append(('bunny-ear-bend-deflated', 'bunny', lambda a: ear_edit(a, 'deflated', 'bend')))
    edits.append(('bunny-ear-bend-max', 'bunny', lambda a: ear_edit(a, 'max', 'bend')))
    for sh in ('rabbit-cookie', 'treble'):
        edits.append((f'{sh}-neck-plus8mm-max', sh, lambda a: neck_edit(a, 'max', 8.0)))
        edits.append((f'{sh}-neck-plus5mm-deflated', sh, lambda a: neck_edit(a, 'deflated', 5.0)))
    for name, sh, fn in edits:
        a, info = fn(G(sh))
        e = dict(shape=sh, edit=info, raw=brief(cert.certify(a, 'manual', None, R(sh), sigma_b=1 / 4.354285714285713)))
        if e['raw']['C6']['knotSimDev'] >= 1e-3 and 'max' in (info.get('key', 'max'),):
            e['knotRescaled'] = brief(cert.certify(rescale_knot(a), 'manual', None, R(sh), sigma_b=1 / 4.354285714285713))
        out['edits'][name] = e
        print('edit', name, e['raw']['failed'], e.get('knotRescaled', {}).get('failed'), flush=True)
    # R7: closed hole in a hand-authored max (all hole vertices at their centroid), and a reflected (inverted) hole
    a = G('treble')
    M = get(a, 'max')
    L = [l for l in a['loops'] if l['kind'] == 'hole'][0]
    ids = np.arange(L['start'], L['start'] + L['count'])
    c = M[ids].mean(0)
    M1 = M.copy()
    M1[ids] = c
    out['R7']['treble-hole-closed-to-point'] = brief(cert.certify(put(a, 'max', M1), 'manual', None, R('treble')))
    M2 = M.copy()
    ax = np.array([a['nozzle']['axis']['x'], a['nozzle']['axis']['y']])
    rel = M2[ids] - c
    M2[ids] = c + rel - 2 * np.outer(rel @ ax, ax) * 1.0
    M2[ids] = c + 0.02 * (M2[ids] - c)
    out['R7']['treble-hole-collapsed-slit'] = brief(cert.certify(put(a, 'max', M2), 'manual', None, R('treble')))
    # mid-chord variant (review C-2, I2): the max hole ring rotated by 180 degrees about its centroid. The hole area is the
    # same at both key frames; on the N->M chord the ring passes through its centroid near t = 0.5.
    M3 = M.copy()
    M3[ids] = c - (M[ids] - c)
    a3 = put(a, 'max', M3)
    out['R7']['treble-hole-rotated-180-midchord'] = brief(cert.certify(a3, 'manual', None, R('treble')))
    out['R7']['treble-hole-rotated-180-midchord']['endpointView'] = endpoint_view(a3)
    for k, v in out['R7'].items():
        print('R7', k, v['failed'], v['C5'], v.get('endpointView'), flush=True)
    out['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    with open(os.path.join(BASE, 'results', 'stageC.json'), 'w') as f:
        json.dump(json.loads(json.dumps(out, default=float)), f, indent=1)


if __name__ == '__main__':
    main()
