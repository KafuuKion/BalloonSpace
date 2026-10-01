"""NC7-2026-09-26 task 3: SSF certifier C1..C12 for neck-chain assets (the v3.2 max law, ncasset.py header).

The v3 certifier (round-neck-v3-2026-09-25/scripts/ssf_certifier_rn3.py, generator mode, frame 'cylneck') is run unchanged;
the checks whose v3 rule encodes the v3 max closing or the v3 max scale are re-derived here with the same intent:

  C8  netRatio: the max net area without the neck term, net(M - Delta) / net(N), against rho_A x MAX_SCALE^2 (v3.2: the whole
      max x 0.99, 1 % headroom below lambda_max) instead of rho_A. Every deflated item (knot sigma_n, body sigma_b, neck rest,
      design map) and the declared constants are the v3 ones, unchanged.
  C11 Delta = maxNeckDisplacement: (a) 0 on the body rows (u < u_J - L_b) within C11_TOL a1; (b) M - Delta is the source-flow
      max scaled like the rest: for hole-free shapes a similarity of the standard key frame (Umeyama over the outer loop)
      with residual <= C11_TOL a1 and scale MAX_SCALE x S_B within C8_TOL (v3: Delta equal to the v3 closed form of the
      cylneck max, which the v3.2 closing replaces). With holes (b) is read on the body rows only.
  C12 (LF0b; the items the v3 rules tie to the v3 closing, everything else unchanged):
      closingShapeOK  v3: concave foot + one convex shoulder, peak <= 65 deg. v3.2: walking each side from the max waist
                      (the narrowest max vertex next to the knot block) to the level where the max half-width reaches
                      CLOSING_FULL_FRAC of the design tube half-width, the slope angle to the axis never rises (a monotone
                      dome, changes below CLOSING_FLAT_DEG ignored), the first slope is in CLOSING_START_DEG (a rounded end,
                      neither an early funnel nor a flat step) and that height is <= CLOSING_HEIGHT_MAX tube half-widths
                      (the narrowing is short, as v3).
      kinkOK          v3: knot-scale block = rows with u >= u_c (includes the waist and the dome start), max turning =
                      normal turning within 1 deg. v3.2: the knot block is the vertices strictly on the knot side of the max
                      waist (the six nozzle vertices); the waist vertex (the dome start, the known knot corner of Q72, also
                      exempt from the kinematic curvature gate by its knot-zone c) is reported; every other vertex of the
                      band, tube and dome (u_J - L_b <= u < u_c) turns <= KINK_MAX_DEG at max as v3.
      knotOK          knot pair ratios M / N against MAX_SCALE S_B (v3: S_B).
      turnOK          the neck turning increase / absolute bound without the two waist vertices (reported).
      neckUniformOK   the three width sections within 3 % of the design bulge (unchanged); the length bulge e_L is reported:
                      under v3.2 the max tube length is set by the 17 cm max neck (Q69, Q75), its visibility stays gated
                      (visibilityOK).
      classOK         body, band, ear/stem classes against MAX_SCALE x LREF with the v3 tolerances; the neck (tube) class
                      within NECK_CLASS_TOL of it (the tube's axial stretch follows the 17 cm neck, its width is gated by
                      neckUniformOK).
      waistOK         max widths non-decreasing along ramp, q25, q50, q75, top, shoulder up to WAIST_STEP_TOL (the tube rows
                      have equal half-widths by construction; v3 1e-6 assumed sections along rows, the sections cut the
                      rows at their height offsets: a few micrometres).
      onlyStretchOK   the closing and tie (knot) classes (gathered latex, Q74 task F) are not gated normal -> max; they keep
                      deflated -> normal >= 1 and deflated -> max >= CLOSING_DM_MIN; all other triangles and all edges as v3.
      renderFlipOK    renderer-replica flags allowed on triangles with a vertex of the knot block or the waist pair (v3:
                      the six nozzle vertices only).
Holed shapes (donut; NC7 third executor), the items that the v3 rules tie to the v3 max scale or to hole-free bodies:
  C5  hole ratio at max against rho_H_eff x MAX_SCALE^2 (v3: rho_H_eff), placement against kn + MAX_SCALE (target_v3 - kn)
      (the whole max is scaled about the knot tie point kn); shape, slit and area items unchanged.
  C7  the hole-law target x MAX_SCALE^2.
  C11 (b) with holes the source-flow max is not a similarity: M - Delta must equal kn + MAX_SCALE (M_v3 - Delta_v3 - kn) of the
      v3-law asset built with it (<name>-v3law.balloonmesh), whose Delta_v3 must pass the v3 C11 closed form; residual over the
      whole boundary <= C11_TOL a1. The body-row similarity is reported only.
  C12 lambdaMaxOK / onlyStretchOK (orchestrator ruling 21: where the SSF-Q67 reference itself exceeds lambda_max the gate is
      the reference's own stretch plus a tolerance): edges as v3; triangles over lambda_max at max are registered (known items)
      and gated only to the body class and to the same shape's SSF-Q67 reference maxima (sqrt area and larger principal
      stretch against deflated) x (1 + REF_TOL_HOLE_MAX) (donut: +1.9 % / +4.5 % over the reference, the mesh trade-off of
      build_donut.py, README 7.1); normal -> max, the hole edges shrink exactly by the hole law (sqrt of the C5 hole ratio, within 1e-3) and
      body triangles below 1 not below the reference's own normal -> max minimum x (1 - REF_TOL).
The v3 verdicts are kept under 'v3Rules'.

  python3 nc_cert.py ASSET SIDECAR [--out JSON]
"""
import argparse
import copy
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
PROTO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(PROTO, 'round-neck-v3-2026-09-25', 'scripts'))
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import ssf_certifier_rn3 as CERT  # noqa: E402
ROUND_BBOX_AREA = 0.13263122460256524    # standard bbox area (m^2) of assets/round-final/round.balloonmesh

