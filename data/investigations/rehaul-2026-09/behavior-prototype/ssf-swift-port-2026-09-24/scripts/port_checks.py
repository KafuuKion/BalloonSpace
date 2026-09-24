"""Equivalence, product-rule and timing checks of the Swift SSF port against the Python reference.

  python3 port_checks.py jobs <tmp>            write the Swift job and case lists into <tmp>
  python3 port_checks.py stagea <tmp>          compare Swift stage A (compat) with the Python dump, product mode against
                                               compat, timings; writes ../results/equivalence-stageA.json,
                                               ../results/product-rules.json, ../results/timing.json
  python3 port_checks.py cases <tmp>           compare the Swift certificates of the recorded Python red-control and
                                               stage C cases, and the Swift regeneration of every recorded Python
                                               generation (faults included); writes ../results/equivalence-red.json
  python3 port_checks.py flow <tmp>            Swift edge / multi-hole / R1 against the Python results;
                                               writes ../results/equivalence-flow.json
<tmp> layout: py/stagea (python_reference_dump.py stagea), py/cases (python_reference_dump.py cases), sw/<run>
(ssf batch / certcases outputs). Only the summaries are written into the evidence directory.
"""
import filecmp
import json
import math
import os
import re
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
CAND = os.path.abspath(os.path.join(BASE, '..', 'candidate-tri-state-reference-ssf-2026-09-23'))
WT = os.path.abspath(os.path.join(BASE, '..', '..', '..', '..', '..'))
RES = os.path.join(BASE, 'results')
sys.path.insert(0, HERE)
import jsondiff  # noqa: E402

SEVEN = ['round', 'treble', 'notes', 'bunny', 'donut', 'heart', 'rabbit-cookie']
TWOWINDOW = ['syn-twowindow', 'syn-twowindow-b']


def load(p):
    with open(p) as f:
        return json.load(f)


def save(name, obj):
    os.makedirs(RES, exist_ok=True)
    with open(os.path.join(RES, name), 'w') as f:
        json.dump(obj, f, indent=1, default=float)


def stagea_inputs():
    """run_stage_a.inputs() of the candidate, re-listed here (same order)"""
    import glob
    items = [(sh, os.path.join(WT, 'Resources', 'meshes', sh + '.balloonmesh'), 'asset') for sh in SEVEN]
    for p in sorted(glob.glob(os.path.join(CAND, 'inputs', 'compiled', '*.balloonmesh'))):
        n = os.path.basename(p)[:-len('.balloonmesh')]
        items.append((n, p, 'synthetic' if n.startswith('syn-') else 'newsvg'))
    for p in sorted(glob.glob(os.path.join(CAND, 'inputs', 'compiled', 'necksweep', 'L*', 'rabbit-cookie.balloonmesh'))):
        items.append(('necksweep-' + os.path.basename(os.path.dirname(p)), p, 'necksweep'))
    return items


def twowindow_inputs():
    return [(n, os.path.join(BASE, 'inputs', 'compiled', n + '.balloonmesh'), 'synthetic-rule1') for n in TWOWINDOW]


