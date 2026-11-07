"""Conserve only stopped rejected R35–R41 caches, with independent restoration."""
from pathlib import Path
import datetime, hashlib, json, os, shutil, stat, tarfile, tempfile
H = Path(__file__).resolve().parent
ROOT = next(p for p in H.parents if (p/'Package.swift').exists())
SCOPES = [
    ('accepted-transport-r35','native-recovery-transport-r35-20261106'),
    ('committed-transport-r36','native-committed-transport-r36-20261106'),
    ('coherent-transport-gate-r37','native-coherent-transport-r37-20261106'),
    ('material-transport-r38','native-material-transport-r38-20261106'),
    ('coupled-escape-r39','native-coupled-escape-r39-20261106'),
    ('single-owner-escape-r40','native-single-owner-escape-r40-20261106'),
    ('representable-escape-r41','native-representable-escape-r41-20261106')]
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def save(p, value): p.write_text(json.dumps(value, indent=2)+'\n')
assert not (H/'CONTINUATION-CACHE-CONSERVATION.json').exists()
proc = json.loads((H/'CONTINUATION-PROCESS-CLEANUP.json').read_text())
assert proc['allKnownGroupsEndedAtReceipt'] and proc['count'] == 38
assert all(p['groupAbsentAtReturn'] and not p['signals'] for p in proc['ownProcesses'])
# This final serial maintenance phase starts after the only current compiler/World ended.
current = json.loads((H/'admissible-escape-r42/CANDIDATE-RESULT.json').read_text())
assert current['run']['groupAbsent']
assert json.loads((H/'admissible-escape-r42/CANDIDATE-BUILD-RESULT.json').read_text())['status']=='ISOLATED_COHERENT_CORE_PASS'
assert shutil.disk_usage(ROOT).free > 14*2**30
free_before = shutil.disk_usage(ROOT).free
rows = []
roots = {}
for topic, cache in SCOPES:
    assert (H/topic/'DECISION.json').exists()
    result = json.loads((H/topic/'CANDIDATE-RESULT.json').read_text())
    assert not any(r.get('status')=='MATERIAL_OVERLAP_CLEARED_AND_EIGHT_STEPS_HELD' for r in result['rows'])
    base = ROOT/'data/build-cache/swiftpm/tasks'/cache
    roots[cache] = str(base)
    for p in sorted(base.rglob('*')):
        if p.is_dir(): continue
        st = p.stat()
        assert p.is_file() and not p.is_symlink() and stat.S_ISREG(st.st_mode)
        rows.append({'member': cache+'/'+str(p.relative_to(base)), 'cache':cache,
            'relative':str(p.relative_to(base)), 'bytes':st.st_size, 'mode':stat.S_IMODE(st.st_mode),
            'mtimeNS':st.st_mtime_ns, 'allocatedBytes':st.st_blocks*512, 'sha256':sha(p)})
assert len(rows) > 500
inventory = H/'raw/continuation-cache-inventory.json'
carrier = H/'raw/r35-r41-closed-cli-caches.tar.xz'
assert not inventory.exists() and not carrier.exists()
save(inventory, {'originalRoots':roots, 'members':rows})
with tarfile.open(carrier, 'x:xz', format=tarfile.PAX_FORMAT, preset=9) as archive:
    for row in rows:
        p = Path(roots[row['cache']])/row['relative']
        st = p.stat()
        assert st.st_size==row['bytes'] and st.st_mtime_ns==row['mtimeNS']
        archive.add(p, arcname=row['member'], recursive=False)
assert carrier.stat().st_size < sum(r['bytes'] for r in rows)*0.65
restore = Path(tempfile.mkdtemp(prefix='balloon-r35-r41-cache-restore-'))
wanted = {r['member']:r for r in rows}
with tarfile.open(carrier, 'r:xz') as archive:
    members = archive.getmembers()
    assert len(members)==len(rows) and {m.name for m in members}==set(wanted)
    for member in members:
        row = wanted[member.name]
        assert member.isfile() and not Path(member.name).is_absolute() and '..' not in Path(member.name).parts
        assert member.size==row['bytes'] and member.mode==row['mode']
        assert abs(member.mtime-row['mtimeNS']/1e9)<1e-6
        p = restore/member.name
        p.parent.mkdir(parents=True, exist_ok=True)
        with archive.extractfile(member) as src, p.open('xb') as dst: shutil.copyfileobj(src,dst)
        os.chmod(p,row['mode']);os.utime(p,ns=(row['mtimeNS'],row['mtimeNS']))
        st=p.stat()
        assert sha(p)==row['sha256'] and st.st_size==row['bytes']
        assert stat.S_IMODE(st.st_mode)==row['mode'] and st.st_mtime_ns==row['mtimeNS']
for cache, base in roots.items():
    base = Path(base)
    subset = [r for r in rows if r['cache']==cache]
    assert {str(p.relative_to(base)) for p in base.rglob('*') if p.is_file()}=={r['relative'] for r in subset}
    for row in subset:
        p = base/row['relative']; st=p.stat()
        assert st.st_size==row['bytes'] and st.st_mtime_ns==row['mtimeNS']
        p.unlink()
    for p in sorted((p for p in base.rglob('*') if p.is_dir()),key=lambda p:len(p.parts),reverse=True): p.rmdir()
    base.rmdir()
shutil.rmtree(restore)
receipt = {'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),
    'status':'EXACT_CARRIER_FULL_RESTORE_THEN_OWN_STOPPED_CACHE_RETIREMENT',
    'classification':'rejected stopped native/tool caches, no current consumer; exact bytes conserved, not assumed reproducible',
    'originalRoots':roots,'inventory':str(inventory.relative_to(ROOT)),
    'inventorySHA256':sha(inventory),'carrier':str(carrier.relative_to(ROOT)),
    'carrierSHA256':sha(carrier),'carrierBytes':carrier.stat().st_size,
    'carrierAllocatedBytes':carrier.stat().st_blocks*512,'memberCount':len(rows),
    'logicalBytesRetired':sum(r['bytes'] for r in rows),
    'allocatedBytesRetired':sum(r['allocatedBytes'] for r in rows),
    'freeBeforeBytes':free_before,'freeAfterBytes':shutil.disk_usage(ROOT).free,
    'fullIndependentMemberRestoreVerified':True,'modeMtimeNSRestoredExactly':True,
    'allOriginalRootsAbsent':all(not Path(p).exists() for p in roots.values()),
    'physicalAttribution':'Shared Mac: allocated reductions and observed free-space changes do not isolate actual physical reclamation.',
    'noPriorCarrierRecompressed':True,'noSourceRawAppOrOtherOwnerRetired':True,
    'protected':'R42 current native/cache; R31 native, R31/R33 signed Apps and rollback values; all source, CPs, parent ACTIVE dependencies',
    'restore':'restore_continuation_cache.py --cache <exact original task cache name> --target <absent original root>; verifies full inventory and selected member bytes/mode/nsmtime; no rebuild'}
save(H/'CONTINUATION-CACHE-CONSERVATION.json',receipt)
print(json.dumps({k:receipt[k] for k in ['status','memberCount','carrierBytes','logicalBytesRetired','allocatedBytesRetired','freeBeforeBytes','freeAfterBytes']}))
