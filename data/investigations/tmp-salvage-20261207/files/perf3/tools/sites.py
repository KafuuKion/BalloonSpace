#!/usr/bin/env python3
# sites.py <parent name prefix> <sample.txt>... : main thread; samples of each direct child of the parent, keyed by the
# parent's source line (the call site), largest first.
import sys, re, collections
par = sys.argv[1]; files = sys.argv[2:]
site = collections.Counter(); total = 0
for path in files:
    L = open(path).read().split('\n')
    start = next(i for i, l in enumerate(L) if l.startswith('Call graph:')) + 1
    inMain = False; stack = []
    for l in L[start:]:
        if not l.strip(): break
        if re.match(r'^    \d+ Thread_', l): inMain = 'Main Thread' in l; stack = []; continue
        if not inMain: continue
        m = re.match(r'^([\s+!:|]*?)(\d+) (.*?)\s+\(in [^)]+\)\s*\+\s*\d+\s+\[[^\]]*\]\s*(\S*)', l)
        if not m: continue
        d, c, n, src = len(m.group(1)), int(m.group(2)), m.group(3), m.group(4)
        while stack and stack[-1][0] >= d: stack.pop()
        if stack and stack[-1][1].startswith(par):
            site[(stack[-1][2], re.sub(r'\(.*', '', n))] += c
        if n.startswith(par) and not any(s[1].startswith(par) for s in stack): total += c
        stack.append((d, n, src))
print("parent samples", total)
for (src, n), c in site.most_common(int(sys.argv[0] and 30)):
    print(f"{c:6d}  {src:24s} {n[:90]}")
