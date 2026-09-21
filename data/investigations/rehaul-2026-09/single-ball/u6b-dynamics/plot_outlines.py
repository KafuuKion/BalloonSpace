#!/usr/bin/env python3
"""把`unified_main.swift`转储的关键帧轮廓画成PNG（轨U6b）。

unified与legacy放同一张图并列，等比例（`set_aspect('equal')`）、同坐标范围
（两条路径全部关键帧的并集再留5%边距），这样序列本身就能看出形态差别，不必先看数字。

用法：
    python3 plot_outlines.py --dir <场景目录> --title <标题前缀> --out <PNG路径> [--center]
    # 目录里要有 legacy-<场景>-outline.csv 与 unified-<场景>-outline.csv

每个场景一张PNG：行是求解路径（legacy在上、unified在下），列是关键帧标签，
列序按CSV里第一次出现的顺序（也就是时间序）。

`--center`把每一帧平移到质心原点再画（转动不扣）。世界坐标那一张看的是「球跑到哪里去了」，
质心对齐那一张看的是「形态本身变成什么样」，两张都要，因为拖拽场景里整体平移会把形态差别压没。
标题只用ASCII，matplotlib自带字体没有中日韩字形，写中文会出豆腐块。
"""
from __future__ import annotations

import argparse
import csv
import pathlib
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


def read_outline(path: pathlib.Path):
    """返回 {label: {loop_index: [(x, y), ...]}}，以及标签的出现顺序。"""
    data: dict[str, dict[int, list[tuple[float, float]]]] = {}
    order: list[str] = []
    with path.open() as fh:
        for row in csv.DictReader(fh):
            label = row["label"]
            if label not in data:
                data[label] = {}
                order.append(label)
            loop = int(row["loop"])
            data[label].setdefault(loop, []).append((float(row["x"]), float(row["y"])))
    return data, order


def limits(sets):
    xs = [p[0] for d in sets for loops in d.values() for pts in loops.values() for p in pts]
    ys = [p[1] for d in sets for loops in d.values() for pts in loops.values() for p in pts]
    if not xs:
        return (0, 1, 0, 1)
    pad = 0.05 * max(max(xs) - min(xs), max(ys) - min(ys), 1e-6)
    return (min(xs) - pad, max(xs) + pad, min(ys) - pad, max(ys) + pad)


def draw(ax, loops, color):
    for loop_index in sorted(loops):
        pts = loops[loop_index] + [loops[loop_index][0]]
        ax.plot([p[0] for p in pts], [p[1] for p in pts],
                color=color, linewidth=1.0 if loop_index == 0 else 0.8,
                linestyle="-" if loop_index == 0 else "--")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", required=True)
    ap.add_argument("--scenario", required=True)
    ap.add_argument("--title", default="")
    ap.add_argument("--out", required=True)
    ap.add_argument("--center", action="store_true",
                    help="每一帧平移到质心原点再画（只扣平移，不扣转动）")
    args = ap.parse_args()

    root = pathlib.Path(args.dir)
    rows = []
    for tag, color in (("legacy", "#1f77b4"), ("unified", "#d62728"), ("unified-best", "#ff7f0e")):
        path = root / f"{tag}-{args.scenario}-outline.csv"
        if path.exists():
            data, order = read_outline(path)
            if args.center:
                for label, loops in data.items():
                    pts = [p for ps in loops.values() for p in ps]
                    cx = sum(p[0] for p in pts) / len(pts)
                    cy = sum(p[1] for p in pts) / len(pts)
                    for loop_index, ps in loops.items():
                        loops[loop_index] = [(p[0] - cx, p[1] - cy) for p in ps]
            rows.append((tag, color, data, order))
    if not rows:
        print(f"没有找到{args.scenario}的轮廓CSV：{root}", file=sys.stderr)
        return 2

    labels: list[str] = []
    for _, _, _, order in rows:
        for lab in order:
            if lab not in labels:
                labels.append(lab)
    x0, x1, y0, y1 = limits([d for _, _, d, _ in rows])

    fig, axes = plt.subplots(len(rows), len(labels),
                             figsize=(3.1 * len(labels), 3.1 * len(rows)), squeeze=False)
    for r, (tag, color, data, _) in enumerate(rows):
        for c, label in enumerate(labels):
            ax = axes[r][c]
            ax.set_xlim(x0, x1)
            ax.set_ylim(y0, y1)
            ax.set_aspect("equal")
            ax.set_xticks([])
            ax.set_yticks([])
            if label in data:
                draw(ax, data[label], color)
            else:
                ax.text(0.5, 0.5, "no data", ha="center", va="center", transform=ax.transAxes)
            if r == 0:
                ax.set_title(label, fontsize=10)
            if c == 0:
                ax.set_ylabel(tag, fontsize=11)
    fig.suptitle(f"{args.title} {args.scenario}".strip(), fontsize=12)
    fig.tight_layout(rect=(0, 0, 1, 0.96))
    fig.savefig(args.out, dpi=130)
    print(f"wrote {args.out} ({len(rows)} rows x {len(labels)} labels)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
