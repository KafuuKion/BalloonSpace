import re, sys
# usage: cmp.py old.log new.log  -> per-test status/known/issue counts, side by side, differences marked
pat = re.compile(r'Test (\S+\([^)]*\))(?: with (\d+) test cases?)? (passed|failed) after ([0-9.]+) seconds(?: with (\d+) (known )?issues?)?')
def load(path):
    out = {}
    for line in open(path, encoding='utf-8', errors='replace'):
        m = pat.search(line)
        if not m: continue
        name, cases, st, secs, n, known = m.groups()
        out[name] = (st, int(n or 0) if known else 0, int(n or 0) if (n and not known) else 0, float(secs), cases or '')
    return out
a, b = load(sys.argv[1]), load(sys.argv[2])
same = 0
for name in sorted(set(a) | set(b)):
    x, y = a.get(name), b.get(name)
    fx = f"{x[0]} known {x[1]} issues {x[2]} cases {x[4]} {x[3]:.0f}s" if x else "-"
    fy = f"{y[0]} known {y[1]} issues {y[2]} cases {y[4]} {y[3]:.0f}s" if y else "-"
    differs = (x is None) != (y is None) or (x and y and x[:3] != y[:3])
    if differs: print(f"DIFF {name}: {fx}  ->  {fy}")
    else: same += 1
print(f"{same} tests with the same status/known/issue counts; {len(a)} old, {len(b)} new")
