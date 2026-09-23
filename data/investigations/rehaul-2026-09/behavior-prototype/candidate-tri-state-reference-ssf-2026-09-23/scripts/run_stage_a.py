"""Stage A (design doc 10.1): static generation and certification. Second round (task TSR-SSF-R2-2026-09-23): the
generator and certifier now implement decisions 3 to 7 of design section 0 (Neumann hole flow, per-hole rho_H_eff,
deflated neck body at lambda_std^(-1/2), C6 manual relaxation, new gates C9 and C10); the red controls R11 to R15 are new.
Second-round review fixes: R16 to R20 (hole placement, neck axial scale, BEM data faults, tube switch on a single hole of
share 0.6, anisotropic deflated stretch against C9).

Writes (incrementally, one JSON per part):
  results/stageA-default.json      default constants, every input: generation, C1-C8, reports, sym(D Phi), author table
  results/stageA-determinism.json  two independent CLI runs byte-compared, RK4 120/240/480 endpoint differences,
                                   RK4 order sweep on treble (2..32 steps against 480)
  results/stageA-sweep.json        constant sweep (separable per chord, full factorial for treble, donut, rabbit-cookie)
  results/stageA-red.json          red controls R2-R6, R8-R20 (R1 in stageA-annulus.json, R7 in stageC.json)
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
ROUND1_NONECK = os.path.join(BASE, 'inputs', 'compiled-round1-noneck', 'new-cloud-nodecal.balloonmesh')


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
             rhoHEff=[h.get('targetRhoHEff') for h in ck['C5']['holes']], holeShare=[h['holeShare_N'] for h in ck['C5']['holes']],
             C1_minChordAreaRatio_DN_NM=[ck['C1']['DN']['minChordAreaRatio'], ck['C1']['NM']['minChordAreaRatio']],
             C2_lambdaMin_DN_NM=[ck['C2']['DN']['lambdaMin'], ck['C2']['NM']['lambdaMin']],
             C3_contacts_DN_NM=[ck['C3']['contactsDN']['count'], ck['C3']['contactsNM']['count']],
             C3_minNonAdjGap_mm=ck['C3']['minNonAdjacentGap_mm'], C3_minRingSep5Gap_mm=ck['C3']['minRingSep5Gap_mm'],
             C4_netRatio_D_M=ck['C4']['netRatio_D_M'], C4_areaTableError=ck['C4']['areaTableError'],
             C5_holes=[dict(ratioM=h['holeRatio_M'], target=h.get('targetRhoHEff'), areaMinor=h['areaMomentMinorRatio'],
                            areaAspect_N_M=h['areaMomentAspect_N_M'], vertexPcaMinor=h['pcaMinorRatio'], gap5=h['ringGap5Ratio'],
                            shape=h['shapeVsSimilarN']) for h in ck['C5']['holes']],
             C6_knotSimDev=ck['C6']['knotBlockSimilarityDev'], C6_orderOK=ck['C6']['orderOK'], C6_axisOK=ck['C6']['axisOK'],
             C7=dict((k, ck['C7'].get(k)) for k in ('junctionFound', 'slabContamination', 'slabContaminationAtWalkJunction', 'neckFlanked',
                                                    'bandLateralPoints', 'uJ_mm', 'uJ_walk_mm', 'a1_mm', 'holeLawDev')),
             C8=dict((k, ck['C8'].get(k)) for k in ('passed', 'netRatioRelDev', 'knotBlockSimilarityDev', 'nozzleRegionSimilarityDev',
                                                    'neckBodySimilarityDev', 'neckBodyVertices', 'neckBodyVacuous', 'bodySimilarityDev', 'bodyVertices',
                                                    'declaredMatchesDesign')),
             C9=dict((k, ck['C9'].get(k)) for k in ('passed', 'netExcess', 'bodyResidualRel', 'bodyResidualMax_mm_deflated', 'neckOverBody_D',
                                                    'neckOverBody_N', 'neckLength_mm_D', 'bodyLength_mm_D')),
             C10=ck['C10'],
             outerLoopAreaRatio=r['report']['outerLoopAreaRatio'], deflatedKnotRestRatio=r['report']['deflatedKnotRestRatio'],
             deflMinTriRatio=r['report']['deflatedTriAreaRatio'])
    return s


def part_default():
    out = dict(task='TSR-SSF-R2-2026-09-23 stage A default', started=time.strftime('%Y-%m-%d %H:%M:%S'), params=gen.DEFAULTS,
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
            entry['sidecar'] = dict((k, sc[k]) for k in ('kappa', 's_m0', 's_m', 'netRatioMax', 'holeRatioMax', 'holeShare', 'rhoTube', 'rhoHEff',
                                                         'lambdaCheck', 'neck', 'knot'))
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
    out = dict(task='TSR-SSF-R2-2026-09-23 stage A determinism', started=time.strftime('%Y-%m-%d %H:%M:%S'), cli={}, rk4={})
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
    part_bem_sub(out)


def part_bem_sub(out=None):
    """BEM sub-panel convergence of the max endpoint on the hole inputs (sub = 1 is the default; reference sub = 4).
    Called at the end of part_determinism; `determinism-bemsub` resumes it on the saved JSON (inputs already present
    are kept), used once in round 2 after the first determinism run stopped during this loop."""
    if out is None:
        out = json.load(open(os.path.join(RES, 'stageA-determinism.json')))
        out['bemSubResumed'] = time.strftime('%Y-%m-%d %H:%M:%S')
    out.setdefault('bemSub', {})
    for name, path, kind in inputs():
        if name in out['bemSub']:
            continue
        if kind == 'necksweep' or not gen.NormalInput(path).holes:
            continue
        Ms = {sb: gen.generate(path, dict(bem_sub=sb))[2]['M'] for sb in (1, 2, 4)}
        out['bemSub'][name] = {sb: float(np.max(np.linalg.norm(Ms[sb] - Ms[4], axis=1)) * 1e3) for sb in (1, 2)}
        print('bem sub', name, out['bemSub'][name], flush=True)
        save('stageA-determinism.json', out)
    out['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    save('stageA-determinism.json', out)


DEFL_GRID = ([dict(beta_J=b, Lb_factor=l) for b in (1.15, 1.3, 1.5) for l in (1.0, 1.5, 2.0)]
             + [dict(sigma_neck=v) for v in (0.35, 0.65)] + [dict(Lk_factor=v) for v in (0.5, 2.0)])
# the max endpoint no longer uses the full rho_H x steps x chi product (27 BEM integrations per hole input); chi only acts
# on the knot window and the step count only on time accuracy, so each axis is swept through the default point
MAX_GRID = ([dict(rho_H=r) for r in (0.6, 0.72, 0.85)] + [dict(rk4_steps=st) for st in (120, 480)]
            + [dict(chi_factor=c) for c in (1.0, 2.0)])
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
                areaMinor=[round(h['areaMomentMinorRatio'], 3) for h in ck['C5']['holes']],
                gap5=[round(h['ringGap5Ratio'], 3) for h in ck['C5']['holes']],
                slab=ck['C7'].get('slabContamination'), flanked=ck['C7'].get('neckFlanked'), knotDev=ck['C6']['knotBlockSimilarityDev'],
                c9=[round(ck['C9']['netExcess'], 4), round(ck['C9'].get('bodyResidualRel', float('nan')), 4)],
                neckOverBodyD=round(ck['C9'].get('neckOverBody_D', float('nan')), 4), outerM=round(ck['C10']['outerLoopAreaRatio_M'], 4),
                deflMin=round(r['report']['deflatedTriAreaRatio']['min'], 5))


def pkey(p):
    return '_'.join(f'{k}={v}' for k, v in sorted(p.items()))


def part_sweep():
    out = dict(task='TSR-SSF-R2-2026-09-23 stage A sweep', started=time.strftime('%Y-%m-%d %H:%M:%S'), deflGrid=DEFL_GRID, maxGrid=MAX_GRID,
               inputs={})
    for name, path, kind in inputs():
        cache = {}
        e = dict(kind=kind, defl={}, max={})
        for p in DEFL_GRID:
            e['defl'][pkey(p)] = compact(run_one(path, p, reference=False, cache=cache)[3])
        if kind != 'necksweep':
            for p in MAX_GRID:
                e['max'][pkey(p)] = compact(run_one(path, p, reference=False, cache=cache)[3])
        if name in FULL:
            e['full'] = {}
            for pd, pm in itertools.product(DEFL_GRID, MAX_GRID):
                p = dict(pd)
                p.update(pm)
                key = pkey(pd) + '|' + pkey(pm)
                c = compact(run_one(path, p, reference=False, cache=cache)[3])
                e['full'][key] = dict(pass_=c['pass_'], failed=c.get('failed', c.get('generationFailure')))
        d_ok = [k for k, v in e['defl'].items() if v['pass_']]
        m_ok = [k for k, v in e['max'].items() if v['pass_']]
        e['deflPassCount'] = f'{len(d_ok)}/{len(DEFL_GRID)}'
        e['maxPassCount'] = f'{len(m_ok)}/{len(e["max"])}' if e['max'] else None
        if 'full' in e:
            e['fullPassCount'] = f"{sum(v['pass_'] for v in e['full'].values())}/{len(e['full'])}"
            sep = {k for k, v in e['full'].items() if v['pass_']}
            prod = {f'{a}|{b}' for a in d_ok for b in m_ok}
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
    out = dict(task='TSR-SSF-R2-2026-09-23 stage A red controls', started=time.strftime('%Y-%m-%d %H:%M:%S'))
    R = lambda sh: os.path.join(WT, 'Resources', 'meshes', sh + '.balloonmesh')
    # R2: legacy raw max of treble and donut must fail C5 (generator band)
    s0 = math.log(gen.RHO_A)
    pseudo = dict(params=dict(gen.DEFAULTS), kappa=[-math.log(0.72) / s0], s_m=s0, rho_A=gen.RHO_A, sigma_b=gen.SIGMA_B,
                  sigma_neck=gen.SIGMA_NECK, neck=dict(uJ=float('nan'), a1=float('nan')))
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
    # R5: U-arm beside the neck. Round 2: the generator's flank rule refuses it ('neck_flanked'); with the flank rule
    # switched off (red-control parameter only) the certifier's C7 must still see the flanked neck.
    uarm = os.path.join(BASE, 'inputs', 'compiled', 'syn-uarm.balloonmesh')
    d = json.load(open(os.path.join(RES, 'stageA-default.json')))
    ua = d['inputs'].get('syn-uarm', {})
    a_, sc, ctx, r = run_one(uarm, dict(flank_rule=False))
    out['R5'] = dict(defaultGeneration=ua.get('result'), withoutFlankRule=dict(failed=r['failed'], C7=r['checks']['C7']))
    # R6: without the hole field the hole ratio equals rho_A; with rho_H = 1 (kappa = 0) the Neumann hole keeps its area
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
              ('rho_A_1.3', None, ('RHO_A', 1.3)), ('lateral_blend_reversed', None, ('band_flip', None)),
              ('sigma_neck_eq_sigma_n', dict(sigma_neck=0.98), None), ('round1_frame', dict(gen.ROUND1_FRAME), None)]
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
                          C8=dict((k, c8.get(k)) for k in ('declaredMatchesDesign', 'netRatio_M', 'netRatioRelDev', 'knotBlockSimilarityDev',
                                                           'neckBodySimilarityDev', 'bodySimilarityDev')),
                          C9=dict((k, r['checks']['C9'].get(k)) for k in ('passed', 'netExcess', 'bodyResidualRel')),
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
    # R11 (round 2): the round-1 uniform sink must be worse than the Neumann flow on the elongation measures
    out['R11'] = {}
    for nm in ('treble', 'syn-ellhole25', 'syn-ellhole5', 'syn-chole', 'donut'):
        path = R(nm) if nm in SEVEN else os.path.join(BASE, 'inputs', 'compiled', nm + '.balloonmesh')
        e = {}
        for lab, p in (('neumann', None), ('uniform', dict(hole_flow='uniform'))):
            a_, sc, ctx, r = run_one(path, p)
            h = r['checks']['C5']['holes'][0]
            e[lab] = dict(areaAspect_N_M=h['areaMomentAspect_N_M'], areaMinorRatio=h['areaMomentMinorRatio'], gap5Ratio=h['ringGap5Ratio'],
                          curveMaxRel=h['shapeVsSimilarN']['curveMax'], curveMax_mm=h['shapeVsSimilarN']['curveMax_mm'],
                          curveRmsRel=h['shapeVsSimilarN']['curveRms'], failed=r['failed'])
        e['uniformWorse'] = bool(e['uniform']['areaAspect_N_M'][1] / e['uniform']['areaAspect_N_M'][0]
                                 > e['neumann']['areaAspect_N_M'][1] / e['neumann']['areaAspect_N_M'][0]
                                 and e['uniform']['curveMaxRel'] > e['neumann']['curveMaxRel'])
        out['R11'][nm] = e
    # R12 (round 2): without rho_tube the thin ring's max outer loop must shrink (C10)
    thin = os.path.join(BASE, 'inputs', 'compiled', 'syn-thinring.balloonmesh')
    out['R12'] = {}
    for lab, p in (('default', None), ('noTube', dict(tube=False))):
        a_, sc, ctx, r = run_one(thin, p)
        out['R12'][lab] = dict(failed=r['failed'], C10=r['checks']['C10'], rhoHEff=sc['rhoHEff'], holeRatio=sc['holeRatioMax'])
    # R13 (round 2): the round-1 neck frame (sigma_n on the neck set, L_b = 3 x root width) on the round-1 no-neck compile of
    # new-cloud-nodecal must fail the new deflated recognisability gate C9; also reported: the same frame on the round-2
    # compile and on round and notes, and the round-2 frame on the round-1 compile
    out['R13'] = {}
    for lab, path, p in (('round1Compile_round1Frame', ROUND1_NONECK, dict(gen.ROUND1_FRAME)),
                         ('round1Compile_round2Frame', ROUND1_NONECK, None),
                         ('round2Compile_round1Frame', os.path.join(BASE, 'inputs', 'compiled', 'new-cloud-nodecal.balloonmesh'), dict(gen.ROUND1_FRAME)),
                         ('round_round1Frame', R('round'), dict(gen.ROUND1_FRAME)), ('notes_round1Frame', R('notes'), dict(gen.ROUND1_FRAME))):
        a_, sc, ctx, r = run_one(path, p)
        if a_ is None:
            out['R13'][lab] = r
            continue
        out['R13'][lab] = dict(failed=r['failed'], C9=dict((k, r['checks']['C9'].get(k)) for k in
                                                         ('passed', 'netExcess', 'bodyResidualRel', 'bodyResidualMax_mm_deflated', 'neckOverBody_D')))
    # R14 (round 2): the literal Neumann flow with tangential slip of the hole vertices (hole_slip='flow') bunches the fixed
    # hole vertices; recorded to show why the generator moves hole vertices with the similarity only
    out['R14'] = {}
    for nm in ('treble', 'donut', 'syn-ellhole5', 'syn-chole'):
        path = R(nm) if nm in SEVEN else os.path.join(BASE, 'inputs', 'compiled', nm + '.balloonmesh')
        a_, sc, ctx, r = run_one(path, dict(hole_slip='flow'))
        h = r['checks']['C5']['holes'][0]
        out['R14'][nm] = dict(failed=r['failed'], C1NM=r['checks']['C1']['NM']['minTri_mm2'], C3NM=r['checks']['C3']['contactsNM']['count'],
                              gap5Ratio=h['ringGap5Ratio'], vertexSlipRms=h['shapeVsSimilarN']['vertexRms'],
                              curveMax_mm=h['shapeVsSimilarN']['curveMax_mm'], holeRatio=h['holeRatio_M'])
    # R15 (round 2): knot ramp between the root pair and the knot points (first round-2 attempt) folds the lip flare
    out['R15'] = {}
    for nm in ('syn-disc', 'syn-ellhole5', 'syn-offcentre', 'round', 'treble'):
        path = R(nm) if nm in SEVEN else os.path.join(BASE, 'inputs', 'compiled', nm + '.balloonmesh')
        e = {}
        for lab, p in (('belowRoot', None), ('rootToKnot', dict(knot_ramp='root_to_knot'))):
            a_, sc, ctx, r = run_one(path, p)
            e[lab] = dict(failed=r['failed'], C1DN=r['checks']['C1']['DN']['minTri_mm2'], C2DN=r['checks']['C2']['DN']['lambdaMin'],
                          triangle=[int(v) for v in cert.Asset(a_).T[r['checks']['C1']['DN']['triangle']]])
        out['R15'][nm] = e
    red_review2(out, R)
    out['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    save('stageA-red.json', out)
    print(json.dumps(jsonable(out), indent=1)[:6000])


def c_path(nm):
    return os.path.join(WT, 'Resources', 'meshes', nm + '.balloonmesh') if nm in SEVEN else \
        (os.path.join(BASE, 'inputs', 'compiled', 'necksweep', nm.split('-', 1)[1], 'rabbit-cookie.balloonmesh') if nm.startswith('necksweep-')
         else os.path.join(BASE, 'inputs', 'compiled', nm + '.balloonmesh'))


HOLE_INPUTS = ['treble', 'donut', 'new-glasses', 'syn-chole', 'syn-ellhole25', 'syn-ellhole5', 'syn-offcentre', 'syn-thinring']


def ring_share_input(src, share, dst):
    """R19 input: syn-thinring (no interior points, 144 boundary triangles) with its hole ring scaled about its own
    centroid so that the hole share of the outer loop is `share`; every other field is the normal compile's."""
    d = json.load(open(src))
    P = np.array([[q['x'], q['y']] for q in d['keyframes']['standard']])
    L = [L_ for L_ in d['loops'] if L_['kind'] == 'hole'][0]
    o = [L_ for L_ in d['loops'] if L_['kind'] == 'outer'][0]
    H = P[L['start']:L['start'] + L['count']]
    f0 = abs(cert.shoelace(H)) / abs(cert.shoelace(P[o['start']:o['start'] + o['count']]))
    k = math.sqrt(share / f0)
    cj = cert.poly_centroid(H)
    P[L['start']:L['start'] + L['count']] = cj + k * (H - cj)
    assert not d['interior']['meanValueWeights']
    d['keyframes']['standard'] = [dict(x=float(x), y=float(y)) for x, y in P]
    with open(dst, 'w') as f:
        json.dump(d, f, separators=(',', ':'))
    return dict(shareBefore=f0, scale=k)


