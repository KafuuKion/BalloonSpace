# rpbreak.py <baseDir> <newDir>: where an rpop run differs from the base.
# Spike frames (visible outward + inward not at an authored cleft, all frames) per motion and gravity; cases whose
# jerkMaxOut rose; cases whose end layer or release count changed; the top spike-frame increases per case.
import csv, os, sys
from collections import defaultdict
B, N = sys.argv[1], sys.argv[2]
def rows(d, name, tag):
    lines = [l for l in open(os.path.join(d, name)) if l.startswith(tag + ',')]
    hdr = lines[0].strip().split(',')
    return [dict(zip(hdr, l.strip().split(','))) for l in lines[1:]]
def key(r):
    return f"{r['family']}-{r['motion']}-{r['dir']}-g{r['g']}-d{r['D']}-f{r['frac']}" + ('-so' if r['squeezeOff'] == '1' else '')
def spk(d, label):
    p = os.path.join(d, 'vsp', label + '.events.csv'); s = set(); pk = 0.0
    if not os.path.exists(p): return s, pk
    for e in csv.DictReader(open(p)):
        if e['visible'] != '1': continue
        try: a = float(e['authored_deg'])
        except ValueError: a = float('nan')
        if e['sign'] == '+' or not a <= -30: s.add(int(e['frame'])); pk = max(pk, float(e['standoff_px']))
    return s, pk
cb = {key(c): c for c in rows(B, 'cases.csv', 'C')}; cn = {key(c): c for c in rows(N, 'cases.csv', 'C')}
rb = defaultdict(int); rn = defaultdict(int)
for r in rows(B, 'rel.csv', 'R'): rb[key(r)] += 1
for r in rows(N, 'rel.csv', 'R'): rn[key(r)] += 1
bym = defaultdict(lambda: [0, 0, 0.0, 0.0]); per = []
for k in cb:
    sb, pb = spk(B, k); sn, pn = spk(N, k)
    m = (cb[k]['motion'], cb[k]['g'])
    bym[m][0] += len(sb); bym[m][1] += len(sn); bym[m][2] = max(bym[m][2], pb); bym[m][3] = max(bym[m][3], pn)
    per.append((len(sn) - len(sb), k, len(sb), len(sn), pb, pn))
print("spike frames by motion, gravity: base -> new (peak px)")
for m in sorted(bym):
    v = bym[m]; print(f"  {m[0]:10} g{m[1]}  {v[0]:6} -> {v[1]:6}  ({v[2]:.1f} -> {v[3]:.1f})")
print("top spike-frame increases per case:")
for d, k, a, b, pa, pb in sorted(per, reverse=True)[:15]:
    c, n = cb[k], cn[k]
    print(f"  {k:42} {a:4} -> {b:4} (+{d})  peak {pa:.1f} -> {pb:.1f}  layerEnd {c['layerEnd']}->{n['layerEnd']}  releases {rb[k]}->{rn[k]}  frames {c['frames']}->{n['frames']}")
print("largest spike-frame decreases:")
for d, k, a, b, pa, pb in sorted(per)[:5]:
    print(f"  {k:42} {a:4} -> {b:4} ({d})  peak {pa:.1f} -> {pb:.1f}")
up = [(float(cn[k]['jerkMaxOut_mm']) - float(cb[k]['jerkMaxOut_mm']), k) for k in cb]
print("jerkOut rose in", sum(d > 0.05 for d, _ in up), "cases; largest:")
for d, k in sorted(up, reverse=True)[:8]:
    if d <= 0.05: break
    print(f"  {k:42} {float(cb[k]['jerkMaxOut_mm']):6.1f} -> {float(cn[k]['jerkMaxOut_mm']):6.1f}  areaOut {cb[k]['areaMinOut']} -> {cn[k]['areaMinOut']}")
print("areaOut fell in", sum(float(cn[k]['areaMinOut']) < float(cb[k]['areaMinOut']) - 1e-3 for k in cb), "cases; crossed below 0.7:",
      [k for k in cb if float(cn[k]['areaMinOut']) < 0.7 <= float(cb[k]['areaMinOut'])])
print("end layer changed:", [(k, cb[k]['layerEnd'], cn[k]['layerEnd']) for k in cb if cb[k]['layerEnd'] != cn[k]['layerEnd']])
print("release count changed:", [(k, rb[k], rn[k]) for k in cb if rb[k] != rn[k]])
print("max jerkOut case base:", max(cb, key=lambda k: float(cb[k]['jerkMaxOut_mm'])), " new:", max(cn, key=lambda k: float(cn[k]['jerkMaxOut_mm'])))
