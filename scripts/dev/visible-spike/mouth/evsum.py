# evsum.py <events.csv> [+|-]: visible runs grouped by vertex: frames, frame span, peak px, knot mm, contact share
import csv, sys, collections
sign = sys.argv[2] if len(sys.argv) > 2 else '-'
g = collections.defaultdict(list)
for e in csv.DictReader(open(sys.argv[1])):
    if e['visible'] != '1' or e['sign'] != sign: continue
    try: a = float(e['authored_deg'])
    except ValueError: a = float('nan')
    if sign == '-' and a <= -30: continue
    g[int(e['v'])].append(e)
for v, es in sorted(g.items(), key=lambda kv: -len(kv[1])):
    fr = sorted(set(int(e['frame']) for e in es))
    print('v%-4d frames %4d  f%d-%d  peak %.2f px  knot %.1f mm  contact %d/%d  phases %s' % (
        v, len(fr), fr[0], fr[-1], max(float(e['standoff_px']) for e in es), min(float(e['knot_mm']) for e in es),
        sum(e['contact'] != '0' for e in es), len(es), ','.join(sorted(set(e['phase'] for e in es)))))
