import numpy as np
C1,C2,lm,ls,m=0.18e6,0.018e6,5.806,4.354,4.0
def H(l):
    x=(l*l-1)/(lm*lm-1); return 1/(1-x**m)
def p(l): return (C1+C2*l*l)*(1-l**-6)*H(l)/l
L=np.linspace(1.0001,lm-1e-4,400001); P=p(L)/p(ls)
d=np.diff(P); i=np.where(np.sign(d[1:])!=np.sign(d[:-1]))[0]+1
for k in i: print("extremum lam=%.3f P=%.4f"%(L[k],P[k]))
pk=P[i[0]]; j=np.where((L>L[i[1]])&(P>=pk))[0][0]
print("C-branch back to peak lam=%.3f"%L[j])
# fill via area stretch lam^2 piecewise: f=0 ->1, 0.5->ls^2, 1->lm^2
def f_of(l):
    a=l*l
    return 0.5*(a-1)/(ls*ls-1) if a<=ls*ls else 0.5+0.5*(a-ls*ls)/(lm*lm-ls*ls)
for k in list(i)+[j]: print("  f=%.3f"%f_of(L[k]))
