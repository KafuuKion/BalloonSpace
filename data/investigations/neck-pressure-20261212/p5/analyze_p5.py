from __future__ import annotations

import argparse
import csv
import math
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


def read_contours(path: Path, stage: str = "end"):
    frames = {}
    with path.open(newline="") as stream:
        for row in csv.DictReader(stream):
            if row["stage"] == stage:
                frames.setdefault(int(row["frame"]), []).append((float(row["x"]), float(row["y"])))
    return {frame: points for frame, points in frames.items()}


def read_vertices(path: Path):
    with path.open(newline="") as stream:
        rows = list(csv.DictReader(stream))
    return [(float(row["x"]), float(row["y"])) for row in rows]


def crossing(a, b, c, d):
    def orient(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    o1, o2, o3, o4 = orient(a, b, c), orient(a, b, d), orient(c, d, a), orient(c, d, b)
    if o1 * o2 >= 0 or o3 * o4 >= 0:
        return None
    t = o1 / (o1 - o2)
    return (a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1]))


def measure(points, frame, start_knot_x):
    # Rabbit-Cookie outer boundary metadata: knotA=224, rootA=225, lipA=223.
    knot, root, lip = points[224], points[225], points[223]
    centroid_x = sum(p[0] for p in points) / len(points)
    outward = -1.0 if knot[0] < centroid_x else 1.0
    neck = points[211:225]
    grounded = [p for p in neck if p[1] <= 0.001]
    overhang = max((outward * (p[0] - knot[0]) for p in grounded), default=0.0)
    beyond_root = max((outward * (p[0] - root[0]) for p in grounded), default=0.0) if root[1] <= 0.001 else 0.0
    reversal = 0.0
    if max(root[1], lip[1]) <= 0.001:
        reversal = max(0.0, min(root[0], lip[0]) - knot[0], knot[0] - max(root[0], lip[0]))
    crossings = []
    n = len(points)
    for i in range(n):
        a, b = points[i], points[(i + 1) % n]
        for j in range(i + 2, n):
            if i == 0 and j == n - 1:
                continue
            c, d = points[j], points[(j + 1) % n]
            hit = crossing(a, b, c, d)
            if hit is not None and abs(hit[0] - knot[0]) <= 0.025 and hit[1] >= 0.00054:
                crossings.append((i, j, hit[1]))
    min_y = min(p[1] for p in points)
    return {
        "frame": frame,
        "knot_x_mm": knot[0] * 1000,
        "knot_shift_from_frame30_mm": (knot[0] - start_knot_x) * 1000,
        "min_clearance_mm": min_y * 1000,
        "neck_overhang_mm": overhang * 1000,
        "neck_beyond_root_mm": beyond_root * 1000,
        "knot_reversal_mm": reversal * 1000,
        "off_floor_self_crossings": len(crossings),
        "crossing_edges": ";".join(f"{i}-{j}@{y * 1000:.3f}mm" for i, j, y in crossings),
    }


def aligned_outline(points, nozzle):
    knot_a, knot_b = points[nozzle[1]], points[nozzle[-2]]
    shoulder_a, shoulder_b = points[(nozzle[1] - 29) % len(points)], points[(nozzle[-2] + 29) % len(points)]
    origin = ((knot_a[0] + knot_b[0]) / 2, (knot_a[1] + knot_b[1]) / 2)
    target = ((shoulder_a[0] + shoulder_b[0]) / 2, (shoulder_a[1] + shoulder_b[1]) / 2)
    dx, dy = target[0] - origin[0], target[1] - origin[1]
    length = math.hypot(dx, dy)
    ux, uy = dx / length, dy / length
    return [(((p[0] - origin[0]) * uy - (p[1] - origin[1]) * ux) * 1000,
             ((p[0] - origin[0]) * ux + (p[1] - origin[1]) * uy) * 1000) for p in points]


