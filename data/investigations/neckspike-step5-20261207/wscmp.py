# wscmp.py base.summ fin.summ now.summ: per-row throws/selfX/spike frames and peaks, plus totals
import sys
def load(p):
    rows = {}
    for line in open(p, encoding='utf-8'):
        parts = [s.strip() for s in line.rstrip('\n').split('|')]
        if len(parts) < 8 or parts[0].startswith('motion'): continue
        key = ' '.join(parts[0].split())
        n, throw, rec, drop, fail = (int(x) for x in parts[1].split())
        selfx = parts[5].split()
        sp = parts[7].split()
        rows[key] = dict(throw=throw, rec=rec, drop=drop, fail=fail, selfx=int(selfx[0]),
                         out=int(sp[0]), opk=float(sp[1]), inn=int(sp[2]), ipk=float(sp[3]), n=n)
    return rows
B, F, N = (load(p) for p in sys.argv[1:4])
tot = {k: dict(n=0, throw=0, rec=0, drop=0, fail=0, selfx=0, out=0, opk=0.0, inn=0, ipk=0.0) for k in 'BFN'}
print(f'{"row":20} | {"base out pk in pk sX":>22} | {"fin out pk in pk sX":>22} | {"now out pk in pk sX":>22}')
for key in B:
    line = f'{key:20}'
    for tag, d in (('B', B), ('F', F), ('N', N)):
        r = d.get(key)
        if r is None: line += ' | missing'; continue
        t = tot[tag]
        for f in ('n', 'throw', 'rec', 'drop', 'fail', 'selfx', 'out', 'inn'): t[f] += r[f]
        t['opk'] = max(t['opk'], r['opk']); t['ipk'] = max(t['ipk'], r['ipk'])
        line += f' | {r["out"]:5} {r["opk"]:4.1f} {r["inn"]:4} {r["ipk"]:4.1f} {r["selfx"]:3}'
    print(line)
for tag, name in (('B', 'base'), ('F', 'fin'), ('N', 'now')):
    t = tot[tag]
    print(f'{name}: cases {t["n"]} throws {t["throw"]} recovered {t["rec"]} drops {t["drop"]} failed {t["fail"]} selfX {t["selfx"]} '
          f'outward frames {t["out"]} peak {t["opk"]} inward frames {t["inn"]} peak {t["ipk"]}')
