#!/usr/bin/env python3
"""Offline extraction of makeGlobalEnergySystem's own top frames and direct children."""
from collections import Counter, defaultdict
from pathlib import Path
import hashlib, json, re, subprocess

HERE=Path(__file__).resolve().parent
RAW=HERE/'raw.txt'; EVENTS=HERE/'events.ndjson'; OUT=HERE/'global-energy-assembly-analysis.json'
REV='8730537'; KERNEL_PATH='Sources/BalloonWorld2/Kernel.swift'; WORLD_PATH='Sources/BalloonWorld2/World.swift'
KERNEL_SHA='e03d88aa7beff2587ed532d50dcfc4ee9d187e0106a859337e436e26e656f743'
WORLD_SHA='106545d2e47dfd0fa9ce54e1dcadb4d3b0757bd491ee899ab2221fd3171256b0'
WORLD_INPUT='796e90e78701daddad9533c704ed1eab981fb18ac7db3d8c2808f23451891f51'
SETTINGS_INPUT='ec65f86735e7d3109b353912f52193c84ce5383216bc9b84854ccab20f32a3c1'
TARGET='Kernel.makeGlobalEnergySystem('
ROW=re.compile(r'^([ +!:|]*)(\d+) (.*?)  \(in ')
LOC=re.compile(r'Kernel\.swift:(\d+)')

def sha(b):return hashlib.sha256(b).hexdigest()
def get_commit_file(path):
 return subprocess.run(['git','show',f'{REV}:{path}'],cwd=HERE.parents[3],check=True,capture_output=True).stdout
def parse_row(line,n):
 m=ROW.match(line)
 if not m:return None
 loc=LOC.search(line)
 return {'raw_line':n,'indent':len(m.group(1)),'samples':int(m.group(2)),'symbol':m.group(3),
  'source_line':(int(loc.group(1)) if loc and int(loc.group(1))>0 else None),'raw':line}
def bucket(s):
 low=s.lower()
 if 'boundaryintegratedcontact.evaluate' in low:return 'BoundaryIntegratedContact.evaluate'
 if 'compressionresistantevaluation' in low or 'triangleconstraint.evaluate' in low or 'frozenstrainratecomponents' in low:return 'triangle/material evaluation helper'
 if 'addboundarydrag' in low or 'quadraticairdrag' in low:return 'drag helper'
 if 'selfcontactbarrier' in low or 'contactgeometriccurvature' in low:return 'contact helper'
 if 'swift_retain' in low or 'swift_release' in low or 'bridgeobjectretain' in low or 'bridgeobjectrelease' in low or 'refcounts' in low:return 'Swift retain/release'
 if 'uniquelyreferenced' in low or 'makeunique' in low or 'consumeandcreatenew' in low or 'reserveCapacity' in low:return 'Swift Array COW/uniqueness'
 if any(x in low for x in ('memmove','memcpy','memset','malloc','free','alloc','dealloc','arraydestroy')):return 'allocation/memory movement/destruction'
 if 'append' in low or 'array' in low:return 'Array/collection operation'
 return 'other direct child'

