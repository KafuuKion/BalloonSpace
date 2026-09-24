import numpy as np
c1,c2,lm,me=0.18,0.018,40.64/7,4.0; ls=30.48/7
def T(l):
    x=np.clip((l*l-1)/(lm*lm-1),0,0.999); return np.where(l<=1,0.,2*(c1+c2*l*l)*(1-l**-6)/(1-x**me))
Pstd=float(T(np.array(ls))/ls); P=lambda l:T(l)/l/Pstd
lmax=0.985*lm
print("body C-branch Lambda vs lambda-linear fill (0.5 std, 1 max):")
for f in [0.5,0.6,0.7,0.8,0.9,0.95,1.0]:
    l=ls+(f-0.5)/0.5*(lmax-ls); print("  f=%.2f lam=%.3f Lambda=%.3f"%(f,l,P(l)))
# neck region: thicker (beta), on A branch at standard: beta*P(l_n)=1 ; opens at beta*Ppk
ll=np.linspace(1.0001,1.476,20000); Ppk=P(np.array(1.476))
for Lopen in [1.3,1.5,1.8,2.2]:
    beta=Lopen/Ppk; ln=ll[np.argmin(abs(beta*P(ll)-1))]
    # after snap, C-branch lambda where beta*P=Lopen*... equilibrium at Lambda=Lopen
    lc=np.linspace(3.0,lmax,20000); lC=lc[np.argmin(abs(beta*P(lc)-Lopen))]
    # body fill at which Lambda=Lopen
    lb=lc[np.argmin(abs(P(lc)-Lopen))]; fb=0.5+0.5*(lb-ls)/(lmax-ls)
    print("Lopen=%.2f beta=%.3f neck lam_std=%.3f opens when body f=%.3f, neck C-branch lam=%.3f (x%.2f of its std)"%(Lopen,beta,ln,fb,lC,lC/ln))
