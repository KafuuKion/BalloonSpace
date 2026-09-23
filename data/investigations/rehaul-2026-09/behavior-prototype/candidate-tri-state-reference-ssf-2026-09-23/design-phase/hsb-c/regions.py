import os,sys,numpy as np,json
os.environ.setdefault('EXT','1')
exec(open(os.environ['TMPDIR']+'/hsb-c/hsb_final.py').read().split("if __name__")[0])
for sh in sys.argv[1:]:
    d,kf=load(sh); r=run(sh,0.75,1.5,refit=True); n=r['_n']; P=r['_P']; D=r['_mats']['D'][:n]; M_=r['_mats']['M'][:n]
    regs=[(c['name'],c['vertexIDs'],'chamber') for c in d['chambers']]+[(t['name'],t['vertexIDs'],'throat') for t in d['throats']]
    worst=[]
    for nm,ids,kind in regs:
        vals=[]
        for s in np.linspace(-1,1,65):
            X=(1+s)*P+(-s)*D if s<=0 else (1-s)*P+s*M_
            X=(1+s)*P-s*D if s<=0 else (1-s)*P+s*M_
            vals.append(abs(sarea(X,ids)))
        vals=np.array(vals); drop=np.max(np.maximum.accumulate(vals)-vals)/vals.max()
        worst.append((nm,kind,round(float(drop),5),round(float(vals[0]/vals[32]),4),round(float(vals[-1]/vals[32]),4)))
    print(sh,worst)
