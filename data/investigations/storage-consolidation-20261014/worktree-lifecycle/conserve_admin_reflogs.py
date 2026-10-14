#!/usr/bin/env python3
"""Add exact old reflog commits as a small base-dependent, verified recovery bundle."""
import datetime,hashlib,json,os,re,subprocess
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC=ROOT/'data/archives/worktree-conservation-20261014';BARE=ARC/'recovery-git.git'
ENV=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1')
for k in ['GIT_DIR','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_INDEX_FILE','GIT_WORK_TREE']:ENV.pop(k,None)
BASE=['/usr/bin/git','--no-optional-locks','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false','-c','pack.threads=1','-c','pack.windowMemory=64m','-c','core.deltaBaseCacheLimit=64m']
def git(args,bare=False,stdin=None):return subprocess.run(BASE+(['--git-dir='+str(BARE)] if bare else ['-C',str(ROOT)])+args,input=stdin,capture_output=True,env=ENV,check=True).stdout
def main():
    coverage=json.loads((OUT/'admin-object-reference-coverage.json').read_text());extra=[x['oid'] for x in coverage['missing_from_bundle']]
    original=git(['for-each-ref','--format=%(refname) %(objectname)']).decode()
    base=json.loads((OUT/'bundle-generation.json').read_text())['bundle_ref_map'];excluded=sorted(set(base.values()))
    refs={f'refs/conservation/worktree-lifecycle-20261014/admin-reflog-{oid}':oid for oid in extra}
    objects=git(['rev-list','--objects',*extra,'--not',*excluded]).decode().splitlines()
    protected=[]
    diagnostic='data/svg-import-preview-2026-10-01/neck-cut-geometry-commit-review-v1/secret-pattern-readback.json'
    pattern=re.compile(r'(?i)(^|/)(\.env(?:\.[^/]*)?|\.aws|\.ssh|id_rsa|id_ed25519|.*(?:private.?key|credential|secret|signing).*)($|/)|\.(?:p12|pfx|pem|key)$')
    for line in objects:
        path=line.partition(' ')[2]
        if path and pattern.search(path) and path!=diagnostic:protected.append(path)
    if protected:raise RuntimeError('Additional history protected names require exact clearance: '+str(protected))
    before=dict(line.split() for line in original.splitlines())
    if set(refs)&set(before):raise RuntimeError('Conservation refs already exist; do not overwrite.')
    transaction='start\n'+''.join(f'create {r} {o}\n' for r,o in refs.items())+'prepare\ncommit\n'
    git(['update-ref','--stdin'],stdin=transaction.encode())
    bundle=ARC/'shared-worktree-admin-reflog-extra.bundle'
    if bundle.exists():raise RuntimeError('Frozen supplemental bundle exists.')
    git(['bundle','create',str(bundle),*refs,'--not',*excluded])
    if bundle.stat().st_size>64*1024**2:raise RuntimeError('Supplement exceeds64MiB cap; originals retained.')
    verified=git(['bundle','verify',str(bundle)],bare=True)
    git(['fetch','--no-tags',str(bundle),'+refs/conservation/worktree-lifecycle-20261014/admin-reflog-*:refs/conservation/worktree-lifecycle-20261014/admin-reflog-*'],bare=True)
    actual=git(['cat-file','--batch-check=%(objectname) %(objecttype)'],bare=True,stdin=('\n'.join(extra)+'\n').encode()).decode()
    if actual!=''.join(x+' commit\n' for x in extra):raise RuntimeError('Reflog commits not restored.')
    after=dict(line.split() for line in git(['for-each-ref','--format=%(refname) %(objectname)']).decode().splitlines())
    if after!=before|refs:raise RuntimeError('Original refs changed.')
    result={'schema':1,'completed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'pass':True,'extra_old_reflog_commits':extra,
        'traceable_new_refs':refs,'bundle':str(bundle.relative_to(ROOT)),'bytes':bundle.stat().st_size,'sha256':hashlib.sha256(bundle.read_bytes()).hexdigest(),
        'prerequisite_base_bundle_sha256':base and json.loads((OUT/'bundle-generation.json').read_text())['bundle_sha256'],
        'new_object_ids_and_paths':objects,'protected_names_unresolved':protected,'native_verify_and_isolated_fetch_pass':True,'original_source_refs_preserved':True}
    (OUT/'admin-reflog-extra-proof.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps({k:v for k,v in result.items() if k!='new_object_ids_and_paths'}))
if __name__=='__main__':main()
