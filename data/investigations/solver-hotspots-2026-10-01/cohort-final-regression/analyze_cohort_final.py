#!/usr/bin/env python3
"""Analyze saved final cohort regression logs and cross-check run manifests; no builds/tests."""
import csv
import hashlib
import json
import re
import statistics
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUTPUT = HERE / 'analysis.json'
REPAIR = HERE / 'csv-repair-evidence.json'


def summary(rows):
    ref = [x['referenceSeconds'] for x in rows]
    cand = [x['candidateSeconds'] for x in rows]
    return {'n': len(rows), 'total_reference_s': sum(ref), 'total_candidate_s': sum(cand),
            'total_candidate_over_reference': sum(cand) / sum(ref),
            'median_reference_ms': statistics.median(ref) * 1000,
            'median_candidate_ms': statistics.median(cand) * 1000,
            'median_paired_candidate_over_reference': statistics.median(b/a for a,b in zip(ref,cand,strict=True)),
            'max_reference_ms': max(ref) * 1000, 'max_candidate_ms': max(cand) * 1000}


def parse_benchmark_log(path, expected_independent, expected_collision):
    raw = path.read_bytes(); lines = raw.decode('utf-8').splitlines()
    independent, collision = [], []
    total = None; max_solved = None; excluded = []; broken_candidates=[]
    for no,line in enumerate(lines,1):
        if line.startswith(('cohort-independent4-nil,','cohort-independent4-nil-total,','cohort-fourmesh-nil-timing,','cohort-fourmesh-nil-maximumSolvedBodyCount,')):
            if 'Test Case ' in line or 'Test Suite ' in line:
                broken_candidates.append({'line':no,'text':line})
                raise ValueError(f'Unexpected XCTest insertion into current run CSV at line {no}')
            f=next(csv.reader([line])); kind=f[0]
            if kind=='cohort-independent4-nil':
                if len(f)!=5: raise ValueError(f'line {no}: independent CSV width {len(f)}')
                independent.append({'frame':int(f[1]),'order':f[2],'referenceSeconds':float(f[3]),'candidateSeconds':float(f[4])})
            elif kind=='cohort-independent4-nil-total':
                if len(f)!=4 or total is not None: raise ValueError(f'line {no}: malformed or duplicate total')
                total={'n':int(f[1]),'referenceSeconds':float(f[2]),'candidateSeconds':float(f[3])}
            elif kind=='cohort-fourmesh-nil-timing':
                if len(f)!=7: raise ValueError(f'line {no}: fourmesh CSV width {len(f)}')
                collision.append({'frame':int(f[1]),'order':f[2],'referenceSeconds':float(f[3]),'candidateSeconds':float(f[4]),'referenceSegments':int(f[5]),'candidateSegments':int(f[6])})
            elif kind=='cohort-fourmesh-nil-maximumSolvedBodyCount':
                if len(f)!=2 or max_solved is not None: raise ValueError(f'line {no}: malformed or duplicate max solved count')
                max_solved=int(f[1])
        elif line.startswith(('Test Case ','Test Suite ','\t Executed ','[0/1]')) or any(x in line for x in ('Testing Library Version:','Target Platform:','Test run with ','Test run started.')) or not line.strip():
            excluded.append({'line':no,'text':line})
        else:
            raise ValueError(f'line {no}: unclassified benchmark output: {line!r}')
    if len(independent)!=expected_independent or [r['frame'] for r in independent]!=list(range(expected_independent)):
        raise ValueError('independent benchmark row count/frame sequence mismatch')
    if len(collision)!=expected_collision or [r['frame'] for r in collision]!=list(range(expected_collision)):
        raise ValueError('collision benchmark row count/frame sequence mismatch')
    for rows in (independent,collision):
        for r in rows:
            if r['order'] != ('AB' if r['frame']%2==0 else 'BA'): raise ValueError(f"bad AB/BA order at {r['frame']}")
            if r['referenceSeconds']<=0 or r['candidateSeconds']<=0: raise ValueError('nonpositive timing')
    if total != {'n':expected_independent,'referenceSeconds':sum(r['referenceSeconds'] for r in independent),'candidateSeconds':sum(r['candidateSeconds'] for r in independent)}:
        raise ValueError('printed independent totals differ from parsed rows')
    if any((r['referenceSegments'],r['candidateSegments'])!=(4,4) for r in collision): raise ValueError('segment counts differ from 4/4')
    if max_solved!=4: raise ValueError('maximum solved body count differs from 4')
    return {'path':str(path),'sha256':hashlib.sha256(raw).hexdigest(),'source_line_count':len(lines),
            'independent':{'rows':len(independent),'all':summary(independent),'AB':summary([r for r in independent if r['order']=='AB']),'BA':summary([r for r in independent if r['order']=='BA'])},
            'fourmesh_32_steps':{'rows':len(collision),'all':summary(collision),'AB':summary([r for r in collision if r['order']=='AB']),'BA':summary([r for r in collision if r['order']=='BA']),'segment_counts_all_4':True,'maximum_solved_body_count':max_solved},
            'verified_xctest_status_lines':excluded,'embedded_csv_xctest_repairs':broken_candidates}


