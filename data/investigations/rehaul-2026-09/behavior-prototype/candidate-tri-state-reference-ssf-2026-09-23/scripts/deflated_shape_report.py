"""Report-only: how far the generated deflated outline departs from a pure similarity of normal (design doc 6, stop rule 3).

For each generated asset: fit a similarity (Umeyama) of the deflated body vertices (outer ring, u < u_J - L_b in the
generator's neck frame, read from the sidecar) onto normal, map the whole deflated outer ring back with it, and report the
residual of the non-neck outer vertices in normal-scale mm and in actual deflated mm, plus the neck-frame numbers that set
the band (root width, L_b, a1) and the deflated net-area ratio. Writes results/stageA-deflated-shape.json.

Added after the stage A review (findings E1, E3), report only:
  * turning-sign alternation rate of the outer ring (sign of the turn at vertex i differs from vertex i+1, averaged over
    the ring; the jaggedness measure of design section 6 and stage B criterion 6) for normal, deflated and max, the
    deflated increment over normal against the stage B line normal + 0.1, and every vertex whose turn sign differs
    between deflated and normal with its normal-frame u and whether it lies in the neck set, the band [u_J - L_b, u_J]
    or the body;
  * outer-loop area ratio (gas plus holes) max/normal and deflated/normal, the hole share f of the normal outer area, and
    the prediction sum_j f_j rho_H_eff_j + (1 - f) rho_A of the max outer ratio (round 2: per-hole rho_H_eff, decision 4).
Round 2: the neck frame numbers come from the round-2 sidecar (junction at 1.3 x knot-block half-width with the flank
rule, L_b = 1.5 x synthesized neck width); rootWidth_mm is still the nozzle root pair of the asset.
"""
import glob
import json
import os

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
GA = os.path.join(BASE, 'generated-assets')


def simfit(A, B):
    ca, cb = A.mean(0), B.mean(0)
    a, b = A - ca, B - cb
    U, S, Vt = np.linalg.svd(a.T @ b)
    D = np.diag([1, np.sign(np.linalg.det(Vt.T @ U.T))])
    R = Vt.T @ D @ U.T
    s = np.trace(np.diag(S) @ D) / np.sum(a * a)
    return s, R, cb - s * (R @ ca)


def turn_signs(P):
    a = P - np.roll(P, 1, 0)
    b = np.roll(P, -1, 0) - P
    return np.sign(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0])


def alternation(P):
    s = turn_signs(P)
    return float(np.mean(s != np.roll(s, -1)))


def shoelace_abs(Q):
    return abs(0.5 * np.sum(Q[:, 0] * np.roll(Q[:, 1], -1) - np.roll(Q[:, 0], -1) * Q[:, 1]))


