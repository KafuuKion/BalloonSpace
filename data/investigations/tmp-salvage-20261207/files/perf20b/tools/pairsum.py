#!/usr/bin/env python3
# pairsum.py <toggles csv> : per-setting median and paired difference against "none" per round
import sys, statistics
rows=[]
for l in open(sys.argv[1]).read().split('\n')[1:]:
    if not l.strip(): continue
    p=l.split(','); rows.append((p[0], ','.join(p[1:-3]), float(p[-3]), float(p[-1])))
specs=[]
for r in rows:
    if r[1] not in specs: specs.append(r[1])
by={(r[0],r[1]):r[2] for r in rows}
rounds=sorted(set(r[0] for r in rows),key=int)
for s in specs:
    ks=[k for k in rounds if (k,s) in by and (k,'none') in by]
    xs=[by[(k,s)] for k in ks]; ld=[r[3] for r in rows if r[1]==s]
    d=[by[(k,s)]-by[(k,'none')] for k in ks]
    print('%-30s median %.2f min %.2f max %.2f | lower than none %d/%d, median paired diff %+.2f | load %.1f-%.1f'%(s,statistics.median(xs),min(xs),max(xs),sum(x<0 for x in d),len(d),statistics.median(d),min(ld),max(ld)))
