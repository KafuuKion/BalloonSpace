import csv, sys
def load(d):
    L=[l for l in open(d+'/cases.csv') if l.startswith('C,')]
    rows=list(csv.reader(L)); h=rows[0]
    out={}
    for r in rows[1:]:
        r=dict(zip(h,r)); out[(r['family'],r['motion'],r['dir'],r['g'],r['D'],r['frac'])]=r
    return out
a=load(sys.argv[1]); b=load(sys.argv[2])
cols=['retreats','releases','layerEnd','jerkMaxOut_mm','areaMinOut','throws','drops','failed']
diff=[k for k in a if k in b and any(a[k][c]!=b[k][c] for c in cols)]
print(f"{len(a)} cases, {len(diff)} differ in {cols}")
def s(r): return f"ret {r['retreats']:>2} rel {r['releases']:>2} {r['layerEnd']:6} jerkOut {float(r['jerkMaxOut_mm']):6.1f} areaOut {float(r['areaMinOut']):.3f} thr {r['throws']} drop {r['drops']} fail {r['failed']}"
for k in sorted(diff): print(f"{' '.join(k):38} | {s(a[k])} | {s(b[k])}")
for n,d in (('A',a),('B',b)):
    J=[float(r['jerkMaxOut_mm']) for r in d.values()]; A=[float(r['areaMinOut']) for r in d.values()]
    print(n,'jerkOut>=60',sum(j>=60 for j in J),'>=100',sum(j>=100 for j in J),'areaOut<0.7',sum(x<0.7 for x in A),'<0.5',sum(x<0.5 for x in A),
      'throws',sum(int(r['throws']) for r in d.values()),'drops',sum(int(r['drops']) for r in d.values()),'fails',sum(r['failed']=='1' for r in d.values()))
