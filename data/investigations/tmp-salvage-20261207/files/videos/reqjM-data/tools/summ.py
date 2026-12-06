#!/usr/bin/env python3
"""Compare reqj runs: summ.py <runA> [<runB> ...] ; each run dir holds <family>/reqj-samples.csv."""
import csv, sys, os, glob

FAMS = ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"]
PENV = 101325.0


def load(run):
    rows = {}
    for fam in FAMS:
        p = os.path.join(run, fam, "reqj-samples.csv")
        if not os.path.exists(p):
            continue
        with open(p) as f:
            for r in csv.DictReader(f):
                rows[(r["family"], r["scenario"], r["label"])] = r
    return rows


def frames(run, fam, scen):
    p = os.path.join(run, fam, f"reqj-{fam}-{scen}.csv")
    if not os.path.exists(p):
        return []
    with open(p) as f:
        return list(csv.DictReader(f))


def fl(r, k):
    try:
        return float(r[k])
    except Exception:
        return float("nan")


def main():
    runs = sys.argv[1:]
    data = [load(r) for r in runs]
    names = [os.path.basename(r.rstrip("/")) for r in runs]
    cols = [("area", 1e4, "%7.1f"), ("dP", 1, "%7.0f"), ("lenA", 1e3, "%5.1f"), ("matLen", 1e3, "%5.1f"),
            ("matMid", 1e3, "%5.1f"), ("matEnd", 1e3, "%5.1f"), ("wKnot", 1e3, "%5.1f"), ("w10", 1e3, "%5.1f"),
            ("w20", 1e3, "%5.1f"), ("w30", 1e3, "%5.1f"), ("dip", 1, "%5.2f"), ("jag", 1, "%5.0f"), ("jagN", 1, "%4.0f")]
    states = [("cycle", "def"), ("cycle", "std0"), ("cycle", "max"), ("cycle", "def2"),
              ("hsqz", "sqz"), ("hsqz0", "sqz"), ("hsqz100", "sqz"),
              ("neck0", "sqz"), ("neck100", "sqz"), ("neck0", "max"), ("neck100", "max")]
    print("units: area cm2, dP Pa (reported), lengths/widths mm, dip ratio, jag deg (max turn 4-90 mm from knot), jagN (#>45deg)")
    print("Pliv: isothermal gauge pressure of the same gas in the live area (V ~ (A-Adef)^1.5), Pa")
    for fam in FAMS:
        print(f"-- {fam}")
        hdr = "   %-8s %-6s %-10s" % ("scen", "state", "run") + " ".join(("%7s" if c[0] in ("area", "dP") else "%5s") % c[0] for c in cols) + "    Pliv"
        print(hdr)
        for scen, st in states:
            for name, d in zip(names, data):
                r = d.get((fam, scen, st))
                if r is None:
                    # sqz in neck0/neck100 is not sampled; use the last hold frame
                    if st == "sqz":
                        fr = [x for x in frames(os.path.join(runs[names.index(name)]), fam, scen) if x["phase"] == "hold"]
                        if fr:
                            r = fr[-1]
                    if r is None:
                        continue
                vals = []
                for c, mul, fmt in cols:
                    vals.append(fmt % (fl(r, c) * mul))
                pliv = ""
                std = d.get((fam, "asset", "kf-deflated"))
                s0 = d.get((fam, scen, "std0")) or d.get((fam, "cycle", "std0"))
                if std and s0 and st == "sqz":
                    ad, an, a = fl(std, "area"), fl(s0, "area"), fl(r, "area")
                    peq = fl(r, "dP")
                    v = ((a - ad) / (an - ad)) ** 1.5
                    pliv = "%7.0f" % ((peq + PENV) / v - PENV)
                print("   %-8s %-6s %-10s" % (scen, st, name) + " ".join(vals) + "  " + pliv)
        # per-frame jumps during squeeze/hold/retract (centroid-removed), all scenarios
        for name, run in zip(names, runs):
            out = []
            for scen in ["hsqz", "hsqz0", "hsqz100", "neck0", "neck100", "cycle"]:
                fr = frames(run, fam, scen)
                if not fr:
                    continue
                mj = {}
                for x in fr:
                    ph = x["phase"]
                    j = fl(x, "jump_mm")
                    if j == j:
                        mj[ph] = max(mj.get(ph, 0), j)
                big = sum(1 for x in fr if fl(x, "jump_mm") > 10 and x["phase"] in ("squeeze", "hold", "retract", "settle2"))
                out.append("%s sq/hold/ret %.1f/%.1f/%.1f >10mm:%d" % (scen, mj.get("squeeze", 0), mj.get("hold", 0), mj.get("retract", 0), big))
            print("   jumps[%s] " % name + "; ".join(out))


main()
