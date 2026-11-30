"""Bind existing seed material-edge owners without guessing chart ownership."""
import hashlib
import json


def bind_seed_edge_owners(partition, mesh, seed_bytes):
    seed = json.loads(seed_bytes)
    if (seed['vertexCount'] != mesh['vertexCount'] or seed['loops'] != mesh['loops']
            or seed['standard'] != mesh['keyframes']['standard']
            or seed['source']['sourceSHA256'] != mesh['sourceSHA256']):
        raise ValueError('seed differs from generated material topology/source')
    owners = seed['material']['boundaryEdgeOwner']
    regions = seed['material']['calibratedRegions']
    if len(owners) != mesh['vertexCount']:
        raise ValueError('incomplete edge ownership')
    for edge_id, owner in enumerate(owners):
        if (type(owner) is not int or owner not in range(len(regions))
                or edge_id not in regions[owner]['edgeIDs']):
            raise ValueError('owner does not contain its material edge')
    source_edges = {(v, loop["start"] + (v-loop["start"]+1) % loop["count"]): v
                    for loop in seed["loops"] for v in range(loop["start"],loop["start"]+loop["count"])}
    bound = []
    for component in partition['components']:
        edges = []
        for edge in component['materialEdges']:
            pair = (edge["fromMaterialVertex"], edge["toMaterialVertex"])
            if pair not in source_edges:
                raise ValueError("component edge is not a directed seed boundary edge")
            edge_id = source_edges[pair]
            owner = owners[edge_id]
            edges.append({**edge, 'seedBoundaryEdgeIndex': edge_id, 'seedRegionIndex': owner,
                          'seedRegionName': regions[owner]['name']})
        bound.append({'componentID': component['componentID'], 'materialEdges': edges,
                      'materialChartOwner': None,
                      'chartOwnership': 'not inferred from boundary region ownership'})
    return {'seedSHA256': hashlib.sha256(seed_bytes).hexdigest(),
            'status': 'existing-seed-material-edge-owners-bound', 'components': bound,
            'scope': 'Original edge ownership only; no inferred UV/chart/pressure ownership'}
