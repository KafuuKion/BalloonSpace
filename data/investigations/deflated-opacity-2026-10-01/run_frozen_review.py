"""Render existing seven deflated snapshots; do not step or benchmark World2."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time
from test_results import read_results

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUT = HERE / "frozen-review"
OUT.mkdir(exist_ok=False)
baseline = json.loads((HERE / "new-green-metal/inputs-after.json").read_text())


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_inputs():
    assert all(sha(ROOT / p) == value for p, value in baseline.items())


def save(name, value):
    (OUT / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


verify_inputs()
snapshots = {str(p.relative_to(ROOT)): sha(p) for p in sorted((ROOT / "data/investigations/deflated-render-smoothing/baseline").glob("*-runtime-snapshot.json"))}
assert len(snapshots) == 7
save("frozen-snapshot-inputs.json", snapshots)
env = {k: v for k, v in os.environ.items() if not k.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_"))}
env.update(BALLOON_A7_BASELINE="1", BALLOON_A7_OUTPUT=str(OUT / "pixels"), SWIFTPM_MODULECACHE_OVERRIDE=str(ROOT / ".build/module-cache"), CLANG_MODULE_CACHE_PATH=str(ROOT / ".build/module-cache"))
command = ["swift", "test", "--disable-sandbox", "-c", "release", "--skip-build", "-Xswiftc", "-enable-testing", "--filter", "(^|\\.)DeflatedRenderSmoothingInvestigationTests/testFrozenSnapshotsAfterSmoothing$", "--xunit-output", str(OUT / "tests.xml")]
report = {"started_at": datetime.now(timezone.utc).isoformat(), "command": command, "app_started": False, "source_sha256": baseline["Sources/BalloonSpace/BalloonRenderer.swift"], "physics_stepped": False, "performance_measured": False, "test_workers": 1, "status": "running", "image_naming": "before/after refer to pre-smoothing 0/6 iterations within the candidate shader, not old/new shader."}
save("execution.json", report)
try:
    start = time.monotonic()
    with (OUT / "tests.log").open("wb") as log:
        code = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=120).returncode
    report.update(exit_code=code, elapsed_seconds=time.monotonic() - start)
    summary = read_results(OUT)
    save("summary.json", summary)
    assert code == 0 and summary["executed"] == 1 and not summary["failed_methods"] and not summary["errors"] and not summary["skipped"]
    verify_inputs()
    assert all(sha(ROOT / p) == value for p, value in snapshots.items())
    report.update(status="frozen-snapshot-render-completed", inputs_unchanged=True, visual_review_completed=False)
except BaseException as error:
    report.update(status="failed", failure=str(error))
    raise
finally:
    report["finished_at"] = datetime.now(timezone.utc).isoformat()
    save("execution.json", report)
    print(json.dumps(report, ensure_ascii=False), flush=True)
