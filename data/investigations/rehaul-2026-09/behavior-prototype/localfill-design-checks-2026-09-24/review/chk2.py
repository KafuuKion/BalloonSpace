from shapes import *
import numpy as np, front
np.set_printoptions(precision=4, suppress=True)
sh=notes(); noz=(0,(-2,-4)); sh.fade=True; sh.Dhalf=float(np.median(sh.dist(noz,sh.Adef)))
# C: cursor crossing LH->LS1 boundary; FOLF dist uses (region, point); doc formula: min over ports of |s-p| r_j + G(p,k)
a=sh.Adef.copy()
# state: LH open (0.49), others closed
rows,a=front.run(sh,noz,ramp(sh,0.38,3),0.06,log_every=10**9)
print("state fills",fillnorm(sh,a))
l=sh.lam(a); r=(sh.wref/(sh.w*l/ls))**2
print("traversal rates r_j",r)
# boundary between LH (center 0,0) and LS1 (3.5,5): take midpoint-ish b=(1.75,2.5)
b=np.array([1.75,2.5])
for j in [0,1]:
    D=sh.dist((j,tuple(b)),a); c=0.06*D/(D+sh.Dhalf)+0.002
    print("s at boundary assigned to",sh.names[j],"premium c+",c)
# port-based doc formula, port p = b exactly, s = b + eps offset along boundary (width direction)
for off in [0.0,0.4,0.8]:
    s=b+off*np.array([0.819,-0.573])
    for j in [0,1]:
        # G(p,k): from port b, approximate as half-edge costs: via region j center
        D=np.linalg.norm(s-b)*r[j]+sh.dist((1,tuple(b)),a)*0+0
        print(" off",off,"region",sh.names[j],"|s-p| r_j =",round(float(D),2))
