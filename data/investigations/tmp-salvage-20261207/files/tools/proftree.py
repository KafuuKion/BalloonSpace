#!/usr/bin/env python3
# usage: proftree.py <sample.txt> [min samples] [anchor substring] -> main-thread call tree from the anchor, nodes >= min, demangled
import sys, re, subprocess
path = sys.argv[1]; mn = int(sys.argv[2]) if len(sys.argv) > 2 else 100; anchor = sys.argv[3] if len(sys.argv) > 3 else 'stepOwned'
L = open(path).read().split('\n')
start = next(i for i, l in enumerate(L) if l.startswith('Call graph:')) + 2
nodes = []
for l in L[start:]:
    if re.match(r'^    \d+ Thread_', l) or not l.strip(): break
    m = re.match(r'^([\s+!:|]*?)(\d+) (.*?)\s+\(in ([^)]+)\)', l)
    if m: nodes.append((len(m.group(1)), int(m.group(2)), m.group(3), m.group(4)))
dem = subprocess.run(['swift', 'demangle', '--simplified', '--compact'], input='\n'.join(n[2] for n in nodes), capture_output=True, text=True).stdout.split('\n')
total = nodes[0][1] if nodes else 1
base = None
for (d, c, s, lib), nm in zip(nodes, dem):
    if base is None:
        if anchor in nm: base = d
        else: continue
    elif d <= base and anchor not in nm: break
    if c >= mn:
        nm = re.sub(r'\(.*', '', nm)
        print('%5d %5.1f%% %s%s' % (c, 100.0 * c / total, '  ' * ((d - base) // 2), nm[:110]))
