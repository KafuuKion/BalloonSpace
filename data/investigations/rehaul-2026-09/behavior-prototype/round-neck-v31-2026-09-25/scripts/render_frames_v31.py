"""RN31-2026-09-25: offscreen product renders of a few chosen states (the F8 highlight check and the closing comparison).

  python3 render_frames_v31.py --asset PATH --out DIR --states ci:0.45,a:1.0 [--closing main] [--width 1200]
      renders every state as one frame (up to four panels side by side) with the product BalloonRenderer through the
      kinematic driver built by dynamics/render_kin.sh (DRIVER env or the newest $TMPDIR/rn31-kin/product-*/kinrender-*),
      writes DIR/frame.png (the still)
"""
import argparse
import glob
import json
import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import model_v31 as MV  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--asset', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--states', required=True)
    ap.add_argument('--closing', default='main')
    ap.add_argument('--width', type=int, default=1200)
    ap.add_argument('--labels', default='')
    ap.add_argument('--camera', default='')
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    m = MV.Model(closing=a.closing)
    m.calibrate()
    states = [s.split(':') for s in a.states.split(',')]
    n = len(states)
    xs = {1: [0.0], 2: [-0.25, 0.25], 3: [-0.5, 0.0, 0.5], 4: [-0.72, -0.24, 0.24, 0.72]}[n]
    frames, labels = [], []
    names = a.labels.split(';') if a.labels else [f'{md} t={t}' for md, t in states]
    for q, (md, t) in enumerate(states):
        t = float(t)
        mem = {}
        for tt in np.linspace(0.0, t, max(2, int(400 * t) + 2)):
            p, info = m.control(md, tt)
            B = m.state(p, info, mem)
        kn = (B[1] + B[164]) / 2
        frames.append(B - kn + np.array([xs[q], 0.10]))
        labels.append([names[q]])
    arr = np.array([frames, frames], np.float32)          # two identical frames (the driver writes stills by frame index)
    stem = os.path.join(a.out, 'kin')
    arr.tofile(stem + '.bin')
    cam = [float(v) for v in a.camera.split(',')] if a.camera else ([-0.96, 0.0, 1.92, 1.06] if n == 4 else [-0.78, 0.0, 1.56, 0.86])
    man = dict(fps=60, frameCount=2, vertexCount=MV.NV, bodies=n, camera=cam, panelX=xs, panels=names,
               title='运动学示意（离屏产品渲染）', caption='', progress=[[[0.0, 0.0]] * n] * 2, labels=[labels, labels],
               stills=[dict(t=0.0, frame=1)])
    json.dump(man, open(stem + '.json', 'w'), ensure_ascii=False)
    drv = os.environ.get('DRIVER') or sorted(glob.glob(os.path.join(os.environ.get('TMPDIR', '/tmp'), 'rn31-kin', 'product-*', 'kinrender-*')),
                                             key=os.path.getmtime)[-1]
    adir = os.path.join(a.out, 'asset')
    os.makedirs(adir, exist_ok=True)
    for f in glob.glob(os.path.join(adir, '*.balloonmesh')):
        os.remove(f)
    import shutil
    shutil.copy(a.asset, os.path.join(adir, 'round.balloonmesh'))
    r = subprocess.run([drv, 'kin', '--assets', adir, '--kin', stem, '--out', os.path.join(a.out, 'frame.mp4'), '--width', str(a.width),
                        '--stills', a.out], capture_output=True, text=True)
    print(r.stdout[-400:], r.stderr[-400:])
    os.replace(os.path.join(a.out, 'still-t0.00.png'), os.path.join(a.out, 'frame.png'))
    os.remove(os.path.join(a.out, 'frame.mp4'))


if __name__ == '__main__':
    main()
