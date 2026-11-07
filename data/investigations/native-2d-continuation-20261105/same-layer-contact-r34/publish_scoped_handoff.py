"""Commit only this investigation and new entrance sections; preserve dirty work."""
from pathlib import Path
import argparse,datetime,hashlib,json,os,subprocess
ROOT=Path(__file__).resolve().parents[4]
H=Path(__file__).resolve().parent
assert (ROOT/'Package.swift').exists()
GIT=['git','--no-optional-locks']
def git(*args,input=None):
    return subprocess.check_output([*GIT,*args],cwd=ROOT,input=input)
def sha(data):return hashlib.sha256(data).hexdigest()
def write(path,value):path.write_text(json.dumps(value,indent=2,ensure_ascii=False)+'\n')
def prepare():
    assert git('rev-parse','HEAD').decode().strip()=='47e0d4cc8db32ddbe6e64242a861f3bc0ae1cd68'
    assert not git('diff','--cached','--name-only').strip(), 'Existing staged work must not be absorbed'
    raw=H/'raw/git-publication';raw.mkdir(parents=True,exist_ok=True)
    docs={}
    for name,delimiter in [('PROJECT_STATUS.md','\n## '),('PROJECT_MAP.md','\n# '),
        ('data/README.md','\n## '),('docs/requirements/confirmed-current.md','\n## '),
        ('docs/requirements/constraints.md','\n## ')]:
        working=(ROOT/name).read_text();prefix=working.split(delimiter,1)[0].rstrip()+'\n\n'
        old=git('show','HEAD:'+name).decode()
        assert ('Mac' in prefix or '迁云' in prefix) and prefix not in old
        docs[name]=prefix+old
    life_name='data/indexes/data-lifecycle.json'
    head=json.loads(git('show','HEAD:'+life_name));working=json.loads((ROOT/life_name).read_text())
    actual=next(p for p in working['packages'] if p['path']=='data/investigations/native-2d-continuation-20261105')
    prior=next((p for p in head['packages'] if p['path']==actual['path']),None)
    if prior is None:
        prior={'path':actual['path'],'purpose':'Exact same-layer contact recovery counterexamples, source deltas and Mac-to-cloud handoff.',
            'owner':'root sole product owner; portable continuation moves to existing cloud',
            'lifecycle':'R35–R44 rejected, production source unchanged; Mac algorithm processes ended. Preserve source/native/unique checkpoints until commit and exact cloud receive gates; no full cleanup yet.',
            'source_identity':'ProductionR33App/R31Core; candidate pins and174dependency hashes in same-layer-contact-r34/MAC-TO-CLOUD-HANDOFF.json',
            'recovery':'same-layer-contact-r34/CONTINUATION-REVIEW.md',
            'references':['same-layer-contact-r34/MAC-TO-CLOUD-HANDOFF.json','same-layer-contact-r34/MAC-SAFE-STOP.json']}
        head['packages'].append(prior)
    for key in ['r35_r42_continuation','r43_r44_mac_cloud_handoff']:
        prior[key]=actual[key]
    docs[life_name]=json.dumps(head,indent=2,ensure_ascii=False)+'\n'
    ignore='data/investigations/native-2d-continuation-20261105/.gitignore'
    docs[ignore]='# This task only: exact source copies, raw forensic data and stopped build values stay ignored.\n'+''.join(
        line+'\n' for line in (ROOT/ignore).read_text().splitlines() if line.startswith('/same-layer-contact-r34/'))
    for name,value in docs.items():
        target=raw/(name.replace('/','__')+'.index-blob');target.write_text(value)
    scope=str(H.relative_to(ROOT))
    fresh=[p for p in git('ls-files','--others','--exclude-standard','-z','--',scope).decode().split('\0') if p]
    tracked=[p for p in git('ls-files','-z','--',scope).decode().split('\0') if p]
    files=sorted(set(fresh+tracked+['data/investigations/native-2d-continuation-20261105/archived-pending-r21/bounded.py']))
    assert files and all('/raw/' not in n and '/candidate/' not in n and '/preimage/' not in n for n in files)
    assert all((ROOT/n).stat().st_size<1024**2 for n in files)
    assert not any(n.startswith('Sources/') for n in files)
    before={}
    for name in git('ls-files','-z').decode().split('\0'):
        if not name:continue
        p=ROOT/name
        if p.is_file():
            s=p.stat();before[name]={'bytes':s.st_size,'mtimeNS':s.st_mtime_ns}
    (raw/'uncommitted-before.diff').write_bytes(git('diff','--binary','--no-ext-diff','--no-textconv','HEAD'))
    (raw/'index-before.bin').write_bytes((ROOT/'.git/index').read_bytes())
    write(raw/'working-metadata-before.json',before)
    plan={'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'baseHEAD':git('rev-parse','HEAD').decode().strip(),
        'initialIndexSHA256':sha((ROOT/'.git/index').read_bytes()),'initialStagedPaths':[],
        'taskFiles':files,'partialDocumentBlobs':{n:{'path':str(raw/(n.replace('/','__')+'.index-blob')),'sha256':sha(v.encode())} for n,v in docs.items()},
        'excluded':'all production Sources, other dirty document sections/lifecycle entries, raw payloads/binaries/cache values, other task topics except required bounded helper',
        'push':False,'workingFileWritesDuringPublication':False}
    write(raw/'PLAN.json',plan)
    return raw,plan
