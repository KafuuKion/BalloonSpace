#!/usr/bin/env python3
"""Verify/export the exact NC7 source closure from a Git commit, not dirty files.

Exports no .git, builds, caches, user data, inactive candidates or private inputs.
Output is a fresh source directory chosen by its owning native task.
"""
import argparse,hashlib,json,subprocess,os
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
MANIFEST='packaging/NC7Ordinary1xStable-source-pins.json'
DEFAULT_REF='d1d3436e25cac4d4d44ff9138fd551e96b9bccce'
DEFAULT_SOURCE='f72f25bf3fc9ed57b09187c399312e79b45346acf6ff2b1f0f19929234d09f2c'
def canon(v):return json.dumps(v,sort_keys=True,separators=(',',':'),ensure_ascii=True)
def pin(b):return {'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest()}
def blob(ref,path):
    return subprocess.run(['git','show',ref+':'+path],cwd=ROOT,capture_output=True,check=True).stdout
def freeze(ref,expected,destination=None):
    commit=subprocess.run(['git','rev-parse','--verify',ref+'^{commit}'],cwd=ROOT,capture_output=True,text=True,check=True).stdout.strip()
    manifest_bytes=blob(commit,MANIFEST);m=json.loads(manifest_bytes)
    assert m['source_identity_sha256']==expected
    assert hashlib.sha256(canon(m['source_pins']).encode()).hexdigest()==expected
    assert not m['activation_authority'] and not m['mechanical_acceptance']
    payload={}
    for rel,value in m['source_pins'].items():
        p=Path(rel);assert not p.is_absolute() and '..' not in p.parts
        assert rel=='Package.swift' or rel.startswith(('Sources/','Tests/','Resources/','packaging/'))
        data=blob(commit,rel);assert pin(data)==value,rel;payload[rel]=data
    core='Sources/BalloonCore/SelectedHoleRenderBuildIdentity.swift'
    app='Sources/BalloonSpace/NC7StableBuildIdentity.swift'
    for rel,value in [(core,m['generated_core_identity']),(app,m['generated_identity'])]:
        data=blob(commit,rel);assert pin(data)==value and expected.encode() in data;payload[rel]=data
    payload[MANIFEST]=manifest_bytes
    profiles={k:hashlib.sha256(canon(v).encode()).hexdigest() for k,v in m['profiles'].items()}
    result={'sourceCommit':commit,'sourceIdentity':expected,'nonGeneratedFiles':len(m['source_pins']),
        'projectFiles':len(payload),'profiles':profiles,'readFromGitOnly':True,
        'dirtyWorkingTreeUsed':False,'AppBuilt':False,'shippingAccepted':False,
        'requiredNonGitSourceInputs':[],'toolchainRequired':'Exact profile-pinned Apple Swift/compiler and macOS SDK; no binary/cache inherited'}
    if destination is not None:
        requested=destination.absolute()
        assert not any(p.is_symlink() for p in [requested,*requested.parents])
        dest=requested.resolve()
        assert dest.is_relative_to((ROOT/'data'/'exports').resolve()) and not dest.exists()
        free=os.statvfs(ROOT);assert free.f_bavail*free.f_frsize>=10*1024**3+sum(len(b) for b in payload.values())
        dest.mkdir(parents=True)
        for rel,data in payload.items():
            p=dest/rel;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(data)
        for rel,data in payload.items():assert (dest/rel).read_bytes()==data
        result['destination']=str(dest)
        # Keep the frozen project itself exactly 458 files, with no receipt/cache extras.
    return result
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--ref',default=DEFAULT_REF)
    p.add_argument('--expect-source',default=DEFAULT_SOURCE);p.add_argument('--destination',type=Path)
    a=p.parse_args();print(json.dumps(freeze(a.ref,a.expect_source,a.destination),indent=2))
