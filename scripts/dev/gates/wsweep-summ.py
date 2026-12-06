# summ.py <matrixdir> [--rows] : wsweep matrix summary joined with visible-spike events
# Spikes: visible outward runs, and visible inward runs not at an authored cleft (authored_deg <= -30),
# counted over frames after the window starts moving (phase moving/hold).
import csv, os, sys
from collections import defaultdict
d = sys.argv[1]
rows = list(csv.DictReader(open(os.path.join(d, 'all.csv'))))
def spikes(label):
    p = os.path.join(d, 'vsp', label + '.events.csv')
    out, inn, pk, ipk = set(), set(), 0.0, 0.0
    if not os.path.exists(p): return None
    for e in csv.DictReader(open(p)):
        if e['visible'] != '1' or e['phase'] == 'before': continue
        st = float(e['standoff_px'])
        try: a = float(e['authored_deg'])
        except ValueError: a = float('nan')
        if e['sign'] == '+': out.add(int(e['frame'])); pk = max(pk, st)
        elif not a <= -30: inn.add(int(e['frame'])); ipk = max(ipk, st)
    return len(out), pk, len(inn), ipk
for r in rows:
    lab = f"{r['family']}-{r['motion']}-{r['dir']}-{r['height']}-g{r['g']}-d{r['D']}"
    s = spikes(lab)
    r['vout'], r['vpk'], r['vin'], r['vipk'] = s if s else (-1, 0, -1, 0)
if '--rows' in sys.argv:
    cols = ['family','motion','dir','height','g','D','throws','recovered','forced','drops','failed','layerEnd','pushMax_mm','popMax_mm','dxEnd_mm',
            'behindEnd','insideEnd','insideMaxHold','clearFrame','returnFrame','selfXMax','selfXEnd','areaMin','vout','vpk','vin','vipk']
    print(','.join(cols))
    for r in rows: print(','.join(str(r[c]) if not isinstance(r[c], float) else f'{r[c]:.1f}' for c in cols))
    sys.exit()
# Group by motion/height/D (families, dirs, gravity pooled)
g = defaultdict(list)
for r in rows: g[(r['motion'], r['height'], float(r['D']))].append(r)
print(f"{'motion':6} {'height':7} {'D':>4} | n  throw rec drop fail | forced layers         | push_mm pop_mm | behind inside(end) insMaxHold clear | selfX max  end | areaMin | spikes out(fr,pk) in(fr,pk)")
for k in sorted(g):
    L = g[k]; n = len(L)
    th = sum(int(r['throws']) > 0 for r in L); rec = sum(int(r['recovered']) for r in L)
    dr = sum(int(r['drops']) for r in L); fa = sum(r['failed'] == '1' for r in L)
    forced = defaultdict(int)
    for r in L:
        for f in r['forced'].split('/'):
            if f: forced[f] += 1
    fs = ' '.join(f'{a}x{b}' for a, b in sorted(forced.items()))
    push = max(float(r['pushMax_mm']) for r in L); pop = max(float(r['popMax_mm']) for r in L)
    beh = sum(int(r['behindEnd']) > 0 for r in L); ins = sum(int(r['insideEnd']) > 0 for r in L)
    imh = max(int(r['insideMaxHold']) for r in L); clr = max(int(r['clearFrame']) for r in L)
    sx = max(int(r['selfXMax']) for r in L); sxe = sum(int(r['selfXEnd']) > 0 for r in L)
    am = min(float(r['areaMin']) for r in L)
    vo = sum(int(r['vout']) for r in L); vp = max(float(r['vpk']) for r in L)
    vi = sum(int(r['vin']) for r in L); vip = max(float(r['vipk']) for r in L)
    print(f"{k[0]:6} {k[1]:7} {k[2]:4} | {n:2} {th:4} {rec:3} {dr:4} {fa:4} | {fs[:21]:21} | {push:7.0f} {pop:6.0f} | {beh:6} {ins:6} {imh:10} {clr:5} | {sx:9} {sxe:4} | {am:7.3f} | {vo:5} {vp:4.1f} {vi:5} {vip:4.1f}")
