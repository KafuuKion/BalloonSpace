import re,sys,collections
for f in sys.argv[1:]:
    s=collections.OrderedDict(); n=collections.Counter()
    for line in open(f,errors='replace'):
        m=re.match(r'pstage f\d+ (\S+) max .* com\(([-+\d.]+),([-+\d.]+)\)um',line)
        if not m: continue
        k=m.group(1); x,y=float(m.group(2)),float(m.group(3))
        a=s.get(k,(0,0)); s[k]=(a[0]+x,a[1]+y); n[k]+=1
    print('==',f.split('/')[-1], ' '.join('%s(%+.1f,%+.1f)'%(k,v[0]/n[k],v[1]/n[k]) for k,v in s.items() if abs(v[0])+abs(v[1])>0.05*n[k]), 'um/substep')
