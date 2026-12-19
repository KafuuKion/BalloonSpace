from collections import defaultdict
from pathlib import Path
import csv
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

root = Path(sys.argv[1])
trial_title = sys.argv[2] if len(sys.argv) > 2 else "Area-only trial"
figure_name = sys.argv[3] if len(sys.argv) > 3 else "floor-roll-area-trial.png"
data = defaultdict(list)
with (root / "floor-roll-samples.csv").open() as stream:
    for row in csv.DictReader(stream):
        data[row["trial"], int(row["frame"])].append((float(row["x"]), float(row["y"])))

fig, rows = plt.subplots(2, 3, figsize=(9.35, 4.75), layout="constrained", sharex=True, sharey=True)
for row, (label, title) in enumerate((("baseline", "Baseline"), ("candidate", trial_title))):
    for col, frame in enumerate((20, 30, 40)):
        ax = rows[row][col]
        points = data[label, frame]
        knot_x = points[224][0]
        xy = [((x - knot_x) * 1000, y * 1000) for x, y in points]
        ax.plot(*zip(*(xy + xy[:1])), color="#59636d", linewidth=1.15)
        ax.plot(*zip(*xy[209:224]), color="#087a86", linewidth=2.15, label="Tracked neck wall")
        ax.plot(*zip(*[xy[i] for i in (223, 224, 225, 0, 1, 2)]), color="#9e391f",
                linewidth=1.55, label="Knot and lips")
        ax.scatter([0], [xy[224][1]], s=16, c="#9e391f", zorder=4)
        ax.axhline(0, color="#6c747c", alpha=0.7, linewidth=0.8, zorder=0)
        ax.set(xlim=(-26, 26), ylim=(-3, 25), aspect="equal")
        ax.spines[["right", "top"]].set_visible(False)
        if row == 0:
            ax.set_title(f"Press frame {frame}")
        if col == 0:
            ax.set_ylabel(f"{title}\nAbove floor (mm)")
        if row == 1:
            ax.set_xlabel("From knot along floor (mm)")
rows[0][2].legend(loc="upper right", fontsize=8, frameon=False)
fig.suptitle("Rabbit-Cookie floor roll under an overhead window\nPhysical product-world boundary")
fig.savefig(root / figure_name, dpi=170)
