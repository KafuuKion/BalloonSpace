"""Generated authoring geometry -> explicit closure semantics, not admission.

The generator has authored keyframes, not a live tied/zero-width constraint.
Nozzle knot indices are declarations, never active shared-particle evidence.
Diagnostics stay in the existing job receipt, NOT a fifth candidate payload.
"""
import hashlib
import json
import math
from .closure_boundary import classify_boundary


def generated_boundary_report(mesh_bytes, seed_bytes=None):
    mesh = json.loads(mesh_bytes)
    count = mesh['vertexCount']
    loops = [list(range(loop['start'], loop['start'] + loop['count']))
             for loop in mesh['loops']]
    knot = mesh['nozzle']['knot']
    topology = {'vertexCount': count, 'loops': mesh['loops'], 'declaredKnot': knot}
    topology_bytes = json.dumps(topology, sort_keys=True, separators=(',', ':')).encode()
    states = {}
    for name, coordinates in mesh['keyframes'].items():
        if len(coordinates) != count:
            raise ValueError('keyframe material vertex count differs')
        points = [(p['x'], p['y']) for p in coordinates]
        if any(not math.isfinite(v) for p in points for v in p):
            raise ValueError('nonfinite keyframe coordinate')
        # float.as_integer_ratio preserves exact stored binary coordinates:
        # this classifier must not introduce an epsilon weld.
        from fractions import Fraction
        exact = [tuple(Fraction(v) for v in p) for p in points]
        result = classify_boundary(exact, loops, shared_particles=())
        result['activeSharedParticles'] = []
        from .material_cycle_partition import partition_material_cycles
        partition = partition_material_cycles(exact, loops, shared_particles=())
        # Preserve exact area diagnostics in JSON without lossy float conversion.
        def serializable(value):
            if isinstance(value, Fraction):
                return {"numerator": str(value.numerator), "denominator": str(value.denominator)}
            if isinstance(value, dict): return {k: serializable(v) for k,v in value.items()}
            if isinstance(value, list): return [serializable(v) for v in value]
            return value
        result["materialBoundaryComponents"] = serializable(partition)
        if seed_bytes is not None and partition["status"] != "repairBoundary":
            from .authoring_edge_ownership import bind_seed_edge_owners
            result["materialEdgeOwnership"] = bind_seed_edge_owners(partition, mesh, seed_bytes)
        if partition.get("edgePartitionExact"):
            from .chart_render_mapping import bind_render_mapping
            owns_seed_edges = result.get("materialEdgeOwnership", {}).get("status") == "existing-seed-material-edge-owners-bound"
            result["renderChartMapping"] = bind_render_mapping(mesh, partition, hashlib.sha256(mesh_bytes).hexdigest(),
                                                              seed_bound=owns_seed_edges)
            if result["renderChartMapping"]["status"] == "fullyAssigned":
                from .reference_render_continuity import evaluate_reference_continuity
                result["referenceRenderContinuity"] = evaluate_reference_continuity(mesh, result["renderChartMapping"], hashlib.sha256(mesh_bytes).hexdigest())
        states[name] = result
    return {'schema': 'authoring-boundary-semantics/1',
            'status': 'classified-authored-keyframes-only',
            'meshSHA256': hashlib.sha256(mesh_bytes).hexdigest(),
            'topologySHA256': hashlib.sha256(topology_bytes).hexdigest(),
            'declaredKnot': knot, 'states': states,
            'activeClosureEvidence': 'absent: authored metadata is not a runtime constraint',
            'renderAdmitted': False,
            'scope': 'No mesh mutation, no preview certification, no live/runtime admission'}
