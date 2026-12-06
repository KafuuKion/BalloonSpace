# rpcount.py <label:rpopdir>...: rpop counts for the layerentry gates (base vs layerentry=1 vs 2).
# Cases (C rows): jerkMaxOut_mm >= 60 and areaMinOut < 0.7 are the case's own motion outside every release window,
# where the retreat entries happen. Releases (R rows): jerkMax_mm >= 60 and areaMin < 0.7 in the release window.
# Spikes: visible outward runs and visible inward runs not at an authored cleft (authored_deg <= -30), all frames.
# Per-case changes against the first label are listed for jerkOut / areaOut.
import csv, os, sys
specs = [a.split(':', 1) for a in sys.argv[1:]]
def rows(d, name, tag):
    p = os.path.join(d, name)
    if not os.path.exists(p): return []
    lines = [l for l in open(p) if l.startswith(tag + ',')]
    hdr = lines[0].strip().split(',')
    return [dict(zip(hdr, l.strip().split(','))) for l in lines[1:]]
def key(r):
    return f"{r['family']}-{r['motion']}-{r['dir']}-g{r['g']}-d{r['D']}-f{r['frac']}" + ('-so' if r['squeezeOff'] == '1' else '')
def spikes(d):
    fr, pk = 0, 0.0
    for p in os.listdir(os.path.join(d, 'vsp')):
        if not p.endswith('.events.csv'): continue
        s = set()
        for e in csv.DictReader(open(os.path.join(d, 'vsp', p))):
            if e['visible'] != '1': continue
            try: a = float(e['authored_deg'])
            except ValueError: a = float('nan')
            if e['sign'] == '+' or not a <= -30:
                s.add(int(e['frame'])); pk = max(pk, float(e['standoff_px']))
        fr += len(s)
    return fr, pk
data = {}
for lab, d in specs:
    C = rows(d, 'cases.csv', 'C'); R = rows(d, 'rel.csv', 'R')
    data[lab] = {key(c): c for c in C}
    fr, pk = spikes(d)
    print(f"{lab:5} cases {len(C)} releases {len(R)} | throws {sum(int(c['throws']) for c in C)} drops {sum(int(c['drops']) for c in C)} "
          f"failed {sum(c['failed'] == '1' for c in C)} recovered {sum(int(c['recovered']) for c in C)} offNormalEnd {sum(c['layerEnd'] != 'normal' for c in C)} | "
          f"out: jerk>=60 {sum(float(c['jerkMaxOut_mm']) >= 60 for c in C)} max {max(float(c['jerkMaxOut_mm']) for c in C):.1f}, "
          f"area<0.7 {sum(float(c['areaMinOut']) < 0.7 for c in C)} min {min(float(c['areaMinOut']) for c in C):.3f} | "
          f"rel: jerk>=60 {sum(float(r['jerkMax_mm']) >= 60 for r in R)} max {max([float(r['jerkMax_mm']) for r in R], default=0):.1f}, "
          f"area<0.7 {sum(float(r['areaMin']) < 0.7 for r in R)} | spike frames {fr} peak {pk:.1f} px")
if len(specs) > 1:
    b = specs[0][0]
    for lab, _ in specs[1:]:
        ch = [(k, data[b][k], data[lab][k]) for k in data[b] if k in data[lab]
              and (data[b][k]['jerkMaxOut_mm'] != data[lab][k]['jerkMaxOut_mm'] or data[b][k]['areaMinOut'] != data[lab][k]['areaMinOut'])]
        print(f"\n{lab} vs {b}: {len(ch)} cases changed (jerkOut or areaOut)")
        for k, x, y in sorted(ch, key=lambda t: -abs(float(t[2]['jerkMaxOut_mm']) - float(t[1]['jerkMaxOut_mm'])))[:25]:
            print(f"  {k:45} jerkOut {float(x['jerkMaxOut_mm']):6.1f} -> {float(y['jerkMaxOut_mm']):6.1f}  areaOut {float(x['areaMinOut']):.3f} -> {float(y['areaMinOut']):.3f}"
                  f"  drops {x['drops']}->{y['drops']} recovered {x['recovered']}->{y['recovered']}")
