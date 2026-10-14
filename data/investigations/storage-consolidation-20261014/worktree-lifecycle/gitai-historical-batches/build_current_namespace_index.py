#!/usr/bin/env python3
"""Current discovery index from immutable conservation/independent receipts."""
import datetime,hashlib,json,os
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
ARC=ROOT/'data/archives/gitai-current-preservation-20261014'
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
PLAN=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/next-gitai-liveness/cold-candidate-batches.json'
def rel(p):return str(p.relative_to(ROOT))
def pinned(p):
 b=p.read_bytes();return {'path':rel(p),'sha256':hashlib.sha256(b).hexdigest(),'bytes':len(b)},json.loads(b)
planpin,plan=pinned(PLAN);units=[];logs=[];packets=[];totals={'source_regular_files':0,'source_directories':0,'source_logical_bytes':0,'archive_carrier_bytes':0}
deletion_path=ROOT/'data/investigations/storage-consolidation-20261014/root/release-conserved-gitai-six-stage14-20261014.completed.json'
deletion_pin,deletion=pinned(deletion_path) if deletion_path.exists() else (None,None)
if deletion is not None and (deletion.get('state')!='deleted-authorized-reviewed-exact-batch' or deletion.get('logical_bytes_removed')!=5631215064):raise RuntimeError('Exact Source+image Root release differs')
for b in plan['batches']:
 batch=b['batch_id'];packet=ARC/batch
 mp,m=pinned(packet/'manifest.json');pp,p=pinned(packet/'preservation-proof.json')
 rp,r=pinned(OUT/'moves'/batch/'relocation-proof.json');ip,i=pinned(OUT/'independent-review'/(batch+'-postmove-review.json'))
 if p.get('pass') is not True or r.get('pass') is not True or i.get('pass') is not True:raise RuntimeError('Full final proofs required '+batch)
 core=m['core'];marker={z['path'][:-len('/.committed_as')]:z['oid'] for z in core['consumer_contexts_before']['marker_ids']}
 counts=core['type_counts'];totals['source_regular_files']+=counts['regular_file'];totals['source_directories']+=counts['directory'];totals['source_logical_bytes']+=b['logical_bytes'];totals['archive_carrier_bytes']+=m['archive_bytes']
 recovery={'packet':rel(packet),'carrier':rel(packet/'values.tar.xz'),'archive_sha256':m['archive_sha256'],'archive_bytes':m['archive_bytes'],'manifest':mp,'frozen_restore_program':rel(packet/'program.py'),'current_portable_entry':rel(ARC/'restore_historical_packet.py'),'manual_exact_original_path_rehydrate_before_historical_use':True,'offsite_backup':'blocked_pending_exact_human_authorization; no remote GitAI payload established'}
 packets.append({'batch_id':batch,'unit_count':b['unit_count'],'log_namespace_count':len(b['log_namespace_ids']),'type_counts':counts,'source_logical_bytes':b['logical_bytes'],'recovery':recovery,'preservation_proof':pp,'relocation_proof':rp,'independent_postmove_proof':ip})
 for u in b['units']:
  original=ROOT/u['path'];dest=ROOT/u['proposed_disposable_path']
  if os.path.lexists(original):raise RuntimeError('Conserved original unexpectedly present')
  state='conserved_original_in_deprecated_pending_root_deletion' if os.path.lexists(dest) else 'root_stage14_original_and_repro_image_deleted_durable_recovery_available' if deletion is not None else 'original_absent_durable_archive_recovery_required'
  units.append({'original_path':u['path'],'unit_kind':u['unit_kind'],'batch_id':batch,'state':state,'original_path_present':False,'disposable_destination':u['proposed_disposable_path'],'disposable_destination_present':os.path.lexists(dest),'logical_bytes':u['metadata']['logical_bytes'],'recovery_packet':rel(packet),'archive_payload_member_root':'payload/'+u['path'],'relocation_proof':rp['path'],'independent_postmove_proof':ip['path']})
  for lid in u['log_namespace_ids']:
   admin,name=lid.split('/',1)
   original_log='.git/ai/working_logs/'+name if admin=='main' else '.git/ai/worktrees/'+admin+'/working_logs/'+name
   logs.append({'namespace_id':lid,'original_path':original_log,'base_commit_id':name.removeprefix('old-'),'committed_as_id':marker.get(original_log),'unit_path':u['path'],'batch_id':batch,'recovery_packet':rel(packet),'archive_payload_member_root':'payload/'+original_log,'manual_gate':True})
if len(units)!=271 or len(logs)!=705 or totals['source_logical_bytes']!=2815607532:raise RuntimeError('Exact completed plan counts differ')
protected=core['consumer_contexts_before']['protected_log_paths']
protectedrows=[{'original_path':p,'present':os.path.isdir(ROOT/p),'state':'retained_current_context','not_expired_or_archived_by_six_batch_job':True} for p in protected]
if len(protectedrows)!=7 or not all(r['present'] for r in protectedrows):raise RuntimeError('Protected current context missing')
result={'schema':1,'updated_at_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'root_source_and_image_deletion':deletion_pin,'scope':'Exact local project GitAI historical namespaces; opaque conservation, manual historical rehydrate gate; no GitAI GC/expiry/runtime/global service change','accepted_plan':planpin,'totals':totals,'archive_unit_count':len(units),'historical_log_namespace_count':len(logs),'packets':packets,'units':units,'historical_logs':logs,'retained_current_contexts':protectedrows,'shared_controls':'Root rewrite/shared controls, seven managed admin controls, persistent project zero-byte locks and known Finder metadata retained; no global queue-state claim','largest_namespace':{'original_path':'.git/ai/working_logs/74262c55adc76cdf6784121e9a0f834c40e51fee','source_logical_bytes':2509352410,'carrier':rel(ARC/'working-log-74262c55adc76cdf6784121e9a0f834c40e51fee.tar.xz'),'archive_bytes':174769308,'archive_sha256':'f4adb827d4a124de4aadd93eed9a3ac6f40ed1cdc28f17a078fb1c705f406919','state':'root_stage12_original_and_repro_copy_deleted_durable_archive_retained','deletion_receipt':'data/investigations/storage-consolidation-20261014/root/release-conserved-gitai-forensic-stage12-20261014.completed.json','manual_gate':True},'attributed_bytes_freed_by_moves':0,'opaque_body_interpretation':False,'value_preservation_complete':True,'root_owns_deprecated_deletion':True}
p=ARC/'historical-namespace-index.json';temp=p.with_suffix('.json.new')
with temp.open('x') as f:json.dump(result,f,indent=2);f.write('\n');f.flush();os.fsync(f.fileno())
os.replace(temp,p)
print(json.dumps({'path':str(p),'sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'bytes':p.stat().st_size,'totals':totals}))
