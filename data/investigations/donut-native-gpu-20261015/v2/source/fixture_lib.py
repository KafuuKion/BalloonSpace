#!/usr/bin/env python3
"""Opt-in immutable fixture transport. Never issues live owner authority."""
from pathlib import Path
from fractions import Fraction as Q
import argparse
import copy
import hashlib
import json
import math
import shutil
import struct
import time

ROOT = Path(__file__).resolve().parents[1]
PACKET = ROOT / 'inputs/extracted/donut-native-v2-followup-packet-r1'
PAYLOAD = PACKET / 'original-handoff'
VERSION = 'current-chart-fixture-metal/1'
SOURCE = 'f6edfb9ddf8c76a6910245776c3305987400364a7349777db287f45a163cb59d'
CONSTRUCTION = 'selected-hole-independent-chart/6-multipatch-count-capacity-CPU-grid8'
TRANSPORT = 'selected-hole-logical-draw-owner-transport/6-multipatch-count-capacity-chart-CPU'
FRAMES = [1, 489, 495, 508, 1560, 1561, 1569, 1920]
U32MAX = 0xffffffff


class Refusal(ValueError):
    pass


def require(condition, reason):
    if not condition:
        raise Refusal(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def dump(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


def rational(v):
    """Both diagnostic exporters encode little-endian magnitude limbs."""
    if 'numeratorWords' in v:
        n, d = v['numeratorWords'], v['denominatorWords']
    else:
        n = [int(x, 16) for x in v['numeratorWordsLE']]
        d = [int(x, 16) for x in v['denominatorWordsLE']]
    require(len(n) <= 128 and 0 < len(d) <= 128, 'rational-dimensions')
    require(v['sign'] in (-1, 0, 1), 'rational-sign')
    require(all(type(w) is int and 0 <= w <= U32MAX for w in n+d), 'rational-word')
    nn = sum(x << (32*i) for i, x in enumerate(n))
    dd = sum(x << (32*i) for i, x in enumerate(d))
    require(dd > 0 and ((nn == 0) == (v['sign'] == 0)), 'rational-zero')
    return Q(v['sign']*nn, dd)


def point(p):
    return rational(p['x']), rational(p['y'])


def decode(words, bits):
    fmt = '>f' if bits == 32 else '>d'
    out = [struct.unpack(fmt, int(x, 16).to_bytes(bits//8, 'big'))[0] for x in words]
    require(all(math.isfinite(x) for x in out), 'nonfinite-word')
    return out


def row(r):
    d = rational(r['denominator'])
    require(d > 0, 'row-denominator')
    return tuple(rational(r[k])/d for k in ['ax', 'ay', 'constant'])


def value(r, p):
    return r[0]*p[0] + r[1]*p[1] + r[2]


def det(a, b, c):
    return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])


def weights(p, triangle):
    a, b, c = triangle
    d = det(a, b, c)
    require(d > 0, 'source-winding')
    return det(p, b, c)/d, det(a, p, c)/d, det(a, b, p)/d


def weight_rows(triangle):
    basis = [weights(p, triangle) for p in [(Q(0), Q(0)), (Q(1), Q(0)), (Q(0), Q(1))]]
    return [tuple([basis[1][j]-basis[0][j], basis[2][j]-basis[0][j], basis[0][j]]) for j in range(3)]


def compose(r, uv):
    return tuple(r[0]*uv[0][j]+r[1]*uv[1][j]+(r[2] if j == 2 else 0) for j in range(3))


def integer_row(r):
    denominator = math.lcm(*(x.denominator for x in r))
    a = [int(x*denominator) for x in r]
    gcd = math.gcd(denominator, *a)
    return [x//gcd for x in a], denominator//gcd


def f32(x):
    return struct.unpack('<f', struct.pack('<f', float(x)))[0]


def next32(x, direction):
    word = struct.unpack('<I', struct.pack('<f', x))[0]
    if x == 0:
        word = 1 if direction > 0 else 0x80000001
    else:
        word += 1 if (x > 0) == (direction > 0) else -1
    return struct.unpack('<f', struct.pack('<I', word))[0]


def pack_rows(rows):
    exact, filters, values, json_rows = [], [], [], []
    maximum = 0
    for r in rows:
        a, d = integer_row(r)
        width = max(1, d.bit_length(), *(abs(x).bit_length() for x in a))
        require(width <= 128, 'unsupported-coefficient-width')
        maximum = max(maximum, width)
        limbs = [((abs(x) >> (32*i)) & U32MAX) for x in a+[d] for i in range(4)]
        signs = sum(int(x < 0) << i for i, x in enumerate(a))
        exact.append(struct.pack('<20I', *limbs, signs, 0, 0, 0))
        norm = [Q(x, 1 << width) for x in a+[d]]
        hi = [f32(x) for x in norm]
        lo = [f32(x-Q(h)) for x, h in zip(norm, hi)]
        lower = [next32(h, -1) if Q(h) > q else h for q, h in zip(norm, hi)]
        upper = [next32(h, 1) if Q(h) < q else h for q, h in zip(norm, hi)]
        require(hi[3] > 0 and all(Q(l) <= q <= Q(u) for q, l, u in zip(norm, lower, upper)), 'float-enclosure')
        filters.append(struct.pack('<8f', *lower, *upper))
        values.append(struct.pack('<8f', *hi, *lo))
        json_rows.append({'numerators': [str(x) for x in a], 'denominator': str(d)})
    return {'exactRows.bin': b''.join(exact), 'filters.bin': b''.join(filters), 'values.bin': b''.join(values)}, json_rows, maximum


def first_bin(x, cuts):
    require(cuts[0] <= x <= cuts[8], 'grid-out-of-domain')
    lo, hi = 0, 8
    while lo < hi:
        mid = lo+(hi-lo)//2
        if x <= cuts[mid+1]:
            hi = mid
        else:
            lo = mid+1
    require(lo < 8, 'grid-out-of-domain')
    return lo


def lookup(p, proof, fields):
    """Independent factorized port of ChartMaterialProof.lookup, no dense rows."""
    selected = None
    for s in proof['sources']:
        if all(value(row(r), p) >= 0 for r in s['canonicalBarycentric']):
            selected = s
            break
    require(selected is not None, 'material-coverage-source')
    uv = tuple(value(row(r), p) for r in selected['originalUV'])
    g = proof['grid']
    bx, by = first_bin(uv[0], list(map(rational, g['xCuts']))), first_bin(uv[1], list(map(rational, g['yCuts'])))
    candidates = g['bins'][8*by+bx]
    require(len(candidates) <= 32, 'grid-occupancy')
    for i in candidates:
        record = proof['atlasRecords'][i]
        w = weights(uv, list(map(point, record['points'])))
        if min(w) >= 0:
            ids = record['vertices']
            fs = [sum(w[j]*Q(fields[ids[j]][k]) for j in range(3)) for k in range(3)]
            return {'source': selected['ordinal'], 'atlas': record['atlasOrdinal'], 'parents': ids, 'uv': uv, 'weights': w, 'fields': fs, 'bin': 8*by+bx}
    raise Refusal('material-coverage-atlas')


def json_exact(v):
    if isinstance(v, Q):
        return str(v)
    if isinstance(v, dict):
        return {k: json_exact(x) for k, x in v.items()}
    if isinstance(v, (tuple, list)):
        return [json_exact(x) for x in v]
    return v


def verify_packet():
    require(sha((PACKET/'HANDOFF-MEMBERS.json').read_bytes()) == '9691f02ac80b21732cc8ebb936d2e7989466112e9e4077df73df9e7fe411e334', 'packet-index-pin')
    members = json.loads((PACKET/'HANDOFF-MEMBERS.json').read_text())
    pins = {}
    # Verify every supplied handoff payload before parsing fixtures or allocating tables.
    for name, pin in members.items():
        path = PACKET/name
        require(path.resolve().is_relative_to(PACKET.resolve()), 'packet-path')
        require(path.is_file() and path.stat().st_size == pin['bytes'], 'packet-size:'+name)
        require(sha(path.read_bytes()) == pin['sha256'], 'packet-hash:'+name)
        pins[name] = pin
    source_map = json.loads((PAYLOAD/'SOURCE-MAP.json').read_text())
    for pin in source_map.values():
        b = (PAYLOAD/pin['path']).read_bytes()
        require(len(b) == pin['bytes'] and sha(b) == pin['sha256'], 'source-pin')
    return pins


def validate(frame, census):
    directory = PAYLOAD/f'current-fixtures/frame-{frame:04d}'
    a = json.loads((directory/'accepted-frame.json').read_text())
    g = json.loads((directory/'typed-geometry-proof.json').read_text())
    f = json.loads((directory/'logical-source-fields.json').read_text())
    c = a['chart']
    require(a['step'] == frame and a['generation'] == census['generation'], 'frame-generation')
    require(a['sourceIdentity'] == a['binding']['sourceIdentity'] == SOURCE == census['sourceIdentity'], 'source-identity')
    require(g['constructionVersion'] == c['constructionVersion'] == CONSTRUCTION and c['schema'] == TRANSPORT, 'consumer-version')
    digest = sha((directory/'geometry-provenance.bin').read_bytes())
    require(digest == g['geometryDigest'] == c['geometryDigest'] == a['binding']['geometryDigest'] == census['geometryDigest'], 'geometry-digest')
    require(c['transportDigest'] == c['expectedTransportDigest'], 'transport-digest')
    require(a['binding']['incarnation'] == census['ownerIncarnation'] and a['binding']['revision'] == census['ownerRevision'] and a['binding']['committedRoot'] == census['committedRootValueOnly'], 'owner-value-binding')
    require(a['ownerUnchanged'] and a['ownerBefore'] == a['ownerAfter'], 'owner-readback')
    require(a['physicalCount'] == c['physicalCount'] == 243 and a['originalLogicalCount'] == c['logicalCount'] == 1418, 'index-domains')
    require(len(g['physicalDoubleWords']) == 486 and len(g['logicalUVDoubleWords']) == 2836, 'geometry-dimensions')
    require(g['drawToLogical'] == f['drawToLogical'] and g['logicalToDraw'] == f['logicalToDraw'], 'projection-binding')
    require(len(g['drawToLogical']) == c['drawCount'] == census['draw'] and len(g['logicalToDraw']) == 1418, 'projection-count')
    require(g['drawToLogical'][:243] == list(range(243)) and len(set(g['drawToLogical'])) == len(g['drawToLogical']), 'physical-draw-prefix')
    require(g['omitted'] == f['omitted'] == c['omitted'] == [i for i, v in enumerate(g['logicalToDraw']) if v < 0], 'omitted-binding')
    for d, l in enumerate(g['drawToLogical']):
        require(0 <= l < 1418 and g['logicalToDraw'][l] == d, 'projection-inverse')
    fields = []
    for name in ['Lambda', 'Shape', 'Distance']:
        logical = f['logical'+name+'FloatWords']
        require(len(logical) == 1418 and logical == f['native'+name+'FloatWords'], 'missing-or-altered-'+name)
        require([int(x, 16) for x in logical] == a['logical'+name+'Words'], 'accepted-field-'+name)
        vals = decode(logical, 32)
        require(all(x >= 0 for x in vals) if name == 'Lambda' else all((-1 if name == 'Shape' else 0) <= x <= 1 for x in vals), 'field-range-'+name)
        fields.append(vals)
    require(f['logicalDistanceFloatWords'] == g['sourceStaticDistanceFloatWords'], 'distance-source')
    fields = list(zip(*fields))
    require(len(g['triangles']) == len(g['drawOwners']) == len(g['drawSource']), 'draw-owner-count')
    require(len(g['patches']) == c['patchCount'] == census['patches'] <= 16, 'patch-count')
    proofs = []
    offsets = [0, 0, 0]
    for i, patch in enumerate(g['patches']):
        proof = json.loads((directory/f'typed-material-proof-{i}.json').read_text())
        require(proof['schema'] == 'factorized-independent-chart-original-material/1' and proof['canonicalVersion'] == 'normalized-parabola-exact/1', 'material-version')
        require(patch['ordinal'] == i and [patch['ringStart'], patch['worldStart'], patch['uvStart']] == offsets, 'patch-offset')
        require(patch['ring'] == proof['ring'] and patch['worldSource'] == proof['worldSource'] and patch['uvSource'] == proof['UVSource'] and patch['omitted'] == proof['omitted'] and patch['selectedFaces'] == proof['selectedFaces'], 'patch-association')
        require([proof['sourceResource'],proof['sourceReference'],proof['sourceSchema'],proof['sourceConversion']] == [g['sourceResource'],g['sourceReference'],g['sourceSchema'],g['sourceConversion']], 'patch-source')
        r = len(proof['ring'])
        require(3 <= r <= 96 and len(proof['sources']) == r-2 <= 94, 'patch-capacity')
        require(proof['grid']['schema'] == 1 and len(proof['grid']['bins']) == 64 and len(proof['grid']['xCuts']) == len(proof['grid']['yCuts']) == 9, 'grid-layout')
        require(len(proof['atlasRecords']) == len(proof['selectedAtlas']) <= 2593, 'atlas-count')
        uv = list(zip(*[iter(decode(g['logicalUVDoubleWords'], 64))]*2))
        for j, rec in enumerate(proof['atlasRecords']):
            require(rec['atlasOrdinal'] == proof['selectedAtlas'][j] and rec['vertices'] == g['originalAtlasTriangles'][rec['atlasOrdinal']], 'atlas-parent')
            require(list(map(point, rec['points'])) == [tuple(map(Q, uv[v])) for v in rec['vertices']], 'atlas-uv')
            require(det(*map(point, rec['points'])) == rational(rec['twiceArea']) > 0, 'atlas-area')
        require(proof['selectedAtlas'] == sorted(set(proof['selectedAtlas'])), 'atlas-order')
        for bin_ in proof['grid']['bins']:
            require(bin_ == sorted(set(bin_)) and len(bin_) <= 32 and all(0 <= x < len(proof['atlasRecords']) for x in bin_), 'grid-membership')
        for j, cp in enumerate(proof['canonical']):
            require(cp['vertex'] == proof['ring'][j] and point(cp) == (Q(j,r-1), Q(j*j,(r-1)**2)), 'canonical-basis')
        for j, s in enumerate(proof['sources']):
            require(s['ordinal'] == j and s['vertices'] == proof['UVSource'][j], 'source-ordinal')
            canonical = {v: point(p) for v, p in zip(proof['ring'], proof['canonical'])}
            for k, v in enumerate(s['vertices']):
                p = canonical[v]
                require([value(row(z),p) for z in s['canonicalBarycentric']] == [Q(int(k == l)) for l in range(3)], 'canonical-row-identity')
                require([value(row(z),p) for z in s['originalUV']] == list(map(Q,uv[v])), 'uv-row-identity')
        require({x['vertex'] for x in proof['omittedSupport']} == set(proof['omitted']) and all(rational(x['positiveArea']) > 0 for x in proof['omittedSupport']), 'omitted-support')
        offsets = [offsets[0]+r, offsets[1]+len(proof['worldSource']), offsets[2]+len(proof['UVSource'])]
        proofs.append(proof)
    require(g['ring'] == sum([p['ring'] for p in g['patches']], []) and g['worldSource'] == sum([p['worldSource'] for p in g['patches']], []) and g['uvSource'] == sum([p['uvSource'] for p in g['patches']], []), 'patch-concatenation')
    for tri, owner, src in zip(g['triangles'], g['drawOwners'], g['drawSource']):
        require(len(tri) == 3 and all(0 <= x < len(g['drawToLogical']) for x in tri), 'draw-index')
        logical = [g['drawToLogical'][x] for x in tri]
        if 'atlas' in owner:
            require(owner['atlas'] == src and logical == g['originalAtlasTriangles'][src], 'ordinary-owner')
        else:
            p, w = owner['patch'], owner['worldFace']
            require(0 <= p < len(proofs) and 0 <= w < len(proofs[p]['worldSource']), 'patch-owner-domain')
            require(logical == proofs[p]['worldSource'][w] and src == len(g['originalAtlasTriangles'])+g['patches'][p]['worldStart']+w, 'patch-owner-binding')
    return a, g, f, proofs, fields


def prepare_frame(frame, census, out):
    a, g, f, proofs, fields = validate(frame, census)
    rows, headers, patches, pairs, parents, bins, indices = [], [], [], [], [], [], []
    identity_checks = 0
    for pi, proof in enumerate(proofs):
        patches.append([len(headers), len(proof['sources']), len(bins), len(proof['atlasRecords'])])
        for bin_ in proof['grid']['bins']:
            bins.append([len(indices),len(bin_)])
            indices.extend(bin_)
        atlas_rows = [weight_rows(list(map(point,r['points']))) for r in proof['atlasRecords']]
        for source in proof['sources']:
            sid = len(headers)
            cb = len(rows); rows.extend(map(row,source['canonicalBarycentric']))
            ub = len(rows); uv = list(map(row,source['originalUV'])); rows.extend(uv)
            cutb = len(rows)
            for axis in range(2):
                for cut in proof['grid']['xCuts' if axis == 0 else 'yCuts']:
                    rr = list(uv[axis]); rr[2] -= rational(cut); rows.append(tuple(rr))
            pairb = len(pairs)
            for rec, rr in zip(proof['atlasRecords'], atlas_rows):
                rb = len(rows); composed = [compose(z,uv) for z in rr]; rows.extend(composed)
                pairid = len(parents); parents.append(rec['vertices']+[0]);pairs.append([sid,rec['atlasOrdinal'],pairid,rb])
                for p in [(Q(0),Q(0)),(Q(1),Q(0)),(Q(0),Q(1))]:
                    require([value(z,p) for z in composed] == list(weights(tuple(value(z,p) for z in uv),list(map(point,rec['points'])))), 'composed-row-identity')
                    identity_checks += 3
            headers.append([cb,ub,cutb,pairb])
    blobs, json_rows, max_width = pack_rows(rows)
    require(sum(map(len,blobs.values())) <= 8*1024*1024, 'coefficient-byte-envelope')
    def packed(name, fmt, records):
        blobs[name] = b''.join(struct.pack(fmt,*r) for r in records)
    packed('headers.bin','<4I',headers);packed('patches.bin','<4I',patches)
    packed('pairs.bin','<4I',pairs);packed('parents.bin','<4I',parents)
    packed('bins.bin','<2I',bins);packed('binIndices.bin','<I',[[v] for v in indices])
    packed('fields.bin','<4f',[list(v)+[0] for v in fields])
    uv = list(zip(*[iter(decode(g['logicalUVDoubleWords'],64))]*2))
    local = list(zip(*[iter(decode(g['drawLocalFloatWords'],32))]*2))
    vertices, faces = [], []
    for fi,(tri,owner,src) in enumerate(zip(g['triangles'],g['drawOwners'],g['drawSource'])):
        ids = [g['drawToLogical'][v] for v in tri]
        patch = owner.get('patch',U32MAX)
        canonical = list(map(point,proofs[patch]['worldCanonical'][owner['worldFace']])) if patch != U32MAX else [(0,0)]*3
        faces.append({'drawIndices':tri,'logical':ids,'owner':owner,'source':src})
        for j,v in enumerate(tri):
            vertices.append([*local[v],*map(float,canonical[j]),*uv[ids[j]],patch,fi,*ids,owner.get('atlas',U32MAX)])
    packed('vertices.bin','<6f6I',vertices)
    packed('triangles.bin','<4I',[list(t)+[s] for t,s in zip(g['triangles'],g['drawSource'])])
    packed('drawToLogical.bin','<I',[[v] for v in g['drawToLogical']])
    packed('logicalToDraw.bin','<i',[[v] for v in g['logicalToDraw']])
    packed('physical.bin','<2d',list(zip(*[iter(decode(g['physicalDoubleWords'],64))]*2)))
    packed('logicalUV.bin','<2d',uv)
    probes, oracle, refusals, impulse = [], [], [], []
    for pi,proof in enumerate(proofs):
        points = []
        for k,t in enumerate(proof['worldCanonical']):
            pts = list(map(point,t))
            points.append((tuple(sum(p[j] for p in pts)/3 for j in range(2)), 'world-centroid'))
            for p in pts:points.append((p,'node'))
            for j in range(3):points.append((tuple((pts[j][k]+pts[(j+1)%3][k])/2 for k in range(2)),'seam-midpoint'))
        seen = set()
        for p,kind in points:
            # Binary32 transport point is oracle input, separately from exact ideal chart node.
            fp = tuple(f32(x) for x in p)
            if fp in seen:continue
            seen.add(fp)
            try:
                result = lookup(tuple(map(Q,fp)),proof,fields)
            except Refusal as e:
                refusals.append({'patch':pi,'point':fp,'kind':kind,'expected':str(e),'ideal':list(map(str,p))})
                continue
            probes.append([*fp,pi,0]);oracle.append(json_exact({'patch':pi,'point':fp,'kind':kind,**result}))
        # Captured exact centroid checks are independent of the rounded binary probes.
        for sample in f['samples']:
            if sample.get('patchOrdinal') != pi:continue
            owner = g['drawOwners'][sample['drawTriangle']]
            cp = list(map(point,proof['worldCanonical'][owner['worldFace']]))
            result = lookup(tuple(sum(x[k] for x in cp)/3 for k in range(2)),proof,fields)
            require(result['source'] == sample['sourceOrdinal'] and result['atlas'] == sample['atlasOrdinal'] and result['parents'] == sample['logicalVertices'], 'captured-sample-owner')
            require(result['uv'] == point(sample['uv']) and result['weights'] == tuple(map(rational,sample['weights'])) and result['fields'] == [rational(sample[k]) for k in ['lambda','shape','distance']], 'captured-sample-exact')
        for support in proof['omittedSupport']:
            v = support['vertex']; t = g['originalAtlasTriangles'][support['atlasFace']]
            uvpoint = tuple(sum(Q(uv[x][k]) for x in t)/3 for k in range(2))
            cp = {v:point(p) for v,p in zip(proof['ring'],proof['canonical'])}
            canonical = None
            for source in proof['sources']:
                w = weights(uvpoint,[tuple(map(Q,uv[x])) for x in source['vertices']])
                if min(w) >= 0:
                    canonical = tuple(sum(w[j]*cp[source['vertices'][j]][k] for j in range(3)) for k in range(2))
                    break
            require(canonical is not None,'impulse-source-coverage')
            # A real synthetic per-logical field remains independent of captured fields.
            synthetic = [(int(j == v),0,0) for j in range(1418)]
            result = lookup(canonical,proof,synthetic)
            require(result['atlas'] == support['atlasFace'] and result['fields'][0] == Q(1,3),'omitted-impulse-evaluation')
            impulse.append(json_exact({'patch':pi,'logicalVertex':v,'drawIndex':g['logicalToDraw'][v], 'atlasOrdinal':support['atlasFace'],'localCorner':support['localCorner'],'canonical':canonical,'uv':uvpoint,'evaluatedImpulse':result['fields'][0],'positiveArea':rational(support['positiveArea'])}))
        for p in [(-1.,-1.),(1.25,1.25),(0.5,-0.25)]:
            try:lookup(tuple(map(Q,p)),proof,fields)
            except Refusal as e:refusals.append({'patch':pi,'point':p,'kind':'outside','expected':str(e)})
            else:raise Refusal('outside-control-accepted')
    packed('probes.bin','<2f2I',probes)
    origin = decode(g['originDoubleWords'],64)
    oldviews = json.loads((PAYLOAD/'old-gpu-base/donut-metal-offscreen-20261014/prepared/views.json').read_text())
    views = []
    for old in oldviews:
        center, extent, shift = old['centerLocal'],old['extent'],old['worldTranslation']
        effective = [origin[j]+shift[j] for j in range(2)]
        camera = [effective[j]+center[j] for j in range(2)]
        relative = [effective[j]-camera[j] for j in range(2)]
        scale = [f32(2/x) for x in extent]
        offset = [f32(relative[j]*scale[j]) for j in range(2)]
        views.append({**old,'size':[512,512],'originDouble':origin,'effectiveOriginDouble':effective,'cameraOriginDouble':camera,'relativeTranslationDouble':relative,'scaleFloat':scale,'offsetClipFloat':offset,'uniformFloatWords':[hex(struct.unpack('<I',struct.pack('<f',x))[0]) for x in scale+offset],'coordinateConvention':'clip=localFloat*scaleFloat+offsetClipFloat; Double origin and camera cancellation before Float'})
    out.mkdir(exist_ok=False)
    for name,b in blobs.items():(out/name).write_bytes(b)
    dump(out/'rows.json',json_rows);dump(out/'faces.json',faces);dump(out/'views.json',views)
    dump(out/'probe-oracle.json',oracle);dump(out/'expected-refusals.json',refusals);dump(out/'omitted-impulse-controls.json',impulse)
    pins = {n:{'bytes':p.stat().st_size,'sha256':sha(p.read_bytes())} for n in sorted(x.name for x in out.iterdir()) for p in [out/n]}
    manifest = {'schema':VERSION,'sourceIdentity':SOURCE,'frame':frame,'generation':a['generation'],'geometryDigest':g['geometryDigest'],'transportDigest':a['chart']['transportDigest'],'bindingValuesOnly':a['binding'],'liveOwnerAuthority':False,'defaultEnabled':False,'coordinateFrame':a['chart']['coordinateFrame'],'originDouble':origin,'physicalCount':243,'logicalCount':1418,'drawCount':len(g['drawToLogical']),'triangleCount':len(g['triangles']),'vertexCount':len(vertices),'vertexStride':48,'fieldStride':16,'rowCount':len(rows),'sourceCount':len(headers),'patchCount':len(patches),'pairCount':len(pairs),'binCount':len(bins),'binIndexCount':len(indices),'parentCount':len(parents),'probeCount':len(probes),'expectedRefusalCount':len(refusals),'omitted':g['omitted'],'maximumCoefficientBits':max_width,'signMagnitudeBits':128,'accumulatorLimbs':9,'queryDomain':'finite binary32 canonical abs(component)<128','coefficientEnvelopeBytes':8*1024*1024,'coefficientBytes':sum(len(blobs[k]) for k in ['exactRows.bin','filters.bin','values.bin']),'composedIdentityScalarChecks':identity_checks,'densePreparationPairs':len(pairs),'maxSourcesPerPatch':max([len(p['sources']) for p in proofs],default=0),'maximumGridOccupancy':max([p['grid']['maximumOccupancy'] for p in proofs],default=0),'preparationScope':'Python immutable fixture transport and exact oracle; no native mapper ledger or GPU execution claim','files':pins}
    dump(out/'manifest.json',manifest)
    return manifest


def controls(census):
    frame=508
    a,g,f,proofs,fields=validate(frame,census[frame])
    outcomes=[]
    # Test the same pure value validators by loading mutated JSON through an isolated reader.
    original_read = Path.read_text
    directory = PAYLOAD/'current-fixtures/frame-0508'
    cases = [('altered-lambda','logical-source-fields.json',lambda x:x['logicalLambdaFloatWords'].__setitem__(0,'0')),
             ('missing-fields','logical-source-fields.json',lambda x:x.pop('logicalShapeFloatWords')),
             ('stale-frame','accepted-frame.json',lambda x:x.__setitem__('step',507)),
             ('stale-generation','accepted-frame.json',lambda x:x.__setitem__('generation',512)),
             ('foreign-source','accepted-frame.json',lambda x:x.__setitem__('sourceIdentity','0'*64)),
             ('mixed-geometry','typed-geometry-proof.json',lambda x:x.__setitem__('geometryDigest','0'*64)),
             ('mixed-patch','typed-material-proof-1.json',lambda x:x.__setitem__('ring',proofs[0]['ring'])),
             ('stale-owner-revision','accepted-frame.json',lambda x:x['binding'].__setitem__('revision','1181949'))]
    for label,name,mutate in cases:
        target=directory/name; altered=json.loads(original_read(target));mutate(altered)
        def read_override(path,*args,**kwargs):
            return json.dumps(altered) if path == target else original_read(path,*args,**kwargs)
        try:
            Path.read_text=read_override
            validate(frame,census[frame])
        except (Refusal,KeyError) as e:
            outcomes.append({'control':label,'rejected':True,'reason':str(e),'scope':'immutable value-level rejection; not live owner authentication'})
        else:raise Refusal('negative-control-accepted:'+label)
        finally:Path.read_text=original_read
    return outcomes


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version',choices=[VERSION],help='Required explicit opt-in; default performs no preparation')
    parser.add_argument('--output',type=Path,default=ROOT/'prepared/current-v1')
    args=parser.parse_args()
    if args.version is None:
        print(json.dumps({'enabled':False,'requiredVersion':VERSION}));return
    out=args.output.resolve()
    require(out.is_relative_to((ROOT/'prepared').resolve()) and not out.exists(),'output-boundary-or-exists')
    require(shutil.disk_usage(ROOT).free >= 10*1024**3+64*1024**2,'free-space-floor')
    started=time.monotonic();pins=verify_packet()
    census={v['frame']:v for v in json.loads((PAYLOAD/'CURRENT-FIXTURE-CENSUS.json').read_text())}
    require(sorted(census)==FRAMES,'fixture-census')
    # Validate all eight frames and controls before the first table allocation/write.
    for frame in FRAMES:validate(frame,census[frame])
    negative=controls(census)
    out.mkdir(parents=True)
    manifests=[prepare_frame(frame,census[frame],out/f'frame-{frame:04d}') for frame in FRAMES]
    dump(out/'negative-controls.json',negative)
    dump(out/'receipt.json',{'schema':VERSION,'enabledExplicitly':True,'defaultEnabled':False,'sourceIdentity':SOURCE,'packetMembersSHA256':sha((PACKET/'HANDOFF-MEMBERS.json').read_bytes()),'verifiedPacketMembers':len(pins),'sourcePinsVerified':109,'frames':[{'frame':m['frame'],'rows':m['rowCount'],'pairs':m['pairCount'],'probes':m['probeCount'],'coefficientBits':m['maximumCoefficientBits'],'manifestSHA256':sha((out/f"frame-{m['frame']:04d}/manifest.json").read_bytes())} for m in manifests],'negativeControls':len(negative),'elapsedSeconds':time.monotonic()-started,'GPUExecuted':False,'productionActivated':False,'liveOwnerAuthority':False,'scriptSHA256':sha(Path(__file__).read_bytes())})
    print(json.dumps({'status':'PREPARED_CURRENT_FIXTURE_VALUES','output':str(out),'frames':len(manifests),'seconds':time.monotonic()-started}))


if __name__ == '__main__':
    main()
