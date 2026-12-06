#!/usr/bin/env python3
# children.py <sample.txt> <parent substring> [depthLimit] -> aggregate main-thread samples of the direct children
# (merged by demangled name) of every node whose name contains the parent substring (nested same-name nodes merged).
import sys, re, subprocess, collections
path, parent = sys.argv[1], sys.argv[2]
L = open(path).read().split('\n')
start = next(i for i, l in enumerate(L) if l.startswith('Call graph:')) + 2
nodes = []
for l in L[start:]:
    if re.match(r'^    \d+ Thread_', l) or not l.strip(): break
    m = re.match(r'^([\s+!:|]*?)(\d+) (.*?)\s+\(in ([^)]+)\)', l)
    if m: nodes.append([len(m.group(1)), int(m.group(2)), m.group(3)])
dem = subprocess.run(['swift', 'demangle', '--simplified', '--compact'], input='\n'.join(n[2] for n in nodes), capture_output=True, text=True).stdout.split('\n')
for n, d in zip(nodes, dem): n[2] = re.sub(r'\(.*', '', d)
total = nodes[0][1]
agg = collections.Counter(); ptotal = 0
stack = []  # (depth, name)
for d, c, nm in nodes:
    while stack and stack[-1][0] >= d: stack.pop()
    # direct child of a parent node, where that parent is not itself nested inside an equal-name parent chain's child
    if stack and parent in stack[-1][1] and parent not in nm:
        # skip if an outer ancestor chain already counted (child of parent nested inside another parent's child)
        anc = [s for s in stack[:-1] if parent in s[1]]
        inner = any(parent not in s[1] for s in stack[stack.index(anc[0]) if anc else len(stack)-1:-1]) if anc else False
        if not inner:
            agg[nm] += c
    if parent in nm and not any(parent in s[1] for s in stack):
        ptotal += c
    stack.append((d, nm))
print('parent total %d (%.1f%% of %d)' % (ptotal, 100.0 * ptotal / total, total))
for nm, c in agg.most_common(40):
    print('%6d %5.1f%%  %s' % (c, 100.0 * c / total, nm[:120]))
