#!/usr/bin/env python3
"""Strictly reconstruct and recompute the paired cohort timing report from frozen raw logs."""
import csv
import hashlib
import json
import re
import statistics
from pathlib import Path

HERE = Path(__file__).resolve().parent
LOG = HERE / 'cohort-nil-benchmark-exclusive.stdout.log'
NDJSON_DIR = HERE / 'schur-fourmesh-data'
OUTPUT = HERE / 'paired-timing-analysis-recomputed.json'
EVIDENCE = HERE / 'paired-timing-repair-evidence.json'
LIMITS = 'Same executable with AB/BA order, physics-only timing with diagnostics none and nil observers. No App display or optical FPS. Record input/root runner source hashes and passed test result separately.'


def summarize(rows):
    ref = [row['referenceSeconds'] for row in rows]
    cand = [row['candidateSeconds'] for row in rows]
    return {
        'n': len(rows),
        'total_reference_s': sum(ref),
        'total_candidate_s': sum(cand),
        'total_ratio': sum(cand) / sum(ref),
        'median_reference_ms': statistics.median(ref) * 1000,
        'median_candidate_ms': statistics.median(cand) * 1000,
        'median_paired_ratio': statistics.median(y / x for x, y in zip(ref, cand, strict=True)),
        'max_reference_ms': max(ref) * 1000,
        'max_candidate_ms': max(cand) * 1000,
    }


def xctest_line(line):
    return line.startswith(("Test Case ", "Test Suite ", "\t Executed "))


def reconstruct_log(path):
    raw = path.read_bytes()
    lines = raw.decode('utf-8').splitlines()
    logical = []
    repair = None
    repairs = []
    excluded = []
    for number, line in enumerate(lines, 1):
        if repair is not None:
            # The single observed interruption consists of the complete passed test line,
            # two suite summaries, and their three exact XCTest count lines.
            if len(repair['removed_lines']) < 7 and xctest_line(line):
                repair['removed_lines'].append({'line': number, 'text': line})
                continue
            if len(repair['removed_lines']) != 7:
                raise ValueError(f'line {number}: expected exactly the seven complete XCTest lines for this test result')
            removed = [item['text'] for item in repair['removed_lines']]
            patterns = [
                r"Test Case '-\[BalloonWorld2Tests\.CohortNilObserverBenchmarkTests testFourRealMeshCollisionChainNilObserversWhenRequested\]' passed \([0-9.]+ seconds\)\.",
                r"Test Suite 'CohortNilObserverBenchmarkTests' passed at \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+\.",
                r"\s*Executed 2 tests, with 0 failures \(0 unexpected\) in [0-9.]+ \([0-9.]+\) seconds",
                r"Test Suite 'BalloonSpacePackageTests\.xctest' passed at \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+\.",
                r"\s*Executed 2 tests, with 0 failures \(0 unexpected\) in [0-9.]+ \([0-9.]+\) seconds",
                r"Test Suite 'Selected tests' passed at \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+\.",
                r"\s*Executed 2 tests, with 0 failures \(0 unexpected\) in [0-9.]+ \([0-9.]+\) seconds",
            ]
            if any(not re.fullmatch(pattern, text) for pattern, text in zip(patterns, removed, strict=True)):
                raise ValueError(f'line {number}: XCTest block does not exactly match the recorded complete two-test pass block: {removed!r}')
            if not re.fullmatch(r'[0-9]+,[0-9]+\.[0-9]+,4,4', line):
                raise ValueError(f'line {number}: unverified CSV continuation: {line!r}')
            repair['end_line'] = number
            repair['continuation'] = line
            repair['reconstructed_csv'] = repair['prefix'] + line
            logical.append((repair['start_line'], repair['reconstructed_csv']))
            repairs.append(repair)
            repair = None
            continue
        if line.startswith('cohort-fourmesh-nil-timing,') and 'Test Case ' in line:
            prefix, embedded = line.split('Test Case ', 1)
            if not re.fullmatch(r'cohort-fourmesh-nil-timing,\d+,(?:AB|BA),[0-9.]+', prefix):
                raise ValueError(f'line {number}: malformed interrupted CSV prefix {prefix!r}')
            if not re.fullmatch(r"'-\[BalloonWorld2Tests\.CohortNilObserverBenchmarkTests testFourRealMeshCollisionChainNilObserversWhenRequested\]' passed \([0-9.]+ seconds\)\.", embedded):
                raise ValueError(f'line {number}: XCTest suffix was not the known complete test result: {embedded!r}')
            repair = {
                'start_line': number,
                'prefix': prefix,
                'removed_lines': [{'line': number, 'text': 'Test Case ' + embedded}],
            }
            continue
        if line.startswith(('cohort-independent4-nil,', 'cohort-independent4-nil-total,', 'cohort-fourmesh-nil-timing,', 'cohort-fourmesh-nil-maximumSolvedBodyCount,')):
            logical.append((number, line))
        elif xctest_line(line) or line.startswith('[0/1]') or any(tag in line for tag in ('Testing Library Version:', 'Target Platform:', 'Test run with ', 'Test run started.')) or not line.strip():
            excluded.append({'line': number, 'text': line})
        else:
            raise ValueError(f'line {number}: unclassified raw output: {line!r}')
    if repair is not None:
        raise ValueError('unfinished XCTest-interrupted CSV row')
    if len(repairs) != 1:
        raise ValueError(f'expected exactly one verified CSV interruption, found {len(repairs)}')
    return raw, lines, logical, repairs, excluded


