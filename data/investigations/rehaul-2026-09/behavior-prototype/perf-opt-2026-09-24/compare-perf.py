#!/usr/bin/env python3
"""Perf-opt batch 2026-09-24: before/after summary of results/<arm>-<backend>-<round>/ (run-perf.sh).

Usage: compare-perf.py [--rounds r1,r2] [--backends portable,accelerate] [--out perf-summary.json] > tables.md

Per scene, arm and round, against base-<backend>-<round>: bit identity of every frame (recordHash: frame record without
timing fields; stateHash: bit patterns of all positions and velocities); the total retired-instruction and cycle ratios
(work measure, independent of load and core type); thread CPU per frame over all frames (median, p99, total and the ratio
of totals); the frames on a performance core (cycles per thread-CPU second >= 3.6 GHz; median and p99) and the median of
the per-frame time ratio over frames on which arm and base both ran on a performance core. Pooled over the rounds (one
table per backend): per frame the median over all rounds (all frames) and the median over the rounds in which that frame
ran on a performance core, then median and p99 of these, and the median of the per-frame ratio to the pooled base.
"""
import argparse
import json
import os
import statistics

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = ["cost-1", "cost-2", "cost-3", "cost-5", "drop-round-normal", "drop-treble-normal", "rebound-0.04-2"]
LABELS = {"cost-1": "1只", "cost-2": "2只", "cost-3": "3只", "cost-5": "5只", "drop-round-normal": "round落地",
          "drop-treble-normal": "treble落地", "rebound-0.04-2": "两球相撞"}
ARMS = ["base", "opt", "diagoff"]
P_CORE_HZ = 3.6e9


def frames(directory, run):
    path = os.path.join(HERE, "results", directory, f"profile-{run}.ndjson")
    if not os.path.exists(path):
        return None
    with open(path) as handle:
        return [r for r in (json.loads(line) for line in handle) if r["kind"] == "frame"]


def percentile(values, q):
    ordered = sorted(values)
    k = (len(ordered) - 1) * q
    lower = int(k)
    upper = min(lower + 1, len(ordered) - 1)
    return ordered[lower] + (ordered[upper] - ordered[lower]) * (k - lower)


def pcore(frame):
    return frame["cycles"] / frame["threadCPUSeconds"] >= P_CORE_HZ


def summarize(f, base):
    times = [x["threadCPUSeconds"] * 1e3 for x in f]
    fast = [x["threadCPUSeconds"] * 1e3 for x in f if pcore(x)]
    result = {
        "frames": len(f),
        "instructionsPerFrameMillions": statistics.median(x["instructions"] for x in f) / 1e6,
        "allMedianMs": statistics.median(times), "allP99Ms": percentile(times, 0.99), "totalMs": sum(times),
        "ghzMedian": statistics.median(x["cycles"] / x["threadCPUSeconds"] / 1e9 for x in f),
        "pcoreFrames": len(fast),
        "pcoreMedianMs": statistics.median(fast) if len(fast) >= 20 else None,
        "pcoreP99Ms": percentile(fast, 0.99) if len(fast) >= 20 else None,
    }
    if base is not None and len(base) == len(f):
        result["recordSame"] = all(x["recordHash"] == y["recordHash"] for x, y in zip(f, base))
        result["stateSame"] = all(x["stateHash"] == y["stateHash"] for x, y in zip(f, base))
        result["instructionRatio"] = sum(x["instructions"] for x in f) / sum(y["instructions"] for y in base)
        result["cycleRatio"] = sum(x["cycles"] for x in f) / sum(y["cycles"] for y in base)
        result["totalTimeRatio"] = sum(times) / sum(y["threadCPUSeconds"] * 1e3 for y in base)
        paired = [x["threadCPUSeconds"] / y["threadCPUSeconds"] for x, y in zip(f, base) if pcore(x) and pcore(y)]
        result["pairedPcoreFrames"] = len(paired)
        result["pairedPcoreRatio"] = statistics.median(paired) if len(paired) >= 20 else None
    elif base is not None:
        result["recordSame"] = result["stateSame"] = False
    return result


