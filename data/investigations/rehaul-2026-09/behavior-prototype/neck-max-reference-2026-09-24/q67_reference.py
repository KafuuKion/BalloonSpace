"""Task steps 2 and 3 (static part): the Q67 max reference and its gates, on the SSF (decision 274) assets.

Q67 max rule: every skin region reaches the same stretch LREF = 0.985 lambda_max relative to the deflated keyframe
(skin rest), the tied knot block excepted. With the SSF deflated map F (lower-triangular neck-frame map, section 3.3 of
the SSF design) the rule has a closed form in the same frame and with the same constants:

  F_M = NeckFrameMap(sigma_b -> S_B, sigma_neck -> LREF * sigma_neck, sigma_n -> S_B),   S_B = sqrt(rho_A) = LREF/lambda_std

On the inflatable region (u <= u_r - L_k) F_M = LREF * F + const exactly, so F_M o F^-1 = LREF * identity: every skin
point, band included, is stretched equibiaxially by LREF relative to the deflated rest. The knot block (u >= u_r) keeps
the body similarity S_B about the lip centre, exactly as the SSF max (decision 1), so 269 maps it back to ~normal.
Between them the ramp [u_r - L_k, u_r] is the same smoothstep ramp the deflated map already uses (sigma_z).
Holes: the neck displacement Delta = F_M(x) - A_body(x) (A_body = the similarity F_M applies to the body) is added to
the SSF source-flow max, M67 = M_SSF + Delta; for hole-free shapes M_SSF is itself the body similarity, so M67 = F_M + t.

Also builds the red controls and checks C1 (triangle orientation on the N->M67 chord, exact quadratic minimum),
C3-lite (no boundary self-intersection at 65 fills of N->M67), area and gas-limit effects, 269 normalization.
Writes results/q67.json; stdout is results/q67.txt.
"""
import json
import math
import os

import numpy as np

from neckref import SHAPES, LREF, LSTD, S_BODY, Shape, mm, LEGACY
import ssf_generator as sg  # noqa: E402  (path set by neckref)

OUT = os.path.join(os.path.dirname(__file__), 'results')
SB = math.sqrt(sg.RHO_A)
assert abs(SB - S_BODY) < 1e-12


def frame(nm, sigma_b, sigma_n, sigma_neck, Lk_factor=1.0):
    p = sg.DEFAULTS
    return sg.NeckFrameMap(nm, p['beta_J'], p['Lb_factor'], sigma_b, sigma_n, sigma_neck, p['frame'], Lk_factor,
                           p['flank_rule'], p['knot_ramp'])


def body_affine(fm, X):
    """The similarity (translation + S_B) that fm applies to the body rows u <= u_J - L_b."""
    u0 = fm.uJ - fm.Lb - 0.01
    C = float(fm.h(np.array([u0]))[0] - fm.sb * u0)
    R = X - fm.O
    u, w = R @ fm.nm.ax, R @ fm.nm.pp
    return fm.O + (fm.sb * u + C)[:, None] * fm.nm.ax + (fm.sb * w)[:, None] * fm.nm.pp


def build_max(sh, nm, sigma_neck_M, sigma_n_M=SB, Lk_factor=1.0):
    fM = frame(nm, SB, sigma_n_M, sigma_neck_M, Lk_factor)
    Nb = nm.P
    delta = fM.apply(Nb) - body_affine(fM, Nb)
    return sh.M + delta


def tri_min_ratio(sh, A, B):
    """min over triangles and t in [0,1] of signed area on the chord A->B divided by its area at A (C1, exact)."""
    XA, XB = sh.full(A), sh.full(B)
    T = sh.tris
    def parts(X):
        a, b, c = X[T[:, 0]], X[T[:, 1]], X[T[:, 2]]
        return b - a, c - a
    uA, vA = parts(XA)
    uB, vB = parts(XB)
    du, dv = uB - uA, vB - vA
    cr = lambda p, q: p[:, 0] * q[:, 1] - p[:, 1] * q[:, 0]
    c0 = cr(uA, vA)
    c1 = cr(uA, dv) + cr(du, vA)
    c2 = cr(du, dv)
    vals = [c0, c0 + c1 + c2]
    with np.errstate(divide='ignore', invalid='ignore'):
        ts = np.where(np.abs(c2) > 0, -c1 / (2 * c2), -1)
    inside = (ts > 0) & (ts < 1)
    vals.append(np.where(inside, c0 + c1 * ts + c2 * ts * ts, c0))
    m = np.min(np.vstack(vals), axis=0)
    return float(np.min(m / c0))


