#include <metal_stdlib>
using namespace metal;
#pragma clang fp contract(off)
struct ExactRow { uint4 ax; uint4 ay; uint4 c; uint4 denominator; uint4 metadata; };
struct FilterRow { float4 lo; float4 hi; };
struct ValueRow { float4 hi; float4 lo; };
struct RowQuery { float2 point; uint row; uint reserved; };
struct DF { float hi; float lo; };

// Outward one-ulp bounds, using bit steps so zero/subnormal neighbors are explicit.
float down(float v) {
    uint bits=as_type<uint>(v);
    if((bits&0x7fffffff)==0)return as_type<float>(0x80000001u);
    return as_type<float>(bits+(bits>>31?1u:0xffffffffu));
}
float up(float v) {
    uint bits=as_type<uint>(v);
    if((bits&0x7fffffff)==0)return as_type<float>(1u);
    return as_type<float>(bits+(bits>>31?0xffffffffu:1u));
}
// Eligibility guards protect the interval filter from denormal-sensitive products.
// Ambiguous or ineligible rows always use the exact path; this is not a hit epsilon.
bool filterEligible(float2 p, FilterRow f) {
    for(uint i=0;i<2;++i) {
        uint a=as_type<uint>(p[i])&0x7fffffff;
        if(a!=0 && a<0x2f800000u)return false; // 2^-32, tested by bits.
    }
    for(uint i=0;i<3;++i) {
        uint l=as_type<uint>(f.lo[i])&0x7fffffff,h=as_type<uint>(f.hi[i])&0x7fffffff;
        if((l!=0&&l<0x12800000u)||(h!=0&&h<0x12800000u))return false; // 2^-90.
    }
    return true;
}
int intervalSign(float2 p, FilterRow f) {
    if(!filterEligible(p,f))return 2;
    float xlo=down((p.x>=0?f.lo.x:f.hi.x)*p.x),xhi=up((p.x>=0?f.hi.x:f.lo.x)*p.x);
    float ylo=down((p.y>=0?f.lo.y:f.hi.y)*p.y),yhi=up((p.y>=0?f.hi.y:f.lo.y)*p.y);
    float lo=down(down(xlo+ylo)+f.lo.z),hi=up(up(xhi+yhi)+f.hi.z);
    if(lo>0)return 1;if(hi<0)return -1;return 2;
}
void multiplyMantissa(uint4 a,uint mant,thread uint *words,thread uint &work) {
    ulong carry=0;
    for(uint k=0;k<4;++k) {ulong z=ulong(a[k])*ulong(mant)+carry;words[k]=uint(z);carry=z>>32;++work;}
    words[4]=uint(carry);
}
void addShifted(thread uint *dest,thread uint *words,uint shift,thread uint &work) {
    uint base=shift>>5,off=shift&31;ulong carry=0;
    for(uint i=0;i<9;++i) {
        uint j=i-base,bits=0;
        if(i>=base&&j<5)bits=words[j]<<off;
        if(off&&i>base&&j-1<5)bits|=words[j-1]>>(32-off);
        ulong sum=ulong(dest[i])+bits+carry;dest[i]=uint(sum);carry=sum>>32;++work;
    }
}
int exactAffineSign(ExactRow row,float2 p,thread uint &work) {
    uint positive[9]={0},negative[9]={0};work+=18;
    for(uint term=0;term<2;++term) {
        uint bits=as_type<uint>(p[term]),exp=(bits>>23)&255,mant=(bits&0x7fffff)|(exp?0x800000:0);
        uint words[5]={0};work+=5;
        multiplyMantissa(term==0?row.ax:row.ay,mant,words,work);
        bool negativeTerm=bool((row.metadata.x>>term)&1)^bool(bits>>31);
        addShifted(negativeTerm?negative:positive,words,exp?exp-1:0,work);
    }
    uint constantWords[5]={row.c.x,row.c.y,row.c.z,row.c.w,0};work+=5;
    addShifted((row.metadata.x&4)?negative:positive,constantWords,149,work);
    for(int i=8;i>=0;--i) {++work;if(positive[i]>negative[i])return 1;if(positive[i]<negative[i])return -1;}
    return 0;
}
int classifyRow(uint row,float2 p,const device ExactRow *exact,const device FilterRow *filters,thread uint4 &stats) {
    ++stats.x;int result=intervalSign(p,filters[row]);
    if(result!=2){++stats.y;return result;}
    ++stats.z;uint work=0;result=exactAffineSign(exact[row],p,work);stats.w+=work;return result;
}
DF twoSum(float a,float b) {float s=a+b,bb=s-a;DF o={s,(a-(s-bb))+(b-bb)};return o;}
DF dfAdd(DF a,DF b) {DF s=twoSum(a.hi,b.hi);return twoSum(s.hi,s.lo+a.lo+b.lo);}
DF dfProduct(float hi,float lo,float p) {float h=hi*p;DF out={h,fma(hi,p,-h)+lo*p};return out;}
float rowValue(uint index,float2 p,const device ValueRow *values) {
    ValueRow row=values[index];DF x=dfProduct(row.hi.x,row.lo.x,p.x),y=dfProduct(row.hi.y,row.lo.y,p.y),c={row.hi.z,row.lo.z};
    DF n=dfAdd(dfAdd(x,y),c);float q=n.hi/row.hi.w;
    float residual=fma(-q,row.hi.w,n.hi)+n.lo-q*row.lo.w;
    return q+residual/row.hi.w;
}
struct Op {uint4 words;uint4 meta;};
kernel void operationOracle(const device Op *ops [[buffer(0)]],device uint4 *out [[buffer(1)]],constant uint &count [[buffer(2)]],uint i [[thread_position_in_grid]]){
 if(i>=count)return;Op op=ops[i];float a=as_type<float>(op.words.x),b=as_type<float>(op.words.y),c=as_type<float>(op.words.z);float z=0;
 switch(op.meta.x){case 0:z=a+b;break;case 1:z=a-b;break;case 2:z=a*b;break;case 3:z=a/b;break;case 4:z=fma(a,b,c);break;case 5:{float p=a*b;z=p+c;break;}default:out[i]=uint4(0,1,0,0);return;}
 out[i]=uint4(as_type<uint>(z),0,0,0);
}
kernel void guardedRowOracle(const device RowQuery *q [[buffer(0)]],device int4 *out [[buffer(1)]],constant uint &count [[buffer(2)]],const device ExactRow *rows [[buffer(3)]],const device FilterRow *filters [[buffer(4)]],constant uint4 &limits [[buffer(15)]],uint i [[thread_position_in_grid]]){
 if(i>=count)return;
 if(q[i].row>=limits.x){out[i]=int4(0,11,0,0);return;}
 uint2 words=as_type<uint2>(q[i].point)&0x7fffffffu;
 if(any(words>=0x43000000u)){out[i]=int4(0,12,0,0);return;}
 uint4 stats=0;int s=classifyRow(q[i].row,q[i].point,rows,filters,stats);out[i]=int4(s,0,int(stats.z),int(stats.w));
}
