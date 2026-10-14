"""Preserve build21 and package the checked SVG draft UI."""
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
evidence = ROOT / "data/investigations/svg-import-preview-2026-10-01"
validation = evidence / "integration-release-v9-product-drafts-close-focus"
result = json.loads((validation / "summary.json").read_text())
assert result["passed"] and result["executed"] == 50 and result["inputs_unchanged"]
checked = {p: value for p, value in json.loads((validation / "inputs-after.json").read_text()).items() if Path(p).name != ".DS_Store"}
assert all(frozen[p] == value for p, value in checked.items())
localization = evidence / "product-ui-preparation/localization-validation-product-ui/execution.json"
localized = json.loads(localization.read_text())
assert localized["passed"] and localized["keys_per_language"] == 55
assert frozen["Sources/BalloonSpace/Localization.swift"] == localized["source_sha256"]
native = json.loads((evidence / "product-ui-native-preparation/native-review-final.json").read_text())
assert native["accepted_component_scope"] and native["owned_processes_exited"]
old_plist = plistlib.loads(subprocess.check_output(["git", "show", "4ef6333:packaging/Info.plist"], cwd=ROOT))
new_plist = plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())
assert old_plist["CFBundleVersion"] == "21" and new_plist["CFBundleVersion"] == "22"
old_plist["CFBundleVersion"] = "22"
assert old_plist == new_plist
opacity = json.loads((ROOT / "data/investigations/deflated-opacity-2026-10-01/new-green-metal/inputs-after.json").read_text())
assert opacity["Sources/BalloonSpace/BalloonRenderer.swift"] == frozen["Sources/BalloonSpace/BalloonRenderer.swift"]
save("functional-evidence-bridge.json", {"svg_checks": 50, "svg_validation": str(validation.relative_to(ROOT)), "localization": str(localization.relative_to(ROOT)), "native_review": native, "deflated_renderer_unchanged_since_passed_43_checks": True, "full_regression_rerun": False, "full_product_acceptance": False})
def matching_processes():
    result = subprocess.run(["ps", "-axo", "pid=,comm="], capture_output=True, text=True)
    assert result.returncode == 0, "Require readable process state before moving an App."
    return [line.strip() for line in result.stdout.splitlines() if "/build/BalloonSpace-2.1.0.app/Contents/MacOS/BalloonSpace" in line]
assert not matching_processes(), "Preserve any user process running from the package being replaced."
app = ROOT / "build/BalloonSpace-2.1.0.app"
old = ROOT / "build/BalloonSpace-2.1.0-build21.app"
assert app.is_dir() and not old.exists()
assert plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleVersion"] == "21"
assert plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())["CFBundleVersion"] == "22"
preserved = {"original_path": str(app), "preserved_path": str(old), "files": {str(p.relative_to(app)): sha(p) for p in sorted(app.rglob("*")) if p.is_file()}}
app.rename(old)
assert all(sha(old / relative) == value for relative, value in preserved["files"].items())
save("preserved-build21.json", preserved)
save("source-hashes-before.json", frozen)
report = {"status": "running", "started_at": stamp(), "head": head, "runner_sha256": sha(Path(__file__)), "build_jobs": 4, "performance_tasks": False, "app_started": False, "svg_draft_ui_evidence": str(evidence.relative_to(ROOT)), "full_regression_rerun": False}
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
    command = ["python3", "scripts/dev/verify_release_app.py", str(app), "--version", "2.1.0", "--build", "22", "--revision", head[:7], "--output", str(HERE / "verification.json")]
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
