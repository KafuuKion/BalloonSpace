"""RN32-2026-09-25: F8 figure -- the max-state neck (timeline (a) at t = 1 and (c-i) at the park instant) rendered offscreen by
the product BalloonRenderer (scripts/render_frames_v32.py) with four interior meshes / boundaryDistance fields:
v3 asset as published; v3 interior mesh with the v3.1 max key frame (boundaryDistance as v3); the same with the on-axis
boundaryDistance made monotone (build_asset_v32 --v3-mesh); the v3.1 ladder mesh (odd rows, axial ramp). Top row: the
renders; bottom row: the same with the contrast stretched x6 around the local mean (the band of F8 is a +2 % brightness step).

  python3 figure_f8_v32.py --renders DIR      (DIR/r-<variant>/frame.png from render_frames_v32.py) -> figures/f8-highlight.png
"""
import argparse
import os

import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.image as mi  # noqa: E402
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib import font_manager  # noqa: E402

for f in ('PingFang SC', 'Heiti SC', 'STHeiti', 'Arial Unicode MS'):
    if any(f == x.name for x in font_manager.fontManager.ttflist):
        plt.rcParams['font.family'] = f
        break
BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VAR = [('v3orig', 'v3资产原样（v3网格，v3 boundaryDistance）'), ('v3mesh-nofix', 'v3网格 + v3.1极限态（bd同v3）'),
       ('v3mesh-fix', 'v3网格 + 轴上bd单调（F8数据修正）'), ('v31', 'v3.1梯形网格（奇数点、轴向坡）')]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--renders', required=True)
    a = ap.parse_args()
    fig, ax = plt.subplots(2, 2 * len(VAR), figsize=(4.2 * len(VAR), 9))
    for j, (v, name) in enumerate(VAR):
        im = mi.imread(os.path.join(a.renders, 'r-' + v, 'frame.png'))[..., :3]
        for q, (x0, x1) in enumerate(((60, 340), (1060, 1340))):
            c = im[150:510, x0:x1]
            A = ax[0, 2 * j + q]
            A.imshow(c)
            A.set_title(name + ('\n(a) t=1 极限' if q == 0 else '\n(c-i) 前沿停在交界'), fontsize=8)
            A.axis('off')
            g = c.mean(2)
            k = np.ones(25) / 25
            loc = np.apply_along_axis(lambda r: np.convolve(np.pad(r, 12, mode='edge'), k, 'valid'), 1, g)
            loc = np.apply_along_axis(lambda r: np.convolve(np.pad(r, 12, mode='edge'), k, 'valid'), 0, loc)
            ax[1, 2 * j + q].imshow(np.clip(0.5 + 6 * (g - loc), 0, 1), cmap='gray')
            ax[1, 2 * j + q].axis('off')
    fig.suptitle('F8：极限颈管下段的横向高光条（上：产品BalloonRenderer离屏渲染；下：相对局部均值放大6倍的亮度差）', fontsize=12)
    fig.tight_layout(rect=(0, 0, 1, 0.95))
    fig.savefig(os.path.join(BASE, 'figures', 'f8-highlight.png'), dpi=100)


if __name__ == '__main__':
    main()
