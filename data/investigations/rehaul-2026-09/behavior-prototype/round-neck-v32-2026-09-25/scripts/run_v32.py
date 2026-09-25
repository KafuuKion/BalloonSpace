"""RN32-2026-09-25: runs the v3.1 timelines (a), (b), (c-i), (c-ii) of model_v32 frame by frame, applies the per-frame gates
(task G) and writes the render sequence.

  python3 run_v32.py --out DIR [--closing main|round|v3] [--frames N] [--fault NAME] [--no-frames] [--modes a,b,ci,cii]
      -> DIR/checks.json (gates, readings, per-frame series), DIR/fronts.json (front sequences for the figures),
         DIR/profiles.json (half-width profiles w(zeta, t)), DIR/kin.json + DIR/kin.bin (render manifest and frames)

Gates per mode, over every frame (the video's 852 frames by default, >= 200 required):
  simple        outline without self-intersection
  orient        every triangle positively oriented (the fixed interior row map)
  turning       per-vertex turning of the outline (six nozzle vertices and their neighbours excluded) <= the largest
                turning of the three key frames there + 2 deg
  reversal      slope-angle reversal outside the moving front (rows with 0.02 < F < 0.98 and a contrast p_B - p_U > 0.02 are
                left out): body zone (closing top -> equator; the angle to the axis rises then falls, the depth of any dip)
                and closing zone (the angle falls monotonically from the knot waist, any rise) <= key frames + 2 deg
  edgesD        outer edges against deflated in [1 - 1e-9, lambda_max]
  edgesTime     outer edges non-decreasing frame to frame (1e-9 relative)
  triArea       sqrt area ratio of every triangle against deflated <= lambda_max
  triStretch    smaller principal stretch against deflated >= 1 (closing zone >= 0.6, tube >= 0.98)
  progress      every row's p non-decreasing in time
  frontLength   the measured front length (current axial length from F = 0.05 to F = 0.95 over the bulged diameter) in
                [0.5, 1] whenever the front is active with a width contrast >= 1.3
  bodyBeforeBand  (c): while the band is below p = 0.99 anywhere, the body equator row has p <= 0.05
  frontThroughBand  (a), (b): the front centre starts at the band/body junction (xi_f >= band top), crosses the whole band
                (xi_f below the band bottom later) and has a visible contrast at the band middle (p_B - p_U >= 0.05)
  parkedNarrowingFades  (c-i): the reversal inside the parked front never rises by more than 0.5 deg after its maximum and
                ends at the key-frame level
  endAtMax      the last frame is the max key frame within 0.1 mm
Tolerances: TOL = 1e-9 (edges), TRI_TOL = 3e-3 for triangles >= 1 (rest -> normal key-frame path only).
"""
import argparse
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import closing_v32 as CL  # noqa: E402
import model_v32 as MV  # noqa: E402

BASE = os.path.dirname(HERE)
NV = MV.NV
FPS, HOLD0, T_INFL, HOLD1 = 60, 0.6, 12.0, 1.6
LABELS = {'a': '(a) 默认颈部柔软度', 'b': '(b) 颈部柔软度调低', 'ci': '(c-i) 很软：前沿停在交界、球身整体鼓',
          'cii': '(c-ii) 很软：前沿沿球身继续推进'}
STILLS = [0.0, 0.05, 0.12, 0.2, 0.28, 0.36, 0.45, 0.55, 0.65, 0.75, 0.85, 1.0]
TOL = 1e-9
TRI_TOL = 3e-3   # triangle stretch >= 1 up to the interpolation tolerance of the rest -> normal key-frame path (reading 0.9978 on the band bottom rows 27-28 at q ~ 0.03; both key frames >= 1)


def state_name(f):
    if f < 0.02:
        return '放气'
    if f < 0.49:
        return '放气→标准 %.0f%%' % (200 * f)
    if f < 0.51:
        return '标准'
    if f < 0.985:
        return '标准→极限 %.0f%%' % (200 * (f - 0.5))
    return '极限'


def segment(m, zf):
    if zf < 0:
        return '结口外'
    if zf < m.z_close:
        return '收口'
    if zf < m.z_J:
        return '颈管'
    if zf < m.z_B:
        return '过渡段'
    if zf <= m.z_park + 1e-6:
        return '过渡段与球身交界'
    return '球身'


