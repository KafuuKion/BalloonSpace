import re,sys
# kesum.py file [f0 f1 f2]: per stage KE change summed over compression (f0..f1) and rebound (f1+1..f2)
f=sys.argv[1]; a,b,c=[int(x) for x in sys.argv[2:5]]
ph=[{},{}]
for l in open(f):
    fr=int(re.match(r'feelstage f(\d+)',l).group(1))
    if fr<a or fr>c: continue
    k=0 if fr<=b else 1
    for name,v in re.findall(r' (\S+) ([+-]\d+)',l.split('|')[1]):
        ph[k][name]=ph[k].get(name,0)+int(v)
for k,lab in enumerate(['compress','rebound']):
    print(lab,' '.join('%s %+d'%(n,v) for n,v in sorted(ph[k].items(),key=lambda x:-abs(x[1]))))
