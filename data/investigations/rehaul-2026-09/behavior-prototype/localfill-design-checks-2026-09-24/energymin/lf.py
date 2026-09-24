import math
# 1.x/P3 latex law (calibrated)
c1,c2=0.18e6,0.018e6
bw,bl,tl,nw=0.070,0.075,0.135,0.024
ua=2*(math.pi/4*bl*bw+(tl-bl)*nw); t0=2.8e-3/930/ua
lmax=16*0.0254/bw; ls=30.48/7; clampx=0.999
def T(l):
    if l<=1: return 0.0
    x=(l*l-1)/(lmax*lmax-1); x=min(max(x,0),clampx)
    return 2*t0*(c1+c2*l*l)*(1-l**-6)/(1-x**4)
def lam(f):  # area piecewise-linear in fill: A0=1, A.5=ls^2, A1=(0.985lmax)^2
    A = 1+(ls*ls-1)*2*f if f<=0.5 else ls*ls+((0.985*lmax)**2-ls*ls)*2*(f-0.5)
    return math.sqrt(A)
Kp=None
def Praw(f): l=lam(f); return T(l)/l
Kp=4.41/Praw(0.5)                   # normalise: gauge pressure 4.41 kPa at standard
def P(f): return Kp*Praw(f)          # kPa
def Vn(f):
    A=lam(f)**2; return (A-1)**1.5
V5=Vn(0.5)
def V(f): return Vn(f)/V5            # volume per unit standard capacity
# inverse V -> f (monotone)
def finv(v):
    lo,hi=0.0,1.0
    for _ in range(60):
        m=(lo+hi)/2
        if V(m)<v: lo=m
        else: hi=m
    return (lo+hi)/2
if __name__=="__main__":
    fs=[i/200 for i in range(201)]
    ps=[P(f) for f in fs]
    ipk=max(range(40),key=lambda i:ps[i]); ival=min(range(ipk,120),key=lambda i:ps[i])
    print("peak f=%.3f P=%.2f kPa  valley f=%.3f P=%.2f  P(0.5)=%.2f P(0.75)=%.2f P(0.95)=%.1f"%(fs[ipk],ps[ipk],fs[ival],ps[ival],P(.5),P(.75),P(.95)))
    f3=next(f for f in fs if f>fs[ival] and P(f)>=ps[ipk]); print("hardening point with P=Ppeak: f=%.3f"%f3)
    for f in [0.01,0.02,0.03,0.05,0.1,0.2,0.3,0.4,0.5,0.6,0.8,0.9,1.0]: print(" f=%.2f P=%.3f V=%.3f"%(f,P(f),V(f)))