def floor_analysis(p5: Path, p4: Path, out: Path):
    p5_frames, p4_frames = read_contours(p5), read_contours(p4)
    selected = [30, 33, 36, 37, 38, 40]
    all_rows = []
    for label, frames in (("P4", p4_frames), ("P5", p5_frames)):
        start_x = frames[30][224][0]
        for frame in selected:
            row = measure(frames[frame], frame, start_x)
            row["build"] = label
            all_rows.append(row)
    columns = ["build", "frame", "knot_x_mm", "knot_shift_from_frame30_mm", "min_clearance_mm",
               "neck_overhang_mm", "neck_beyond_root_mm", "knot_reversal_mm", "off_floor_self_crossings", "crossing_edges"]
    with (out / "floor-roll-metrics.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=columns)
        writer.writeheader()
        writer.writerows(all_rows)
    with (out / "floor-roll-contours.csv").open("w", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow(["build", "frame", "vertex", "x", "y"])
        for label, frames in (("P4", p4_frames), ("P5", p5_frames)):
            for frame in selected:
                for i, (x, y) in enumerate(frames[frame]):
                    writer.writerow([label, frame, i, x, y])
    fig, axes = plt.subplots(2, 3, figsize=(9.2, 5.4), layout="constrained", sharex=True, sharey=True)
    colors = {"P4": "#54708e", "P5": "#b44d2b"}
    for row, label in enumerate(("P4", "P5")):
        frames = p4_frames if label == "P4" else p5_frames
        for col, frame in enumerate((30, 37, 40)):
            ax = axes[row][col]
            pts = frames[frame]
            knot_x = pts[224][0]
            xy = [((x - knot_x) * 1000, y * 1000) for x, y in pts]
            ax.plot(*(zip(*(xy + xy[:1]))), color=colors[label], lw=1.05)
            ax.plot(*(zip(*xy[211:225])), color="#087a86", lw=2.0)
            ax.scatter([0], [0], s=14, color="#9e391f", zorder=4)
            ax.axhline(0, color="#555c64", alpha=.65, lw=.7)
            ax.set(xlim=(-23, 20), ylim=(-4, 21), aspect="equal")
            ax.spines[["right", "top"]].set_visible(False)
            if row == 0:
                ax.set_title(f"Press frame {frame}")
            if col == 0:
                ax.set_ylabel(f"{label}\nHeight above floor (mm)")
            if row == 1:
                ax.set_xlabel("Distance from knot along floor (mm)")
    fig.suptitle("Rabbit-Cookie under a descending window\nP4 and P5, same scale, final published contours")
    fig.savefig(out / "floor-roll-comparison.png", dpi=170)
    plt.close(fig)


def shoulder_analysis(prefix: Path, log: Path, samples_path: Path, out: Path):
    import json
    sample_info = json.loads(samples_path.read_text())
    shapes = ("donut", "bunny", "rabbit-cookie")
    softnesses = (0, 50, 100)
    fig, axes = plt.subplots(3, 3, figsize=(9.2, 7.2), layout="constrained", sharex=True, sharey=True)
    rows, contour_rows = [], []
    for ri, shape in enumerate(shapes):
        for ci, softness in enumerate(softnesses):
            ax = axes[ri][ci]
            base = read_vertices(Path(f"{prefix}-shoulder-{shape}-{softness}.baseline.csv"))
            cand = read_vertices(Path(f"{prefix}-shoulder-{shape}-{softness}.candidate.csv"))
            outer_count = sample_info[shape]["baseline"]["hold"]["sizes"][0]
            nozzle = sample_info[shape]["baseline"]["hold"]["nozzle"]
            base, cand = base[:outer_count], cand[:outer_count]
            for build, points in (("baseline", base), ("candidate", cand)):
                contour_rows.extend({"shape": shape, "softness": softness, "build": build, "vertex": i,
                                     "x": point[0], "y": point[1]} for i, point in enumerate(points))
            for points, color, style in ((base, "#43628c", "--"), (cand, "#b34625", "-")):
                xy = aligned_outline(points, nozzle)
                ax.plot(*(zip(*(xy + xy[:1]))), color=color, lw=1.25, ls=style)
            ax.axvline(0, color="#d4d7db", lw=.6)
            ax.set(xlim=(-75, 75), ylim=(-12, 110), aspect="equal")
            ax.spines[["right", "top"]].set_visible(False)
            if ri == 0:
                ax.set_title(f"Neck softness {softness}")
            if ci == 0:
                ax.set_ylabel(f"{shape}\nAlong neck axis (mm)")
            if ri == 2:
                ax.set_xlabel("Across neck axis (mm)")
    log_text = log.read_text(errors="replace")
    import re
    pattern = re.compile(r"\[neck-shoulder\] ([\w-]+) ([0-9.]+) (baseline|candidate) reversal ([0-9.]+) mm, shoulder ([0-9.]+) mm, edge turns \[([^]]+)\]")
    for shape, softness, build, reversal, shoulder, turns in pattern.findall(log_text):
        rows.append({"shape": shape, "softness": float(softness), "build": build,
                     "reversal_mm": float(reversal), "shoulder_mm": float(shoulder),
                     "edge_turns_deg": turns})
    with (out / "shoulder-test-metrics.csv").open("w", newline="") as stream:
        fields = ["shape", "softness", "build", "reversal_mm", "shoulder_mm", "edge_turns_deg"]
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
    with (out / "shoulder-contours.csv").open("w", newline="") as stream:
        fields = ["shape", "softness", "build", "vertex", "x", "y"]
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(contour_rows)
    from matplotlib.lines import Line2D
    fig.suptitle("P5 held shoulder contour, baseline vs candidate\nAligned at the knot; shared millimetre scale")
    fig.legend(handles=[Line2D([], [], color="#43628c", ls="--", label="Baseline"),
                        Line2D([], [], color="#b34625", label="Candidate")],
               loc="outside lower center", ncols=2, frameon=False)
    fig.savefig(out / "shoulder-outline-comparison.png", dpi=170)
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--p5-roll", type=Path, required=True)
    parser.add_argument("--p4-roll", type=Path, required=True)
    parser.add_argument("--p5-prefix", type=Path, required=True)
    parser.add_argument("--p5-log", type=Path, required=True)
    parser.add_argument("--shape-samples", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    floor_analysis(args.p5_roll, args.p4_roll, args.out)
    shoulder_analysis(args.p5_prefix, args.p5_log, args.shape_samples, args.out)


if __name__ == "__main__":
    main()
