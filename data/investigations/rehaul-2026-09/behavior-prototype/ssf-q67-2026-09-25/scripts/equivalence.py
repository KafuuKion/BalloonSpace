"""SSF-Q67 batch: Python candidate against the Swift port in the comparison mode (compat generation, compat certifier
rules), with the gate of ssf-swift-port-2026-09-24 (port_checks.GATE) extended to the new asset fields.

  python3 equivalence.py py <tmp>        Python generation and certification of every stage A input
                                         (python_reference_dump.stage_a, default parameters = the SSF-Q67 design)
  python3 equivalence.py jobs <tmp>      Swift job list (compat) and the case list for the Swift certifier on the Python assets
  (then: ssf batch <tmp>/jobs-q67-compat.json <tmp>/sw/q67-compat; ssf certcases <tmp>/cases-q67-pyassets.json <tmp>/sw/q67-pycert)
  python3 equivalence.py compare <tmp>   writes ../results/equivalence-q67.json

Asset gate: deflated and max key frames, maxNeckDisplacement and unstretchedEdgeLength within 1e-12 m per coordinate;
every other field equal; sidecar numbers (port_checks.SIDE_KEYS plus lambdaFraction, lambdaRef, S_B, netRatioMaxSSF,
neckMax, restEdges) within 1e-9 relative; certificates as port_checks.cert_diff (verdicts equal, large numbers 1e-6
relative, small ones 1e-9 absolute, no boolean or string mismatch).
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PORT = os.path.abspath(os.path.join(BASE, '..', 'ssf-swift-port-2026-09-24', 'scripts'))
sys.path.insert(0, PORT)
import port_checks as pc  # noqa: E402
import jsondiff  # noqa: E402

NEW_SIDE_KEYS = ('lambdaFraction', 'lambdaRef', 'S_B', 'netRatioMaxSSF', 'neckMax', 'restEdges')


def pts(a, key):
    v = a.get(key)
    if v is None:
        return None
    return np.array([[p['x'], p['y']] for p in v], float)


def asset_diff(ps, pp):
    a, b = pc.load(ps), pc.load(pp)
    out = {}
    for key in ('deflated', 'max'):
        out[key + 'MaxAbs_m'] = float(np.max(np.abs(pc.kf(a, key) - pc.kf(b, key))))
    da, db = pts(a, 'maxNeckDisplacement'), pts(b, 'maxNeckDisplacement')
    out['neckFieldBoth'] = (da is None) == (db is None)
    out['maxNeckDisplacementMaxAbs_m'] = float(np.max(np.abs(da - db))) if da is not None and db is not None else (0.0 if da is None and db is None else float('inf'))
    ua, ub = np.array(a['unstretchedEdgeLength']), np.array(b['unstretchedEdgeLength'])
    out['unstretchedEdgeLengthMaxAbs_m'] = float(np.max(np.abs(ua - ub)))
    out['areaTablesMaxAbs_m2'] = float(max(abs(x - y) for ta, tb in zip(a['areaTables'], b['areaTables']) for x, y in zip(ta['values'], tb['values'])))
    skip = ('keyframes', 'areaTables', 'maxNeckDisplacement', 'unstretchedEdgeLength')
    out['otherFieldsEqual'] = bool(all(a[k] == b[k] for k in b if k not in skip) and list(a) == list(b)
                                   and a['keyframes']['standard'] == b['keyframes']['standard'])
    out['keyOrderEqual'] = list(a) == list(b)
    return out


def sidecar_diff(ps, pp):
    s, p = pc.load(ps), pc.load(pp)
    keys = pc.SIDE_KEYS + NEW_SIDE_KEYS
    return jsondiff.compare({k: s[k] for k in keys if k in s}, {k: p[k] for k in keys if k in p})


def main():
    what, tmp = sys.argv[1], os.path.abspath(sys.argv[2])
    if what == 'py':
        sys.path.insert(0, PORT)
        import python_reference_dump as prd
        prd.stage_a(os.path.join(tmp, 'py'))
    elif what == 'jobs':
        os.makedirs(tmp, exist_ok=True)
        lst = [dict(name=n, path=p, mode='compat', certify=dict(mode='generator', reference=p, rules='compat')) for n, p, k in pc.stagea_inputs()]
        json.dump(lst, open(os.path.join(tmp, 'jobs-q67-compat.json'), 'w'), indent=1)
        py = os.path.join(tmp, 'py', 'stagea')
        cases = [dict(id=n, asset=os.path.join(py, n + '.balloonmesh'), sidecar=os.path.join(py, n + '.ssf.json'), mode='generator', reference=p,
                      rules='compat') for n, p, k in pc.stagea_inputs() if os.path.exists(os.path.join(py, n + '.balloonmesh'))]
        json.dump(cases, open(os.path.join(tmp, 'cases-q67-pyassets.json'), 'w'), indent=1)
        print('jobs', len(lst), 'cases', len(cases))
    elif what == 'compare':
        py = os.path.join(tmp, 'py', 'stagea')
        sw = os.path.join(tmp, 'sw', 'q67-compat')
        sx = os.path.join(tmp, 'sw', 'q67-pycert')
        pys = {r['name']: r for r in pc.load(os.path.join(py, 'summary.json'))['rows']}
        sws = pc.by_name(os.path.join(sw, 'summary.json'))
        sxs = {r['id']: r for r in pc.load(os.path.join(sx, 'summary.json'))}
        res = dict(gateDefinition=dict(pc.GATE, extraAssetFields='maxNeckDisplacement and unstretchedEdgeLength within keyframeMaxAbs_m',
                                       extraSidecarKeys=NEW_SIDE_KEYS), inputs={})
        fails = []
        worst = dict(keyframeMaxAbs_m=0.0, neckFieldMaxAbs_m=0.0, restLengthMaxAbs_m=0.0, sidecarMaxRel=0.0, certMaxRelLarge=0.0, certMaxAbsSmall=0.0)
        verdicts = {}
        for name, path, kind in pc.stagea_inputs():
            p, s = pys[name], sws[name]
            e = dict(kind=kind)
            if 'generationFailure' in p or 'result' in s:
                e['python'] = p.get('generationFailure')
                e['swift'] = s.get('result', {}).get('generationFailure')
                e['sameFailure'] = e['python'] == e['swift']
                if not e['sameFailure']:
                    fails.append(name)
                res['inputs'][name] = e
                continue
            e['asset'] = ad = asset_diff(os.path.join(sw, name + '.balloonmesh'), os.path.join(py, name + '.balloonmesh'))
            e['sidecar'] = sd = sidecar_diff(os.path.join(sw, name + '.ssf.json'), os.path.join(py, name + '.ssf.json'))
            e['certSwiftOnSwift'] = c1 = pc.cert_diff(os.path.join(sw, name + '.cert.json'), os.path.join(py, name + '.cert.json'))
            e['certSwiftOnPython'] = c2 = pc.cert_diff(os.path.join(tmp, sxs[name]['certificate']), os.path.join(py, name + '.cert.json'))
            kfm = max(ad['deflatedMaxAbs_m'], ad['maxMaxAbs_m'])
            g = dict(keyframesOK=kfm <= pc.GATE['keyframeMaxAbs_m'], neckFieldOK=ad['neckFieldBoth'] and ad['maxNeckDisplacementMaxAbs_m'] <= pc.GATE['keyframeMaxAbs_m'],
                     restLengthOK=ad['unstretchedEdgeLengthMaxAbs_m'] <= pc.GATE['keyframeMaxAbs_m'], otherFieldsEqual=ad['otherFieldsEqual'],
                     sidecarOK=sd['maxRel'] <= pc.GATE['sidecarMaxRel'] and not sd['otherMismatches'],
                     certSwiftOnSwiftOK=c1['gate']['passed'], certSwiftOnPythonOK=c2['gate']['passed'])
            g['passed'] = bool(all(g.values()))
            e['gate'] = g
            if not g['passed']:
                fails.append(name)
            worst['keyframeMaxAbs_m'] = max(worst['keyframeMaxAbs_m'], kfm)
            worst['neckFieldMaxAbs_m'] = max(worst['neckFieldMaxAbs_m'], ad['maxNeckDisplacementMaxAbs_m'])
            worst['restLengthMaxAbs_m'] = max(worst['restLengthMaxAbs_m'], ad['unstretchedEdgeLengthMaxAbs_m'])
            worst['sidecarMaxRel'] = max(worst['sidecarMaxRel'], sd['maxRel'])
            for c in (c1, c2):
                worst['certMaxRelLarge'] = max(worst['certMaxRelLarge'], c['maxRelLarge'])
                worst['certMaxAbsSmall'] = max(worst['certMaxAbsSmall'], c['maxAbsSmall'])
            verdicts[name] = dict(python=p['failed'], swift=s['failed'])
            res['inputs'][name] = e
        res['gatePassed'] = not fails
        res['gateFailures'] = fails
        res['worst'] = worst
        res['verdicts'] = verdicts
        os.makedirs(os.path.join(BASE, 'results'), exist_ok=True)
        with open(os.path.join(BASE, 'results', 'equivalence-q67.json'), 'w') as f:
            json.dump(res, f, indent=1, default=float)
        print('gate passed', res['gatePassed'], 'failures', fails)
        print('worst', worst)
        for n, v in verdicts.items():
            print(' ', n, v)
    else:
        raise SystemExit(what)


if __name__ == '__main__':
    main()
