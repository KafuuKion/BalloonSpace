"""Limited stage B analysis (task TSR-SSF-B-2026-09-23; round 2 TSR-SSF-R2-2026-09-23: seven shapes, round-2 neck
junction rule of the certifier (1.3 x knot-block half-width with the flank rule), dynamic hole-shape residual against the
f90 hole, deflated neck/body ratio on the dynamic frames). Reads only runs/*-full.jsonl, the assets named in each header,
the archived 269 full JSONs (red control) and the stage A certifier's neck-junction helper (imported read-only).
Writes results/stageB-dynamic.json. No physics is run here.

Definitions (all lengths in mm, areas in m^2 unless named otherwise):
  * body: outer-loop vertices that are not in the u_J neck set and have normal-frame u < u_J (junction(asset, 1.3) of
    ../scripts/ssf_certifier.py, same for both arms because the normal keyframe is identical).
  * hole shape (round 2): certifier shape_residual of the f180 hole against a similar copy of the f90 hole (vertex
    Umeyama residual, and vertex-to-curve residual after ICP), relative to sqrt(hole area) and in mm; same for the raw
    max key-frame hole against normal (the author's reference) for comparison.
  * deflated neck/body (round 2): the C9 definition on a frame, the axis rotated by the body-similarity rotation: neck
    length = axial distance from the lip midpoint to the lowest neck-set vertex, body length = axial extent of the outer
    vertices outside the neck set.
  * similarity residual: Umeyama similarity of the frame's body vertices onto the normal body vertices; residual of
    the body vertices after mapping, RMS and max, in normal-scale mm. IoU: the frame's net polygon (outer minus holes)
    mapped by the same similarity, against the normal net polygon, rasterised on a 0.5 mm grid.
  * neck (design 8.4): root width = rootPair distance, knot width = knotPair distance, upper neck length = axial span
    of the u_J neck set below the lip midpoint (certifier authorContribution 'span'); for dynamic frames the nozzle axis
    is rotated by the body-similarity rotation. Q_N normal keyframe, Q_raw max keyframe, Q_mat = Q_raw * sqrt(A_N/A_raw)
    (269 normalisation is a similarity about the centroid), Q_dyn the frame value. round and treble also report the
    268 domain calibre (root -> shoulder polyline length and shoulder width, computed by the runner).
  * knot block (review F1): knot-lip quad area, knot-to-lip midpoint length and quad shape residual, see analyse().
  * alternation: outer-ring turning-sign alternation rate (stage A deflated_shape_report.py definition).
"""
import glob
import json
import math
import os
import sys

import numpy as np
from matplotlib.path import Path

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(BASE, 'scripts'))
import ssf_certifier as cert  # noqa: E402

ARCH269 = os.path.join(BASE, '..', 'candidate-coupled-material-step', 'shape-pressure-inflation-cycle-2026-09-23')
RHO_H = 0.72
KEY = (0, 90, 180, 240, 270)


def load_run(path):
    head, frames, summary, failure = None, [], None, None
    for line in open(path):
        r = json.loads(line)
        if r['record'] == 'header':
            head = r
        elif r['record'] == 'frame':
            frames.append(r)
        elif r['record'] == 'summary':
            summary = r
        elif r['record'] == 'failure':
            failure = r
    return head, frames, summary, failure


def shoelace(Q):
    return 0.5 * np.sum(Q[:, 0] * np.roll(Q[:, 1], -1) - np.roll(Q[:, 0], -1) * Q[:, 1])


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


def net_mask(B, loops, X):
    inside = np.zeros(len(X), bool)
    for L in loops:
        Q = B[L['start']:L['start'] + L['count']]
        m = Path(Q).contains_points(X)
        if L['kind'] == 'outer':
            inside |= m
        else:
            inside &= ~m
    return inside


