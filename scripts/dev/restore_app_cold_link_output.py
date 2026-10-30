#!/usr/bin/env python3
"""Restore one conserved old App link output into a fresh project data directory."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tarfile


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def restore(manifest_path, destination):
    data = json.loads(manifest_path.read_text())
    carrier = manifest_path.parent / data['carrier']
    assert digest(carrier) == data['carrierSHA256']
    subprocess.run(['/opt/homebrew/bin/xz', '-t', str(carrier)], check=True)
    with tarfile.open(carrier, 'r:xz') as archive:
        members = archive.getmembers()
        assert len(members) == 1 and members[0].isfile()
        member = members[0]
        assert member.name == data['member'] and '..' not in Path(member.name).parts
        assert (member.size, member.mode, member.uid, member.gid) == (
            data['bytes'], data['mode'], data['uid'], data['gid'])
    assert not destination.exists(), 'Fresh independent restore path required'
    destination.mkdir(parents=True)
    subprocess.run(['/usr/bin/tar', '-xpf', str(carrier), '-C', str(destination)], check=True)
    result = destination / data['member']
    os.chmod(result, data['mode'])
    os.utime(result, ns=(data['mtimeNS'], data['mtimeNS']))
    info = result.stat()
    assert digest(result) == data['SHA256']
    assert (info.st_size, info.st_mode & 0o7777, info.st_uid, info.st_gid, info.st_mtime_ns) == (
        data['bytes'], data['mode'], data['uid'], data['gid'], data['mtimeNS'])
    attrs = subprocess.run(['/usr/bin/xattr', '-l', str(result)], check=True, capture_output=True)
    assert not attrs.stdout, 'Source was verified to have no extended attributes'
    return result


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest', type=Path)
    p.add_argument('destination', type=Path)
    args = p.parse_args()
    restore(args.manifest.resolve(strict=True), args.destination.absolute())
    print('PASS full independent file restoration and metadata verification')
