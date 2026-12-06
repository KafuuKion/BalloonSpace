import csv,sys,collections
for f in sys.argv[1:]:
    rows=list(csv.DictReader(open(f)))
    by=collections.defaultdict(list)
    for r in rows: by[(r['balloon'],r['shape'])].append((int(r['frame']),float(r['cx_mm']),float(r['cy_mm'])))
    out=[]
    for k,v in sorted(by.items(),key=lambda x:int(x[0][0])):
        v.sort(); d=(v[-1][1]-v[0][1], v[-1][2]-v[0][2]); n=(v[-1][0]-v[0][0])/60
        out.append('%s%s %+.2f,%+.2f'%(k[1][:5],k[0],d[0]/n,d[1]/n))
    print(f.split('/')[-1],'mm/s over last %.1f s:'%n,' '.join(out))
