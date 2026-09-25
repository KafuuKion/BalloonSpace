"""Round-neck batch (RN-2026-09-25): build, tune and certify the round candidates (body x max neck length).

  python3 build_assets.py [--balloonc PATH] [--only B1-L17,...]
For every combination: outlines.py writes the balloonc inputs (inputs/<combo>/round-ice-front.svg and
inputs/<combo>/overrides/round.json), balloonc (built from this worktree's Sources, unchanged) compiles the normal mesh
into $TMPDIR, the copied generator ssf_generator_rn.py (frame 'fullneck') writes assets/<combo>/round.balloonmesh and
round.ssf.json, and the copied certifier ssf_certifier_rn.py writes round.pycert.json. The tube length L_t is tuned by
a scan (build_one) so that the max-state centreline from the knot pair midpoint to the shoulder (the upper edge of the
shoulder band, u_J - L_b) is closest to the target (150, 170, 190 mm) among the certified candidates. Summary: results/assets-summary.json.
balloonc: default $TMPDIR/rn-spm/release/balloonc, built with
  swift build -c release --product balloonc --scratch-path $TMPDIR/rn-spm   (in the worktree root)
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))

import outlines as OL  # noqa: E402
import ssf_certifier_rn as CERT  # noqa: E402
import ssf_generator_rn as GEN  # noqa: E402

CLOSING_MM = 10.0
NECK_COMMON = dict(kind='tube', flare=1.15, closing=CLOSING_MM)
BODIES = {
    'B0': dict(label='现形状（水滴）', body=dict(kind='cur'), neck=dict(NECK_COMMON, fillet_w=20.0, fillet_d=10.0),
               fillets=[(20.0, 10.0), (30.0, 15.0), (15.0, 6.0)]),
    'B1': dict(label='乳胶圆（蛋形）', body=dict(kind='egg', k=0.15, aspect=1.08), neck=dict(NECK_COMMON, fillet_w=40.0, fillet_d=22.0)),
    'B2': dict(label='近球形', body=dict(kind='egg', k=0.03, aspect=1.0), neck=dict(NECK_COMMON, fillet_w=40.0, fillet_d=22.0)),
}
TARGETS = {'L15': 150.0, 'L17': 170.0, 'L19': 190.0}
SELECT_TOL_MM = 10.0


def combos():
    return [(f'{b}-{t}', b, t) for b in BODIES for t in TARGETS]


def compile_normal(balloonc, work, body, neck):
    for sub in ('svg', 'ov', 'out'):
        os.makedirs(os.path.join(work, sub), exist_ok=True)
    right, info = OL.outline(body, neck)
    OL.write_svg(right, os.path.join(work, 'svg', 'round-ice-front.svg'))
    with open(os.path.join(work, 'ov', 'round.json'), 'w') as f:
        json.dump(OL.overrides(neck['closing'], 'RN-2026-09-25 round candidate'), f, indent=1, ensure_ascii=False)
    p = subprocess.run([balloonc, 'round', '--assets', os.path.join(work, 'svg'), '--overrides', os.path.join(work, 'ov'),
                        '--out', os.path.join(work, 'out'), '--preview', os.path.join(work, 'prev'), '--report',
                        os.path.join(work, 'report.md')], capture_output=True, text=True)
    if p.returncode:
        raise RuntimeError('balloonc failed: ' + p.stderr[-500:])
    return os.path.join(work, 'out', 'round.balloonmesh'), info


def shoulder_length(asset):
    A = CERT.Asset(asset)
    jn = CERT.junction(A, CERT.FRAME_DEFAULTS['beta_J'])
    secs = CERT.region_sections(A, jn)
    L, _ = CERT.region_read(A, A.M, secs)
    return L['shoulder'] * 1e3


def build_one(balloonc, name, bkey, tkey, tmp):
    """scan L_t (0.5 mm steps, 4 to 40 mm) and the body's fillet variants; take the certified candidate closest to the
    target (the shoulder length jumps by a few mm where the junction or the band end moves to another vertex, so a
    root finder does not converge); if none is certified within SELECT_TOL_MM, the closest one overall"""
    spec = BODIES[bkey]
    target = TARGETS[tkey]
    work = os.path.join(tmp, name)

    def run(fil, L_t):
        neck = dict(spec['neck'], fillet_w=fil[0], fillet_d=fil[1], L_t=float(L_t))
        normal, info = compile_normal(balloonc, work, spec['body'], neck)
        asset, sc, _ = GEN.generate(normal)
        return shoulder_length(asset), asset, sc, normal, neck, info

    variants = spec.get('fillets', [(spec['neck']['fillet_w'], spec['neck']['fillet_d'])])
    grid = []
    for fil in variants:
        for k in range(73):
            L_t = 4.0 + 0.5 * k
            try:
                grid.append((abs(run(fil, L_t)[0] - target), fil, L_t))
            except GEN.GenerationFailure:
                continue
    grid.sort(key=lambda g: g[0])
    hist = dict(scanned=len(grid), tried=[])
    res = None
    for dev, fil, L_t in grid:
        if dev > SELECT_TOL_MM:
            break
        r = run(fil, L_t)
        c = CERT.certify(r[1], 'generator', r[2], r[3])
        hist['tried'].append(dict(fillet=fil, L_t=L_t, shoulder_mm=r[0], failed=c['failed']))
        if c['passedAllWithC2']:
            res = r
            break
    if res is None:
        dev, fil, L_t = grid[0]
        res = run(fil, L_t)
        hist['fallback'] = 'no certified candidate within %.0f mm; closest overall' % SELECT_TOL_MM
    Ls, asset, sc, normal, neck, info = res
    out = os.path.join(BASE, 'assets', name)
    os.makedirs(out, exist_ok=True)
    GEN.write_asset(asset, os.path.join(out, 'round.balloonmesh'))
    sc = dict(sc, normalSource=f'inputs/{name}/ (balloonc round, overrides/round.json)', candidate=dict(
        name=name, body=spec['body'], bodyLabel=spec['label'], neck=neck, targetShoulderLength_mm=target,
        shoulderLength_mm=Ls, tuning=hist, outline=info))
    GEN.write_sidecar(sc, os.path.join(out, 'round.ssf.json'))
    cert = CERT.certify(os.path.join(out, 'round.balloonmesh'), 'generator', sc, normal)
    with open(os.path.join(out, 'round.pycert.json'), 'w') as f:
        json.dump(json.loads(json.dumps(cert, default=lambda o: o.tolist() if hasattr(o, 'tolist') else float(o))), f, indent=1)
    # keep the balloonc inputs
    inp = os.path.join(BASE, 'inputs', name)
    os.makedirs(os.path.join(inp, 'overrides'), exist_ok=True)
    for src, dst in (('svg/round-ice-front.svg', 'round-ice-front.svg'), ('ov/round.json', 'overrides/round.json')):
        with open(os.path.join(work, src)) as f, open(os.path.join(inp, dst), 'w') as g:
            g.write(f.read())
    row = dict(name=name, body=bkey, target=tkey, L_t=neck['L_t'], shoulderLength_mm=Ls, failed=cert['failed'],
               passedAllWithC2=cert['passedAllWithC2'])
    print(name, 'L_t %.2f' % neck['L_t'], 'shoulder %.1f mm' % Ls, 'failed', cert['failed'], cert['passedAllWithC2'], flush=True)
    return row


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--balloonc', default=os.path.join(os.environ.get('TMPDIR', '/tmp'), 'rn-spm', 'release', 'balloonc'))
    ap.add_argument('--only', default='')
    a = ap.parse_args()
    only = set(filter(None, a.only.split(',')))
    rows = []
    with tempfile.TemporaryDirectory(prefix='rn-build-') as tmp:
        for name, b, t in combos():
            if only and name not in only:
                continue
            rows.append(build_one(a.balloonc, name, b, t, tmp))
    os.makedirs(os.path.join(BASE, 'results'), exist_ok=True)
    path = os.path.join(BASE, 'results', 'assets-summary.json')
    old = json.load(open(path)) if (only and os.path.exists(path)) else dict(rows=[])
    keep = [r for r in old['rows'] if r['name'] not in {x['name'] for x in rows}]
    allrows = sorted(keep + rows, key=lambda r: r['name'])
    with open(path, 'w') as f:
        json.dump(dict(bodies=BODIES, targets_mm=TARGETS, closing_mm=CLOSING_MM, generatorDefaults={k: v for k, v in GEN.DEFAULTS.items()},
                       certifierFrame=CERT.FRAME_DEFAULTS, rows=allrows), f, indent=1, ensure_ascii=False, default=float)


if __name__ == '__main__':
    main()
