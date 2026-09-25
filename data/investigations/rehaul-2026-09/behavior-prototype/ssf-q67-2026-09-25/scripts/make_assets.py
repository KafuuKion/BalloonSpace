"""SSF-Q67 batch: generate and certify the seven SSF-Q67 assets.

  python3 make_assets.py [--fraction f] [--out dir]
Generation: the Swift port (ssf-swift-port-2026-09-24/swift, built by its scripts/build.sh) in product mode (the two
decision-274 port rules) with the SSF-Q67 defaults (Q67 neck term, deflated rest lengths) and lambda_fraction f
(default 0.995, Q68); normal inputs Resources/meshes/<shape>.balloonmesh. Certification: the Swift certifier (product
rules, design fraction f) inside the batch, then the independent Python certifier on the same assets (Python rules, design
fraction f) as <shape>.pycert.json. Default output: ../assets. Prints one summary line per shape.
"""
import argparse
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
WT = os.path.abspath(os.path.join(PROTO, '..', '..', '..', '..'))
CAND = os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts')
PORT = os.path.join(PROTO, 'ssf-swift-port-2026-09-24')
SEVEN = ['round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie', 'donut']


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fraction', type=float, default=0.995)
    ap.add_argument('--out', default=os.path.join(BASE, 'assets'))
    a = ap.parse_args()
    out = os.path.abspath(a.out)
    os.makedirs(out, exist_ok=True)
    ssf = subprocess.run(['bash', os.path.join(PORT, 'scripts', 'build.sh')], check=True, capture_output=True, text=True).stdout.split()[-1]
    jobs = []
    for s in SEVEN:
        path = os.path.join(WT, 'Resources', 'meshes', s + '.balloonmesh')
        j = dict(name=s, path=path, mode='product', certify=dict(mode='generator', reference=path, rules='product', lambdaFraction=a.fraction))
        if a.fraction != 0.995:
            j['params'] = dict(lambda_fraction=a.fraction)
        jobs.append(j)
    jp = os.path.join(out, 'jobs.json')
    with open(jp, 'w') as f:
        json.dump(jobs, f, indent=1)
    env = dict(os.environ, VECLIB_MAXIMUM_THREADS='1')
    subprocess.run([ssf, 'batch', jp, out], check=True, env=env, capture_output=True, text=True)
    os.remove(jp)
    sys.path.insert(0, CAND)
    import ssf_certifier as cert
    summ = json.load(open(os.path.join(out, 'summary.json')))
    rows = []
    for j in summ['jobs']:
        s = j['name']
        ap_ = os.path.join(out, s + '.balloonmesh')
        sc = json.load(open(os.path.join(out, s + '.ssf.json')))
        r = cert.certify(ap_, 'generator', sc, os.path.join(WT, 'Resources', 'meshes', s + '.balloonmesh'), design=dict(lambda_fraction=a.fraction))
        with open(os.path.join(out, s + '.pycert.json'), 'w') as f:
            json.dump(json.loads(json.dumps(r, default=lambda o: o.tolist() if hasattr(o, 'tolist') else float(o))), f, indent=1)
        rows.append(dict(shape=s, swiftFailed=j['failed'], swiftPassedAllWithC2=j['passedAllWithC2'], pythonFailed=r['failed'],
                         pythonPassedAllWithC2=r['passedAllWithC2']))
        print(s, 'swift', j['failed'], j['passedAllWithC2'], 'python', r['failed'], r['passedAllWithC2'], flush=True)
    # machine-local paths and timings of the batch summary are not kept
    with open(os.path.join(out, 'summary.json'), 'w') as f:
        json.dump(dict(fraction=a.fraction, generator='ssf-swift-port-2026-09-24 product mode', rows=rows), f, indent=1)


if __name__ == '__main__':
    main()
