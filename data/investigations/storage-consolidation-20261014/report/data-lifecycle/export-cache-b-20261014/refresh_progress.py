#!/usr/bin/env python3
"""Recompute B-only progress from sealed plan, current ownership registry, and batch receipts."""
import hashlib
import json
import os
from pathlib import Path

BASE=Path('~/Documents/Dev/BalloonSpace')
R=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014'
plan_doc=json.loads((R/'execution-plan.json').read_text())
plan=plan_doc['batch_plan']
owners_doc=json.loads((R/'topic-ownership.json').read_text()) if (R/'topic-ownership.json').exists() else {'owners':{}}
owners=owners_doc['owners']

def label_for(batch):
    topic=batch['topic'].split('/')[-1]
    return f"export-cache-b-{topic[:42]}-b{batch['batch_sequence']:02d}-{hashlib.sha256((batch['topic']+str(batch['batch_sequence'])).encode()).hexdigest()[:7]}"

batches=[]
for i,b in enumerate(plan):
    if not b['logical_bytes'] or owners.get(b['topic'],'B')!='B':
        continue
    label=label_for(b)
    status_path=R/f'batch-{label}.json'
    if i==0 and b['topic'].endswith('/active-material-capture-native-2026-10-08'):
        status_path=R/'batch-active-material-adoption.json'
    st=json.loads(status_path.read_text()) if status_path.exists() else {'state':'unprocessed'}
    batches.append({'index':i,'topic':b['topic'],'label':st.get('label',label),'logical_bytes':b['logical_bytes'],'roots':len(b['paths']),'state':st.get('state','unprocessed'),'status_file':str(status_path.relative_to(BASE))})

completed=[x for x in batches if x['state']=='completed']
pending=[x for x in batches if x['state']=='verified_pending_move']
inflight=[x for x in batches if x['state'] in ('archiving','moving')]
total_bytes=sum(x['logical_bytes'] for x in batches)
done_bytes=sum(x['logical_bytes'] for x in completed)
pending_bytes=sum(x['logical_bytes'] for x in pending)
total_roots=sum(x['roots'] for x in batches)
done_roots=sum(x['roots'] for x in completed)
pending_roots=sum(x['roots'] for x in pending)

b_assignment={
 'schema':1,'owner':'B','source_execution_plan':str((R/'execution-plan.json').relative_to(BASE)),
 'ownership_registry':str((R/'topic-ownership.json').relative_to(BASE)) if (R/'topic-ownership.json').exists() else None,
 'ownership_registry_sha256':hashlib.sha256((R/'topic-ownership.json').read_bytes()).hexdigest() if (R/'topic-ownership.json').exists() else None,
 'topics':[x['topic'] for x in batches],
 'execution_indices':[x['index'] for x in batches],
 'assigned_roots':total_roots,'assigned_execution_batches':len(batches),'assigned_logical_bytes':total_bytes,
}
(R/'b-assignment.json').write_text(json.dumps(b_assignment,indent=2)+'\n')

progress={
 'schema':1,'assignment_file':str((R/'b-assignment.json').relative_to(BASE)),
 'queue_sha256':plan_doc['queue_sha256'],'assigned_roots':total_roots,'assigned_batches':len(batches),'assigned_logical_bytes':total_bytes,
 'source_and_restore_moved_batches':len(completed),'source_and_restore_moved_bytes':done_bytes,'source_and_restore_moved_roots':done_roots,
 'verified_archive_pending_move_batches':len(pending),'verified_archive_pending_move_bytes':pending_bytes,'verified_archive_pending_move_roots':pending_roots,
 'inflight_batches':inflight,'deferred_A2_topics':[b['topic'] for b in plan if b['logical_bytes'] and owners.get(b['topic'],'B')=='A2'],
 'unprocessed_logical_bytes':total_bytes-done_bytes-pending_bytes,'completed_labels':[x['label'] for x in completed],
 'pending_move_labels':[x['label'] for x in pending],
 'current_free_bytes':os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize,
 'state':'completed' if len(completed)==len(batches) else 'in_progress',
}
tmp=R/'progress.json.tmp'
tmp.write_text(json.dumps(progress,indent=2)+'\n')
os.replace(tmp,R/'progress.json')
print(json.dumps(progress,indent=2))
