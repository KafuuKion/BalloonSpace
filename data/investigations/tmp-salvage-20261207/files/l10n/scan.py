import re,sys,glob,json
root=sys.argv[1]
def unesc(s):
    s=re.sub(r'\\u\{([0-9a-fA-F]+)\}',lambda m:chr(int(m.group(1),16)),s)
    return s.replace('\\"','"').replace('\\\\','\\').replace('\\n','\n').replace('\\t','\t')
lit=r'"((?:[^"\\\n]|\\.)*)"'
src=open(root+'/Sources/BalloonSpace/Localization.swift').read()
i=src.index('static let english'); j=src.index('static let japanese')
def keys(t):
    ks=[]
    for m in re.finditer(r'^\s*'+lit+r'\s*:\s*'+lit,t,re.M): ks.append(unesc(m.group(1)))
    # also inline pairs
    for m in re.finditer(r'(?<=[,\[])\s*'+lit+r'\s*:\s*'+lit+r'(?=\s*[,\]])',t): ks.append(unesc(m.group(1)))
    return ks
en=keys(src[i:j]); ja=keys(src[j:])
print('en',len(en),len(set(en)),'ja',len(ja),len(set(ja)),file=sys.stderr)
used={}
for f in glob.glob(root+'/Sources/BalloonSpace/**/*.swift',recursive=True):
    if f.endswith('Localization.swift'): continue
    t=open(f).read()
    for m in re.finditer(r'\bL\(\s*'+lit,t):
        used.setdefault(unesc(m.group(1)),f)
cjk=re.compile(r'[\u3040-\u30ff\u4e00-\u9fff]')
miss=[k for k in used if cjk.search(k) and (k not in set(en) or k not in set(ja))]
json.dump({'en':sorted(set(en)),'ja':sorted(set(ja)),'miss':miss,'used':used},open('scan.json','w'),ensure_ascii=False,indent=1)
print(len(used),len(miss),'missing en',sum(k not in set(en) for k in miss),'missing ja',sum(k not in set(ja) for k in miss))
print('en-ja',sorted(set(en)-set(ja))[:50]); print('ja-en',sorted(set(ja)-set(en))[:50])
