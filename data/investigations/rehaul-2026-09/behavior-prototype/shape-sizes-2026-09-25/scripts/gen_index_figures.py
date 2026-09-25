#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成七形状的顶点索引核对图（figures/<shape>_idx.png）。
只读1.x Resources/meshes（normal态两套资产相同，无需重复生成SSF-Q67版本）。
用于人工核对scripts/measure.py里PARTS表的顶点区间（配合scripts/width_profile.py的宽度剖面数值）。
"""
import json, os
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

REPO = '~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-round-neck-2026-09-25'
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(HERE, 'figures')

SHAPES = ['round', 'bunny', 'notes', 'heart', 'treble', 'rabbit-cookie', 'donut']

def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    for shape in SHAPES:
        with open(os.path.join(REPO, f'Resources/meshes/{shape}.balloonmesh')) as f:
            d = json.load(f)
        pts = d['keyframes']['standard']
        n = len(pts)
        fig, ax = plt.subplots(figsize=(8, 8))
        for loop in d['loops']:
            s, c = loop['start'], loop['count']
            xs = [pts[(s + i) % n]['x'] for i in range(c + 1)]
            ys = [pts[(s + i) % n]['y'] for i in range(c + 1)]
            ax.plot(xs, ys, '-o', ms=2)
            for i in range(0, c, 3):
                idx = s + i
                ax.annotate(str(idx), (pts[idx]['x'], pts[idx]['y']), fontsize=5)
        ax.set_aspect('equal')
        ax.set_title(shape + ' vertex index (standard/normal)')
        out = os.path.join(OUT_DIR, f'{shape}_idx.png')
        fig.savefig(out, dpi=150)
        plt.close(fig)
        print('wrote', out)

if __name__ == '__main__':
    main()
