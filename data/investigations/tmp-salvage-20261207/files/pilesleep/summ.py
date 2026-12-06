#!/usr/bin/env python3
"""summ.py <dir>...: per variant and pile size, per layout: 'S@t' (all asleep, first at t s) or
'a/n w' (a asleep of n at the end, worst awake balloon peak vertex speed w mm/s in the last trace line).
Totals per variant and size: piles asleep, piles with worst > 60 mm/s (about 1 mm/frame, visible)."""
import os, re, sys, collections
R = re.compile(r't=\s*([\d.]+) asleep \[([^\]]*)\] \| (.*)')
rows = collections.defaultdict(dict)   # (variant, N) -> layout -> cell
for d in sys.argv[1:]:
    for f in sorted(os.listdir(d)):
        if not f.endswith('.txt') or not f.startswith('N'): continue
        m = re.match(r'N(\d+)-L(\d+)-(.*)\.txt', f)
        n, l, v = int(m.group(1)), int(m.group(2)), m.group(3)
        lines = open(os.path.join(d, f), errors='replace').read().splitlines()
        tr = [R.match(x) for x in lines if x.startswith('t=')]
        tr = [x for x in tr if x]
        ok = bool(lines) and lines[-1].strip() == 'EXIT 0'
        if not tr: rows[(v, n)][l] = ('-', False, 0, None); continue
        first = None
        for x in tr:
            ids = [i for i in x.group(2).split(',') if i.strip()]
            if len(ids) == len(x.group(3).split()) and first is None: first = float(x.group(1))
        last = tr[-1]
        ids = [i for i in last.group(2).split(',') if i.strip()]
        sp = [float(s.split(':')[1]) for s in last.group(3).split()]
        nb = len(sp)
        asleep = len(ids) == nb
        worst = max(sp) if sp else 0
        cell = f'S@{first:.0f}' if asleep and first is not None else f'{len(ids)}/{nb} {worst:.0f}'
        if not ok: cell += '!'
        rows[(v, n)][l] = (cell, asleep, worst, ok)
for (v, n) in sorted(rows, key=lambda k: (k[0], k[1])):
    r = rows[(v, n)]
    a = sum(1 for c in r.values() if c[1]); vis = sum(1 for c in r.values() if not c[1] and c[2] > 60)
    print(f'{v:34s} N{n:<3d} asleep {a}/{len(r)} vis {vis} | ' + ' | '.join(f'L{l} {r[l][0]:>9s}' for l in sorted(r)))
