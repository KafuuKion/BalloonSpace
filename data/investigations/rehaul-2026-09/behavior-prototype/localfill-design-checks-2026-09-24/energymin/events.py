import sys,os; sys.path.insert(0,os.path.dirname(__file__))
import alloc; from alloc import *
import demo  # defines shapes; mode "none" -> no runs
alloc.FOPEN=0.5
def traj(sh,src,total=1.1,steps=440):
    v=[1e-6*c for c in sh.cap]; dV=total/steps; T=[]
    for it in range(steps):
        f=fills(sh,v); agg=max
        r_eff=[r*(1-sstep((agg(f[a],f[b])-FPK)/(alloc.FOPEN-FPK))) for (a,b,r) in sh.edges]
        for k,w in src.items(): v[k]+=dV*w
        relax(sh,v,r_eff); T.append(((it+1)*dV,fills(sh,v)))
    return T
which=sys.argv[1]
if which=="bunny":
    T=traj(demo.bunny,{0:1.0})
    pk=0;
    for V,f in T:
        if f[2]>0.05: print("bunny ear: head first >0.05 at V=%.4f; ear-tip max before that %.3f; ear at that step %.3f"%(V,pk,f[0])); break
        pk=max(pk,f[0])
    for V,f in T:
        if f[3]>0.1: print("bunny ear: right ear base >0.1 at V=%.4f, left ear %.3f head %.3f body %.3f"%(V,f[0],f[2],f[5])); break
    for V,f in T:
        if f[5]>0.1: print("bunny ear: body >0.1 at V=%.4f"%V); break
    V,f=[t for t in T if abs(t[0]-1.0)<1e-9][0]; print("bunny ear at V=1:",["%.4f"%x for x in f])
if which in("notes","notesS"):
    src={8:1.0} if which=="notes" else {8:0.97,7:0.03}
    T=traj(demo.notes,src)
    import pickle; pickle.dump(T,open("T_%s.pkl"%which,"wb"))
    pk=0
    for V,f in T:
        if f[7]>0.1: print("%s: RS1 first >0.1 at V=%.4f; RH max before %.3f"%(which,V,pk)); break
        pk=max(pk,f[8])
    prev=None
    for V,f in T:
        if f[0]>0.1 and prev is not None:
            print("%s: LH snap at V=%.4f; connectors before %s after %s"%(which,V,["%.3f"%x for x in prev[1:8]],["%.3f"%x for x in f[1:8]])); break
        prev=f
    V,f=[t for t in T if abs(t[0]-1.0)<1e-9][0]; print("%s at V=1: max|f-0.5|=%.2e"%(which,max(abs(x-0.5) for x in f)))
