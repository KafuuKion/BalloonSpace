"""Record the Python reference (candidate-tri-state-reference-ssf-2026-09-23/scripts, read only) for the Swift port.

  python3 python_reference_dump.py stagea <outdir>   every stage A input (run_stage_a.inputs()): gen.generate and
                                                    cert.certify timed separately (no passive_report), asset, sidecar
                                                    and certificate written to <outdir>/stagea/
  python3 python_reference_dump.py extra <outdir> <normal>...   the same for extra inputs, into <outdir>/extra/
  python3 python_reference_dump.py cases <outdir>   runs run_stage_a.part_red() and run_stage_c.main() unchanged, with
                                                    gen.generate and cert.certify wrapped: every generation (with the
                                                    module patches active at call time, translated into the fault
                                                    names of the Swift port) and every certification (asset, sidecar,
                                                    mode, reference, sigma_b and the Python certificate) is recorded
                                                    in <outdir>/cases/manifest.json. The Python result files are
                                                    redirected to <outdir>/cases/results (the evidence directory of the
                                                    candidate is not written).
No project code is changed; the wrappers only record.
"""
import inspect
import json
import os
import re
import shutil
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
CAND = os.path.abspath(os.path.join(HERE, '..', '..', 'candidate-tri-state-reference-ssf-2026-09-23'))
sys.path.insert(0, os.path.join(CAND, 'scripts'))
import ssf_generator as gen  # noqa: E402
import ssf_certifier as cert  # noqa: E402
import hole_bem  # noqa: E402
import run_stage_a as rsa  # noqa: E402


def jsonable(x):
    return json.loads(json.dumps(x, default=lambda o: o.tolist() if hasattr(o, 'tolist') else float(o)))


def dump(obj, path, compact=False):
    with open(path, 'w') as f:
        if compact:
            json.dump(obj, f, separators=(',', ':'))
        else:
            json.dump(jsonable(obj), f, indent=1)


def stage_a(out, items=None, sub='stagea'):
    d = os.path.join(out, sub)
    os.makedirs(d, exist_ok=True)
    rows = []
    for name, path, kind in (items if items is not None else rsa.inputs()):
        t0 = time.perf_counter()
        try:
            asset, sc, ctx = gen.generate(path)
        except gen.GenerationFailure as e:
            rows.append(dict(name=name, path=path, kind=kind, generationFailure=e.code, secondsGenerate=time.perf_counter() - t0))
            print(name, 'failure', e.code, flush=True)
            continue
        t1 = time.perf_counter()
        scj = jsonable(sc)
        r = cert.certify(asset, 'generator', scj, path)
        t2 = time.perf_counter()
        gen.write_asset(asset, os.path.join(d, name + '.balloonmesh'))
        gen.write_sidecar(sc, os.path.join(d, name + '.ssf.json'))
        dump(r, os.path.join(d, name + '.cert.json'))
        rows.append(dict(name=name, path=path, kind=kind, secondsGenerate=t1 - t0, secondsCertify=t2 - t1, failed=r['failed'],
                         passedAllWithC2=r['passedAllWithC2']))
        print(name, f'{t1 - t0:.2f}s gen, {t2 - t1:.2f}s cert', r['failed'], flush=True)
    dump(dict(started=time.strftime('%Y-%m-%d %H:%M:%S'), rows=rows), os.path.join(d, 'summary.json'))


# ---------------------------------------------------------------- cases (red controls and stage C)
ORIG = dict(generate=gen.generate, certify=cert.certify, RHO_A=gen.RHO_A, t=gen.NeckFrameMap.t, hprime=gen.NeckFrameMap.hprime,
            v_sim=hole_bem.HoleSystem.v_sim, HoleSystem=gen.HoleSystem)
REC = dict(gens=[], certs=[])
ASSET_OF = {}
OUT = None
LABEL_FUNCS = ('part_red', 'red_review2', 'main')
LOCAL_KEYS = ('sh', 'nm', 'lab', 'k', 'name')


def active_faults():
    f = {}
    if gen.RHO_A != ORIG['RHO_A']:
        f['rhoA'] = gen.RHO_A
    if gen.NeckFrameMap.t is not ORIG['t']:
        f['bandFlip'] = True
    if gen.NeckFrameMap.hprime is not ORIG['hprime']:
        f['hprimeKnotRatio'] = True
    if hole_bem.HoleSystem.v_sim is not ORIG['v_sim']:
        f['vSimNoTranslation'] = True
    if gen.HoleSystem is not ORIG['HoleSystem']:
        nm = getattr(gen.HoleSystem, '__name__', '')
        if nm == 'HoleSystemF6':
            f['bemDataAboutC'] = True
        else:                                   # the F8 lambda: HoleSystem(..., gauss=1)
            f['bemGauss'] = 1
    return f