def jobs(tmp):
    os.makedirs(tmp, exist_ok=True)
    for mode in ('compat', 'product'):
        lst = []
        for name, path, kind in stagea_inputs() + twowindow_inputs():
            lst.append(dict(name=name, path=path, mode=mode,
                            certify=dict(mode='generator', reference=path, totalShare=(mode == 'product'))))
        with open(os.path.join(tmp, f'jobs-stagea-{mode}.json'), 'w') as f:
            json.dump(lst, f, indent=1)
    # each product rule alone, on every holed input (rule 1: total hole share, rule 2: kappa from the corrected s_m)
    holed = [(n, p) for n, p, k in stagea_inputs() + twowindow_inputs() if any(L['kind'] == 'hole' for L in load(p)['loops'])]
    for lab, prm, tot in (('rule1', dict(port_totalHoleShare=True), True), ('rule2', dict(port_kappaFromCorrectedSm=True), False)):
        lst = [dict(name=n, path=p, mode='compat', params=prm, certify=dict(mode='generator', reference=p, totalShare=tot)) for n, p in holed]
        with open(os.path.join(tmp, f'jobs-{lab}.json'), 'w') as f:
            json.dump(lst, f, indent=1)
    # the Swift certifier on the Python stage A assets (cross check)
    py = os.path.join(tmp, 'py', 'stagea')
    cases = [dict(id=n, asset=os.path.join(py, n + '.balloonmesh'), sidecar=os.path.join(py, n + '.ssf.json'), mode='generator', reference=p)
             for n, p, k in stagea_inputs() if os.path.exists(os.path.join(py, n + '.balloonmesh'))]
    with open(os.path.join(tmp, 'cases-stagea-pyassets.json'), 'w') as f:
        json.dump(cases, f, indent=1)
    man = os.path.join(tmp, 'py', 'cases', 'manifest.json')
    if os.path.exists(man):
        m = load(man)
        cc = []
        for c in m['certs']:
            e = dict(id=c['id'], asset=c['asset'], mode=c['mode'])
            for k in ('sidecar', 'reference', 'sigmaB'):
                if c.get(k) is not None:
                    e[k] = c[k]
            cc.append(e)
        with open(os.path.join(tmp, 'cases-red.json'), 'w') as f:
            json.dump(cc, f, indent=1)
        # the certification right after a generation (first occurrence: CPython may reuse id() of freed asset dicts)
        linked = {}
        for c in m['certs']:
            if c.get('generatedBy') and c['generatedBy'] not in linked:
                linked[c['generatedBy']] = c
        gj = []
        for g in m['gens']:
            e = dict(name=g['id'], path=g['path'], mode='compat', params=g['params'], faults=g['faults'])
            c = linked.get(g['id'])
            if c is not None:
                e['certify'] = dict(mode=c['mode'], reference=c.get('reference'), sigmaB=c.get('sigmaB'))
            gj.append(e)
        with open(os.path.join(tmp, 'jobs-red-regen.json'), 'w') as f:
            json.dump(gj, f, indent=1)
    print('jobs written to', tmp)


# ---------------------------------------------------------------- helpers
def kf(a, key):
    return np.array([[p['x'], p['y']] for p in a['keyframes'][key]], float)


def token_diff(pa, pb):
    """format and value differences of two compact JSON files token by token"""
    ta = re.split(r'([,:\[\]{}])', open(pa).read())
    tb = re.split(r'([,:\[\]{}])', open(pb).read())
    if len(ta) != len(tb):
        return dict(sameTokenCount=False)
    fmt = val = 0
    for x, y in zip(ta, tb):
        if x != y:
            try:
                if float(x) == float(y):
                    fmt += 1
                else:
                    val += 1
            except ValueError:
                fmt += 1
    return dict(sameTokenCount=True, formatDiffs=fmt, valueDiffs=val, tokens=len(ta))


def asset_diff(pa, pb):
    a, b = load(pa), load(pb)
    out = {}
    for key in ('deflated', 'max'):
        A, B = kf(a, key), kf(b, key)
        out[key + 'MaxAbs_m'] = float(np.max(np.abs(A - B)))
    out['areaTablesMaxAbs_m2'] = float(max(abs(x - y) for ta, tb in zip(a['areaTables'], b['areaTables']) for x, y in zip(ta['values'], tb['values'])))
    out['otherFieldsEqual'] = bool(all(a[k] == b[k] for k in b if k not in ('keyframes', 'areaTables')) and list(a) == list(b)
                                   and a['keyframes']['standard'] == b['keyframes']['standard'])
    out['bytesEqual'] = filecmp.cmp(pa, pb, shallow=False)
    out['tokens'] = token_diff(pa, pb)
    return out


SIDE_KEYS = ('kappa', 's_m0', 's_m', 'holeShare', 'rhoTube', 'rhoHEff', 'netRatioMax', 'holeRatioMax', 'knot', 'neck', 'rho_A', 'sigma_b', 'sigma_neck')


def sidecar_diff(ps, pp):
    s, p = load(ps), load(pp)
    return jsondiff.compare({k: s[k] for k in SIDE_KEYS if k in s}, {k: p[k] for k in SIDE_KEYS if k in p})


def cert_diff(ps, pp):
    s, p = load(ps), load(pp)
    d = jsondiff.compare(s, p)
    return dict(failedSwift=s['failed'], failedPython=p['failed'], sameVerdict=bool(s['failed'] == p['failed'] and s.get('passedAllWithC2') == p.get('passedAllWithC2')
                                                                                   and s['passedAll'] == p['passedAll']),
                passedAllWithC2=[s.get('passedAllWithC2'), p.get('passedAllWithC2')], leafMismatches=d['mismatches'][:10],
                leafMismatchCount=len(d['mismatches']), maxAbs=d['maxAbs'], maxRel=d['maxRel'], worstPath=d['worstPath'], onlyOneSide=d['only'][:10])


