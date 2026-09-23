import os,sys,time,json,numpy as np
os.environ.setdefault('EXT','1'); 
exec(open(os.environ['TMPDIR']+'/hsb-c/hsb_final.py').read().split("if __name__")[0])
REF=bool(int(os.environ.get('REFIT','1')))
def holecert(r):
    V=r['_V']; T=r['_T']; s0=r['s0M']; kh=r['_kh']; out=[]
    for w,c in r['_holes']:
        m=np.inf
        for t in T:
            p=V[t]; e1=p[1]-p[0]; e2=p[2]-p[0]; A=np.array([e1,e2]); g=np.linalg.solve(A,[w[t[1]]-w[t[0]],w[t[2]]-w[t[0]]])
            x=p.mean(0); wc=w[t].mean(); m=min(m,s0+(kh-s0)*(wc+np.dot(x-c,g)))
        out.append(m)
    return out
shapes=sys.argv[2:]; rho=float(sys.argv[1]); allres={}
for sh in shapes:
    t0=time.time(); r=run(sh,rho,1.5,refit=REF); dt=time.time()-t0
    o={k:v for k,v in r.items() if not k.startswith('_')}; o['sec']=dt; o['holeCertMin']=holecert(r) if r['_holes'] else None
    allres[sh]=o; print(json.dumps(o,default=float))
json.dump(allres,open(os.environ['TMPDIR']+f'/hsb-c/final_rho{rho}_refit{int(REF)}.json','w'),indent=1,default=float)
