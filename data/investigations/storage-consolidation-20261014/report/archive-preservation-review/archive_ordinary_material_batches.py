#!/usr/bin/env python3
"""Cold-preserve the inactive ordinary-material build tree in <=225 MiB xz-9 parts."""
import collections,ctypes,hashlib,json,os,subprocess,sys
from pathlib import Path
BASE=Path('~/Documents/Dev/BalloonSpace')
ROOT=BASE/'data/investigations/storage-consolidation-20261014/root'
REPORT=BASE/'data/investigations/storage-consolidation-20261014/report/archive-preservation-review'
SRC=BASE/'data/archives/preservation-review-20261014/ordinary-material-native-20261011-01-cold-output'
SRC_REL=SRC.relative_to(BASE)
PROTECT=BASE/'data/archives/preservation-review-20261014/move-receipts/protect-ordinary-material-native-20261011-01-cold-output-17.json'
DUP_PROOF=REPORT/'ordinary-material-duplicate-archive.json'
DUP_MOVE=ROOT/'retire-reviewed-ordinary-material-capsule-duplicate.json'
MANIFEST_FILE=REPORT/'ordinary-material-current-manifest.json'
RECIPE_FILE=REPORT/'ordinary-material-recovery-recipe.json'
STAGE=ROOT/'restoration/ordinary-material-archive-input-20261014/symlink-payload'
LIMIT=225*1024**2
helper=ROOT/'archive_verified.py'
sys.path.insert(0,str(ROOT));import migrate
# Current-source liveness: no open descriptors, no known owned native processes from completed receipts.
l=subprocess.run(['lsof','+D',str(SRC)],capture_output=True,text=True);lines=[x for x in l.stdout.splitlines() if x.strip()]
assert len(lines)<=1 and not l.stderr.strip(),'source is open or lsof failed'
# One fresh full-content manifest is the recovery metadata root; never relies on the outdated pre-duplicate source count.
rows=migrate.manifest(SRC);logical=sum(r.get('bytes',0) for r in rows)
assert len(rows)==4846 and logical==605954850,(len(rows),logical)
# Hash the two unique ZIP payloads and search same-size archive copies under project data exports/archives.
zip_rows=[]
for r in rows:
    if r['type']=='file' and Path(r['path']).suffix.lower()=='.zip':
        zip_rows.append({'path':r['path'],'bytes':r['bytes'],'sha256':r['sha256']})
assert len(zip_rows)==2
sizes={r['bytes'] for r in zip_rows};same_size=[]
for tree in (BASE/'data/exports',BASE/'data/archives'):
    for dp,ds,fs in os.walk(tree):
        ds[:]=[d for d in ds if d!='__deprecated']
        for name in fs:
            f=Path(dp)/name
            try:
                if f.stat().st_size not in sizes or f in (SRC/r['path'] for r in zip_rows):continue
                h=hashlib.sha256()
                with f.open('rb') as q:
                    for b in iter(lambda:q.read(1024*1024),b''):h.update(b)
                same_size.append({'path':str(f.relative_to(BASE)),'bytes':f.stat().st_size,'sha256':h.hexdigest()})
            except (OSError,PermissionError):continue
for r in zip_rows:r['matching_retained_copies']=[x['path'] for x in same_size if x['bytes']==r['bytes'] and x['sha256']==r['sha256']]
# Save supported xattr inventory as name/length/SHA only; never place raw xattr values in reports.
lib=ctypes.CDLL(None,use_errno=True)
lib.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int];lib.listxattr.restype=ctypes.c_ssize_t
lib.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];lib.getxattr.restype=ctypes.c_ssize_t
def ck(n):
    if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
    return n
def getattrs(p):
    n=ck(lib.listxattr(os.fsencode(p),None,0,1));buf=ctypes.create_string_buffer(n);got=ck(lib.listxattr(os.fsencode(p),buf,n,1));out=[]
    for name in buf.raw[:got].split(b'\0'):
        if not name:continue
        size=ck(lib.getxattr(os.fsencode(p),name,None,0,0,1));vbuf=ctypes.create_string_buffer(size);v=ctypes.string_at(vbuf,ck(lib.getxattr(os.fsencode(p),name,vbuf,size,0,1)))
        out.append({'name':name.decode(),'bytes':len(v),'sha256':hashlib.sha256(v).hexdigest()})
    return sorted(out,key=lambda x:x['name'])
