"""Pure bytes-in/bytes-out API for the frozen, hole-free round reference.

No file discovery, filesystem output, dependency installation, or numerical work
occurs on import. Callers own output staging and process/resource isolation.
"""
import copy
import hashlib
import json
import math

# Exact input identities from static-reference-dependencies-v1/manifest.json.
FROZEN_SHA256 = {
    'source_mesh': '336cf9f75f31e39bd405a6d590fc61d50b1ba56ee1db0fe0185df7539f77a219',
    'source_sidecar': '0a6897e1642301d555d7e8b5f61b6e458a63a01d37373cdd8a30a3f96aa0ebcd',
    'round_final_reference_mesh': '719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3',
    'round_final_sidecar': '7abfa2975eef268fd317e91580cb5c6f454977f1d0c63e2d4cddcb83d5f72255',
    'q67_reference_mesh': 'fab085ae7afb5e2d508b25b03a06d3e9133e280c215e1c30987dcfc01356c68c',
    'q67_reference_sidecar': 'd33d69e3afc0abe85c7cf53000a36a77d7783f87b9c77c46b33c1994049e8f5d',
}


def _decode(raw):
    if not isinstance(raw, bytes):
        raise TypeError('bytes input required')
    value = json.loads(raw)
    if not isinstance(value, dict):
        raise ValueError('JSON object required')
    return value


def _frozen(name, raw):
    value = _decode(raw)
    if hashlib.sha256(raw).hexdigest() != FROZEN_SHA256[name]:
        raise ValueError('frozen input SHA mismatch: ' + name)
    return value


def _round(value):
    if value.get('shape') != 'round':
        raise ValueError('original round identity required')
    if len(value.get('loops', [])) != 1 or value['loops'][0]['kind'] != 'outer':
        raise ValueError('only the frozen hole-free round topology is supported')
    if 'maxNeckDisplacement' not in value:
        raise ValueError('real maxNeckDisplacement is required; missing Delta cannot be replaced with zero')
    if len(value['maxNeckDisplacement']) != value['vertexCount']:
        raise ValueError('Delta vertex count mismatch')
    if value['vertexCount'] != 166 or value['loops'][0] != {'count': 166, 'kind': 'outer', 'start': 0}:
        raise ValueError('frozen round boundary topology required')
    for points in list(value['keyframes'].values()) + [value['maxNeckDisplacement']]:
        if any(not isinstance(p[c], (int, float)) or not math.isfinite(p[c]) for p in points for c in ('x', 'y')):
            raise ValueError('finite keyframe and Delta coordinates required')
    if not any(p[c] != 0 for p in value['maxNeckDisplacement'] for c in ('x', 'y')):
        raise ValueError('zero Delta field is not the frozen round reference')


def _json_default(value):
    if hasattr(value, 'tolist'):
        return value.tolist()
    raise TypeError('non-JSON result: ' + type(value).__name__)


def encode_json(value):
    """Strict JSON serialization; no string fallback or nonfinite literals."""
    return json.dumps(value, separators=(',', ':'), default=_json_default, allow_nan=False).encode('utf-8')


def certify_round(*, mesh, sidecar, round_final_reference_mesh,
                  q67_reference_mesh, q67_reference_sidecar):
    """Certify a round candidate (including red controls), preserving both laws.

    Q67 bytes are mandatory and bound, although the hole-free v3.2 round branch
    does not use ref_stretch. Q67 is not passed as CERT's normal-compile reference:
    those assets have different interior meshes and represent a different role.
    """
    candidate = _decode(mesh)
    _round(candidate)
    paired_sidecar = _frozen('round_final_sidecar', sidecar)
    round_reference = _frozen('round_final_reference_mesh', round_final_reference_mesh)
    q67 = _frozen('q67_reference_mesh', q67_reference_mesh)
    _frozen('q67_reference_sidecar', q67_reference_sidecar)
    from . import nc_cert
    adapted = nc_cert.certify(copy.deepcopy(candidate), copy.deepcopy(paired_sidecar),
                              q67_reference=q67, round_bbox_reference=round_reference)
    original = adapted.pop('originalV3Report')
    return {
        'scope': 'frozen hole-free round static reference only',
        'originalV3Report': original,
        'v32Report': adapted,
        'q67ReferenceUse': 'bound input; ref_stretch is inapplicable to hole-free round',
        'localFillPhysicalCertification': 'not performed',
        'arbitrarySVG': 'unsupported',
        'inputSHA256': {key: hashlib.sha256(raw).hexdigest() for key, raw in {
            'mesh': mesh, 'sidecar': sidecar, 'round_final_reference_mesh': round_final_reference_mesh,
            'q67_reference_mesh': q67_reference_mesh, 'q67_reference_sidecar': q67_reference_sidecar,
        }.items()},
    }


def generate_round(*, source_mesh, source_sidecar, round_final_reference_mesh,
                   round_final_sidecar, q67_reference_mesh, q67_reference_sidecar):
    """Rebuild original round-final mesh from the exact frozen round-v3 bytes.

    The original build_round_final creates only mesh. Its sidecar is explicitly
    supplied, copied unchanged and described as reference-copy, never generated.
    """
    source = _frozen('source_mesh', source_mesh)
    _round(source)
    _frozen('source_sidecar', source_sidecar)
    # Validate every caller input before beginning numerical generation.
    _frozen('round_final_reference_mesh', round_final_reference_mesh)
    _frozen('round_final_sidecar', round_final_sidecar)
    _frozen('q67_reference_mesh', q67_reference_mesh)
    _frozen('q67_reference_sidecar', q67_reference_sidecar)
    from .build_round_final import build
    mesh = encode_json(build(source))
    report = certify_round(mesh=mesh, sidecar=round_final_sidecar,
                           round_final_reference_mesh=round_final_reference_mesh,
                           q67_reference_mesh=q67_reference_mesh,
                           q67_reference_sidecar=q67_reference_sidecar)
    inputs = locals()
    return {'mesh': mesh, 'sidecar': round_final_sidecar, 'report': report,
            'sidecarProvenance': 'caller-supplied frozen round-final reference-copy; not generated',
            'inputSHA256': {key: hashlib.sha256(inputs[key]).hexdigest() for key in FROZEN_SHA256}}
