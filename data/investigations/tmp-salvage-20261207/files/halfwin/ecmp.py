import csv, sys
# ecmp.py <base.csv> <new.csv> [height]: changed cases and aggregate (pop>40, area<0.7) per height
def load(p):
    lines=[l for l in open(p) if not l.startswith('knobs') and not l.startswith('trace')]
    i=next(k for k,l in enumerate(lines) if l.startswith('family,'))
    return {(r['family'],r['height'],r['g'],r['D']):r for r in csv.DictReader(lines[i:])}
a,b=load(sys.argv[1]),load(sys.argv[2])
hf=sys.argv[3] if len(sys.argv)>3 else None
keys=[k for k in a if k in b and (hf is None or k[1]==hf)]
f=lambda r,c: float(r[c])
ch=0
for k in keys:
    x,y=a[k],b[k]
    same=all(x[c]==y[c] for c in ('popMax_mm','pushMax_mm','areaMin','areaEnd','layerEnd','throws','drops','dxEnd_mm'))
    if same: continue
    ch+=1
    print(f"{k[0]:13s} {k[1]:7s} g{k[2]} D{k[3]:4s} pop {f(x,'popMax_mm'):6.1f}->{f(y,'popMax_mm'):6.1f} push {f(x,'pushMax_mm'):6.1f}->{f(y,'pushMax_mm'):6.1f} area {x['areaMin']}->{y['areaMin']} end {x['layerEnd']}->{y['layerEnd']} thr {x['throws']}->{y['throws']} drops {x['drops']}->{y['drops']} fail {x['failed']}->{y['failed']}")
for h in sorted({k[1] for k in keys}):
    ks=[k for k in keys if k[1]==h]
    def agg(d):
        return (sum(f(d[k],'popMax_mm')>40 for k in ks), max(f(d[k],'popMax_mm') for k in ks), sum(f(d[k],'areaMin')<0.7 for k in ks), min(f(d[k],'areaMin') for k in ks), sum(int(d[k]['throws']) for k in ks), sum(int(d[k]['drops']) for k in ks), sum(d[k]['failed']=='1' for k in ks))
    print(f"[{h}] n={len(ks)} changed={sum(1 for k in ks if any(a[k][c]!=b[k][c] for c in ('popMax_mm','areaMin','layerEnd')))}  pop>40 / popmax / area<0.7 / areamin / throws / drops / fails: base {agg(a)} new {agg(b)}")
