#!/usr/bin/env python3
"""perf-struct: where the 3.82x last-30-frame kinetic energy of 热启动+1e-5m+弦牛顿1e-3m in 1只 comes from (README
「审查与修复」P7). Reads the full records of base and of the knob arms (dyncompare.py's locations) for cost-1 and prints,
per frame, the body spin of base and of each arm and their ratio, the 20-frame growth factor of the spin (the tipping
instability of the round standing on its knot), and the last-30-frame kinetic energy ratio.
Usage: spinonset.py [<scene>]
"""
import statistics as st, sys
from dyncompare import load

KNOB = "opt-treesolve+par+scatter+tri+layout+outer"
ARMS = [("wt5c3", f"{KNOB}:knob-wt5c3-diagon"), ("warm", f"{KNOB}:knob-warm-diagon"), ("tol5", f"{KNOB}:knob-tol5-diagon"),
        ("wc3", f"{KNOB}:knob-wc3-diagon")]


def spin(frames, i):
    return frames[i]["bodies"][0]["spinAngularVelocity"]


def ke(frame):
    return sum(b["kineticEnergyJ"] for b in frame["bodies"])


def main(scene):
    base = load("base:base-portable-diagon", scene)
    arms = [(name, load(spec, scene)) for name, spec in ARMS]
    arms = [(n, f) for n, f in arms if f is not None]
    print("frame  base-spin  " + "  ".join(f"{n}-spin(ratio)" for n, _ in arms))
    for i in list(range(0, 6)) + [10, 20, 40, 80, 120, 160, 200, 239]:
        print(f"{i:5d}  {spin(base, i):.3e}  " + "  ".join(f"{spin(f, i):.3e}({spin(f, i) / spin(base, i):.3f})" for _, f in arms))
    growth = lambda f: st.median(spin(f, i + 20) / spin(f, i) for i in range(100, 219))
    print(f"20-frame spin growth (frames 100-239): base {growth(base):.3f}  " + "  ".join(f"{n} {growth(f):.3f}" for n, f in arms))
    for n, f in arms:
        ratio = [spin(f, i) / spin(base, i) for i in range(60, 240)]
        k30 = sum(ke(x) for x in f[-30:]) / sum(ke(x) for x in base[-30:])
        print(f"{n}: spin ratio frames 60-239 {min(ratio):.3f} to {max(ratio):.3f}; last-30 KE ratio {k30:.3f}")


main(sys.argv[1] if len(sys.argv) > 1 else "cost-1")