def iou(B1, B2, loops, step=5e-4):
    lo = np.minimum(B1.min(0), B2.min(0)) - 2e-3
    hi = np.maximum(B1.max(0), B2.max(0)) + 2e-3
    gx = np.arange(lo[0], hi[0], step)
    gy = np.arange(lo[1], hi[1], step)
    X = np.array(np.meshgrid(gx, gy)).reshape(2, -1).T
    m1, m2 = net_mask(B1, loops, X), net_mask(B2, loops, X)
    return float((m1 & m2).sum() / max((m1 | m2).sum(), 1))


class Shape:
    def __init__(self, asset_path):
        self.A = cert.Asset(asset_path)
        A = self.A
        self.n_outer = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
        self.jn = cert.junction(A, cert.BETA_J_DEFAULT)
        lip = A.noz['lips']
        O = (A.N[lip[0]] + A.N[lip[1]]) / 2
        u = (A.N[:self.n_outer] - O) @ A.ax
        neck = set(self.jn['neck'])
        self.body = np.array([i for i in range(self.n_outer) if i not in neck and u[i] < self.jn['uJ']], int)
        # stage A core body (u < u_J - L_b in the generated sidecar's neck frame; same normal keyframe for every arm)
        sc = json.load(open(os.path.join(BASE, 'generated-assets', A.d['shape'] + '.ssf.json')))['neck']
        uc = (A.N[:self.n_outer] - np.array(sc['O'])) @ A.ax
        self.core = np.nonzero(uc < sc['uJ'] - sc['Lb'])[0]
        self.A_N = A.net(A.N)
        self.A_M = A.net(A.M)
        self.lam269 = math.sqrt(self.A_M / self.A_N)
        self.holes = [L for L in A.loops if L['kind'] == 'hole']

    def hole_area(self, B):
        return sum(abs(shoelace(B[L['start']:L['start'] + L['count']])) for L in self.holes)

    def fit(self, B, ids=None):
        ids = self.body if ids is None else ids
        return simfit(B[ids], self.A.N[ids])

    def body_residual(self, B, ids=None):
        ids = self.body if ids is None else ids
        s, R, t = self.fit(B, ids)
        Bm = (s * (R @ B.T)).T + t
        res = np.linalg.norm(Bm[ids] - self.A.N[ids], axis=1) * 1e3
        rot = math.degrees(math.atan2(R[1, 0], R[0, 0]))
        return dict(rms_mm=float(np.sqrt(np.mean(res ** 2))), max_mm=float(res.max()), scale=float(s), rotation_deg=rot,
                    maxActualScale_mm=float(res.max() / s), iou=iou(Bm, self.A.N[:self.A.nb], self.A.loops))

    def neck(self, B, ax=None):
        A = self.A
        ax = A.ax if ax is None else ax
        r0, r1 = A.root
        k0, k1 = A.noz['knot']
        l0, l1 = A.noz['lips']
        lm = (B[l0] + B[l1]) / 2
        v = B[self.jn['neck']]
        return dict(root=float(np.linalg.norm(B[r0] - B[r1]) * 1e3), knot=float(np.linalg.norm(B[k0] - B[k1]) * 1e3),
                    lip=float(np.linalg.norm(B[l0] - B[l1]) * 1e3), upperNeck=float(-((v - lm) @ ax).min() * 1e3))

    def neck_over_body(self, B, ax=None):
        A = self.A
        ax = A.ax if ax is None else ax
        l0, l1 = A.noz['lips']
        lm = (B[l0] + B[l1]) / 2
        neck = set(self.jn['neck'])
        bodyv = [i for i in range(self.n_outer) if i not in neck]
        nl = float(-((B[list(neck)] - lm) @ ax).min())
        bl = float(np.ptp((B[bodyv] - lm) @ ax))
        return dict(neck_mm=nl * 1e3, body_mm=bl * 1e3, ratio=nl / bl)

    def neck_over_body_dyn(self, B):
        _, R, _ = self.fit(B)
        return self.neck_over_body(B, R.T @ self.A.ax)

    def neck_dyn(self, B):
        _, R, _ = self.fit(B)
        return self.neck(B, R.T @ self.A.ax)


