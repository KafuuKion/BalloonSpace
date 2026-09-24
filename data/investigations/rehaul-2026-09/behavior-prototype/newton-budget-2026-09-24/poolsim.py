#!/usr/bin/env python3
"""newton-budget 2026-09-24 (task NB, review B2): per-ball outer-extension demand and pool rules replayed on a census.

Demand: every island solve of a census segment (committed or failed, every split piece, every pre-merge solve) that ran
k > B outer iterations charges k - B to each ball of the island. Reported per run:
- frame60: the largest per-ball demand inside one product frame (1/60 s = 4 substeps of h = 1/240 s), and its substeps;
- reset<P>: the old rule of the design draft (a pool of P extensions per ball, reset at every 1/60 s frame); the number of
  (ball, frame) where the demand exceeded P;
- bucket<cap>/<r>: the revised rule (a per-ball bucket in world time: capacity cap, refilled by r at every substep
  boundary t = k/240 s, independent of step() call boundaries); the minimum level reached before each solve and the number
  of solves whose demand the bucket could not cover.
The replay assumes the pool never binds (then the (e) trajectory is unchanged); a solve it could not cover marks where the
pool would change the run. Usage: poolsim.py [--cap C] [--refill R] [--reset P] <label> [<label> ...]
"""
import collections, glob, json, math, os, sys

R = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")
B, H, FRAME = 8, 1.0 / 240.0, 4
args = sys.argv[1:]
cap, refill, reset = 64, 16, 32
while args and args[0].startswith("--"):
    key, value = args[0], int(args[1]); args = args[2:]
    if key == "--cap": cap = value
    elif key == "--refill": refill = value
    elif key == "--reset": reset = value
    else: sys.exit(f"unknown option {key}")

for label in args:
    print(f"== {label}: B={B}, reset{reset}, bucket{cap}/{refill}")
    rows = []
    for path in sorted(glob.glob(f"{R}/{label}/*.census.ndjson")):
        run = os.path.basename(path)[:-len(".census.ndjson")]
        solves = []  # (substep index, bodies, extension)
        for line in open(path):
            s = json.loads(line)
            if s["kind"] not in ("commit", "fail"): continue
            k = int(math.floor(s["t0"] / H + 1e-6))
            for x in s["islands"]:
                solves.append((k, x["bodies"], max(0, x["outers"] - B)))
        frame = collections.defaultdict(int); per = collections.defaultdict(lambda: collections.defaultdict(int))
        for k, bodies, e in solves:
            for b in bodies:
                frame[(k // FRAME, b)] += e; per[(k // FRAME, b)][k] += e
        worst = max(frame.items(), key=lambda kv: kv[1], default=((None, None), 0))
        over_reset = sum(1 for v in frame.values() if v > reset)
        level, last, low, uncovered = {}, {}, cap, 0
        for k, bodies, e in solves:
            for b in bodies:
                if b not in level: level[b], last[b] = cap, k
                level[b] = min(cap, level[b] + refill * (k - last[b])); last[b] = k
            available = min(level[b] for b in bodies)
            low = min(low, available)
            if e > available: uncovered += 1
            for b in bodies: level[b] -= min(e, available)
        subs = [per[worst[0]][k] for k in sorted(per[worst[0]])] if worst[1] else []
        rows.append((worst[1], run, worst[0], subs, over_reset, low, uncovered))
    for w, run, where, subs, over, low, unc in sorted(rows, reverse=True):
        if w == 0: continue
        print(f"  {run}: frame60 max {w} (frame {where[0]}, ball {where[1]}, per substep {subs}) reset{reset} over {over} "
              f"bucket min {low} uncovered {unc}")
    print(f"  runs with extensions {sum(1 for r in rows if r[0])}/{len(rows)}; reset{reset} exceeded in "
          f"{sum(1 for r in rows if r[4])} runs; bucket uncovered in {sum(1 for r in rows if r[6])} runs")
