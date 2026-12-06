import csv, sys
def load(f):
    lines=[l for l in open(f) if not l.startswith(('knobs','trace'))]
    i=next(k for k,l in enumerate(lines) if l.startswith('family,'))
    return {(r['family'],r['dir'],r['height'],r['g'],r['D']):r for r in csv.DictReader(lines[i:])}
a=load(sys.argv[1]); b=load(sys.argv[2])
keys=[k for k in a if k in b]
cols=['popMax_mm','areaMin','layerEnd','returnFrame','throws','drops','failed','pushMax_mm','clearFrame']
same=0; rows=[]
for k in keys:
    if all(a[k][c]==b[k][c] for c in cols): same+=1; continue
    rows.append(k)
print(f"{len(keys)} cases, {same} identical in {cols}")
def s(r): return f"pop {float(r['popMax_mm']):6.1f} area {float(r['areaMin']):6.3f} {r['layerEnd']:6s} ret {r['returnFrame']:>4s} thr {r['throws']:>3s} drop {r['drops']:>3s} fail {r['failed']}"
for k in rows: print(f"{' '.join(k):30s} | {s(a[k])} | {s(b[k])}")
import statistics
for name,d in (('A',a),('B',b)):
    P=[float(d[k]['popMax_mm']) for k in keys]; A=[float(d[k]['areaMin']) for k in keys]
    print(name, 'pop>=60:', sum(p>=60 for p in P), 'pop>=30:', sum(p>=30 for p in P), 'area<0.7:', sum(x<0.7 for x in A), 'area<0.5:', sum(x<0.5 for x in A),
          'fails', sum(d[k]['failed']=='1' for k in keys), 'drops', sum(int(d[k]['drops']) for k in keys), 'throws', sum(int(d[k]['throws']) for k in keys))
