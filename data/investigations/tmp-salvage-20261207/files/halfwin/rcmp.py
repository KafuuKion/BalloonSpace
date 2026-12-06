import csv, glob, sys
# rcmp.py <baseDir> <newDir>: wsweep m-*.csv cases (no spikes): changed list and aggregates by motion/height
def load(d):
    out={}
    for p in glob.glob(d+'/m-*.csv'):
        lines=[l for l in open(p) if not l.startswith('knobs') and not l.startswith('trace')]
        i=next((k for k,l in enumerate(lines) if l.startswith('family,')),None)
        if i is None: continue
        for r in csv.DictReader(lines[i:]): out[(r['family'],r['motion'],r['dir'],r['height'],r['g'],r['D'])]=r
    return out
a,b=load(sys.argv[1]),load(sys.argv[2])
keys=sorted(k for k in a if k in b)
f=lambda r,c: float(r[c])
cols=('popMax_mm','pushMax_mm','areaMin','areaEnd','layerEnd','throws','drops','dxEnd_mm','failed')
ch=[k for k in keys if any(a[k][c]!=b[k][c] for c in cols)]
print(f"n={len(keys)} changed={len(ch)}")
for k in ch:
    x,y=a[k],b[k]
    print(f"{'-'.join(k):40s} pop {f(x,'popMax_mm'):6.1f}->{f(y,'popMax_mm'):6.1f} push {f(x,'pushMax_mm'):6.1f}->{f(y,'pushMax_mm'):6.1f} area {x['areaMin']}->{y['areaMin']} end {x['layerEnd']}->{y['layerEnd']} thr {x['throws']}->{y['throws']} drop {x['drops']}->{y['drops']} fail {x['failed']}->{y['failed']}")
def agg(d,ks): return (sum(f(d[k],'popMax_mm')>40 for k in ks), round(max([f(d[k],'popMax_mm') for k in ks] or [0]),1), sum(f(d[k],'areaMin')<0.7 for k in ks), min([f(d[k],'areaMin') for k in ks] or [1]), sum(int(d[k]['throws']) for k in ks), sum(int(d[k]['drops']) for k in ks), sum(d[k]['failed']=='1' for k in ks))
print("pop>40, popmax, area<0.7, areamin, throws, drops, fails")
print("all base", agg(a,keys), "new", agg(b,keys))
print("changed base", agg(a,ch), "new", agg(b,ch))