def by_name(summary):
    return {j['name']: j for j in load(summary)['jobs']}


# ---------------------------------------------------------------- stage A
def stagea(tmp):
    py = os.path.join(tmp, 'py', 'stagea')
    sc_ = os.path.join(tmp, 'sw', 'stagea-compat')
    sc2 = os.path.join(tmp, 'sw', 'stagea-compat-2')
    sp_ = os.path.join(tmp, 'sw', 'stagea-product')
    sx = os.path.join(tmp, 'sw', 'certify-pyassets')
    pys = {r['name']: r for r in load(os.path.join(py, 'summary.json'))['rows']}
    swc, swp = by_name(os.path.join(sc_, 'summary.json')), by_name(os.path.join(sp_, 'summary.json'))
    sxs = {r['id']: r for r in load(os.path.join(sx, 'summary.json'))}
    committed = load(os.path.join(CAND, 'results', 'stageA-default.json'))['inputs']
    eq = dict(inputs={})
    worst = dict(keyframeMaxAbs_m=0.0, areaTableMaxAbs_m2=0.0, sidecarMaxAbs=0.0, sidecarMaxRel=0.0, certMaxRel=0.0, certMaxRelPath=None)
    all_same = True
    for name, path, kind in stagea_inputs():
        e = dict(kind=kind)
        p, s = pys[name], swc[name]
        if 'generationFailure' in p or 'result' in s:
            e['python'] = p.get('generationFailure')
            e['swift'] = s.get('result', {}).get('generationFailure')
            e['sameFailure'] = e['python'] == e['swift']
            all_same &= e['sameFailure']
            eq['inputs'][name] = e
            continue
        e['asset'] = asset_diff(os.path.join(sc_, name + '.balloonmesh'), os.path.join(py, name + '.balloonmesh'))
        e['sidecar'] = sidecar_diff(os.path.join(sc_, name + '.ssf.json'), os.path.join(py, name + '.ssf.json'))
        e['certSwiftOnSwift'] = cert_diff(os.path.join(sc_, name + '.cert.json'), os.path.join(py, name + '.cert.json'))
        e['certSwiftOnPython'] = cert_diff(sxs[name]['certificate'], os.path.join(py, name + '.cert.json'))
        # the fresh Python run against the committed evidence (reproducibility of the reference itself)
        ga = os.path.join(CAND, 'generated-assets', name + '.balloonmesh')
        e['pythonFreshEqualsCommittedAsset'] = filecmp.cmp(os.path.join(py, name + '.balloonmesh'), ga, shallow=False) if os.path.exists(ga) else None
        cc = committed.get(name, {}).get('certificate')
        if cc is not None:
            d = jsondiff.compare(load(os.path.join(py, name + '.cert.json')), cc)
            e['pythonFreshCertVsCommitted'] = dict(mismatches=len(d['mismatches']), maxAbs=d['maxAbs'])
        # determinism of the Swift batch (two independent runs)
        e['swiftTwoRunsByteIdentical'] = all(filecmp.cmp(os.path.join(sc_, name + ext), os.path.join(sc2, name + ext), shallow=False)
                                             for ext in ('.balloonmesh', '.ssf.json', '.cert.json'))
        all_same &= e['certSwiftOnSwift']['sameVerdict'] and e['certSwiftOnPython']['sameVerdict'] and e['asset']['otherFieldsEqual']
        worst['keyframeMaxAbs_m'] = max(worst['keyframeMaxAbs_m'], e['asset']['deflatedMaxAbs_m'], e['asset']['maxMaxAbs_m'])
        worst['areaTableMaxAbs_m2'] = max(worst['areaTableMaxAbs_m2'], e['asset']['areaTablesMaxAbs_m2'])
        worst['sidecarMaxAbs'] = max(worst['sidecarMaxAbs'], e['sidecar']['maxAbs'])
        worst['sidecarMaxRel'] = max(worst['sidecarMaxRel'], e['sidecar']['maxRel'])
        for lab in ('certSwiftOnSwift', 'certSwiftOnPython'):
            if e[lab]['maxRel'] > worst['certMaxRel']:
                worst['certMaxRel'], worst['certMaxRelPath'] = e[lab]['maxRel'], f"{name}:{lab}:{e[lab]['worstPath']}"
        eq['inputs'][name] = e
    eq['allVerdictsEqual'] = bool(all_same)
    eq['worst'] = worst
    eq['swiftDeterministic'] = all(v.get('swiftTwoRunsByteIdentical', True) for v in eq['inputs'].values())
    eq['pythonFreshReproducesCommitted'] = all(v.get('pythonFreshEqualsCommittedAsset') in (True, None) for v in eq['inputs'].values())
    eq['anyLeafMismatch'] = [(n, lab, v[lab]['leafMismatches']) for n, v in eq['inputs'].items() for lab in ('certSwiftOnSwift', 'certSwiftOnPython')
                             if lab in v and v[lab]['leafMismatchCount']]
    save('equivalence-stageA.json', eq)
    print('stage A: all verdicts equal', eq['allVerdictsEqual'], 'worst', worst, 'deterministic', eq['swiftDeterministic'],
          'python reproduces committed', eq['pythonFreshReproducesCommitted'])
    print('leaf mismatches', eq['anyLeafMismatch'])

    # product rules against compat (Swift), all stage A inputs plus the two multi-hole thin-web inputs
    pr = dict(inputs={})
    for name, path, kind in stagea_inputs() + twowindow_inputs():
        c, p = swc.get(name), swp.get(name)
        if c is None or p is None:
            continue
        e = dict(kind=kind)
        if 'result' in c or 'result' in p:
            e['compat'] = c.get('result')
            e['product'] = p.get('result')
            pr['inputs'][name] = e
            continue
        a_c, a_p = load(c['asset']), load(p['asset'])
        Mc, Mp = kf(a_c, 'max'), kf(a_p, 'max')
        Dc, Dp = kf(a_c, 'deflated'), kf(a_p, 'deflated')
        cc, cp = load(c['certificate']), load(p['certificate'])
        o = [L for L in a_c['loops'] if L['kind'] == 'outer'][0]
        e.update(maxEndpointShift_mm=float(np.max(np.linalg.norm(Mc - Mp, axis=1)) * 1e3),
                 outerMaxEndpointShift_mm=float(np.max(np.linalg.norm(Mc[:o['count']] - Mp[:o['count']], axis=1)) * 1e3),
                 deflatedShift_mm=float(np.max(np.linalg.norm(Dc - Dp, axis=1)) * 1e3),
                 bytesEqual=filecmp.cmp(c['asset'], p['asset'], shallow=False),
                 holeRatio=dict(compat=c['holeRatioMax'], product=p['holeRatioMax']), rhoHEff=dict(compat=c['rhoHEff'], product=p['rhoHEff']),
                 kappa=dict(compat=c['kappa'], product=p['kappa']), s_m=dict(compat=c['s_m'], product=p['s_m']),
                 netRatio=dict(compat=c['netRatioMax'], product=p['netRatioMax']),
                 outerLoopAreaRatio=dict(compat=cc['checks']['C10']['outerLoopAreaRatio_M'], product=cp['checks']['C10']['outerLoopAreaRatio_M']),
                 C2=dict(compat=[cc['checks']['C2']['DN']['lambdaMin'], cc['checks']['C2']['NM']['lambdaMin']],
                         product=[cp['checks']['C2']['DN']['lambdaMin'], cp['checks']['C2']['NM']['lambdaMin']]),
                 C1minTri_mm2=dict(compat=[cc['checks']['C1']['DN']['minTri_mm2'], cc['checks']['C1']['NM']['minTri_mm2']],
                                   product=[cp['checks']['C1']['DN']['minTri_mm2'], cp['checks']['C1']['NM']['minTri_mm2']]),
                 failed=dict(compat=c['failed'], product=p['failed']), passedAllWithC2=dict(compat=c['passedAllWithC2'], product=p['passedAllWithC2']),
                 holeTargetDev=dict(compat=[abs(h - r) for h, r in zip(c['holeRatioMax'], c['rhoHEff'])],
                                    product=[abs(h - r) for h, r in zip(p['holeRatioMax'], p['rhoHEff'])]))
        pr['inputs'][name] = e
    prod_ok = [n for n, e in pr['inputs'].items() if e.get('passedAllWithC2', {}).get('product') is True]
    prod_bad = [n for n, e in pr['inputs'].items() if e.get('passedAllWithC2', {}).get('product') is False]
    pr['productPassedAllWithC2'] = prod_ok
    pr['productFailed'] = prod_bad
    pr['unchangedByteIdentical'] = [n for n, e in pr['inputs'].items() if e.get('bytesEqual')]
    # each rule alone against compat (holed inputs)
    pr['singleRule'] = {}
    for lab in ('rule1', 'rule2'):
        f = os.path.join(tmp, 'sw', lab, 'summary.json')
        if not os.path.exists(f):
            continue
        rr = by_name(f)
        tab = {}
        for name, j in rr.items():
            c = swc[name]
            if 'result' in j or 'result' in c:
                tab[name] = dict(result=j.get('result'), compat=c.get('result'))
                continue
            Mc, Mr = kf(load(c['asset']), 'max'), kf(load(j['asset']), 'max')
            cr = load(j['certificate'])
            tab[name] = dict(bytesEqualToCompat=filecmp.cmp(c['asset'], j['asset'], shallow=False),
                             maxEndpointShift_mm=float(np.max(np.linalg.norm(Mc - Mr, axis=1)) * 1e3),
                             holeRatio=[c['holeRatioMax'], j['holeRatioMax']], rhoHEff=[c['rhoHEff'], j['rhoHEff']],
                             outerLoopAreaRatio=cr['checks']['C10']['outerLoopAreaRatio_M'], failed=j['failed'], passedAllWithC2=j['passedAllWithC2'])
        pr['singleRule'][lab] = tab
    save('product-rules.json', pr)
    print('product: passed', len(prod_ok), 'failed', prod_bad, 'byte-identical to compat', len(pr['unchangedByteIdentical']))

    # timing
    tm = dict(note='single-threaded, same machine, measured sequentially; see README for the load average', inputs={})
    tot = dict(pyGen=0.0, pyCert=0.0, swGen=0.0, swCert=0.0)
    for name, path, kind in stagea_inputs():
        p, s = pys[name], swc[name]
        if 'generationFailure' in p:
            continue
        r = dict(kind=kind, holes='hole' in json.dumps(load(path)['loops']), pyGenerate=p['secondsGenerate'], pyCertify=p['secondsCertify'],
                 swGenerate=s['secondsGenerate'], swCertify=s['secondsCertify'])
        r['speedupGenerate'] = r['pyGenerate'] / r['swGenerate']
        r['speedupCertify'] = r['pyCertify'] / r['swCertify']
        tot['pyGen'] += r['pyGenerate']
        tot['pyCert'] += r['pyCertify']
        tot['swGen'] += r['swGenerate']
        tot['swCert'] += r['swCertify']
        tm['inputs'][name] = r
    tm['total'] = tot
    save('timing.json', tm)
    print('timing totals', tot)


