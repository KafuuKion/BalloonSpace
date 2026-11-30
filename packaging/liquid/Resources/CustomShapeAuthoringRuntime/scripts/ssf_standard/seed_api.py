"""Pure StandardMeshSeed boundary. No fake D/M, old area values, I/O or certification."""
import copy
import hashlib
import json
import math
import re
from dataclasses import asdict
from collections.abc import Mapping
from collections import Counter
from . import ssf_generator_rn3 as _gen
from .api import (ResourceLimits, GeneratedUncertified, InputRejected, _require, _finite,
                  _ids, _no_duplicate_keys, _bad_constant)
from .recipe import RECIPE_ID, CANONICAL_PARAMS

SEED_SCHEMA = 'standardmeshseed/1.0'
# BalloonCore/LatexLaw.swift:28-33,78-107 and PhysicsConstants.swift:18.
# Keep the arithmetic order of the Swift static calibrated law.
CALIBRATED_LAW = {
    'c1': 0.18e6, 'c2': 0.018e6,
    't0': 2.8e-3 / 930.0 / (2.0 * (math.pi / 4.0 * 0.075 * 0.070 + (0.135 - 0.075) * 0.024)),
    'lambdaMax': 16.0 * 0.0254 / 0.070, 'hardenExponent': 4.0,
}
SEED_FIELDS = frozenset(('schema', 'stage', 'vertexCount', 'standard', 'loops', 'nozzle',
                         'chambers', 'throats', 'interior', 'compiledRestEdgeLength',
                         'regionOrder', 'material', 'source'))


def _region_walk(ids, bound, label):
    # A hole uses a real forward/reverse bridge, so a simple unique-ID rule is invalid.
    _require(isinstance(ids, list) and 3 <= len(ids) <= 3 * bound, 'input_contract', label)
    _require(all(type(i) is int and 0 <= i < bound for i in ids), 'input_contract', label + ' IDs')
    edges = {}
    for a, b in zip(ids, ids[1:] + ids[:1]):
        _require(a != b, 'input_contract', label + ' zero edge')
        edges[a, b] = edges.get((a, b), 0) + 1
    _require(all(n == 1 for n in edges.values()), 'input_contract', label + ' repeated directed edge')
    # Repeated vertices are accepted only as endpoints of actual cancelling bridges.
    repeated = {i for i, n in Counter(ids).items() if n > 1}
    bridges = {i for (a, b) in edges if (b, a) in edges for i in (a, b)}
    _require(repeated <= bridges, 'input_contract', label + ' invalid repeated vertex')