def seg_cross_count(sh, X):
    E = [(i, j) for (i, j, c) in sh.ecls]
    P = np.array([X[i] for i, j in E])
    Q = np.array([X[j] for i, j in E])
    n = len(E)
    cnt = 0
    for a in range(n):
        ia, ja = E[a]
        p, r = P[a], Q[a] - P[a]
        q, s = P[a + 1:], Q[a + 1:] - P[a + 1:]
        rxs = r[0] * s[:, 1] - r[1] * s[:, 0]
        qp = q - p
        t = (qp[:, 0] * s[:, 1] - qp[:, 1] * s[:, 0]) / np.where(rxs == 0, 1, rxs)
        u = (qp[:, 0] * r[1] - qp[:, 1] * r[0]) / np.where(rxs == 0, 1, rxs)
        share = np.array([len({ia, ja} & {E[b][0], E[b][1]}) > 0 for b in range(a + 1, n)], dtype=bool)
        hit = (rxs != 0) & (t > 1e-9) & (t < 1 - 1e-9) & (u > 1e-9) & (u < 1 - 1e-9) & ~share
        cnt += int(hit.sum())
    return cnt


def chord_crossings(sh, A, B, samples=65):
    return sum(seg_cross_count(sh, (1 - t) * A + t * B) for t in np.linspace(0, 1, samples))


def neck_chain_jump(sh, X):
    """Largest ratio between the D-relative stretch of consecutive outer edges along the root->shoulder chains and the
    collar (a hard fold or flare shows up as a jump); tail edges excluded."""
    n = sh.outer['count']
    lam = {}
    for (i, j, c) in sh.ecls:
        lam[(i, j)] = (np.linalg.norm(X[j] - X[i]) / np.linalg.norm(sh.D[j] - sh.D[i]), c)
    worst = 1.0
    for start, step in ((sh.knot[0], -1), (sh.knot[1], +1)):
        prev = None
        v = start
        for _ in range(12):
            w = (v + step) % n
            key = (v, w) if (v, w) in lam else (w, v)
            l, c = lam[key]
            if prev is not None:
                worst = max(worst, l / prev if l > prev else prev / l)
            prev = l
            v = w
    return worst


def measure(sh, X, dom):
    rM = sh.edge_stretch(X, sh.D)
    rN = sh.edge_stretch(sh.N, sh.D)
    skin = [c for c in ('body', 'ear', 'stem', 'band', 'neck', 'hole') if c in rM]
    dev = {c: max(abs(rM[c]['min'] / LREF - 1), abs(rM[c]['max'] / LREF - 1)) for c in skin}
    dev_w = {c: rM[c]['weighted'] / LREF - 1 for c in skin}
    sBody, rms, _ = sh.body_similarity(sh.N, X)
    nmN, nmX = sh.neck_main(sh.N), sh.neck_main(X)
    unN, unX = sh.upper_neck(sh.N, dom), sh.upper_neck(X, dom)
    eL_main = nmX['C'][8] / nmN['C'][8] / sBody - 1
    eW_main = {j: nmX['W'][j] / nmN['W'][j] / sBody - 1 for j in (2, 3, 4, 5, 6, 8)}
    eL_up = unX['length'] / unN['length'] / sBody - 1
    eW_up = {q: unX['widths'][q] / unN['widths'][q] / sBody - 1 for q in unN['widths']}
    tN, tX = sh.tail_size(sh.N), sh.tail_size(X)
    tri = sh.tri_area_stretch(X, sh.D)
    triDev = {c: tri[c]['weighted'] / LREF - 1 for c in tri}
    triDevMax = {c: max(abs(tri[c]['min'] / LREF - 1), abs(tri[c]['max'] / LREF - 1)) for c in tri}
    thN, thX = sh.turning(sh.N), sh.turning(X)
    tie4 = {sh.lips[0], sh.lips[1], sh.knot[0], sh.knot[1]}
    nv = sorted((sh.neckv | {i for (i, j, c) in sh.ecls if c in ('band', 'ramp')} | {j for (i, j, c) in sh.ecls if c in ('band', 'ramp')}) - tie4)
    turnMaxN, turnMaxX = float(np.max(np.abs(thN[nv]))), float(np.max(np.abs(thX[nv])))
    turnChange = float(np.max(np.abs(thX[nv] - thN[nv])))
    ids = sorted({i for (i, j, c) in sh.ecls if c in ('body', 'ear', 'stem')})
    ca, cb, k = sh.body_similarity(sh.N, X)[2]
    z = sh.N[ids] - ca
    pred = cb + np.c_[(k * (z[:, 0] + 1j * z[:, 1])).real, (k * (z[:, 0] + 1j * z[:, 1])).imag]
    bodyMaxDev = float(np.max(np.linalg.norm(pred - X[ids], axis=1)))
    wu = [unX['widths'][q] for q in ('root', 'q25', 'q50', 'q75', 'shoulder')]
    waist = min(wu[i + 1] / wu[i] for i in range(4))
    AN, AX, AS = sh.net_area(sh.N), sh.net_area(X), sh.net_area(sh.M)
    # 269 normalisation at f = 1: global factor sqrt(A_N / A_raw) vs body factor 1/S_B
    g = math.sqrt(AN / AX)
    return dict(
        regionLambdaMax={c: rM[c] for c in rM}, regionLambdaStd={c: rN[c] for c in rN},
        skinDevFromLREF=dev, skinWeightedDevFromLREF=dev_w,
        bodyScale=sBody, bodyRmsMm=mm(rms),
        eL_neckMain=eL_main, eW_neckMain=eW_main, eL_upper=eL_up, eW_upper=eW_up,
        upperLenMm=dict(N=mm(unN['length']), M=mm(unX['length'])),
        C8Mm=dict(N=mm(nmN['C'][8]), M=mm(nmX['C'][8])),
        flare=(eW_up['root'] + 1) / (eW_up['q50'] + 1) if eW_up['q50'] > -1 else None,
        flareGrowthRatio=(unX['widths']['root'] / unN['widths']['root'] - 1) / max(unX['widths']['q50'] / unN['widths']['q50'] - 1, 1e-12),
        tailRatio=dict(lip=tX['lip'] / tN['lip'], knot=tX['knot'] / tN['knot'], axial=tX['axial'] / tN['axial']),
        tailRatioMat269Global=dict(lip=g * tX['lip'] / tN['lip'], knot=g * tX['knot'] / tN['knot']),
        bodyScaleMat269Global=g * sBody,
        areaRatioVsSSFMax=AX / AS, areaRatioVsNormal=AX / AN,
        chainJump=neck_chain_jump(sh, X),
        triStretch=tri, triDevFromLREF=triDev, triDevMaxFromLREF=triDevMax,
        turnMaxRadN=turnMaxN, turnMaxRadM=turnMaxX, turnChangeMaxRad=turnChange,
        bodyMaxDevMm=mm(bodyMaxDev), upperNeckWidthMinStepRatio=waist,
        c1MinAreaRatio=tri_min_ratio(sh, sh.N, X),
        c3Crossings=chord_crossings(sh, sh.N, X),
    )


