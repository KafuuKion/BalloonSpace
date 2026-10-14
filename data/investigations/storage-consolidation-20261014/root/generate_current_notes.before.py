"""Generate a new coherent Notes asset from CURRENT production standard geometry.

Writes exclusively into this investigation. Never calls historical main functions.
The accepted round v3.2/Q78 scheme-E construction is imported as a pinned dependency;
no historical Notes vertex, triangle, MVC, sidecar or Delta data are copied.
"""
import argparse
import copy
import hashlib
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
OUT = HERE.parent
ROOT = HERE.parents[2]
LEGACY = ROOT / '.claude/worktrees/v2-neck-chain-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/scripts'


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def run(certify=False, mesh_preset='approved-chain'):
    import numpy as np
    sys.path.insert(0, str(LEGACY))
    import build_shape as build
    mesh_settings = {'approved-chain': None, 'interior-12mm': (3.0, 0.012), 'interior-18mm': (4.0, 0.018)}
    mesh_setting = mesh_settings[mesh_preset]
    if mesh_setting is not None:
        # Keep all boundary keyframes, neck rows and closing geometry fixed.
        # This changes the newly built interior only; certification may reject it.
        build.BH.MESH.LADDER_ASPECT = mesh_setting[0]
        original_top_region = build.BH.MESH.top_region

        def spaced_top_region(*args, **kwargs):
            kwargs['spacing'] = mesh_setting[1]
            return original_top_region(*args, **kwargs)

        build.BH.MESH.top_region = spaced_top_region
    current_path = ROOT / 'Resources/meshes/notes.balloonmesh'
    current = json.loads(current_path.read_text())
    old_source = Path(build.NC.PROTO) / 'ssf-q67-2026-09-25/assets/notes.balloonmesh'
    reference = json.loads(old_source.read_text())
    # This assertion is the explicit proof allowing the old spline/flank ranges.
    # A future current geometry change must trigger a fresh landmark extraction.
    assert current['loops'] == reference['loops']
    assert current['keyframes']['standard'] == reference['keyframes']['standard']
    assert current['nozzle'] == reference['nozzle']
    assert current['vertexCount'] == 96

    def current_shape_local(name, dx=0.0):
        assert name == 'notes'
        a = json.loads(current_path.read_text())
        N = np.array([[p['x'], p['y']] for p in a['keyframes']['standard']])
        loop = next(x for x in a['loops'] if x['kind'] == 'outer')
        N = N[loop['start']:loop['start'] + loop['count']]
        n = len(N)
        L = N - 0.5 * (N[0] + N[-1]) + [dx, 0.0]
        turn = build.turning_deg(L)
        corners = [i for i in range(n) if turn[i] < build.CONCAVE_DEG or turn[i] > build.CONVEX_DEG]
        return a, L, build.CornerSpline(L, corners), n, corners, turn

    build.shape_local = current_shape_local
    asset, sidecar, v3law, info = build.build('notes')
    canonical_delta = None
    if mesh_setting is not None:
        # Generator's normalization sums can depend on interior matrix shape by
        # a few ULPs. Freeze endpoints to this run's current-source full chain.
        # Only the new interior topology/weights vary across this finite matrix.
        canonical_path = OUT / 'generated/approved-chain/notes.balloonmesh'
        canonical = json.loads(canonical_path.read_text())
        assert asset['vertexCount'] == canonical['vertexCount']
        canonical_delta = {'referenceSHA256': sha(canonical_path), 'maxPointDifferenceMetres': max(float(np.linalg.norm(np.array([p['x'], p['y']]) - np.array([q['x'], q['y']]))) for p, q in zip(asset['keyframes']['max'], canonical['keyframes']['max']))}
        for key in ['keyframes', 'maxNeckDisplacement', 'areaTables']:
            asset[key] = copy.deepcopy(canonical[key])
    asset['sourceSVG'] = 'current Resources/meshes/notes.balloonmesh standard outline; approved round v3.2 neck transplant'
    sidecar['normalSource'] = 'generate_current_notes.py: current standard outline with regenerated neck-chain mesh'
    sidecar['currentSourceSHA256'] = sha(current_path)
    dest = OUT / 'generated' / mesh_preset
    dest.mkdir(parents=True, exist_ok=True)
    for name, obj in [('notes.balloonmesh', asset), ('notes.ssf.json', sidecar), ('notes-v3law.balloonmesh', v3law), ('build-info.json', info)]:
        (dest / name).write_text(json.dumps(obj, default=float, separators=(',', ':')) + '\n')
    deps = {str(Path(m.__file__).resolve().relative_to(ROOT)): sha(m.__file__) for m in list(sys.modules.values()) if getattr(m, '__file__', None) and str(Path(m.__file__).resolve()).startswith(str(ROOT)) and str(m.__file__).endswith('.py')}
    manifest = {'input': str(current_path.relative_to(ROOT)), 'inputSHA256': sha(current_path), 'standardBoundaryExactMatchToHistoricalSource': True, 'historicalNotesTopologyCopied': False, 'meshPreset': mesh_preset, 'interiorSettings': mesh_setting, 'generatorDependencies': deps, 'outputs': {p.name: sha(p) for p in dest.iterdir() if p.is_file()}, 'physicsExecuted': False, 'tauSeconds': 0.04}
    manifest['canonicalBoundaryFreeze'] = canonical_delta
    if certify:
        import nc_cert
        cert = nc_cert.certify(asset, sidecar, v3law=v3law)
        cert_name = 'static-cert.json' if mesh_preset == 'approved-chain' else mesh_preset + '-static-cert.json'
        (OUT / 'raw' / cert_name).write_text(json.dumps(cert, default=lambda o: o.tolist() if hasattr(o, 'tolist') else str(o), indent=2) + '\n')
        manifest['staticCertSummary'] = nc_cert.summary(cert)
    manifest_name = 'generation-manifest.json' if mesh_preset == 'approved-chain' else mesh_preset + '-generation-manifest.json'
    (OUT / 'raw' / manifest_name).write_text(json.dumps(manifest, indent=2) + '\n')
    print(json.dumps({'boundary': asset['vertexCount'], 'interior': len(asset['interior']['interiorPoints']), 'triangles': len(asset['interior']['triangles']), 'delta': len(asset['maxNeckDisplacement']), 'staticCertification': manifest.get('staticCertSummary')}, default=float, indent=2))


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--certify', action='store_true')
    ap.add_argument('--mesh-preset', choices=['approved-chain', 'interior-12mm', 'interior-18mm'], default='approved-chain')
    args = ap.parse_args()
    run(args.certify, args.mesh_preset)
