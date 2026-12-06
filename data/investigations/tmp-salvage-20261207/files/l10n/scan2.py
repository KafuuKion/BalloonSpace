import re,sys,glob,json
root=sys.argv[1]
d=json.load(open('scan.json')); en=set(d['en']); ja=set(d['ja'])
cjk=re.compile(r'[぀-ヿ一-鿿]')
lit=re.compile(r'"((?:[^"\\\n]|\\.)*)"')
out={}
for f in sorted(glob.glob(root+'/Sources/BalloonSpace/**/*.swift',recursive=True)):
    if f.endswith('Localization.swift'): continue
    for n,line in enumerate(open(f),1):
        # strip trailing // comment crudely: only if // outside string
        code=line
        s=line.strip()
        if s.startswith('//') or s.startswith('///') or s.startswith('*') : continue
        for m in lit.finditer(code):
            k=m.group(1)
            if cjk.search(k) and k not in en|ja:
                # check // before the match outside string
                pre=code[:m.start()]
                if '//' in pre and pre.count('"')%2==0: continue
                out.setdefault(k,[]).append(f.split('BalloonSpace/')[-1]+':'+str(n)+' '+s[:110])
for k,v in out.items(): print(repr(k),'|',v[0])
print(len(out))