def parse_csv_log(path):
    raw, lines, logical, repairs, excluded = reconstruct_log(path)
    independent = []
    collision = []
    independent_total = None
    max_solved = None
    for line_no, line in logical:
        fields = next(csv.reader([line]))
        kind = fields[0]
        if kind == 'cohort-independent4-nil':
            if len(fields) != 5:
                raise ValueError(f'line {line_no}: independent row has {len(fields)} fields')
            row = {'frame': int(fields[1]), 'order': fields[2], 'referenceSeconds': float(fields[3]), 'candidateSeconds': float(fields[4])}
            independent.append(row)
        elif kind == 'cohort-independent4-nil-total':
            if len(fields) != 4:
                raise ValueError(f'line {line_no}: independent total has {len(fields)} fields')
            independent_total = {'n': int(fields[1]), 'referenceSeconds': float(fields[2]), 'candidateSeconds': float(fields[3])}
        elif kind == 'cohort-fourmesh-nil-timing':
            if len(fields) != 7:
                raise ValueError(f'line {line_no}: fourmesh row has {len(fields)} fields')
            collision.append({'frame': int(fields[1]), 'order': fields[2], 'referenceSeconds': float(fields[3]),
                              'candidateSeconds': float(fields[4]), 'referenceSegments': int(fields[5]),
                              'candidateSegments': int(fields[6])})
        elif kind == 'cohort-fourmesh-nil-maximumSolvedBodyCount':
            if len(fields) != 2 or max_solved is not None:
                raise ValueError(f'line {line_no}: malformed or duplicate maximumSolvedBodyCount')
            max_solved = int(fields[1])
        else:
            raise ValueError(f'line {line_no}: unknown CSV record {kind!r}')
    if [r['frame'] for r in independent] != list(range(120)):
        raise ValueError('independent frames must be continuous 0...119')
    if [r['frame'] for r in collision] != list(range(600)):
        raise ValueError('collision frames must be continuous 0...599')
    for rows in (independent, collision):
        for row in rows:
            if row['order'] != ('AB' if row['frame'] % 2 == 0 else 'BA'):
                raise ValueError(f"frame/order mismatch at {row['frame']}")
            if row['referenceSeconds'] <= 0 or row['candidateSeconds'] <= 0:
                raise ValueError(f"nonpositive timing at frame {row['frame']}")
    if independent_total != {'n': 120, 'referenceSeconds': sum(r['referenceSeconds'] for r in independent),
                              'candidateSeconds': sum(r['candidateSeconds'] for r in independent)}:
        raise ValueError('printed independent totals do not exactly equal the 120 parsed rows')
    if any(r['referenceSegments'] != 4 or r['candidateSegments'] != 4 for r in collision):
        raise ValueError('fourmesh trajectory segment count is not 4 in both arms')
    if max_solved != 4:
        raise ValueError('fourmesh benchmark did not report the expected maximum solved body count')
    cases = {
        'cohort-independent4-nil': {
            'all': summarize(independent),
            'AB': summarize([r for r in independent if r['order'] == 'AB']),
            'BA': summarize([r for r in independent if r['order'] == 'BA']),
            'rows': independent,
        },
        'cohort-fourmesh-nil-timing': {
            'all': summarize(collision),
            'AB': summarize([r for r in collision if r['order'] == 'AB']),
            'BA': summarize([r for r in collision if r['order'] == 'BA']),
            'first32': summarize([r for r in collision if r['frame'] < 32]),
            'late': summarize([r for r in collision if r['frame'] >= 32]),
            'rows': collision,
        },
    }
    return raw, lines, repairs, excluded, cases