def label():
    for fr in inspect.stack()[2:]:
        if fr.function in LABEL_FUNCS:
            src, first = inspect.getsourcelines(fr.frame.f_code)
            tag = None
            for i, line in enumerate(src):
                if first + i > fr.lineno:
                    break
                m = re.match(r'\s*#\s*(R\d+|mid-chord variant)', line)
                if m:
                    tag = m.group(1)
            loc = {k: fr.frame.f_locals[k] for k in LOCAL_KEYS if k in fr.frame.f_locals and isinstance(fr.frame.f_locals[k], (str, int, float))}
            return dict(func=fr.function, file=os.path.basename(fr.filename), line=fr.lineno, tag=tag, locals=loc)
    return dict(func=None)


def gen_wrapper(normal_path, params=None, cache=None):
    gid = f'g{len(REC["gens"]):03d}'
    e = dict(id=gid, path=normal_path, params=jsonable(params or {}), faults=active_faults(), label=label())
    t0 = time.perf_counter()
    try:
        asset, sc, ctx = ORIG['generate'](normal_path, params, cache)
    except gen.GenerationFailure as ex:
        e.update(generationFailure=ex.code, seconds=time.perf_counter() - t0)
        REC['gens'].append(e)
        raise
    e['seconds'] = time.perf_counter() - t0
    ap = os.path.join(OUT, gid + '.balloonmesh')
    gen.write_asset(asset, ap)
    dump(sc, os.path.join(OUT, gid + '.ssf.json'))
    e['asset'] = ap
    REC['gens'].append(e)
    ASSET_OF[id(asset)] = gid
    return asset, sc, ctx


def cert_wrapper(asset_src, mode='generator', sidecar=None, reference=None, sigma_b=None, advected=None):
    cid = f'c{len(REC["certs"]):03d}'
    e = dict(id=cid, mode=mode, label=label(), sigmaB=sigma_b)
    if isinstance(asset_src, str):
        e['asset'] = asset_src
    else:
        ap = os.path.join(OUT, cid + '.balloonmesh')
        with open(ap, 'w') as f:
            json.dump(jsonable(asset_src), f, separators=(',', ':'))
        e['asset'] = ap
        e['generatedBy'] = ASSET_OF.get(id(asset_src))
    if sidecar is not None:
        sp = os.path.join(OUT, cid + '.ssf.json')
        dump(sidecar, sp)
        e['sidecar'] = sp
    if reference is not None:
        if not isinstance(reference, str):
            rp = os.path.join(OUT, cid + '.reference.balloonmesh')
            dump(reference, rp, compact=True)
            reference = rp
        e['reference'] = reference
    t0 = time.perf_counter()
    r = ORIG['certify'](asset_src, mode, sidecar, reference, sigma_b, advected)
    e['seconds'] = time.perf_counter() - t0
    cp = os.path.join(OUT, cid + '.cert.json')
    dump(r, cp)
    e.update(certificate=cp, failed=r['failed'], passedAll=r['passedAll'], passedAllWithC2=r.get('passedAllWithC2'))
    REC['certs'].append(e)
    return r


def cases(out):
    global OUT
    OUT = os.path.join(out, 'cases')
    os.makedirs(os.path.join(OUT, 'results'), exist_ok=True)
    # the red part reads stageA-default.json from its results directory (R5 default generation record)
    shutil.copy(os.path.join(CAND, 'results', 'stageA-default.json'), os.path.join(OUT, 'results', 'stageA-default.json'))
    rsa.RES = os.path.join(OUT, 'results')
    gen.generate = gen_wrapper
    cert.certify = cert_wrapper
    import run_stage_c as rsc
    rsc.BASE = OUT                 # stage C writes BASE/results/stageC.json
    t0 = time.time()
    rsa.part_red()
    t1 = time.time()
    rsc.main()
    t2 = time.time()
    REC['secondsRed'] = t1 - t0
    REC['secondsStageC'] = t2 - t1
    REC['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    dump(REC, os.path.join(OUT, 'manifest.json'))
    print('gens', len(REC['gens']), 'certs', len(REC['certs']), flush=True)


if __name__ == '__main__':
    what, out = sys.argv[1], sys.argv[2]
    if what == 'extra':          # python3 python_reference_dump.py extra <outdir> <normal.balloonmesh>...
        stage_a(out, [(os.path.basename(p)[:-len('.balloonmesh')], os.path.abspath(p), 'extra') for p in sys.argv[3:]], 'extra')
    else:
        {'stagea': stage_a, 'cases': cases}[what](out)