xattrs={};flags={}
for r in rows:
    f=SRC if r['path']=='.' else SRC/r['path'];xs=getattrs(f)
    if xs:xattrs[r['path']]=xs
    st=f.lstat()
    if st.st_flags:flags[r['path']]=st.st_flags
acl=subprocess.run(['/bin/ls','-leR',str(SRC)],capture_output=True,text=True,check=True)
acl_count=sum(1 for x in acl.stdout.splitlines() if x.lstrip().startswith(tuple(f'{i}:' for i in range(10))))
assert acl_count==0
MANIFEST_FILE.write_text(json.dumps({'schema':1,'source':str(SRC_REL),'entries':rows,'file_flags':flags,'extended_attributes':xattrs,'acl_markers':acl_count},indent=2,sort_keys=True)+'\n')
recipe={
 'schema':1,'task':'ordinary-material-native-20261011-01','status':'rebuildable test-only recovery recipe; raw warm cache is not a prerequisite',
 'source':'data/exports/ordinary-material-native-20261011-01/source','source_input_count':368,'source_manifest_sha256':'83d391f5c9fb2b4cf23a5943faf0b1bfab7aefbb376d2da8db844a19e00cc7f7',
 'profile':'data/exports/ordinary-material-native-20261011-01/FINAL-PASS-RESULT.json','toolchain':'data/exports/ordinary-material-native-20261011-01/LIVE-TOOLCHAIN.json','invocation':'data/exports/ordinary-material-native-20261011-01/RUN-INVOCATION.json','driver':'data/exports/ordinary-material-native-20261011-01/input/native-input/run_native.py',
 'recovery_steps':['Use the retained source and pinned toolchain/defines from the cited export evidence.','For a separately authorized future test-only retry, create a fresh task-specific SwiftPM cache under data/build-cache/swiftpm/tasks/<task-slug> and record it in the task-variants ledger.','Run only the exact selected test stage from the saved RUN-INVOCATION and review its receipts; do not restore the historical warm build/cache as the default.','Do not infer product acceptance or performance from the historical native archive.'],
 'current_lifecycle_basis':{'final_cache_consolidation':'data/exports/ordinary-material-native-20261011-01/FINAL-CACHE-CONSOLIDATION.json','selected_retries_finished':True,'owned_native_processes_remaining':[],'active_open_handles_at_archive_preflight':0,'parent_current_state':'parent coordinator confirms current Mac-render/profile SDK work is complete and cloud-independent'},
 'unique_result_archives':zip_rows,
 'duplicate_capsule_disposition':{'proof':str(DUP_PROOF.relative_to(BASE)),'move_receipt':str(DUP_MOVE.relative_to(BASE)),'exact_retained_readback':'data/exports/ordinary-material-native-20261011-01/successor-capsule-drive-readback.zip'}
}
RECIPE_FILE.write_text(json.dumps(recipe,indent=2,sort_keys=True)+'\n')
# Build maximal subdirectory source units; structural parents are restored from the fresh manifest.
by={r['path']:r for r in rows};children=collections.defaultdict(list)
for path in by:
    if path!='.':children[os.path.dirname(path) or '.'].append(path)
def size(path):
    r=by[path]
    if r['type']=='file':return r['bytes']
    if r['type']=='link':return 0
    return sum(size(c) for c in children[path])
units=[]
def descend(path):
    r=by[path]
    if r['type']=='link':units.append({'path':path,'bytes':0,'kind':'link'});return
    if r['type']!='dir':units.append({'path':path,'bytes':r.get('bytes',0),'kind':r['type']});return
    n=size(path)
    if n<=LIMIT:units.append({'path':path,'bytes':n,'kind':'dir'});return
    for c in children[path]:descend(c)
