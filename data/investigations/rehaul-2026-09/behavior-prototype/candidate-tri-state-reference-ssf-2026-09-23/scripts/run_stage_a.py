"""Stage A (design doc 10.1): static generation and certification.

Writes (incrementally, one JSON per part):
  results/stageA-default.json      default constants, every input: generation, C1-C8, reports, sym(D Phi), author table
  results/stageA-determinism.json  two independent CLI runs byte-compared, RK4 120/240/480 endpoint differences,
                                   RK4 order sweep on treble (2..32 steps against 480)
  results/stageA-sweep.json        constant sweep (separable per chord, full factorial for treble, donut, rabbit-cookie)
  results/stageA-red.json          red controls R2-R6, R8-R10 (R1 in stageA-annulus.json, R7 in stageC.json)
  generated-assets/<name>.balloonmesh and <name>.ssf.json for the default run (not for the neck sweep)
Usage: python3 run_stage_a.py [default|determinism|sweep|red|all]
"""
import filecmp
import glob
import itertools
import json
import math
import os
import subprocess
import sys
import tempfile
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import ssf_generator as gen  # noqa: E402
import ssf_certifier as cert  # noqa: E402

BASE = os.path.dirname(HERE)
WT = os.path.abspath(os.path.join(BASE, '..', '..', '..', '..', '..'))
RES = os.path.join(BASE, 'results')
GA = os.path.join(BASE, 'generated-assets')
SEVEN = ['round', 'treble', 'notes', 'bunny', 'donut', 'heart', 'rabbit-cookie']
RED_INPUTS = {'syn-uarm'}


def inputs():
    items = [(sh, os.path.join(WT, 'Resources', 'meshes', sh + '.balloonmesh'), 'asset') for sh in SEVEN]
    for p in sorted(glob.glob(os.path.join(BASE, 'inputs', 'compiled', '*.balloonmesh'))):
        n = os.path.basename(p)[:-len('.balloonmesh')]
        items.append((n, p, 'synthetic' if n.startswith('syn-') else 'newsvg'))
    for p in sorted(glob.glob(os.path.join(BASE, 'inputs', 'compiled', 'necksweep', 'L*', 'rabbit-cookie.balloonmesh'))):
        items.append(('necksweep-' + os.path.basename(os.path.dirname(p)), p, 'necksweep'))
    return items


def jsonable(x):
    return json.loads(json.dumps(x, default=lambda o: o.tolist() if hasattr(o, 'tolist') else float(o)))


def save(name, obj):
    os.makedirs(RES, exist_ok=True)
    with open(os.path.join(RES, name), 'w') as f:
        json.dump(jsonable(obj), f, indent=1)


def run_one(path, params=None, reference=True, cache=None):
    try:
        asset, sc, ctx = gen.generate(path, params, cache)
    except gen.GenerationFailure as e:
        return None, None, None, dict(generationFailure=e.code, detail=e.detail)
    sc = jsonable(sc)
    r = cert.certify(asset, 'generator', sc, path if reference else None)
    return asset, sc, ctx, r


