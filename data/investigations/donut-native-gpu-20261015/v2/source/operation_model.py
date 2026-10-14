"""Pre-GPU binary32 operation graph; original exact values and residual bounds.
Zero is numeric only (Fraction canonicalizes sign). No observed answer is input.
"""
from fractions import Fraction as Q
from v2_contract_reference import rn32,from_word,to_word

def add(a,b):return rn32(a+b)
def sub(a,b):return rn32(a-b)
def mul(a,b):return rn32(a*b)
def div(a,b):
 if b==0:raise ValueError('zero-denominator')
 return rn32(a/b)
def fma(a,b,c):return rn32(a*b+c)
def two_sum(a,b):
 s=add(a,b);bb=sub(s,a);return s,add(sub(a,sub(s,bb)),sub(b,bb))
def df_add(a,b):
 s=two_sum(a[0],b[0]);return two_sum(s[0],add(add(s[1],a[1]),b[1]))
def df_product(hi,lo,p):
 h=mul(hi,p);return h,add(fma(hi,p,-h),mul(lo,p))
def row_value(packed,q):
 hi=list(map(Q,packed[:4]));lo=list(map(Q,packed[4:]));x=df_product(hi[0],lo[0],q[0]);y=df_product(hi[1],lo[1],q[1]);n=df_add(df_add(x,y),(hi[2],lo[2]));z=div(n[0],hi[3]);res=sub(add(fma(-z,hi[3],n[0]),n[1]),mul(z,lo[3]));return add(z,div(res,hi[3]))
def anchored(F,q,admit=True):
 from v2_contract_reference import admit_q
 if admit:admit_q(*q)
 F=list(map(Q,F));f=list(map(rn32,F));d1=sub(f[1],f[0]);d2=sub(f[2],f[0]);s=fma(q[0],d1,f[0]);out=fma(q[1],d2,s)
 b=(1-q[0]-q[1],q[0],q[1]);target=sum(w*v for w,v in zip(b,F));input_error=sum(abs(w)*abs(z-v) for w,z,v in zip(b,f,F));diff=abs(q[0])*abs(d1-(f[1]-f[0]))+abs(q[1])*abs(d2-(f[2]-f[0]));arith=abs(s-(q[0]*d1+f[0]))+abs(out-(q[1]*d2+s));bound=input_error+diff+arith
 assert abs(out-target)<=bound
 return {'predicted':out,'target':target,'bound':bound,'inputBound':input_error,'differenceBound':diff,'arithmeticBound':arith}
def patch_blend(F,w_exact,w_approx):
 z=anchored(F,(w_approx[1],w_approx[2]),False);target=sum(a*b for a,b in zip(w_exact,map(Q,F)));weight_error=abs(Q(F[1])-Q(F[0]))*abs(w_approx[1]-w_exact[1])+abs(Q(F[2])-Q(F[0]))*abs(w_approx[2]-w_exact[2]);z['bound']+=weight_error;z['target']=target;z['weightBound']=weight_error;assert abs(z['predicted']-target)<=z['bound'];return z
