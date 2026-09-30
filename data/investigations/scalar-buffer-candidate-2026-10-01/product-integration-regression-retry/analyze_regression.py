#!/usr/bin/env python3
"""Reproduce offline audit of the captured product integration regression logs."""
from pathlib import Path
from datetime import datetime, timezone
import csv, hashlib, json, re, statistics, subprocess

HERE = Path(__file__).resolve().parent
FILES = [
    'run-summary.json', 'inputs.json', 'source-hashes-after.json', 'retry-provenance.json',
    'build.stdout.log', 'build.stderr.log',
    'full-slow-nine-workers.stdout.log', 'full-slow-nine-workers.stderr.log',
    'shared-screen-serial.stdout.log', 'shared-screen-serial.stderr.log',
    'buffer-independent-collision-benchmark-exclusive.stdout.log',
    'buffer-independent-collision-benchmark-exclusive.stderr.log',
]
def sha(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def median(xs): return statistics.median(xs)
def stats(rows, a, b):
    va=[r[a] for r in rows]; vb=[r[b] for r in rows]
    ratios=[r[b]/r[a] for r in rows]
    return {'n':len(rows),'reference_total_s':sum(va),'buffer_total_s':sum(vb),
            'reference_median_s':median(va),'buffer_median_s':median(vb),
            'paired_buffer_over_reference_median':median(ratios),
            'paired_buffer_over_reference_mean':statistics.fmean(ratios),
            'paired_buffer_faster_count':sum(y<x for x,y in zip(va,vb)),
            'paired_buffer_slower_count':sum(y>x for x,y in zip(va,vb)),
            'paired_equal_count':sum(y==x for x,y in zip(va,vb))}
def main():
    summary=json.loads((HERE/'run-summary.json').read_text())
    before=json.loads((HERE/'inputs.json').read_text())
    after=json.loads((HERE/'source-hashes-after.json').read_text())
    retry=json.loads((HERE/'retry-provenance.json').read_text())
    assert len(before['source_sha256'])==254
    assert before['head']==summary['head'] and before['head']==summary['requested_environment']['BALLOON_TEST_REVISION']
    assert before['source_sha256']==after
    assert summary['source_drift'] is False and summary['head_drift'] is False
    current_head=subprocess.run(['git','rev-parse','HEAD'],cwd=HERE.parents[3],capture_output=True,text=True,check=True).stdout.strip()
    current_hashes={p:sha(HERE.parents[3]/p) for p in before['source_sha256']}
    current_mismatches=[p for p,h in before['source_sha256'].items() if current_hashes[p]!=h]
    assert len(current_mismatches)==1 and current_mismatches[0]=='packaging/Info.plist'
    committed_info=subprocess.run(['git','show',f"{summary['head']}:packaging/Info.plist"],cwd=HERE.parents[3],capture_output=True,check=True).stdout.decode()
    current_info=(HERE.parents[3]/'packaging/Info.plist').read_text()
    assert '<string>4</string>' in committed_info and '<string>5</string>' in current_info
    assert len(summary['stages'])==4 and all(x['exit_code']==0 for x in summary['stages'])
    stages={s['name']:{'exit_code':s['exit_code'],'wall_s':s['wall_s'],'started_at_utc':s['started_at_utc'],'finished_at_utc':s['finished_at_utc']} for s in summary['stages']}
    nine=(HERE/'full-slow-nine-workers.stdout.log').read_text(errors='replace')
    dispatch=[]
    for line in nine.splitlines():
        m=re.match(r'^\[(\d+)/(\d+)\] Testing (.+)$',line)
        if m: dispatch.append({'index':int(m.group(1)),'total':int(m.group(2)),'test':m.group(3)})
    assert len(dispatch)==1154 and all(x['total']==1154 for x in dispatch)
    assert [x['index'] for x in dispatch]==list(range(1,1155))
    products=[x['test'] for x in dispatch if 'SparseBufferProductPipelineTests/' in x['test']]
    assert len(products)==3
    assert not re.search(r'(?m)^(?:Test Case .* (?:failed|skipped)|error:|Executed .* with [1-9][0-9]* failures)',nine)
    serial=(HERE/'shared-screen-serial.stdout.log').read_text(errors='replace')
    case_pass=len(re.findall(r"^Test Case .* passed ",serial,re.M))
    case_skip=len(re.findall(r"^Test Case .* skipped ",serial,re.M))
    case_fail=len(re.findall(r"^Test Case .* failed(?: |$)",serial,re.M))
    agg=re.findall(r"^\s*Executed (\d+) tests, with (\d+) test skipped and (\d+) failures",serial,re.M)
    assert (case_pass,case_skip,case_fail)==(37,1,0)
    assert agg and tuple(map(int,agg[-1]))==(38,1,0)
    bench=(HERE/'buffer-independent-collision-benchmark-exclusive.stdout.log').read_text(errors='replace')
    independent=[]; fourmesh=[]
    for line in bench.splitlines():
        if line.startswith('sparse-buffer-independent4-nil,'):
            c=next(csv.reader([line])); independent.append({'index':int(c[1]),'order':c[2],'reference_s':float(c[3]),'buffer_s':float(c[4])})
        elif line.startswith('sparse-buffer-fourmesh-nil-timing,'):
            c=next(csv.reader([line])); fourmesh.append({'index':int(c[1]),'order':c[2],'reference_s':float(c[3]),'buffer_s':float(c[4]),'reference_bodies':int(c[5]),'buffer_bodies':int(c[6])})
    assert len(independent)==120 and len(fourmesh)==32
    assert [r['index'] for r in independent]==list(range(120))
    assert [r['index'] for r in fourmesh]==list(range(32))
    assert all(r['reference_bodies']==r['buffer_bodies']==4 for r in fourmesh)
    assert 'sparse-buffer-independent4-nil-total,120,' in bench
    assert 'sparse-buffer-fourmesh-nil-maximumSolvedBodyCount,4' in bench
    independent_total=next(csv.reader(line for line in bench.splitlines() if line.startswith('sparse-buffer-independent4-nil-total,')))
    assert float(independent_total[2])==sum(r['reference_s'] for r in independent)
    assert float(independent_total[3])==sum(r['buffer_s'] for r in independent)
    btest=(HERE/'buffer-independent-collision-benchmark-exclusive.stdout.log').read_text(errors='replace')
    bt_pass=len(re.findall(r'^Test Case .* passed \([0-9.]+ seconds\)\.$',btest,re.M))
    bt_fail=len(re.findall(r'^Test Case .* failed(?: |$)',btest,re.M))
    bt_skip=len(re.findall(r'^Test Case .* skipped(?: |$)',btest,re.M))
    assert (bt_pass,bt_skip,bt_fail)==(2,0,0)
    out={'schema':'product-integration-regression-audit-v1',
         'run':{'head':summary['head'],'started_at_utc':summary['started_at_utc'],'finished_at_utc':summary['finished_at_utc'],
                'analysis_generated_at_utc':datetime.now(timezone.utc).isoformat(),
                'runner_sha256':summary['runner_sha256'],'input_file_count':len(before['source_sha256']),
                'source_hashes_match_after':True,'head_drift':False,'source_drift':False,
                'current_workspace_check':{'current_head':current_head,'test_head_unchanged':current_head==summary['head'],
                  'current_input_sha_mismatches':[{'path':p,'input_test_sha256':before['source_sha256'][p],
                    'immediately_after_test_sha256':after[p],'current_sha256':current_hashes[p]} for p in current_mismatches],
                  'mismatch_interpretation':'Only packaging/Info.plist differs now. The recorded test inputs and post-run hashes match each other; the test HEAD contains CFBundleVersion 4 and the current file has CFBundleVersion 5. This is a later package metadata edit, not test-time source drift. The other 253 captured inputs still match.'},
                'requested_environment':summary['requested_environment'],
                'retry_history':retry,
                'prior_sandbox_failure_excluded':retry['original_build_exit']==1 and retry['source_or_tests_changed_for_failure'] is False,
                'stage_results':stages,'all_four_stages_exit_zero':True},
         'nine_worker_stage':{'exit_code':stages['full-slow-nine-workers']['exit_code'],'dispatch_entries':len(dispatch),
                'dispatch_index_range':[1,1154],'dispatch_is_progress_not_per_test_result':True,
                'swift_testing_product_pipeline_entries':products,'test_failure_lines_observed':0,
                'interpretation':'SwiftPM dispatched/listed 1154 tests and the stage exited zero. This captured parallel log is not a per-test PASS report; no per-test PASS/SKIP/FAIL result lines are present.'},
         'shared_screen_serial':{'selected_test_count':38,'case_pass':case_pass,'case_skip':case_skip,'case_fail':case_fail,
                'all_case_results_reconcile':case_pass+case_skip+case_fail==38,'duration_s':6.001,
                'skip_reason':'VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace requires a non-(0,0) secondary display.'},
         'exclusive_nil_benchmarks':{'stage_exit_code':stages['buffer-independent-collision-benchmark-exclusive']['exit_code'],
                'xctest':{'passed':bt_pass,'skipped':bt_skip,'failed':bt_fail,'case_wall_s':[4.746,2.466]},
                'independent_four_mesh':stats(independent,'reference_s','buffer_s'),
                'four_mesh_collision_chain':stats(fourmesh,'reference_s','buffer_s'),
                'four_mesh_reference_and_buffer_body_count_all_four':True,
                'paired_ratio_definition':'For each captured timing row, buffer_s/reference_s; summarize those per-row ratios. AB/BA is the recorded order. Timing values are benchmark measurements, not app frame rate.'},
         'raw_sha256':{f:sha(HERE/f) for f in FILES}}
    (HERE/'regression-analysis.json').write_text(json.dumps(out,indent=2,ensure_ascii=False)+'\n')
    print(json.dumps({'stages':stages,'nine_dispatch':len(dispatch),'product_pipeline_tests':products,
      'serial':out['shared_screen_serial'],'benchmark_independent':out['exclusive_nil_benchmarks']['independent_four_mesh'],
      'benchmark_collision':out['exclusive_nil_benchmarks']['four_mesh_collision_chain']},indent=2,ensure_ascii=False))
if __name__=='__main__':main()