def gas_limit(sh, X):
    """Effect on P3-M limit moles with the 1.x blob law V = c (A - A_defl)^1.5 and A_defl = A_std / lambda_std^2
    (1.x derives lambda_std = sqrt(A_std / A_defl)); two readings of lambda(1): whole-chamber sqrt(A/A_defl) (P3-M today)
    and body-only (proposed)."""
    AN, AS, AX = sh.net_area(sh.N), sh.net_area(sh.M), sh.net_area(X)
    Ad = AN / LSTD ** 2
    law = dict(c1=0.18e6, c2=0.018e6, lm=LSTD * 0 + 5.805714285714285, m=4.0)

    def T(l):
        x = min(max((l * l - 1) / (law['lm'] ** 2 - 1), 0), 0.999)
        return 2 * (law['c1'] + law['c2'] * l * l) * (1 - l ** -6) / (1 - x ** law['m'])

    def P_over(A, lam=None):
        lam = math.sqrt(A / Ad) if lam is None else lam
        return T(lam) * lam / A           # up to the constant thickness * l0 factor (cancels in ratios)

    pstd = P_over(AN)
    V = lambda A: (A - Ad) ** 1.5
    penv = 101325.0
    dp_std = 4410.26363                  # round standard overpressure (P3-D1 GS9), scales the membrane term
    def n(A, lam=None):
        return (penv + dp_std * P_over(A, lam) / pstd) * V(A)
    n_std = n(AN)
    return dict(lambda1_SSF=math.sqrt(AS / Ad), lambda1_Q67_wholeChamber=math.sqrt(AX / Ad),
                nmax_over_nstd_SSF=n(AS) / n_std,
                nmax_over_nstd_Q67_wholeChamberLambda=n(AX) / n_std,
                nmax_over_nstd_Q67_bodyLambda=n(AX, math.sqrt(AS / Ad)) / n_std,
                dp_max_kPa_SSF=dp_std * P_over(AS) / pstd / 1e3,
                dp_max_kPa_Q67_wholeChamberLambda=dp_std * P_over(AX) / pstd / 1e3)


