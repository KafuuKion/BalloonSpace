#!/usr/bin/env python3
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import uuid

HERE = Path(__file__).resolve().parent
BUILD = HERE / 'build-v2'
APP = BUILD / 'SVGSettingsFlowFixture.app'
BINARY = APP / 'Contents/MacOS/SVGSettingsFlowFixture'
SUPPORT = Path.home() / 'Library/Application Support/BalloonSpace'
assert json.loads((BUILD / 'execution.json').read_text())['passed']
assert (SUPPORT / 'settings.json').is_file() and (SUPPORT / 'world.json').is_file()
sha = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
def user_inputs():
    paths = [SUPPORT / 'settings.json', SUPPORT / 'world.json']
    drafts = SUPPORT / 'custom-shapes'
    if drafts.is_dir(): paths.extend(path for path in drafts.rglob('*') if path.is_file())
    return {'draft_root_exists': drafts.exists(), 'files': {str(path.relative_to(SUPPORT)): sha(path) for path in sorted(paths)}}

load = subprocess.check_output(['otool', '-l', str(BINARY)], text=True)
entryoff = int(re.search(r'cmd LC_MAIN\s+cmdsize \d+\s+entryoff (\d+)', load).group(1))
text_segment = re.search(r'segname __TEXT\s+vmaddr (0x[0-9a-fA-F]+)\s+vmsize \S+\s+fileoff (\d+)', load)
base = int(text_segment.group(1), 16) - int(text_segment.group(2))
symbols = subprocess.check_output(['nm', '-g', str(BINARY)], text=True)
entry_address = int(re.search(r'^([0-9a-fA-F]+) T _fixture_entry$', symbols, re.M).group(1), 16)
production_symbol = re.search(r'^([0-9a-fA-F]+) T _main$', symbols, re.M)
production_address = int(production_symbol.group(1), 16) if production_symbol else None
assert entry_address != production_address and entryoff + base == entry_address
# Fresh fixture build and an owned child process only; no user-process matching or termination.
run = HERE / 'runs' / (dt.datetime.now(dt.timezone.utc).strftime('%Y%m%dT%H%M%S.%fZ') + '-' + uuid.uuid4().hex[:8])
run.mkdir(parents=True, exist_ok=False)
before = user_inputs()
report = {'started_utc': dt.datetime.now(dt.timezone.utc).isoformat(), 'app_path': str(APP), 'binary_sha256': sha(BINARY), 'entryoff': entryoff, 'fixture_entry_address': entry_address, 'unselected_production_main_address': production_address, 'entry_verified': True, 'user_inputs_before': before, 'physics_startup': False, 'performance_measurement': False, 'permissions_requested': False, 'run_directory': str(run)}
env = {key: value for key, value in os.environ.items() if not key.startswith(('BALLOON_', 'WORLD2_', 'G_PRODUCT_'))}
with (run / 'app.log').open('w') as log:
    process = subprocess.Popen([str(BINARY), str(run)], cwd=HERE, env=env, stdout=log, stderr=subprocess.STDOUT)
    report['owned_pid'] = process.pid
    (run / 'launch.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps({'owned_pid': process.pid, 'run_directory': str(run), 'entry_verified': True}), flush=True)
    try:
        report['exit_code'] = process.wait(timeout=25)
        report['runner_timeout'] = False
    except subprocess.TimeoutExpired:
        report['runner_timeout'] = True
        process.terminate()
        try: report['exit_code'] = process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            report['exit_code'] = process.wait()
checks_path = run / 'checks.jsonl'
checks = [json.loads(line) for line in checks_path.read_text().splitlines()] if checks_path.exists() else []
expected_checks = {'actual-settings-controller', 'settings-own-accessibility-button', 'actual-draft-library-visible', 'both-windows-regular', 'settings-closed-library-still-visible', 'library-keeps-regular-policy', 'settings-reuses-controller-and-window', 'library-reuses-controller-and-window', 'library-closed-settings-still-visible', 'settings-keeps-regular-policy', 'both-ordinary-windows-closed', 'last-window-restores-user-dock-preference', 'flow-complete'}
actual_checks = [row['check'] for row in checks]
report['native_checks'] = {'expected': sorted(expected_checks), 'actual': actual_checks, 'missing': sorted(expected_checks - set(actual_checks)), 'unexpected': sorted(set(actual_checks) - expected_checks), 'failed': [row['check'] for row in checks if not row['passed']], 'passed': set(actual_checks) == expected_checks and len(actual_checks) == len(expected_checks) and all(row['passed'] for row in checks)}
report['user_inputs_after'] = user_inputs()
report['user_inputs_unchanged'] = before == report['user_inputs_after']
report['owned_process_exited'] = process.poll() is not None
report['finished_utc'] = dt.datetime.now(dt.timezone.utc).isoformat()
(run / 'execution.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps({key: report[key] for key in ['exit_code', 'runner_timeout', 'owned_process_exited', 'user_inputs_unchanged', 'native_checks']}), flush=True)
raise SystemExit(0 if report['exit_code'] == 0 and report['user_inputs_unchanged'] and not report['runner_timeout'] and report['native_checks']['passed'] else 1)
