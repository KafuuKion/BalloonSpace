#!/usr/bin/env python3
"""newton-budget implementation NB-I1: value-by-value comparison of the frame records of two labels over the 32 dynamics
(the rule of ../phase3-integration-acd-2026-09-24/dynamics/compare-results.py: floats bit for bit through their JSON
text, run-identifying and timing keys skipped: sourceCommit, taskID, startedAt, commit, parameters.commit, every key with
"cpu", "wall", "seconds" in P-STRUCT profile timing, instructions and cycles).
Usage: framecompare.py <reference label> <candidate label> [--summary]  (results/<label>/<run>.ndjson)"""
import glob, json, os, sys

R = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-impl", "results")
SKIP = {'sourceCommit', 'taskID', 'startedAt', 'commit', 'instructions', 'cycles'}

def skipped(key):
    k = key.lower()
    return key in SKIP or 'cpu' in k or 'wall' in k or k.endswith('ns') and 'time' in k

def walk(a, b, path, out):
    if isinstance(a, dict) and isinstance(b, dict):
        for k in a:
            if skipped(k): continue
            if k in b: walk(a[k], b[k], path + '.' + k, out)
            else: out['onlyReference'].add(k)
        for k in b:
            if k not in a and not skipped(k): out['onlyCandidate'].add(k)
    elif isinstance(a, list) and isinstance(b, list) and len(a) == len(b):
        for i, (x, y) in enumerate(zip(a, b)): walk(x, y, '%s[%d]' % (path, i), out)
    else:
        out['compared'] += 1
        if json.dumps(a) != json.dumps(b):
            out['mismatch'] += 1
            if out['first'] is None: out['first'] = (path, a, b)

ref, cand = sys.argv[1], sys.argv[2]
same = 0
runs = sorted(os.path.basename(p)[:-len('.ndjson')] for p in glob.glob(f'{R}/{ref}/*.ndjson') if not p.endswith('.census.ndjson'))
for run in runs:
    r = [json.loads(l) for l in open(f'{R}/{ref}/{run}.ndjson')]
    c = [json.loads(l) for l in open(f'{R}/{cand}/{run}.ndjson')]
    out = {'compared': 0, 'mismatch': 0, 'first': None, 'onlyReference': set(), 'onlyCandidate': set()}
    for n, (x, y) in enumerate(zip(r, c)):
        walk(x, y, 'line%d' % (n + 1), out)
    identical = out['mismatch'] == 0 and len(r) == len(c) and not out['onlyReference'] and not out['onlyCandidate']
    same += identical
    first = '' if out['first'] is None else ' (first %s: %s vs %s)' % (out['first'][0], json.dumps(out['first'][1])[:60], json.dumps(out['first'][2])[:60])
    print('%s %s: lines %d/%d, values %d, mismatches %d%s%s' % (
        'SAME' if identical else 'DIFF', run, len(r), len(c), out['compared'], out['mismatch'], first,
        '' if not (out['onlyReference'] or out['onlyCandidate']) else ' keys only in %s %s / %s %s' % (ref, sorted(out['onlyReference']), cand, sorted(out['onlyCandidate']))))
print(f'{ref} vs {cand}: {same}/{len(runs)} runs identical')
