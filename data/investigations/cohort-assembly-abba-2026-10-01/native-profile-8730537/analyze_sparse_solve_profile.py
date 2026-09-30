#!/usr/bin/env python3
"""Offline parser for one Apple sample(1 ms) profile; never launches or contacts the app."""
from collections import Counter, defaultdict
from pathlib import Path
import hashlib, json, re, subprocess

HERE = Path(__file__).resolve().parent
RAW = HERE / 'raw.txt'
EVENTS = HERE / 'events.ndjson'
SOURCE = Path(__file__).resolve().parents[4] / 'Sources/BalloonWorld2/Kernel.swift'
OUT = HERE / 'sparse-solve-profile-analysis.json'
EXPECTED_SOURCE = 'e03d88aa7beff2587ed532d50dcfc4ee9d187e0106a859337e436e26e656f743'
EXPECTED_HEAD = '8730537'
EXPECTED_PID = 12280
EXPECTED_INPUTS = {
    'world': '796e90e78701daddad9533c704ed1eab981fb18ac7db3d8c2808f23451891f51',
    'settings': 'ec65f86735e7d3109b353912f52193c84ce5383216bc9b84854ccab20f32a3c1',
}
TARGET = 'static Kernel.solveSparsePositiveDefinite('
ROW = re.compile(r'^([ +!:|]*)(\d+) (.*?)  \(in ')
SOURCE_LOC = re.compile(r'Kernel\.swift:(\d+)')


def sha(data): return hashlib.sha256(data).hexdigest()
def parse_row(line, n):
    m = ROW.match(line)
    if not m: return None
    src = SOURCE_LOC.search(line)
    return {'raw_line': n, 'indent': len(m.group(1)), 'samples': int(m.group(2)),
            'symbol': m.group(3), 'source_line': int(src.group(1)) if src else None,
            'raw': line}
def bucket(symbol):
    s = symbol.lower()
    if 'sparsefactor(' in s: return 'SparseFactor'
    if 'sparsesolve(' in s: return 'SparseSolve'
    if 'completeschursolve' in s: return 'completeSchurSolve'
    if 'uniquelyreferenced' in s or 'makeunique' in s or 'reserveCapacity' in s or 'consumeandcreatenew' in s: return 'Swift Array COW / uniqueness'
    if 'swift_retain' in s or 'swift_release' in s or 'bridgeobjectretain' in s or 'bridgeobjectrelease' in s or 'refcounts' in s: return 'Swift retain / release'
    if any(x in s for x in ('memmove','memcpy','memset','malloc','free','alloc','dealloc','arraydestroy')): return 'allocation / memory movement / destruction'
    if symbol == TARGET.rstrip('('): return 'nested solveSparsePositiveDefinite (retry path)'
    return 'other direct child'

