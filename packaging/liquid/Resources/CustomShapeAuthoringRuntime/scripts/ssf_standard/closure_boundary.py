"""Explicit shared-particle boundary semantics; not a render admission gate.

Exact integer/rational coordinate predicates. No family names, distance tolerance,
implicit proximity welding, geometric repair, or physics mutation. Authored
material vertices remain distinct; only declared exact positional identities are
used to classify endpoint incidence. A pinched graph is NOT a simple disk.
"""

def orient(a,b,c):
    return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])

def on_segment(p,a,b):
    return orient(a,b,p)==0 and all(min(a[k],b[k])<=p[k]<=max(a[k],b[k]) for k in (0,1))

def classify_boundary(points, loops, shared_particles=()):
    points=[tuple(p) for p in points]
    flat=[v for loop in loops for v in loop]
    if sorted(flat)!=list(range(len(points))) or any(len(loop)<3 for loop in loops):
        raise ValueError('loops must partition material vertex indices; each loop has at least three vertices')
    parent=list(range(len(points)))
    def root(v):
        while parent[v]!=v:v=parent[v]
        return v
    mismatches=[]
    for group in shared_particles:
        if len(group)<2 or len(set(group))!=len(group) or any(v not in range(len(points)) for v in group):
            raise ValueError('invalid explicit shared-particle group')
        if any(points[v]!=points[group[0]] for v in group[1:]):
            mismatches.append(list(group));continue
        a=root(group[0])
        for v in group[1:]:parent[root(v)]=a
    identities=[root(v) for v in range(len(points))]
    edges=[(v,loop[(k+1)%len(loop)]) for loop in loops for k,v in enumerate(loop)]
    contacts=[];joints=[];zero=[];degree={}
    for i,(a,b) in enumerate(edges):
        if points[a]==points[b]:zero.append(i)
        for v in (a,b):degree[identities[v]]=degree.get(identities[v],0)+1
        for j in range(i):
            c,d=edges[j];A,B,C,D=(points[v] for v in (a,b,c,d))
            if any(max(A[k],B[k])<min(C[k],D[k]) or max(C[k],D[k])<min(A[k],B[k]) for k in (0,1)):continue
            signs=(orient(A,B,C),orient(A,B,D),orient(C,D,A),orient(C,D,B))
            if signs[0]*signs[1]<0 and signs[2]*signs[3]<0:
                contacts.append({'edges':[j,i],'kind':'proper-crossing'});continue
            touching={p for p,u,v in ((A,C,D),(B,C,D),(C,A,B),(D,A,B)) if on_segment(p,u,v)}
            if not touching:continue
            # More than one contact point is a segment overlap, not a joint.
            if len(touching)>1:
                contacts.append({'edges':[j,i],'kind':'overlap'});continue
            p=next(iter(touching))
            shared=[(u,v) for u in (a,b) for v in (c,d)
                    if identities[u]==identities[v] and points[u]==points[v]==p]
            if shared:
                # Ordinary adjacent edges already share their original vertex.
                if any(u!=v for u,v in shared):joints.append({'edges':[j,i],'point':list(p),'materialVertexPairs':[list(x) for x in shared]})
            else:contacts.append({'edges':[j,i],'kind':'undeclared-contact'})
    pinched=[{'identity':v,'degree':d,'materialVertices':[i for i,x in enumerate(identities) if x==v]} for v,d in degree.items() if d!=2]
    clean=not (contacts or zero or mismatches)
    return {'materialVertexCount':len(points),'physicalIdentityCount':len(set(identities)),
            'sharedEndpointIncidences':joints,'violations':contacts,'zeroEdges':zero,
            'closureMismatches':mismatches,'nonDiskVertices':pinched,
            'boundaryIncidenceConsistent':clean,
            'simpleBoundaryTopology':clean and not pinched,
            'renderAdmitted':False,
            'renderAdmissionReason':'Not a render/triangulation/material continuity certificate'}
