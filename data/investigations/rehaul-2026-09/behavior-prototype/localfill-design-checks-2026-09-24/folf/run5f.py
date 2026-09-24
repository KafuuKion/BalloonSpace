from shapes import *
import sys
x=float(sys.argv[1])
sh=bunny(); noz=(0,(0,-8)); sh.Dhalf=float(np.median(sh.dist(noz,sh.Adef)))
orig=sh.dist
def d2(src,a):
    D=orig(noz,a).copy(); l=sh.lam(a); r0=(sh.wref/(sh.w[0]*l[0]/ls))**sh.gamma
    D[2]+=r0*0.3*x; D[3]-=r0*0.3*x; return D
sh.dist=d2; sh.fade=True
tr=[]
rows,a=run(sh,noz,ramp(sh,1.0,10),0.06,log_every=10**9,hook=lambda it,a: tr.append(fillnorm(sh,a)))
tr=np.array(tr); i=np.argmax(tr[:,2]+tr[:,3]>0.3)
print(f"x={x:g}: at first ear snap t={i/240:.2f}s ears {np.round(tr[i+30,2:],4)}  end(A=1.0) {np.round(tr[-1],4)}")
