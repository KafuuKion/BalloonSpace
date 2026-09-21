import json, math, collections
exec(open('/private/tmp/claude-504/-Users-kion-ct-Documents-Dev-BalloonSpace/52e75820-6412-4c8a-b67f-f5b82020daf5/scratchpad/pair.py').read().split('for shape in')[0])

def hits(pos,n,nxt,owner,i,dr):
    out=[]
    for e in range(n):
        if owner[e]<0: continue
        j=nxt[e]
        if e==i or j==i: continue
        A=pos[e]; B=pos[j]; ev=sub(B,A)
        den=cross(dr,ev)
        if abs(den)<1e-15: continue
        r=sub(A,pos[i])
        s=cross(r,ev)/den; t=cross(r,dr)/den
        if s<=1e-9 or t<0 or t>1: continue
        out.append((s,e,t))
    out.sort()
    return out

for shape in ['round','treble']:
    d,pos,loops,n,nxt,prv,loopOf,owner,regions,regionOf=load(shape)
    print('=====',shape)
    res={}; skipped=[]; fallback=[]
    for i in range(n):
        tg=sub(pos[nxt[i]],pos[prv[i]]); tl=math.hypot(*tg)
        th=(tg[0]/tl,tg[1]/tl); nr=(th[1],-th[0]); dr=(-nr[0],-nr[1])
        hs=hits(pos,n,nxt,owner,i,dr)
        if not hs: skipped.append((i,'noHit')); continue
        s0,e0,t0=hs[0]
        band = lambda e: (loopOf[e]==loopOf[i] and min(ringDist(loopOf,loops,i,e),ringDist(loopOf,loops,i,nxt[e]))<=2)
        if not band(e0):
            res[i]=(e0,t0,s0,'spec')
        else:
            # 首次命中落在跳过带：按回退规则接受它（材料内首个交叉）
            res[i]=(e0,t0,s0,'fallback')
            fallback.append((i,e0,s0))
    print('paired',len(res),'skipped',skipped)
    print('fallback（首次命中在跳过带内，按材料内首个交叉接受）:',[(i,e,round(s*1000,2)) for i,e,s in fallback])
    ws=sorted(v[2] for v in res.values())
    print('width mm: min %.2f p10 %.2f med %.2f max %.2f'%(ws[0]*1000,ws[len(ws)//10]*1000,ws[len(ws)//2]*1000,ws[-1]*1000))
    noz=[r for r in regions if r[1]=='throat'][0][2]
    print('nozzle bars:',[(i,res[i][0],round(res[i][1],3),round(res[i][2]*1000,2),res[i][3]) for i in noz if i in res])
    cc=collections.Counter((loopOf[i],loopOf[v[0]]) for i,v in res.items())
    print('loop pairs:',dict(cc))
    # 最小的十个宽度
    small=sorted(((v[2],i,v[0],v[3]) for i,v in res.items()))[:10]
    print('smallest bars:',[(i,e,round(s*1000,2),m) for s,i,e,m in small])
