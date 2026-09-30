"""Exclusive longer trajectory check against the same frozen candidate."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def utc():
    return datetime.now(timezone.utc).isoformat()


def hashes():
    paths = sorted(list((ROOT / "Sources").rglob("*.swift")) + list((ROOT / "Tests").rglob("*.swift")) + [ROOT / "Package.swift", ROOT / "packaging/Info.plist"])
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}


def main():
    frozen = json.loads((HERE / "initial-regression/inputs.json").read_text())
    assert hashes() == frozen["source_sha256"]
    assert json.loads((HERE / "initial-regression/run-summary.json").read_text())["passed"]
    out = HERE / "extended-trajectory"
    out.mkdir(exist_ok=False)
    env = dict(os.environ, VECLIB_MAXIMUM_THREADS="1", BALLOON_HOTSPOT_TRAJECTORY="1", BALLOON_SLOW_TESTS="1")
    env.pop("BALLOON_FRAME_CADENCE_DIAGNOSTICS", None)
    argv = ["swift", "test", "-c", "release", "--skip-build", "--disable-sandbox", "--filter", "KernelHotspotOptimizationTests.*Trajectory"]
    result = {"started_at_utc": utc(), "head": frozen["head"], "argv": argv, "runner_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(), "requested_environment": {"VECLIB_MAXIMUM_THREADS": "1", "BALLOON_HOTSPOT_TRAJECTORY": "1", "BALLOON_SLOW_TESTS": "1"}, "frames_per_case": 600, "exclusive_performance": True}
    (out / "run-summary.json").write_text(json.dumps(result, indent=2))
    start = time.monotonic()
    with (out / "trajectory.log").open("w") as log:
        child = subprocess.run(argv, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=600)
    result.update(finished_at_utc=utc(), wall_s=time.monotonic() - start, exit_code=child.returncode, source_drift=hashes() != frozen["source_sha256"], head_drift=frozen["head"] != subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip())
    result["passed"] = child.returncode == 0 and not result["source_drift"] and not result["head_drift"]
    (out / "run-summary.json").write_text(json.dumps(result, indent=2))
    print(json.dumps(result, indent=2))
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
