import re, sys, collections
# projcmp.py <scan with projection> <scan without>: per family visible/marginal frames and peaks, side by side
def load(p):
    rows = {}
    for line in open(p):
        m = re.match(r'(\S+): frames (\d+), visible (\d+), marginal (\d+), peak ([+-]?[\d.]+) px f(-?\d+) v(-?\d+)', line)
        if m: rows[m.group(1)] = (int(m.group(3)), int(m.group(4)), float(m.group(5)))
    return rows
a, b = load(sys.argv[1]), load(sys.argv[2])
fam = collections.OrderedDict()
for k in a:
    f = k.split('-cover-')[0]
    s = fam.setdefault(f, [0, 0, 0, 0, 0.0, 0.0, 0, 0])
    va, ma, pa = a[k]; vb, mb, pb = b.get(k, (0, 0, 0.0))
    s[0] += va; s[1] += vb; s[2] += ma; s[3] += mb
    s[4] = max(s[4], abs(pa)); s[5] = max(s[5], abs(pb))
    s[6] += 1; s[7] += 1 if va > vb else 0
print('family | cases | visible on -> off | marginal on -> off | peak on -> off (px) | cases with fewer visible when off')
tot = [0, 0, 0, 0]
for f, s in fam.items():
    print('%s | %d | %d -> %d | %d -> %d | %.1f -> %.1f | %d' % (f, s[6], s[0], s[1], s[2], s[3], s[4], s[5], s[7]))
    for i in range(4): tot[i] += s[i]
print('all | %d | %d -> %d | %d -> %d' % (len(a), tot[0], tot[1], tot[2], tot[3]))
for k in a:
    if a[k][0] != b.get(k, (None,))[0] and abs(a[k][0] - b[k][0]) >= 10: print('  ', k, a[k], '->', b[k])
