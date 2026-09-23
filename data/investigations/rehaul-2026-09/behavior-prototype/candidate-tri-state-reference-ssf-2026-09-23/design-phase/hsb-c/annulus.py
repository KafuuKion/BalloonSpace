import numpy as np
def ann(R,a,T,rho_h):
    kh=np.sqrt(rho_h); L=np.log(R/a)
    s0=np.sqrt((T*(R*R-a*a)+kh*kh*a*a)/(R*R))
    r=np.linspace(a,R,200001); w=np.log(R/r)/L
    tang=s0+w*(kh-s0); rad=tang+(kh-s0)*(-1/L)
    # path t in [0,1]: linear interpolation of keyframe positions == same family with s0(t),kh(t)
    tmin=1e9
    for t in np.linspace(0,1,101):
        s=1+t*(s0-1); k=1+t*(kh-1); tg=s+w*(k-s); rd=tg-(k-s)/L; tmin=min(tmin,tg.min(),rd.min())
    return dict(q0=a*a/(R*R),s0=s0,kh=kh,holeRatio=kh*kh,netRatio=(s0**2*R*R-kh**2*a*a)/(R*R-a*a),
                holeRadiusMax_over_normal=kh,minTangential=tang.min(),minRadial=rad.min(),minJacobianAlongPath=tmin,
                aMax_mm=kh*a*1e3,RMax_mm=s0*R*1e3, closed=bool(kh*a<=0))
T=np.exp(0.5462593581)
for nm,R,a in (('q0=0.1 unit',1.0,np.sqrt(0.1)),('treble-eq',0.153341,0.014990),('donut-eq',0.158148,0.040480)):
    for rho in (0.75,0.5,0.1):
        print(nm,rho,{k:(round(v,5) if isinstance(v,float) else v) for k,v in ann(R,a,T if nm!='donut-eq' else np.exp(0.5457579587),rho).items()})
# also target = Poisson closing ratio 1.398 for q0=0.1 and a much larger growth 3.0
for T2 in (1.398079777,3.0,10.0):
    print('q0=0.1 T=',T2,{k:(round(v,5) if isinstance(v,float) else v) for k,v in ann(1.0,np.sqrt(0.1),T2,0.75).items()})
