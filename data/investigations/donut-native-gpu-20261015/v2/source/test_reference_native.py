#!/usr/bin/env python3
from pathlib import Path
from fractions import Fraction as Q
import json,random,ctypes,hashlib
import v2_contract_reference as v
D=Path(__file__).resolve().parent;rng=random.Random(419395)
lib=ctypes.CDLL(None);fma=lib.fmaf;fma.argtypes=[ctypes.c_float]*3;fma.restype=ctypes.c_float
rounds=0
for _ in range(10000):
    a=[v.from_word(rng.randrange(0x33000000,0x4b000000)|(rng.randrange(2)<<31)) for _ in range(3)]
    assert float(v.rn32(a[0]*a[1]+a[2]))==fma(*map(float,a));rounds+=1
j=json.loads((D.parent/'inputs/extracted/donut-native-v2-followup-packet-r1/BOUNDARY-CONTRACT-EVIDENCE.json').read_text());basis=0
for w in j['witnesses']:
    for b in w['basisRecovery']:
        q=tuple(map(v.from_word,b['qFloat32Words']));assert q==tuple(map(Q,b['qExact']));v.admit_q(*q);basis+=1
# Rounded Float addition would admit this pair; exact admission must refuse.
q=(Q(1,2),v.from_word('3f000001'));assert v.rn32(sum(q))==1 and sum(q)>1
try:v.admit_q(*q);raise AssertionError('outside-not-refused')
except ValueError as e:assert str(e)=='exact-simplex-outside'
for word in ['7f800000','ff800000','7fc00000']:
    try:v.from_word(word);raise AssertionError('nonfinite-not-refused')
    except ValueError as e:assert str(e)=='query-nonfinite'
constant=Q(-0.9975161552429199);constants=0;bounded=0;transform=0;max_error=Q(0);max_bound=Q(0)
for _ in range(10000):
    n=rng.randrange(65537);m=rng.randrange(65537-n);q=(Q(n,65536),Q(m,65536))
    z=v.anchored_field([constant]*3,q);assert z['target']==z['predicted']==constant and z['bound']==0;constants+=1
    F=[v.from_word(rng.randrange(0x3e000000,0x40800000)) for _ in range(3)];z=v.anchored_field(F,q);assert abs(z['predicted']-z['target'])<=z['bound'];bounded+=1;max_error=max(max_error,abs(z['predicted']-z['target']));max_bound=max(max_bound,z['bound'])
    L=rng.choice([8,9,17,37,40,51]);idx=rng.sample(range(L+1),3);corners=[(Q(i,L),Q(i*i,L*L)) for i in idx];row=[Q(rng.randrange(-10**8,10**8),rng.randrange(1,10**6)) for _ in range(3)];rr=v.transform_row(row,corners);p=v.canonical(corners,q);assert row[0]*p[0]+row[1]*p[1]+row[2]==rr[0]*q[0]+rr[1]*q[1]+rr[2];transform+=1
    ns,den=v.integer_row(rr);assert tuple(Q(n,den) for n in ns)==rr
r={'status':'REFERENCE_MODEL_PASS_NOT_GPU_VALIDATION','binary32FMAReferenceChecks':rounds,'recordedBasisQAdmissionChecks':basis,'recordedWitnesses':len(j['witnesses']),'roundedSumFalseAdmissionControl':'exactly refused','nonfiniteControls':3,'constantFieldExactReproductionCases':constants,'anchoredArithmeticBoundCases':bounded,'exactRowSubstitutionCases':transform,'maxSampledArithmeticError':float(max_error),'maxSampledDerivedBound':float(max_bound),'scope':'Tests proposal host reference and algebra only. Native implementation, GPU operation model, compensated chart-row value bound, and visual acceptance remain untested.','sourcePins':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in [D/'v2_contract_reference.py',D/'test_reference_native.py',D/'v2_anchored_affine_proposal.metalinc']}}
(D/'V2-REFERENCE-TESTS.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2))
