"""RN3-2026-09-25: build and certify the v3 round (Q74; copy of build_v2.py).

  python3 build_v3.py [--balloonc PATH] [--name round-v3] [--set key=value ...] [--no-cert]
outlines_v3.py writes the balloonc inputs (inputs/<name>/round-ice-front.svg, overrides/round.json with the vertex count
and the neck spacing profile), the patched balloonc (build_balloonc_rn3.py; default
$TMPDIR/rn3-balloonc/build/release/balloonc) compiles the normal mesh into a temporary directory, the copied generator
ssf_generator_rn3.py (frame 'cylneck') writes assets/<name>/round.balloonmesh and round.ssf.json and the copied
certifier ssf_certifier_rn3.py writes round.pycert.json. The normal cylinder length L_cyl is chosen so that the max
centreline from the knot pair midpoint to the shoulder (band end) is TARGET_MM (170 mm): one secant iteration on the
compiled assets (the shoulder length is linear in L_cyl up to vertex placement).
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

import outlines_v3 as OL  # noqa: E402
import ssf_generator_rn3 as GEN  # noqa: E402

TARGET_MM = 170.0


def default_balloonc():
    return os.environ.get('RN3_BALLOONC') or os.path.join(os.environ.get('TMPDIR', '/tmp'), 'rn3-balloonc', 'build', 'release', 'balloonc')


def compile_normal(balloonc, work, design, note='RN3-2026-09-25 round v3'):
    for sub in ('svg', 'ov', 'out', 'prev'):
        os.makedirs(os.path.join(work, sub), exist_ok=True)
    right, info = OL.outline(design)
    d = dict(OL.DESIGN, **design)
    prof = OL.spacing_profile(d, info, **{k: d[k] for k in OL.SPACING_KEYS if k in d})
    count = OL.vertex_count(right, d, prof)
    OL.write_svg(right, os.path.join(work, 'svg', 'round-ice-front.svg'))
    ov = OL.overrides(d, prof, count, note, OL.axis_steiner(d, info, prof, OL.STEINER_SPACING_MM))
    with open(os.path.join(work, 'ov', 'round.json'), 'w') as f:
        json.dump(ov, f, indent=1, ensure_ascii=False)
    p = subprocess.run([balloonc, 'round', '--assets', os.path.join(work, 'svg'), '--overrides', os.path.join(work, 'ov'),
                        '--out', os.path.join(work, 'out'), '--preview', os.path.join(work, 'prev'), '--report',
                        os.path.join(work, 'report.md')], capture_output=True, text=True)
    if p.returncode:
        raise RuntimeError('balloonc failed: ' + p.stderr[-800:])
    info = dict(info, vertexCount=count, spacingProfile_mm=[[a * 1e3, s * 1e3] for a, s in prof])
    return os.path.join(work, 'out', 'round.balloonmesh'), info, ov


def shoulder_length(asset, sc):
    """max centreline knot pair midpoint -> band end, by the certifier's reading"""
    import ssf_certifier_rn3 as CERT
    A = CERT.Asset(asset)
    jn = CERT.junction(A, CERT.FRAME_DEFAULTS["beta_J"])
    secs = CERT.region_sections(A, jn)
    L, _ = CERT.region_read(A, A.M, secs)
    return L['shoulder'] * 1e3


def build(balloonc, name, design, cert=True, gen_params=None, tune=True):
    import ssf_certifier_rn3 as CERT
    with tempfile.TemporaryDirectory(prefix='rn3-build-') as tmp:
        work = os.path.join(tmp, name)

        def run(L_cyl):
            dz = dict(design, L_cyl=L_cyl)
            normal, info, ov = compile_normal(balloonc, work, dz)
            asset, sc, ctx = GEN.generate(normal, gen_params)
            return shoulder_length(asset, sc), asset, sc, normal, info, ov, dz
        L0 = design.get('L_cyl', OL.DESIGN['L_cyl'])
        r = run(L0)
        hist = [(L0, r[0])]
        if tune:
            L1 = L0 + (TARGET_MM - r[0]) / (GEN.LMAX * 0.995 * OL.DESIGN['sigma_ax'])
            r = run(L1)
            hist.append((L1, r[0]))
            if abs(r[0] - TARGET_MM) > 1.0:
                (La, sa), (Lb_, sb_) = hist
                L2 = Lb_ + (TARGET_MM - sb_) * (Lb_ - La) / (sb_ - sa) if sb_ != sa else Lb_
                r = run(L2)
                hist.append((L2, r[0]))
        Ls, asset, sc, normal, info, ov, dz = r
        out = os.path.join(BASE, 'assets', name)
        os.makedirs(out, exist_ok=True)
        GEN.write_asset(asset, os.path.join(out, 'round.balloonmesh'))
        sc = dict(sc, normalSource=f'inputs/{name}/ (patched balloonc round, overrides/round.json)',
                  candidate=dict(name=name, design=dz, outline=info, shoulderLength_mm=Ls, targetShoulderLength_mm=TARGET_MM,
                                 tuning=[dict(L_cyl=a, shoulder_mm=b) for a, b in hist]))
        GEN.write_sidecar(sc, os.path.join(out, 'round.ssf.json'))
        inp = os.path.join(BASE, 'inputs', name)
        os.makedirs(os.path.join(inp, 'overrides'), exist_ok=True)
        for src, dst in (('svg/round-ice-front.svg', 'round-ice-front.svg'), ('ov/round.json', 'overrides/round.json')):
            with open(os.path.join(work, src)) as f, open(os.path.join(inp, dst), 'w') as g:
                g.write(f.read())
        with open(normal) as f, open(os.path.join(tmp, 'normal.json'), 'w') as g:
            g.write(f.read())
        res = dict(name=name, shoulder_mm=Ls, L_cyl=dz['L_cyl'], vertexCount=info['vertexCount'])
        if cert:
            c = CERT.certify(os.path.join(out, 'round.balloonmesh'), 'generator', sc, normal)
            with open(os.path.join(out, 'round.pycert.json'), 'w') as f:
                json.dump(json.loads(json.dumps(c, default=lambda o: o.tolist() if hasattr(o, 'tolist') else float(o))), f, indent=1)
            res.update(failed=c['failed'], passedAllWithC2=c['passedAllWithC2'])
        print(json.dumps(res), flush=True)
        return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--balloonc', default=default_balloonc())
    ap.add_argument('--name', default='round-v3')
    ap.add_argument('--set', action='append', default=[])
    ap.add_argument('--no-cert', action='store_true')
    ap.add_argument('--no-tune', action='store_true')
    ap.add_argument('--gen', action='append', default=[], help='generator parameter key=value (float)')
    a = ap.parse_args()
    design = {}
    for kv in a.set:
        k, v = kv.split('=')
        design[k] = float(v)
    gp = gen_params_for(design)
    for kv in a.gen:
        k, v = kv.split('=')
        gp[k] = float(v)
    build(a.balloonc, a.name, design, cert=not a.no_cert, tune=not a.no_tune, gen_params=gp or None)


def gen_params_for(design):
    """generator constants that mirror outline design keys (c_b, beta_B -> beta_Bc, c_H) when the design overrides them"""
    gp = {}
    for dk, gk in (('c_b', 'c_b'), ('beta_B', 'beta_Bc'), ('c_H', 'c_H')):
        if dk in design:
            gp[gk] = design[dk]
    return gp


if __name__ == '__main__':
    main()