def summary(r):
    if 'generationFailure' in r:
        return dict(generationFailure=r['generationFailure'], detail=r['detail'])
    ck = r['checks']
    s = dict(passedAll=r['passedAll'], passedAllWithC2=r['passedAllWithC2'], failed=r['failed'],
             C1_minTri_mm2_DN_NM=[ck['C1']['DN']['minTri_mm2'], ck['C1']['NM']['minTri_mm2']],
             C1_minChordAreaRatio_DN_NM=[ck['C1']['DN']['minChordAreaRatio'], ck['C1']['NM']['minChordAreaRatio']],
             C2_lambdaMin_DN_NM=[ck['C2']['DN']['lambdaMin'], ck['C2']['NM']['lambdaMin']],
             C3_contacts_DN_NM=[ck['C3']['contactsDN']['count'], ck['C3']['contactsNM']['count']],
             C3_minNonAdjGap_mm=ck['C3']['minNonAdjacentGap_mm'], C3_minRingSep5Gap_mm=ck['C3']['minRingSep5Gap_mm'],
             C4_netRatio_D_M=ck['C4']['netRatio_D_M'], C4_areaTableError=ck['C4']['areaTableError'],
             C5_holes=[dict(ratioM=h['holeRatio_M'], pcaMinor=h['pcaMinorRatio'], gap5=h['ringGap5Ratio'], aspectN=h['aspect_N'],
                            aspectM=h['aspect_M']) for h in ck['C5']['holes']],
             C6_knotSimDev=ck['C6']['knotBlockSimilarityDev'], C6_orderOK=ck['C6']['orderOK'], C6_axisOK=ck['C6']['axisOK'],
             C7=dict((k, ck['C7'].get(k)) for k in ('junctionFound', 'slabContamination', 'bandLateralPoints', 'uJ_mm', 'a1_mm', 'holeLawDev')),
             C8=dict((k, ck['C8'].get(k)) for k in ('passed', 'netRatioRelDev', 'nozzleSimilarityDev', 'bodySimilarityDev', 'bodyVertices',
                                                    'declaredMatchesDesign')),
             outerLoopAreaRatio=r['report']['outerLoopAreaRatio'], deflatedKnotRestRatio=r['report']['deflatedKnotRestRatio'],
             deflMinTriRatio=r['report']['deflatedTriAreaRatio'])
    return s


