"""Read frozen standard boundary only. Never import generators or emit a mesh."""
from pathlib import Path
import hashlib
import json
import math

ROOT = Path(__file__).resolve().parents[5]
OUT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'data/investigations/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/references/round-final/round.balloonmesh'
EXPECTED = '719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3'
raw = SOURCE.read_bytes()
assert hashlib.sha256(raw).hexdigest() == EXPECTED
a = json.loads(raw)
p = a['keyframes']['standard']
n = len(p)
axis = a['nozzle']['axis']
assert axis == {'x': 0, 'y': -1}
# These IDs are read from the actual ordered semantic nozzle path.
path = a['nozzle']['vertices']
roots = (path[0], path[-1])
lips = a['nozzle']['lips']
assert len(lips) == 2

def walk_to_plateau(root, step):
    ids = []
    i = root
    # Exact vertical plateau is a geometric property of these frozen bytes.
    # 1e-14m is a read-only arithmetic comparison, not a product tolerance.
    while len(ids) < n:
        ids.append(i)
        j = (i + step) % n
        if abs(p[j]['x'] - p[i]['x']) <= 1e-14 and p[j]['y'] > p[i]['y']:
            bottom = i
            while abs(p[j]['x'] - p[i]['x']) <= 1e-14 and p[j]['y'] > p[i]['y']:
                ids.append(j)
                i, j = j, (j + step) % n
            return ids, bottom, i
        i = j
    raise ValueError('no finite vertical tube interval')

left_ids, left_bottom, left_top = walk_to_plateau(roots[0], -1)
right_ids, right_bottom, right_top = walk_to_plateau(roots[1], 1)
left_ids = [lips[0], a['nozzle']['knot'][0]] + left_ids
right_ids = [lips[1], a['nozzle']['knot'][1]] + right_ids
origin = {'x': (p[left_top]['x'] + p[right_top]['x']) / 2,
          'y': (p[left_top]['y'] + p[right_top]['y']) / 2}

def profile(ids, bottom, top):
    return {'originalIDs': ids, 'tubeBottomOffset': ids.index(bottom),
            'tubeTopOffset': ids.index(top),
            'localMeters': [{'x': p[i]['x'] - origin['x'], 'y': p[i]['y'] - origin['y']} for i in ids]}

def width(ids):
    x, y = (p[i] for i in ids)
    return math.hypot(x['x'] - y['x'], x['y'] - y['y'])

e = {'source': str(SOURCE.relative_to(ROOT)), 'sourceSHA256': EXPECTED,
     'units': 'meters', 'status': 'referenceProfileFrozenOnly',
     'selectionRule': 'first maximal consecutive +inward vertical edge interval from each semantic root; no max frame or row indices used',
     'arithmeticComparisonMeters': 1e-14, 'referenceOrigin': origin,
     'left': profile(left_ids, left_bottom, left_top),
     'right': profile(right_ids, right_bottom, right_top),
     'semanticNozzle': a['nozzle'],
     'measuredWidthsMeters': {'lips': width(lips), 'knot': width(a['nozzle']['knot']), 'root': width(roots)},
     'historicalDesignWidthsMeters': {'synthesizedLip': 0.013 * 0.9, 'synthesizedWaist': 0.0075, 'synthesizedRoot': 0.013},
     'warning': 'historical geometric design and final resampled semantic vertices are different; final coordinates frozen directly'}
(OUT / 'evidence/reference-profile.json').write_text(json.dumps(e, indent=2) + '\n')
lines = ['import BalloonCore', '', '/// SHA-bound standard-only reference; no body, holes, max or mesh data.',
         'enum FrozenRoundStandardNeckProfile {', f'    static let sourceSHA256 = "{EXPECTED}"',
         '    static let recipeID = "frozen-round-final-standard-vertical-tube-v1-2026-10-01"']
for side in ('left', 'right'):
    f = e[side]
    lines += [f'    static let {side}OriginalIDs = {f["originalIDs"]}',
              f'    static let {side}TubeBottomOffset = {f["tubeBottomOffset"]}',
              f'    static let {side}: [Vector2] = [']
    lines += [f'        Vector2(x: {q["x"]!r}, y: {q["y"]!r}),' for q in f['localMeters']]
    lines += ['    ]']
lines += ['}', '']
(OUT / 'candidate/FrozenRoundStandardNeckProfile.swift').write_text('\n'.join(lines))
print(json.dumps({'sha256': EXPECTED, 'leftIDs': left_ids, 'rightIDs': right_ids,
                  'widthsMeters': e['measuredWidthsMeters']}))
