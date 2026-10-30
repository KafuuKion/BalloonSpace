#!/usr/bin/env python3
"""Conserve and release at most three ended, owned old unsigned App outputs."""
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
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def main():
    repo = Path(__file__).resolve().parents[2]
    root = repo.parents[2]
    topic = root / 'data/exports/liquid-integration-multisession-20261028/native-self-contained-candidate-20261028/product-loop-01'
    out = topic / 'app-owned-space-release-01'
    out.mkdir()
    archive_root = root / 'data/archives/native-app-private-derived-20261028/product-loop-cold-links-20261028'
    archive_root.mkdir()
    batch = root / '__deprecated/liquid-app-owned-space-release-20261028-01'
    batch.mkdir()
    free = lambda: os.statvfs(root).f_bavail * os.statvfs(root).f_frsize
    record = dict(startedAtUTC=datetime.datetime.now(datetime.timezone.utc).isoformat(),
        status='OWNED_COLD_LINK_CONSERVATION', targetFreeBytes=TARGET, floorBytes=FLOOR,
        freeBytesBefore=free(), rows=[], AppBuilds=0, productRuns=0, blockedInterfaceAccesses=0,
        rule='Only the explicit three stopped own unsigned outputs; signed Apps/Core/dependencies/source/WIP retained')
    snapshot = out / 'WIP'; snapshot.mkdir()
    wip_files = [repo / 'Sources/BalloonSpace/R141OwnedAppRuntime.swift', repo / 'scripts/dev/verify_liquid_async_wet_loop.py']
    record['WIP'] = {str(p.relative_to(repo)): digest(p) for p in wip_files}
    for p in wip_files:
        shutil.copy2(p, snapshot / p.name)
    record['WIPHEAD'] = subprocess.check_output(['/usr/bin/git', 'rev-parse', 'HEAD'], cwd=repo, text=True).strip()
    def save():
        (out / 'RELEASE.json').write_text(json.dumps(record, indent=2) + '\n')
    save()
    cold = root / '__deprecated/liquid-product-loop-20261028-cold-derived-01'
    choices = [('first', cold / 'first-unsigned-app', topic / 'BUILD.json'),
               ('measured', cold / 'measured-unsigned-app', topic / 'attempt-02/BUILD.json'),
               ('r3', root / 'data/build-cache/swiftpm/tasks/liquid-product-loop-20261028/bin/attempt-03/BalloonSpaceSVGFuture', topic / 'attempt-03/BUILD.json')]
    for label, source, receipt in choices:
        if free() >= TARGET:
            break
        build = json.loads(receipt.read_text())
        assert build['status'] == 'SIGNED_APP_READY'
        subprocess.run(['/usr/bin/git', 'cat-file', '-e', build['revision'] + '^{commit}'], cwd=repo, check=True)
        for path, expected in build['reusedProducts'].items():
            assert Path(path).is_file(), 'Keep exact old dependency available; do not infer missing recovery'
        app_binary = Path(build['app']) / 'Contents/MacOS/BalloonSpaceSVGFuture'
        assert digest(app_binary) == build['signedBinarySHA256']
        info = source.stat()
        assert source.is_file() and not source.is_symlink() and info.st_nlink == 1
        assert digest(source) == build['unsignedBinarySHA256']
        attrs = subprocess.run(['/usr/bin/xattr', '-l', str(source)], check=True, capture_output=True)
        assert not attrs.stdout
        held = subprocess.run(['/usr/sbin/lsof', '-n', '-P', '--', str(source)], capture_output=True)
        assert held.returncode == 1 and not held.stdout and not held.stderr
        # Full restore must fit above the real10GiB floor, including a bounded
        # carrier allowance. Do not start a large write while below that floor.
        assert free() >= FLOOR + info.st_blocks * 512 + 12 * 1024**2
        carrier = archive_root / (label + '-unsigned.tar.xz')
        assert not carrier.exists()
        member = 'payload/' + source.name
        row = dict(label=label, originalPath=str(source.relative_to(root)),
            originalBuildOutput=build['argv'][build['argv'].index('-o')+1], sourceCommit=build['revision'],
            buildReceipt=str(receipt.relative_to(root)), exactBuildArgv=build['argv'],
            dependencies=build['reusedProducts'], sourcePins=build['sources'],
            signedAppRetained=build['app'], signedBinarySHA256=build['signedBinarySHA256'],
            bytes=info.st_size, allocatedBytes=info.st_blocks*512, mode=info.st_mode & 0o7777,
            uid=info.st_uid, gid=info.st_gid, mtimeNS=info.st_mtime_ns,
            SHA256=build['unsignedBinarySHA256'], carrier=carrier.name, member=member,
            activity='old App-only builds ended; old processes have terminal exits; lsof found no current handle',
            value='reproducible old link derivative; exact bytes conserved, signed App/source/recipe retained',
            state='COMPRESSING', freeBytesBefore=free())
        record['rows'].append(row); save(); print(label + ': xz -9 conservation', flush=True)
        with carrier.open('xb') as output, (out / (label + '-xz.log')).open('wb') as log:
            process = subprocess.Popen(['/opt/homebrew/bin/xz', '-T1', '-9', '--memlimit-compress=768MiB', '--stdout'],
                stdin=subprocess.PIPE, stdout=output, stderr=log)
            with tarfile.open(fileobj=process.stdin, mode='w|', format=tarfile.PAX_FORMAT) as archive:
                archive.add(source, arcname=member, recursive=False)
            process.stdin.close()
            assert process.wait() == 0
        row.update(carrierSHA256=digest(carrier), carrierBytes=carrier.stat().st_size,
            carrierAllocatedBytes=carrier.stat().st_blocks*512, state='CARRIER_READY')
        manifest = archive_root / (label + '-MANIFEST.json')
        manifest.write_text(json.dumps(row, indent=2) + '\n'); save()
        assert free() >= FLOOR + info.st_blocks*512 + 1024**2
        restored = out / 'independent-restore' / label
        subprocess.run(['python3', str(repo / 'scripts/dev/restore_app_cold_link_output.py'), str(manifest), str(restored)], check=True)
        row.update(state='FULL_RESTORE_VERIFIED', independentRestore=str(restored.relative_to(root)),
            fullFileAndMetadataVerified=True); save()
        assert source.stat().st_mtime_ns == info.st_mtime_ns and source.stat().st_size == info.st_size
        held = subprocess.run(['/usr/sbin/lsof', '-n', '-P', '--', str(source)], capture_output=True)
        assert held.returncode == 1 and not held.stdout and not held.stderr
        target = batch / label
        assert not target.exists()
        subprocess.run(['/bin/mv', '-n', str(source), str(target)], check=True)
        assert target.exists() and not source.exists()
        row['sameVolumeMovePhysicalReclamationBytes'] = 0
        row['freeBytesBeforeRawRelease'] = free()
        # Both deleted paths are now verified redundant derivatives. The full
        # exact carrier, manifest, original source and signed App remain intact.
        target.unlink()
        shutil.rmtree(restored)
        row.update(state='CONSERVED_RAW_DERIVATIVE_RELEASED', freeBytesAfter=free(),
            physicalReclamationBytes=None,
            accounting='st_blocks is allocated bytes; observed whole-volume free delta includes APFS/concurrent activity')
        save(); print(label + ': full restore passed; raw released; free=' + str(free()), flush=True)
    assert all(digest(p) == record['WIP'][str(p.relative_to(repo))] for p in wip_files)
    record.update(status='ENOUGH_HEADROOM_STOPPED' if free() >= TARGET else 'SAFE_CHOICES_EXHAUSTED_NO_EXPANSION',
        freeBytesAfter=free(), finishedAtUTC=datetime.datetime.now(datetime.timezone.utc).isoformat(), WIPUnchanged=True,
        allocatedRawBytesReleased=sum(r.get('allocatedBytes', 0) for r in record['rows'] if r['state']=='CONSERVED_RAW_DERIVATIVE_RELEASED'),
        carrierBytesRetained=sum(r.get('carrierBytes', 0) for r in record['rows']))
    save()
    (batch / 'README.md').write_text('No raw payload remains in this staging batch. Each source was no-clobber moved here only after xz integrity and full independent filesystem restore/hash/metadata validation, then released under the current App-owned space authorization. Exact archive carriers, manifests and old-to-current recovery map: product-loop-01/app-owned-space-release-01/RELEASE.json. Signed Apps/current855Core/WIP/dependencies were retained. Same-volume moves reclaimed0B; raw unlink free deltas are separately recorded.\n')
    print(json.dumps({k: record[k] for k in ['status', 'freeBytesBefore', 'freeBytesAfter', 'allocatedRawBytesReleased', 'carrierBytesRetained']}))


if __name__ == '__main__':
    main()