def _material_and_source(seed, source_id):
    """Validate the real static-calibration record, without treating it as certification."""
    try:
        material, source = seed['material'], seed['source']
        _require(source['sourceID'] == source_id, 'input_drift', 'source label differs')
        _require(isinstance(source['shapeID'], str) and bool(source['shapeID']),
                 'input_contract', 'actual custom shape identity')
        for field in ('sourceSHA256', 'preparedSHA256', 'referenceSHA256'):
            _require(type(source[field]) is str and re.fullmatch('[0-9a-f]{64}', source[field]) is not None,
                     'input_contract', 'source ' + field)
        _require(material['nozzleTransitionApplied'] is False, 'input_contract', 'static compiler transition contract')
        _require(_finite(material['lambdaMax']) and abs(material['lambdaMax'] - _gen.LMAX) < 1e-12
                 and _finite(material['chamberLambdaStd']) and abs(material['chamberLambdaStd'] - _gen.LSTD) < 1e-12,
                 'material_constants_mismatch', 'historical LSTD/LMAX only')
        law = material['law']
        _require(isinstance(law, dict) and set(law) == set(CALIBRATED_LAW)
                 and all(_finite(law[k]) and law[k] == v for k, v in CALIBRATED_LAW.items())
                 and law['lambdaMax'] == material['lambdaMax'],
                 'material_constants_mismatch', 'exact static calibrated material law required')
        regions = seed['chambers'] + seed['throats']
        names = [r['name'] for r in regions]
        _require(seed['regionOrder'] == names, 'input_contract', 'regionOrder must match actual planned order')
        snapshots = material['calibratedRegions']
        _require(isinstance(snapshots, list) and [r['name'] for r in snapshots] == names,
                 'input_contract', 'calibrated region order')
        for planned, actual in zip(regions, snapshots):
            _require(actual['vertexIDs'] == planned['vertexIDs'] and _finite(actual['lambdaStd'])
                     and actual['lambdaStd'] >= 1 and _finite(actual['thicknessScale']) and actual['thicknessScale'] > 0,
                     'input_contract', 'calibrated region geometry/material')
        owners = material['boundaryEdgeOwner']
        _require(isinstance(owners, list) and len(owners) == seed['vertexCount']
                 and all(type(i) is int and 0 <= i < len(regions) for i in owners),
                 'input_contract', 'complete compiled edge owners')
        nozzle = seed['nozzle']['vertices']
        _require(len(nozzle) == 6, 'input_contract', 'six real nozzle vertices')
        count = seed['loops'][0]['count']
        _require(all((a + 1) % count == b for a, b in zip(nozzle, nozzle[1:])),
                 'input_contract', 'consecutive semantic nozzle path')
        retained = material['retainedNozzleEdges']
        _require(isinstance(retained, list) and len(retained) == 5, 'input_contract', 'five retained compiled edges')
        for edge, a, b in zip(retained, nozzle, nozzle[1:]):
            _require(edge['startID'] == a and edge['endID'] == b and _finite(edge['compiledMeters'])
                     and edge['compiledMeters'] == seed['compiledRestEdgeLength'][a],
                     'input_contract', 'retained compiled edge binding')
    except (KeyError, TypeError, IndexError, AttributeError) as exc:
        raise InputRejected('input_contract', str(exc)) from exc


