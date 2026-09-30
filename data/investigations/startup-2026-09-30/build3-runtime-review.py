import json, re
from pathlib import Path
from datetime import datetime
root = Path(__file__).parent
samples = json.loads((root / 'build3-runtime/release-runtime-sample.json').read_text())['records']
rows = []
for r in samples:
    s = r['summary']
    rows.append(dict(index=r['sample_index'], started=r['started_at_utc'], power=s['power_level'], reason=r['commands']['ping']['parsed_json']['result']['powerExplanation'], factor=s['slow_down_factor'], callbacks=s['render_callback_fps_from_status'], physical_ms=s['physics_step_milliseconds'], tick=s['tick'], sim=s['sim_time'], ids=s['balloon_ids'], failure=s['world2_failure']))
text = (root / 'build3-native-sample.txt').read_text()
branches = [{'samples': int(n), 'thread_id': tid, 'classification': label} for n, tid, label in re.findall(r'^    (\d+) Thread_(\d+)(.*)$', text, re.M)]
tracker_branches = [b for b in branches if b['thread_id'] == '635582']
wall = (datetime.fromisoformat(rows[-1]['started'].replace('Z', '+00:00')) - datetime.fromisoformat(rows[0]['started'].replace('Z', '+00:00'))).total_seconds()
output = dict(source_runtime='build3-runtime/release-runtime-sample.json', source_stack='build3-native-sample.txt', rows=rows, observed_sample_power_changes=sum(a['power'] != b['power'] for a,b in zip(rows, rows[1:])), approximate_wall_delta=wall, sim_delta=rows[-1]['sim'] - rows[0]['sim'], tracker_branches=tracker_branches, tracker_samples=sum(b['samples'] for b in tracker_branches), main_total_samples=6549, main_event_wait_samples=6507, physics_total_samples=6549, physics_timed_wait_samples=5294)
(root / 'build3-runtime-review.json').write_text(json.dumps(output, indent=2, ensure_ascii=False)+'\n')