def main():
    raw_bytes = RAW.read_bytes(); raw_text = raw_bytes.decode('utf-8'); raw_lines = raw_text.splitlines()
    source_bytes = SOURCE.read_bytes()
    if sha(source_bytes) != EXPECTED_SOURCE: raise SystemExit('Kernel.swift SHA changed; refusing to map profile to a different source')
    # This is the actual stack tree only. Apple prints separate recursive and top-of-stack tables afterward.
    try: tree_end = next(i for i,l in enumerate(raw_lines) if l.startswith('Total number in stack'))
    except StopIteration: raise SystemExit('Apple profile has no Total number in stack boundary')
    rows = [r for i,l in enumerate(raw_lines[:tree_end],1) if (r := parse_row(l,i)) is not None]
    events = [json.loads(l) for l in EVENTS.read_text().splitlines() if l.strip()]
    by_event = defaultdict(list)
    for e in events: by_event[e['event']].append(e)
    launch = by_event['app.launch'][0]
    if launch.get('pid') != EXPECTED_PID: raise SystemExit('owned PID differs')
    stage = by_event['stage'][0]
    if stage.get('expectedRevision') != EXPECTED_HEAD or stage.get('version') != '2.1.0' or stage.get('build') != '4':
        raise SystemExit('profile package metadata differs from expected 2.1.0 build4 rev8730537')
    env = launch.get('environmentWhitelist', {})
    if env.get('BALLOON_WORLD2_COHORT_ASSEMBLY') != '1' or env.get('BALLOON_FRAME_CADENCE_DIAGNOSTICS') != '1' or env.get('VECLIB_MAXIMUM_THREADS') != '1':
        raise SystemExit('profile launch environment differs from expected ON / diagnostics / VECLIB=1')
    pings=[e for e in by_event['ipc'] if e.get('request',{}).get('command')=='ping']
    if not pings or not all(e.get('response',{}).get('result',{}).get('world2CohortAssemblyParallelism') is True for e in pings):
        raise SystemExit('ping evidence does not confirm cohort assembly ON')
    if by_event['sample.finish'][0].get('exitCode') != 0 or by_event['collection.complete'][0].get('success') is not True:
        raise SystemExit('sample collection did not succeed')
    if by_event['app.exit'][0].get('pid') != EXPECTED_PID or by_event['app.exit'][0].get('returncode') != 0:
        raise SystemExit('owned app process did not exit 0')
    restored = {e['key']:e['sha256'] for e in by_event['input.restored']}
    if restored != EXPECTED_INPUTS: raise SystemExit('input restoration hashes differ')
    post_exit = {e['key']:e['sha256'] for e in by_event['post-exit.file']}
    if post_exit.get('settings') != EXPECTED_INPUTS['settings'] or post_exit.get('world') == EXPECTED_INPUTS['world']:
        raise SystemExit('post-exit changed-file record unexpected; expected runtime world change then exact restore')
    manifest=json.loads((HERE/'original-manifest.json').read_text())
    for key,want in EXPECTED_INPUTS.items():
        data=(HERE/f'{key}.original.bytes').read_bytes()
        if sha(data)!=want or manifest[key].get('sha256')!=want: raise SystemExit(f'{key} original bytes/manifest mismatch')
    if len(by_event['input.restored']) != 2: raise SystemExit('expected two exact input restoration records')

    # Tree nodes are nested by the fixed-width sample-tree indentation. Track all
    # solve frames, but report outer and nested fallback invocations separately.
    solve_nodes=[]; stack=[]
    for i,r in enumerate(rows):
        while stack and stack[-1]['indent'] >= r['indent']: stack.pop()
        is_target = TARGET in r['symbol']
        ancestors = list(stack)
        if is_target:
            children=[]
            for child in rows[i+1:]:
                if child['indent'] <= r['indent']: break
                if child['indent'] == r['indent'] + 2: children.append(child)
            solve_nodes.append({'root':r,'children':children,
                'nested_retry':any(TARGET in x['symbol'] for x in ancestors),
                'context':[x['symbol'] for x in ancestors[-4:]]})
        stack.append(r)
    root_nodes=[x for x in solve_nodes if not x['nested_retry']]
    nested_nodes=[x for x in solve_nodes if x['nested_retry']]
    def rows_for(nodes):
        child_rows=[]; totals=Counter()
        for item in nodes:
            root=item['root']
            for c in item['children']:
                cat=bucket(c['symbol']); totals[cat]+=c['samples']
                child_rows.append({'parent_raw_line':root['raw_line'],'parent_samples':root['samples'],
                    'parent_source_line':root['source_line'],'child_raw_line':c['raw_line'],
                    'child_samples':c['samples'],'child_symbol':c['symbol'],'child_source_line':c['source_line'],
                    'category':cat,'raw_stack_context':item['context']+[root['symbol'],c['symbol']]})
        return child_rows,dict(totals)
    root_child_rows,root_child_totals=rows_for(root_nodes)
    nested_child_rows,nested_child_totals=rows_for(nested_nodes)
    # Leaf samples under the solver, filtered by symbol family, are a separate nested view.
    # They are not added to direct-child totals and do not establish work or call counts.
    descendant_leaf=Counter(); active=[]
    for idx,r in enumerate(rows):
        while active and active[-1]['indent'] >= r['indent']: active.pop()
        under_solver=any(TARGET in x['symbol'] for x in active)
        has_child=idx+1<len(rows) and rows[idx+1]['indent']>r['indent']
        if under_solver and not has_child:
            low=r['symbol'].lower()
            if any(x in low for x in ('uniquelyreferenced','makeunique','consumeandcreatenew','swift_retain','swift_release','bridgeobjectretain','bridgeobjectrelease','memmove','memcpy','memset','malloc','free','alloc','dealloc','arraydestroy')):
                descendant_leaf[r['symbol']]+=r['samples']
        active.append(r)
    analysis_head=subprocess.run(['git','rev-parse','HEAD'],cwd=HERE.parents[3],check=True,capture_output=True,text=True).stdout.strip()
    top_source=Counter(); top_source_rows=defaultdict(list); top_unknown=0
    # Top-of-stack source grouping includes every terminal target frame, including a nested retry frame.
    for idx,r in enumerate(rows):
        if TARGET not in r['symbol']: continue
        has_child = idx + 1 < len(rows) and rows[idx + 1]['indent'] > r['indent']
        if not has_child:
            ln=r['source_line']
            if ln is None: top_unknown += r['samples']
            else:
                top_source[ln] += r['samples']; top_source_rows[ln].append(r['raw_line'])
    # Apple's top-of-stack table is authoritative for the whole-symbol count. The leaf rows
    # below independently recover source lines and must reconcile to that count.
    table_start=next(i for i,l in enumerate(raw_lines) if l.startswith('Sort by top of stack, same collapsed'))
    table_end=next((i for i in range(table_start+1,len(raw_lines)) if raw_lines[i].startswith('Call graph') or raw_lines[i].startswith('Binary Images')),len(raw_lines))
    top_table_count=None
    for line in raw_lines[table_start+1:table_end]:
        if TARGET.rstrip('(') in line:
            m=re.search(r'\s(\d+)\s*$',line)
            if m: top_table_count=int(m.group(1)); break
    top_leaf_count=sum(top_source.values())+top_unknown
    if top_table_count is None or top_leaf_count != top_table_count:
        raise SystemExit(f'top-of-stack line reconciliation failed: leaf={top_leaf_count}, Apple table={top_table_count}')
    source_lines=source_bytes.decode('utf-8').splitlines()
    top_by_line=[{'line':ln,'samples':n,'code':source_lines[ln-1].strip(),'raw_tree_lines':top_source_rows[ln]} for ln,n in sorted(top_source.items())]
    result={
      'schema':'sparse-solve-profile-analysis-v1',
      'provenance':{'raw_path':str(RAW.resolve()),'raw_sha256':sha(raw_bytes),'raw_bytes':len(raw_bytes),
        'events_sha256':sha(EVENTS.read_bytes()),'kernel_path':str(SOURCE.resolve()),'kernel_sha256':sha(source_bytes),
        'profiled_package_revision':EXPECTED_HEAD,'analysis_checkout_head':analysis_head,'kernel_sha_at_profiled_revision':EXPECTED_SOURCE,'profile_pid':EXPECTED_PID,'profile_duration_seconds':3,'sample_interval_ms':1},
      'run_integrity':{'cohort_assembly_requested':'1','ping_reported_cohort_assembly_on':True,'environment':env,'collection_success':by_event['collection.complete'][0]['success'],
        'owned_pid_exit':by_event['app.exit'][0]['returncode'],'restored_input_sha256':restored,
        'post_exit_records':post_exit,'profile_collection_exit':by_event['sample.finish'][0]['exitCode']},
      'top_of_stack':{'apple_symbol_samples':top_table_count,'leaf_sample_line_sum':top_leaf_count,
        'source_line_groups':top_by_line,'compiler_generated_or_unmapped_leaf_samples':top_unknown,
        'definition':'Top-of-stack sample counts are samples, not function invocation counts or elapsed-wall percentages.'},
      'direct_child_call_tree':{'outermost_solve_frame_count':len(root_nodes),'outermost_direct_child_rows':root_child_rows,
        'outermost_direct_child_category_sample_sums':root_child_totals,'nested_retry_frame_count':len(nested_nodes),
        'nested_retry_direct_child_rows':nested_child_rows,'nested_retry_direct_child_category_sample_sums':nested_child_totals,
        'terminal_descendant_samples_by_allocation_retain_memory_symbol':dict(descendant_leaf),
        'interpretation':'Counts are child-frame samples, not calls. Outer invocation children and recursive fallback children are separated and never summed together; within each profile parent row, sibling child branches are mutually exclusive.'},
      'source_sha_scope':'Kernel.swift SHA must match the profiled executable source snapshot; source mapping uses only lines 3750..3898 for requested solve body.',
    }
    OUT.write_text(json.dumps(result,indent=2,ensure_ascii=False)+'\n')
    print(json.dumps({'top':top_table_count,'top_source_lines':{str(x['line']):x['samples'] for x in top_by_line},'unknown':top_unknown,
      'outer_direct_child_categories':root_child_totals,'nested_retry_categories':nested_child_totals,'child_rows':len(root_child_rows),'roots':len(root_nodes),'nested_retry_frames':len(nested_nodes)},ensure_ascii=False,indent=2))
if __name__=='__main__': main()
