"""Addendum A: per asset, the rigid-rotation decay rate k = c_rot/I of the linear term per unit v_n and per unit v_t (1/s per
m/s), and the linear translation force along the velocity over C at 1 m/s per unit v_n and v_t (mean, min, max over
360 directions)."""
import numpy as np
from mesh import load, cr2
lam, kt = 1.0, 0.02
g = 9.80665
out = {}
for shape in ['round','notes','donut','heart','bunny','treble','rabbit-cookie']:
    d = load(shape)
    X, m, M, C = d['X'], d['m'], d['M'], d['C']
    outer = [e for e in d['edges'] if e[4]=='outer']
    P = sum(e[2] for e in outer)
    beta = C/(P*(4/(3*np.pi))*((1+lam)/2+kt))
    c = (m[:,None]*X).sum(0)/M
    I = (m*((X-c)**2).sum(1)).sum()
    # rotation damping per unit v_cn, v_ct (linear): c_rot = sum a (n.(z x r))^2 etc
    kn = kt_ = 0.0
    for (i,j,L,n,_) in outer:
        t = np.array([-n[1], n[0]])
        a = beta*L/2
        for k in (i,j):
            r = X[k]-c; zr = np.array([-r[1], r[0]])
            kn += a*(n@zr)**2; kt_ += a*(t@zr)**2
    # translation linear force along u per unit speed, per unit v_c
    phis = np.linspace(0, 2*np.pi, 360, endpoint=False)
    Fn = []; Ft = []
    for p in phis:
        u = np.array([np.cos(p), np.sin(p)])
        fn = ft = 0.0
        for (i,j,L,n,_) in outer:
            t = np.array([-n[1], n[0]]); a = beta*L/2
            fn += 2*a*(n@u)**2; ft += 2*a*(t@u)**2
        Fn.append(fn/C); Ft.append(ft/C)
    Fn, Ft = np.array(Fn), np.array(Ft)
    out[shape] = dict(P=P, beta=beta, M=M, C=C, I=I, kn=kn/I, kt=kt_/I, Fn=(Fn.mean(), Fn.min(), Fn.max()), Ft=(Ft.mean(), Ft.min(), Ft.max()), transRateN=Fn.mean()*C/M, transRateT=Ft.mean()*C/M)
    o = out[shape]
    print(f"{shape:14s} P={P:.4f} I={I:.4e} M={M:.5f} C/M={C/M:.4f}  rot k per v_cn={o['kn']:.3f} per v_ct={o['kt']:.3f} 1/s/(m/s) | trans lin F/(C*1m/s) per v_cn mean {Fn.mean():.3f} [{Fn.min():.3f},{Fn.max():.3f}] per v_ct mean {Ft.mean():.3f} [{Ft.min():.3f},{Ft.max():.3f}]")
import json, os; json.dump(out, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lin_table.json'), 'w'), indent=1)