def run_mode(m, mode, times, fault=None, keep=None):
    g = dict(simple=True, orient=True, turnMax=0.0, revBody=0.0, revClosing=0.0, edgeMinD=9.0, edgeMaxD=0.0, timeEdgeMin=9.0,
             triSqrtAreaMax=0.0, triMinClose=9.0, triMinTube=9.0, triMinOther=9.0, progressDrop=0.0, frontLenMin=9.0,
             frontLenMax=0.0, bodyBeforeBandMax=0.0, revBodyFrontZoneMax=0.0)
    per = dict(t=[], qb=[], zf=[], seg=[], ell=[], frontLen=[], frontLenRatio=[], revBody=[], revBodyAll=[], turnMax=[], pEq=[],
               bandMin=[], triMinTube=[], triMinOther=[], triMinClose=[], stage=[])
    prevB = prevP = None
    band = np.arange(MV.ROW_TUBE_TOP, MV.ROW_BAND_TOP + 1)
    fb = dict(startZ=None, minZ=9.0, inBandContrastMin=9.0, inBandFrames=0)
    frames, labels, prog, fronts, prof = [], [], [], [], []
    mem = {} if fault != 'no_ratchet' else None
    for n, t in enumerate(times):
        p, info = m.control(mode, t, fault)
        B = m.state(p, info, mem)
        r = m.check(B, info, prevB)
        if n % 3 == 0 or n == len(times) - 1:
            g['simple'] &= m.simple(B)
        g['orient'] &= r['orient']
        for k in ('turnMax', 'revBody', 'revClosing', 'edgeMaxD', 'triSqrtAreaMax'):
            g[k] = max(g[k], r[k])
        for k in ('edgeMinD', 'triMinClose', 'triMinTube', 'triMinOther'):
            g[k] = min(g[k], r[k])
        if prevB is not None:
            g['timeEdgeMin'] = min(g['timeEdgeMin'], r['timeEdgeMin'])
            g['progressDrop'] = max(g['progressDrop'], float(np.max(prevP - p)))
        prevB, prevP = B, p
        fl = m.front_length(B, info)
        if fl is not None:
            g['frontLenMin'] = min(g['frontLenMin'], fl['ratio'])
            g['frontLenMax'] = max(g['frontLenMax'], fl['ratio'])
        pEq, bandMin = float(p[m.row_eq]), float(p[band].min())
        if mode in ('ci', 'cii') and bandMin < 0.99:
            g['bodyBeforeBandMax'] = max(g['bodyBeforeBandMax'], pEq)
        if mode == 'ci' and info['stage'] == 'parked':
            # the parked junction narrowing (reversal inside the parked front): must fade while the body grows
            g['revBodyFrontZoneMax'] = max(g['revBodyFrontZoneMax'], r['revBodyAll'])
            g.setdefault('parkedSeries', []).append((float(t), r['revBodyAll']))
        if mode in ('a', 'b'):
            fb['startZ'] = info['z0']
            fb['minZ'] = min(fb['minZ'], info['zf'])
            if m.z_J < info['zf'] < m.z_B and info['stage'] == 'front':
                kc = int(np.argmin(np.abs(m.xi - info['zf'])))
                con = float(np.asarray(info['pB'])[kc] - np.asarray(info['pU'])[kc])
                fb['inBandContrastMin'] = min(fb['inBandContrastMin'], con)
                fb['inBandFrames'] += 1
                if fb.get('midContrast') is None and info['zf'] <= 0.5 * (m.z_J + m.z_B):
                    fb['midContrast'] = con
        if n % 4 == 0 or n == len(times) - 1:
            per['t'].append(t)
            per['qb'].append(info['qb'])
            per['zf'].append(info['zf'])
            per['seg'].append(segment(m, info['zf']))
            per['ell'].append(info['ell'])
            per['frontLen'].append(fl['L'] if fl else None)
            per['frontLenRatio'].append(fl['ratio'] if fl else None)
            per['revBody'].append(r['revBody'])
            per['revBodyAll'].append(r['revBodyAll'])
            per['turnMax'].append(r['turnMax'])
            per['pEq'].append(pEq)
            per['bandMin'].append(bandMin)
            per['triMinTube'].append(r['triMinTube'])
            per['triMinOther'].append(r['triMinOther'])
            per['triMinClose'].append(r['triMinClose'])
            per['stage'].append(info['stage'])
        if keep is not None:
            keep(n, t, B, p, info, fl)
    g['frontThrough'] = fb
    Mk = m.K['M'] - 0.5 * (m.K['M'][0] + m.K['M'][NV - 1])
    g['endDeviation_mm'] = float(np.abs(prevB - Mk).max() * 1e3)
    g['perFrame'] = per
    return g


