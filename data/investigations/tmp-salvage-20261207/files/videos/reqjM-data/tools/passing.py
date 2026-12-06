import csv, sys
fams = ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"]
offrun, newrun = sys.argv[1], sys.argv[2]


def load(run, fam):
    d = {}
    for r in csv.DictReader(open(f"{run}/{fam}/reqj-samples.csv")):
        d[(r["scenario"], r["label"])] = r
    return d


cols = ["area", "lenA", "matLen", "matMid", "matEnd", "wKnot", "w10", "w20", "dip"]
mul = {"area": 1e4, "dip": 1}
print("passing items (cycle states after the squeeze; final values, max |final-off| over area cm2 / lengths mm / dip)")
for f in fams:
    a = load(offrun, f)
    b = load(newrun, f)
    out = []
    for lab in ["def", "std1", "max", "std2", "def2", "puff25"]:
        ra = a.get(("cycle", lab))
        rb = b.get(("cycle", lab))
        if not ra or not rb:
            continue
        diff = max(abs(float(ra[c]) - float(rb[c])) * (mul.get(c, 1e3)) for c in cols)
        out.append(f"{lab}: len {float(rb['matLen'])*1e3:.1f} mid {float(rb['matMid'])*1e3:.1f} knot {float(rb['wKnot'])*1e3:.1f} d{diff:.2f}")
    print(f"{f:14s}", " | ".join(out))
