import re,sys
for f in sys.argv[1:]:
    out=[]
    for line in open(f,errors='replace'):
        m=re.match(r't=\s*([\d.]+) asleep \[([^\]]*)\] \| (.*)',line)
        if not m: continue
        sp=[float(s.split(':')[1]) for s in m.group(3).split()]
        n=len([i for i in m.group(2).split(',') if i.strip()])
        out.append('%s:%.0f%s'%(m.group(1).split('.')[0],max(sp),'z%d'%n if n else ''))
    print(f.split('/')[-1][:-4], ' '.join(out))
