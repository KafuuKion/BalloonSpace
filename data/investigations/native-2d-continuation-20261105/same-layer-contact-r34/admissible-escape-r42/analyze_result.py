"""Offline audit of recorded IEEE geometry; never advances a World."""
from pathlib import Path
from fractions import Fraction as F
from decimal import Decimal
from shapely.geometry import Polygon
import base64, json, math, struct, sys
H = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(H.parent))
from resolve_raw import resolve
result = json.loads((H / 'CANDIDATE-RESULT.json').read_text())
states = [r for r in result['rows'] if r['kind'] == 'state']
def points(body):
    return [tuple(struct.unpack('>d', int(x).to_bytes(8, 'big'))[0] for x in p)
            for p in body['pointBits']]
def orient(a, b, c):
    return (F(b[0])-F(a[0]))*(F(c[1])-F(a[1]))-(F(b[1])-F(a[1]))*(F(c[0])-F(a[0]))
def crossings(a, b):
    pairs = []
    for i, p in enumerate(a):
        q = a[(i+1) % len(a)]
        for j, r in enumerate(b):
            s = b[(j+1) % len(b)]
            if (max(p[0], q[0]) < min(r[0], s[0]) or max(r[0], s[0]) < min(p[0], q[0])
                or max(p[1], q[1]) < min(r[1], s[1]) or max(r[1], s[1]) < min(p[1], q[1])):
                continue
            if orient(p,q,r)*orient(p,q,s) < 0 and orient(r,s,p)*orient(r,s,q) < 0:
                pairs.append([i,j])
    return pairs
records = []
for row in states:
    a,b = row['bodies']
    assert len(a['loops']) == len(b['loops']) == 1
    qa,qb = points(a),points(b)
    ga,gb = Polygon(qa),Polygon(qb)
    assert ga.is_valid and gb.is_valid
    records.append({'newFrame': row['newFrame'], 'tick': row['tick'],
        'centroidDistanceM': math.dist(a['centroid'], b['centroid']),
        'intersectionAreaM2Numerical': ga.intersection(gb).area,
        'actualMaterialPolygonsValid': True,
        'exactProperCrossings': crossings(qa,qb),
        'maximumSpeedMPerS': max(x['maxSpeed'] for x in row['bodies'])})
def decoded(path):
    cp = json.loads(path.read_text(), parse_float=Decimal)
    for body in cp['bodies']:
        for field in ['body','gas']:
            body[field] = json.loads(base64.b64decode(body[field]), parse_float=Decimal)
    return cp
entry = json.loads((H / 'HOST-ENTRY.json').read_text())
source = decoded(Path(entry['checkpoint']))
restored = decoded(resolve(Path(result['rawRoot']) / 'initial-restored.checkpoint'))
audits = [r for r in result['rows'] if r['kind'] == 'accepted-origin-audit']
assert all(r['inventoryExact'] and all(b['originHistorySharedBitsExact'] for b in r['bodies']) for r in audits)
assert source == restored
out = {'status': 'REJECTED_NOT_ADOPTED', 'nativeResult': next(r for r in result['rows'] if r['kind']=='result'),
       'wholeNestedCheckpointRestorationEqual': True, 'acceptedOriginInventoryAudits': len(audits),
       'exactProperCrossingsFromIEEEBits': True, 'areaMetric': 'Shapely numerical, not exact certificate',
       'sameWorldRollbackObserved': False, 'rollbackQualification': 'No getter after refusal; last accepted CP retained. Restart restoration equality is a separate observation.',
       'records': records}
(H / 'ANALYSIS.json').write_text(json.dumps(out, indent=2)+'\n')
print(json.dumps({'status': out['status'], 'restorationEqual': True,
    'acceptedAudits':len(audits), 'initialArea':records[0]['intersectionAreaM2Numerical'],
    'lastArea':records[-1]['intersectionAreaM2Numerical'], 'lastExactCrossings':len(records[-1]['exactProperCrossings']),
    'lastDistance':records[-1]['centroidDistanceM']}))
