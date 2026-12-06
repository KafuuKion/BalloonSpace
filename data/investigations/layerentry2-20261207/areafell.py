import os, sys
def rows(d):
    lines = [l for l in open(os.path.join(d, 'cases.csv')) if l.startswith('C,')]
    h = lines[0].strip().split(','); return [dict(zip(h, l.strip().split(','))) for l in lines[1:]]
def key(r): return f"{r['family']}-{r['motion']}-{r['dir']}-g{r['g']}-d{r['D']}-f{r['frac']}" + ('-so' if r['squeezeOff'] == '1' else '')
b = {key(r): r for r in rows(sys.argv[1])}
for lab, d in [a.split(':') for a in sys.argv[2:]]:
    n = {key(r): r for r in rows(d)}
    for k in b:
        if float(n[k]['areaMinOut']) < float(b[k]['areaMinOut']) - 1e-3:
            print(lab, k, 'areaOut', b[k]['areaMinOut'], '->', n[k]['areaMinOut'], 'jerkOut', b[k]['jerkMaxOut_mm'], '->', n[k]['jerkMaxOut_mm'])
