#!/usr/bin/env python3
# allthr.py <sample.txt>... [-t parent depth] [-- pattern...]
# -m: the -t tree counts the main thread only.
# Inclusive sample counts per demangled function over ALL threads (topmost occurrence per path), summed over files.
# Prints the main thread's sample total, the total of all threads, and each function's count (all threads) and its
# main-thread count. -t: merged subtree (all threads) under every topmost node whose name contains <parent>.
import sys, re, subprocess, collections
args = sys.argv[1:]
tree = None
mainOnly = '-m' in sys.argv
args = [a for a in args if a != '-m']
if '-t' in args:
    i = args.index('-t'); tree = (args[i+1], int(args[i+2])); args = args[:i] + args[i+3:]
pats = []
if '--' in args:
    i = args.index('--'); pats = args[i+1:]; args = args[:i]

def parse(path):
    L = open(path).read().split('\n')
    start = next(i for i, l in enumerate(L) if l.startswith('Call graph:')) + 1
    threads = []  # (isMain, total, nodes)
    cur = None
    for l in L[start:]:
        if not l.strip():
            break
        m = re.match(r'^    (\d+) (Thread_\S+)(.*)$', l)
        if m:
            cur = [('Main Thread' in l) or ('main-thread' in l), int(m.group(1)), []]
            threads.append(cur); continue
        m = re.match(r'^([\s+!:|]*?)(\d+) (.*?)\s+\(in ([^)]+)\)', l)
        if m and cur is not None:
            cur[2].append([len(m.group(1)), int(m.group(2)), m.group(3)])
    return threads

allthreads = []
for p in args:
    allthreads += parse(p)
names = sorted(set(x[2] for t in allthreads for x in t[2]))
dem = subprocess.run(['swift', 'demangle', '--simplified', '--compact'], input='\n'.join(names),
                     capture_output=True, text=True).stdout.split('\n')
dm = {a: re.sub(r'\(.*', '', b) for a, b in zip(names, dem)}
inc = collections.Counter(); incMain = collections.Counter()
mainTotal = sum(t[1] for t in allthreads if t[0]); allTotal = sum(t[1] for t in allthreads)
sub = collections.Counter()
for isMain, total, nodes in allthreads:
    stack = []  # (depth, name)
    for d, c, n in nodes:
        while stack and stack[-1][0] >= d: stack.pop()
        name = dm[n]
        if name not in [s[1] for s in stack]:
            inc[name] += c
            if isMain: incMain[name] += c
        stack.append((d, name))
    if tree and (isMain or not mainOnly):
        # merged subtree below topmost nodes containing parent
        par, depth = tree
        stack = []; inside = None
        for d, c, n in nodes:
            while stack and stack[-1][0] >= d: stack.pop()
            name = dm[n]
            if inside is not None and d <= inside: inside = None
            if inside is None and par in name:
                inside = d; base = len(stack)
                sub[(name,)] += c
            elif inside is not None:
                path = tuple(s[1] for s in stack[base:]) + (name,)
                if len(path) <= depth + 1 and name not in path[:-1]:
                    sub[path] += c
            stack.append((d, name))
print(f"threads {len(allthreads)} main samples {mainTotal} all samples {allTotal}")
if pats:
    for name, c in inc.most_common():
        if any(p in name for p in pats):
            print(f"{c:7d} all  {incMain[name]:6d} main  {name[:150]}")
if tree:
    for path in sorted(sub, key=lambda p: [(-sub.get(p[:k+1], 0), p[k]) for k in range(len(p))]):
        if sub[path] * 200 >= sub[path[:1]]:
            print(f"{sub[path]:7d} " + "  " * (len(path) - 1) + path[-1][:140])