def main():
    out = {}
    for p in sorted(glob.glob(os.path.join(GA, '*.balloonmesh'))):
        name = os.path.basename(p)[:-len('.balloonmesh')]
        a = json.load(open(p))
        sc = json.load(open(os.path.join(GA, name + '.ssf.json')))
        nk = sc['neck']
        n = [l for l in a['loops'] if l['kind'] == 'outer'][0]['count']
        D = np.array([[q['x'], q['y']] for q in a['keyframes']['deflated']])[:n]
        N = np.array([[q['x'], q['y']] for q in a['keyframes']['standard']])[:n]
        ax = np.array([a['nozzle']['axis']['x'], a['nozzle']['axis']['y']], float)
        ax /= np.linalg.norm(ax)
        O = np.array(nk['O'])
        u = (N - O) @ ax
        body = np.nonzero(u < nk['uJ'] - nk['Lb'])[0]
        s, R, t = simfit(D[body], N[body])
        back = (s * (R @ D.T)).T + t
        keep = np.array([i for i in range(n) if i not in set(nk['neckVertices'])])
        res = np.linalg.norm(back[keep] - N[keep], axis=1)
        H = N[:n]
        height = float(np.ptp(H @ ax))
        out[name] = dict(bodyVertices=int(len(body)), outerVertices=n, bandOrNeckShareOfOuter=1 - len(body) / n,
                         maxResidualNormalScale_mm=float(res.max() * 1e3), rmsResidualNormalScale_mm=float(np.sqrt(np.mean(res ** 2)) * 1e3),
                         maxResidualDeflated_mm=float(res.max() / s * 1e3), rootWidth_mm=2 * nk['hwr'] * 1e3, Lb_mm=nk['Lb'] * 1e3,
                         a1_mm=nk['a1'] * 1e3, uJ_mm=nk['uJ'] * 1e3, LbOverAxialHeight=nk['Lb'] / height,
                         deflatedNetRatio=None)
        # deflated net ratio (outer minus holes)
        def net(B):
            v = 0.0
            for L in a['loops']:
                Q = B[L['start']:L['start'] + L['count']]
                ar = abs(0.5 * np.sum(Q[:, 0] * np.roll(Q[:, 1], -1) - np.roll(Q[:, 0], -1) * Q[:, 1]))
                v += ar if L['kind'] == 'outer' else -ar
            return v
        Df = np.array([[q['x'], q['y']] for q in a['keyframes']['deflated']])
        Nf = np.array([[q['x'], q['y']] for q in a['keyframes']['standard']])
        out[name]['deflatedNetRatio'] = net(Df) / net(Nf)
        # jaggedness (E3)
        Mx = np.array([[q['x'], q['y']] for q in a['keyframes']['max']])[:n]
        altN, altD, altM = alternation(N), alternation(D), alternation(Mx)
        sN, sD = turn_signs(N), turn_signs(D)
        neckset = set(nk['neckVertices'])
        flips = []
        for i in np.nonzero(sN != sD)[0]:
            zone = 'neckSet' if int(i) in neckset else ('band' if nk['uJ'] - nk['Lb'] <= u[i] <= nk['uJ'] else ('body' if u[i] < nk['uJ'] - nk['Lb'] else 'aboveJunction'))
            flips.append(dict(vertex=int(i), u_mm=float(u[i] * 1e3), zone=zone, turnSignN=int(sN[i]), turnSignD=int(sD[i])))
        out[name]['alternation'] = dict(N=altN, D=altD, M=altM, deltaD=altD - altN, deltaM=altM - altN, stageBLine=altN + 0.1,
                                        deflatedAboveStageBLine=bool(altD > altN + 0.1 + 1e-12), perVertexStep=1.0 / n,
                                        band_u_mm=[(nk['uJ'] - nk['Lb']) * 1e3, nk['uJ'] * 1e3], flipsDvsN=flips)
        # outer-loop area (E1)
        oN = shoelace_abs(N)
        hN = sum(shoelace_abs(Nf[L['start']:L['start'] + L['count']]) for L in a['loops'] if L['kind'] == 'hole')
        f = hN / oN
        out[name]['outerLoop'] = dict(ratioM=shoelace_abs(Mx) / oN, ratioD=shoelace_abs(D) / oN, holeShareN=f,
                                      predictedRatioM=sum(fj * rj for fj, rj in zip(sc.get('holeShare', []), sc.get('rhoHEff', [])))
                                      + (1 - f) * sc['rho_A'],
                                      bboxN_mm=(np.ptp(N, 0) * 1e3).tolist(), bboxM_mm=(np.ptp(Mx, 0) * 1e3).tolist())
        r = out[name]
        print(f"{name:20s} body {r['bodyVertices']:3d}/{n} maxRes {r['maxResidualNormalScale_mm']:7.1f} mm (defl {r['maxResidualDeflated_mm']:5.1f}) "
              f"rms {r['rmsResidualNormalScale_mm']:6.1f} root {r['rootWidth_mm']:5.1f} Lb {r['Lb_mm']:6.1f} ({r['LbOverAxialHeight']:.2f} of height) "
              f"a1 {r['a1_mm']:5.1f} netD {r['deflatedNetRatio']:.4f} alt {altN:.3f}/{altD:.3f}/{altM:.3f} outerM {r['outerLoop']['ratioM']:.3f} f {f:.3f}")
    with open(os.path.join(BASE, 'results', 'stageA-deflated-shape.json'), 'w') as f:
        json.dump(out, f, indent=1)


if __name__ == '__main__':
    main()
