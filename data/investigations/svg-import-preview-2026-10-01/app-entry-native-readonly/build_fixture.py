#!/usr/bin/env python3
import hashlib
import argparse
import json
import plistlib
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[3]
RELEASE = PROJECT / '.build/arm64-apple-macosx/release'
parser = argparse.ArgumentParser()
parser.add_argument('--label', default='build-v2')
args = parser.parse_args()
assert Path(args.label).name == args.label
OUTPUT = HERE / args.label
OUTPUT.mkdir(exist_ok=False)
APP = OUTPUT / 'SVGSettingsEntryFixture.app'
BINARY = APP / 'Contents/MacOS/SVGSettingsEntryFixture'
BINARY.parent.mkdir(parents=True)
sha = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
validated = json.loads((HERE.parent / 'integration-release-v9-product-drafts-close-focus/inputs-after.json').read_text())
production = sorted(path for path in (PROJECT / 'Sources').rglob('*.swift'))
assert all(sha(path) == validated[str(path.relative_to(PROJECT))] for path in production)
objects = sorted(path for target in ['BalloonSpace', 'BalloonCore', 'BalloonMeshKit', 'BalloonWorld2'] for path in (RELEASE / (target + '.build')).glob('*.o'))
assert objects and any(path.name == 'AppDelegate.swift.o' for path in objects)
before = {str(path.relative_to(PROJECT)): sha(path) for path in production + objects + [HERE / 'main.m']}
response = OUTPUT / 'objects.txt'
response.write_text('\n'.join(map(str, objects)) + '\n')
commands = [
    ['xcrun', 'clang', '-fobjc-arc', '-mmacosx-version-min=14.0', '-c', str(HERE / 'main.m'), '-o', str(OUTPUT / 'entry.o')],
    ['swiftc', '-O', str(OUTPUT / 'entry.o'), '@' + str(response), '-Xlinker', '-e', '-Xlinker', '_fixture_entry', '-framework', 'AppKit', '-framework', 'Foundation', '-o', str(BINARY)],
]
execution = {'scope': 'Existing production AppDelegate and settings/draft objects, without App startup, physics loop, IPC or rendering.', 'production_startup_called': False, 'commands': [], 'inputs_before': before}
execution['entry_symbol'] = '_fixture_entry'
execution['original_production_main_linked_but_not_selected'] = True
with (OUTPUT / 'compile.log').open('wb') as log:
    for command in commands:
        result = subprocess.run(command, cwd=PROJECT, stdout=log, stderr=subprocess.STDOUT, timeout=180)
        execution['commands'].append({'command': command, 'exit_code': result.returncode})
        if result.returncode: break
after = {str(path.relative_to(PROJECT)): sha(path) for path in production + objects + [HERE / 'main.m']}
execution.update(inputs_after=after, inputs_unchanged=before == after, app_path=str(APP), gui_started=False)
success = before == after and len(execution['commands']) == 2 and all(row['exit_code'] == 0 for row in execution['commands'])
if success:
    with (APP / 'Contents/Info.plist').open('wb') as stream:
        plistlib.dump({'CFBundleIdentifier': 'dev.kion.balloonspace.svg-settings-entry-fixture', 'CFBundleExecutable': BINARY.name, 'CFBundleName': 'SVGSettingsEntryFixture', 'CFBundlePackageType': 'APPL', 'CFBundleVersion': '1', 'LSMinimumSystemVersion': '14.0', 'NSHighResolutionCapable': True}, stream)
    execution['binary_sha256'] = sha(BINARY)
execution['passed'] = success
(OUTPUT / 'execution.json').write_text(json.dumps(execution, indent=2) + '\n')
print(json.dumps({'passed': success, 'app_path': str(APP)}), flush=True)
raise SystemExit(0 if success else 1)