def red_review2(out, R):
    """Second-round review red controls (faults injected by patching the scripts' modules at call time, as R8 does;
    the generator has no switch for them)."""
    import hole_bem
    from neumann_tests import HoleSystemF6, hole_system_f8
    base_M = {}
    for nm in HOLE_INPUTS:
        base_M[nm] = run_one(c_path(nm))[2]['M']
    # R16 (review N1): v_sim without the translation term 0.5 (c_j - c): holes shrink about a fixed centroid
    out['R16'] = {}
    saved = hole_bem.HoleSystem.v_sim
    try:
        hole_bem.HoleSystem.v_sim = lambda self, j, X: -0.5 * self.kappa[j] * (X - self.cj[j])
        for nm in HOLE_INPUTS:
            a_, sc, ctx, r = run_one(c_path(nm))
            A = cert.Asset(a_)
            no = [L_ for L_ in A.loops if L_['kind'] == 'outer'][0]['count']
            out['R16'][nm] = dict(failed=r['failed'], C2allPositive=r['checks']['C2']['allPositive'],
                                  placement=[h['placement'] for h in r['checks']['C5']['holes']],
                                  C5placementOK=r['checks']['C5']['placementOK'], C5bandOK=r['checks']['C5']['targetBandOK'],
                                  outerRingMaxDiffVsDefault_mm=float(np.max(np.linalg.norm(ctx['M'][:no] - base_M[nm][:no], axis=1)) * 1e3),
                                  holeCentroidShiftVsDefault_mm=[float(np.linalg.norm(cert.poly_centroid(ctx['M'][L_['start']:L_['start'] + L_['count']])
                                                                                      - cert.poly_centroid(base_M[nm][L_['start']:L_['start'] + L_['count']])) * 1e3)
                                                                 for L_ in A.loops if L_['kind'] == 'hole'])
    finally:
        hole_bem.HoleSystem.v_sim = saved
    # R17 (review N2): neck axial scale kept at the knot ratio (h' uses sigma_n instead of sigma_z(u)), width at sigma_neck
    out['R17'] = {}
    saved = gen.NeckFrameMap.hprime
    try:
        gen.NeckFrameMap.hprime = lambda self, u: self.sb + (self.sn - self.sb) * self.t(u)
        for nm in ('notes', 'rabbit-cookie', 'round', 'treble', 'new-flower6', 'necksweep-L14.00'):
            a_, sc, ctx, r = run_one(c_path(nm))
            c8 = r['checks']['C8']
            pre = all(r['checks'][k]['passed'] for k in ('C1', 'C3', 'C4', 'C5', 'C6', 'C7', 'C9', 'C10')) and \
                c8['declaredMatchesDesign'] and c8['netRatioRelDev'] < cert.C8_TOL and c8['knotBlockSimilarityDev'] < cert.C8_TOL \
                and c8['neckBodySimilarityDev'] < cert.C8_TOL and c8['bodySimilarityDev'] < cert.C8_TOL
            out['R17'][nm] = dict(failed=r['failed'], C2allPositive=r['checks']['C2']['allPositive'], passedWithoutDesignMap=bool(pre),
                                  C8=dict((k, c8.get(k)) for k in ('designMapDev', 'designMapDevNeckRegion', 'designMapNeckRegionVertices',
                                                                   'neckBodyVertices', 'neckBodyVacuous', 'neckBodySimilarityDev', 'knotBlockSimilarityDev')),
                                  neckOverBody_D=r['checks']['C9'].get('neckOverBody_D'))
    finally:
        gen.NeckFrameMap.hprime = saved
    # R18 (review N3): BEM data faults at generator level (F6: data about c; F8: midpoint collocation). The certifier only
    # sees the key frames and is not expected to catch them; neumann_tests.py edge does (results/stageA-neumann-edge.json).
    out['R18'] = {}
    saved = gen.HoleSystem
    for lab, mk in (('F6_dataAboutC', HoleSystemF6), ('F8_collocation', lambda holes, kappa, c, sub=1: hole_system_f8(holes, kappa, c, sub))):
        e = {}
        try:
            gen.HoleSystem = mk
            for nm in HOLE_INPUTS:
                a_, sc, ctx, r = run_one(c_path(nm))
                no = [L_ for L_ in cert.Asset(a_).loops if L_['kind'] == 'outer'][0]['count']
                e[nm] = dict(failed=r['failed'], C2allPositive=r['checks']['C2']['allPositive'],
                             outerRingMaxDiffVsDefault_mm=float(np.max(np.linalg.norm(ctx['M'][:no] - base_M[nm][:no], axis=1)) * 1e3))
        finally:
            gen.HoleSystem = saved
        out['R18'][lab] = e
    # R19 (review N5): a single hole of share 0.6 (0.497 < f < 0.7213): rho_tube = 0.800; with tube=False the outer loop
    # still grows (C10 passes), so only a C5 target computed from the design catches it
    tmpd = tempfile.mkdtemp(prefix='ssf-r19-')
    dst = os.path.join(tmpd, 'syn-ring06.balloonmesh')
    info = ring_share_input(c_path('syn-thinring'), 0.6, dst)
    out['R19'] = dict(construction='syn-thinring normal with the hole ring scaled about its centroid to share 0.6', **info)
    for lab, p in (('default', None), ('noTube', dict(tube=False))):
        a_, sc, ctx, r = run_one(dst, p)
        h = r['checks']['C5']['holes'][0]
        out['R19'][lab] = dict(failed=r['failed'], C2allPositive=r['checks']['C2']['allPositive'], C10=r['checks']['C10'],
                               holeShare=h['holeShare_N'], rhoTube=h['rhoTube'], target=h['targetRhoHEff'], holeRatio=h['holeRatio_M'],
                               C5bandOK=r['checks']['C5']['targetBandOK'],
                               bandUnderRound2SidecarRule=bool(abs(h['holeRatio_M'] - (max(sc['params']['rho_H'], h['rhoTube']) if sc['params'].get('tube', True)
                                                                                         else sc['params']['rho_H'])) <= 0.005))
    # R20 (review E1): deflated key frame stretched by (k, 1/k) about its centroid (area kept) against C9 and C8
    out['R20'] = {}
    for nm in ('round', 'treble', 'heart'):
        a0 = json.load(open(os.path.join(GA, nm + '.balloonmesh')))
        sc0 = json.load(open(os.path.join(GA, nm + '.ssf.json')))
        e = {}
        for k in (1.0, 1.35, 1.6, 2.0):
            a_ = json.loads(json.dumps(a0))
            Dk = np.array([[q['x'], q['y']] for q in a_['keyframes']['deflated']])
            cD = Dk.mean(0)
            Dk = cD + (Dk - cD) * np.array([k, 1.0 / k])
            a_['keyframes']['deflated'] = [dict(x=float(x), y=float(y)) for x, y in Dk]
            r = cert.certify(a_, 'generator', sc0, c_path(nm))
            e[str(k)] = dict(failed=r['failed'], C9=dict((q, r['checks']['C9'].get(q)) for q in ('passed', 'netExcess', 'bodyResidualRel')))
        out['R20'][nm] = e


if __name__ == '__main__':
    which = sys.argv[1] if len(sys.argv) > 1 else 'all'
    if which in ('default', 'all'):
        part_default()
    if which in ('determinism', 'all'):
        part_determinism()
    if which == 'determinism-bemsub':
        part_bem_sub()
    if which in ('red', 'all'):
        part_red()
    if which in ('sweep', 'all'):
        part_sweep()
