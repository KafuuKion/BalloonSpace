"""Round-neck batch (RN-2026-09-25): red controls of the adjusted certifier (ssf_certifier_rn.py).

  python3 red_controls.py [--balloonc PATH] [--combo B1-L17]   -> results/red-controls.json
RN-R1  SSF-Q67 round (the bulge-plus-tube max of the second preview), read in its own frame (rule 'neck'): the new
       C12 items noBumpOK and neckTaperOK must turn red.
RN-R2  the candidate outline generated with the SSF-Q67 frame (frame='neck'), certified with the fullneck design: C8 (frame
       rule) and C11 must turn red; also read in rule 'neck' to show what the old frame does to the new outline.
RN-R3  the candidate with the fullneck frame but the additive lateral window of frame='neck' (fault_lateral_additive): C8
       and C11 must turn red (the deflated and max boundaries leave the design map).
RN-R3b the same fault on B0-L17 (teardrop tail in the band): C8 and C11 must turn red; the convex-turning increase of
       the band is reported against the certified asset (the additive window roughly doubles it).
RN-R4  the candidate without the Q67 neck term (neck_max=False, max = M_SSF): C11 and C12 must turn red.
"""
import argparse
import json
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
WT = os.path.abspath(os.path.join(PROTO, '..', '..', '..', '..'))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import build_assets as B  # noqa: E402
import ssf_certifier_rn as C  # noqa: E402
import ssf_generator_rn as G  # noqa: E402

ITEMS = ['classOK', 'knotOK', 'c1OK', 'waistOK', 'flareOK', 'turnOK', 'chainJumpOK', 'body269OK', 'visibilityOK', 'neckUniformOK',
         'noBumpOK', 'neckTaperOK']


def brief(r):
    c12 = r['checks'].get('C12', {})
    nr = c12.get('neckRegion') or {}
    return dict(failed=r['failed'], passedAllWithC2=r['passedAllWithC2'], c12Items={k: c12.get(k) for k in ITEMS},
                convexTurnIncreaseMaxDeg=nr.get('convexTurnIncreaseMaxDeg'), taperM=nr.get('taperM'), eW=nr.get('eW'), eL=nr.get('eL'),
                c8DesignMapDev=r['checks'].get('C8', {}).get('designMapDev'), c11MaxDevRelA1=r['checks'].get('C11', {}).get('maxDevRelA1'))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--balloonc', default=os.path.join(os.environ.get('TMPDIR', '/tmp'), 'rn-spm', 'release', 'balloonc'))
    ap.add_argument('--combo', default='B1-L17')
    a = ap.parse_args()
    out = {}
    q = os.path.join(PROTO, 'ssf-q67-2026-09-25', 'assets')
    sc = json.load(open(os.path.join(q, 'round.ssf.json')))
    out['RN-R1'] = brief(C.certify(os.path.join(q, 'round.balloonmesh'), 'generator', sc, os.path.join(WT, 'Resources', 'meshes', 'round.balloonmesh'),
                                   design=dict(frame_rule='neck')))
    cand = json.load(open(os.path.join(BASE, 'assets', a.combo, 'round.ssf.json')))['candidate']
    body = B.BODIES[cand['name'].split('-')[0]]['body']
    with tempfile.TemporaryDirectory() as tmp:
        normal, _ = B.compile_normal(a.balloonc, tmp, body, cand['neck'])
        asset, s2, _ = G.generate(normal, dict(frame='neck'))
        out['RN-R2'] = brief(C.certify(asset, 'generator', s2, normal))
        out['RN-R2']['readInRuleNeck'] = brief(C.certify(asset, 'generator', s2, normal, design=dict(frame_rule='neck')))
        asset, s3, _ = G.generate(normal, dict(fault_lateral_additive=True))
        out['RN-R3'] = brief(C.certify(asset, 'generator', s3, normal))
        asset, s4, _ = G.generate(normal, dict(neck_max=False))
        out['RN-R4'] = brief(C.certify(asset, 'generator', s4, normal))
    cand0 = json.load(open(os.path.join(BASE, 'assets', 'B0-L17', 'round.ssf.json')))['candidate']
    with tempfile.TemporaryDirectory() as tmp:
        normal, _ = B.compile_normal(a.balloonc, tmp, B.BODIES['B0']['body'], cand0['neck'])
        asset, s5, _ = G.generate(normal, dict(fault_lateral_additive=True))
        out['RN-R3b'] = brief(C.certify(asset, 'generator', s5, normal))
    need = {'RN-R1': ['C12'], 'RN-R2': ['C8', 'C11'], 'RN-R3': ['C8', 'C11'], 'RN-R3b': ['C8', 'C11'], 'RN-R4': ['C11', 'C12']}
    for k, v in out.items():
        v['mustFail'] = need[k]
        v['red'] = all(x in v['failed'] for x in need[k])
        print(k, 'red' if v['red'] else 'NOT RED', v['failed'], {kk: vv for kk, vv in v['c12Items'].items() if vv is False},
              'convInc %s taper %s' % (v['convexTurnIncreaseMaxDeg'], v['taperM']))
        if 'readInRuleNeck' in v:
            w = v['readInRuleNeck']
            print('   read in rule neck:', w['failed'], {kk: vv for kk, vv in w['c12Items'].items() if vv is False}, 'convInc', w['convexTurnIncreaseMaxDeg'])
    os.makedirs(os.path.join(BASE, 'results'), exist_ok=True)
    with open(os.path.join(BASE, 'results', 'red-controls.json'), 'w') as f:
        json.dump(json.loads(json.dumps(out, default=float)), f, indent=1)


if __name__ == '__main__':
    main()
