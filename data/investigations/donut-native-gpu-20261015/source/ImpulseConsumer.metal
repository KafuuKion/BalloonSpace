#include <metal_stdlib>
using namespace metal;
struct Vertex { float2 local; float2 canonical; float2 uv; uint patch; uint primitive; uint4 ids; };
struct Uniform { float2 scale; float2 offset; };
struct Varying {
    float4 position [[position]];
    float2 local [[center_no_perspective]];
    float2 canonical [[center_no_perspective]];
    float2 uv [[center_no_perspective]];
    float3 bary [[center_no_perspective]];
    uint patch [[flat]]; uint primitive [[flat]]; uint4 ids [[flat]];
};
struct Result { float4 geometry; float4 material; float4 sources; float4 status; float4 metrics; };
struct Attachments {
    float4 geometry [[color(0)]]; float4 material [[color(1)]];
    float4 sources [[color(2)]]; float4 status [[color(3)]]; float4 metrics [[color(4)]];
};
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
kernel void coefficientLayout(device uint *out [[buffer(0)]],uint i [[thread_position_in_grid]]) {
    if(i==0){out[0]=sizeof(ExactRow);out[1]=sizeof(FilterRow);out[2]=sizeof(ValueRow);out[3]=__builtin_offsetof(ExactRow,ax);out[4]=__builtin_offsetof(ExactRow,ay);out[5]=__builtin_offsetof(ExactRow,c);out[6]=__builtin_offsetof(ExactRow,denominator);out[7]=__builtin_offsetof(ExactRow,metadata);}
}
kernel void rowOracle(const device RowQuery *q [[buffer(0)]],device int4 *results [[buffer(1)]],constant uint &count [[buffer(2)]],
    const device ExactRow *exact [[buffer(10)]],const device FilterRow *filters [[buffer(11)]],uint i [[thread_position_in_grid]]) {
    if(i>=count)return;uint4 stats=0;int sign=classifyRow(q[i].row,q[i].point,exact,filters,stats);
    results[i]=int4(sign,int(stats.y),int(stats.z),int(stats.w));
}
// Version current-chart-fixture-metal/1. Immutable values only, never owner authority.
// Current proof: coefficient magnitudes <=128 bits; finite |canonical|<128.
// Integer affine numerator *2^149 fits nine UInt32 limbs (fresh current audit).
Result evaluate(float2 canonical,float2 uv,float3 bary,uint patch,uint primitive,uint4 ids,
 const device float4 *fields,const device ExactRow *exact,const device FilterRow *filters,
 const device ValueRow *values,const device uint4 *headers,const device uint4 *patches,
 const device uint4 *pairs,const device uint4 *parents,const device uint2 *bins,
 const device uint *binIndices,uint impulse) {
 Result o={float4(0,0,canonical),float4(0),float4(0),float4(float(primitive+1),0,0,0),float4(0)};
 float4 v=0; uint us=0xffffffff,af=ids.w,uvTests=0,atlasTests=0;uint4 stats=0;
 if(patch!=0xffffffff) {
  if(!all(isfinite(canonical))||any(abs(canonical)>=128)){o.status.y=1;return o;}
  uint4 pm=patches[patch];
  for(uint i=0;i<pm.y;++i){++uvTests;uint row=headers[pm.x+i].x;
   int3 signs=int3(classifyRow(row,canonical,exact,filters,stats),classifyRow(row+1,canonical,exact,filters,stats),classifyRow(row+2,canonical,exact,filters,stats));
   if(all(signs>=0)){us=i;break;}
  }
  if(us==0xffffffff){o.status.y=2;o.metrics=float4(stats);return o;}
  uint4 h=headers[pm.x+us];uv=float2(rowValue(h.y,canonical,values),rowValue(h.y+1,canonical,values));
  uint2 cell=0;bool domain=true;
  for(uint axis=0;axis<2;++axis){uint base=h.z+axis*9;
   if(classifyRow(base,canonical,exact,filters,stats)<0||classifyRow(base+8,canonical,exact,filters,stats)>0){domain=false;break;}
   uint lo=0,hi=7;
   while(lo<hi){uint mid=(lo+hi)/2;if(classifyRow(base+mid+1,canonical,exact,filters,stats)<=0)hi=mid;else lo=mid+1;}
   cell[axis]=lo;
  }
  if(!domain){o.status.y=3;o.metrics=float4(stats);return o;}
  uint2 bin=bins[pm.z+cell.y*8+cell.x];uint chosen=0xffffffff;int3 selectedSigns=0;
  for(uint j=0;j<bin.y;++j){++atlasTests;uint record=binIndices[bin.x+j];uint pairIndex=h.w+record;
   uint row=pairs[pairIndex].w;
   int3 signs=int3(classifyRow(row,canonical,exact,filters,stats),classifyRow(row+1,canonical,exact,filters,stats),classifyRow(row+2,canonical,exact,filters,stats));
   if(all(signs>=0)){chosen=pairIndex;selectedSigns=signs;break;}
  }
  if(chosen==0xffffffff){o.status.y=4;o.metrics=float4(stats);o.status.z=uvTests;o.status.w=atlasTests;return o;}
  uint4 pair=pairs[chosen],p=parents[pair.z];af=pair.y;float3 w;
  for(uint k=0;k<3;++k)w[k]=selectedSigns[k]==0?0:rowValue(pair.w+k,canonical,values);
  if(!all(isfinite(w))||any(w<0)){o.status.y=6;o.metrics=float4(stats);return o;}
  v=w.x*(impulse==0xffffffff?fields[p.x]:float4(p.x==impulse?1:0,0,0,0))+w.y*(impulse==0xffffffff?fields[p.y]:float4(p.y==impulse?1:0,0,0,0))+w.z*(impulse==0xffffffff?fields[p.z]:float4(p.z==impulse?1:0,0,0,0));
 } else {v=bary.x*(impulse==0xffffffff?fields[ids.x]:float4(ids.x==impulse?1:0,0,0,0))+bary.y*(impulse==0xffffffff?fields[ids.y]:float4(ids.y==impulse?1:0,0,0,0))+bary.z*(impulse==0xffffffff?fields[ids.z]:float4(ids.z==impulse?1:0,0,0,0));}
 o.material=float4(uv,v.x,v.y);o.sources=float4(v.z,v.w,us==0xffffffff?-1:float(us),float(af));
 o.status.z=uvTests;o.status.w=atlasTests;o.metrics=float4(stats);
 if(!all(isfinite(o.material))||!all(isfinite(o.sources)))o.status.y=5;return o;
}
vertex Varying chartVertex(uint vid [[vertex_id]],const device Vertex *v [[buffer(0)]],constant Uniform &u [[buffer(1)]]) {
 Vertex a=v[vid];Varying o;o.position=float4(fma(a.local,u.scale,u.offset),0,1);o.local=a.local;o.canonical=a.canonical;o.uv=a.uv;
 o.bary=vid%3==0?float3(1,0,0):vid%3==1?float3(0,1,0):float3(0,0,1);o.patch=a.patch;o.primitive=a.primitive;o.ids=a.ids;return o;
}
fragment Attachments chartFragment(Varying in [[stage_in]],
 const device float4 *fields [[buffer(2)]],const device ExactRow *exact [[buffer(3)]],
 const device FilterRow *filters [[buffer(4)]],const device ValueRow *values [[buffer(5)]],
 const device uint4 *headers [[buffer(6)]],const device uint4 *patches [[buffer(7)]],
 const device uint4 *pairs [[buffer(8)]],const device uint4 *parents [[buffer(9)]],
 const device uint2 *bins [[buffer(10)]],const device uint *binIndices [[buffer(11)]]) {
 Result r=evaluate(in.canonical,in.uv,in.bary,in.patch,in.primitive,in.ids,fields,exact,filters,values,headers,patches,pairs,parents,bins,binIndices,0xffffffff);
 r.geometry.xy=in.local;Attachments a={r.geometry,r.material,r.sources,r.status,r.metrics};return a;
}
struct Probe {float2 point;uint patch;uint reserved;};
kernel void chartProbes(const device Probe *q [[buffer(0)]],device Result *out [[buffer(1)]],
 const device float4 *fields [[buffer(2)]],const device ExactRow *exact [[buffer(3)]],
 const device FilterRow *filters [[buffer(4)]],const device ValueRow *values [[buffer(5)]],
 const device uint4 *headers [[buffer(6)]],const device uint4 *patches [[buffer(7)]],
 const device uint4 *pairs [[buffer(8)]],const device uint4 *parents [[buffer(9)]],
 const device uint2 *bins [[buffer(10)]],const device uint *binIndices [[buffer(11)]],
 constant uint &count [[buffer(12)]],uint i [[thread_position_in_grid]]) {
 if(i<count)out[i]=evaluate(q[i].point,float2(0),float3(0),q[i].patch,i,uint4(0),fields,exact,filters,values,headers,patches,pairs,parents,bins,binIndices,q[i].reserved);
}
kernel void layoutInfo(device uint *out [[buffer(0)]],uint i [[thread_position_in_grid]]) {
 if(i==0){out[0]=sizeof(Vertex);out[1]=sizeof(Uniform);out[2]=sizeof(Result);out[3]=sizeof(Probe);out[4]=sizeof(ExactRow);out[5]=sizeof(FilterRow);out[6]=sizeof(ValueRow);}
}
