#!/usr/bin/env python3
"""Refresh the explicit NC7 source closure after reviewed, additive source edits.

Uses the existing source manifest and explicit --add leaves; never scans exports,
builds, user data or unknown files. Does not grant activation or acceptance.
"""
import argparse,hashlib,json,re
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
MANIFEST='packaging/NC7Ordinary1xStable-source-pins.json'
CORE='Sources/BalloonCore/SelectedHoleRenderBuildIdentity.swift'
APP='Sources/BalloonSpace/NC7StableBuildIdentity.swift'
GENERATED={MANIFEST,CORE,APP}
def canon(v):return json.dumps(v,sort_keys=True,separators=(',',':'),ensure_ascii=True)
def pin(p):
    b=p.read_bytes();return {'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest()}
def refresh(add=(),check=False):
    path=ROOT/MANIFEST;m=json.loads(path.read_text())
    assert not m['activation_authority'] and not m['mechanical_acceptance']
    stored_profiles=json.loads(json.dumps(m['profiles']))
    for rel in ['packaging/NC7GasProduct-profile.json','packaging/NC7GasProduct-tests-profile.json']:
        if rel not in m['source_pins']:continue
        profile=json.loads((ROOT/rel).read_text())
        assert profile['profileId'] in m['profiles']
        assert not profile['AppLaunchAllowed'] and not profile['mechanicalAcceptance']
        m['profiles'][profile['profileId']]=profile
    keys=set(m['source_pins'])
    for rel in add:
        p=Path(rel)
        assert not p.is_absolute() and '..' not in p.parts
        assert rel.startswith(('Sources/','Tests/')) and rel not in GENERATED
        keys.add(rel)
    for rel in keys:
        p=ROOT/rel;assert p.is_file() and not p.is_symlink(),rel
    pins={rel:pin(ROOT/rel) for rel in sorted(keys)}
    sid=hashlib.sha256(canon(pins).encode()).hexdigest()
    core=(ROOT/CORE).read_text();app=(ROOT/APP).read_text()
    core,n=re.subn(r'(public static let sourceIdentity = ")[0-9a-f]{64}("\n)',lambda v:v[1]+sid+v[2],core)
    assert n==1
    app,n=re.subn(r'(    static let sourceIdentity = ")[0-9a-f]{64}("\n)',lambda v:v[1]+sid+v[2],app)
    assert n==1
    lines=app.splitlines(keepends=True)
    indexes=[i for i,l in enumerate(lines) if l.startswith('    static let sourcePinsJSON = ')]
    assert len(indexes)==1
    lines[indexes[0]]='    static let sourcePinsJSON = '+json.dumps(canon(pins))+'\n'
    # Keep actual selected toolchain/profile JSON consistent with its source leaf.
    for i,line in enumerate(lines):
        if not line.startswith('    static let toolchainPinsJSON = '):continue
        payload=json.loads(json.loads(line.split(' = ',1)[1].strip()))
        name=payload.get('profileId')
        if name in m['profiles']:
            lines[i]='    static let toolchainPinsJSON = '+json.dumps(canon(m['profiles'][name]))+'\n'
    app=''.join(lines)
    if check:
        assert m['source_pins']==pins and m['source_identity_sha256']==sid
        assert stored_profiles==m['profiles']
        assert (ROOT/CORE).read_text()==core and (ROOT/APP).read_text()==app
        assert m['generated_core_identity']==pin(ROOT/CORE) and m['generated_identity']==pin(ROOT/APP)
    else:
        (ROOT/CORE).write_text(core);(ROOT/APP).write_text(app)
        m.update(source_pins=pins,source_identity_sha256=sid,
            generated_core_identity=pin(ROOT/CORE),generated_identity=pin(ROOT/APP))
        path.write_text(json.dumps(m,indent=2,sort_keys=True)+'\n')
    return {'sourceIdentity':sid,'sourcePins':len(pins),'checkedOnly':check,
            'activationAuthority':False,'mechanicalAcceptance':False}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--add',action='append',default=[])
    p.add_argument('--check',action='store_true');a=p.parse_args()
    print(json.dumps(refresh(a.add,a.check)))