def main():
    res = {}
    print('Q67 max reference on SSF assets. LREF=%.4f, S_B=%.5f, sigma_neck=%.4f -> neck max/normal %.4f, relative to body %+.3f'
          % (LREF, SB, sg.SIGMA_NECK, LREF * sg.SIGMA_NECK, LREF * sg.SIGMA_NECK / SB - 1))
    for s in SHAPES:
        sh = Shape(s, 'ssf')
        nm = sg.NormalInput(os.path.join(LEGACY, s + '.balloonmesh'))
        F = frame(nm, sg.SIGMA_B, 0.98, sg.SIGMA_NECK)
        dcheck = float(np.max(np.abs(F.apply(nm.P) - sh.D)))
        dom = sh.upper_neck_domain()
        variants = {
            'Q67': build_max(sh, nm, LREF * sg.SIGMA_NECK),
            'RC_proportional': sh.M.copy(),
            'RC_neckCap0.8': build_max(sh, nm, 0.8 * LREF * sg.SIGMA_NECK),
            'RC_old2.13_plus20': build_max(sh, nm, 1.2 * SB),
            'RC_knotInflated': build_max(sh, nm, LREF * sg.SIGMA_NECK, sigma_n_M=LREF * 0.98),
            'RC_noRamp': build_max(sh, nm, LREF * sg.SIGMA_NECK, Lk_factor=0.05),
        }
        res[s] = dict(deflatedMapCheck=dcheck, variants={})
        print('\n=== %s  (F(N) vs generated deflated max diff %.2e m; upper-neck shoulder %.2f mm)' % (s, dcheck, mm(dom['shoulderS'])))
        print('  variant             triλ/LREF-1: body  band  neck  ramp  tie | edge neck/LREF | eL_main eL_up  eW_up q50  q75 | rootGrowth/q50 minStep | turnMax N->M deg | knot M/N mat269 | bodyRms/max mm | area/SSF C1min C3')
        for name, X in variants.items():
            r = measure(sh, X, dom)
            r['gas'] = gas_limit(sh, X)
            res[s]['variants'][name] = r
            dv = r['skinDevFromLREF']
            td = r['triDevFromLREF']
            print('  %-19s  %+6.3f %+6.3f %+6.3f %+6.3f %+6.3f |   %5.3f        | %+6.3f %+6.3f  %+6.3f %+6.3f |   %5.2f     %5.3f  |  %5.1f -> %5.1f   |  %5.3f  %5.3f  | %5.2f / %5.2f  | %6.4f %5.3f %2d'
                  % (name, td.get('body', float('nan')), td.get('band', float('nan')), td.get('neck', float('nan')),
                     td.get('ramp', float('nan')), td.get('tie', float('nan')),
                     r['regionLambdaMax']['neck']['weighted'] / LREF, r['eL_neckMain'], r['eL_upper'],
                     r['eW_upper']['q50'], r['eW_upper']['q75'], r['flareGrowthRatio'], r['upperNeckWidthMinStepRatio'],
                     math.degrees(r['turnMaxRadN']), math.degrees(r['turnMaxRadM']),
                     r['tailRatio']['knot'], r['tailRatioMat269Global']['knot'], r['bodyRmsMm'], r['bodyMaxDevMm'],
                     r['areaRatioVsSSFMax'], r['c1MinAreaRatio'], r['c3Crossings']))
        g = res[s]['variants']['Q67']['gas']
        q = res[s]['variants']['Q67']
        print('  Q67 detail: upper neck L N/M %.1f/%.1f mm, C8 N/M %.1f/%.1f mm, collar λ max %.2f, ears/stems dev %s, 269 global body scale %.4f'
              % (q['upperLenMm']['N'], q['upperLenMm']['M'], q['C8Mm']['N'], q['C8Mm']['M'],
                 q['regionLambdaMax']['collar']['max'], {c: round(v, 4) for c, v in q['skinDevFromLREF'].items() if c in ('ear', 'stem', 'hole')},
                 q['bodyScaleMat269Global']))
        print('  gas limit: λ(1) SSF %.4f -> Q67 whole-chamber %.4f; n_max/n_std SSF %.3f, Q67 whole-chamber λ %.3f, Q67 body λ %.3f; ΔP_max SSF %.1f kPa -> whole-chamber %.1f kPa'
              % (g['lambda1_SSF'], g['lambda1_Q67_wholeChamber'], g['nmax_over_nstd_SSF'], g['nmax_over_nstd_Q67_wholeChamberLambda'],
                 g['nmax_over_nstd_Q67_bodyLambda'], g['dp_max_kPa_SSF'], g['dp_max_kPa_Q67_wholeChamberLambda']))
        # write the Q67 max boundary for the figure / later tools
        res[s]['Q67maxBoundary'] = variants['Q67'].tolist()
    with open(os.path.join(OUT, 'q67.json'), 'w') as f:
        json.dump(res, f, default=float)


if __name__ == '__main__':
    main()
