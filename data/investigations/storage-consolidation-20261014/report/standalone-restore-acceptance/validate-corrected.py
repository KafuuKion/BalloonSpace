#!/usr/bin/env python3
"""Run the 107 repaired packets' real standalone recipe, one isolated image at a time.

Corrected recipe validator; read-only for carriers/immutable manifests/recipes. Never execute restored payloads.
Durable receipts precede removal of PASS images beneath the exact task-owned /tmp.
"""
import argparse, base64, collections, ctypes, hashlib, json, os, re, shutil
import stat, subprocess, tarfile, time, traceback
from pathlib import Path, PurePosixPath

BASE = Path('~/Documents/Dev/BalloonSpace')
REPORT = BASE / 'data/investigations/storage-consolidation-20261014/report/standalone-restore-acceptance'
TMP = Path('/tmp/BalloonSpace-standalone-restores-20261014')
LEDGER = REPORT.parent / 'archive-restore-syntax-review/repair-record.json'
EXTRA = '__CONSOLIDATION_XATTRS__.json'
libc = ctypes.CDLL(None, use_errno=True)
libc.getxattr.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_uint32, ctypes.c_int]
libc.getxattr.restype = ctypes.c_ssize_t
libc.listxattr.argtypes = [ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
libc.listxattr.restype = ctypes.c_ssize_t

def check(n):
    if n < 0:
        raise OSError(ctypes.get_errno(), os.strerror(ctypes.get_errno()))
    return n

def getx(path, name):
    size = check(libc.getxattr(os.fsencode(path), name.encode(), None, 0, 0, 1))
    buf = ctypes.create_string_buffer(size)
    got = check(libc.getxattr(os.fsencode(path), name.encode(), buf, size, 0, 1))
    return buf.raw[:got]

def listx(path):
    size = check(libc.listxattr(os.fsencode(path), None, 0, 1))
    buf = ctypes.create_string_buffer(size)
    got = check(libc.listxattr(os.fsencode(path), buf, size, 1))
    return sorted(x.decode() for x in buf.raw[:got].split(b'\0') if x)

def hashstream(f):
    h = hashlib.sha256()
    for b in iter(lambda: f.read(8 * 1024 * 1024), b''):
        h.update(b)
    return h.hexdigest()

def digest(p):
    with p.open('rb') as f:
        return hashstream(f)

def save(path, data):
    raw = (json.dumps(data, indent=2, ensure_ascii=False) + '\n').encode()
    temp = path.with_suffix(path.suffix + '.new')
    with temp.open('wb') as f:
        f.write(raw); f.flush(); os.fsync(f.fileno())
    os.replace(temp, path)

def journal(data):
    with (REPORT / 'journal.jsonl').open('a') as f:
        f.write(json.dumps({'time':time.time(), **data}) + '\n'); f.flush(); os.fsync(f.fileno())

def command(argv, cwd, receipt, stage):
    started = time.time()
    r = subprocess.run(argv, cwd=cwd, capture_output=True, text=True)
    entry = {'stage':stage, 'argv':argv, 'cwd':str(cwd), 'exit_code':r.returncode,
             'stdout':r.stdout, 'stderr':r.stderr, 'started_at':started, 'seconds':time.time()-started}
    receipt['commands'].append(entry)
    journal({'label':receipt['label'], 'stage':stage, 'exit_code':r.returncode})
    return r.returncode

def kind(s):
    if stat.S_ISREG(s.st_mode): return 'file'
    if stat.S_ISDIR(s.st_mode): return 'dir'
    if stat.S_ISLNK(s.st_mode): return 'link'
    if stat.S_ISFIFO(s.st_mode): return 'fifo'
    return 'unsupported'

def safe(path):
    p = PurePosixPath(path)
    assert not p.is_absolute() and '..' not in p.parts and str(p) != '.', 'unsafe member path'

def actual_paths(root):
    result = set()
    def walk(p):
        for q in p.iterdir():
            result.add(q.relative_to(root).as_posix())
            if q.is_dir() and not q.is_symlink(): walk(q)
    walk(root)
    return result

def cleanup(root, receipt):
    assert root.is_relative_to(TMP) and root != TMP and not root.is_symlink()
    assert receipt['status'] == 'PASS'
    # Only task-created PASS images; readonly archived directories may need owner write for removal.
    for p, dirs, files in os.walk(root, followlinks=False):
        os.chmod(p, stat.S_IMODE(os.lstat(p).st_mode) | 0o700)
    shutil.rmtree(root)
    receipt['temporary_restore_disposition'] = 'removed exact task-owned PASS image after durable receipt'
    journal({'label':receipt['label'], 'stage':'pass_image_removed', 'root':str(root)})

def validate(entry, attempt):
    package = (BASE / entry['path']).parent
    label = package.name
    gids = {row['gid'] for item in json.loads((package/'source-manifest.json').read_text())['items'] for row in item['manifest']}
    dest = (TMP/'gid0-parent' if 0 in gids else TMP) / (label + ('-' + attempt if attempt else ''))
    out = REPORT / 'receipts' / (label + ('-' + attempt if attempt else '') + '.json')
    if out.exists():
        previous = json.loads(out.read_text())
        if previous.get('status') in {'PASS', 'FAIL'}:
            print('SKIP', label, previous['status'], flush=True); return previous
    assert not dest.exists(), 'Refuse to overwrite existing restore image; inspect interrupted attempt'
    receipt = {'schema':1, 'label':label, 'attempt':attempt or 'corrected', 'status':'RUNNING',
               'started_at':time.time(), 'restore_root':str(dest), 'commands':[], 'mismatches':[],
               'temporary_restore_disposition':'retained until outcome',
               'scope':'manifest path/body/type/link/mode/uid/gid; every stored opaque xattr; flags observation; exact ns mtime only when explicitly documented',
               'limitations':['No product execution or release acceptance.', 'No ACL preservation claim.',
                              'Literal symlink targets checked without following; external target availability not established.',
                              'Device/inode and non-promised timestamps are not restoration identities.',
                              'Source manifests contain no flags field; observed flags (including hidden flags derived from stored FinderInfo) are not normalized and do not establish conservation of undocumented source flags.']}
    pins = {name: digest(package / name) for name in ('README.md','source-manifest.json','verification.json','restore_xattrs.py','restore_ownership.py','SHA256SUMS') if (package/name).exists()}
    receipt['control_sha256'] = pins
    receipt['validator_sha256'] = digest(Path(__file__))
    journal({'label':label, 'stage':'started', 'attempt':attempt, 'root':str(dest)})
    save(out, receipt)
    try:
        manifest = json.loads((package / 'source-manifest.json').read_text())
        v = json.loads((package / 'verification.json').read_text())
        archive = package / (label + '.tar.xz')
        receipt['archive'] = str(archive.relative_to(BASE))
        receipt['archive_sha256'] = digest(archive)
        assert receipt['archive_sha256'] == v['sha256'], 'immutable verification archive hash mismatch'
        assert archive.stat().st_size == v['archive_bytes']
        assert (package/'SHA256SUMS').read_text().split()[0] == v['sha256']
        receipt['archive_hash_matches_immutable_verification'] = True
        assert command(['shasum','-a','256','-c','SHA256SUMS'], package, receipt, 'documented_archive_sha256') == 0
        assert command(['python3','restore_ownership.py','--prepare',str(dest)], package, receipt, 'documented_prepare_destination') == 0
        receipt['prepared_destination'] = {'uid':dest.stat().st_uid,'gid':dest.stat().st_gid,'parent_gid':dest.parent.stat().st_gid}
        free = shutil.disk_usage(TMP).free
        assert free - v['logical_bytes'] > 10 * 2**30, '10 GiB free-space guard'
        receipt['free_bytes_before'] = free
        assert command(['/opt/homebrew/bin/xz', '-t', archive.name], package, receipt, 'xz_integrity') == 0
        expected = {}
        attrs = {}
        for item in manifest['items']:
            safe(item['member_root'])
            for row in item['manifest']:
                name = item['member_root'] + (('/' + row['path']) if row['path'] != '.' else '')
                safe(name); assert name not in expected
                expected[name] = row
            for entry_x in item.get('extended_attributes',[]):
                name = item['member_root'] + (('/' + entry_x['path']) if entry_x['path'] != '.' else '')
                attrs[name] = entry_x['attributes']
        metadata_present = any('extended_attributes' in item for item in manifest['items'])
        extras = {EXTRA} if metadata_present else set()
        expected_metadata = {'schema':1, 'items':[{'member_root':i['member_root'], 'extended_attributes':i.get('extended_attributes',[])} for i in manifest['items']]}
        members = set()
        type_counts = collections.Counter()
        body_bytes = 0
        tar_meta = {}
        # Inspect all stream bodies, pin archive metadata to immutable source manifest, and reject unsafe member topology.
        stream_started = time.time()
        stream_proc = subprocess.Popen(['/opt/homebrew/bin/xz','-dc',str(archive)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        stream_sha = hashlib.sha256()
        class CountingStream:
            bytes = 0
            def read(self,n=-1):
                data = stream_proc.stdout.read(n)
                self.bytes += len(data); stream_sha.update(data)
                return data
        opaque_stream = CountingStream()
        with tarfile.open(fileobj=opaque_stream, mode='r|') as tar:
            for m in tar:
                safe(m.name); assert m.name not in members, 'duplicate member'
                members.add(m.name)
                if m.name == EXTRA:
                    assert m.isfile()
                    metadata_body = tar.extractfile(m).read()
                    assert json.loads(metadata_body) == expected_metadata, 'opaque metadata member/source mismatch'
                    tar_meta[m.name] = {'mode':m.mode,'uid':m.uid,'gid':m.gid,'bytes':m.size,'sha256':hashlib.sha256(metadata_body).hexdigest()}
                    continue
                row = expected[m.name]
                assert m.mode == row['mode'] and m.uid == row['uid'] and m.gid == row['gid'], 'archive metadata mismatch'
                type_counts[row['type']] += 1
                if row['type'] == 'file':
                    assert m.isfile() and m.size == row['bytes']
                    assert hashstream(tar.extractfile(m)) == row['sha256'], 'archive body mismatch'
                    body_bytes += m.size
                elif row['type'] == 'link': assert m.issym() and m.linkname == row['target']
                elif row['type'] == 'fifo': assert m.isfifo()
                else: assert row['type'] == 'dir' and m.isdir()
        while opaque_stream.read(8*1024*1024): pass
        stream_stderr = stream_proc.stderr.read().decode()
        stream_code = stream_proc.wait()
        receipt['commands'].append({'stage':'native_xz_archive_member_inspection','argv':['/opt/homebrew/bin/xz','-dc',str(archive)],'cwd':str(package),'exit_code':stream_code,'stdout':'opaque tar stream consumed and hashed; raw payload not logged','stdout_bytes':opaque_stream.bytes,'stdout_sha256':stream_sha.hexdigest(),'stderr':stream_stderr,'started_at':stream_started,'seconds':time.time()-stream_started})
        assert stream_code == 0
        assert members == set(expected) | extras, 'archive member set mismatch'
        assert members == set(v['members']) and len(members) == v['member_count']
        for name in members:
            for ancestor in PurePosixPath(name).parents:
                if str(ancestor) in expected:
                    assert expected[str(ancestor)]['type'] == 'dir', 'member beneath symlink/non-directory'
        receipt['archive_members_verified'] = len(members)
        receipt['archive_body_bytes_verified'] = body_bytes
        recipe = (package / 'README.md').read_text()
        assert '`tar -xJpf ' + archive.name + ' -C <empty-directory>`' in recipe
        if metadata_present: assert 'python3 restore_xattrs.py <empty-directory>' in recipe
        tar_code = command(['tar','-xJpf',archive.name,'-C',str(dest)], package, receipt, 'documented_tar_extract')
        if metadata_present:
            helper_code = command(['python3','restore_xattrs.py',str(dest)], package, receipt, 'documented_restore_xattrs')
        else: receipt['extended_attribute_scope'] = 'No attributes or metadata member promised/stored by this packet; no absent companion invoked'
        command(['python3','restore_ownership.py',str(dest)], package, receipt, 'documented_restore_ownership_mode_mtime_ns')
        receipt['exact_mtime_ns_scope'] = True
        required = set(expected) | extras
        allowed = set(required)
        for name in required:
            allowed.update(str(p) for p in PurePosixPath(name).parents if str(p) != '.')
        actual = actual_paths(dest)
        missing, extra = required-actual, actual-allowed
        receipt['pathset'] = {'expected_source_members':len(expected),'actual_including_implicit_parents':len(actual), 'missing':sorted(missing), 'extra':sorted(extra)}
        receipt['verified_source_type_counts'] = dict(type_counts)
        receipt['source_logical_bytes'] = v['logical_bytes']
        failures = receipt['mismatches']
        attributes_checked = 0
        observed_flags = collections.Counter()
        proof_path = REPORT / 'members' / (out.stem + '.jsonl')
        with proof_path.open('w') as proof:
            for name, row in sorted(expected.items()):
                if name in missing:
                    failures.append({'path':name,'field':'missing'}); continue
                path = dest/name
                s = path.lstat()
                observed = {'type':kind(s),'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid}
                observed_flags[s.st_flags] += 1
                if row['type'] == 'file' and observed['type'] == 'file': observed.update(bytes=s.st_size, sha256=digest(path))
                elif row['type'] == 'link' and observed['type'] == 'link': observed['target'] = os.readlink(path)
                if receipt.get('exact_mtime_ns_scope'): observed['mtime_ns'] = s.st_mtime_ns
                bad = [k for k, value in observed.items() if row.get(k) != value]
                for field in bad: failures.append({'path':name,'field':field,'expected':row.get(field),'actual':observed[field]})
                stored = attrs.get(name, [])
                xproof = []
                for a in stored:
                    value = base64.b64decode(a['value_base64'], validate=True)
                    assert len(value) == a['bytes'] and hashlib.sha256(value).hexdigest() == a['sha256']
                    try:
                        actual_value = getx(path,a['name'])
                        ok = actual_value == value
                        xproof.append({'name':a['name'],'bytes':len(actual_value),'sha256':hashlib.sha256(actual_value).hexdigest(),'match':ok})
                        if not ok: failures.append({'path':name,'field':'xattr','name':a['name']})
                        attributes_checked += 1
                    except OSError as exc:
                        failures.append({'path':name,'field':'xattr','name':a['name'],'errno':exc.errno})
                all_names = listx(path)
                unrecorded = sorted(set(all_names)-{a['name'] for a in stored})
                if unrecorded: failures.append({'path':name,'field':'extra_xattr_names','names':unrecorded})
                proof.write(json.dumps({'path':name,**observed,'flags_observed':s.st_flags,'verified':not bad,'xattrs':xproof,'extra_xattr_names':unrecorded},ensure_ascii=False)+'\n')
            proof.flush(); os.fsync(proof.fileno())
        receipt['member_proof'] = {'path':str(proof_path.relative_to(BASE)),'sha256':digest(proof_path),'bytes':proof_path.stat().st_size}
        receipt['source_members_verified'] = len(expected) - len(missing)
        receipt['stored_attributes_expected'] = sum(len(x) for x in attrs.values())
        receipt['stored_attributes_verified'] = attributes_checked
        receipt['restored_flags_observed'] = dict(observed_flags)
        # Metadata member is itself fully recovered; opaque body is compared without printing it.
        if metadata_present:
            assert json.loads((dest/EXTRA).read_text()) == expected_metadata
            assert digest(dest/EXTRA) == tar_meta[EXTRA]['sha256'] and (dest/EXTRA).stat().st_size == tar_meta[EXTRA]['bytes']
            receipt['synthetic_metadata_member'] = {'archive':tar_meta[EXTRA],'restored_sha256':digest(dest/EXTRA),'restored_mode':stat.S_IMODE((dest/EXTRA).stat().st_mode),'restored_uid':(dest/EXTRA).stat().st_uid,'restored_gid':(dest/EXTRA).stat().st_gid,'body_byte_exact':True,'owner_scope':'synthetic tar header UID/GID0 is not source ownership; unprivileged recovery uses source-user/destination group'}
            assert receipt['synthetic_metadata_member']['restored_mode'] == tar_meta[EXTRA]['mode']
            receipt['restored_metadata_member_matches_immutable_manifest'] = True
        else: receipt['restored_metadata_member_matches_immutable_manifest'] = None
        receipt['free_bytes_after_restore'] = shutil.disk_usage(TMP).free
        assert receipt['free_bytes_after_restore'] > 10 * 2**30
        receipt['signature_checks'] = []
        for name,row in expected.items():
            if row['type'] == 'dir' and name.endswith('.app'):
                display = subprocess.run(['/usr/bin/codesign','-dvvv',str(dest/name)],capture_output=True,text=True)
                signature = {'path':name,'display_argv':['/usr/bin/codesign','-dvvv',str(dest/name)],'display_exit_code':display.returncode,'display_stdout':display.stdout,'display_stderr':display.stderr}
                if display.returncode == 0:
                    verification = subprocess.run(['/usr/bin/codesign','--verify','--deep','--strict','--verbose=2',str(dest/name)],capture_output=True,text=True)
                    signature.update(verify_argv=['/usr/bin/codesign','--verify','--deep','--strict','--verbose=2',str(dest/name)],verify_exit_code=verification.returncode,verify_stdout=verification.stdout,verify_stderr=verification.stderr)
                    if verification.returncode != 0: failures.append({'path':name,'field':'codesign_verification','exit_code':verification.returncode})
                else:
                    signature['classification'] = 'unsigned_or_unrecognized; preserved declared payload, no valid-signature claim'
                receipt['signature_checks'].append(signature)
        # Controls may be changed by another owner; this exact attempt never claims a newer recipe.
        assert all(digest(package/name) == h for name,h in receipt['control_sha256'].items()), 'control changed during run'
        receipt['status'] = 'PASS' if not failures and not missing and not extra and all(c['exit_code']==0 for c in receipt['commands']) else 'FAIL'
        receipt['completed_at'] = time.time()
        receipt['seconds'] = receipt['completed_at'] - receipt['started_at']
        save(out,receipt)
        if receipt['status'] == 'PASS':
            cleanup(dest,receipt); save(out,receipt)
    except Exception as exc:
        receipt['status'] = 'FAIL'
        receipt['error'] = str(exc)
        receipt['traceback'] = traceback.format_exc()
        receipt['completed_at'] = time.time()
        receipt['seconds'] = receipt['completed_at'] - receipt['started_at']
        save(out,receipt)
    journal({'label':label,'stage':'completed','status':receipt['status'],'seconds':receipt['seconds'],'mismatches':len(receipt['mismatches'])})
    print(json.dumps({'label':label,'status':receipt['status'],'seconds':round(receipt['seconds'],1),'mismatches':len(receipt['mismatches']),'error':receipt.get('error')}),flush=True)
    return receipt

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--label', action='append')
    parser.add_argument('--attempt', default='corrected-v2')
    args = parser.parse_args()
    REPORT.mkdir(parents=True,exist_ok=True)
    for child in ('receipts','members'): (REPORT/child).mkdir(exist_ok=True)
    TMP.mkdir(exist_ok=True)
    assert not TMP.is_symlink()
    entries = json.loads(LEDGER.read_text())['files'] + [{'path':'data/archives/deflated-idle-vertex-evidence-20261014/restore_xattrs.py'}] + [{'path':row['packet']+'/restore_xattrs.py'} for row in json.loads((REPORT/'legacy-generic-recipe-census.json').read_text())['remaining']]
    entries.sort(key=lambda e:json.loads((BASE/e['path']).with_name('verification.json').read_text())['logical_bytes'])
    if args.label: entries = [e for e in entries if Path(e['path']).parent.name in args.label]
    result=[]
    for n, entry in enumerate(entries,1):
        print(f'PROGRESS {n}/{len(entries)}', flush=True)
        result.append(validate(entry,args.attempt))
        save(REPORT/'progress-corrected.json', {'schema':1,'time':time.time(),'selected':len(entries),'completed':len(result),
                                     'pass':sum(r['status']=='PASS' for r in result),'fail':sum(r['status']=='FAIL' for r in result),
                                     'last_label':result[-1]['label']})
    print('COMPLETE', collections.Counter(r['status'] for r in result),flush=True)

if __name__ == '__main__': main()
