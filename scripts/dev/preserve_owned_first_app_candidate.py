#!/usr/bin/env python3
"""Conserve one ended first App candidate, or restore its exact bundle."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile


FLOOR = 10 * 1024**3
TARGET = FLOOR + 128 * 1024**2


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def metadata(root):
    nodes = []
    for p in [root] + sorted(root.rglob('*')):
        s = p.lstat()
        assert not p.is_symlink() and (p.is_file() or p.is_dir())
        node = dict(path=str(p.relative_to(root.parent)), directory=p.is_dir(), bytes=s.st_size if p.is_file() else 0,
            mode=s.st_mode & 0o7777, uid=s.st_uid, gid=s.st_gid, mtimeNS=s.st_mtime_ns,
            allocatedBytes=s.st_blocks*512)
        if p.is_file():
            node['SHA256'] = digest(p)
        nodes.append(node)
    return nodes


def restore(manifest, destination):
    d = json.loads(manifest.read_text())
    carrier = manifest.parent / d['carrier']
    assert digest(carrier) == d['carrierSHA256']
    subprocess.run(['/opt/homebrew/bin/xz', '-t', str(carrier)], check=True)
    with tarfile.open(carrier, 'r:xz') as archive:
        members = archive.getmembers()
        assert {m.name.rstrip('/') for m in members} == {n['path'] for n in d['nodes']}
        assert all(not Path(m.name).is_absolute() and '..' not in Path(m.name).parts
                   and (m.isfile() or m.isdir()) for m in members)
        by_name = {m.name.rstrip('/'): m for m in members}
        for n in d['nodes']:
            m = by_name[n['path']]
            assert (m.mode, m.uid, m.gid) == (n['mode'], n['uid'], n['gid'])
            if not n['directory']:
                assert m.size == n['bytes']
    assert not destination.exists()
    destination.mkdir(parents=True)
    subprocess.run(['/usr/bin/tar', '-xpf', str(carrier), '-C', str(destination)], check=True)
    for n in reversed(d['nodes']):
        p = destination / n['path']
        os.chmod(p, n['mode'])
        os.utime(p, ns=(n['mtimeNS'], n['mtimeNS']))
        s = p.stat()
        assert (s.st_mode & 0o7777, s.st_uid, s.st_gid, s.st_mtime_ns) == (n['mode'], n['uid'], n['gid'], n['mtimeNS'])
        if not n['directory']:
            assert s.st_size == n['bytes'] and digest(p) == n['SHA256']
    bundle = destination / d['bundleName']
    attrs = subprocess.run(['/usr/bin/xattr', '-r', '-l', str(bundle)], check=True, capture_output=True)
    assert not attrs.stdout
    subprocess.run(['/usr/bin/codesign', '--verify', '--deep', '--strict', str(bundle)], check=True)
    return bundle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--restore', type=Path)
    parser.add_argument('--destination', type=Path)
    args = parser.parse_args()
    if args.restore:
        restore(args.restore.resolve(strict=True), args.destination.absolute())
        print('PASS full independent App restore, member hashes/metadata and signature')
        return
    repo = Path(__file__).resolve().parents[2]; root = repo.parents[2]
    topic = root / 'data/exports/liquid-integration-multisession-20261028/native-self-contained-candidate-20261028/product-loop-01'
    out = topic / 'app-owned-space-release-01'
    release = json.loads((out / 'RELEASE.json').read_text())
    free = lambda: os.statvfs(root).f_bavail*os.statvfs(root).f_frsize
    if free() >= TARGET:
        print('Already enough headroom; no additional candidate touched')
        return
    source = root / 'build/liquid-followup-candidate-20261028/BalloonSpace.app'
    build = json.loads((topic / 'BUILD.json').read_text())
    assert build['status'] == 'SIGNED_APP_READY' and Path(build['app']) == source
    assert digest(source / 'Contents/MacOS/BalloonSpaceSVGFuture') == build['signedBinarySHA256']
    held = subprocess.run(['/usr/sbin/lsof', '-n', '-P', '+D', str(source)], capture_output=True)
    assert held.returncode == 1 and not held.stdout and not held.stderr
    attrs = subprocess.run(['/usr/bin/xattr', '-r', '-l', str(source)], check=True, capture_output=True)
    assert not attrs.stdout
    nodes = metadata(source)
    allocated = sum(n['allocatedBytes'] for n in nodes if not n['directory'])
    assert free() >= FLOOR + allocated + 16*1024**2
    archive_root = root / 'data/archives/native-app-private-derived-20261028/product-loop-cold-links-20261028'
    carrier = archive_root / 'first-candidate-app.tar.xz'; assert not carrier.exists()
    row = dict(label='first-candidate-app', sourceCommit=build['revision'], buildReceipt=str((topic/'BUILD.json').relative_to(root)),
        originalPath=str(source.relative_to(root)), bundleName=source.name, nodes=nodes,
        allocatedBytes=allocated, bytes=sum(n['bytes'] for n in nodes), carrier=carrier.name,
        freeBytesBefore=free(), state='COMPRESSING', activity='pre-initialization argument rejection exit1; no current handles',
        value='cold first candidate; source/argv/dependencies and exact signed bundle conserved')
    release['rows'].append(row)
    def save():
        (out/'RELEASE.json').write_text(json.dumps(release,indent=2)+'\n')
    save(); print('first App: xz -9 conservation',flush=True)
    with carrier.open('xb') as output, (out/'first-app-xz.log').open('wb') as log:
        proc=subprocess.Popen(['/opt/homebrew/bin/xz','-T1','-9','--memlimit-compress=768MiB','--stdout'],stdin=subprocess.PIPE,stdout=output,stderr=log)
        with tarfile.open(fileobj=proc.stdin,mode='w|',format=tarfile.PAX_FORMAT) as archive:
            archive.add(source,arcname=source.name)
        proc.stdin.close(); assert proc.wait()==0
    row.update(carrierSHA256=digest(carrier),carrierBytes=carrier.stat().st_size,
        carrierAllocatedBytes=carrier.stat().st_blocks*512,state='CARRIER_READY')
    manifest=archive_root/'first-app-MANIFEST.json';manifest.write_text(json.dumps(row,indent=2)+'\n');save()
    assert free() >= FLOOR + allocated + 1024**2
    restored=out/'independent-restore/first-app'
    subprocess.run(['python3',str(Path(__file__).resolve()),'--restore',str(manifest),'--destination',str(restored)],check=True)
    assert metadata(source)==nodes
    held=subprocess.run(['/usr/sbin/lsof','-n','-P','+D',str(source)],capture_output=True)
    assert held.returncode==1 and not held.stdout and not held.stderr
    target=root/'__deprecated/liquid-app-owned-space-release-20261028-01/first-app/BalloonSpace.app'
    target.parent.mkdir();assert not target.exists()
    subprocess.run(['/bin/mv','-n',str(source),str(target)],check=True)
    assert target.exists() and not source.exists()
    row.update(fullFileAndMetadataVerified=True,signatureVerified=True,sameVolumeMovePhysicalReclamationBytes=0,
        freeBytesBeforeRawRelease=free(),independentRestore=str(restored.relative_to(root)))
    shutil.rmtree(target);shutil.rmtree(restored)
    empty=source.parent
    if not list(empty.iterdir()):
        subprocess.run(['/bin/mv','-n',str(empty),str(target.parent/'empty-version-directory')],check=True)
    row.update(state='CONSERVED_RAW_DERIVATIVE_RELEASED',freeBytesAfter=free(),physicalReclamationBytes=None,
        accounting='Allocated counts/free delta are not deduplicated or solely attributable physical reclamation')
    release.update(status='ENOUGH_HEADROOM_STOPPED' if free()>=TARGET else 'KNOWN_SMALL_SCOPE_DONE_NO_EXPANSION',
        freeBytesAfter=free(),finishedAtUTC=datetime.datetime.now(datetime.timezone.utc).isoformat(),
        allocatedRawBytesReleased=sum(r['allocatedBytes'] for r in release['rows'] if r['state']=='CONSERVED_RAW_DERIVATIVE_RELEASED'),
        carrierBytesRetained=sum(r['carrierBytes'] for r in release['rows']))
    for path, expected in release['WIP'].items():assert digest(repo/path)==expected
    release['WIPUnchanged']=True;save()
    print(json.dumps({k:release[k] for k in ['status','freeBytesBefore','freeBytesAfter','allocatedRawBytesReleased','carrierBytesRetained']}))


if __name__ == '__main__':
    main()
