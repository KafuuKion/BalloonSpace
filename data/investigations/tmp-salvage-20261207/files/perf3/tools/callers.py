#!/usr/bin/env python3
# callers.py <name-substring> <levels> <sample.txt>... : main-thread samples of each caller chain (up to <levels>
# frames above the topmost node containing <name-substring>), merged across files.
import sys, re, subprocess, collections
target, levels, files = sys.argv[1], int(sys.argv[2]), sys.argv[3:]
agg = collections.Counter(); grand = 0
raw = []
for path in files:
    L = open(path).read().split('\n')
    start = next(i for i, l in enumerate(L) if l.startswith('Call graph:')) + 2
    grand += int(re.match(r'^\s+(\d+)', L[start-1]).group(1))
    nodes = []
    for l in L[start:]:
        if re.match(r'^    \d+ Thread_', l) or not l.strip(): break
        m = re.match(r'^([\s+!:|]*?)(\d+) (.*?)\s+\(in ([^)]+)\)', l)
        if m: nodes.append([len(m.group(1)), int(m.group(2)), m.group(3)])
    raw.append(nodes)
names = sorted(set(x[2] for n in raw for x in n))
dem = subprocess.run(['swift', 'demangle', '--simplified', '--compact'], input='\n'.join(names), capture_output=True, text=True).stdout.split('\n')
dm = {a: re.sub(r'\(.*', '', b) for a, b in zip(names, dem)}
skip = ('thunk', 'partial apply', '_dispatch', 'dispatch_apply', 'concurrentPerform', '_swift_dispatch')
for nodes in raw:
    stack = []
    for d, c, nm in nodes:
        nm = dm[nm]
        while stack and stack[-1][0] >= d: stack.pop()
        if target in nm and not any(target in s[1] for s in stack):
            chain = [s[1] for s in stack if not s[1].startswith(skip)][-levels:]
            agg[' < '.join(reversed(chain))] += c
        stack.append((d, nm))
tot = sum(agg.values())
print('%s: %d samples, %.1f%% of %d' % (target, tot, 100.0 * tot / grand, grand))
for k, c in agg.most_common(25):
    print('%6d %5.1f%%  %s' % (c, 100.0 * c / grand, k[:230]))
