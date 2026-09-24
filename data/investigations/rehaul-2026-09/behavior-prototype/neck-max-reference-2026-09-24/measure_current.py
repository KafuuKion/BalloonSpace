"""Task step 1: measure the existing tri-state keyframes.

For legacy (Resources/meshes) and SSF (decision 274 generated) assets of seven shapes:
  * boundary-edge stretch relative to the deflated keyframe (skin rest), per region class, at standard and max;
  * body similarity scale normal -> max and its residual; neck vertices' residual from that similarity;
  * neck length/width by the 1.x neck_main.swift midline protocol and by the 269 root->shoulder domain.
Writes results/current.json and prints a report (results/current.txt is this stdout).
"""
import json
import os

import numpy as np

from neckref import SHAPES, LREF, S_BODY, Shape, mm

OUT = os.path.join(os.path.dirname(__file__), 'results')
os.makedirs(OUT, exist_ok=True)

CLASSES = ['body', 'ear', 'stem', 'band', 'neck', 'ramp', 'collar', 'tail', 'hole']


def main():
    out = {}
    print('λ = boundary edge length / deflated edge length (length-weighted per class); LREF=0.985·λmax=%.4f, S_BODY=%.5f'
          % (LREF, S_BODY))
    for aset in ('legacy', 'ssf'):
        print('\n==================== asset set:', aset)
        for s in SHAPES:
            sh = Shape(s, aset)
            rN = sh.edge_stretch(sh.N, sh.D)
            rM = sh.edge_stretch(sh.M, sh.D)
            sN, rmsN, _ = sh.body_similarity(sh.N, sh.M)
            # neck residual from the body similarity
            ca, cb, k = sh.body_similarity(sh.N, sh.M)[2]
            z = (sh.N - ca)
            pred = cb + np.c_[(k * (z[:, 0] + 1j * z[:, 1])).real, (k * (z[:, 0] + 1j * z[:, 1])).imag]
            nv = sorted(sh.neckv)
            neck_res = float(np.max(np.linalg.norm(pred[nv] - sh.M[nv], axis=1)))
            s_area = float(np.sqrt(sh.net_area(sh.M) / sh.net_area(sh.N)))
            nmD, nmN, nmM = sh.neck_main(sh.D), sh.neck_main(sh.N), sh.neck_main(sh.M)
            dom = sh.upper_neck_domain()
            un = {k_: sh.upper_neck(X, dom) for k_, X in (('D', sh.D), ('N', sh.N), ('M', sh.M))} if dom else None
            rec = dict(regionsStd=rN, regionsMax=rM, bodySimilarityScale=sN, bodySimilarityRmsMm=mm(rmsN),
                       neckResidualFromBodySimilarityMm=mm(neck_res), sArea=s_area,
                       neckMain={k_: v for k_, v in (('D', nmD), ('N', nmN), ('M', nmM))},
                       upperNeck=un, upperNeckDomain=None if dom is None else dict(shoulderS=dom['shoulderS'], rootWidth=dom['rootWidth']),
                       tail={k_: sh.tail_size(X) for k_, X in (('D', sh.D), ('N', sh.N), ('M', sh.M))})
            out.setdefault(aset, {})[s] = rec
            print('\n--- %s/%s  body similarity N->M scale %.4f (rms %.2f mm), sqrt(net area ratio) %.4f, neck vertices off that similarity by up to %.2f mm'
                  % (aset, s, sN, mm(rmsN), s_area, mm(neck_res)))
            print('  class   n   λ_std(w)  λ_max(w)  λ_max[min..max]   max/std   (max/std)/S_BODY  λ_max/LREF')
            for c in CLASSES:
                if c not in rN:
                    continue
                a, b = rN[c], rM[c]
                print('  %-6s %3d  %7.3f  %7.3f   [%5.2f..%5.2f]   %6.3f    %6.3f          %6.3f'
                      % (c, a['n'], a['weighted'], b['weighted'], b['min'], b['max'], b['weighted'] / a['weighted'],
                         b['weighted'] / a['weighted'] / S_BODY, b['weighted'] / LREF))
            tN_, tM_ = sh.tri_area_stretch(sh.N, sh.D), sh.tri_area_stretch(sh.M, sh.D)
            rec['triStd'], rec['triMax'] = tN_, tM_
            print('  triangle area stretch vs deflated (std -> max, max/LREF): ' + '  '.join(
                '%s[%d] %.2f->%.2f (%.3f)' % (c, tN_[c]['n'], tN_[c]['weighted'], tM_[c]['weighted'], tM_[c]['weighted'] / LREF)
                for c in ('body', 'band', 'neck', 'ramp', 'tie') if c in tN_))
            C8 = [nmD['C'][8], nmN['C'][8], nmM['C'][8]]
            print('  neck_main C8 (lip->station8 midline) D/N/M %.2f/%.2f/%.2f mm; M/N %.4f, e_L=%.3f; widths W2,W4,W6,W8 N: %s  M/N: %s'
                  % (mm(C8[0]), mm(C8[1]), mm(C8[2]), C8[2] / C8[1], C8[2] / C8[1] / sN - 1,
                     ' '.join('%.1f' % mm(nmN['W'][j]) for j in (2, 4, 6, 8)),
                     ' '.join('%.3f' % (nmM['W'][j] / nmN['W'][j]) for j in (2, 4, 6, 8))))
            if un:
                LN, LM = un['N']['length'], un['M']['length']
                eW = {q: un['M']['widths'][q] / un['N']['widths'][q] / sN - 1 for q in ('root', 'q25', 'q50', 'q75', 'shoulder')}
                print('  269 upper neck root->shoulder (shoulder s=%.2f mm, root width %.2f mm): L D/N/M %.2f/%.2f/%.2f mm, e_L=%+.3f; e_W root %+.3f q25 %+.3f q50 %+.3f q75 %+.3f shoulder %+.3f'
                      % (mm(dom['shoulderS']), mm(dom['rootWidth']), mm(un['D']['length']), mm(LN), mm(LM), LM / LN / sN - 1,
                         eW['root'], eW['q25'], eW['q50'], eW['q75'], eW['shoulder']))
            t = rec['tail']
            print('  knot block lip/knot width N %.2f/%.2f mm, M/N %.3f/%.3f, D/N %.3f/%.3f'
                  % (mm(t['N']['lip']), mm(t['N']['knot']), t['M']['lip'] / t['N']['lip'], t['M']['knot'] / t['N']['knot'],
                     t['D']['lip'] / t['N']['lip'], t['D']['knot'] / t['N']['knot']))
            if sh.unstretched is not None and aset == 'legacy':
                # also relative to the asset's unstretchedEdgeLength (outer loop only)
                us = sh.unstretched
                cls = {}
                for e, (i, j, c) in enumerate(sh.ecls):
                    if e < len(us):
                        cls.setdefault(c, []).append((np.linalg.norm(sh.N[j] - sh.N[i]), np.linalg.norm(sh.M[j] - sh.M[i]), us[e]))
                print('  vs unstretchedEdgeLength: ' + '  '.join('%s std %.2f max %.2f' % (c, sum(v[0] for v in L) / sum(v[2] for v in L),
                                                                                     sum(v[1] for v in L) / sum(v[2] for v in L))
                                                           for c, L in cls.items()))
    with open(os.path.join(OUT, 'current.json'), 'w') as f:
        json.dump(out, f, indent=1, default=float)


if __name__ == '__main__':
    main()