for p in children['.']:descend(p)
nonlinks=[u for u in units if u['kind']!='link']
covered=[]
for u in nonlinks:covered.extend(r['path'] for r in rows if r['path']==u['path'] or r['path'].startswith(u['path']+'/'))
expected={r['path'] for r in rows if r['path']!='.' and r['type']!='link'}
structural={p for p in expected if by[p]['type']=='dir' and any(u['path'].startswith(p+'/') for u in nonlinks)}
assert set(covered)|structural==expected
link_rows=[r for r in rows if r['type']=='link'];assert len(link_rows)==1
STAGE.mkdir(parents=True,exist_ok=False)
for r in link_rows:
    dst=STAGE/r['path'];dst.parent.mkdir(parents=True,exist_ok=True);os.symlink(r['target'],dst);os.lchmod(dst,r['mode']);os.utime(dst,ns=(r['mtime_ns'],r['mtime_ns']),follow_symlinks=False)
    if os.lstat(dst).st_uid!=r['uid'] or os.lstat(dst).st_gid!=r['gid']:os.lchown(dst,r['uid'],r['gid'])
bins=[]
for u in sorted(nonlinks,key=lambda x:x['bytes'],reverse=True):
    for b in bins:
        if b['logical_bytes']+u['bytes']<=LIMIT:b['units'].append(u);b['logical_bytes']+=u['bytes'];break
    else:bins.append({'logical_bytes':u['bytes'],'units':[u]})
assert len(bins)==3,[(b['logical_bytes'],len(b['units'])) for b in bins]
labels=[f'archive-reviewed-ordinary-material-cold-20261014-{i:02d}' for i in range(1,4)]
# Add full manifest, recovery recipe, original protection receipt, and duplicate proof/receipt to final part.
controls=[MANIFEST_FILE,RECIPE_FILE,PROTECT,DUP_PROOF,DUP_MOVE]
plan={'schema':1,'source':str(SRC_REL),'current_manifest':str(MANIFEST_FILE.relative_to(BASE)),'current_entries':len(rows),'source_logical_bytes':logical,'limit_bytes':LIMIT,'metadata_only_structural_directories':sorted(structural),'source_symlinks':link_rows,'xattrs':xattrs,'flags':flags,'acl_markers':acl_count,'unique_result_archives':zip_rows,'parts':[]}
for i,b in enumerate(bins):
 label=labels[i]; sources=[str(SRC/u['path']) for u in b['units']]
 if i==2:sources.extend(str(x) for x in controls);sources.append(str(STAGE))
 assert all(Path(x).exists() for x in sources)
 plan['parts'].append({'label':label,'logical_bytes':b['logical_bytes'],'source_units':[u['path'] for u in b['units']],'source_unit_count':len(b['units']),'staged_symlink_payload':i==2,'control_sources':[str(x.relative_to(BASE)) for x in controls] if i==2 else []})
pp=REPORT/'ordinary-material-archive-plan.json';pp.write_text(json.dumps(plan,indent=2,sort_keys=True)+'\n')
for i,b in enumerate(bins):
 label=labels[i];sources=[str(SRC/u['path']) for u in b['units']]
 if i==2:sources.extend(str(x) for x in controls);sources.append(str(STAGE))
 print(f'START {i+1}/3 {label} logical={b["logical_bytes"]} units={len(b["units"])}',flush=True)
 p=subprocess.run(['python3',str(helper),label,*sources,'--project-relative','--preserve-known-xattrs','--min-free-gib=5.5'],cwd=BASE,text=True,capture_output=True)
 if p.returncode:print('FAILED',label,p.stdout[-1000:],p.stderr[-2000:],flush=True);raise SystemExit(p.returncode)
 v=json.loads((BASE/'data/archives'/label/'verification.json').read_text())
 assert v['full_restore'] and v['xz_integrity'] and v['member_hash_verification']
 plan['parts'][i].update({'archive':v['archive'],'archive_sha256':v['sha256'],'archive_bytes':v['archive_bytes'],'member_count':v['member_count'],'restore_root':v['restore_root'],'extended_attribute_count':v['extended_attribute_count']})
 pp.write_text(json.dumps(plan,indent=2,sort_keys=True)+'\n')
 print(f'DONE {i+1}/3 {label} archive_bytes={v["archive_bytes"]} members={v["member_count"]} sha256={v["sha256"]}',flush=True)
print('ALL_ORDINARY_MATERIAL_ARCHIVES_VERIFIED',flush=True)
