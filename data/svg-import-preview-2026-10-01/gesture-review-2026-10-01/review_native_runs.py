#!/usr/bin/env python3
"""Link observed real input, saved draft values and the previously passed build."""
import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
integration = HERE.parent / 'integration-release-v4-outward-direction'
snapshot = json.loads((integration / 'inputs-after.json').read_text())
drift = [p for p, sha in snapshot.items() if hashlib.sha256((ROOT / p).read_bytes()).hexdigest() != sha]
assert not drift, drift
tests = json.loads((integration / 'summary.json').read_text())
assert tests['execution_complete'] and tests['inputs_unchanged'] and tests['executed'] == 40
runs = []
saved = []
for name in ['run-real-input-v1', 'run-real-input-v2']:
    directory = HERE / 'baseline' / name
    execution = json.loads((directory / 'execution.json').read_text())
    assert execution['child_exited'] and execution['exit_code'] == 0
    rows = [json.loads(line) for line in (directory / 'events.ndjson').read_text().splitlines()]
    callbacks = [row for row in rows if row.get('kind') == 'component_ended']
    drafts = [row['record'] for row in rows if row.get('kind') == 'draft_saved']
    assert callbacks and drafts
    saved.extend(drafts)
    runs.append({'name': name, 'child_exited': True, 'exit_code': 0, 'completed_gestures': len(callbacks), 'saved_drafts': len(drafts), 'frames': [r['frames'] for r in rows if r.get('kind') == 'frames']})
nozzles = [d['options']['neckSelection']['nozzle'] for d in saved if 'nozzle' in d['options']['neckSelection']]
assert len(nozzles) == 3 and all(n['base']['y'] + n['directionY'] > 1 for n in nozzles)
regions = [d['options']['neckSelection']['preserveSVGNeck']['region'] for d in saved if 'preserveSVGNeck' in d['options']['neckSelection']]
assert len(regions) == 1 and len(regions[0]) == 3
assert any(d['options']['neckLengthMultiplier'] == 1.09 for d in saved)
result = {
    'real_input_runs': runs,
    'saved_outward_directions': nozzles,
    'saved_region': regions[0],
    'reused_functional_tests': {'methods': 40, 'input_files_rechecked': len(snapshot), 'drift': drift, 'execution': str(integration.relative_to(ROOT))},
    'observed_ui_checks': ['body and hole visible', 'outward nozzle drag valid and saved', 'three point region closed and saved', 'zero-length nozzle rejected', 'nozzle padding rejected', 'region drag rejected with point count zero', 'region padding rejected with point count zero', 'window zoom retained layout and outward selection', 'neck-length adjustment saved at 1.09'],
    'diagnostic_limit': 'v1 final attempts received AppKit events while app_active/window_key were false and produced no gesture; these attempts are not a Canvas failure. Original v4 absence of an options callback does not establish a root cause.',
    'production_gesture_changed': False,
    'scope': 'independent component only; no app import entry, generation, certification, physics or performance evidence',
}
(HERE / 'native-review.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
print(json.dumps({'result': 'passed', 'saved_drafts': len(saved), 'functional_tests': 40, 'input_drift': drift, 'owned_children_exited': 2}))
