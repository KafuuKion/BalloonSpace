"""Re-computations for the independent review N1 to N7 of the Q67 max-reference design (2026-09-24).

N1  rest-reference choice: SSF vs legacy unstretchedEdgeLength, per-class max/unstretched stretch, and the neck bulge
    e = sigma_neck * lambda_std - 1 for three readings (unstretchedEdgeLength, Q57 default, the relayed +20%);
    writes results/q67-readings.png (normal and the three max variants, neck close-up).
N2  C8 max net-area term: whole-chamber net ratio M/N vs rho_A, and the body-only (outside the neck mask) ratio.
N3  C11 reachability: outer-ring deviation of the Q67 max from the best similarity of the deflated ring (hole shapes),
    and the SSF original max deviation from the body similarity in the neck rows.
N5  body lambda(1) = lambda_std * sqrt(A_body,M / A_body,N) vs 0.985 lambda_max.
N6  chainJump and absolute turning (read back from results/q67.json).
N7  hole-ring edge stretch std and max.
Readings table (N1): for sigma_neck = sigma_b (unstretchedEdgeLength reading), 1.2/lambda_std (+20%) and Q57, the
    deflated upper-neck length / normal (deflated map regenerated with that sigma_neck) and the measured e_L, e_W of the max.
Gas limit (N5): n_max/n_std with the whole pressure term (lambda, l0 lambda and the Laplace denominator) on the delta-free
    table and only the volume on the Q67 area, next to the earlier estimate (Laplace denominator = Q67 area).
Stdout is results/review.txt.
"""
import json
import math
import os

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import numpy as np

from neckref import SHAPES, LREF, LSTD, LMAX, S_BODY, Shape, mm, LEGACY
import ssf_generator as sg  # noqa: E402
from q67_reference import build_max, frame, measure

HERE = os.path.dirname(__file__)
RES = json.load(open(os.path.join(HERE, 'results/q67.json')))
RHO_A = (LREF / LSTD) ** 2
SIG_Q57 = LSTD ** -0.5
SIG_20 = 1.2 / LSTD            # neck max/normal = 1.2 S_B  <=>  sigma_neck * LREF = 1.2 * LREF / LSTD


def tri_area(sh, X, cls_keep):
    P = sh.full(X)
    T = sh.tris
    a, b, c = P[T[:, 0]], P[T[:, 1]], P[T[:, 2]]
    ar = 0.5 * ((b - a)[:, 0] * (c - a)[:, 1] - (b - a)[:, 1] * (c - a)[:, 0])
    cls = sh.tri_classes()
    return float(sum(ar[k] for k in range(len(T)) if cls[k] in cls_keep))


def sim_fit_resid(P, Q):
    """Best similarity P -> Q (complex least squares), max residual."""
    zp = P[:, 0] + 1j * P[:, 1]
    zq = Q[:, 0] + 1j * Q[:, 1]
    mp, mq = zp.mean(), zq.mean()
    k = np.vdot(zp - mp, zq - mq) / np.vdot(zp - mp, zp - mp)
    pred = mq + k * (zp - mp)
    return abs(k), float(np.max(np.abs(pred - zq)))


