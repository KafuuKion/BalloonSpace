#!/usr/bin/env python3
# usage: phasesum.py <label> [families]  -> per family, over the five fillscan runs fs-<label>-*:
# per phase max spike / frames > 60 deg / frames jag > 150 (only phases with something over 60 or jag)
# plus the overall line.
import csv, os, sys, collections
L = sys.argv[1]
T = os.environ['TMPDIR'] + '/balloonspace-claude/sidepress'
fams = sys.argv[2].split(',') if len(sys.argv) > 2 else ['round', 'heart', 'donut', 'bunny', 'notes', 'rabbit-cookie', 'treble']
tot = [0, 0, 0]
for f in fams:
    agg = collections.OrderedDict()
    for sc in ('cycle', 'injectn', 'inject', 'injecthold', 'injectsave'):
        p = '%s/fs-%s-%s/reqj-%s-%s.csv' % (T, L, sc, f, sc)
        if not os.path.exists(p):
            continue
        for r in csv.DictReader(open(p)):
            k = r['phase']; v = float(r['spike_deg']); jg = float(r['jag'])
            a = agg.setdefault(k, [0, 0, 0]); a[0] = max(a[0], v); a[1] += v > 60; a[2] += jg > 150
    bad = ['%s %.0f/%d/%d' % (k, a[0], a[1], a[2]) for k, a in agg.items() if a[1] or a[2]]
    n60 = sum(a[1] for a in agg.values()); n150 = sum(a[2] for a in agg.values())
    tot[1] += n60; tot[2] += n150
    print('%-6s %-6s >60 %4d  jag>150 %3d   %s' % (L, f[:6], n60, n150, '  '.join(bad)))
print('%-6s total  >60 %4d  jag>150 %3d   (phase max/frames>60/jag>150)' % (L, tot[1], tot[2]))
