#!/usr/bin/env python3
import argparse
import hashlib
import json
import plistlib
import subprocess
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[2]
RELEASE = PROJECT / '.build/arm64-apple-macosx/release'
parser = argparse.ArgumentParser()
parser.add_argument('--label', default='build-v1')
args = parser.parse_args()
assert Path(args.label).name == args.label
OUTPUT = HERE / args.label
OUTPUT.mkdir(exist_ok=False)
APP = OUTPUT / 'SVGSettingsFlowFixture.app'
BINARY = APP / 'Contents/MacOS/SVGSettingsFlowFixture'
BINARY.parent.mkdir(parents=True)
sha = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
validated = json.loads((HERE.parent / 'integration-release-v10-geometry-input/inputs-after.json').read_text())
production = sorted(path for path in (PROJECT / 'Sources').rglob('*.swift'))
assert all(sha(path) == validated[str(path.relative_to(PROJECT))] for path in production)
objects = sorted(path for target in ['BalloonSpace', 'BalloonCore', 'BalloonMeshKit', 'BalloonWorld2'] for path in (RELEASE / (target + '.build')).glob('*.o'))
assert objects and any(path.name == 'AppDelegate.swift.o' for path in objects)
fixture = [HERE / path for path in ['main.swift', 'accessibility.m', 'accessibility.h']]
before = {str(path.relative_to(PROJECT)): sha(path) for path in production + objects + fixture}
response = OUTPUT / 'objects.txt'
response.write_text('\n'.join(map(str, objects)) + '\n')
commands = [
    ['xcrun', 'clang', '-fobjc-arc', '-fmodules-cache-path=' + str(PROJECT / '.build/module-cache'), '-mmacosx-version-min=14.0', '-c', str(HERE / 'accessibility.m'), '-o', str(OUTPUT / 'accessibility.o')],
    ['swiftc', '-O', '-module-cache-path', str(PROJECT / '.build/module-cache'), '-I', str(RELEASE / 'Modules'), '-import-objc-header', str(HERE / 'accessibility.h'), str(HERE / 'main.swift'), str(OUTPUT / 'accessibility.o'), '@' + str(response), '-Xlinker', '-e', '-Xlinker', '_fixture_entry', '-framework', 'AppKit', '-framework', 'Foundation', '-framework', 'Accelerate', '-o', str(BINARY)],
]
execution = {'scope': 'Unchanged production settings callback and two-window lifecycle, no production startup.', 'head': subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(), 'commands': [], 'inputs_before': before, 'entry_symbol': '_fixture_entry', 'gui_started': False, 'production_startup_called': False}
with (OUTPUT / 'compile.log').open('wb') as log:
    for command in commands:
        started = time.monotonic()
        result = subprocess.run(command, cwd=PROJECT, stdout=log, stderr=subprocess.STDOUT, timeout=180)
        execution['commands'].append({'command': command, 'exit_code': result.returncode, 'elapsed_seconds': time.monotonic() - started})
        if result.returncode: break
after = {str(path.relative_to(PROJECT)): sha(path) for path in production + objects + fixture}
execution.update(inputs_after=after, inputs_unchanged=before == after, app_path=str(APP))
success = before == after and len(execution['commands']) == 2 and all(row['exit_code'] == 0 for row in execution['commands'])
if success:
    with (APP / 'Contents/Info.plist').open('wb') as stream:
        plistlib.dump({'CFBundleIdentifier': 'dev.kion.balloonspace.svg-settings-flow-fixture', 'CFBundleExecutable': BINARY.name, 'CFBundleName': 'SVGSettingsFlowFixture', 'CFBundlePackageType': 'APPL', 'CFBundleVersion': '1', 'LSMinimumSystemVersion': '14.0', 'NSHighResolutionCapable': True}, stream)
    execution['binary_sha256'] = sha(BINARY)
execution['passed'] = success
(OUTPUT / 'execution.json').write_text(json.dumps(execution, indent=2) + '\n')
print(json.dumps({'passed': success, 'app_path': str(APP)}), flush=True)
raise SystemExit(0 if success else 1)
