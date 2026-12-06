#!/usr/bin/env python3
# incl.py <sample.txt>... [-- pattern...] : main-thread inclusive sample share of each demangled function (topmost
# occurrence per path), summed over several sample files; with patterns, only names containing any of them.
# Also: -t <parent> <depth> prints the merged subtree under every topmost node containing <parent>.
import sys, re, subprocess, collections
args = sys.argv[1:]
tree = None
if '-t' in args:
    i = args.index('-t'); tree = (args[i+1], int(args[i+2])); args = args[:i] + args[i+3:]
pats = []
if '--' in args:
    i = args.index('--'); pats = args[i+1:]; args = args[:i]
def parse(path):
    # The thread block that contains stepOwned with the most samples (the simulation thread).
    L = open(path).read().split('\n')
    cg = next(i for i, l in enumerate(L) if l.startswith('Call graph:'))
    heads = [i for i in range(cg + 1, len(L)) if re.match(r'^    \d+ Thread_', L[i])]
    best = None
    for h in heads:
        nodes = []
        for l in L[h + 1:]:
            if re.match(r'^    \d+ Thread_', l) or not l.strip(): break
            m = re.match(r'^([\s+!:|]*?)(\d+) (.*?)\s+\(in ([^)]+)\)', l)
            if m: nodes.append([len(m.group(1)), int(m.group(2)), m.group(3)])
        step = sum(c for d, c, nm in nodes if 'stepOwned' in nm and not any('stepOwned' in x[2] for x in nodes[:0]))
        top = max((c for d, c, nm in nodes if 'stepOwned' in nm), default=0)
        if best is None or top > best[0]: best = (top, nodes)
    return best[1], best[0]
allnodes = []; grand = 0
for p in args:
    n, t = parse(p); allnodes.append(n); grand += t
names = sorted(set(x[2] for n in allnodes for x in n))
dem = subprocess.run(['swift', 'demangle', '--simplified', '--compact'], input='\n'.join(names), capture_output=True, text=True).stdout.split('\n')
dm = {a: re.sub(r'\(.*', '', b) for a, b in zip(names, dem)}
inc = collections.Counter()
sub = collections.defaultdict(collections.Counter)
for nodes in allnodes:
    stack = []
    for d, c, nm in nodes:
        nm = dm[nm]
        while stack and stack[-1][0] >= d: stack.pop()
        names_on = set(s[1] for s in stack)
        if nm not in names_on: inc[nm] += c
        if tree:
            idx = [k for k, s in enumerate(stack) if tree[0] in s[1]]
            if idx:
                k0 = idx[0]; path = tuple(s[1] for s in stack[k0+1:]) + (nm,)
                if len(path) <= tree[1] and tree[0] not in nm: sub[path][''] += c
        stack.append((d, nm))
print('main-thread samples %d' % grand)
if tree:
    for path in sorted(sub, key=lambda p: p):
        c = sub[path]['']
        if 100.0 * c / grand >= 0.3: print('%6d %5.1f%%  %s%s' % (c, 100.0 * c / grand, '  ' * (len(path) - 1), path[-1][:110]))
    sys.exit()
for nm, c in inc.most_common():
    if pats and not any(p in nm for p in pats): continue
    if 100.0 * c / grand < 0.3: break
    print('%6d %5.1f%%  %s' % (c, 100.0 * c / grand, nm[:130]))
