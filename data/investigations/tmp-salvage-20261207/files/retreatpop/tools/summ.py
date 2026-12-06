# summ.py <matrixdir> [--rows] [--pop MM] : rpop release map joined with visible-spike events in each release window
# A release window is the release frame and the --win frames after it (30; older maps used 45 in the probe). Spikes: visible outward runs and visible inward
# runs not at an authored cleft (authored_deg <= -30), as in windowsweep/tools/summ.py.
import csv, os, sys
from collections import defaultdict
d = sys.argv[1]
pop = float(sys.argv[sys.argv.index('--pop') + 1]) if '--pop' in sys.argv else 20.0
WIN = int(sys.argv[sys.argv.index('--win') + 1]) if '--win' in sys.argv else 30
def rows(name, tag):
    out = []
    p = os.path.join(d, name)
    if not os.path.exists(p): return out
    lines = [l for l in open(p) if l.startswith(tag + ',')]
    hdr = lines[0].strip().split(',')
    for l in lines[1:]:
        v = l.strip().split(',')
        out.append(dict(zip(hdr, v)))
    return out
rel = rows('rel.csv', 'R'); cases = rows('cases.csv', 'C')
ev = {}
def events(label):
    if label in ev: return ev[label]
    p = os.path.join(d, 'vsp', label + '.events.csv'); L = []
    if os.path.exists(p):
        for e in csv.DictReader(open(p)):
            if e['visible'] != '1': continue
            try: a = float(e['authored_deg'])
            except ValueError: a = float('nan')
            if e['sign'] == '+' or not a <= -30: L.append((int(e['frame']), e['sign'], float(e['standoff_px'])))
    ev[label] = L; return L
def label(r):
    return f"{r['family']}-{r['motion']}-{r['dir']}-g{r['g']}-d{r['D']}-f{r['frac']}" + ('-so' if r['squeezeOff'] == '1' else '')
for r in rel:
    k = int(r['frame']); h = int(r.get('hitAt') or -1); end = k + WIN if h < 0 else k + h - 1
    E = [e for e in events(label(r)) if k <= e[0] <= end]
    r['spk'] = len(set(e[0] for e in E)); r['spkpk'] = max([e[2] for e in E], default=0.0)
    r['pop'] = float(r['jerkMax_mm']) >= pop
if '--rows' in sys.argv:
    cols = ['family','motion','dir','g','D','frac','squeezeOff','frame','phase','reason','coverage','allOverlap','blockerOverlap','retreated_s','inside','depth_mm','cut','wcut','wconf','area',
            'jerkPre_mm','jerkMax_mm','jerkAt','moveMax_mm','areaMin','areaMinAt','selfXMax','insideAt20','depthAt20_mm','reentered','hitAt','spk','spkpk']
    print(','.join(cols))
    for r in sorted(rel, key=lambda r: -float(r['jerkMax_mm'])):
        print(','.join(str(r.get(c, '')) if not isinstance(r.get(c), float) else f'{r[c]:.1f}' for c in cols))
    sys.exit()
g = defaultdict(list)
for r in rel: g[(r['motion'], r['reason'])].append(r)
print(f"pop = jerk >= {pop} mm/frame^2 in a release response window; spikes within {WIN} frames")
print(f"{'motion':8} {'reason':10} | rel pops | jerk max  p50 | move max | area min | inside>0 depth max | selfX | reent | spikes fr pk")
for k in sorted(g):
    L = g[k]; J = sorted(float(r['jerkMax_mm']) for r in L)
    print(f"{k[0]:8} {k[1]:10} | {len(L):3} {sum(r['pop'] for r in L):4} | {J[-1]:8.1f} {J[len(J)//2]:5.1f} | {max(float(r['moveMax_mm']) for r in L):8.1f} | "
          f"{min(float(r['areaMin']) for r in L):8.3f} | {sum(int(r['inside'])>0 for r in L):8} {max(float(r['depth_mm']) for r in L):9.1f} | "
          f"{max(int(r['selfXMax']) for r in L):5} | {sum(int(r['reentered']) for r in L):5} | {sum(r['spk'] for r in L):6} {max(r['spkpk'] for r in L):4.1f}")
nc = len(cases); fails = sum(c['failed'] == '1' for c in cases)
print(f"cases {nc}, releases {len(rel)}, pops {sum(r['pop'] for r in rel)}, failed {fails}, drops {sum(int(c['drops']) for c in cases)}, "
      f"throws {sum(int(c['throws']) for c in cases)}, ending off-normal {sum(c['layerEnd'] != 'normal' for c in cases)}, "
      f"jerk outside releases max {max(float(c['jerkMaxOut_mm']) for c in cases):.1f}")
