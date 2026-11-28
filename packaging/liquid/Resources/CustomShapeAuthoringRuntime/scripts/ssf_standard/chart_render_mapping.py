"""Bind existing renderer rows and UVs to explicit material boundary charts.

No new interpolation/triangulation, numerical tolerance, state mutation, region
inference, or runtime admission. Ambiguous/cross-chart support remains explicit.
"""
import math
import hashlib,json

def _one_render_sheet(mesh, partition, faces):
    # A hole is an inner boundary of the sheet, not a separate interpolation chart.
    # Require the generated triangulation to connect every face across edges.
    loops = mesh['loops']
    components = partition['components']
    if (len(loops) < 2 or loops[0]['kind'] != 'outer' or any(l['kind'] != 'hole' for l in loops[1:])
            or partition['joints'] or len(components) != len(loops)
            or {c['sourceLoop'] for c in components if c['nondegenerate']} != set(range(len(loops)))
            or not faces):
        return False
    adjacency = [[] for _ in faces]
    first_face = {}
    for i, face in enumerate(faces):
        for a, b in zip(face, face[1:] + face[:1]):
            j = first_face.setdefault(tuple(sorted((a, b))), i)
            if j != i:
                adjacency[i].append(j)
                adjacency[j].append(i)
    visited = {0}
    queue = [0]
    for face in queue:
        for neighbor in adjacency[face]:
            if neighbor not in visited:
                visited.add(neighbor)
                queue.append(neighbor)
    return len(visited) == len(faces)


def bind_render_mapping(mesh,partition,source_mesh_sha256,*,seed_bound=False):
    if len(source_mesh_sha256)!=64 or any(c not in "0123456789abcdef" for c in source_mesh_sha256):raise ValueError("exact source mesh SHA256 required")
    n=mesh['vertexCount'];interior=mesh['interior'];uv=interior['uv']
    rows=interior['meanValueWeights'];faces=interior['triangles']
    count=n+len(rows)
    if len(uv)!=count or len(interior['interiorPoints'])!=len(rows):raise ValueError('render row/UV counts do not match source mesh')
    if not partition.get('edgePartitionExact') or not partition['components']:raise ValueError('requires explicit boundary component partition')
    nxt={loop['start']+k:loop['start']+(k+1)%loop['count'] for loop in mesh['loops'] for k in range(loop['count'])}
    if set(nxt)!=set(range(n)):raise ValueError('source loop indices do not partition material vertices')
    membership=[set() for _ in range(n)];seen=set();chart_ids=set()
    for c in partition['components']:
        cid=c['componentID']
        if cid in chart_ids:raise ValueError('duplicate component identity')
        chart_ids.add(cid)
        for e in c['materialEdges']:
            a,b=e['fromMaterialVertex'],e['toMaterialVertex']
            if a not in nxt or nxt[a]!=b or (a,b) in seen:raise ValueError('component edge is not unique directed source edge')
            seen.add((a,b));membership[a].add(cid);membership[b].add(cid)
    if seen!={(a,b) for a,b in nxt.items()}:raise ValueError('incomplete source material edge coverage')
    connected_sheet = seed_bound and _one_render_sheet(mesh, partition, faces)
    if connected_sheet:
        chart_ids = {0}
        membership = [{0} for _ in range(n)]
    mapped=[];unresolved=[]
    for v in range(count):
        src={'indices':[v],'weights':[1.0]} if v<n else rows[v-n]
        ids=src['indices'];weights=src['weights']
        if not ids or len(ids)!=len(weights) or any(not isinstance(i,int) or not 0<=i<n for i in ids):raise ValueError('invalid source interpolation row')
        if any(not math.isfinite(w) for w in weights):raise ValueError('nonfinite source coefficient')
        support=[i for i,w in zip(ids,weights) if w!=0]
        if not support:raise ValueError('empty source interpolation support')
        common=set.intersection(*(membership[i] for i in support))
        # Keep original coefficients including signed and exactly-zero terms.
        # Their arithmetic order is the existing renderer's, not regenerated.
        row={'renderVertex':v,'sourceBoundaryVertex':v if v<n else None,
             'sourceInterpolationRow':None if v<n else v-n,'sourceUVVertex':v,
             'candidateChartIDs':sorted(common),'chartID':next(iter(common)) if len(common)==1 else None}
        mapped.append(row)
        if len(common)!=1:unresolved.append(v)
    assigned=[];unresolved_faces=[]
    for i,face in enumerate(faces):
        if len(face)!=3 or any(not isinstance(v,int) or not 0<=v<count for v in face):raise ValueError('invalid source render face')
        common=set.intersection(*(set(mapped[v]['candidateChartIDs']) for v in face))
        assigned.append({'sourceFace':i,'candidateChartIDs':sorted(common),
                         'chartID':next(iter(common)) if len(common)==1 else None})
        if len(common)!=1:unresolved_faces.append(i)
    charts=[{'chartID':cid,'sourceRenderVertices':[r['renderVertex'] for r in mapped if r['chartID']==cid],
             'sourceRenderFaces':[r['sourceFace'] for r in assigned if r['chartID']==cid],
             'materialRegionOwner':None,'pressureOwner':None} for cid in sorted(chart_ids)]
    boundary_identity={'vertexCount':n,'loops':mesh['loops'],'componentEdges':sorted([(c['componentID'],sorted((e['fromMaterialVertex'],e['toMaterialVertex']) for e in c['materialEdges'])) for c in partition['components']])}
    if connected_sheet:
        boundary_identity['renderSheet'] = 'one-edge-connected-sheet'
    identity_sha=hashlib.sha256(json.dumps(boundary_identity,sort_keys=True,separators=(',',':')).encode()).hexdigest()
    return {'format':'existing-render-chart-mapping-v1','status':'fullyAssigned' if not unresolved and not unresolved_faces else 'unresolved',
            'sourceMeshSHA256':source_mesh_sha256,'boundaryIdentitySHA256':identity_sha,
            'topologyReuse':('One edge-connected generated sheet with inner boundaries; original rows/UV/faces'
                if connected_sheet else 'Same source rows/UV/faces and explicit component identity only; geometric continuity/admission remains separate'),
            'sourceKeyframes':sorted(mesh.get('keyframes',{})),
            'boundaryVertexCount':n,'renderVertexCount':count,
            'rows':mapped,'faces':assigned,'charts':charts,'unresolvedRows':unresolved,
            'unresolvedFaces':unresolved_faces,
            'mappingComplete':not unresolved and not unresolved_faces,
            'mappingStatus':'existingRowsBound' if not unresolved and not unresolved_faces else 'crossChartOrSeamSupportNeedsExplicitOwner',
            'preserved':'original material indices, coefficient values/order, render vertices/faces and authored UV',
            'runtimeAdmitted':False,'materialRegionOwnershipInferred':False,'pressureOwnershipInferred':False}
