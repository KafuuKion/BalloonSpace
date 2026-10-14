#!/usr/bin/env python3
"""Conserve residual restoration xattr sidecars and empty extraction parents after all B batches complete."""
import hashlib
import importlib.util
import json
import os
import stat
import sys
import time
from pathlib import Path

BASE=Path('~/Documents/Dev/BalloonSpace')
R=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014'
DEPRECATED=BASE/'__deprecated/export-cache-b-reviewed-20261014/remaining-restore-metadata'
spec=importlib.util.spec_from_file_location('archive_batch',R/'archive_batch.py')
ab=importlib.util.module_from_spec(spec);spec.loader.exec_module(ab)
RECEIPT=R/'remaining-restore-metadata-disposition.json'

def entry_kind(p):
    s=p.lstat()
    if stat.S_ISDIR(s.st_mode): return 'dir'
    if stat.S_ISREG(s.st_mode): return 'file'
    if stat.S_ISLNK(s.st_mode): return 'link'
    return 'other'

def attr_rows(root):
    rows=[]; todo=[root]
    while todo:
        p=todo.pop(); s=p.lstat()
        if getattr(s,'st_flags',0): raise RuntimeError(f'File flags present at {p}: {s.st_flags}')
        if (s.st_uid,s.st_gid)!=(504,20): raise RuntimeError(f'Unexpected owner at {p}: {(s.st_uid,s.st_gid)}')
        attrs=ab.xattrs(p)
        rows.append({'path':'.' if p==root else str(p.relative_to(root)), 'attrs':{k:{'bytes':len(v),'sha256':hashlib.sha256(v).hexdigest()} for k,v in sorted(attrs.items())}})
        if stat.S_ISDIR(s.st_mode): todo.extend(sorted(p.iterdir(),reverse=True))
    return rows

def preflight(labels):
    roots=[]; metadata=[]
    for label in labels:
        src=BASE/'data/investigations/storage-consolidation-20261014/root/restoration'/label
        dst=DEPRECATED/label
        if not src.is_dir(): raise RuntimeError(f'Missing residual helper root: {src}')
        if dst.exists() or dst.is_symlink(): raise RuntimeError(f'Destination already exists; refusing overwrite: {dst}')
        manifest=ab.migrate.manifest(src)
        if not manifest or sum(r['type']=='file' for r in manifest)!=1 or any(r['type'] not in ('dir','file') for r in manifest):
            raise RuntimeError(f'Residual namespace has unexpected contents: {src}')
        if any(r['type']=='file' and (r['path']!='__CONSOLIDATION_XATTRS__.json') for r in manifest):
            raise RuntimeError(f'Unexpected residual file outside helper xattr sidecar: {src}')
        if any(r['type']=='file' and r['bytes']>1024*1024 for r in manifest):
            raise RuntimeError(f'Unexpectedly large helper sidecar: {src}')
        roots.append(src)
        metadata.append({'label':label,'source':str(src.relative_to(BASE)),'destination':str(dst.relative_to(BASE)),
                         'manifest':manifest,'xattrs':attr_rows(src),
                         'logical_bytes':sum(r.get('bytes',0) for r in manifest),'entries':len(manifest)})
    acl_lsof=ab.lsof_empty(roots)
    ab.verify_acl_flags(roots)
    return metadata,acl_lsof

def main(dry=False):
    progress=json.loads((R/'progress.json').read_text())
    if progress.get('state')!='completed' or progress.get('unprocessed_logical_bytes')!=0 or progress.get('verified_archive_pending_move_batches')!=0:
        raise RuntimeError('B scope must be fully completed before moving restore sidecars')
    labels=progress['completed_labels']
    metadata,lsof=preflight(labels)
    receipt={'schema':1,'state':'preflight_passed' if dry else 'moving','owner':'B','namespace':str(DEPRECATED.relative_to(BASE)),
             'source_roots':len(labels),'entries':sum(x['entries'] for x in metadata),'logical_bytes':sum(x['logical_bytes'] for x in metadata),
             'lsof_receipt':lsof,'batch_metadata':metadata,'moves':[],'started_epoch':time.time()}
    if dry:
        print(json.dumps({'state':'preflight_passed','roots':len(labels),'entries':receipt['entries'],'logical_bytes':receipt['logical_bytes'],'all_acl_flag_owner_xattr_checks':'PASS','lsof_roots':len(lsof)},indent=2))
        return
    if RECEIPT.exists(): raise RuntimeError(f'Receipt already exists; resume manually after review: {RECEIPT}')
    RECEIPT.write_text(json.dumps(receipt,indent=2)+'\n')
    for row in metadata:
        src=BASE/row['source']; dst=BASE/row['destination']
        dst.parent.mkdir(parents=True,exist_ok=True)
        if dst.exists() or dst.is_symlink(): raise RuntimeError(f'Destination appeared; refusing overwrite: {dst}')
        if src.lstat().st_dev!=dst.parent.stat().st_dev: raise RuntimeError('Same-volume rename required')
        before=ab.migrate.manifest(src); before_attrs=attr_rows(src)
        if before!=row['manifest'] or before_attrs!=row['xattrs']: raise RuntimeError(f'Source changed after preflight: {src}')
        os.rename(src,dst)
        after=ab.migrate.manifest(dst); after_attrs=attr_rows(dst)
        if before!=after or before_attrs!=after_attrs: raise RuntimeError(f'Post-move conservation mismatch: {dst}')
        receipt['moves'].append({'from':row['source'],'to':row['destination'],'same_volume':True,'manifest_before':before,
                                 'manifest_after':after,'xattrs_before':before_attrs,'xattrs_after':after_attrs,
                                 'free_bytes_after':os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize})
        RECEIPT.write_text(json.dumps(receipt,indent=2)+'\n')
    receipt.update(state='completed',completed_epoch=time.time(),moved_roots=len(receipt['moves']))
    RECEIPT.write_text(json.dumps(receipt,indent=2)+'\n')
    print(json.dumps({'state':'completed','roots':len(receipt['moves']),'entries':receipt['entries'],'logical_bytes':receipt['logical_bytes']}),flush=True)

if __name__=='__main__': main('--preflight' in sys.argv)
