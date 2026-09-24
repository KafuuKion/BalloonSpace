from fem import *
import sys
for s in ['round','notes','donut','heart']:
    g=load(s); K=stiffness(g); mu=20/np.sqrt(g['A'])
    for name,vh in [('down(+nozzle dir)',(0,-1)),('up',(0,1)),('+x',(1,0)),('-x',(-1,0))]:
        vh=np.array(vh,float)
        out=[]
        for model in ['two','wind']:
            f,beta=drag_loads(g,vh,1.0,model)
            fb,F,tau=balance(g,f)
            u=solve(g,K,fb.ravel())
            dd=dent(g,u,vh)
            out.append(f"{model}: |F|={np.linalg.norm(F):.4f}N(F.v={-F@vh:.4f},lat={F@np.array([-vh[1],vh[0]]):+.4f}) front={dd['front']*1e3:.3f}mm maxWind={dd['maxWind']*1e3:.3f}mm ({dd['maxWind']/dd['width']*100:.3f}%W) rearOut={dd['rearBulge']*1e3:.3f}mm")
        print(f"{s:6s} mu={mu:.1f} C={g['C']:.4f} {name:18s} "+" | ".join(out))
