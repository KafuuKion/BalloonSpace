#!/usr/bin/env python3
"""Reference/proposal only. Exact host model; does not implement or claim GPU v2.
Binary32 model assumes round-to-nearest ties-to-even, gradual underflow, no
contraction beyond the two explicit fmas. Native must validate those premises.
Fraction canonicalizes signed zero; predictedWord is not a signed-zero IEEE
oracle. Nonzero predictions can be compared bitwise under the operation model;
zero predictions only numerically unless a signed-zero-aware model is added.
"""
from fractions import Fraction as Q
import struct, math

def round_even(n,d):
    q,r=divmod(n,d)
    return q+int(2*r>d or (2*r==d and q%2))

def rn32(q):
    q=Q(q)
    if q==0:return Q(0)
    sign=q<0;q=abs(q);n,d=q.numerator,q.denominator;e=n.bit_length()-d.bit_length()
    if (n<d*(1<<e)) if e>=0 else (n*(1<<(-e))<d):e-=1
    if e < -126:bits=round_even(n<<149,d)
    else:
        p=23-e;m=round_even(n<<p,d) if p>=0 else round_even(n,d<<(-p))
        if m==1<<24:m>>=1;e+=1
        if e>127:raise ValueError('arithmetic-overflow')
        bits=((e+127)<<23)|(m-(1<<23))
    if sign:bits|=1<<31
    return from_word(bits)

def from_word(word):
    if isinstance(word,str):word=int(word,16)
    if type(word) is not int or not 0<=word<1<<32:raise ValueError('word-domain')
    f=struct.unpack('<f',struct.pack('<I',word))[0]
    if not math.isfinite(f):raise ValueError('query-nonfinite')
    return Q(f)

def to_word(q):
    q=Q(q)
    if rn32(q)!=q:raise ValueError('not-exact-binary32')
    return format(struct.unpack('<I',struct.pack('<f',float(q)))[0],'08x')

def admit_q(q1,q2):
    q1,q2=Q(q1),Q(q2)
    if rn32(q1)!=q1 or rn32(q2)!=q2:raise ValueError('not-binary32-query')
    if min(q1,q2)<0 or q1+q2>1:raise ValueError('exact-simplex-outside')
    return q1,q2

def canonical(corners,q):
    q1,q2=admit_q(*q)
    return tuple(Q(corners[0][k])+q1*(Q(corners[1][k])-Q(corners[0][k]))+q2*(Q(corners[2][k])-Q(corners[0][k])) for k in (0,1))

def transform_row(row,corners):
    """row is three exact rational affine coefficients, not pre-rounded values."""
    a,b,c=map(Q,row)
    values=[a*Q(p[0])+b*Q(p[1])+c for p in corners]
    return values[1]-values[0],values[2]-values[0],values[0]

def integer_row(row,max_bits=128):
    r=list(map(Q,row));d=math.lcm(*(x.denominator for x in r));ns=[int(x*d) for x in r];g=math.gcd(d,*ns);ns=[n//g for n in ns];d//=g
    if max(d.bit_length(),*(abs(x).bit_length() for x in ns))>max_bits:raise ValueError('unsupported-coefficient-width')
    return ns,d

def anchored_field(F,q):
    """ORDINARY route only: admitted world q; not approximate atlas weights.
    Specified two-subtraction/two-FMA graph and a pre-GPU error enclosure.
    F may be original exact Float fields or exact Double UV. Input conversion
    residual is included, rather than changing the target to rounded UV.
    Bound uses exact local RN residuals derived from immutable inputs/operation
    graph, never from an observed GPU result.
    """
    q1,q2=admit_q(*q);F=list(map(Q,F));f=list(map(rn32,F));b0=1-q1-q2
    d1=rn32(f[1]-f[0]);d2=rn32(f[2]-f[0])
    s_exact=q1*d1+f[0];s=rn32(s_exact);out_exact=q2*d2+s;out=rn32(out_exact)
    exact=F[0]+q1*(F[1]-F[0])+q2*(F[2]-F[0])
    input_bound=sum(abs(b)*abs(v-z) for b,v,z in zip((b0,q1,q2),f,F))
    representation=abs(q1)*abs(d1-(f[1]-f[0]))+abs(q2)*abs(d2-(f[2]-f[0]))
    arithmetic=abs(s-s_exact)+abs(out-out_exact);bound=input_bound+representation+arithmetic
    assert abs(out-exact)<=bound
    return {'target':exact,'predicted':out,'bound':bound,'inputBound':input_bound,'differenceBound':representation,'arithmeticBound':arithmetic,'predictedWord':to_word(out)}