def _check_seed_geometry(raw, limits):
    """Structural bounds only. Geometric and algorithmic failures remain historical."""
    try:
        nb = raw['vertexCount']
        _require(type(nb) is int and nb >= 3, 'input_contract', 'vertexCount')
        _require(nb <= limits.max_boundary_vertices, 'resource_limit', 'boundary vertices')
        P = raw['keyframes']['standard']
        _require(isinstance(P, list) and len(P) == nb, 'input_contract', 'standard point count')
        _require(all(_finite(p['x']) and _finite(p['y']) for p in P), 'input_contract', 'standard finite coordinates')
        loops = raw['loops']
        _require(isinstance(loops, list) and loops, 'input_contract', 'ordered loops')
        _require(sum(L['kind'] == 'outer' for L in loops) == 1, 'input_contract', 'one outer loop')
        cursor, hole_panels = 0, 0
        for L in loops:
            _require(L['kind'] in ('outer', 'hole'), 'input_contract', 'loop kind')
            _require(type(L['start']) is int and type(L['count']) is int and L['start'] == cursor and L['count'] >= 3, 'input_contract', 'ordered loop partition')
            if L['kind'] == 'outer':
                _require(cursor == 0, 'input_contract', 'historical cylneck requires outer.start == 0')
            else:
                hole_panels += L['count']
            cursor += L['count']
        _require(cursor == nb, 'input_contract', 'loops cover boundary exactly')
        _require(hole_panels <= limits.max_bem_panels, 'resource_limit', 'BEM panels (frozen bem_sub=1)')
        outer_n = loops[0]['count']
        interior = raw['interior']
        W, T = interior['meanValueWeights'], interior['triangles']
        _require(isinstance(W, list) and isinstance(T, list) and len(W) > 0 and len(T) > 0, 'input_contract', 'nonempty interior MVC and triangles')
        _require(len(W) <= limits.max_interior_vertices and len(T) <= limits.max_triangles, 'resource_limit', 'interior/triangles')
        _require(len(W) * nb <= limits.max_dense_weight_cells, 'resource_limit', 'dense MVC allocation')
        _require(sum(len(m['indices']) for m in W) <= limits.max_weight_entries, 'resource_limit', 'MVC weight entries')
        for m in W:
            _ids(m['indices'], nb, 'MVC')
            _require(isinstance(m['weights'], list) and len(m['weights']) == len(m['indices']) and all(_finite(w) for w in m['weights']), 'input_contract', 'MVC weights')
        for t in T:
            _ids(t, nb + len(W), 'triangle', minimum=3)
            _require(len(t) == 3, 'input_contract', 'triangle cardinality')
        nozzle = raw['nozzle']
        _ids(nozzle['lips'], outer_n, 'nozzle lips', minimum=2)
        _ids(nozzle['knot'], outer_n, 'nozzle knot', minimum=2)
        _require(len(nozzle['lips']) == len(nozzle['knot']) == 2, 'input_contract', 'lip/knot pairs')
        _ids(nozzle['vertices'], outer_n, 'nozzle vertices')
        _require(set(nozzle['lips'] + nozzle['knot']).issubset(nozzle['vertices']), 'input_contract', 'nozzle role membership')
        ax = nozzle['axis']
        _require(_finite(ax['x']) and _finite(ax['y']) and _finite(ax['x'] * ax['x'] + ax['y'] * ax['y']) and ax['x'] * ax['x'] + ax['y'] * ax['y'] > 0, 'input_contract', 'nonzero finite nozzle axis')
        C, H = raw['chambers'], raw['throats']
        _require(isinstance(C, list) and C and isinstance(H, list) and H, 'input_contract', 'chambers/throats')
        _require(len(C) + len(H) <= limits.max_regions, 'resource_limit', 'regions')
        _require(all(type(t['isNozzle']) is bool for t in H), 'input_contract', 'isNozzle boolean')
        noz = [t for t in H if t['isNozzle']]
        _require(len(noz) == 1, 'input_contract', 'one nozzle throat')
        for c in C + H:
            _require(isinstance(c['name'], str) and c['name'], 'input_contract', 'region name')
            _region_walk(c['vertexIDs'], nb, 'region ' + c['name'])
        root = [noz[0]['vertexIDs'][0], noz[0]['vertexIDs'][-1]]
        _require(all(i < outer_n for i in root), 'input_contract', 'root pair on outer')
        names = [c['name'] for c in C + H]
        _require(len(names) == len(set(names)), 'input_contract', 'unique region names')
        edges = raw['unstretchedEdgeLength']
        _require(isinstance(edges, list) and len(edges) == nb and all(_finite(e) and e > 0 for e in edges), 'input_contract', 'compiled rest edges')
        _require(_finite(raw['lambdaMax']) and abs(raw['lambdaMax'] - _gen.LMAX) < 1e-12 and all(_finite(c['lambdaStd']) and abs(c['lambdaStd'] - _gen.LSTD) < 1e-12 for c in C), 'material_constants_mismatch', 'historical LSTD/LMAX only; nozzle throat lambdaStd is not chamber lambdaStd')
    except (KeyError, TypeError, IndexError, AttributeError) as exc:
        raise InputRejected('input_contract', str(exc)) from exc


