"""Round-neck batch (RN-2026-09-25): 1.x standard-state masses of the candidate rounds, for the dynamic preview.

  python3 make_mass.py [combo ...]      (default all nine) -> mass/<combo>/round-standard-mass.json
Runs world-contact-phase2-2026-09-23/mass/calculate-normal-mass.py (unchanged, imported) on assets/<combo>/round.balloonmesh
by pointing its ROOT at a temporary tree whose Resources/meshes/round.balloonmesh is the candidate; only the 'source'
field is rewritten to the candidate path. Same formulas as the SSF-Q67 round's mass file (latex 2.8 g, 1.x standard
content, added mass 0.5 rho V), so the candidates differ from it only through their own standard keyframe.
"""
import importlib.util
import json
import os
import shutil
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
BASE = HERE.parent
PROTO = BASE.parent
spec = importlib.util.spec_from_file_location('cnm', PROTO / 'world-contact-phase2-2026-09-23' / 'mass' / 'calculate-normal-mass.py')
cnm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cnm)
sys.path.insert(0, str(BASE / 'scripts'))
from build_assets import combos  # noqa: E402

names = sys.argv[1:] or [c[0] for c in combos()]
for name in names:
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / 'Resources' / 'meshes').mkdir(parents=True)
        shutil.copy(BASE / 'assets' / name / 'round.balloonmesh', Path(tmp) / 'Resources' / 'meshes' / 'round.balloonmesh')
        cnm.ROOT = Path(tmp)
        r = cnm.asset_mass('round', 'standard')
    r['source'] = f'data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/{name}/round.balloonmesh'
    out = HERE / 'mass' / name
    out.mkdir(parents=True, exist_ok=True)
    (out / 'round-standard-mass.json').write_text(json.dumps(r, indent=2, sort_keys=True) + '\n')
    print(name, 'inertial %.4f kg, weight/inertia %.4f, normal net area %.4f m2' % (r['inertial_mass_kg'], r['weight_to_inertia_ratio'], r['normal_net_area_m2']))