def analyse(path):
    head, frames, summary, failure = load_run(path)
    sh = Shape(head['assetPath'])
    A = sh.A
    fr = {f['frame']: f for f in frames}
    pos = {k: np.array(f['positionsMeters'])[:A.nb] for k, f in fr.items() if f.get('positionsMeters')}
    out = dict(arm=head['arm'], shape=head['shape'], asset=os.path.relpath(head['assetPath'], os.path.join(BASE, '..', '..', '..', '..', '..')),
               status=summary['executionStatus'], framesWritten=summary['framesWritten'], failure=failure is not None)
    bad = [f['frame'] for f in frames if f['stopReason'] not in ('initial', 'completed', 'converged')]
    out['integrity'] = dict(nonAllowedStopFrames=bad, strictCrossingsTotal=int(sum(f['strictCrossings'] for f in frames)),
                            invertedTrianglesTotal=int(sum(f['invertedTriangles'] for f in frames)),
                            minMaterialJ=float(min(f['minimumMaterialJacobianRelativeToActiveReference'] for f in frames[1:])),
                            minNonAdjacentGap_mm=float(min(f['minimumNonAdjacentBoundaryGapMeters'] for f in frames) * 1e3),
                            stopReasons=sorted(set(f['stopReason'] for f in frames)))
    out['pressure'] = dict(f90=fr[90]['actualPressureNewtonsPerMeter'], f180=fr[180]['actualPressureNewtonsPerMeter'])
    out['netArea'] = {str(k): fr[k]['actualNetAreaSquareMeters'] for k in KEY}
    out['netAreaRawGoal'] = {str(k): fr[k]['rawGoalAreaSquareMeters'] for k in KEY}
    # holes
    if sh.holes:
        HN, HM = sh.hole_area(A.N), sh.hole_area(A.M)
        raw_ratio = HM / HN
        mat_ratio = raw_ratio / sh.lam269 ** 2
        h90, h180 = fr[90]['holeAreaSquareMeters'], fr[180]['holeAreaSquareMeters']
        out['hole'] = dict(normal_m2=HN, rawMax_m2=HM, rawRatio=raw_ratio, matRatio=mat_ratio,
                           f90_m2=h90, f180_m2=h180, dynRatio_f180_over_f90=h180 / h90, dynRatio_f180_over_normal=h180 / HN,
                           pressureContribution_dyn_over_mat=(h180 / HN) / mat_ratio, authorRhoH=RHO_H,
                           minOverCycle_m2=float(min(f['holeAreaSquareMeters'] for f in frames)),
                           f0_m2=fr[0]['holeAreaSquareMeters'], f270_m2=fr[270]['holeAreaSquareMeters'])
        shapes = []
        for L in sh.holes:
            ids = np.arange(L['start'], L['start'] + L['count'])
            shapes.append(dict(f180_vs_f90=cert.shape_residual(pos[90][ids], pos[180][ids]),
                               rawMax_vs_normal=cert.shape_residual(A.N[ids], A.M[ids]),
                               f180_vs_rawMax=cert.shape_residual(A.M[ids], pos[180][ids])))
        out['hole']['shape'] = shapes
    # body similarity
    out['bodySimilarity'] = {str(k): sh.body_residual(pos[k]) for k in KEY}
    out['bodySimilarityKeyframes'] = dict(deflated=sh.body_residual(A.D), max=sh.body_residual(A.M))
    out['bodyVertices'] = int(len(sh.body))
    out['bodyCoreSimilarity'] = {str(k): sh.body_residual(pos[k], sh.core) for k in KEY}
    out['bodyCoreSimilarityKeyframes'] = dict(deflated=sh.body_residual(A.D, sh.core), max=sh.body_residual(A.M, sh.core))
    out['bodyCoreVertices'] = int(len(sh.core))
    # neck, design 8.4
    QN, Qraw, QD = sh.neck(A.N), sh.neck(A.M), sh.neck(A.D)
    Qmat = {k: v / sh.lam269 for k, v in Qraw.items()}
    d90, d180 = sh.neck_dyn(pos[90]), sh.neck_dyn(pos[180])
    neck = {}
    for q in ('root', 'upperNeck', 'knot', 'lip'):
        neck[q] = dict(Q_N=QN[q], Q_raw=Qraw[q], Q_mat=Qmat[q], Q_dyn_f90=d90[q], Q_dyn_f180=d180[q], Q_deflatedKeyframe=QD[q],
                       author_mat_over_N=Qmat[q] / QN[q], pressure_dyn_over_mat=d180[q] / Qmat[q],
                       dyn_f180_over_f90=d180[q] / d90[q], dyn_f180_over_N=d180[q] / QN[q])
    out['neck'] = neck
    out['scale269'] = sh.lam269
    if fr[90]['actualNeckLengthsMeters']:
        dom = {}
        for q, key, src in (('rootToShoulder', 'shoulder', 'NeckLengthsMeters'), ('shoulderWidth', 'shoulder', 'SectionWidthsMeters'),
                            ('rootWidthDomain', 'root', 'SectionWidthsMeters')):
            N_ = fr[90]['rawReference' + src][key] * 1e3
            raw = fr[180]['rawReference' + src][key] * 1e3
            mat = fr[180]['materialReference' + src][key] * 1e3
            a90 = fr[90]['actual' + src][key] * 1e3
            a180 = fr[180]['actual' + src][key] * 1e3
            dom[q] = dict(Q_N=N_, Q_raw=raw, Q_mat=mat, Q_dyn_f90=a90, Q_dyn_f180=a180, author_mat_over_N=mat / N_,
                          pressure_dyn_over_mat=a180 / mat, dyn_f180_over_f90=a180 / a90)
        out['neck268Domain'] = dom
    # knot stability from per-frame pair widths
    kw = np.array([f['actualPairWidthsMeters']['knot'] for f in frames]) * 1e3
    seg = kw[90:181]
    out['knotWidth'] = dict(f90=float(kw[90]), f180=float(kw[180]), minF90toF180=float(seg.min()), maxF90toF180=float(seg.max()),
                            relRangeF90toF180=float((seg.max() - seg.min()) / kw[90]), minCycle=float(kw.min()), maxCycle=float(kw.max()),
                            f0=float(kw[0]), f270=float(kw[270]), normalKeyframe=QN['knot'], deflatedKeyframe_restLength=QD['knot'])
    # knot block (review F1): the knot pair distance is held by the one retained knot distance constraint (EA=100, rest =
    # deflated knot distance, probe/AssetAdapter.swift:166-172), so knot width cannot show the author's knot geometry. The
    # quantities below are not fixed by any distance constraint in this protocol (membrane and neck distances are filtered):
    #   signed area of the quad (knot0, lip0, lip1, knot1), the C6 knotBlockArea quad, positive in the normal keyframe
    #   (negative = the lip line has folded past the knot line); knot-to-lip length = distance between the knot and lip
    #   pair midpoints; lip axial offsets = (lip_i - knot_i) along the frame's own root-midpoint -> knot-midpoint axis, one
    #   per side (negative = that lip point lies on the root side of its knot point); shape residual = Umeyama similarity
    #   of the four points onto the normal quad, max residual in normal-scale mm. Dynamic values on saved frames only
    #   (every 10 frames plus 1, 2, 3, 269).
    k0, k1 = A.noz['knot']
    l0, l1 = A.noz['lips']
    quad = [k0, l0, l1, k1]

    def kb(B):
        s_, R_, t_ = simfit(B[quad], A.N[quad])
        res = np.linalg.norm((s_ * (R_ @ B[quad].T)).T + t_ - A.N[quad], axis=1) * 1e3
        r0_, r1_ = A.root
        ax_ = (B[k0] + B[k1]) / 2 - (B[r0_] + B[r1_]) / 2
        ax_ = ax_ / np.linalg.norm(ax_)
        return dict(area_mm2=float(shoelace(B[quad]) * 1e6 * sign_N),
                    knotToLip=float(np.linalg.norm((B[k0] + B[k1]) / 2 - (B[l0] + B[l1]) / 2) * 1e3),
                    lipAxialOffset0=float((B[l0] - B[k0]) @ ax_ * 1e3), lipAxialOffset1=float((B[l1] - B[k1]) @ ax_ * 1e3),
                    shapeResidualMax_mm=float(res.max()))
    sign_N = float(np.sign(shoelace(A.N[quad])))
    KN, Kraw, KD = kb(A.N), kb(A.M), kb(A.D)
    Kmat = dict(area_mm2=Kraw['area_mm2'] / sh.lam269 ** 2, knotToLip=Kraw['knotToLip'] / sh.lam269,
                lipAxialOffset0=Kraw['lipAxialOffset0'] / sh.lam269, lipAxialOffset1=Kraw['lipAxialOffset1'] / sh.lam269,
                shapeResidualMax_mm=Kraw['shapeResidualMax_mm'])
    kf = {k: kb(v) for k, v in pos.items()}
    block = {}
    for q in ('area_mm2', 'knotToLip', 'lipAxialOffset0', 'lipAxialOffset1', 'shapeResidualMax_mm'):
        seg_ = [kf[k][q] for k in sorted(kf) if 90 <= k <= 180]
        block[q] = dict(Q_N=KN[q], Q_raw=Kraw[q], Q_mat=Kmat[q], Q_deflatedKeyframe=KD[q], Q_dyn_f90=kf[90][q], Q_dyn_f180=kf[180][q],
                        Q_dyn_f270=kf[270][q], savedF90toF180=[float(min(seg_)), float(max(seg_))])
        if q in ('area_mm2', 'knotToLip'):
            block[q].update(author_mat_over_N=Kmat[q] / KN[q], pressure_dyn_over_mat=kf[180][q] / Kmat[q],
                            dyn_f180_over_N=kf[180][q] / KN[q])
    block['negativeAreaSavedFrames'] = [k for k in sorted(kf) if kf[k]['area_mm2'] < 0]
    out['knotBlock'] = block
    out['knotWidth']['f180_over_restLength'] = float(kw[180] / QD['knot'])
    out['knotWidth']['Qmat_over_restLength'] = float(Qmat['knot'] / QD['knot'])
    # alternation
    n = sh.n_outer
    out['alternation'] = dict(normalKeyframe=alternation(A.N[:n]), deflatedKeyframe=alternation(A.D[:n]), maxKeyframe=alternation(A.M[:n]),
                              f0=alternation(pos[0][:n]), f90=alternation(pos[90][:n]), f180=alternation(pos[180][:n]),
                              f240=alternation(pos[240][:n]), f270=alternation(pos[270][:n]), perVertexStep=1.0 / n)
    out['alternation']['f270_minus_normal'] = out['alternation']['f270'] - out['alternation']['normalKeyframe']
    out['alternation']['f0_minus_normal'] = out['alternation']['f0'] - out['alternation']['normalKeyframe']
    out['alternation']['f270AboveStageBLine'] = bool(out['alternation']['f270'] > out['alternation']['normalKeyframe'] + 0.1 + 1e-12)
    # deflated neck / body (C9 definition) on the key frames and dynamic frames
    out['neckOverBody'] = dict(normalKeyframe=sh.neck_over_body(A.N), deflatedKeyframe=sh.neck_over_body(A.D),
                               f0=sh.neck_over_body_dyn(pos[0]), f270=sh.neck_over_body_dyn(pos[270]))
    # monotonic reinflation
    a = np.array([f['actualNetAreaSquareMeters'] for f in frames])

    def mono(i0, i1):
        d = np.diff(a[i0:i1 + 1])
        return dict(frames=[i0, i1], decreases=int((d < 0).sum()), minStep_m2=float(d.min()), maxStep_m2=float(d.max()),
                    meanStep_m2=float(d.mean()), maxOverMeanStep=float(d.max() / d.mean()) if d.mean() > 0 else None)
    out['reinflationMonotonic'] = dict(f0toF60=mono(0, 60), f90toF150=mono(90, 150))
    # f0 to f270 return
    out['returnRMS_f0_f270_mm'] = float(np.sqrt(np.mean(np.sum((pos[270] - pos[0]) ** 2, 1))) * 1e3)
    out['maxBoundarySpeed'] = dict(value=float(max(f['boundarySpeedMaxMetersPerSecond'] for f in frames)),
                                   frame=int(max(frames, key=lambda f: f['boundarySpeedMaxMetersPerSecond'])['frame']))
    # timing
    logp = path.replace('.jsonl', '.log')
    wall = None
    for line in open(logp):
        if line.startswith('WALL'):
            wall = float(line.split('=')[1].split()[0])
    out['timing'] = dict(kernelElapsedSum_s=summary['kernelElapsedSecondsSum'], runnerWall_s=wall)
    return out


