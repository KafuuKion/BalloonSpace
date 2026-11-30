"""Existing sparse-map saved-keyframe evaluation, not dynamic runtime admission.

Uses the signed determinant and directed shared-edge ownership checks already
used by CustomShapeStandardMeshBuilder.validateInterior, without its unrelated
all-points-distinct rule. One indexed render buffer gives shared edges identical
positions and authored UV references. No trajectory, remesh, or physical model.
"""
import hashlib,json,math

def canonical_sha(value):
    return hashlib.sha256(json.dumps(value,sort_keys=True,separators=(',',':'),allow_nan=False).encode()).hexdigest()

def mapped_keyframe_positions(mesh,mapping,keyframe):
    boundary=mesh['keyframes'][keyframe];result=[]
    for row in mapping['rows']:
        if row['sourceBoundaryVertex'] is not None:
            p=boundary[row['sourceBoundaryVertex']];result.append((p['x'],p['y']))
        else:
            src=mesh['interior']['meanValueWeights'][row['sourceInterpolationRow']]
            x=y=0.0
            for i,w in zip(src['indices'],src['weights']):
                x+=boundary[i]['x']*w;y+=boundary[i]['y']*w
            result.append((x,y))
    return result

def evaluate_reference_continuity(mesh,mapping,source_mesh_sha256):
    if mapping['sourceMeshSHA256']!=source_mesh_sha256 or mapping['status']!='fullyAssigned':raise ValueError('mapping must match source and be fully assigned')
    rows=mapping['rows'];count=mesh['vertexCount']+len(mesh['interior']['meanValueWeights'])
    if [r['renderVertex'] for r in rows]!=list(range(count)):raise ValueError('mapping does not own one indexed render buffer')
    if any(r['sourceUVVertex']!=r['renderVertex'] for r in rows):raise ValueError('changed authored UV reference')
    faces=mesh['interior']['triangles'];edge_uses={}
    for i,face in enumerate(faces):
        for a,b in zip(face,face[1:]+face[:1]):edge_uses.setdefault((min(a,b),max(a,b)),[]).append((i,a,b))
    boundary={(l['start']+k,l['start']+(k+1)%l['count']) for l in mesh['loops'] for k in range(l['count'])}
    topology=[];shared=0
    for edge,uses in edge_uses.items():
        if len(uses)==1:
            _,a,b=uses[0]
            if (a,b) not in boundary:topology.append({'edge':list(edge),'kind':'unowned-open-edge'})
        elif len(uses)==2:
            _,a,b=uses[0];_,c,d=uses[1]
            if (a,b)!=(d,c):topology.append({'edge':list(edge),'kind':'shared-edge-orientation-mismatch'})
            else:shared+=1
        else:topology.append({'edge':list(edge),'kind':'nonmanifold-edge'})
    for a,b in boundary:
        uses=edge_uses.get((min(a,b),max(a,b)),[])
        if len(uses)!=1 or uses[0][1:]!=(a,b):topology.append({'edge':[a,b],'kind':'source-boundary-not-owned-once'})
    def inspect(points):
        bad=[];minimum=None
        for i,(ia,ib,ic) in enumerate(faces):
            a,b,c=points[ia],points[ib],points[ic]
            area=(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
            if not math.isfinite(area) or area<=0:bad.append({'sourceFace':i,'signedArea2':area,'kind':'nonfinite' if not math.isfinite(area) else 'collapsed' if area==0 else 'reversed'})
            if math.isfinite(area):minimum=area if minimum is None else min(minimum,area)
        return {'triangleCount':len(faces),'nonpositiveOrNonfiniteCount':len(bad),'minimumSignedArea2':minimum,'violations':bad}
    standard=mesh['keyframes']['standard']
    reference=inspect([(p['x'],p['y']) for p in standard+mesh['interior']['interiorPoints']])
    reports={name:inspect(mapped_keyframe_positions(mesh,mapping,name)) for name,pose in mesh['keyframes'].items() if isinstance(pose,list) and len(pose)==mesh['vertexCount']}
    valid=[name for name,r in reports.items() if not r['nonpositiveOrNonfiniteCount'] and not topology]
    ok=not topology and not reference['nonpositiveOrNonfiniteCount'] and len(valid)==len(reports) and bool(reports)
    return {'format':'saved-keyframe-render-continuity-v1','scope':'saved-keyframes-only',
            'status':'referenceKeyframesConsistent' if ok else 'referenceViolation',
            'sourceMeshSHA256':source_mesh_sha256,'sourceMappingSHA256':canonical_sha(mapping),
            'sourceMappingSHAEncoding':'sorted-key compact JSON','boundaryIdentitySHA256':mapping['boundaryIdentitySHA256'],
            'staticReference':reference,'savedKeyframes':reports,'topologyViolations':topology,
            'sharedEdgeCount':shared,'sharedEdgePositionAndUVIdentity':not topology,
            'previewAvailableKeyframes':valid,'previewEvaluation':'mapped_keyframe_positions on source mesh; original indexed faces and authored UV',
            'numericScope':'CPU Double source values, not GPU Float quantization or a continuous between-keyframe sweep',
            'dynamicContinuityValidated':False,'activeKnotValidated':False,'runtimeAdmitted':False}