def execute(raw,plan):
    assert git('rev-parse','HEAD').decode().strip()==plan['baseHEAD']
    assert sha((ROOT/'.git/index').read_bytes())==plan['initialIndexSHA256']
    assert not git('diff','--cached','--name-only').strip()
    names=plan['taskFiles']
    git('add','--',*names)
    for name,row in plan['partialDocumentBlobs'].items():
        data=Path(row['path']).read_bytes();assert sha(data)==row['sha256']
        blob=git('hash-object','-w','--stdin',input=data).decode().strip()
        git('update-index','--add','--cacheinfo','100644,'+blob+','+name)
    actual=set(git('diff','--cached','--name-only','-z').decode().split('\0'))-{''}
    assert actual==set(names)|set(plan['partialDocumentBlobs'])
    git('diff','--cached','--check')
    # Preserve standard project hooks. No --no-verify, reset, checkout or push.
    out=git('commit','-m','保全同层恢复反证并交接云端算法工作')
    commit=git('rev-parse','HEAD').decode().strip()
    committed=set(git('diff-tree','--no-commit-id','--name-only','-r','-z',commit).decode().split('\0'))-{''}
    assert committed==actual
    before=json.loads((raw/'working-metadata-before.json').read_text())
    for name,row in before.items():
        st=(ROOT/name).stat();assert st.st_size==row['bytes'] and st.st_mtime_ns==row['mtimeNS'],name
    assert not git('diff','--cached','--name-only').strip()
    receipt={'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'status':'SCOPED_COMMIT_COMPLETE_OTHER_WORKING_BYTES_METADATA_PRESERVED',
        'commit':commit,'parent':plan['baseHEAD'],'committedPaths':len(actual),'taskFiles':len(names),
        'partialDocumentBlobs':list(plan['partialDocumentBlobs']),'allPreexistingTrackedWorkingMetadataUnchanged':True,
        'unrelatedProductionSourcesStaged':False,'push':False,'fullSpaceCleanupStarted':False,
        'commitOutput':out.decode(),'recovery':'raw/git-publication/index-before.bin + uncommitted-before.diff + PLAN; previousHEAD retained as direct parent'}
    write(H/'LOCAL-COMMIT-RECEIPT.json',receipt);print(json.dumps(receipt,ensure_ascii=False))
if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--execute',action='store_true');args=parser.parse_args()
    raw,plan=prepare()
    if args.execute:execute(raw,plan)
    else:print(json.dumps({'status':'CONCRETE_SCOPE_PREPARED_NO_GIT_MUTATION','taskFiles':len(plan['taskFiles']),'partialDocuments':list(plan['partialDocumentBlobs']),'plan':str(raw/'PLAN.json')}))
