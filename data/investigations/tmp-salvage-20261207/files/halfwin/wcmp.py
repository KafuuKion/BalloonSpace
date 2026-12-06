import csv, io, subprocess, sys
# wcmp.py <baseMatrixDir> <newMatrixDir> [--list]: join wsweep-summ --rows; changed cases, better/worse, aggregates
S='~/Documents/Dev/BalloonSpace/data/worktrees/halfwin/scripts/dev/gates/wsweep-summ.py'
def rows(d):
    out=subprocess.run(['python3',S,d,'--rows'],capture_output=True,text=True).stdout
    return {(r['family'],r['motion'],r['dir'],r['height'],r['g'],r['D']):r for r in csv.DictReader(io.StringIO(out))}
a,b=rows(sys.argv[1]),rows(sys.argv[2])
keys=[k for k in a if k in b]
cols=('throws','recovered','drops','failed','layerEnd','pushMax_mm','popMax_mm','areaMin','vout','vpk','vin','vipk','dxEnd_mm')
f=lambda r,c: float(r[c])
ch=[k for k in keys if any(a[k][c]!=b[k][c] for c in cols)]
print(f"n={len(keys)} changed={len(ch)}")
def agg(d,ks):
    return dict(pop40=sum(f(d[k],'popMax_mm')>40 for k in ks), popmax=max([f(d[k],'popMax_mm') for k in ks] or [0]),
        area07=sum(f(d[k],'areaMin')<0.7 for k in ks), areamin=min([f(d[k],'areaMin') for k in ks] or [1]),
        throws=sum(int(d[k]['throws']) for k in ks), drops=sum(int(d[k]['drops']) for k in ks), fails=sum(d[k]['failed']=='1' for k in ks),
        vout=sum(max(0,int(d[k]['vout'])) for k in ks), vpk=max([f(d[k],'vpk') for k in ks] or [0]),
        vin=sum(max(0,int(d[k]['vin'])) for k in ks), vipk=max([f(d[k],'vipk') for k in ks] or [0]))
print("all     base", agg(a,keys)); print("all     new ", agg(b,keys))
print("changed base", agg(a,ch)); print("changed new ", agg(b,ch))
pw=sum(f(b[k],'popMax_mm')>f(a[k],'popMax_mm')+5 for k in ch); pb=sum(f(b[k],'popMax_mm')<f(a[k],'popMax_mm')-5 for k in ch)
aw=sum(f(b[k],'areaMin')<f(a[k],'areaMin')-0.02 for k in ch); ab=sum(f(b[k],'areaMin')>f(a[k],'areaMin')+0.02 for k in ch)
sw=sum(f(b[k],'vpk')>f(a[k],'vpk')+1 or f(b[k],'vipk')>f(a[k],'vipk')+1 for k in ch)
print(f"changed: pop worse(>5mm) {pw} better {pb}; area worse(>0.02) {aw} better {ab}; spike peak worse(>1px) {sw}")
if '--list' in sys.argv:
    for k in ch:
        x,y=a[k],b[k]
        print(f"{'-'.join(k):40s} pop {f(x,'popMax_mm'):6.1f}->{f(y,'popMax_mm'):6.1f} push {f(x,'pushMax_mm'):6.1f}->{f(y,'pushMax_mm'):6.1f} area {x['areaMin']}->{y['areaMin']} end {x['layerEnd']}->{y['layerEnd']} thr {x['throws']}->{y['throws']} drop {x['drops']}->{y['drops']} out {x['vout']}/{x['vpk']}->{y['vout']}/{y['vpk']} in {x['vin']}/{x['vipk']}->{y['vin']}/{y['vipk']}")
