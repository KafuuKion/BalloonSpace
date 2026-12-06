#!/usr/bin/env python3
# lines.py <name prefix> <sample.txt>... : all threads; self samples (count minus children) of frames whose name starts
# with the prefix, keyed by source file:line, largest first.
import sys, re, collections
par = sys.argv[1]; files = sys.argv[2:]
selfc = collections.Counter()
for path in files:
    L = open(path).read().split('\n')
    start = next(i for i, l in enumerate(L) if l.startswith('Call graph:')) + 1
    stack = []  # [depth, name, src, count, childsum]
    def close(entry):
        if entry[1].startswith(par): selfc[entry[2]] += entry[3] - entry[4]
    for l in L[start:]:
        if not l.strip(): break
        if re.match(r'^    \d+ Thread_', l):
            while stack: close(stack.pop())
            continue
        m = re.match(r'^([\s+!:|]*?)(\d+) (.*?)\s+\(in [^)]+\)\s*\+\s*\d+\s+\[[^\]]*\]\s*(\S*)', l)
        if not m: continue
        d, c, n, src = len(m.group(1)), int(m.group(2)), m.group(3), m.group(4)
        while stack and stack[-1][0] >= d: close(stack.pop())
        if stack: stack[-1][4] += c
        stack.append([d, n, src, c, 0])
    while stack: close(stack.pop())
tot = sum(selfc.values()); print("self samples", tot)
for src, c in selfc.most_common(25): print(f"{c:6d}  {src}")
