"""Preserve build20 and package the independently checked deflated opacity change."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import time
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[4]
HERE = Path(__file__).resolve().parent


def stamp():
    return datetime.now(timezone.utc).isoformat()


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def save(name, value):
    (HERE / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def inputs():
    files = [ROOT / "Package.swift"]
    for folder in ["Sources", "Tests", "Resources", "packaging"]:
        files.extend(p for p in (ROOT / folder).rglob("*") if p.is_file() and not p.is_symlink() and p.name != ".DS_Store")
    return {str(p.relative_to(ROOT)): sha(p) for p in sorted(files)}


assert not (HERE / "execution.json").exists(), "Do not repeat a completed packaging step."
head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
assert subprocess.run(["git", "diff", "--quiet", "--", "Sources", "Tests", "Resources", "packaging", "Package.swift"], cwd=ROOT).returncode == 0
frozen = inputs()
evidence = ROOT / "data/investigations/deflated-opacity-2026-10-01"
plan = json.loads((evidence / "test-plan.json").read_text())
for label in ["new-green-metal", "new-green-functions"]:
    record = json.loads((evidence / label / "execution.json").read_text())
    result = json.loads((evidence / label / "summary.json").read_text())
    assert record["status"] == "selected-regressions-passed" and record["inputs_unchanged"]
    assert not result["failed_methods"] and not result["skipped"] and not result["errors"]
    assert set(result["methods"]) == set(plan[label.replace("-", "_")]["expected_methods"])
checked = json.loads((evidence / "new-green-metal/inputs-after.json").read_text())
assert set(checked) == set(frozen)
assert all(checked[p] == value for p, value in frozen.items() if p != "packaging/Info.plist")
old_plist = plistlib.loads(subprocess.check_output(["git", "show", "0938f27:packaging/Info.plist"], cwd=ROOT))
new_plist = plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())
assert old_plist["CFBundleVersion"] == "20" and new_plist["CFBundleVersion"] == "21"
old_plist["CFBundleVersion"] = "21"
assert old_plist == new_plist
frozen_record = json.loads((evidence / "frozen-review/execution.json").read_text())
assert frozen_record["status"] == "frozen-snapshot-render-completed" and frozen_record["inputs_unchanged"]
assert json.loads((evidence / "frozen-review/visual-review.json").read_text())["status"] == "candidate-frozen-images-visually-reviewed"
def matching_processes():
    result = subprocess.run(["ps", "-axo", "pid=,comm="], capture_output=True, text=True)
    assert result.returncode == 0, "Require readable process state before moving an App."
    return [line.strip() for line in result.stdout.splitlines() if "/build/BalloonSpace-2.1.0.app/Contents/MacOS/BalloonSpace" in line]
assert not matching_processes(), "Preserve any user process running from the package being replaced."
app = ROOT / "build/BalloonSpace-2.1.0.app"
old = ROOT / "build/BalloonSpace-2.1.0-build20.app"
assert app.is_dir() and not old.exists()
assert plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleVersion"] == "20"
assert plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())["CFBundleVersion"] == "21"
preserved = {"original_path": str(app), "preserved_path": str(old), "files": {str(p.relative_to(app)): sha(p) for p in sorted(app.rglob("*")) if p.is_file()}}
app.rename(old)
assert all(sha(old / relative) == value for relative, value in preserved["files"].items())
save("preserved-build20.json", preserved)
save("source-hashes-before.json", frozen)
report = {"status": "running", "started_at": stamp(), "head": head, "runner_sha256": sha(Path(__file__)), "build_jobs": 4, "performance_tasks": False, "app_started": False, "deflated_render_evidence": str(evidence.relative_to(ROOT)), "full_regression_rerun": False}
save("execution.json", report)
try:
    env = os.environ.copy()
    for key in list(env):
        if key.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_")):
            env.pop(key)
    env["BALLOON_BUILD_JOBS"] = "4"
    started = time.monotonic()
    with (HERE / "build.log").open("wb") as log:
        result = subprocess.run(["./scripts/build_app.sh", "release"], cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=600)
    report.update(build_exit_code=result.returncode, build_wall_seconds=time.monotonic() - started, build_log_sha256=sha(HERE / "build.log"))
    assert result.returncode == 0
    assert inputs() == frozen
    assert subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip() == head
    command = ["python3", "scripts/dev/verify_release_app.py", str(app), "--version", "2.1.0", "--build", "21", "--revision", head[:7], "--output", str(HERE / "verification.json")]
    with (HERE / "verification.log").open("wb") as log:
        result = subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, timeout=60)
    report["verification_exit_code"] = result.returncode
    verified = json.loads((HERE / "verification.json").read_text())
    assert result.returncode == 0 and verified["passed"]
    assert len(verified["checks"]) == 16 and all(check["passed"] for check in verified["checks"])
    assert all(sha(old / relative) == value for relative, value in preserved["files"].items())
    assert not matching_processes()
    report.update(status="functional-candidate-packaged-and-structurally-verified", checks_passed=16, app_executable_sha256=sha(app / "Contents/MacOS/BalloonSpace"), formal_release=False, native_full_product_acceptance=False)
except BaseException as error:
    report.update(status="failed", failure=str(error))
    raise
finally:
    final = inputs()
    save("source-hashes-after.json", final)
    report.update(finished_at=stamp(), inputs_unchanged=frozen == final)
    save("execution.json", report)
    print(json.dumps(report, ensure_ascii=False), flush=True)