# ---------------------------------------------------------------- red controls and stage C
def rtag(lab):
    if lab is None or lab.get('func') is None:
        return '?'
    t = lab.get('tag') or ''
    if lab['func'] == 'main':
        t = 'stageC-' + (t or 'legacy/edit')
    return t


def cases(tmp):
    m = load(os.path.join(tmp, 'py', 'cases', 'manifest.json'))
    sw = {r['id']: r for r in load(os.path.join(tmp, 'sw', 'red-certcases', 'summary.json'))}
    regen = by_name(os.path.join(tmp, 'sw', 'red-regen', 'summary.json'))
    out = dict(pythonSecondsRed=m['secondsRed'], pythonSecondsStageC=m['secondsStageC'], certs={}, gens={})
    same_all = True
    groups = {}
    worst_rel = 0.0
    for c in m['certs']:
        s = sw[c['id']]
        d = cert_diff(s['certificate'], c['certificate'])
        e = dict(tag=rtag(c['label']), label=c['label'], mode=c['mode'], failedPython=c['failed'], failedSwift=s['failed'], sameVerdict=d['sameVerdict'],
                 leafMismatchCount=d['leafMismatchCount'], leafMismatches=d['leafMismatches'], maxRel=d['maxRel'], worstPath=d['worstPath'],
                 secondsPython=c['seconds'], secondsSwift=s['seconds'])
        worst_rel = max(worst_rel, d['maxRel'])
        same_all &= d['sameVerdict']
        groups.setdefault(e['tag'], []).append(d['sameVerdict'])
        out['certs'][c['id']] = e
    gsame = True
    gworst = 0.0
    for g in m['gens']:
        s = regen.get(g['id'])
        e = dict(tag=rtag(g['label']), label=g['label'], params=g['params'], faults=g['faults'])
        if 'generationFailure' in g or 'result' in s:
            e['python'] = g.get('generationFailure')
            e['swift'] = s.get('result', {}).get('generationFailure')
            e['sameFailure'] = e['python'] == e['swift']
            gsame &= e['sameFailure']
        else:
            e['asset'] = asset_diff(s['asset'], g['asset'])
            gworst = max(gworst, e['asset']['deflatedMaxAbs_m'], e['asset']['maxMaxAbs_m'])
            linked = [c for c in m['certs'] if c.get('generatedBy') == g['id']][:1]
            if linked and 'failed' in s:
                e['failedPython'] = linked[0]['failed']
                e['failedSwift'] = s['failed']
                e['sameVerdict'] = linked[0]['failed'] == s['failed'] and linked[0].get('passedAllWithC2') == s.get('passedAllWithC2')
                gsame &= e['sameVerdict']
            e['secondsPython'] = g['seconds']
            e['secondsSwift'] = s.get('secondsGenerate')
        out['gens'][g['id']] = e
    out['certCount'] = len(m['certs'])
    out['genCount'] = len(m['gens'])
    out['allCertVerdictsEqual'] = bool(same_all)
    out['allRegenerationVerdictsEqual'] = bool(gsame)
    out['certMaxRel'] = worst_rel
    out['regenKeyframeMaxAbs_m'] = gworst
    out['byTag'] = {k: dict(cases=len(v), sameVerdict=sum(v)) for k, v in sorted(groups.items())}
    out['verdictDifferences'] = [(k, v['tag'], v['failedPython'], v['failedSwift']) for k, v in out['certs'].items() if not v['sameVerdict']]
    out['regenDifferences'] = [(k, v['tag'], v.get('failedPython', v.get('python')), v.get('failedSwift', v.get('swift')))
                               for k, v in out['gens'].items() if not (v.get('sameVerdict', True) and v.get('sameFailure', True))]
    save('equivalence-red.json', out)
    print('certs', out['certCount'], 'same', out['allCertVerdictsEqual'], 'gens', out['genCount'], 'same', out['allRegenerationVerdictsEqual'],
          'regen keyframe max', gworst, 'cert maxRel', worst_rel)
    print('byTag', out['byTag'])
    print('differences', out['verdictDifferences'], out['regenDifferences'])


