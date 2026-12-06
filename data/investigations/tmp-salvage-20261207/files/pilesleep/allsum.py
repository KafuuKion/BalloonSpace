import re,sys,collections
f=sys.argv[1]
acc=collections.defaultdict(lambda:[0.0,0.0,0.0,0]); tot=collections.defaultdict(lambda:[0.0,0.0,0])
for line in open(f,errors='replace'):
    m=re.match(r'pall f\d+ (\S+) (\S+) ([-+\d.]+) ([-+\d.]+) ([\d.]+)',line)
    if not m: continue
    st,b,x,y,mg=m.group(1),m.group(2),float(m.group(3)),float(m.group(4)),float(m.group(5))
    a=acc[(st,b)]; a[0]+=x; a[1]+=y; a[2]=mg; a[3]+=1
for st in ['0.5预测','1预测+膜','1.7墙窗','1.9球间','2接触后','3面积后','4边后','5形状后','6.5附着','6.7后接触']:
    rows=[(b,v) for (s,b),v in acc.items() if s==st]
    if not rows: continue
    px=sum(v[0]/v[3]*v[2] for b,v in rows); py=sum(v[1]/v[3]*v[2] for b,v in rows); M=sum(v[2] for b,v in rows)
    print('%-8s pile momentum-weighted mean move x %+.3f y %+.3f um/substep | '%(st,px/M,py/M)+' '.join('%s(%+.2f,%+.2f)'%(b,v[0]/v[3],v[1]/v[3]) for b,v in sorted(rows)))
