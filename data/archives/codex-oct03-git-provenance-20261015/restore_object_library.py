#!/usr/bin/env python3
"""Rebuild the independent October03 source-object library in a NEW directory.

No original checkout, disposable batch, worktree admin or manager store is used.
"""
import importlib.util
import json
import lzma
import os
from pathlib import Path
import shutil
import sys

ARCHIVE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('native',ARCHIVE/'restore.py')
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)

def main():
    assert len(sys.argv)==2,'Usage: restore_object_library.py /absolute/NEW/directory'
    dest=Path(sys.argv[1]).absolute();assert not dest.exists()
    assert os.statvfs(dest.parent).f_bavail*os.statvfs(dest.parent).f_frsize>11*1024**3
    identity=json.loads((ARCHIVE/'object-library-identity.json').read_text())
    for rel,row in identity['carriers'].items():assert m.digest(ARCHIVE/rel)==row['sha256'],rel
    dest.mkdir()
    m.extract(ARCHIVE/'../scene-native-existing-object-rescue-20261015/bundle-verify.git.tar.xz',dest/'base')
    m.extract(ARCHIVE/'additional-objects.tar.xz',dest/'four-repo-additions')
    m.extract(ARCHIVE/'shared-native-additions.tar.xz',dest/'shared-additions')
    lib=dest/'library.git';(dest/'base/bundle-verify.git').rename(lib)
    for sub in ['four-repo-additions','shared-additions']:
        for src in sorted((dest/sub).glob('*.pack')):
            h=src.stem.rsplit('-',1)[1];p=lib/'objects/pack'/('pack-'+h+'.pack')
            assert not p.exists();shutil.copy2(src,p)
            m.run(['/usr/bin/git','index-pack','-o',p.with_suffix('.idx'),p],capture_output=True)
    controls=json.loads(lzma.decompress((ARCHIVE/'shared-native-controls.json.xz').read_bytes()))
    if controls['shallow'] is not None:(lib/'shallow').write_text(controls['shallow'])
    for line in controls['refs'].splitlines():
        oid,ref=line.split();m.git(lib,'update-ref',ref,oid,capture_output=True)
    objects=set(m.git(lib,'cat-file','--batch-all-objects','--batch-check=%(objectname) %(objecttype) %(objectsize)',capture_output=True).stdout.decode().splitlines())
    assert set(controls['source_objects'])<=objects
    assert not (lib/'objects/info/alternates').exists() and not (lib/'worktrees').exists()
    fsck=m.git(lib,'fsck','--full','--no-progress',capture_output=True)
    result={'status':'pass','library':str(lib),'source_object_records':len(controls['source_objects']),
            'library_object_records':len(objects),'all_source_objects_present':True,'fsck_exit':fsck.returncode,
            'external_alternates':False,'worktree_or_manager_admin_records_copied':False}
    (dest/'verification.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2),flush=True)

if __name__=='__main__':main()