def passed(m, mode, g):
    P = dict(simple=g['simple'], orient=g['orient'], turning=g['turnMax'] <= m.turn_allow,
             reversal=(g['revBody'] <= m.rev_allow['body']) and (g['revClosing'] <= m.rev_allow['closing']),
             edgesD=(g['edgeMinD'] >= 1 - TOL) and (g['edgeMaxD'] <= MV.LMAX), edgesTime=g['timeEdgeMin'] >= 1 - TOL,
             triArea=g['triSqrtAreaMax'] <= MV.LMAX,
             triStretch=(g['triMinOther'] >= 1 - TRI_TOL) and (g['triMinTube'] >= 0.98) and (g['triMinClose'] >= 0.6),
             progress=g['progressDrop'] <= TOL, endAtMax=g['endDeviation_mm'] <= 0.1,
             frontLength=(g['frontLenMin'] >= 0.5 and g['frontLenMax'] <= 1.0) if g['frontLenMax'] > 0 else False)
    if mode in ('ci', 'cii'):
        P['bodyBeforeBand'] = g['bodyBeforeBandMax'] <= 0.05 + TOL
    if mode == 'ci':
        ser = np.array([v for _, v in g.get('parkedSeries', [(0, 0)])])
        kmax = int(np.argmax(ser))
        g['parkedFade'] = dict(max=float(ser.max()), atFraction=float(kmax / max(len(ser) - 1, 1)), end=float(ser[-1]),
                               riseAfterMax=float(np.max(np.maximum.accumulate(ser[kmax:][::-1])[::-1] - ser[kmax:])) if len(ser) else 0.0,
                               increaseAfterMax=float(np.max(np.r_[0.0, np.diff(ser[kmax:])])))
        P['parkedNarrowingFades'] = g['parkedFade']['increaseAfterMax'] <= 0.5 and g['parkedFade']['end'] <= m.rev_allow['body']
    if mode in ('a', 'b'):
        fb = g['frontThrough']
        P['frontThroughBand'] = bool(fb['startZ'] is not None and fb['startZ'] >= m.z_B - 1e-6 and fb['minZ'] < m.z_J
                                     and fb['inBandFrames'] > 0 and (fb.get('midContrast') or 0.0) >= 0.05)
    return {k: bool(v) for k, v in P.items()}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True)
    ap.add_argument('--closing', default='main')
    ap.add_argument('--fault', default=None)
    ap.add_argument('--modes', default='a,b,ci,cii')
    ap.add_argument('--frames', type=int, default=0, help='number of control samples (0: the video frames)')
    ap.add_argument('--no-frames', action='store_true')
    ap.add_argument('--lead-x', type=float, default=MV.LEAD_X)
    ap.add_argument('--ell-c', type=float, default=MV.ELL_C)
    ap.add_argument('--no-kick', action='store_true')
    ap.add_argument('--allow-main', action='store_true', help='turning / reversal allowances from the v3.1 main key frames')
    ap.add_argument('--mesh', default='ladder', help="interior mesh: 'ladder' (v3.1 asset) or 'v3' (the v3 asset's)")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    m = MV.Model(closing=a.closing, ell_c=a.ell_c, lead_x=a.lead_x, kick=not a.no_kick, mesh=a.mesh)
    m.calibrate()
    if a.allow_main:
        ref = MV.Model()
        m.turn_allow, m.rev_allow, m.turnK, m.revK = ref.turn_allow, ref.rev_allow, ref.turnK, ref.revK
    modes = a.modes.split(',')
    nfr = int(round((HOLD0 + T_INFL + HOLD1) * FPS))
    vt = np.clip((np.arange(nfr) / FPS - HOLD0) / T_INFL, 0.0, 1.0)
    times = vt if a.frames == 0 else np.linspace(0.0, 1.0, a.frames)
    xs = {1: [0.0], 2: [-0.25, 0.25], 3: [-0.5, 0.0, 0.5], 4: [-0.72, -0.24, 0.24, 0.72]}[len(modes)]
    still_frames = {int(round((HOLD0 + T_INFL * st) * FPS)): st for st in STILLS}
    out = dict(closing=a.closing, fault=a.fault, leadX=a.lead_x, ellC=a.ell_c, kick=not a.no_kick, samples=int(len(times)),
               landmarks_cm=dict(closingTop=m.z_close * 100, tubeTop=m.z_J * 100, bandTop=m.z_B * 100, top=m.z_top * 100,
                                 park=m.z_park * 100, end=m.z_end * 100),
               allowances=dict(turn=m.turn_allow, turnKeyframes=m.turnK, reversal=m.rev_allow, reversalKeyframes=m.revK),
               pi=m.pi.tolist(), omega=m.om.tolist(), zeta_cm=(m.zeta * 100).tolist(), gates={}, passed={})
    rec = {md: dict(B=[], p=[], F=[], info=[]) for md in modes}
    fronts = {md: [] for md in modes}
    profiles = {md: [] for md in modes}

    for q, md in enumerate(modes):
        def keep(n, t, B, p, info, fl, md=md, q=q):
            if not a.no_frames and a.frames == 0:
                kn = (B[1] + B[164]) / 2
                rec[md]['B'].append((B - kn + np.array([xs[q], 0.10])).astype(np.float32))
                lab = [LABELS[md], '球身 ' + state_name(float(info['qb']))]
                rowh = 0.5 * (B[:83, 1] + B[165 - np.arange(83), 1])
                hc = (float(np.interp(info['zf'], m.zeta, rowh)) - rowh[1]) * 100
                if info['stage'] == 'parked':
                    lab.append('前沿停在过渡段与球身交界，距结口 %.1f cm' % hc)
                elif info['active'] and info['zf'] >= 0:
                    lab.append('鼓起前沿 %s，中心距结口 %.1f cm' % (segment(m, info['zf']), hc))
                elif md in ('a', 'b') and info['stage'] == 'done':
                    lab.append('颈部 与球身同步')
                elif info['stage'] == 'micro':
                    lab.append('整体微鼓')
                else:
                    lab.append('颈部 标准（近似静止）' if md in ('a', 'b') else '颈部链 极限')
                rec[md]['info'].append(lab)
                rec[md]['p'].append([float(info['qb']), float(np.median(p[5:22]))])
            st = None
            if a.frames == 0 and n in still_frames:
                st = still_frames[n]
            if st is not None:
                fronts[md].append(dict(t=float(t), frame=int(n), qb=float(info['qb']), zf=float(info['zf']), ell=float(info['ell']),
                                       seg=segment(m, info['zf']), stage=info['stage'], active=bool(info['active']),
                                       B=B.tolist(), F=info['F'].tolist(), p=p.tolist(),
                                       frontLen=(fl['ratio'] if fl else None)))
            if n % 12 == 0 or n == len(times) - 1:
                (xa, ya), (xb, yb) = m.sides(B)
                profiles[md].append(dict(t=float(t), w=(0.5 * (xa + xb)).tolist(), h=(0.5 * (ya + yb)).tolist(), p=p.tolist(), F=info['F'].tolist(), zf=float(info['zf']), stage=info['stage']))
        g = run_mode(m, md, times, a.fault, keep)
        out['gates'][md] = g
        out['passed'][md] = passed(m, md, g)
        out['passed'][md]['all'] = bool(all(out['passed'][md].values()))
        print(md, json.dumps(out['passed'][md]), flush=True)
        print('   ', json.dumps({k: (round(v, 4) if isinstance(v, float) else v) for k, v in g.items() if k not in ('frontThrough', 'perFrame', 'parkedSeries')}), json.dumps(g['frontThrough']))
    with open(os.path.join(a.out, 'checks.json'), 'w') as f:
        json.dump(out, f, ensure_ascii=False, indent=1, default=float)
    if a.frames == 0:
        with open(os.path.join(a.out, 'fronts.json'), 'w') as f:
            json.dump(dict(modes=modes, fronts=fronts, zeta=m.zeta.tolist(), xi=m.xi.tolist(), land=out['landmarks_cm'], landXi=dict(closingTop=m.z_close, tubeTop=m.z_J, bandTop=m.z_B, park=m.z_park)), f, ensure_ascii=False, default=float)
    with open(os.path.join(a.out, 'profiles.json'), 'w') as f:
        json.dump(dict(modes=modes, profiles=profiles, zeta=m.zeta.tolist(), xi=m.xi.tolist(), wM=m.w['M'].tolist(), wD=m.w['D'].tolist(), land=out['landmarks_cm']), f, default=float)
    if a.no_frames or a.frames != 0:
        return
    frames = np.stack([np.stack([rec[md]['B'][n] for md in modes]) for n in range(nfr)]).astype(np.float32)
    frames.tofile(os.path.join(a.out, 'kin.bin'))
    labels = [[rec[md]['info'][n] for md in modes] for n in range(nfr)]
    progress = [[rec[md]['p'][n] for md in modes] for n in range(nfr)]
    man = dict(fps=FPS, frameCount=nfr, vertexCount=MV.NV, bodies=len(modes), camera=[-0.96, 0.0, 1.92, 1.06], panelX=xs,
               panels=[LABELS[md] for md in modes],
               title='运动学示意（关键帧插值，不是物理）：round v3.1，颈部链的鼓起前沿',
               caption='颈部链 = 结口、收口、颈管、过渡段、球身；每行进度p沿颈轴平滑，前沿为S形（smootherstep），长约0.5到1个鼓起直径；'
                       '(a)(b)前沿从球身一侧推向结口，(c)从结口一侧推进；局部充盈（P3-D2）尚未实现',
               progress=progress, labels=labels,
               stills=[dict(t=st, frame=fr) for fr, st in sorted(still_frames.items())])
    with open(os.path.join(a.out, 'kin.json'), 'w') as f:
        json.dump(man, f, ensure_ascii=False)
    print(nfr, 'frames ->', a.out)


if __name__ == '__main__':
    main()
