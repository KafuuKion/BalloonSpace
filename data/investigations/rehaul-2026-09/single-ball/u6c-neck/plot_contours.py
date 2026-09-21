#!/usr/bin/env python3
"""轨U6c：把探针转储的关键帧轮廓画成PNG（unified与legacy并列）。

用法：
    python3 plot_contours.py <轨迹目录> <形状> [输出目录]

轮廓CSV由`scripts/dev/unified_neck_main.swift --mode trajectory`写出，
列是`vertex,x_m,y_m,region,is_nozzle`。每张图左unified右legacy，
气嘴顶点单独标出来，右上角放该帧的颈长、颈根宽、唇宽（从同目录的trajectory.csv读）。
只用matplotlib，不联网、不读资产。
"""
import csv
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


def read_contour(path):
    xs, ys, noz = [], [], []
    with open(path) as fh:
        for row in csv.DictReader(fh):
            xs.append(float(row["x_m"]))
            ys.append(float(row["y_m"]))
            noz.append(row["is_nozzle"] == "1")
    return xs, ys, noz


def read_trajectory(path):
    """phase-f<frame> -> 该帧的读数。"""
    out = {}
    if not os.path.exists(path):
        return out
    with open(path) as fh:
        for row in csv.DictReader(fh):
            out["%s-f%s" % (row["phase"], row["frame"])] = row
    return out


def loops(xs, ys):
    """按顶点顺序连成闭合折线。外环与孔环在CSV里是连续编号的两段，
    这里用「相邻两点距离突然大于中位距离6倍」作断点，和探针的环划分无关，只为画图。"""
    import statistics
    pts = list(zip(xs, ys))
    d = [((pts[i][0] - pts[i - 1][0]) ** 2 + (pts[i][1] - pts[i - 1][1]) ** 2) ** 0.5
         for i in range(1, len(pts))]
    if not d:
        return [pts]
    med = statistics.median(d)
    segs, cur = [], [pts[0]]
    for i in range(1, len(pts)):
        if d[i - 1] > 6 * med:
            segs.append(cur)
            cur = []
        cur.append(pts[i])
    segs.append(cur)
    return [s for s in segs if len(s) > 2]


def panel(ax, path, title, info):
    if not os.path.exists(path):
        ax.set_title(title + "\n(frame not reached)")
        ax.axis("off")
        return
    xs, ys, noz = read_contour(path)
    for seg in loops(xs, ys):
        sx = [p[0] for p in seg] + [seg[0][0]]
        sy = [p[1] for p in seg] + [seg[0][1]]
        ax.plot(sx, sy, "-", color="#3b6ea5", linewidth=1.2)
    nx = [x for x, f in zip(xs, noz) if f]
    ny = [y for y, f in zip(ys, noz) if f]
    ax.plot(nx, ny, "o", color="#c0392b", markersize=3.2, label="nozzle")
    ax.set_aspect("equal")
    ax.set_title(title, fontsize=9)
    ax.tick_params(labelsize=7)
    if info:
        ax.text(0.02, 0.98,
                "len %.2f mm\nroot %.2f mm\nlip %.2f mm\ndp %.0f Pa" % (
                    float(info["neck_length_mm"]), float(info["root_width_mm"]),
                    float(info["lip_width_mm"]), float(info["delta_p_pa"])),
                transform=ax.transAxes, va="top", ha="left", fontsize=7,
                bbox=dict(boxstyle="round", fc="#ffffff", ec="#999999", alpha=0.85))


STATIC_PAIRS = [("deflated", "deflated-f10"), ("normal", "to_normal-f30"), ("max", "to_max-f30")]


def main_static(root, shape, outdir, tag="s1-lam1.15"):
    """准静态松弛的三个状态（左）对legacy充气轨迹的同名关键帧（右）。图里标题一律ASCII，
    matplotlib默认字体没有中文字形。"""
    leg = read_trajectory(os.path.join(root, "legacy-%s-trajectory.csv" % shape))
    made = []
    for state, legacy_tag in STATIC_PAIRS:
        fig, axes = plt.subplots(1, 2, figsize=(9, 4.6))
        panel(axes[0], os.path.join(root, "static-%s-%s-%s.csv" % (shape, tag, state)),
              "unified quasi-static relax  %s  %s" % (shape, state), None)
        panel(axes[1], os.path.join(root, "legacy-%s-contour-%s.csv" % (shape, legacy_tag)),
              "legacy inflation run  %s  %s" % (shape, legacy_tag), leg.get(legacy_tag))
        fig.suptitle("U6c %s %s (static vs legacy)" % (shape, state), fontsize=10)
        fig.tight_layout()
        out = os.path.join(outdir, "static-vs-legacy-%s-%s.png" % (shape, state))
        fig.savefig(out, dpi=130)
        plt.close(fig)
        made.append(out)
    for m in made:
        print(m)
    return 0


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    root, shape = sys.argv[1], sys.argv[2]
    outdir = sys.argv[3] if len(sys.argv) > 3 else root
    if "--static" in sys.argv:
        os.makedirs(outdir, exist_ok=True)
        return main_static(root, shape, outdir)
    os.makedirs(outdir, exist_ok=True)
    uni = read_trajectory(os.path.join(root, "unified-%s-trajectory.csv" % shape))
    leg = read_trajectory(os.path.join(root, "legacy-%s-trajectory.csv" % shape))
    tags = sorted({f.split("contour-")[1][:-4]
                   for f in os.listdir(root)
                   if f.endswith(".csv") and "-%s-contour-" % shape in f})
    made = []
    for tag in tags:
        fig, axes = plt.subplots(1, 2, figsize=(9, 4.6))
        panel(axes[0], os.path.join(root, "unified-%s-contour-%s.csv" % (shape, tag)),
              "unified  %s  %s" % (shape, tag), uni.get(tag))
        panel(axes[1], os.path.join(root, "legacy-%s-contour-%s.csv" % (shape, tag)),
              "legacy  %s  %s" % (shape, tag), leg.get(tag))
        fig.suptitle("U6c %s %s" % (shape, tag), fontsize=10)
        fig.tight_layout()
        out = os.path.join(outdir, "contour-%s-%s.png" % (shape, tag))
        fig.savefig(out, dpi=130)
        plt.close(fig)
        made.append(out)
    # 颈读数随帧的曲线
    if uni or leg:
        fig, axes = plt.subplots(3, 1, figsize=(8, 8), sharex=True)
        for rows, label, color in ((uni, "unified", "#3b6ea5"), (leg, "legacy", "#c0392b")):
            if not rows:
                continue
            ordered = list(rows.values())
            idx = list(range(len(ordered)))
            axes[0].plot(idx, [float(r["neck_length_mm"]) for r in ordered], color=color, label=label)
            axes[1].plot(idx, [float(r["root_width_mm"]) for r in ordered], color=color, label=label)
            axes[2].plot(idx, [float(r["delta_p_pa"]) for r in ordered], color=color, label=label)
        axes[0].set_ylabel("neck length (mm)")
        axes[1].set_ylabel("root width (mm)")
        axes[2].set_ylabel("gauge pressure (Pa)")
        axes[2].set_xlabel("frame index (deflated -> normal -> max)")
        for ax in axes:
            ax.grid(alpha=0.3)
            ax.legend(fontsize=8)
        fig.suptitle("U6c %s neck readings" % shape)
        fig.tight_layout()
        out = os.path.join(outdir, "neck-readings-%s.png" % shape)
        fig.savefig(out, dpi=130)
        plt.close(fig)
        made.append(out)
    for m in made:
        print(m)
    return 0


if __name__ == "__main__":
    sys.exit(main())
