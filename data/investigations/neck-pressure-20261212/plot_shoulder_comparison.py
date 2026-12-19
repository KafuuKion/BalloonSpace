from __future__ import annotations

import argparse
import csv
import json
import math
from pathlib import Path
import struct

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D


def read_samples(path: Path):
    with path.open("rb") as stream:
        def items(form):
            spec = struct.Struct("<" + form)
            return spec.unpack(stream.read(spec.size))

        def i32():
            return items("i")[0]

        def polygon():
            n = i32()
            sizes = items(f"{n}i") if n else ()
            xy = items(f"{2 * sum(sizes)}f") if sizes else ()
            return list(zip(xy[::2], xy[1::2])), sizes

        if stream.read(8) != b"BSOL1\x00\x00\x00":
            raise ValueError(f"Unsupported outline format: {path}")
        exact = bool(i32())
        if not exact:
            raise ValueError(f"Exact-boundary charter required for this comparison: {path}")
        nozzle = items(f"{i32()}i")
        samples = {}
        while tag := stream.read(4):
            if tag != b"FRM1":
                raise ValueError(f"Bad frame marker in {path}")
            frame, seconds = items("id")
            phase = stream.read(i32()).decode()
            fill = items("f")[0]
            limit = i32()
            windows = [items("5d") for _ in range(limit)]
            stream.read(8 * i32())
            points, sizes = polygon()
            render, _ = polygon()
            if render:
                raise ValueError(f"Unexpected display-only transform in {path}")
            if phase in ("settle", "hold", "settle2"):
                samples[phase] = dict(frame=frame, seconds=seconds, fill=fill,
                                      windows=windows, points=points, sizes=sizes, nozzle=nozzle)
    return samples


