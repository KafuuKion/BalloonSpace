#!/usr/bin/env python3
"""A bounded lifecycle for only the child test window, without LaunchServices registration."""
import json
import argparse
from pathlib import Path
import subprocess
import time
ROOT = Path(__file__).resolve().parents[3]
DATA = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument("--name", default="run-donut-v3")
args = parser.parse_args()
run = DATA / args.name
run.mkdir(exist_ok=False)
binary = ROOT / ".build-svg-preview-native-ui/SVGPreviewUITest.app/Contents/MacOS/SVGPreviewUITest"
svg = ROOT / "Tests/BalloonMeshKitTests/Fixtures/SVGOutline/donut-ice-front.svg"
command = [str(binary), str(run), str(svg)]
started = time.time()
with (run / "process.log").open("wb") as log:
    proc = subprocess.Popen(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    record = {"pid": proc.pid, "command": command, "started_unix": started, "source_commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT).decode().strip(), "launchservices_registration": False, "main_app_entrypoint_linked": False}
    (run / "execution.json").write_text(json.dumps(record, indent=2) + "\n")
    try: code = proc.wait(timeout=315)
    except subprocess.TimeoutExpired:
        proc.terminate()
        try: code = proc.wait(timeout=5)
        except subprocess.TimeoutExpired: proc.kill(); code = proc.wait()
        record["timeout"] = True
    record.update({"exit_code": code, "finished_unix": time.time(), "child_exited": True})
    (run / "execution.json").write_text(json.dumps(record, indent=2) + "\n")
print(json.dumps({"run": str(run), "exit_code": code, "child_exited": True}))
raise SystemExit(code)