def fmt(value, digits=3):
    return "-" if value is None else f"{value:.{digits}f}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--rounds", default="r1")
    parser.add_argument("--backends", default="portable,accelerate")
    parser.add_argument("--out", default=os.path.join(HERE, "perf-summary.json"))
    args = parser.parse_args()
    summary = {}
    for backend in args.backends.split(","):
        for round_name in args.rounds.split(","):
            for run in RUNS:
                base = frames(f"base-{backend}-{round_name}", run)
                for arm in ARMS:
                    f = frames(f"{arm}-{backend}-{round_name}", run)
                    if f is None:
                        continue
                    summary.setdefault(backend, {}).setdefault(round_name, {}).setdefault(arm, {})[run] = summarize(f, base if arm != "base" else None)
    pooled = {}
    for backend in args.backends.split(","):
        rounds = [r for r in args.rounds.split(",") if frames(f"base-{backend}-{r}", RUNS[0]) is not None]
        if len(rounds) < 2:
            continue
        for run in RUNS:
            per_arm = {}
            for arm in ARMS:
                lists = [frames(f"{arm}-{backend}-{r}", run) for r in rounds]
                lists = [x for x in lists if x is not None]
                if len(lists) < 2 or len({len(x) for x in lists}) != 1:
                    continue
                count = len(lists[0])
                share = sum(1 for x in lists for frame in x if pcore(frame)) / (count * len(lists))
                every = [statistics.median(x[i]["threadCPUSeconds"] * 1e3 for x in lists) for i in range(count)]
                fast = []
                for i in range(count):
                    values = [x[i]["threadCPUSeconds"] * 1e3 for x in lists if pcore(x[i])]
                    fast.append(statistics.median(values) if values else None)
                per_arm[arm] = {"rounds": len(lists), "every": every, "fast": fast, "share": share}
            if "base" not in per_arm:
                continue
            for arm, data in per_arm.items():
                base = per_arm["base"]
                fast = [v for v in data["fast"] if v is not None]
                entry = {"rounds": data["rounds"], "pcoreShare": data["share"], "allMedianMs": statistics.median(data["every"]), "allP99Ms": percentile(data["every"], 0.99),
                         "pcoreFrames": len(fast), "pcoreMedianMs": statistics.median(fast) if len(fast) >= 20 else None,
                         "pcoreP99Ms": percentile(fast, 0.99) if len(fast) >= 20 else None}
                if arm != "base":
                    entry["allRatio"] = statistics.median(a / b for a, b in zip(data["every"], base["every"]))
                    paired = [a / b for a, b in zip(data["fast"], base["fast"]) if a is not None and b is not None]
                    entry["pairedPcoreFrames"] = len(paired)
                    entry["pairedPcoreRatio"] = statistics.median(paired) if len(paired) >= 20 else None
                pooled.setdefault(backend, {}).setdefault(arm, {})[run] = entry
    summary["pooled"] = pooled
    with open(args.out, "w") as handle:
        json.dump(summary, handle, indent=1, sort_keys=True)
    for backend, arms in pooled.items():
        print(f"\n**{backend}，各轮合并**\n")
        print("|场景|臂|轮数|性能核帧占比|全部帧中位ms|全部帧p99 ms|全部帧逐帧比中位|性能核帧数|性能核中位ms|性能核p99 ms|性能核配对比（帧数）|")
        print("|---|---|---|---|---|---|---|---|---|---|---|")
        for run in RUNS:
            for arm in ARMS:
                e = arms.get(arm, {}).get(run)
                if e is None:
                    continue
                print(f"|{LABELS[run]}|{arm}|{e['rounds']}|{fmt(e['pcoreShare'], 2)}|{fmt(e['allMedianMs'], 1)}|{fmt(e['allP99Ms'], 1)}|{fmt(e.get('allRatio'))}|{e['pcoreFrames']}|"
                      f"{fmt(e['pcoreMedianMs'], 1)}|{fmt(e['pcoreP99Ms'], 1)}|{fmt(e.get('pairedPcoreRatio'))}（{e.get('pairedPcoreFrames', '-')}）|")
    for backend, rounds in ((b, r) for b, r in summary.items() if b != "pooled"):
        for round_name, arms in rounds.items():
            print(f"\n**{backend}，{round_name}**\n")
            print("|场景|臂|逐帧记录|逐帧状态|指令比|周期比|全部帧中位ms|全部帧p99 ms|总时间比|性能核帧数|性能核中位ms|性能核p99 ms|性能核配对比（帧数）|GHz中位|")
            print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
            for run in RUNS:
                for arm in ARMS:
                    s = arms.get(arm, {}).get(run)
                    if s is None:
                        continue
                    same = lambda key: "-" if key not in s else ("同" if s[key] else "异")
                    print(f"|{LABELS[run]}|{arm}|{same('recordSame')}|{same('stateSame')}|{fmt(s.get('instructionRatio'))}|{fmt(s.get('cycleRatio'))}|"
                          f"{fmt(s['allMedianMs'], 1)}|{fmt(s['allP99Ms'], 1)}|{fmt(s.get('totalTimeRatio'))}|{s['pcoreFrames']}/{s['frames']}|"
                          f"{fmt(s['pcoreMedianMs'], 1)}|{fmt(s['pcoreP99Ms'], 1)}|{fmt(s.get('pairedPcoreRatio'))}（{s.get('pairedPcoreFrames', '-')}）|{fmt(s['ghzMedian'], 2)}|")


if __name__ == "__main__":
    main()
