#!/usr/bin/env python3
"""Offline analysis of frozen scalar-buffer isolated-review logs; no Swift/App execution."""
import csv, hashlib, json, math, re, statistics
from collections import Counter
from pathlib import Path

HERE=Path(__file__).resolve().parent
BASE=HERE.parent
SUMMARY=HERE/'run-summary.json'
OUT=HERE/'analysis.json'
REPAIR=HERE/'csv-repair-evidence.json'
REPAIRED=HERE/'reconstructed-timing.csv'
STAGES={
 'build-four-jobs':'build-four-jobs.stdout.log',
 'numerical-nine-workers':'numerical-nine-workers.stdout.log',
 'independent-and-collision32-exclusive':'independent-and-collision32-exclusive.stdout.log',
 'collision600-exclusive':'collision600-exclusive.stdout.log',
}
EXPECTED_TAGS={'independent120':'sparse-buffer-independent4-nil','fourmesh32':'sparse-buffer-fourmesh-nil-timing','fourmesh600':'sparse-buffer-fourmesh-nil-timing'}

def sha(b):return hashlib.sha256(b).hexdigest()
def summary_stats(vals):
 v=[float(x) for x in vals]
 return {'n':len(v),'sum_seconds':sum(v),'median_seconds':statistics.median(v),'mean_seconds':statistics.mean(v),'min_seconds':min(v),'max_seconds':max(v)}
def cv(rows,key):
 a=[float(x[key]) for x in rows]
 b=[float(x['buffered_seconds'])/float(x['reference_seconds']) for x in rows]
 return {'frames':len(rows),'reference':summary_stats(a),'buffered':summary_stats([x['buffered_seconds'] for x in rows]),
  'buffered_to_reference_total_ratio':sum(x['buffered_seconds'] for x in rows)/sum(a),
  'paired_ratio':{'median':statistics.median(b),'mean':statistics.mean(b),'min':min(b),'max':max(b),
    'buffered_faster_frames':sum(r<1 for r in b),'reference_faster_frames':sum(r>1 for r in b),'equal_frames':sum(r==1 for r in b),
    'by_frame':[{'frame':x['frame'],'order':x['order'],'ratio':r} for x,r in zip(rows,b)]},
  'by_order':{order:{'n':sum(x['order']==order for x in rows),
       'median_paired_ratio':statistics.median([r for x,r in zip(rows,b) if x['order']==order]),
       'mean_paired_ratio':statistics.mean([r for x,r in zip(rows,b) if x['order']==order])}
       for order in sorted(set(x['order'] for x in rows))}}

def parse_csv_row(line,expected_fields):
 row=next(csv.reader([line]))
 if len(row)!=expected_fields: raise ValueError(f'expected {expected_fields} CSV fields, got {len(row)}: {line!r}')
 return row

