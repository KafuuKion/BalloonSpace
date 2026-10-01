#!/usr/bin/env python3
"""Root-only launch: one owned helper, bounded lifecycle, no synthetic mouse input."""
import argparse, json, subprocess, time
from pathlib import Path
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
p = argparse.ArgumentParser()
p.add_argument('--variant', choices=['baseline', 'interaction-layer', 'rectangle'], required=True)
p.add_argument('--name', required=True)
a = p.parse_args()
run = HERE / a.variant / a.name
run.mkdir(exist_ok=False)
binary = ROOT / '.build-svg-preview-gesture-diagnostic' / a.variant / 'GestureProbe.app/Contents/MacOS/GestureProbe'
svg = ROOT / 'Tests/BalloonMeshKitTests/Fixtures/SVGOutline/donut-ice-front.svg'
command = [str(binary), str(run), str(svg)]
with (run / 'process.log').open('wb') as log:
    child = subprocess.Popen(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    info = {'pid': child.pid, 'command': command, 'start_unix': time.time(), 'launchservices_registration': False, 'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT).decode().strip()}
    (run / 'execution.json').write_text(json.dumps(info, indent=2) + '\n')
    try: code = child.wait(timeout=315)
    except subprocess.TimeoutExpired:
        info['timeout'] = True
        child.terminate()
        try: code = child.wait(timeout=5)
        except subprocess.TimeoutExpired: child.kill(); code = child.wait()
    info.update({'exit_code': code, 'finished_unix': time.time(), 'child_exited': True})
    (run / 'execution.json').write_text(json.dumps(info, indent=2) + '\n')
print(json.dumps(info))
raise SystemExit(code)
