import csv, sys
# esum.py <csv> [<csv>...]: per case pop/push/areaMin/layerEnd/throws; filter rows by argv flags
def load(p):
    lines=[l for l in open(p) if not l.startswith('knobs') and not l.startswith('trace')]
    i=next(k for k,l in enumerate(lines) if l.startswith('family,'))
    return list(csv.DictReader(lines[i:]))
for p in sys.argv[1:]:
    for r in load(p):
        print(f"{r['family']:13s} {r['height']:7s} g{r['g']} D{r['D']:4s} pop {float(r['popMax_mm']):6.1f} push {float(r['pushMax_mm']):6.1f} area {r['areaMin']} end {r['layerEnd']:6s} thr {r['throws']} drops {r['drops']} fail {r['failed']}")
