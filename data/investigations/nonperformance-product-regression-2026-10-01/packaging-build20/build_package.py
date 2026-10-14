"""Preserve build19 and package the independently checked pattern picker change."""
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
review_path = ROOT / "data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-review-2026-10-01/native-review.json"
review = json.loads(review_path.read_text())
assert review["after_source_sha256"] == frozen["Sources/BalloonSpace/SettingsTabs.swift"]
assert all(r["exit_code"] == 0 and r["pid_exited"] for r in review["reviewed_completed_runs"])
assert subprocess.run(["pgrep", "-x", "BalloonSpace"], capture_output=True).returncode == 1, "Preserve any user App process."
app = ROOT / "build/BalloonSpace-2.1.0.app"
old = ROOT / "build/BalloonSpace-2.1.0-build19.app"
assert app.is_dir() and not old.exists()
assert plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleVersion"] == "19"
assert plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())["CFBundleVersion"] == "20"
preserved = {"original_path": str(app), "preserved_path": str(old), "files": {str(p.relative_to(app)): sha(p) for p in sorted(app.rglob("*")) if p.is_file()}}
app.rename(old)
assert all(sha(old / relative) == value for relative, value in preserved["files"].items())
save("preserved-build19.json", preserved)
save("source-hashes-before.json", frozen)
report = {"status": "running", "started_at": stamp(), "head": head, "runner_sha256": sha(Path(__file__)), "build_jobs": 4, "performance_tasks": False, "app_started": False, "pattern_component_review": str(review_path.relative_to(ROOT)), "full_regression_rerun": False}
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
    command = ["python3", "scripts/dev/verify_release_app.py", str(app), "--version", "2.1.0", "--build", "20", "--revision", head[:7], "--output", str(HERE / "verification.json")]
    with (HERE / "verification.log").open("wb") as log:
        result = subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, timeout=60)
    report["verification_exit_code"] = result.returncode
    verified = json.loads((HERE / "verification.json").read_text())
    assert result.returncode == 0 and verified["passed"]
    assert len(verified["checks"]) == 16 and all(check["passed"] for check in verified["checks"])
    assert all(sha(old / relative) == value for relative, value in preserved["files"].items())
    assert subprocess.run(["pgrep", "-x", "BalloonSpace"], capture_output=True).returncode == 1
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