def analyze_ndjson(path):
    raw = path.read_bytes()
    records = [json.loads(line) for line in raw.decode('utf-8').splitlines() if line.strip()]
    frames = [row for row in records if row.get('kind') == 'timedFrame']
    complete_records = [row for row in records if row.get('kind') == 'complete']
    if len(complete_records) != 1 or len(frames) != 64:
        raise ValueError(f'{path.name}: expected exactly one complete and 64 timedFrame records')
    complete = complete_records[0]
    if not all(r['successful'] for r in frames):
        raise ValueError(f'{path.name}: one or more unsuccessful frames')
    ref = [r['referenceSeconds'] for r in frames]
    cand = [r['lowerSeconds'] for r in frames]
    stats = summarize([{'referenceSeconds':a,'candidateSeconds':b} for a,b in zip(ref,cand,strict=True)])
    stats['median_paired_ratio'] = statistics.median(b/a for a,b in zip(ref,cand,strict=True))
    stats['total_ratio'] = sum(cand)/sum(ref)
    # Preserve the historical report's named fields and units.
    return {
        'all': stats,
        'complete': complete,
        'sha256': hashlib.sha256(raw).hexdigest(),
        'attemptedPieces': sum(r['lowerFailedPieces'] for r in frames),
        'frameSplitCount': sum(r['lowerSplits'] for r in frames),
    }


def main():
    raw, lines, repairs, excluded, csv_cases = parse_csv_log(LOG)
    cases = dict(csv_cases)
    for path in sorted(NDJSON_DIR.glob('*.ndjson')):
        cases[path.name] = analyze_ndjson(path)
    result = {
        'raw_log_sha256': hashlib.sha256(raw).hexdigest(),
        'repairs': repairs,
        'cases': cases,
        'limits': LIMITS,
    }
    OUTPUT.write_text(json.dumps(result, indent=2, ensure_ascii=False) + '\n')
    old_path = HERE / 'paired-timing-analysis.json'
    old = json.loads(old_path.read_text())
    equal = old == result
    comparison = {
        'existing_report_path': str(old_path),
        'existing_report_sha256': hashlib.sha256(old_path.read_bytes()).hexdigest(),
        'recomputed_report_path': str(OUTPUT),
        'recomputed_report_sha256': hashlib.sha256(OUTPUT.read_bytes()).hexdigest(),
        'json_structurally_equal': equal,
        'changed_fields': [] if equal else sorted(set(old) | set(result)),
        'repair_count': len(repairs),
        'reconstructed_record': repairs[0],
        'source_log_sha256': hashlib.sha256(raw).hexdigest(),
    }
    (HERE / 'paired-timing-reanalysis-comparison.json').write_text(json.dumps(comparison, indent=2, ensure_ascii=False) + '\n')
    evidence = {'source_log_sha256': hashlib.sha256(raw).hexdigest(), 'source_line_count': len(lines),
                'reconstructed_records': repairs, 'excluded_nonmeasurement_lines': excluded,
                'independent_frame_range': [0,119], 'fourmesh_frame_range': [0,599],
                'parsed_independent_rows': len(csv_cases['cohort-independent4-nil']['rows']),
                'parsed_fourmesh_rows': len(csv_cases['cohort-fourmesh-nil-timing']['rows'])}
    EVIDENCE.write_text(json.dumps(evidence, indent=2, ensure_ascii=False) + '\n')
    if not equal:
        raise SystemExit('Recomputed result differs from the existing report; inspect comparison and both JSON files')
    print(json.dumps({'equal': equal, 'independent120': cases['cohort-independent4-nil']['all'],
                      'fourmesh600': cases['cohort-fourmesh-nil-timing']['all'],
                      'repair': repairs[0]}, indent=2, ensure_ascii=False))


if __name__ == '__main__':
    main()
