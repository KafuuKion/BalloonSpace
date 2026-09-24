import sys, numpy as np
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/dragdesign')
from mesh import load
from chk import forces
lam=1.0;kt=0.02
for s in ['round','notes','donut','heart','bunny','treble','rabbit-cookie']:
    gs=load(s); Pref=sum(e[2] for e in gs['edges'] if e[4]=='outer')
    beta=gs['C']/(Pref*4/(3*np.pi)*((1+lam)/2+kt))
    row=[]
    for fr in ['deflated','max']:
        g=load(s,fr); P=sum(e[2] for e in g['edges'] if e[4]=='outer')
        c=[]
        for th in np.linspace(0,2*np.pi,72,endpoint=False):
            u=np.array([np.cos(th),np.sin(th)]); F=forces(g,np.tile(u,(len(g['X']),1)),beta).sum(0); c.append(-F@u/gs['C'])
        # upper bound: perimeter ratio * max coef of standard (from 3.1 table approximated by standard 72-dir max)
        row.append(f"{fr}: P/Pref={P/Pref:.3f} coef {min(c):.3f}..{max(c):.3f} mean {np.mean(c):.3f}")
    cs=[]
    for th in np.linspace(0,2*np.pi,72,endpoint=False):
        u=np.array([np.cos(th),np.sin(th)]); F=forces(gs,np.tile(u,(len(gs['X']),1)),beta).sum(0); cs.append(-F@u/gs['C'])
    print(f"{s:14s} std max {max(cs):.3f} | "+' | '.join(row))
