#!/usr/bin/env python3
"""Restore only frozen ordinary October03 deprecated-name capsules to a NEW root."""
import importlib.util
import json
import lzma
import os
from pathlib import Path
import stat
import sys

ARCHIVE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('native_metadata',ARCHIVE/'restore.py')
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)

def main():
    assert len(sys.argv)==2,'Usage: restore_capsules.py /absolute/NEW/root'
    dest=Path(sys.argv[1]).absolute();assert not dest.exists()
    identity=json.loads((ARCHIVE/'ordinary-capsules-identity.json').read_text())
    for name,row in identity['carriers'].items():assert m.digest(ARCHIVE/name)==row['sha256']
    rows=json.loads(lzma.decompress((ARCHIVE/'ordinary-capsules-metadata.json.xz').read_bytes()))
    m.extract(ARCHIVE/'ordinary-capsules.tar.xz',dest)
    # Tar has already applied modes, owners, ACLs, flags and xattrs. macOS
    # creation timestamps need the explicit previously verified native setter.
    for row in reversed(rows):
        p=dest/row['path'];assert m.birthtime(p,row['birthtime_ns'])==row['birthtime_ns']
        if row['kind']=='dir':os.utime(p,ns=(row['mtime_ns'],row['mtime_ns']))
    errors=[]
    for row in rows:
        p=dest/row['path'];s=p.lstat()
        actual={'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,
                'mtime_ns':s.st_mtime_ns,'birthtime_ns':m.birthtime(p),'flags':s.st_flags,
                'xattrs':m.attrs(p),'acl':m.run(['/bin/ls','-lde',p],capture_output=True,text=True).stdout.splitlines()[1:]}
        if row['kind']=='file':actual.update(size=s.st_size,sha256=m.digest(p))
        for key,value in actual.items():
            if value!=row[key]:errors.append({'path':row['path'],'field':key,'expected':row[key],'actual':value})
    result={'status':'pass' if not errors else 'failed','entries':len(rows),
            'regular_files':sum(x['kind']=='file' for x in rows),
            'logical_bytes':sum(x['size'] for x in rows if x['kind']=='file'),
            'content_metadata_mismatches':errors,'roots':identity['roots']}
    (dest/'verification.json').write_text(json.dumps(result,indent=2)+'\n')
    assert not errors,errors
    print(json.dumps(result,indent=2),flush=True)

if __name__=='__main__':main()
