# neck5cmp.py <salvaged vcmp-base-fin.txt> <new vcmp-on.txt>: base | fin (AU, before the two defect fixes) | now
import sys
def rows(path, cols):
    r = {}
    for line in open(path, encoding='utf-8'):
        parts = [p.split() for p in line.rstrip('\n').split('|')]
        if len(parts) < 2 or not parts[0] or parts[0][0] == 'family': continue
        key = tuple(parts[0])
        r[key] = [parts[c] for c in cols]
    return r
old = rows(sys.argv[1], (1, 2))
new = rows(sys.argv[2], (1,))
keys = [k for k in old if k in new]
print(f'{"family":14} {"scen":8} | {"base out pk inn pk":>22} | {"fin out pk inn pk":>22} | {"now out pk inn pk":>22}')
diff = 0
for k in keys:
    b, f = old[k]; n = new[k][0]
    mark = '' if n == f else '  <- differs from fin'
    diff += n != f
    print(f'{" ".join(k[:2]) if len(k) > 1 else k[0]:23} | {" ".join(b):>22} | {" ".join(f):>22} | {" ".join(n):>22}{mark}')
print(f'rows {len(keys)}, rows differing from fin {diff}; missing in new {[k for k in old if k not in new]}')