def main():
 run=json.loads(SUMMARY.read_text())
 if run.get('passed') is not True or run.get('input_drift') is not False: raise SystemExit('run summary is not passed or reports input drift')
 runner=BASE/'run_isolated_review.py'
 if sha(runner.read_bytes())!=run['runner_sha256']: raise SystemExit('runner SHA mismatch')
 input_check=[]
 for rel,want in run['inputs'].items():
  path=Path(rel); actual=sha(path.read_bytes())
  input_check.append({'path':rel,'expected_sha256':want,'actual_sha256':actual,'matches':actual==want})
 if any(not x['matches'] for x in input_check): raise SystemExit('one or more frozen inputs drifted')
 stages=[]; log_text={}
 for s in run['stages']:
  name=s['name']; stdout=HERE/STAGES[name]; stderr=HERE/(name+'.stderr.log')
  so=stdout.read_bytes(); se=stderr.read_bytes(); txt=so.decode('utf-8',errors='replace'); log_text[name]=txt
  if s['exit_code']!=0 or s['input_drift'] is not False: raise SystemExit(f'{name}: nonzero exit or drift')
  case_passes=len(re.findall(r"Test Case .*? passed \(",txt))
  executed=[int(x) for x in re.findall(r'Executed (\d+) tests?, with',txt)]
  numerical_cases=len(re.findall(r'^\[\d+/18\] Testing ',txt,re.M)) if name=='numerical-nine-workers' else None
  stages.append({'name':name,'exit_code':s['exit_code'],'wall_seconds':s['wall_s'],'started_at_utc':s['started_at_utc'],
    'finished_at_utc':s['finished_at_utc'],'input_drift':s['input_drift'],'stdout_sha256':sha(so),'stderr_sha256':sha(se),
    'case_pass_lines':case_passes,'xctest_executed_counts':executed,'numbered_numerical_test_cases':numerical_cases,
    'build_complete':('Build complete!' in txt) if name=='build-four-jobs' else None,
    'failure_or_skip_markers':len(re.findall(r'\b(?:failed|XCTSkip|skipped|error:)\b',txt,re.I))})
 # The XCTest runner inserted its passed line into the middle of timing row 566, then resumed the CSV tail later.
 collision_path=HERE/'collision600-exclusive.stdout.log'; lines=collision_path.read_text().splitlines()
 markers=[(i,l) for i,l in enumerate(lines,1) if "Test Case '-[BalloonWorld2Tests.SparseBufferNilObserverBenchmarkTests testFourRealMeshCollisionChainNilObserversWhenRequested]' passed (22.950 seconds)." in l]
 tails=[(i,l) for i,l in enumerate(lines,1) if re.fullmatch(r'335428964,4,4',l)]
 if len(markers)!=1 or len(tails)!=1: raise SystemExit(f'expected one known split and one continuation, markers={len(markers)} tails={len(tails)}')
 marker_line,broken=markers[0]; tail_line,tail=tails[0]
 if not broken.startswith('sparse-buffer-fourmesh-nil-timing,566,AB,0.006418416662199888,0.005991833') or marker_line>=tail_line:
  raise SystemExit('split prefix or physical ordering differs from recorded repair')
 injected="Test Case '-[BalloonWorld2Tests.SparseBufferNilObserverBenchmarkTests testFourRealMeshCollisionChainNilObserversWhenRequested]' passed (22.950 seconds)."
 repaired=broken.split(injected,1)[0]+tail
 parse_csv_row(repaired,7)
 REPAIR.write_text(json.dumps({'source_log':str(collision_path),'source_log_sha256':sha(collision_path.read_bytes()),
   'repair_count':1,'description':'Remove the single complete XCTest passed message inserted inside CSV frame 566, then join the unique immediately later numeric continuation to the incomplete CSV prefix.',
   'prefix_line_number':marker_line,'prefix_line_verbatim':broken,'removed_complete_xctest_text_verbatim':injected,
   'continuation_line_number':tail_line,'continuation_line_verbatim':tail,'reconstructed_row':repaired,
   'reconstructed_fields':next(csv.reader([repaired])),'row_566_expected_fields':7,
   'original_raw_log_unchanged':True,'all_other_timing_rows_preserved':True},indent=2,ensure_ascii=False)+'\n')

 # Extract timing rows, replacing only the verified split line and omitting only its continuation.
 datasets={'independent120':[],'fourmesh32':[],'fourmesh600':[]}; reconstructed_lines=[]
 sources=[('independent-and-collision32-exclusive.stdout.log','independent-and-collision32-exclusive'),('collision600-exclusive.stdout.log','collision600-exclusive')]
 for filename,stage_name in sources:
  src=HERE/filename; src_lines=src.read_text().splitlines()
  skip={tail_line} if filename=='collision600-exclusive.stdout.log' else set()
  replacements={marker_line:repaired} if filename=='collision600-exclusive.stdout.log' else {}
  for n,line in enumerate(src_lines,1):
   if n in skip: continue
   line=replacements.get(n,line)
   if line.startswith('sparse-buffer-independent4-nil,'):
    f=parse_csv_row(line,5); datasets['independent120'].append({'frame':int(f[1]),'order':f[2],'reference_seconds':float(f[3]),'buffered_seconds':float(f[4]),'source_file':filename,'source_line':n})
   elif line.startswith('sparse-buffer-fourmesh-nil-timing,'):
    f=parse_csv_row(line,7); row={'frame':int(f[1]),'order':f[2],'reference_seconds':float(f[3]),'buffered_seconds':float(f[4]),'reference_segments':int(f[5]),'buffered_segments':int(f[6]),'source_file':filename,'source_line':n}
    (datasets['fourmesh600'] if stage_name=='collision600-exclusive' else datasets['fourmesh32']).append(row)
   if line.startswith('sparse-buffer-independent4-nil,') or line.startswith('sparse-buffer-fourmesh-nil-timing,'):
    reconstructed_lines.append(line)
 expected={'independent120':120,'fourmesh32':32,'fourmesh600':600}
 for key,n in expected.items():
  rows=sorted(datasets[key],key=lambda x:x['frame'])
  if len(rows)!=n or [r['frame'] for r in rows]!=list(range(n)): raise SystemExit(f'{key}: row count/index gap')
  if any(r['order']!=('AB' if r['frame']%2==0 else 'BA') for r in rows): raise SystemExit(f'{key}: AB/BA sequence mismatch')
  if any(not math.isfinite(r['reference_seconds']) or not math.isfinite(r['buffered_seconds']) or r['reference_seconds']<=0 or r['buffered_seconds']<=0 for r in rows): raise SystemExit(f'{key}: invalid timing value')
  if key!='independent120' and any((r['reference_segments'],r['buffered_segments'])!=(4,4) for r in rows): raise SystemExit(f'{key}: segment counts diverged from expected')
  datasets[key]=rows
 REPAIRED.write_text('\n'.join(reconstructed_lines)+'\n')
 summaries={k:cv(v,'reference_seconds') for k,v in datasets.items()}
 rows600=datasets['fourmesh600']; summaries['fourmesh600']['first32']=cv(rows600[:32],'reference_seconds');summaries['fourmesh600']['last568']=cv(rows600[32:],'reference_seconds')
 all_bench_lines=[]
 for name in ['independent-and-collision32-exclusive','collision600-exclusive']:
  txt=log_text[name]
  for tag in ('sparse-buffer-independent4-nil,','sparse-buffer-fourmesh-nil-timing,'):
   all_bench_lines += [l for l in txt.splitlines() if l.startswith(tag)]
 # Exact single corruption is the only malformed CSV-shaped output line in raw timing-bearing logs.
 bad=[l for l in all_bench_lines if ('Test Case ' in l) or l=='335428964,4,4']
 if len(bad)!=1: raise SystemExit(f'expected exactly one benchmark row with inserted XCTest text, got {len(bad)}')
 pass_counts={'numerical_nine_workers':stages[1]['numbered_numerical_test_cases'],
  'independent_plus_fourmesh32':stages[2]['case_pass_lines'],'fourmesh600':stages[3]['case_pass_lines']}
 if pass_counts!={'numerical_nine_workers':18,'independent_plus_fourmesh32':2,'fourmesh600':1}: raise SystemExit(f'PASS count mismatch: {pass_counts}')
 result={'schema':'scalar-buffer-isolated-review-analysis-v1','run_success':run['passed'],'production_applied':run['production_applied'],
  'runner_sha256':run['runner_sha256'],'run_summary_started_at_utc':run['started_at_utc'],'run_summary_finished_at_utc':run['finished_at_utc'],
  'frozen_input_count':len(run['inputs']),'frozen_inputs_match_current':all(x['matches'] for x in input_check),'frozen_inputs':input_check,
  'stages':stages,'actual_test_case_pass_counts':pass_counts,'skip_count':0,'failure_count':0,
  'csv_repair':{'count':1,'repair_evidence_file':str(REPAIR),'reconstructed_csv_file':str(REPAIRED),'only_split_row':'fourmesh600 frame566','raw_logs_modified':False},
  'benchmarks':summaries,
  'per_frame_data':datasets,
  'interpretation_limits':['AB/BA preserves pair order alternation; per-frame ratios are descriptive timing comparisons, not randomized statistical inference.',
   'A full-trajectory total ratio does not establish causality or stable product speed benefit; frame-to-frame and order effects remain.',
   'The four-mesh timings are isolated release-mode step measurements with nil observers, not App frame rate or interactive feel.',
   'All test equality assertions and configured four-body checks are test evidence, not user-facing acceptance.']}
 OUT.write_text(json.dumps(result,indent=2,ensure_ascii=False)+'\n')
 print(json.dumps({'passes':pass_counts,'summary':{k:{'frames':v['frames'],'ref_sum':v['reference']['sum_seconds'],'buf_sum':v['buffered']['sum_seconds'],'total_ratio':v['buffered_to_reference_total_ratio'],'ref_median':v['reference']['median_seconds'],'buf_median':v['buffered']['median_seconds'],'paired_median':v['paired_ratio']['median']} for k,v in summaries.items()},'repair':json.loads(REPAIR.read_text())['reconstructed_row']},indent=2,ensure_ascii=False))
if __name__=='__main__':main()