def main():
    print('LREF=%.4f rho_A=%.5f; sigma_neck: Q57 %.4f (e=%+.3f), +20%% reading %.4f (e=%+.3f), body sigma_b %.4f'
          % (LREF, RHO_A, SIG_Q57, SIG_Q57 * LSTD - 1, SIG_20, SIG_20 * LSTD - 1, 1 / LSTD))
    figs = []
    for s in SHAPES:
        sh = Shape(s, 'ssf')
        lg = Shape(s, 'legacy')
        nm = sg.NormalInput(os.path.join(LEGACY, s + '.balloonmesh'))
        Q67 = build_max(sh, nm, LREF * SIG_Q57)
        P20 = build_max(sh, nm, LREF * SIG_20)
        print('\n=== %s' % s)
        # N1
        same = sh.unstretched is not None and lg.unstretched is not None and np.array_equal(sh.unstretched, lg.unstretched)
        byc = {}
        for k, (i, j, c) in enumerate(sh.ecls):
            byc.setdefault(c, []).append(k)
        line = []
        for c in ('body', 'ear', 'stem', 'band', 'neck', 'ramp', 'collar', 'tail', 'hole'):
            if c not in byc:
                continue
            idx = byc[c]
            L = lambda X: np.array([np.linalg.norm(X[sh.ecls[k][1]] - X[sh.ecls[k][0]]) for k in idx])
            u = sh.unstretched[idx]
            line.append('%s N/unstr %.3f M_SSF/unstr %.3f Q67/unstr %.3f' % (c, L(sh.N).sum() / u.sum(), L(sh.M).sum() / u.sum(), L(Q67).sum() / u.sum()))
        print('  N1 unstretchedEdgeLength SSF == legacy: %s' % same)
        print('     ' + '\n     '.join(line))
        # N2 / N5
        AN, AM, AQ = sh.net_area(sh.N), sh.net_area(sh.M), sh.net_area(Q67)
        bN, bM, bQ, bD = (tri_area(sh, X, ('body',)) for X in (sh.N, sh.M, Q67, sh.D))
        print('  N2 net M/N vs rho_A: SSF %+.5f  Q67 %+.5f ; body-only (outside neck mask) M/N vs rho_A: SSF %+.6f  Q67 %+.6f'
              % (AM / AN / RHO_A - 1, AQ / AN / RHO_A - 1, bM / bN / RHO_A - 1, bQ / bN / RHO_A - 1))
        lamb = LSTD * math.sqrt(bQ / bN)
        sB = sh.body_similarity(sh.N, Q67)[0]
        print('  N5 triangle-mask body lambda(1)=lambda_std*sqrt(Abody Q67/N) %.6f vs LREF %.6f (diff %+.1e, lambda_max %.4f); vs deflated sqrt(Abody Q67/D) %.4f'
              % (lamb, LREF, lamb - LREF, LMAX, math.sqrt(bQ / bD)))
        print('     delta-free table (SSF max, same fills): lambda(1)=lambda_std*sqrt(A_SSF(1)/A_N) %.6f (diff %+.1e)'
              % (LSTD * math.sqrt(AM / AN), LSTD * math.sqrt(AM / AN) - LREF))
        print('     269 body boundary scale at f=1: whole Q67 area %.4f, triangle mask %.4f, delta-free table %.6f'
              % (sB * math.sqrt(AN / AQ), sB * math.sqrt(bN / bQ), sB * math.sqrt(AN / AM)))
        # N3
        n = sh.outer['count']
        tie4 = {sh.lips[0], sh.lips[1], sh.knot[0], sh.knot[1]}
        u, w = sh.uw(sh.N[:n])
        keep = [i for i in range(n) if u[i] <= sh.u_r - sh.Lk and i not in tie4]
        kq, rq = sim_fit_resid(sh.D[keep], Q67[keep])
        body = [i for i in range(n) if u[i] < sh.uJ - sh.Lb]
        neckrows = [i for i in range(n) if u[i] >= sh.uJ - sh.Lb and i not in tie4]
        zb = sh.N[body, 0] + 1j * sh.N[body, 1]
        zmb = sh.M[body, 0] + 1j * sh.M[body, 1]
        mb, mmb = zb.mean(), zmb.mean()
        k = np.vdot(zb - mb, zmb - mmb) / np.vdot(zb - mb, zb - mb)
        zn = sh.N[neckrows, 0] + 1j * sh.N[neckrows, 1]
        dev_neck = float(np.max(np.abs(mmb + k * (zn - mb) - (sh.M[neckrows, 0] + 1j * sh.M[neckrows, 1])))) if neckrows else 0.0
        print('  N3 Q67 outer ring (u<=u_r-L_k, knot/lip excluded) vs best similarity of deflated: scale %.4f, max resid %.3f mm; 1e-3*a1 = %.1f um;'
              ' SSF max neck rows vs body similarity of normal: %.3f mm' % (kq, mm(rq), sh.a1 * 1e3, mm(dev_neck)))
        # N6 / N7 (read back)
        q = RES[s]['variants']['Q67']
        p = RES[s]['variants']['RC_proportional']
        print('  N6 chainJump Q67 %.2f proportional %.2f (x%.2f); turning max N %.1f deg, Q67 %.1f deg, change %.1f deg'
              % (q['chainJump'], p['chainJump'], q['chainJump'] / p['chainJump'], math.degrees(q['turnMaxRadN']),
                 math.degrees(q['turnMaxRadM']), math.degrees(q['turnChangeMaxRad'])))
        if 'hole' in q['regionLambdaMax']:
            hs, hm = q['regionLambdaStd']['hole']['weighted'], q['regionLambdaMax']['hole']['weighted']
            print('  N7 hole ring edge stretch vs deflated: std %.3f max %.3f (%.3f LREF, max/std %.3f)' % (hs, hm, hm / LREF, hm / hs))
        # readings (N1)
        dom = sh.upper_neck_domain()
        LupN = sh.upper_neck(sh.N, dom)['length']
        for lab, sig in (('unstr', 1 / LSTD), ('+20%', SIG_20), ('Q57', SIG_Q57)):
            Dsig = frame(nm, sg.SIGMA_B, 0.98, sig).apply(nm.P)
            X = build_max(sh, nm, LREF * sig)
            r = measure(sh, X, dom)
            print('  readings %-5s sigma_neck %.4f e_core %+.3f | deflated upper neck / normal %.3f | max e_L up %+.3f main %+.3f e_W q50 %+.3f q75 %+.3f | chainJump %.2f turn max %.1f deg'
                  % (lab, sig, sig * LSTD - 1, sh.upper_neck(Dsig, dom)['length'] / LupN, r['eL_upper'], r['eL_neckMain'],
                     r['eW_upper']['q50'], r['eW_upper']['q75'], r['chainJump'], math.degrees(r['turnMaxRadM'])))
        # gas limit (N5): pressure term entirely on the delta-free table
        Ad = AN / LSTD ** 2
        c1, c2, lm, m = 0.18e6, 0.018e6, LMAX, 4.0
        T = lambda l: 2 * (c1 + c2 * l * l) * (1 - l ** -6) / (1 - min(max((l * l - 1) / (lm * lm - 1), 0), 0.999) ** m)
        Pov = lambda A, lam, Alap: T(lam) * lam / Alap
        pstd = Pov(AN, LSTD, AN)
        nfun = lambda Avol, Askin, Alap: (101325.0 + 4410.26363 * Pov(Askin, math.sqrt(Askin / Ad), Alap) / pstd) * (Avol - Ad) ** 1.5
        nstd = nfun(AN, AN, AN)
        print('  N5 gas: n_max/n_std SSF %.3f; Q67 pressure on delta-free table %.3f (%+.1f%%); earlier estimate (Laplace denominator Q67 area) %.3f (%+.1f%%); dP_max delta-free %.2f kPa'
              % (nfun(AM, AM, AM) / nstd, nfun(AQ, AM, AM) / nstd, 100 * (nfun(AQ, AM, AM) / nfun(AM, AM, AM) - 1),
                 nfun(AQ, AM, AQ) / nstd, 100 * (nfun(AQ, AM, AQ) / nfun(AM, AM, AM) - 1), 4.41026363 * Pov(AM, math.sqrt(AM / Ad), AM) / pstd))
        figs.append((sh, Q67, P20))

    fig, axes = plt.subplots(1, len(SHAPES), figsize=(3.2 * len(SHAPES), 4.2))
    for ax, (sh, Q67, P20) in zip(axes, figs):
        n = sh.outer['count']
        ids = [i for (i, j, c) in sh.ecls if c in ('body', 'ear', 'stem')]
        al = lambda X: X - X[ids].mean(0) + sh.M[ids].mean(0)
        lipsM = (sh.M[sh.lips[0]] + sh.M[sh.lips[1]]) / 2 * 1e3
        lipsQ = (al(Q67)[sh.lips[0]] + al(Q67)[sh.lips[1]]) / 2 * 1e3
        for X, col, lab in ((sh.M, '#3b7dd8', 'unstretchedEdgeLength ~0% (= SSF max)'),
                            (al(P20), '#2a9d4b', '+20% (sigma_neck 0.276)'), (al(Q67), '#d8553b', 'Q57 default +109%')):
            B = np.vstack([X[:n], X[:1]])
            ax.plot(B[:, 0] * 1e3, B[:, 1] * 1e3, color=col, lw=1.0, label=lab)
        c = (lipsM + lipsQ) / 2 - sh.ax * 25
        r = np.linalg.norm(lipsQ - lipsM) / 2 + 45
        ax.set_xlim(c[0] - r, c[0] + r)
        ax.set_ylim(c[1] - r, c[1] + r)
        ax.set_aspect('equal')
        ax.set_title(sh.shape + ' max neck (mm)', fontsize=9)
        ax.tick_params(labelsize=6)
    axes[0].legend(fontsize=5.5, loc='upper left')
    fig.tight_layout()
    fig.savefig(os.path.join(HERE, 'results/q67-readings.png'), dpi=110)


if __name__ == '__main__':
    main()
