import re,sys,glob,json
root=sys.argv[1]
d=json.load(open('scan.json')); en=set(d['en']); ja=set(d['ja'])
cjk=re.compile(r'[\u3040-\u30ff\u4e00-\u9fff]')
lit=re.compile(r'"((?:[^"\\\n]|\\.)*)"')
def unesc(s):
    s=re.sub(r'\\u\{([0-9a-fA-F]+)\}',lambda m:chr(int(m.group(1),16)),s)
    return s.replace('\\"','"').replace('\\\\','\\')
res={}
for f in glob.glob(root+'/Sources/BalloonSpace/**/*.swift',recursive=True):
    if f.endswith('Localization.swift'): continue
    t=open(f).read()
    for m in re.finditer(r'(?<![A-Za-z0-9_.])L\(',t):
        i=m.end(); depth=1; j=i; instr=False
        while j<len(t) and depth:
            c=t[j]
            if instr:
                if c=='\\': j+=1
                elif c=='"': instr=False
            else:
                if c=='"': instr=True
                elif c=='(': depth+=1
                elif c==')': depth-=1
            j+=1
        for l in lit.findall(t[i:j-1]):
            k=unesc(l)
            if (k not in en or k not in ja): res[k]=f.split('BalloonSpace/')[-1]
for k,v in res.items(): print(repr(k),v)
print(len(res))
