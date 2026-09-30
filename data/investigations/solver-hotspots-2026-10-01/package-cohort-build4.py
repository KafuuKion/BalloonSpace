"""Preserve build3, package committed build4, and verify the exact identity."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]

def snapshot():
    paths = [ROOT / 'Package.swift', ROOT / 'packaging/Info.plist']
    paths += list((ROOT / 'Sources').rglob('*.swift'))
    paths += list((ROOT / 'Tests').rglob('*.swift'))
    paths += [p for p in (ROOT / 'Resources').rglob('*') if p.is_file()]
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths)}

def head():
    return subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()

def main():
    out = HERE / 'packaging-build4'
    out.mkdir(exist_ok=False)
    revision = head()
    tracked = subprocess.check_output(['git', 'diff', 'HEAD', '--', 'Sources', 'Tests', 'Package.swift', 'packaging/Info.plist', 'Resources'], cwd=ROOT)
    untracked = subprocess.check_output(['git', 'ls-files', '--others', '--exclude-standard', 'Sources', 'Tests', 'Resources'], cwd=ROOT)
    if tracked or untracked:
        raise SystemExit('Commit production, test, and resource changes before packaging')
    status = subprocess.run(['pgrep', '-x', 'BalloonSpace'], capture_output=True, text=True)
    if status.returncode != 1 or status.stderr:
        raise SystemExit('Exact process check did not prove BalloonSpace absent')
    app = ROOT / 'build/BalloonSpace-2.1.0.app'
    prior = ROOT / 'build/BalloonSpace-2.1.0-build3.app'
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    next_info = plistlib.loads((ROOT / 'packaging/Info.plist').read_bytes())
    if info['CFBundleShortVersionString'] != '2.1.0' or info['CFBundleVersion'] != '3' or prior.exists():
        raise SystemExit('Unexpected prior package or preserve destination exists')
    if next_info['CFBundleShortVersionString'] != '2.1.0' or next_info['CFBundleVersion'] != '4':
        raise SystemExit('Unexpected source version/build')
    before = snapshot()
    app.rename(prior)
    manifest = dict(revision=revision, preserved_package=str(prior), exact_process_check_exit=status.returncode, started_at_utc=datetime.now(timezone.utc).isoformat(), build_jobs=4, input_hashes=before, command=['./scripts/build_app.sh', 'release'])
    path = out / 'build.json'
    path.write_text(json.dumps(manifest, indent=2))
    start = time.monotonic()
    with (out / 'release-build.log').open('w') as log:
        result = subprocess.run(manifest['command'], cwd=ROOT, env=dict(os.environ, BALLOON_BUILD_JOBS='4'), stdout=log, stderr=subprocess.STDOUT)
    manifest.update(build_exit=result.returncode, build_wall_s=time.monotonic() - start, finished_at_utc=datetime.now(timezone.utc).isoformat(), input_drift=before != snapshot(), head_drift=revision != head())
    path.write_text(json.dumps(manifest, indent=2))
    if result.returncode or manifest['input_drift'] or manifest['head_drift']:
        return 1
    command = ['python3', 'scripts/dev/verify_release_app.py', str(app), '--version', '2.1.0', '--build', '4', '--revision', revision[:7], '--output', str(out / 'verification.json')]
    manifest['verification_command'] = command
    with (out / 'verification-command.log').open('w') as log:
        verification = subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    manifest['verification_exit'] = verification.returncode
    manifest['final_input_drift'] = before != snapshot()
    manifest['final_head_drift'] = revision != head()
    path.write_text(json.dumps(manifest, indent=2))
    print(json.dumps({k: manifest[k] for k in ['revision', 'build_exit', 'build_wall_s', 'input_drift', 'head_drift', 'verification_exit', 'final_input_drift', 'final_head_drift']}), flush=True)
    return int(bool(verification.returncode or manifest['final_input_drift'] or manifest['final_head_drift']))

if __name__ == '__main__':
    raise SystemExit(main())