def generate_standard_seed(seed_bytes, *, expected_input_sha256, source_id, recipe_id, params, limits):
    """Generate real D/M/Delta/area values from a standard-only statically calibrated seed.

    The numerical kernel is unchanged. regionOrder is passed as actual names only;
    no old D/M or invented area values are required. This boundary is structural,
    and successful generation is always GeneratedUncertified.
    """
    _require(type(seed_bytes) is bytes, 'input_contract', 'immutable bytes required')
    _require(isinstance(limits, ResourceLimits) and all(type(v) is int and v > 0 for v in asdict(limits).values()),
             'input_contract', 'explicit positive integer limits')
    _require(len(seed_bytes) <= limits.max_input_bytes, 'resource_limit', 'input bytes')
    digest = hashlib.sha256(seed_bytes).hexdigest()
    _require(type(expected_input_sha256) is str and expected_input_sha256 == digest,
             'input_drift', 'expected input SHA256 differs')
    _require(isinstance(source_id, str) and bool(source_id), 'input_contract', 'explicit source label')
    _require(recipe_id == RECIPE_ID, 'unsupported_recipe', 'historical canonical recipe ID required')
    _require(isinstance(params, Mapping) and set(params) == set(CANONICAL_PARAMS)
             and all(type(params[k]) is type(v) and params[k] == v for k, v in CANONICAL_PARAMS.items()),
             'unsupported_recipe', 'all exact frozen params required; no fault keys')
    try:
        seed = json.loads(seed_bytes, object_pairs_hook=_no_duplicate_keys, parse_constant=_bad_constant)
    except (ValueError, UnicodeError, RecursionError) as exc:
        if isinstance(exc, InputRejected):
            raise
        raise InputRejected('input_contract', 'invalid JSON: ' + str(exc)) from exc
    _require(isinstance(seed, dict) and seed.get('schema') == SEED_SCHEMA
             and seed.get('stage') == 'standardMeshPrepared', 'input_contract', 'standard seed schema/stage')
    _require(set(seed) == SEED_FIELDS, 'input_contract', 'complete seed fields only; no derived placeholders')
    _require(not {'keyframes', 'maxNeckDisplacement', 'areaTables'} & set(seed),
             'input_contract', 'seed must not contain old or placeholder derived fields')
    try:
        # These keys are actual standard input fields read by the frozen kernel.
        raw = {k: copy.deepcopy(seed[k]) for k in ('vertexCount', 'loops', 'nozzle', 'chambers', 'throats', 'interior')}
        raw['keyframes'] = {'standard': copy.deepcopy(seed['standard'])}
        raw['lambdaMax'] = seed['material']['lambdaMax']
        raw['unstretchedEdgeLength'] = copy.deepcopy(seed['compiledRestEdgeLength'])
        raw['schema'] = 'balloonmesh/1.1'
        raw['shape'] = seed['source']['shapeID']
        raw['sourceSHA256'] = seed['source']['sourceSHA256']
        raw['units'] = 'meters'
    except (KeyError, TypeError, IndexError, AttributeError) as exc:
        raise InputRejected('input_contract', str(exc)) from exc
    _check_seed_geometry(raw, limits)
    _material_and_source(seed, source_id)
    source = seed['source']
    shoulders = source.get('authoredNeckShoulders')
    if source.get('boundaryRevision') == 'selected-svg-neck-cap-v1':
        _require(isinstance(shoulders, list) and len(shoulders) == 2
                 and all(type(i) is int and 0 <= i < raw['loops'][0]['count'] for i in shoulders)
                 and len(set(shoulders)) == 2 and set(shoulders).isdisjoint(raw['nozzle']['vertices'])
                 and source['referenceSHA256'] == source['sourceSHA256'],
                 'input_contract', 'authored SVG nozzle shoulders')
        raw['authoredNeckShoulders'] = shoulders
    else:
        _require(shoulders is None, 'input_contract', 'unexpected authored neckline')
    # Historical generate only reads regionName from this sequence. Values are
    # produced by build_area_tables inside the numerical kernel, never faked here.
    raw['areaTables'] = [{'regionName': name} for name in seed['regionOrder']]
    asset, sidecar, _ = _gen.generate(raw, source_id, dict(params))
    sidecar['standardSeed'] = {'schema': seed['schema'], 'inputSHA256': digest,
                               'source': seed['source'], 'material': seed['material']}
    mesh = json.dumps(asset, separators=(',', ':'), allow_nan=False).encode('utf-8')
    sc = json.dumps(sidecar, indent=1, default=float, allow_nan=False).encode('utf-8')
    return GeneratedUncertified(mesh, sc, digest, recipe_id)
