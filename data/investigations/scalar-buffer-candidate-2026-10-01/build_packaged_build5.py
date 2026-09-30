"""Preserve build4, package committed build5 for diagnostics, verify identity/resources."""
from datetime import datetime, timezone
import hashlib
import json
import os
import signal
from pathlib import Path
import plistlib
import subprocess
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    out = HERE / "packaging-build5"
    out.mkdir(exist_ok=False)
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    tracked = subprocess.check_output(["git", "diff", "HEAD", "--", "Sources", "Tests", "Package.swift", "packaging/Info.plist"], cwd=ROOT)
    untracked = subprocess.check_output(["git", "ls-files", "--others", "--exclude-standard", "Sources", "Tests"], cwd=ROOT)
    if tracked or untracked:
        raise SystemExit("production/test changes must be committed before packaging")
    status = subprocess.run(["pgrep", "-x", "BalloonSpace"], capture_output=True, text=True)
    if status.returncode != 1 or status.stderr:
        raise SystemExit("exact process check did not prove BalloonSpace absent")
    app = ROOT / "build/BalloonSpace-2.1.0.app"
    prior = ROOT / "build/BalloonSpace-2.1.0-build4.app"
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if info["CFBundleShortVersionString"] != "2.1.0" or info["CFBundleVersion"] != "4" or prior.exists():
        raise SystemExit("unexpected build4 package or preserve destination already exists")
    app.rename(prior)
    before = {str(p.relative_to(ROOT)): sha(p) for p in sorted((ROOT / "Sources").rglob("*.swift"))}
    manifest = {"revision": head, "preserved_package": str(prior), "exact_process_check_exit": status.returncode, "started_at_utc": datetime.now(timezone.utc).isoformat(), "build_jobs": 4, "source_hashes": before, "command": ["./scripts/build_app.sh", "release"]}
    path = out / "build.json"
    path.write_text(json.dumps(manifest, indent=2))
    env = dict(os.environ, BALLOON_BUILD_JOBS="4")
    start = time.monotonic()
    with (out / "release-build.log").open("w") as log:
        result = subprocess.Popen(manifest["command"], cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        try: result.wait(timeout=300)
        except subprocess.TimeoutExpired:
            os.killpg(result.pid, signal.SIGTERM)
            try: result.wait(timeout=3)
            except subprocess.TimeoutExpired:
                os.killpg(result.pid, signal.SIGKILL); result.wait()
            manifest["timed_out"] = True
    manifest.update(build_exit=result.returncode, build_wall_s=time.monotonic() - start, finished_at_utc=datetime.now(timezone.utc).isoformat())
    after = {str(p.relative_to(ROOT)): sha(p) for p in sorted((ROOT / "Sources").rglob("*.swift"))}
    manifest["source_drift"] = before != after
    manifest["head_drift"] = head != subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    path.write_text(json.dumps(manifest, indent=2))
    if result.returncode != 0 or manifest.get("timed_out") or manifest["source_drift"] or manifest["head_drift"]:
        return 1
    command = ["python3", "scripts/dev/verify_release_app.py", str(app), "--version", "2.1.0", "--build", "5", "--revision", head[:7], "--output", str(out / "verification.json")]
    manifest["verification_command"] = command
    with (out / "verification-command.log").open("w") as log:
        verification = subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    manifest["verification_exit"] = verification.returncode
    path.write_text(json.dumps(manifest, indent=2))
    print(json.dumps({k: manifest[k] for k in ["revision", "build_exit", "build_wall_s", "source_drift", "head_drift", "verification_exit"]}), flush=True)
    return verification.returncode


if __name__ == "__main__":
    raise SystemExit(main())