def red_control(results):
    rc = {}
    for s in ('round', 'treble'):
        old = json.load(open(os.path.join(ARCH269, s + '-full.json')))['frames']
        _, new, _, _ = load_run(os.path.join(HERE, 'runs', f'legacy-{s}-full.jsonl'))
        keys = ['actualNetAreaSquareMeters', 'holeAreaSquareMeters', 'actualPressureNewtonsPerMeter']
        diff = {k: max(abs(o[k] - n_[k]) for o, n_ in zip(old, new)) for k in keys}
        pd = 0.0
        for o, n_ in zip(old, new):
            if o.get('positionsMeters') and n_.get('positionsMeters'):
                pd = max(pd, float(np.abs(np.array(o['positionsMeters']) - np.array(n_['positionsMeters'])).max()))
        e = dict(archivedFrames=len(old), newFrames=len(new), maxAbsDiff=diff, maxPositionDiff_mm_savedFrames=pd * 1e3,
                 pressureF180_new=new[180]['actualPressureNewtonsPerMeter'], pressureF180_269=old[180]['actualPressureNewtonsPerMeter'])
        if s == 'treble':
            e['holeGrowth_new'] = new[180]['holeAreaSquareMeters'] / new[90]['holeAreaSquareMeters'] - 1
            e['holeGrowth_269'] = old[180]['holeAreaSquareMeters'] / old[90]['holeAreaSquareMeters'] - 1
        rc[s] = e
    return rc


def main():
    res = {}
    for p in sorted(glob.glob(os.path.join(HERE, 'runs', '*-full.jsonl'))):
        r = analyse(p)
        res[f"{r['arm']}-{r['shape']}"] = r
    out = dict(task='TSR-SSF-R2-2026-09-23 limited stage B, seven shapes', redControl269=red_control(res), runs=res)
    json.dump(out, open(os.path.join(HERE, 'results', 'stageB-dynamic.json'), 'w'), indent=1)
    for k, r in res.items():
        i = r['integrity']
        print(f"{k:18s} {r['status']} bad={i['nonAllowedStopFrames']} cross={i['strictCrossingsTotal']} inv={i['invertedTrianglesTotal']} "
              f"minJ={i['minMaterialJ']:.4f} gap={i['minNonAdjacentGap_mm']:.3f} P180={r['pressure']['f180']:.3f}")


if __name__ == '__main__':
    main()
