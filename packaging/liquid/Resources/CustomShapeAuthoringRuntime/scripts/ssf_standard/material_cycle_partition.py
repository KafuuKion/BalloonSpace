"""Decompose an explicitly joined boundary walk without losing material edges.

This produces boundary components for subsequent material-chart ownership, not
triangles, UV transport, pressure regions, or a physical state merge.
"""
if __package__:
    from .closure_boundary import classify_boundary
else:
    from closure_boundary import classify_boundary

def partition_material_cycles(points,loops,shared_particles=()):
    classification=classify_boundary(points,loops,shared_particles)
    if not classification['boundaryIncidenceConsistent']:
        return {'status':'repairBoundary','classification':classification,'components':[],'renderAdmitted':False}
    parents=list(range(len(points)))
    def root(v):
        while parents[v]!=v:v=parents[v]
        return v
    for group in shared_particles:
        target=min(root(v) for v in group)
        for v in group:parents[root(v)]=target
    identities=[root(v) for v in range(len(points))]
    all_edges=[];components=[]
    for li,loop in enumerate(loops):
        edges=[{'edgeID':len(all_edges)+k,'sourceLoop':li,'fromMaterialVertex':v,
                'toMaterialVertex':loop[(k+1)%len(loop)]} for k,v in enumerate(loop)]
        all_edges.extend(edges)
        stack=[identities[loop[0]]];walk=[];index={stack[0]:0}
        for edge in edges:
            u=identities[edge['fromMaterialVertex']];v=identities[edge['toMaterialVertex']]
            assert stack[-1]==u
            walk.append(edge)
            if v in index:
                start=index[v];cycle=walk[start:]
                area2=sum(points[e['fromMaterialVertex']][0]*points[e['toMaterialVertex']][1]
                          -points[e['fromMaterialVertex']][1]*points[e['toMaterialVertex']][0] for e in cycle)
                vertices=[identities[e['fromMaterialVertex']] for e in cycle]
                components.append({'componentID':len(components),'sourceLoop':li,
                    'materialEdges':cycle,'physicalIdentityCycle':vertices,'signedArea2':area2,
                    'nondegenerate':len(vertices)>=3 and len(set(vertices))==len(vertices) and area2!=0,
                    'materialChartOwner':None,'chartOwnership':'requires-authored-region-and-material-chart-binding'})
                for key in stack[start+1:]:index.pop(key)
                stack=stack[:start+1];walk=walk[:start]
            else:
                index[v]=len(stack);stack.append(v)
        assert not walk and len(stack)==1
    assigned=[e['edgeID'] for c in components for e in c['materialEdges']]
    assert sorted(assigned)==list(range(len(all_edges)))
    originalArea2=sum(points[e['fromMaterialVertex']][0]*points[e['toMaterialVertex']][1]
                     -points[e['fromMaterialVertex']][1]*points[e['toMaterialVertex']][0] for e in all_edges)
    assert originalArea2==sum(c['signedArea2'] for c in components)
    joints=[{'physicalIdentity':v,'materialVertices':[i for i,q in enumerate(identities) if q==v],
             'componentIDs':[c['componentID'] for c in components if v in c['physicalIdentityCycle']]}
            for v in sorted(set(identities)) if identities.count(v)>1]
    return {'status':'bindMaterialChartOwnership' if all(c['nondegenerate'] for c in components) else 'resolveDegenerateComponents',
            'components':components,'joints':joints,'materialEdgeCount':len(all_edges),
            'edgePartitionExact':True,'originalSignedArea2':originalArea2,'renderAdmitted':False,
            'scope':'boundary graph partition only; no physical mutation or UV/pressure ownership inferred'}
