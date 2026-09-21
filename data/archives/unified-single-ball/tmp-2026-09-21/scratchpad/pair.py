import json, math, sys

def load(shape):
    d = json.load(open('Resources/meshes/%s.balloonmesh' % shape))
    pos = [(p['x'], p['y']) for p in d['keyframes']['standard']]
    loops = [(l['start'], l['count'], l['kind']) for l in d['loops']]
    n = d['vertexCount']
    nxt = [0]*n; prv = [0]*n; loopOf = [0]*n
    for li,(s,c,k) in enumerate(loops):
        for j in range(c):
            i = s+j
            nxt[i] = s+(j+1)%c; prv[i] = s+(j-1+c)%c; loopOf[i] = li
    # edgeOwner
    owner = [-1]*n
    regions = []
    for ch in d['chambers']:
        regions.append((ch['name'],'chamber',ch['vertexIDs'],ch['lambdaStd']))
    for th in d['throats']:
        regions.append((th['name'],'throat',th['vertexIDs'],th['lambdaStd']))
    regionOf = [-1]*n
    for ci,(nm,kind,ids,ls) in enumerate(regions):
        for v in ids: regionOf[v] = ci
    for ci,(nm,kind,ids,ls) in enumerate(regions):
        for k in range(len(ids)):
            i = ids[k]; j = ids[(k+1)%len(ids)]
            if nxt[i]==j: owner[i]=ci
            elif prv[i]==j and loopOf[i]!=0: owner[j]=ci
    return d,pos,loops,n,nxt,prv,loopOf,owner,regions,regionOf

def ringDist(loopOf, loops, a, b):
    if loopOf[a]!=loopOf[b]: return 10**9
    s,c,_ = loops[loopOf[a]]
    ia,ib = a-s, b-s
    dd = (ia-ib)%c
    return min(dd, c-dd)

def cross(a,b): return a[0]*b[1]-a[1]*b[0]
def sub(a,b): return (a[0]-b[0], a[1]-b[1])

for shape in ['round','treble']:
    d,pos,loops,n,nxt,prv,loopOf,owner,regions,regionOf = load(shape)
    print('=====', shape, 'regions', [(r[0],r[1],len(r[2]),r[3]) for r in regions])
    stats = {'ok':0}
    skips = []
    widths = []
    rows=[]
    for i in range(n):
        tg = sub(pos[nxt[i]], pos[prv[i]])
        tl = math.hypot(*tg)
        th = (tg[0]/tl, tg[1]/tl)
        nrm = (th[1], -th[0])
        dr = (-nrm[0], -nrm[1])
        bestS=1e18; bestE=-1; bestT=0
        nearS=1e18; nearE=-1
        for e in range(n):
            if owner[e] < 0: continue
            j = nxt[e]
            if e==i or j==i: continue
            A=pos[e]; B=pos[j]; ev=sub(B,A)
            den = cross(dr,ev)
            if abs(den) < 1e-15: continue
            r = sub(A,pos[i])
            s = cross(r,ev)/den
            t = cross(r,dr)/den
            if s<=1e-9 or t<0 or t>1: continue
            skip = (loopOf[e]==loopOf[i] and min(ringDist(loopOf,loops,i,e), ringDist(loopOf,loops,i,j))<=2)
            if skip:
                if s<nearS: nearS=s; nearE=e
            else:
                if s<bestS: bestS=s; bestE=e; bestT=t
        if bestE<0:
            skips.append((i,'noHit')); continue
        if nearS < bestS:
            skips.append((i,'blocked by edge %d at s=%.5f (bar would be %.5f)'%(nearE,nearS,bestS))); continue
        stats['ok']+=1
        w = bestS
        rows.append((i, bestE, bestT, w, loopOf[i], loopOf[bestE], regionOf[i]))
        widths.append(w)
    print('paired', stats['ok'], 'of', n, ' skipped', len(skips))
    for s in skips: print('   skip v%d: %s'%s)
    ws = sorted(widths)
    print('width mm: min %.2f p25 %.2f med %.2f p75 %.2f max %.2f'%(ws[0]*1000, ws[len(ws)//4]*1000, ws[len(ws)//2]*1000, ws[3*len(ws)//4]*1000, ws[-1]*1000))
    # cross-loop counts
    import collections
    cc = collections.Counter((a[4],a[5]) for a in rows)
    print('loop pairs (from,to):', dict(cc))
    # nozzle vertices
    noz = [r for r in regions if r[1]=='throat'][0][2]
    print('nozzle bars:', [(i, e, round(t,3), round(w*1000,2)) for (i,e,t,w,_,_,_) in rows if i in noz])
    print('nozzle root width mm %.3f, lip width mm %.3f' % (math.hypot(*sub(pos[noz[0]],pos[noz[-1]]))*1000, math.hypot(*sub(pos[noz[2]],pos[noz[3]]))*1000))
