#!/usr/bin/env python3
# cands.py <log> [N]: summarize [k7-bound] cand lines; list the largest swings and the per-family distribution
import re, sys, collections
pat = re.compile(r'cand n=(\d+) of (\d+) amount=(\S+) motion=(\S+) scale=(\S+) angle=(\S+) old=(\S+) target=(\S+) lever=(\S+) endMotion=(\S+) pairs=(\d+) over=(\w+)')
rows = []
for l in open(sys.argv[1]):
    m = pat.search(l)
    if m:
        g = m.groups()
        rows.append(dict(n=int(g[0]), N=int(g[1]), amount=float(g[2]) * 1e3, motion=float(g[3]) * 1e3, scale=float(g[4]),
                         angle=float(g[5]), old=float(g[6]) * 1e3, target=float(g[7]) * 1e3, lever=float(g[8]) * 1e3,
                         endm=float(g[9]) * 1e3, over=g[11] == 'true'))
only = int(sys.argv[2]) if len(sys.argv) > 2 else None
by = collections.defaultdict(list)
for r in rows:
    if only is None or r['N'] == only: by[r['N']].append(r)
fmt = 'n=%(n)d amount=%(amount).2f motion=%(motion).2f scale=%(scale).2f angle=%(angle).2f old=%(old).3f target=%(target).2f lever=%(lever).1f endm=%(endm).2f over=%(over)s'
for N, rs in sorted(by.items()):
    cond = sorted(r['lever'] / max(r['old'], 1e-9) for r in rs)
    print('N=%d cands=%d over2x=%d lever/old med %.1f max %.1f' % (N, len(rs), sum(r['over'] for r in rs), cond[len(cond) // 2], cond[-1]))
    for r in sorted(rs, key=lambda r: -r['amount'])[:6]: print('  ' + fmt % r + ' lever/old=%.1f' % (r['lever'] / max(r['old'], 1e-9)))