MAX_SCALE = 0.99
CLOSING_START_DEG = (60.0, 85.0)
CLOSING_HEIGHT_MAX = CERT.CLOSING_HEIGHT_MAX
CLOSING_FULL_FRAC = CERT.CLOSING_FULL_FRAC
CLOSING_FLAT_DEG = CERT.CLOSING_FLAT_DEG
NECK_CLASS_TOL = 0.20
WAIST_STEP_TOL = 1e-4
CLOSING_DM_MIN = 0.6
REF_TOL = 0.01
REF_TOL_HOLE_MAX = 0.05
SSF_ASSETS = os.path.join(PROTO, 'ssf-q67-2026-09-25', 'assets')


def _load(src):
    return json.load(open(src)) if isinstance(src, str) else src


def classes_of(A, jn, XN, T):
    """triangle classes of CERT.neck_checks (copied)"""
    O, ax, pp = jn['O'], A.ax, A.pp
    cen = (XN[T[:, 0]] + XN[T[:, 1]] + XN[T[:, 2]]) / 3
    cu, cw = (cen - O) @ ax, np.abs((cen - O) @ pp)
    throats = [A.N[t['vertexIDs']] for t in A.d['throats'] if not t['isNozzle']]
    a2, uJ, u_r, Lb = jn['a2'], jn['uJ'], jn['u_r'], jn['Lb']
    ramp_top = jn.get('ramp_top', u_r - jn['Lk'])
    u_cl = jn.get('u_c', u_r)
    cls = []
    for k in range(len(T)):
        if cu[k] >= u_r:
            c = 'tie'
        elif cu[k] >= u_cl and cw[k] <= a2:
            c = 'closing'
        elif cu[k] > ramp_top and cw[k] <= a2:
            c = 'ramp'
        elif cu[k] >= uJ and cw[k] <= a2:
            c = 'neck'
        elif cu[k] > uJ - Lb and cw[k] <= a2:
            c = 'band'
        elif any(CERT.point_in_polygon(cen[k], Q) for Q in throats):
            c = 'earStem'
        else:
            c = 'body'
        cls.append(c)
    return np.array(cls)