def main():
    run=json.loads((HERE/'run-summary.json').read_text())
    inputs=json.loads((HERE/'inputs.json').read_text())
    after=json.loads((HERE/'source-hashes-after.json').read_text())
    stages={s['name']:s for s in run['stages']}
    required=['build','full-slow-nine-workers','shared-screen-serial','cohort-independent-collision-benchmark-exclusive']
    if [s['name'] for s in run['stages']]!=required: raise ValueError('stage order differs from recorded contract')
    if any(s['exit_code']!=0 for s in run['stages']) or not run['passed']: raise ValueError('one or more recorded stages did not pass')
    if inputs['head']!=run['head'] or run['head_drift'] or run['source_drift'] or inputs['source_sha256']!=after:
        raise ValueError('recorded HEAD/source hash drift or mismatch')
    full=stages['full-slow-nine-workers']; args=full['argv']
    if args[args.index('--num-workers')+1]!='9': raise ValueError('full test stage was not nine workers')
    scheduled=[]
    for line in (HERE/'full-slow-nine-workers.stdout.log').read_text().splitlines():
        m=re.match(r'^\[(\d+)/(\d+)\] Testing (.+)$',line)
        if m: scheduled.append((int(m[1]),int(m[2]),m[3]))
    if len(scheduled)!=1131 or [x[0] for x in scheduled]!=list(range(1,1132)) or any(x[1]!=1131 for x in scheduled):
        raise ValueError('full stage test dispatch list is incomplete or out of sequence')
    skip_flags=[]
    for i,arg in enumerate(args):
        if arg=='--skip': skip_flags.append(args[i+1])
    screen_path=HERE/'shared-screen-serial.stdout.log'
    screen=screen_path.read_text().splitlines()
    passed_lines=[x for x in screen if re.match(r"^Test Case .* passed \([0-9.]+ seconds\)\.$",x)]
    skipped_lines=[x for x in screen if re.match(r"^Test Case .* skipped \([0-9.]+ seconds\)\.$",x)]
    failed_lines=[x for x in screen if 'Test Case ' in x and ' failed ' in x]
    executed=[x for x in screen if re.match(r'^\s*Executed 38 tests, with 1 test skipped and 0 failures',x)]
    if (len(passed_lines),len(skipped_lines),len(failed_lines),len(executed))!=(37,1,0,2):
        raise ValueError(f'screen serial result unexpected: pass={len(passed_lines)}, skip={len(skipped_lines)}, fail={len(failed_lines)}, totals={len(executed)}')
    benchmark=parse_benchmark_log(HERE/'cohort-independent-collision-benchmark-exclusive.stdout.log',120,32)
    bench_text=(HERE/'cohort-independent-collision-benchmark-exclusive.stdout.log').read_text()
    bench_passed=[x for x in bench_text.splitlines() if re.match(r"^Test Case .* passed \([0-9.]+ seconds\)\.$",x)]
    if len(bench_passed)!=2 or 'Executed 2 tests, with 0 failures' not in bench_text: raise ValueError('exclusive benchmark XCTest results are not 2/2 pass')
    all_input_sha=json.dumps(inputs['source_sha256'],sort_keys=True,separators=(',',':')).encode()
    all_after_sha=json.dumps(after,sort_keys=True,separators=(',',':')).encode()
    result={
      'run_head':run['head'],'run_started_utc':run['started_at_utc'],'run_finished_utc':run['finished_at_utc'],
      'run_exit_codes':{name:s['exit_code'] for name,s in stages.items()},
      'source_hash_entry_count':len(inputs['source_sha256']),'source_hashes_equal':inputs['source_sha256']==after,
      'inputs_manifest_sha256':hashlib.sha256((HERE/'inputs.json').read_bytes()).hexdigest(),
      'source_hashes_after_file_sha256':hashlib.sha256((HERE/'source-hashes-after.json').read_bytes()).hexdigest(),
      'source_hash_map_sha256':hashlib.sha256(all_input_sha).hexdigest(),'after_source_hash_map_sha256':hashlib.sha256(all_after_sha).hexdigest(),
      'head_drift':run['head_drift'],'source_drift':run['source_drift'],
      'stages':{name:{'wall_s':s['wall_s'],'argv':s['argv']} for name,s in stages.items()},
      'full_slow_nine_worker_test_dispatch':{'workers':9,'scheduled_test_count':len(scheduled),'sequence_complete':True,'exit_code':full['exit_code'],'skipped_suites_deferred_to_screen_serial':skip_flags,'per_test_xctest_outcomes_present_in_raw_parallel_log':False},
      'shared_screen_serial':{'started_test_case_results_passed':len(passed_lines),'skipped':len(skipped_lines),'failed':len(failed_lines),'xctest_executed_summary_repetitions':len(executed),'exit_code':stages['shared-screen-serial']['exit_code'],'skip_evidence':skipped_lines},
      'exclusive_cohort_benchmarks':{'passed_test_cases':len(bench_passed),'failed':0,'exit_code':stages['cohort-independent-collision-benchmark-exclusive']['exit_code'],'independent_four_mesh':benchmark['independent'],'four_mesh_32_steps':benchmark['fourmesh_32_steps']},
      'csv_integrity':{'final_run_embedded_xctest_breaks':0,'final_run_benchmark_log':benchmark['path'],'older_long_product_run_repair_record':'../cohort-long-product-trajectory/paired-timing-repair-evidence.json'},
      'interpretation_limits':['Benchmark step timings are not native App frame rates or optical FPS.','Observer callback or publication counts do not measure CPU occupancy.','The paired timings are descriptive and do not by themselves establish causal performance benefit.']
    }
    OUTPUT.write_text(json.dumps(result,indent=2,ensure_ascii=False)+'\n')
    REPAIR.write_text(json.dumps({'final_regression_log_sha256':benchmark['sha256'],'final_regression_embedded_xctest_repairs':[],
      'final_regression_log_line_count':benchmark['source_line_count'],'older_long_product_run_repair_evidence_path':result['csv_integrity']['older_long_product_run_repair_record'],
      'note':'本次final-regression独占benchmark输出的CSV连续完整；XCTest插入CSV中断发生在此前cohort-long-product-trajectory日志，按独立重分析脚本留存原行和重建证据。'},indent=2,ensure_ascii=False)+'\n')
    print(json.dumps({'scheduled_nine_worker_tests':len(scheduled),'screen_serial':result['shared_screen_serial'],'independent':benchmark['independent']['all'],'fourmesh32':benchmark['fourmesh_32_steps']['all'],'drift':{'head':run['head_drift'],'source':run['source_drift']}},indent=2,ensure_ascii=False))

if __name__=='__main__': main()
