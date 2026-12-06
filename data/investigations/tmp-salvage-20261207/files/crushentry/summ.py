import csv, sys
lines = [l for l in open(sys.argv[1]) if not l.startswith('knobs') and not l.startswith('trace')]
i = next(k for k, l in enumerate(lines) if l.startswith('family,'))
rows = list(csv.DictReader(lines[i:]))
for r in rows:
    print(f"{r['family']:14s} {r['motion']:5s} {r['dir']} {r['height']:7s} g{r['g']} D{r['D']:6s} pop {float(r['popMax_mm']):6.1f} push {float(r['pushMax_mm']):6.1f} area {r['areaMin']} end {r['layerEnd']:6s} ret {r['returnFrame']:>4s} clr {r['clearFrame']:>4s} thr {r['throws']} drops {r['drops']} fail {r['failed']} {r['forced']}")