def main():
 rawb=RAW.read_bytes(); lines=rawb.decode().splitlines()
 boundary=next(i for i,l in enumerate(lines) if l.startswith('Total number in stack'))
 tree=[r for i,l in enumerate(lines[:boundary],1) if (r:=parse_row(l,i)) is not None]
 kb=get_commit_file(KERNEL_PATH); wb=get_commit_file(WORLD_PATH)
 if sha(kb)!=KERNEL_SHA or sha(wb)!=WORLD_SHA:raise SystemExit('frozen source SHA mismatch; refuse line attribution')
 klines=kb.decode().splitlines(); wlines=wb.decode().splitlines()
 # Identify the symbol's whole top-of-stack count from Apple's separate collapsed table.
 top_start=next(i for i,l in enumerate(lines) if l.startswith('Sort by top of stack, same collapsed'))
 target_top=None
 for line in lines[top_start+1:]:
  if TARGET.rstrip('(') in line:
   m=re.search(r'\s(\d+)\s*$',line)
   if m:target_top=int(m.group(1));break
 if target_top is None:raise SystemExit('method not found in Apple top-of-stack table')
 frames=[];stack=[]
 for i,r in enumerate(tree):
  while stack and stack[-1]['indent']>=r['indent']:stack.pop()
  if TARGET in r['symbol']:
   nested=any(TARGET in p['symbol'] for p in stack)
   children=[]
   for c in tree[i+1:]:
    if c['indent']<=r['indent']:break
    if c['indent']==r['indent']+2:children.append(c)
   frames.append({'row':r,'nested':nested,'ancestors':[x['symbol'] for x in stack[-4:]],'children':children})
  stack.append(r)
 roots=[f for f in frames if not f['nested']]
 nested=[f for f in frames if f['nested']]
 # Exclusive function-top samples are terminal matching frames, reconciled to Apple table.
 top=Counter(); top_raw=defaultdict(list); unknown=0
 for i,r in enumerate(tree):
  if TARGET not in r['symbol']:continue
  if i+1<len(tree) and tree[i+1]['indent']>r['indent']:continue
  if r['source_line'] is None:unknown+=r['samples']
  else:top[r['source_line']]+=r['samples'];top_raw[r['source_line']].append(r['raw_line'])
 leaf_count=sum(top.values())+unknown

 def direct(nodes):
  rows=[];cats=Counter()
  for f in nodes:
   r=f['row']
   for c in f['children']:
    cat=bucket(c['symbol']);cats[cat]+=c['samples']
    rows.append({'parent_raw_line':r['raw_line'],'parent_samples':r['samples'],'parent_source_line':r['source_line'],
      'child_raw_line':c['raw_line'],'child_samples':c['samples'],'child_symbol':c['symbol'],'category':cat,
      'raw_stack_context':f['ancestors']+[r['symbol'],c['symbol']]})
  return rows,dict(cats)
 root_children,root_cat=direct(roots);nested_children,nested_cat=direct(nested)
 source_groups=[]
 for ln,n in sorted(top.items()):source_groups.append({'line':ln,'samples':n,'code':klines[ln-1].strip(),'raw_tree_lines':top_raw[ln]})
 # Group source-line self samples by the user-requested work categories, without merging line samples across inclusive child frames.
 def role(ln,code):
  if 3042<=ln<=3047:return 'per-kernel DOF-sized array initialization'
  if ln in (3123,3124,3184,3186,3188):return 'energy-row array append'
  if 3049<=ln<=3053 or 3102<=ln<=3113:return 'energy-row/Jacobian array construction'
  if 3061<=ln<=3091 or 3115<=ln<=3122 or 3250<=ln<=3258 or 3334<=ln<=3339:return 'gradient/baseGradient/baseDiagonal assembly'
  if 3143<=ln<=3216:return 'triangle material evaluation/rows'
  if 3238<=ln<=3261:return 'shared-cavity area path'
  if 3316<=ln<=3347:return 'boundary-integrated contact assembly'
  return 'other'
 role_counts=Counter()
 for x in source_groups:role_counts[role(x['line'],x['code'])]+=x['samples']
 ev=[json.loads(x) for x in EVENTS.read_text().splitlines() if x.strip()]
 by=defaultdict(list)
 for e in ev:by[e['event']].append(e)
 launch=by['app.launch'][0]; ping=[e for e in by['ipc'] if e['request'].get('command')=='ping']
 if launch.get('pid')!=12280 or launch.get('environmentWhitelist',{}).get('BALLOON_WORLD2_COHORT_ASSEMBLY')!='1':raise SystemExit('launch PID/mode mismatch')
 if not ping or not all(e.get('response',{}).get('result',{}).get('world2CohortAssemblyParallelism') is True for e in ping):raise SystemExit('ping does not confirm mode enabled')
 if by['app.exit'][0].get('returncode')!=0 or by['collection.complete'][0].get('success') is not True:raise SystemExit('profile run/owned app failed')
 restored={e['key']:e['sha256'] for e in by['input.restored']}
 if restored!={'world':WORLD_INPUT,'settings':SETTINGS_INPUT}:raise SystemExit('original inputs not restored exactly')
 # The method is invoked on each body's Kernel during per-island solving; this source has no all-world shared gradient allocation here.
 out={'schema':'global-energy-assembly-profile-analysis-v1',
  'provenance':{'raw_sha256':sha(rawb),'events_sha256':sha(EVENTS.read_bytes()),'profile_pid':launch['pid'],
   'package_revision':REV,'kernel_commit_sha256':KERNEL_SHA,'world_commit_sha256':WORLD_SHA,
   'profile_duration_seconds':3,'sample_interval_ms':1},
  'integrity':{'cohort_assembly_environment':'1','ping_mode_on':True,'owned_app_exit':0,'collection_success':True,
   'restored_inputs_sha256':restored},
  'exclusive_top_samples':{'apple_collapsed_method_count':target_top,'call_tree_terminal_method_frame_samples':leaf_count,'apple_vs_tree_difference':leaf_count-target_top,'source_line_count_exactly_reconciles':leaf_count==target_top,'unmapped_or_compiler_generated_leaf_samples':unknown,'source_lines':source_groups,
   'self_sample_sums_by_work_category':dict(role_counts)},
  'direct_child_frames':{'outermost_method_frame_nodes':len(roots),'rows':root_children,'category_sample_sums':root_cat,
   'nested_same_method_frame_nodes':len(nested),'nested_rows':nested_children,'nested_category_sample_sums':nested_cat,
   'count_semantics':'stack samples in each direct child frame, not calls or elapsed milliseconds; outer and nested rows are never summed together.'},
  'all_body_dof_array_assessment':{'frozen_method_initializes_gradient_baseGradient_baseDiagonal_and_dragOffDiagonal_using_this_kernel_call_dofCount':True,
   'shared_cavity_path_allocates_an_additional_dofCount_gradient':True,
   'world_call_site':'World.solveIsland calls this method on each body Kernel for that island; layout/global island DOF mapping is passed to the call.',
   'profile_evidence_for_shared_all_body_zero_fill_or_merge_hotspot':'not established by this method profile; per-call zero-filled arrays are local to this Kernel invocation, and no shared cross-body gradient merge is visible in this method body.'},
  'source_line_window':{'kernel_method_start':3016,'kernel_method_end':3360,'world_solve_island_call_line_at_revision_8730537':2781,
   'warning':'These are lines from frozen revision 8730537 only. Current modified Sources line numbers do not map this older sample.'}}
 OUT.write_text(json.dumps(out,indent=2,ensure_ascii=False)+'\n')
 print(json.dumps({'apple_top':target_top,'self_line_groups':{str(x['line']):x['samples'] for x in source_groups},'roles':dict(role_counts),
  'outer_child_categories':root_cat,'nested_nodes':len(nested),'frames':len(roots)},indent=2,ensure_ascii=False))
if __name__=='__main__':main()