# ---------------------------------------------------------------- flow checks
def flow(tmp):
    sw = load(os.path.join(tmp, 'sw', 'edge.json'))
    py = load(os.path.join(CAND, 'results', 'stageA-neumann-edge.json'))
    out = dict(edge={}, multiHoleThinWeb={})
    for name, e in sw['edge'].items():
        p = py['edge'][name]
        out['edge'][name] = {lab: dict(swiftRms=e[lab]['edgeAvgRelRms'], pythonRms=p[lab]['edgeAvgRelRms'], swiftPassed=e[lab]['passed'],
                                       pythonPassed=p[lab]['passed'], relDiff=abs(e[lab]['edgeAvgRelRms'] / p[lab]['edgeAvgRelRms'] - 1))
                             for lab in ('correct', 'F6_dataAboutC', 'F8_collocation')}
    for lab in ('perHole', 'totalShare'):
        s, p = sw['multiHoleThinWeb'][lab], py['multiHoleThinWeb'][lab]
        out['multiHoleThinWeb'][lab] = dict(swift=s, python=p, outerRatioDiff=abs(s['outerLoopAreaRatio'] - p['outerLoopAreaRatio']),
                                            holeRatioDiff=max(abs(a - b) for a, b in zip(s['holeRatios'], p['holeRatios'])))
    out['allEdgeVerdictsEqual'] = all(v[lab]['swiftPassed'] == v[lab]['pythonPassed'] for v in out['edge'].values() for lab in v)
    r1s = load(os.path.join(tmp, 'sw', 'poisson.json'))
    r1p = load(os.path.join(CAND, 'results', 'stageA-annulus.json'))['R1_poisson']
    out['R1'] = dict(swift=r1s, python=r1p, closeTimeDiff=abs(r1s['closeTimeNumeric'] - r1p['closeTimeNumeric']))
    save('equivalence-flow.json', out)
    print('edge verdicts equal', out['allEdgeVerdictsEqual'], 'max rel diff', max(v[l]['relDiff'] for v in out['edge'].values() for l in v))
    print('multi-hole', {k: (v['swift']['outerLoopAreaRatio'], v['python']['outerLoopAreaRatio']) for k, v in out['multiHoleThinWeb'].items()})
    print('R1', out['R1'])


if __name__ == '__main__':
    {'jobs': jobs, 'stagea': stagea, 'cases': cases, 'flow': flow}[sys.argv[1]](sys.argv[2])
