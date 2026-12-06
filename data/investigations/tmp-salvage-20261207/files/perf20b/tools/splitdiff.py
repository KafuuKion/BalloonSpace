#!/usr/bin/env python3
# splitdiff.py <diff> <outdir> : split a git diff into A/B/C patches by (file, hunk index) groups.
import sys, re, os
src, out = sys.argv[1], sys.argv[2]
groups = {
 'ContactSolver.swift': {i: 'C' for i in range(4)},
 'PhysicsWorld.swift': {0:'C',1:'C',2:'A',3:'B',4:'A',5:'B',6:'B',7:'B',8:'B',9:'B',10:'B',11:'B',12:'B',13:'A',14:'B'},
 'SoftBalloon.swift': {0:'A',1:'A',2:'A',3:'A',4:'A',5:'B',6:'B',7:'B',8:'B',9:'B'},
}
text = open(src).read()
files = re.split(r'(?m)^(?=diff --git )', text)
res = {'A': [], 'B': [], 'C': []}
for f in files:
    if not f.strip(): continue
    name = re.match(r'diff --git a/(\S+)', f).group(1).split('/')[-1]
    parts = re.split(r'(?m)^(?=@@ )', f)
    header, hunks = parts[0], parts[1:]
    g = groups[name]
    assert len(hunks) == len(g), (name, len(hunks), len(g))
    for k in 'ABC':
        sel = [h for i, h in enumerate(hunks) if g[i] == k]
        if sel: res[k].append(header + ''.join(sel))
for k in 'ABC':
    open(os.path.join(out, k + '.diff'), 'w').write(''.join(res[k]))
    print(k, sum(len(x.splitlines()) for x in res[k]), 'lines')
