"""Generation-time reuse of the existing constrained two-triangle edge flip.

One fixed topology for existing reference and saved keyframes. No runtime flip,
physical model, new vertex, UV/weight change, or arbitrary trajectory acceptance.
Only boundary-only four-corner patches in one authored region are handled here;
unsupported patches remain explicit instead of escalating to a remesher.
"""
import copy,math
from collections import defaultdict
from fractions import Fraction
if __package__:
    from .material_cycle_partition import partition_material_cycles
    from .chart_render_mapping import bind_render_mapping
    from .reference_render_continuity import mapped_keyframe_positions,evaluate_reference_continuity,canonical_sha
else:
    from material_cycle_partition import partition_material_cycles
    from chart_render_mapping import bind_render_mapping
    from reference_render_continuity import mapped_keyframe_positions,evaluate_reference_continuity,canonical_sha

def area(points,t):
    a,b,c=(points[i] for i in t)
    return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])

def repair_reference_topology(mesh,seed,source_mesh_sha256):
    if seed['vertexCount']!=mesh['vertexCount'] or seed['loops']!=mesh['loops'] or seed['standard']!=mesh['keyframes']['standard']:
        raise ValueError('authored material seed does not match source mesh reference')
    loops=[list(range(l['start'],l['start']+l['count'])) for l in mesh['loops']]
    boundary=[(p['x'],p['y']) for p in mesh['keyframes']['standard']]
    # Partition predicates use the exact stored binary coordinates.
    partition=partition_material_cycles([(Fraction(x),Fraction(y)) for x,y in boundary],loops)
    mapping=bind_render_mapping(mesh,partition,source_mesh_sha256)
    positions={name:mapped_keyframe_positions(mesh,mapping,name) for name in mesh['keyframes']}
    positions['staticReference']=boundary+[(p['x'],p['y']) for p in mesh['interior']['interiorPoints']]
    result=copy.deepcopy(mesh);faces=result['interior']['triangles'];n=mesh['vertexCount']
    regions=seed['material']['calibratedRegions'];members={r['name']:set(r['vertexIDs']) for r in regions}
    protected={tuple(sorted((a,b))) for ids in loops+[r['vertexIDs'] for r in regions] for a,b in zip(ids,ids[1:]+ids[:1])}
    def owners():
        out=defaultdict(list)
        for i,t in enumerate(faces):
            for u,v in zip(t,t[1:]+t[:1]):out[tuple(sorted((u,v)))].append(i)
        return out
    initial=[i for i,t in enumerate(faces) if any(not math.isfinite(area(p,t)) or area(p,t)<=0 for p in positions.values())]
    changes=[]
    for target in initial:
        face=faces[target]
        if all(math.isfinite(area(p,face)) and area(p,face)>0 for p in positions.values()):continue
        adjacency=owners()
        for u,v in zip(face,face[1:]+face[:1]):
            edge=tuple(sorted((u,v)));inc=adjacency[edge]
            if edge in protected or len(inc)!=2:continue
            other=next(i for i in inc if i!=target)
            a=next((x for x in face if x not in (u,v)),None)
            b=next((x for x in faces[other] if x not in (u,v)),None)
            if a is None or b is None or len({a,b,u,v})!=4 or max(a,b,u,v)>=n:continue
            eligible=[name for name,ids in members.items() if {a,b,u,v}<=ids]
            if len(eligible)!=1 or tuple(sorted((a,b))) in adjacency:continue
            new=[[a,u,b],[a,b,v]]
            # Identical outer four directed edges; only the common diagonal
            # changes. Positive new faces in every existing coordinate state
            # keep that fixed replacement internal to the same oriented patch.
            if not all(math.isfinite(area(p,t)) and area(p,t)>0 for p in positions.values() for t in new):continue
            old=[list(face),list(faces[other])]
            faces[target],faces[other]=new
            changes.append({'sourceFaces':[target,other],'oldFaces':old,'newFaces':new,
                            'oldDiagonal':[u,v],'newDiagonal':[a,b],'authoredRegion':eligible[0],
                            'savedStateMinimumSignedArea2':{name:min(area(p,t) for t in new) for name,p in positions.items()}})
            break
    remaining=[i for i,t in enumerate(faces) if any(not math.isfinite(area(p,t)) or area(p,t)<=0 for p in positions.values())]
    assert all(result[k]==mesh[k] for k in mesh if k!='interior')
    assert all(result['interior'][k]==mesh['interior'][k] for k in mesh['interior'] if k!='triangles')
    return result,{'status':'fixedTopologyForSavedKeyframes' if not remaining else 'unresolvedReferenceFaces',
                   'sourceMeshSHA256':source_mesh_sha256,'changes':changes,'remainingFaces':remaining,
                   'unchanged':'boundary/physical states, all vertices, UVs, sparse weights, material/region data and face count',
                   'generationTimeOnly':True,'dynamicTopologySwitch':False,'runtimeAdmitted':False}
