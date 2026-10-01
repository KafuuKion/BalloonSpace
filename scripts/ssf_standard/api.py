"""Pure bytes boundary for the frozen historical standard-mesh generator.

No certification, file I/O, cache, registration or standard-mesh construction.
"""
from dataclasses import dataclass, asdict, field
import hashlib
import json
import math
from collections.abc import Mapping
from . import ssf_generator_rn3 as _gen
from .recipe import RECIPE_ID, CANONICAL_PARAMS

GenerationFailure = _gen.GenerationFailure


class InputRejected(ValueError):
    def __init__(self, code, detail):
        self.code, self.detail = code, detail
        super().__init__(f'{code}: {detail}')


@dataclass(frozen=True)
class ResourceLimits:
    max_input_bytes: int
    max_boundary_vertices: int
    max_interior_vertices: int
    max_triangles: int
    max_weight_entries: int
    max_dense_weight_cells: int
    max_bem_panels: int
    max_regions: int


@dataclass(frozen=True)
class GeneratedUncertified:
    mesh_bytes: bytes
    sidecar_bytes: bytes
    input_sha256: str
    recipe_id: str
    status: str = field(default='generatedUncertified', init=False)


def _require(ok, code, detail):
    if not ok:
        raise InputRejected(code, detail)


def _finite(x):
    if type(x) not in (int, float):
        return False
    try:
        return math.isfinite(x)
    except OverflowError:
        # JSON integers can exceed Double range without being invalid JSON.
        return False


def _ids(xs, bound, label, minimum=1):
    _require(isinstance(xs, list) and len(xs) >= minimum, 'input_contract', label)
    _require(all(type(i) is int and 0 <= i < bound for i in xs), 'input_contract', label + ' IDs')
    _require(len(xs) == len(set(xs)), 'input_contract', label + ' duplicate IDs')


def _no_duplicate_keys(pairs):
    d = {}
    for k, v in pairs:
        _require(k not in d, 'input_contract', 'duplicate JSON key: ' + k)
        d[k] = v
    return d


def _bad_constant(value):
    raise InputRejected('input_contract', 'nonfinite JSON number: ' + value)


def _check(raw, limits):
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
            _ids(c['vertexIDs'], nb, 'region ' + c['name'], minimum=3)
        root = [noz[0]['vertexIDs'][0], noz[0]['vertexIDs'][-1]]
        _require(all(i < outer_n for i in root), 'input_contract', 'root pair on outer')
        names = [c['name'] for c in C + H]
        _require(len(names) == len(set(names)), 'input_contract', 'unique region names')
        tables = raw['areaTables']
        table_names = [a['regionName'] for a in tables]
        _require(len(table_names) == len(set(table_names)) and set(table_names) == set(names), 'input_contract', 'areaTables region mapping')
        for a in tables:
            _require(isinstance(a['values'], list) and len(a['values']) == 65 and all(_finite(v) for v in a['values']), 'input_contract', 'areaTables values')
        edges = raw['unstretchedEdgeLength']
        _require(isinstance(edges, list) and len(edges) == nb and all(_finite(e) and e > 0 for e in edges), 'input_contract', 'compiled rest edges')
        _require(_finite(raw['lambdaMax']) and abs(raw['lambdaMax'] - _gen.LMAX) < 1e-12 and all(_finite(c['lambdaStd']) and abs(c['lambdaStd'] - _gen.LSTD) < 1e-12 for c in C), 'material_constants_mismatch', 'historical LSTD/LMAX only; nozzle throat lambdaStd is not chamber lambdaStd')
    except (KeyError, TypeError, IndexError, AttributeError) as exc:
        raise InputRejected('input_contract', str(exc)) from exc


def generate_standard_mesh(standard_mesh_bytes, *, expected_input_sha256, source_id, recipe_id, params, limits):
    """Return GeneratedUncertified from complete standard mesh bytes and full canonical params.

    source_id is a literal provenance label, never a file path or cache key.
    The caller explicitly supplies every resource limit and expected input SHA.
    InputRejected is new boundary rejection; historical GenerationFailure/code/detail
    and unexpected numerical exceptions are not rewritten or certified.
    """
    _require(type(standard_mesh_bytes) is bytes, 'input_contract', 'immutable bytes required')
    _require(isinstance(limits, ResourceLimits) and all(type(v) is int and v > 0 for v in asdict(limits).values()), 'input_contract', 'explicit positive integer limits')
    _require(len(standard_mesh_bytes) <= limits.max_input_bytes, 'resource_limit', 'input bytes')
    digest = hashlib.sha256(standard_mesh_bytes).hexdigest()
    _require(type(expected_input_sha256) is str and expected_input_sha256 == digest, 'input_drift', 'expected input SHA256 differs')
    _require(isinstance(source_id, str) and bool(source_id), 'input_contract', 'explicit source label')
    _require(recipe_id == RECIPE_ID, 'unsupported_recipe', 'historical canonical recipe ID required')
    _require(isinstance(params, Mapping) and set(params) == set(CANONICAL_PARAMS) and all(type(params[k]) is type(v) and params[k] == v for k, v in CANONICAL_PARAMS.items()), 'unsupported_recipe', 'all exact frozen params required; no missing, unknown or fault keys')
    try:
        raw = json.loads(standard_mesh_bytes, object_pairs_hook=_no_duplicate_keys, parse_constant=_bad_constant)
    except (ValueError, UnicodeError, RecursionError) as exc:
        if isinstance(exc, InputRejected):
            raise
        raise InputRejected('input_contract', 'invalid JSON: ' + str(exc)) from exc
    _require(isinstance(raw, dict), 'input_contract', 'mesh object')
    _check(raw, limits)
    asset, sidecar, _ = _gen.generate(raw, source_id, dict(params))
    # Original JSON formats retained. allow_nan=False refuses an invalid result,
    # it does not clamp, alter a mesh, or convert numerical failure into passed.
    mesh = json.dumps(asset, separators=(',', ':'), allow_nan=False).encode('utf-8')
    sc = json.dumps(sidecar, indent=1, default=float, allow_nan=False).encode('utf-8')
    return GeneratedUncertified(mesh, sc, digest, recipe_id)