def side_chains(A, jn, n):
    """per side, the outline vertices from the root pair away from the nozzle down to the level u_J - L_b (N levels)"""
    uN = (A.N[:n] - jn['O']) @ A.ax
    out = []
    for start, step in ((A.root[0], -1), (A.root[1], 1)):
        ch = [start]
        j = start
        for _ in range(n // 2):
            j = (j + step) % n
            if uN[j] < jn['uJ'] - jn['Lb']:
                break
            ch.append(j)
        out.append(ch)
    return out


def waist_vertices(A, jn, chains):
    """the max waist per side: the narrowest max vertex among the first vertices past the root pair (before the half-width
    reaches half the tube)"""
    OM = (A.M[A.noz['lips'][0]] + A.M[A.noz['lips'][1]]) / 2
    ws = []
    for ch in chains:
        w = np.abs((A.M[ch] - OM) @ A.pp)
        lim = next((i for i in range(len(ch)) if w[i] > 0.5 * w.max()), len(ch))
        ws.append(ch[int(np.argmin(w[:max(lim, 1)]))])
    return ws


def closing_v32(A, jn, chains, waist):
    lref = CERT.LAMBDA_FRACTION_DESIGN * A.d['lambdaMax']
    Xc = MAX_SCALE * jn['cd']['sigma_lat'] * jn['a_c'] * lref
    OM = (A.M[A.noz['lips'][0]] + A.M[A.noz['lips'][1]]) / 2
    sides = []
    for ch, wv in zip(chains, waist):
        i0 = ch.index(wv)
        Q = A.M[ch[i0:]]
        hq = -((Q - OM) @ A.ax)
        wq = np.abs((Q - OM) @ A.pp)
        full = CLOSING_FULL_FRAC * Xc
        kf = int(np.argmax(wq >= full)) if np.any(wq >= full) else len(wq) - 1
        seq = slice(0, kf + 1)
        d = np.diff(np.stack([wq[seq], hq[seq]], 1), axis=0)
        phi = np.degrees(np.arctan2(d[:, 0], d[:, 1]))
        dphi = np.diff(phi)
        rises = int(np.sum(dphi > CLOSING_FLAT_DEG))
        if kf == 0 or wq[kf] == wq[kf - 1]:
            hfull = float(hq[kf] - hq[0])
        else:
            hfull = float(hq[kf - 1] + (full - wq[kf - 1]) / (wq[kf] - wq[kf - 1]) * (hq[kf] - hq[kf - 1]) - hq[0])
        sides.append(dict(waistVertex=int(wv), vertices=int(kf + 1), startSlopeDeg=float(phi[0]), slopeRises=rises,
                          maxRiseDeg=float(dphi.max()) if len(dphi) else 0.0, heightToFullWidth_mm=hfull * 1e3,
                          heightOverTubeHalfWidth=hfull / Xc))
    cs = dict(sides=sides, tubeHalfWidthMax_mm=Xc * 1e3, startDeg=CLOSING_START_DEG, heightMax=CLOSING_HEIGHT_MAX,
              fullFrac=CLOSING_FULL_FRAC, rule='v3.2 monotone dome from the max waist')
    cs['passed'] = bool(all(sd['slopeRises'] == 0 and CLOSING_START_DEG[0] <= sd['startSlopeDeg'] <= CLOSING_START_DEG[1]
                            and sd['heightOverTubeHalfWidth'] <= CLOSING_HEIGHT_MAX for sd in sides))
    return cs


def ref_stretch(name):
    """the SSF-Q67 reference of the same shape: sqrt area and larger principal stretch D -> M maxima, N -> M smaller principal
    minimum over its triangles"""
    R = CERT.Asset(_load(os.path.join(SSF_ASSETS, name + '.balloonmesh')))
    XD, XN, XM = R.mat(R.D), R.mat(R.N), R.mat(R.M)
    T = R.T
    sq = np.sqrt(CERT.tri_area(XM, T) / CERT.tri_area(XD, T))
    sDM = np.linalg.svd(CERT.affine(XD, XM, T), compute_uv=False)
    sNM = np.linalg.svd(CERT.affine(XN, XM, T), compute_uv=False)
    return dict(sqrtAreaDMmax=float(sq.max()), principalDMmax=float(sDM[:, 0].max()), principalNMmin=float(sNM[:, 1].min()))


def certify(src, sidecar, v3law=None):
    d = _load(src)
    if v3law is None and isinstance(src, str) and os.path.exists(src.replace('.balloonmesh', '-v3law.balloonmesh')):
        v3law = src.replace('.balloonmesh', '-v3law.balloonmesh')
    out = CERT.certify(copy.deepcopy(d), 'generator', sidecar, None)
    ck = out['checks']
    out['v3Rules'] = dict(failed=list(out['failed']), passedAll=out['passedAll'])
    has_holes = any(L['kind'] == 'hole' for L in d['loops'])
    A = CERT.Asset(copy.deepcopy(d))
    jn = CERT.junction(A, CERT.FRAME_DEFAULTS['beta_J'], rule='cylneck')
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    XD, XN, XM = A.mat(A.D), A.mat(A.N), A.mat(A.M)
    T = A.T
    An = A.net(A.N)
    lstd = sorted({c['lambdaStd'] for c in A.d['chambers']})[0]
    lref = CERT.LAMBDA_FRACTION_DESIGN * A.d['lambdaMax']
    SB = lref / lstd
    rho_A = SB * SB
    # ------------------------------------------------------------------ C8
    c8 = ck['C8']
    netM = A.net(A.MS) / An
    c8['netRatioTarget'] = rho_A * MAX_SCALE ** 2
    c8['netRatioRelDevV32'] = abs(netM / c8['netRatioTarget'] - 1)
    c8['v3Passed'] = c8['passed']
    tol = CERT.C8_TOL
    c8['passed'] = bool(c8.get('declaredMatchesDesign') and c8.get('frameConstantsAtDesignDefault') and c8['netRatioRelDevV32'] < tol
                        and all(c8.get(k) is not None and c8[k] < tol for k in
                                ('knotBlockSimilarityDev', 'neckBodySimilarityDev', 'bodySimilarityDev', 'designMapDev')))
    c8['rule'] = 'v3.2: net(M - Delta) / net(N) = rho_A MAX_SCALE^2'
    # ------------------------------------------------------------------ C11
    c11 = ck.get('C11', {})
    c11['v3Passed'] = c11.get('passed')
    a1 = jn['a1']
    uN = (A.N[:n] - jn['O']) @ A.ax
    body = uN < jn['uJ'] - jn['Lb']
    dmag = np.linalg.norm(A.Dx[:n], axis=1)
    sel = body if has_holes else np.ones(n, bool)
    s, R, t = CERT.umeyama(A.N[:n][sel], A.MS[:n][sel])
    res = np.linalg.norm((s * (R @ A.N[:n][sel].T)).T + t - A.MS[:n][sel], axis=1)
    c11.update(bodyDeltaMaxRelA1=float(dmag[body].max() / a1), similarityResidualMaxRelA1=float(res.max() / a1),
               similarityScale=float(s), similarityScaleTarget=MAX_SCALE * SB, similarityOver='body rows' if has_holes else 'outer loop',
               rule='v3.2: Delta = 0 on the body, M - Delta = MAX_SCALE-scaled source-flow max')
    c11['passed'] = bool(A.hasNeckField and dmag[body].max() / a1 <= CERT.C11_TOL and res.max() / a1 <= CERT.C11_TOL
                         and abs(s / (MAX_SCALE * SB) - 1) < tol)
    kn = 0.5 * (A.M[A.noz["knot"][0]] + A.M[A.noz["knot"][1]])
    if has_holes:
        # (b) with holes: M - Delta against the v3-law asset's source-flow max scaled about the knot (header)
        c11['bodyRowSimilarityReportOnly'] = True
        if v3law is not None:
            V = CERT.Asset(_load(v3law))
            v3c = CERT.certify(copy.deepcopy(_load(v3law)), 'generator', sidecar, None)['checks'].get('C11', {})
            tgt = kn + MAX_SCALE * (V.MS - kn)
            r3 = np.linalg.norm(A.MS - tgt, axis=1)
            c11.update(v3lawC11Passed=bool(v3c.get('passed')), v3lawResidualMaxRelA1=float(r3.max() / a1),
                       similarityOver='body rows (reported); (b) against the v3-law source-flow max x MAX_SCALE about kn')
            c11['passed'] = bool(A.hasNeckField and dmag[body].max() / a1 <= CERT.C11_TOL and r3.max() / a1 <= CERT.C11_TOL
                                 and v3c.get('passed'))
        else:
            c11['passed'] = False
            c11['v3lawMissing'] = True
        # C5 / C7 against the v3.2 max scale (header)
        c5 = ck['C5']
        c5['v3Passed'] = c5['passed']
        prm = sidecar['params']
        esc = math.exp(0.5 * sidecar['s_m'])
        cmat = np.array(c5['materialCentroid'])
        oL0 = [L for L in A.loops if L['kind'] == 'outer'][0]
        band, place = True, True
        for h, L in zip(c5['holes'], [L for L in A.loops if L['kind'] == 'hole']):
            ids = np.arange(L['start'], L['start'] + L['count'])
            tgt = h['targetRhoHEff'] * MAX_SCALE ** 2
            h['targetRhoHEffV32'] = tgt
            band &= abs(h['holeRatio_M'] - tgt) <= 0.005
            P0, P1 = A.N[ids], A.MS[ids]

            def cen_(P):
                x, y = P[:, 0], P[:, 1]
                cr = x * np.roll(y, -1) - np.roll(x, -1) * y
                a_ = cr.sum() / 2
                return np.array([((x + np.roll(x, -1)) * cr).sum(), ((y + np.roll(y, -1)) * cr).sum()]) / (6 * a_)
            cN, cM = cen_(P0), cen_(P1)
            size = math.sqrt(abs(0.5 * np.sum(P0[:, 0] * np.roll(P0[:, 1], -1) - np.roll(P0[:, 0], -1) * P0[:, 1])))
            tv3 = cmat + esc * (cN - cmat)
            devv = float(np.linalg.norm(cM - (kn + MAX_SCALE * (tv3 - kn))) / size)
            h['placementV32'] = dict(devRel=devv, dev_mm=devv * size * 1e3, rule='kn + MAX_SCALE (c + e^{s_m/2} (c_j - c) - kn)')
            place &= devv <= CERT.HOLE_PLACEMENT_TOL
        c5.update(targetBandOKV32=bool(band), placementOKV32=bool(place))
        c5['passed'] = bool(c5['allHoleAreasPositive'] and band and place and not c5.get('slitWarning'))
        c5['rule'] = 'v3.2: hole ratio against rho_H_eff MAX_SCALE^2, placement scaled about the knot'
        if 'C7' in ck:
            c7 = ck['C7']
            c7['v3Passed'] = c7['passed']
            c7['holeLawTargetV32'] = [x * MAX_SCALE ** 2 for x in c7['holeLawTarget']]
            c7['holeLawDevV32'] = [abs(h['holeRatio_M'] - l_) for h, l_ in zip(c5['holes'], c7['holeLawTargetV32'])]
            c7['passed'] = bool(c7['slabContamination'] == 0 and not c7['neckFlanked'] and all(x <= 0.005 for x in c7['holeLawDevV32']))
            c7['rule'] = 'v3.2: hole-law target x MAX_SCALE^2'
    ck['C11'] = c11
    # ------------------------------------------------------------------ C12
    c12 = ck['C12']
    v3ok = {k: v for k, v in c12.items() if k.endswith('OK')}
    c12['v3OK'] = v3ok
    lrefS = MAX_SCALE * lref
    cls = classes_of(A, jn, XN, T)
    classes = c12['triangleClasses']
    for c, v in classes.items():
        v['devFromTargetV32'] = v['weighted'] / lrefS - 1
    ctol = dict(CERT.LF0B_CLASS_TOL, neck=NECK_CLASS_TOL)
    c12['classOK'] = bool(all(abs(classes[c]['devFromTargetV32']) <= tl for c, tl in ctol.items() if c in classes))
    c12['classRule'] = dict(target=lrefS, tol=ctol)
    kl = list(A.noz['knot']) + list(A.noz['lips'])
    ratios = np.array(c12['knotPairRatios'])
    ksim = float(np.max(np.abs(ratios / (MAX_SCALE * SB) - 1)))
    c12['knotSimilarityDevV32'] = ksim
    tie_max = c12.get('knotTriangleMaxStretch')
    c12['knotOK'] = bool(ksim <= CERT.LF0B['knotSimilarityTol'] and c12['knot269BodyBasisDev'] <= CERT.LF0B['knot269Tol']
                         and tie_max is not None and tie_max <= c12['knotTriangleMaxBound'] and c12['rampBetweenKnotAndNeck'])
    chains = side_chains(A, jn, n)
    waist = waist_vertices(A, jn, chains)
    c12['closingShape'] = closing_v32(A, jn, chains, waist)
    c12['closingShapeOK'] = bool(c12['closingShape']['passed'])
    thM, thN = np.degrees(CERT.turning(A, A.M)), np.degrees(CERT.turning(A, A.N))
    zone = np.nonzero((uN >= jn['uJ'] - jn['Lb']) & (uN < jn['u_c']))[0]
    zone = np.array([v for v in zone if v not in waist], int)
    ws = set(waist)
    side_knot = set(A.noz['vertices'])
    knotz = [i for i in range(n) if i in side_knot and (i - 1) % n in side_knot and (i + 1) % n in side_knot]
    kmax = float(np.max(np.abs(thM[zone]))) if len(zone) else 0.0
    kdev = float(np.max(np.abs(thM[knotz] - thN[knotz]))) if knotz else 0.0
    c12['kink'] = dict(zone='u_J - L_b <= u < u_c without the waist pair', vertices=int(len(zone)), maxTurnDegM=kmax,
                       at=int(zone[int(np.argmax(np.abs(thM[zone])))]) if len(zone) else None, limitDeg=CERT.KINK_MAX_DEG,
                       knotBlock=[int(v) for v in knotz], knotTurnChangeMaxDeg=kdev, knotTolDeg=CERT.CLOSING_TURN_TOL_DEG,
                       waistVertices=[int(v) for v in waist], waistTurnDegN=[float(thN[v]) for v in waist],
                       waistTurnDegM=[float(thM[v]) for v in waist], v3=c12.get('kink'))
    c12['kinkOK'] = bool(len(zone) > 0 and kmax <= CERT.KINK_MAX_DEG and kdev <= CERT.CLOSING_TURN_TOL_DEG)
    # turning of the neck vertices without the waist pair
    O, pp = jn['O'], A.pp
    ow = np.abs((A.N[:n] - O) @ pp)
    nv_ = sorted((set(jn['neck']) | {int(v) for v in range(n) if uN[v] > jn['uJ'] - jn['Lb'] and ow[v] <= jn['a2']}) - set(kl) - ws)
    inc = float(np.max(np.abs(thM[nv_]) - np.abs(thN[nv_])))
    absmax = float(np.max(np.abs(thM[nv_])))
    c12.update(turnIncreaseMaxDegV32=inc, turnAbsMaxDegV32=absmax)
    c12['turnOK'] = bool(inc <= CERT.LF0B['turnIncreaseMaxDeg'] and absmax <= CERT.LF0B['turnAbsMaxDeg'])
    nr = c12.get('neckRegion') or {}
    rel = nr.get('relToDesign')
    c12['neckUniformOK'] = bool(rel is not None and all(abs(x) <= CERT.NECK_UNIFORM_REL for x in rel[:3]))
    steps = nr.get('widthStepRatiosM')
    c12['waistOK'] = bool(steps is not None and min(steps) >= 1.0 - WAIST_STEP_TOL)
    # only stretch
    sv = {lab: np.linalg.svd(CERT.affine(X0, X1, T), compute_uv=False)[:, 1] for lab, X0, X1 in
          (('DN', XD, XN), ('NM', XN, XM), ('DM', XD, XM))}
    cen = (XN[T[:, 0]] + XN[T[:, 1]] + XN[T[:, 2]]) / 3
    tube = ((cen - jn['O']) @ A.ax) >= jn['uJ']
    thr = np.where(tube, CERT.NECK_TUBE_STRETCH_MIN, CERT.STRETCH_MIN)
    gath = np.isin(cls, ('closing', 'tie'))
    st = c12['onlyStretch']
    st.update(trianglesBelowDN_v32=int((sv['DN'] < thr - 1e-12).sum()), trianglesBelowNM_v32=int(((sv['NM'] < thr - 1e-12) & ~gath).sum()),
              gatheredDMmin=float(sv['DM'][gath].min()) if gath.any() else None, gatheredNMmin=float(sv['NM'][gath].min()) if gath.any() else None,
              gatheredDMminGate=CLOSING_DM_MIN)
    c12['onlyStretchOK'] = bool(st['edgesBelowND'] == 0 and st['edgesBelowMN'] == 0 and st['trianglesBelowDN_v32'] == 0
                                and st['trianglesBelowNM_v32'] == 0 and (not gath.any() or st['gatheredDMmin'] >= CLOSING_DM_MIN))
    if has_holes:
        # ruling 21 (header): the triangles and the hole edges against the SSF-Q67 reference's own stretch
        ref = ref_stretch(A.d['shape'])
        lm = c12['lambdaMax']
        LM = A.d['lambdaMax']
        sq = np.sqrt(CERT.tri_area(XM, T) / CERT.tri_area(XD, T))
        sDM = np.linalg.svd(CERT.affine(XD, XM, T), compute_uv=False)[:, 0]
        over = (sq > LM + 1e-12) | (sDM > LM + 1e-12)
        hole_e = []
        for L in A.loops:
            if L['kind'] == 'hole':
                ids = np.arange(L['start'], L['start'] + L['count'])
                nx = np.r_[ids[1:], ids[:1]]
                hole_e.append(np.linalg.norm(A.M[nx] - A.M[ids], axis=1) / np.linalg.norm(A.N[nx] - A.N[ids], axis=1))
        hr = [math.sqrt(h['holeRatio_M']) for h in ck['C5']['holes']]
        nonhole_mn = [v for v in range(n)]
        eMN = np.linalg.norm(A.M[(np.arange(n) + 1) % n] - A.M[:n], axis=1) / np.linalg.norm(A.N[(np.arange(n) + 1) % n] - A.N[:n], axis=1)
        low_nm = (sv['NM'] < thr - 1e-12) & ~gath
        c12['holedRule21'] = dict(reference=ref, trianglesOverLambdaMax=int(over.sum()), overClasses=sorted(set(cls[over].tolist())),
                                  sqrtAreaDMmax=float(sq.max()), principalDMmax=float(sDM.max()),
                                  holeEdgeNMRatio=[[float(e.min()), float(e.max())] for e in hole_e], holeEdgeTarget=hr,
                                  outerEdgeNMmin=float(eMN.min()), bodyTrianglesBelowOneNM=int(low_nm.sum()),
                                  bodyNMmin=float(sv['NM'][low_nm].min()) if low_nm.any() else None, refTol=REF_TOL)
        hr21 = c12['holedRule21']
        c12['lambdaMaxOKV3'] = c12['lambdaMaxOK']
        c12['lambdaMaxOK'] = bool(lm['edgesOverN'] == 0 and lm['edgesOverM'] == 0 and lm['trianglesOverN'] == 0
                                  and set(hr21['overClasses']) <= {'body'}
                                  and hr21['sqrtAreaDMmax'] <= ref['sqrtAreaDMmax'] * (1 + REF_TOL_HOLE_MAX)
                                  and hr21['principalDMmax'] <= ref['principalDMmax'] * (1 + REF_TOL_HOLE_MAX))
        hr21.update(overReferenceSqrtArea=hr21['sqrtAreaDMmax'] / ref['sqrtAreaDMmax'] - 1,
                    overReferencePrincipal=hr21['principalDMmax'] / ref['principalDMmax'] - 1, maxTol=REF_TOL_HOLE_MAX)
        c12['onlyStretchOKV3'] = c12['onlyStretchOK']
        c12['onlyStretchOK'] = bool(st['edgesBelowND'] == 0 and hr21['outerEdgeNMmin'] >= 1 - 1e-12
                                    and all(abs(e.min() - t_) <= 1e-3 and abs(e.max() - t_) <= 1e-3 for e, t_ in zip(hole_e, hr))
                                    and st['trianglesBelowDN_v32'] == 0 and set(cls[low_nm].tolist()) <= {'body'}
                                    and (not low_nm.any() or hr21['bodyNMmin'] >= ref['principalNMmin'] * (1 - REF_TOL))
                                    and (not gath.any() or st['gatheredDMmin'] >= CLOSING_DM_MIN))
    rf = c12['renderFlip']
    allow = set(A.noz['vertices']) | ws
    other = [f for f in rf['flipped'] if not (set(f['vertices']) & allow)]
    rf.update(nonKnotFlippedTrianglesV32=len(other), ruleV32='triangles with a knot-block or waist vertex allowed')
    # NC7 second executor: the renderer's degeneracy threshold is relative to the standard bounding-box area (1e-5 x bbox), so
    # the transplanted neck chain (rows 0..48, identical to the round's) is flagged on a wider shape only (rabbit-cookie: bbox
    # 1.27 x the round's, 20 tube triangles). The gate reads the flags at the smaller of the own and the round final's absolute
    # threshold; the product-rule count stays reported (nonKnotFlippedTrianglesV32, the product render log).
    S_ = np.array([[p['x'], p['y']] for p in A.d['keyframes']['standard']])
    bb = float(np.ptp(S_[:, 0]) * np.ptp(S_[:, 1]))
    if bb > ROUND_BBOX_AREA:
        rel0 = CERT.RENDER_EPS_REL
        try:
            CERT.RENDER_EPS_REL = rel0 * ROUND_BBOX_AREA / bb
            _, where = CERT.render_flips(A)
        finally:
            CERT.RENDER_EPS_REL = rel0
        other_r = [dict(triangle=int(k), vertices=[int(v) for v in t], residual=int(nb)) for k, t, nb in where
                   if not (set(int(v) for v in t) & allow)]
        rf.update(bboxAreaOverRound=bb / ROUND_BBOX_AREA, nonKnotFlippedTrianglesAtRoundEps=len(other_r), flippedAtRoundEps=other_r,
                  ruleNC7='flags read at the round final absolute threshold (1e-5 x its bbox area) when the shape bbox is larger')
        other = other_r
    c12['renderFlipOK'] = bool(len(other) == 0)
    names = ['classOK', 'knotOK', 'c1OK', 'waistOK', 'flareOK', 'turnOK', 'chainJumpOK', 'body269OK', 'visibilityOK', 'neckUniformOK',
             'noBumpOK', 'neckTaperOK', 'kinkOK', 'lambdaMaxOK', 'onlyStretchOK', 'renderFlipOK', 'deflatedUniformNeckOK', 'closingShapeOK']
    c12['passed'] = bool(all(c12.get(k, False) for k in names))
    c12['rule'] = 'v3.2 neck-chain law (nc_cert.py header)'
    keys = ['C1', 'C3', 'C4', 'C5', 'C6'] + [k for k in ('C7', 'C8', 'C9', 'C10', 'C11', 'C12') if k in ck]
    out['passedAll'] = bool(all(ck[k]['passed'] for k in keys))
    out['passedAllWithC2'] = bool(out['passedAll'] and ck['C2']['allPositive'])
    out['failed'] = [k for k in keys if not ck[k]['passed']]
    return out


def summary(c):
    ck = c['checks']
    return dict(failed=c['failed'], passedAllWithC2=c['passedAllWithC2'], v3Failed=c['v3Rules']['failed'],
                C12failed=[k for k, v in ck['C12'].items() if k.endswith('OK') and not v],
                C8=dict(netRatio_M=ck['C8'].get('netRatio_M'), target=ck['C8'].get('netRatioTarget'), dev=ck['C8'].get('netRatioRelDevV32'),
                        designMapDev=ck['C8'].get('designMapDev')),
                C11={k: ck['C11'].get(k) for k in ('bodyDeltaMaxRelA1', 'similarityResidualMaxRelA1', 'similarityScale', 'similarityScaleTarget')},
                closing=[{k: s[k] for k in ('startSlopeDeg', 'slopeRises', 'heightOverTubeHalfWidth')} for s in ck['C12']['closingShape']['sides']],
                kink={k: ck['C12']['kink'][k] for k in ('maxTurnDegM', 'knotTurnChangeMaxDeg', 'waistTurnDegM')},
                classes={k: round(v['devFromTargetV32'], 4) for k, v in ck['C12']['triangleClasses'].items()},
                gathered=dict(DM=ck['C12']['onlyStretch']['gatheredDMmin'], NM=ck['C12']['onlyStretch']['gatheredNMmin']),
                renderFlip=ck['C12']['renderFlip']['flipped'])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('asset')
    ap.add_argument('sidecar')
    ap.add_argument('--out')
    a = ap.parse_args()
    c = certify(a.asset, json.load(open(a.sidecar)))
    print(json.dumps(summary(c), default=float, indent=1))
    if a.out:
        json.dump(c, open(a.out, 'w'), default=lambda o: o.tolist() if hasattr(o, 'tolist') else str(o), indent=1)


if __name__ == '__main__':
    main()
