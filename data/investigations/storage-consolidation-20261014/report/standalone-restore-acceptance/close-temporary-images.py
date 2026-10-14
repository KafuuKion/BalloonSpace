#!/usr/bin/env python3
"""Dispose only exact task-owned /tmp images after final133 durable scope acceptance."""
import hashlib, json, os, shutil, stat, time
from pathlib import Path

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=Path(__file__).resolve().parent
TMP=Path('/tmp/BalloonSpace-standalone-restores-20261014')
acceptance_path=REPORT/'acceptance.json'
acceptance=json.loads(acceptance_path.read_text())
assert acceptance['declared_payload_metadata_restore_pass']==133
assert acceptance['actual_documented_standalone_commands_pass']==133
labels={Path(row['packet']).name for row in acceptance['per_packet']}
assert TMP.is_dir() and not TMP.is_symlink() and TMP.stat().st_uid==504
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
rows=[]
for child in sorted(TMP.iterdir()):
    assert not child.is_symlink() and child.is_dir() and child.stat().st_uid==504
    if child.name=='gid0-parent':
        assert not any(child.iterdir()), 'no unaccepted mixed-group restore may remain'
        rows.append({'task_owned_root':str(child),'kind':'empty native group-0 capability replica','logical_bytes':0})
        continue
    name=child.name
    for suffix in ('-corrected-v2','-corrected'):
        if name.endswith(suffix):name=name[:-len(suffix)];break
    assert name in labels, ('unknown task child; refuse removal',child)
    receipt_name=child.name+'.json'
    receipt_path=REPORT/'receipts'/receipt_name
    assert receipt_path.exists()
    receipt=json.loads(receipt_path.read_text())
    assert receipt['restore_root']==str(child) and receipt['status']=='FAIL'
    final=next(row for row in acceptance['per_packet'] if Path(row['packet']).name==name)
    assert final['declared_payload_metadata_restore']=='PASS'
    rows.append({'task_owned_root':str(child),'kind':'reproducible earlier failed/fixture-analysis restore image',
                 'original_attempt_receipt':str(receipt_path.relative_to(BASE)),'original_attempt_receipt_sha256':digest(receipt_path),
                 'final_scope_pass_receipt':final['receipt'],'final_scope_pass_receipt_sha256':final['receipt_sha256'],
                 'logical_bytes':receipt.get('source_logical_bytes',0),'failure_fields':sorted({x['field'] for x in receipt['mismatches']}),
                 'additional_probe_copies':'fixture standalone code copies only; sourceSHA/native strict results durable outside /tmp' if name.startswith(('build-diagnostics','storage-consolidation-')) else None})
out={'schema':1,'prepared_at':time.time(),'exact_task_root':str(TMP),'acceptance_sha256':digest(acceptance_path),
     'scope':'Only this task-created /tmp root; all133 final command and declared metadata proofs durable in existing report. No source/carrier/global paths touched.',
     'free_bytes_before':shutil.disk_usage(TMP).free,'disposition':'prepared for exact task-owned removal','per_remaining_image':rows}
path=REPORT/'temporary-disposition.json'
path.write_text(json.dumps(out,indent=2)+'\n')
with path.open('rb') as f:os.fsync(f.fileno())
# Permit unlinking readonly archived directories; never follow any archived link.
for p,dirs,files in os.walk(TMP,followlinks=False):
    os.chmod(p, stat.S_IMODE(os.lstat(p).st_mode)|0o700)
shutil.rmtree(TMP)
out.update(completed_at=time.time(),disposition='exact task-owned /tmp root removed after durable final133 proofs',
           free_bytes_after=shutil.disk_usage(Path('/tmp')).free,exact_task_root_exists=TMP.exists())
assert not out['exact_task_root_exists']
path.write_text(json.dumps(out,indent=2)+'\n')
print(json.dumps({k:v for k,v in out.items() if k!='per_remaining_image'}))
