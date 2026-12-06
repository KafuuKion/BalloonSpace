import sys,re
for p in sys.argv[1:]:
    out=[]; state=0
    for line in open(p).read().split('\n'):
        if line.startswith('<<<<<<< '): state=1; continue
        if state and line.startswith('======='): state=2; continue
        if state and line.startswith('>>>>>>> '): state=0; continue
        out.append(line)
    open(p,'w').write('\n'.join(out))
    print(p, 'markers left:', sum(1 for l in out if l.startswith(('<<<<<<<','>>>>>>>','======='))))
