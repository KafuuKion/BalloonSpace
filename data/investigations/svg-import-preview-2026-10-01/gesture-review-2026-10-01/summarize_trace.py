#!/usr/bin/env python3
"""Summarize actual events, never infer a passed gesture from source or build."""
import argparse, json
from collections import Counter
from pathlib import Path
p = argparse.ArgumentParser()
p.add_argument('run', type=Path)
a = p.parse_args()
rows = [json.loads(x) for x in (a.run / 'events.ndjson').read_text().splitlines() if x]
counts = Counter(r['kind'] for r in rows)
summary = {'counts': dict(counts), 'plain_control_callbacks_observed': counts['control_changed'] > 0 and counts['control_ended'] > 0, 'component_callbacks_observed': counts['component_changed'] > 0 and counts['component_ended'] > 0, 'component_ends': [r for r in rows if r['kind'] == 'component_ended'], 'frames': [r for r in rows if r['kind'] in ['frames', 'canvas_layout']], 'hit_tests': [r for r in rows if r['kind'] == 'hit_test'], 'options': [r for r in rows if r['kind'] == 'options'], 'acceptance': 'Review actual drag mode, matching input and options sequence; booleans establish callback observation only.'}
(a.run / 'gesture-summary.json').write_text(json.dumps(summary, indent=2) + '\n')
print(json.dumps({k: v for k, v in summary.items() if k in ['counts', 'plain_control_callbacks_observed', 'component_callbacks_observed', 'acceptance']}))