def part_default():
    out = dict(task='TSR-SSF-2026-09-23 stage A default', started=time.strftime('%Y-%m-%d %H:%M:%S'), params=gen.DEFAULTS,
               rho_A=gen.RHO_A, sigma_b=gen.SIGMA_B, inputs={})
    os.makedirs(GA, exist_ok=True)
    for name, path, kind in inputs():
        t0 = time.time()
        asset, sc, ctx, r = run_one(path)
        entry = dict(kind=kind, source=os.path.relpath(path, WT), redControl=name in RED_INPUTS)
        if asset is None:
            entry['result'] = r
        else:
            if kind != 'necksweep':
                gen.write_asset(asset, os.path.join(GA, name + '.balloonmesh'))
                gen.write_sidecar(sc, os.path.join(GA, name + '.ssf.json'))
                pr = gen.passive_report(ctx, grid_n=31)
                pr = {k: v for k, v in pr.items() if k not in ('grid', 'lam')}
                entry['passive'] = pr
            entry['sidecar'] = dict((k, sc[k]) for k in ('kappa', 's_m0', 's_m', 'netRatioMax', 'holeRatioMax', 'lambdaCheck', 'neck', 'knot'))
            entry['summary'] = summary(r)
            entry['certificate'] = r
        entry['seconds'] = time.time() - t0
        out['inputs'][name] = entry
        s = entry.get('summary', entry.get('result'))
        print(name, kind, json.dumps(jsonable({k: s.get(k) for k in ('passedAllWithC2', 'failed', 'generationFailure')})), flush=True)
        save('stageA-default.json', out)
    out['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    save('stageA-default.json', out)


def part_determinism():
    out = dict(task='TSR-SSF-2026-09-23 stage A determinism', started=time.strftime('%Y-%m-%d %H:%M:%S'), cli={}, rk4={})
    tmp = tempfile.mkdtemp(prefix='ssf-det-')
    for name, path, kind in inputs():
        if kind == 'necksweep':
            continue
        files = []
        ok = True
        for rep in (0, 1):
            f = os.path.join(tmp, f'{name}-{rep}.balloonmesh')
            p = subprocess.run([sys.executable, os.path.join(HERE, 'ssf_generator.py'), path, f], capture_output=True, text=True)
            ok &= p.returncode == 0
            files.append(f)
        if ok:
            same = filecmp.cmp(files[0], files[1], shallow=False)
            ga = os.path.join(GA, name + '.balloonmesh')
            same_ga = filecmp.cmp(files[0], ga, shallow=False) if os.path.exists(ga) else None
            out['cli'][name] = dict(twoRunsByteIdentical=same, identicalToGeneratedAssets=same_ga, bytes=os.path.getsize(files[0]))
        else:
            out['cli'][name] = dict(generationFailed=True)
        Ms = {}
        for st in (120, 240, 480):
            try:
                a, sc, ctx = gen.generate(path, dict(rk4_steps=st))
                Ms[st] = ctx['M']
            except gen.GenerationFailure as e:
                Ms[st] = None
        if all(v is not None for v in Ms.values()):
            out['rk4'][name] = dict(maxDiff_mm_120_240=float(np.max(np.linalg.norm(Ms[120] - Ms[240], axis=1)) * 1e3),
                                    maxDiff_mm_240_480=float(np.max(np.linalg.norm(Ms[240] - Ms[480], axis=1)) * 1e3))
        print(name, out['cli'][name], out['rk4'].get(name), flush=True)
        save('stageA-determinism.json', out)
    # RK4 order on treble: endpoint difference of 2..32 steps against 480 steps (s_m re-estimated per step count,
    # as the generator does); fourth order means the difference falls about 16x per doubling
    path = os.path.join(WT, 'Resources', 'meshes', 'treble.balloonmesh')
    ref = gen.generate(path, dict(rk4_steps=480))[2]['M']
    order = {}
    for st in (2, 4, 8, 16, 32):
        order[st] = float(np.max(np.linalg.norm(gen.generate(path, dict(rk4_steps=st))[2]['M'] - ref, axis=1)) * 1e3)
    out['rk4OrderTreble'] = dict(reference_steps=480, maxDiff_mm=order,
                                 reductionPerDoubling=[order[a] / order[b] for a, b in ((2, 4), (4, 8), (8, 16), (16, 32))])
    print('rk4 order treble', out['rk4OrderTreble'], flush=True)
    out['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    save('stageA-determinism.json', out)


DEFL_GRID = [dict(beta_J=b, Lb_factor=l) for b in (1.3, 1.5, 1.8) for l in (2.0, 3.0, 4.0)]
MAX_GRID = [dict(rho_H=r, rk4_steps=s, chi_factor=c) for r in (0.6, 0.72, 0.85) for s in (120, 240, 480) for c in (1.0, 1.5, 2.0)]
FULL = {'treble', 'donut', 'rabbit-cookie'}


def compact(r):
    if 'generationFailure' in r:
        return dict(pass_=False, generationFailure=r['generationFailure'])
    ck = r['checks']
    return dict(pass_=r['passedAllWithC2'], failed=r['failed'] + ([] if ck['C2']['allPositive'] else ['C2']),
                c1=[round(ck['C1']['DN']['minTri_mm2'], 4), round(ck['C1']['NM']['minTri_mm2'], 4)],
                c2=[round(ck['C2']['DN']['lambdaMin'], 4), round(ck['C2']['NM']['lambdaMin'], 4)],
                c3=[ck['C3']['contactsDN']['count'], ck['C3']['contactsNM']['count']],
                holes=[round(h['holeRatio_M'], 5) for h in ck['C5']['holes']],
                pca=[round(h['pcaMinorRatio'], 3) for h in ck['C5']['holes']], gap5=[round(h['ringGap5Ratio'], 3) for h in ck['C5']['holes']],
                slab=ck['C7'].get('slabContamination'), knotDev=ck['C6']['knotBlockSimilarityDev'],
                deflMin=round(r['report']['deflatedTriAreaRatio']['min'], 5))


def part_sweep():
    out = dict(task='TSR-SSF-2026-09-23 stage A sweep', started=time.strftime('%Y-%m-%d %H:%M:%S'), deflGrid=DEFL_GRID, maxGrid=MAX_GRID,
               inputs={})
    for name, path, kind in inputs():
        cache = {}
        e = dict(kind=kind, defl={}, max={})
        for p in DEFL_GRID:
            e['defl'][f"b{p['beta_J']}_L{p['Lb_factor']}"] = compact(run_one(path, p, reference=False, cache=cache)[3])
        if kind != 'necksweep':
            for p in MAX_GRID:
                e['max'][f"r{p['rho_H']}_n{p['rk4_steps']}_x{p['chi_factor']}"] = compact(run_one(path, p, reference=False, cache=cache)[3])
        if name in FULL:
            e['full'] = {}
            for pd, pm in itertools.product(DEFL_GRID, MAX_GRID):
                p = dict(pd)
                p.update(pm)
                key = f"b{p['beta_J']}_L{p['Lb_factor']}_r{p['rho_H']}_n{p['rk4_steps']}_x{p['chi_factor']}"
                c = compact(run_one(path, p, reference=False, cache=cache)[3])
                e['full'][key] = dict(pass_=c['pass_'], failed=c.get('failed', c.get('generationFailure')))
        d_ok = [k for k, v in e['defl'].items() if v['pass_']]
        m_ok = [k for k, v in e['max'].items() if v['pass_']]
        e['deflPassCount'] = f'{len(d_ok)}/{len(DEFL_GRID)}'
        e['maxPassCount'] = f'{len(m_ok)}/{len(e["max"])}' if e['max'] else None
        if 'full' in e:
            e['fullPassCount'] = f"{sum(v['pass_'] for v in e['full'].values())}/{len(e['full'])}"
            sep = {k for k, v in e['full'].items() if v['pass_']}
            prod = {f'{a}_{b}' for a in d_ok for b in m_ok}
            e['fullEqualsSeparableProduct'] = sep == prod
        out['inputs'][name] = e
        print(name, e['deflPassCount'], e['maxPassCount'], e.get('fullPassCount'), e.get('fullEqualsSeparableProduct'), flush=True)
        save('stageA-sweep.json', out)
    out['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    save('stageA-sweep.json', out)


def endpoint_view(a):
    """What an endpoint-only certificate would see (review C-2): triangle orientation, hole areas and net areas at the
    three key frames only. A mid-chord red control is meaningful when all of these are clean."""
    A = cert.Asset(a)
    X = {k: A.mat(B) for k, B in (('D', A.D), ('N', A.N), ('M', A.M))}
    aN = cert.tri_area(X['N'], A.T)
    sgn = 1.0 if (aN > 0).sum() >= (aN < 0).sum() else -1.0
    triMin = {k: float((sgn * cert.tri_area(B, A.T)).min() * 1e6) for k, B in X.items()}
    holes = [L for L in A.loops if L['kind'] == 'hole']
    hole = {}
    for k, B in (('D', A.D), ('N', A.N), ('M', A.M)):
        hole[k] = [float(np.sign(cert.shoelace(A.N[A.loop_ids(L)])) * cert.shoelace(B[A.loop_ids(L)]) * 1e6) for L in holes]
    net = {k: float(A.net(B)) for k, B in (('D', A.D), ('N', A.N), ('M', A.M))}
    return dict(triMin_mm2=triMin, allTrianglesPositiveAtKeyframes=bool(min(triMin.values()) > 0), holeArea_mm2=hole,
                holesPositiveAtKeyframes=bool(all(v > 0 for vs in hole.values() for v in vs)),
                netArea_m2=net, netIncreasingAtKeyframes=bool(net['D'] < net['N'] < net['M']))


def part_red():
    out = dict(task='TSR-SSF-2026-09-23 stage A red controls', started=time.strftime('%Y-%m-%d %H:%M:%S'))
    R = lambda sh: os.path.join(WT, 'Resources', 'meshes', sh + '.balloonmesh')
    # R2: legacy raw max of treble and donut must fail C5 (generator band)
    s0 = math.log(gen.RHO_A)
    pseudo = dict(params=dict(gen.DEFAULTS), kappa=-math.log(0.72) / s0, s_m=s0, rho_A=gen.RHO_A, sigma_b=gen.SIGMA_B,
                  neck=dict(uJ=float('nan'), a1=float('nan')))
    out['R2'] = {}
    for sh in ('treble', 'donut'):
        r = cert.certify(R(sh), 'generator', pseudo, R(sh))
        out['R2'][sh] = dict(C5passed=r['checks']['C5']['passed'], holeRatio_M=[h['holeRatio_M'] for h in r['checks']['C5']['holes']],
                             targetBandOK=r['checks']['C5'].get('targetBandOK'), failed=r['failed'])
    # R3: push one hole-ring vertex of the generated treble max outside the outer ring -> C3
    with open(os.path.join(GA, 'treble.balloonmesh')) as f:
        base = json.load(f)
    a = json.loads(json.dumps(base))
    M = np.array([[p['x'], p['y']] for p in a['keyframes']['max']])
    h = a['loops'][1]['start']
    c = M[:96].mean(0)
    M[h] = c + 3.0 * (M[h] - c)
    a['keyframes']['max'] = [dict(x=float(x), y=float(y)) for x, y in M]
    r = cert.certify(a, 'manual', None, R('treble'))
    out['R3'] = dict(C3passed=r['checks']['C3']['passed'], contactsNM=r['checks']['C3']['contactsNM']['count'],
                     firstContacts=r['checks']['C3']['contactsNM']['first'][:3], failed=r['failed'])
    # R4: move one outer boundary vertex of the generated round max across the opposite edge of an incident triangle -> C1
    with open(os.path.join(GA, 'round.balloonmesh')) as f:
        a = json.load(f)
    A = cert.Asset(a)
    XM = A.mat(A.M)
    v = 30
    tris = [t for t in A.T if v in t]
    t = tris[0]
    o = [i for i in t if i != v]
    p, q = XM[o[0]], XM[o[1]]
    foot = p + np.dot(XM[v] - p, q - p) / np.dot(q - p, q - p) * (q - p)
    Mn = A.M.copy()
    Mn[v] = foot + 0.5 * (foot - XM[v])
    a['keyframes']['max'] = [dict(x=float(x), y=float(y)) for x, y in Mn]
    r = cert.certify(a, 'manual', None, R('round'))
    out['R4'] = dict(vertex=v, triangle=[int(i) for i in t], C1passed=r['checks']['C1']['passed'],
                     nonPositiveNM=r['checks']['C1']['NM']['nonPositive'], minTri_mm2=r['checks']['C1']['NM']['minTri_mm2'], failed=r['failed'])
    # R5: U-arm beside the neck must trigger C7 slab contamination
    d = json.load(open(os.path.join(RES, 'stageA-default.json')))
    ua = d['inputs'].get('syn-uarm', {})
    out['R5'] = dict(C7=ua.get('certificate', {}).get('checks', {}).get('C7'), generation=ua.get('result'))
    # R6: without the sink the hole ratio equals rho_A; with rho_H = 1 (sink density -1, kappa = 0) it equals 1
    out['R6'] = {}
    for nm in ('treble', 'donut', 'syn-ellhole5', 'syn-chole', 'new-glasses'):
        path = R(nm) if nm in SEVEN else os.path.join(BASE, 'inputs', 'compiled', nm + '.balloonmesh')
        e = {}
        for lab, p in (('noSink', dict(sink=False)), ('rhoH1', dict(rho_H=1.0))):
            a_, sc, ctx, r = run_one(path, p)
            e[lab] = dict(holeRatio_M=sc['holeRatioMax'], netRatio_M=sc['netRatioMax'], rho_A=gen.RHO_A, C5=r['checks']['C5'].get('passed'),
                          C7holeLawDev=r['checks']['C7']['holeLawDev'], failed=r['failed'])
        out['R6'][nm] = e
    # R8 (review C-1): generator endpoint faults must be caught by C8. Faults go in through the public params or the
    # module constant the generator reads at call time; the sidecar therefore declares the faulty value itself.
    out['R8'] = {}
    faults = [('sigma_n_eq_sigma_b', dict(sigma_n=gen.SIGMA_B), None), ('sigma_n_0.6', dict(sigma_n=0.6), None),
              ('rho_A_1.3', None, ('RHO_A', 1.3)), ('lateral_blend_reversed', None, ('band_flip', None))]
    for sh in ('treble', 'donut', 'bunny', 'notes'):
        e = {}
        for lab, p, patch in faults:
            saved_rho, saved_t = gen.RHO_A, gen.NeckFrameMap.t
            try:
                if patch and patch[0] == 'RHO_A':
                    gen.RHO_A = patch[1]
                if patch and patch[0] == 'band_flip':
                    gen.NeckFrameMap.t = lambda self, u: 1.0 - gen.S((u - (self.uJ - self.Lb)) / self.Lb)
                a_, sc, ctx, r = run_one(R(sh), p)
            finally:
                gen.RHO_A, gen.NeckFrameMap.t = saved_rho, saved_t
            if a_ is None:
                e[lab] = r
                continue
            c8 = r['checks']['C8']
            e[lab] = dict(failed=r['failed'], C2allPositive=r['checks']['C2']['allPositive'],
                          C1toC7passed=all(r['checks'][k]['passed'] for k in ('C1', 'C3', 'C4', 'C5', 'C6', 'C7')),
                          C8=dict((k, c8.get(k)) for k in ('declaredMatchesDesign', 'netRatio_M', 'netRatioRelDev', 'nozzleSimilarityDev',
                                                           'bodySimilarityDev')),
                          deflatedKnotRestRatio=r['report']['deflatedKnotRestRatio'])
        out['R8'][sh] = e
    # R9 (review C-2, I1): max = c + 1.3 diag(-0.7, -1.3) (N - c) on round. Both key frames are orientation-preserving
    # linear images of normal, so every triangle is positive at N and at M; the chord passes through det = 0 in between.
    a = json.load(open(os.path.join(GA, 'round.balloonmesh')))
    A = cert.Asset(a)
    c = A.N.mean(0)
    Mn = c + (A.N - c) @ (1.3 * np.diag([-0.7, -1.3])).T
    a['keyframes']['max'] = [dict(x=float(x), y=float(y)) for x, y in Mn]
    r = cert.certify(a, 'manual', None, R('round'))
    out['R9'] = dict(construction='round max = c + 1.3 diag(-0.7,-1.3)(N-c), c = boundary mean', failed=r['failed'],
                     C1NM=dict((k, r['checks']['C1']['NM'][k]) for k in ('minTri_mm2', 'fill', 'nonPositive')),
                     C5=r['checks']['C5']['passed'], C4=r['checks']['C4']['passed'], endpointView=endpoint_view(a))
    # R10 (review C-2, C4 without the replica): treble max = c + 1.01 R(theta)(N - c) about the generator's area centroid,
    # theta chosen so that the net area dips by 5e-4 of its normal value right after t=0 (below the AreaTableBuilder
    # chamber tolerance 2e-3); only the exact quadratic of C4 can see it.
    a = json.load(open(os.path.join(GA, 'treble.balloonmesh')))
    sc = json.load(open(os.path.join(GA, 'treble.ssf.json')))
    A = cert.Asset(a)
    c = np.array(sc['knot']['c'])
    sp, target = 1.01, 5e-4

    def dip(th):
        x, y = sp * math.cos(th), sp * math.sin(th)
        return (1 - x) ** 2 / ((1 - x) ** 2 + y * y)
    lo, hi = math.acos(1 / sp), math.pi / 2
    for _ in range(200):
        mid = 0.5 * (lo + hi)
        lo, hi = (mid, hi) if dip(mid) < target else (lo, mid)
    th = lo
    Rm = np.array([[math.cos(th), -math.sin(th)], [math.sin(th), math.cos(th)]])
    Mn = c + sp * (A.N - c) @ Rm.T
    a['keyframes']['max'] = [dict(x=float(x), y=float(y)) for x, y in Mn]
    r = cert.certify(a, 'manual', None, R('treble'))
    out['R10'] = dict(construction='treble max = c + 1.01 R(theta)(N-c)', theta_deg=math.degrees(th), designedDip=dip(th), failed=r['failed'],
                      C4=dict(chordNM=r['checks']['C4']['chords']['NM'], areaTableError=r['checks']['C4']['areaTableError'],
                              areaTableWorstRelDrop=max(r['checks']['C4']['areaTableWorstRelDrop'].values()),
                              replicaTolerance=2e-3),
                      endpointView=endpoint_view(a))
    out['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    save('stageA-red.json', out)
    print(json.dumps(jsonable(out), indent=1)[:4000])


if __name__ == '__main__':
    which = sys.argv[1] if len(sys.argv) > 1 else 'all'
    if which in ('default', 'all'):
        part_default()
    if which in ('determinism', 'all'):
        part_determinism()
    if which in ('red', 'all'):
        part_red()
    if which in ('sweep', 'all'):
        part_sweep()
