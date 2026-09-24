#!/usr/bin/env python3
"""Compares ndjson results value by value: usage compare-results.py <label> <reference> <candidate> [...].
Lines are paired in order; for each pair the keys present in both are compared exactly (floats bit for bit through their
JSON text), except the run-identifying and timing keys (sourceCommit, taskID, startedAt, cpuSeconds, meanCPU*, *CPU*ms).
Prints per run the line counts, the compared values, the mismatching values with the first mismatch, and the keys present
on one side only."""
import json, sys

SKIP = {'sourceCommit', 'taskID', 'startedAt', 'cpuSeconds'}

def skipped(key):
    return key in SKIP or 'cpu' in key.lower()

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

args = sys.argv[1:]
for i in range(0, len(args), 3):
    label, ref, cand = args[i:i + 3]
    r = [json.loads(l) for l in open(ref)]
    c = [json.loads(l) for l in open(cand)]
    out = {'compared': 0, 'mismatch': 0, 'first': None, 'onlyReference': set(), 'onlyCandidate': set()}
    for n, (x, y) in enumerate(zip(r, c)):
        walk(x, y, 'line%d' % (n + 1), out)
    print('%s: lines %d/%d, values compared %d, mismatches %d%s, keys only in reference %s, only in candidate %s' % (
        label, len(r), len(c), out['compared'], out['mismatch'],
        '' if out['first'] is None else ' (first %s: %s vs %s)' % out['first'],
        sorted(out['onlyReference']) or '-', sorted(out['onlyCandidate']) or '-'))