def measure(sample):
    outer = sample["points"][:sample["sizes"][0]]
    half = len(outer)
    # The asset lists the previous and next material sides of the exact terminal.
    knot_a, knot_b = sample["nozzle"][1], sample["nozzle"][-2]
    if knot_a < knot_b:
        knot_a, knot_b = knot_b, knot_a

    def pair(offset):
        return outer[(knot_a - offset) % half], outer[(knot_b + offset) % half]

    def midpoint(points):
        a, b = points
        return ((a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5)

    knot = midpoint(pair(0))
    shoulder = midpoint(pair(29))
    ax, ay = shoulder[0] - knot[0], shoulder[1] - knot[1]
    length = math.hypot(ax, ay)
    ux, uy = ax / length, ay / length

    def align(point):
        x, y = point[0] - knot[0], point[1] - knot[1]
        return ((x * uy - y * ux) * 1000, (x * ux + y * uy) * 1000)

    widths = [math.dist(*pair(offset)) * 1000 for offset in (15, 29)]
    return [align(p) for p in outer], widths, [[align(p) for p in pair(k)] for k in (15, 29)]


def shoulder_profile(points):
    def lateral_extent(height):
        crossing = []
        for (ax, ay), (bx, by) in zip(points, points[1:] + points[:1]):
            if ay <= height < by or by <= height < ay:
                crossing.append(ax + (bx - ax) * (height - ay) / (by - ay))
        return (min(crossing), max(crossing)) if crossing else None

    # Two 4 mm chords give the same physical angle scale in both traces.
    profile = {height: lateral_extent(height) for height in range(16, 105, 2)}
    for height in range(20, 101, 2):
        before, current, after = (profile[height - 4], profile[height], profile[height + 4])
        if before and current and after:
            turns = [math.degrees(math.atan2(after[i] - current[i], 4) -
                                  math.atan2(current[i] - before[i], 4)) for i in (0, 1)]
            yield dict(axial_distance_mm=height, neck_width_mm=f"{current[1] - current[0]:.3f}",
                       left_turn_deg=f"{turns[0]:.3f}", right_turn_deg=f"{turns[1]:.3f}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("out", type=Path)
    parser.add_argument("--baseline", type=Path)
    parser.add_argument("--candidate", type=Path)
    parser.add_argument("--samples-input", type=Path)
    parser.add_argument("--shapes", default="donut,bunny")
    parser.add_argument("--scene", default="hsqz")
    parser.add_argument("--sample-output", type=Path)
    args = parser.parse_args()
    if not args.samples_input and not (args.baseline and args.candidate):
        parser.error("provide --samples-input or both --baseline and --candidate")
    saved_samples = json.loads(args.samples_input.read_text()) if args.samples_input else {}
    names = args.shapes.split(",")
    cases = ("settle", "hold", "settle2")
    colors = {"baseline": "#43628c", "candidate": "#b34625"}
    fig, axes = plt.subplots(len(names), len(cases), squeeze=False, sharex=True, sharey=True,
                             figsize=(9.8, 3.05 * len(names) + 0.75), layout="constrained")
    args.out.mkdir(exist_ok=True, parents=True)
    results, profiles, samples = [], [], {}
    for row, name in enumerate(names):
        traces = saved_samples.get(name) or {
            tag: read_samples(directory / f"{name}-{args.scene}.bsol")
            for tag, directory in (("baseline", args.baseline), ("candidate", args.candidate))
        }
        samples[name] = traces
        for col, phase in enumerate(cases):
            ax = axes[row][col]
            for tag, versions in traces.items():
                sample = versions[phase]
                pts, (mid, shoulder), spans = measure(sample)
                x, y = zip(*(pts + pts[:1]))
                ax.plot(x, y, color=colors[tag], linewidth=1.45,
                        linestyle="--" if tag == "baseline" else "-", alpha=0.92)
                if phase == "hold" and tag == "candidate":
                    for span in spans:
                        ax.plot(*zip(*span), linewidth=1.0, color=colors[tag], alpha=0.6)
                results.append(dict(shape=name, scene=args.scene, phase=phase, build=tag, frame=sample["frame"],
                                    seconds=sample["seconds"], neck_mid_width_mm=f"{mid:.3f}",
                                    shoulder_width_mm=f"{shoulder:.3f}", mid_minus_shoulder_mm=f"{mid-shoulder:.3f}",
                                    knot_to_shoulder_axial_mm=f"{0.5*(spans[-1][0][1]+spans[-1][1][1]):.3f}"))
                if phase == "hold":
                    profiles.extend(dict(shape=name, scene=args.scene, build=tag, frame=sample["frame"], **profile)
                                    for profile in shoulder_profile(pts))
            ax.axvline(0, color="#d4d7db", linewidth=0.65, zorder=0)
            ax.set(xlim=(-78, 78), ylim=(-14, 115), aspect="equal")
            ax.spines[["top", "right"]].set_visible(False)
            if row == 0:
                ax.set_title({"settle": "Before pressure", "hold": "While held", "settle2": "After release"}[phase])
            if col == 0:
                ax.set_ylabel(f"{name}\nAlong neck axis (mm)")
            if row == len(names) - 1:
                ax.set_xlabel("Across neck axis (mm)")
    fig.suptitle("Neck and shoulder under opposing windows\nPhysical product-world boundary, aligned at the knot")
    fig.legend(handles=[Line2D([], [], color=colors[t], label=t.capitalize(),
                             linestyle="--" if t == "baseline" else "-") for t in colors],
               loc="outside lower center", ncols=2, frameon=False)
    fig.savefig(args.out / "shoulder-outline-comparison.png", dpi=170)
    with (args.out / "shoulder-outline-metrics.csv").open("w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=list(results[0]))
        writer.writeheader()
        writer.writerows(results)
    with (args.out / "shoulder-profile-slopes.csv").open("w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=list(profiles[0]))
        writer.writeheader()
        writer.writerows(profiles)
    if args.sample_output:
        args.sample_output.write_text(json.dumps(samples, separators=(",", ":")))


if __name__ == "__main__":
    main()
