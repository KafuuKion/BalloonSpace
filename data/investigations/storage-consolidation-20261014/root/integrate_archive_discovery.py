#!/usr/bin/env python3
"""Refresh the one archive entry point from current, locally reviewed packages.

This indexes existing recovery evidence; it does not manufacture verification or
deletion permission. Original helper/member receipts remain unchanged.
"""
import json
from pathlib import Path

BASE=Path(__file__).resolve().parents[4]
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
ARC=BASE/'data/archives'
annex=REPORT/'report/archive-all-items/archive-topic-disposition-annex.json'
descriptions={}
if annex.is_file():
 data=json.loads(annex.read_text())
 for key,value in data.items() if isinstance(data,dict) else []:
  if isinstance(value,list):
   for row in value:
    if isinstance(row,dict):
     name=row.get('topic',row.get('name',row.get('path','')))
     if name:descriptions[Path(name).name]=row
lines=['# Cold archives and recovery index','',
 'This is the current entry point for archived project data. Use the linked recovery recipe and exact member/hash evidence. Historical source identity, test scope and integration status remain those recorded in each package; the presence of an archive is not release acceptance.', '',
 'Useful recovery data remains outside the disposable root `__deprecated/`. A successful same-volume move releases no blocks. Restore into a new owned directory, verify its inventory and hashes, and apply the package metadata recipe before using it.', '',
 '| Current package | Recovery entry | Reviewed scope |','|---|---|---|']
rows=[]
for p in sorted(ARC.iterdir()):
 if not p.is_dir() or p.is_symlink():continue
 name=p.name
 entry=next((p/n for n in ('README.md','RESTORE-HERE.md','index.json','verification.json') if (p/n).is_file() and not (p/n).is_symlink()),None)
 verification=p/'verification.json'
 if verification.is_file():
  proof=json.loads(verification.read_text())
  scope='Complete member hashes and actual restoration test verified.' if proof.get('full_restore') is True else 'Restoration limits remain in the original verification receipt.'
  if proof.get('member_count'):scope+=f" {proof['member_count']:,} members."
 else:
  row=descriptions.get(name,{})
  scope=row.get('restore_caveat',row.get('recovery_caveat',row.get('classification','Historical evidence; follow the original recovery limitations.')))
  if not isinstance(scope,str):scope='Historical evidence; follow the original recovery limitations.'
 if name=='worktree-conservation-20261014':scope='Native history, indexes, dirty/untracked bodies and exact ownership/metadata; independent full working-directory reconstructions and verified Drive backup. No source-history integration is implied.'
 if name=='preservation-review-20261014':scope='Closed review of 33 batches; retained protection receipts and provenance only. Payload dispositions are in the completed batch index.'
 if name.startswith('git-ai-'):scope='Historical GitAI preservation. External-pointer or incomplete readback limits are stated in the original receipt; do not infer a complete backup.'
 if entry:
  link=f'[{entry.name}]({name}/{entry.name})'
 else:
  link='[Topic review](../investigations/storage-consolidation-20261014/report/archive-all-items/archive-topic-disposition-annex.json)'
  scope='Owner conservation in progress; no final acceptance without a completed recovery entry.'
 lines.append(f'| `{name}` | {link} | {scope.replace("|","/").replace(chr(10)," ")} |')
 rows.append({'path':str(p.relative_to(BASE)),'recovery':str(entry.relative_to(BASE)) if entry else str(annex.relative_to(BASE)),'reviewed_scope':scope,'verification':str(verification.relative_to(BASE)) if verification.is_file() else None})
lines+=['','Historical central chronology remains readable: [project status](project-status-through-20261013.md) and [project map](project-map-through-20261013.md). Current requirements and progress are in [PROJECT_STATUS](../../PROJECT_STATUS.md) and [confirmed requirements](../../docs/requirements/confirmed-current.md).','',
 'The [complete archive/recovery index](../investigations/storage-consolidation-20261014/archive-recovery-index.json) links source paths, member roots and checksums. The [migration ledger](../investigations/storage-consolidation-20261014/migration-ledger.json) resolves historical paths; original frozen reports retain their historical wording.','',
 'Git object-conservation metadata is indexed in [Git maintenance](../investigations/storage-consolidation-20261014/git-maintenance/README.md); its metadata archive does not replace object payloads. GitAI controls are indexed in [GitAI maintenance](../investigations/storage-consolidation-20261014/gitai-maintenance/README.md).']
(ARC/'README.md').write_text('\n'.join(lines)+'\n')
out=REPORT/'report/archive-all-items/current-discovery-index.json';out.write_text(json.dumps({'schema':1,'packages':rows,'meaning':'Discovery of current recovery entries; source/metadata verification is in linked immutable receipts.'},indent=2)+'\n')
print(json.dumps({'archive_topics':len(rows),'without_recovery_entry':sum('in progress' in r['reviewed_scope'] for r in rows)}))
