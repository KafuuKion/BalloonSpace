"""Reuse the frozen Release binary for full slow tests and serial display tests."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
GUI = ["DisplayRebuildTests", "ClickFlickerTests", "SameFrameSkipTests", "VerticalDualDisplayTests", "RenderSurfaceTests", "FrameLoopProbeTests", "WindowContactRendererGeometryTests"]


def utc():
    return datetime.now(timezone.utc).isoformat()


def hashes():
    paths = sorted(list((ROOT / "Sources").rglob("*.swift")) + list((ROOT / "Tests").rglob("*.swift")) + [ROOT / "Package.swift", ROOT / "packaging/Info.plist"])
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}


def main():
    frozen = json.loads((HERE / "initial-regression/inputs.json").read_text())
    assert hashes() == frozen["source_sha256"]
    assert json.loads((HERE / "initial-regression/run-summary.json").read_text())["passed"]
    out = HERE / "product-regression"
    out.mkdir(exist_ok=False)
    env = dict(os.environ, VECLIB_MAXIMUM_THREADS="1", BALLOON_SLOW_TESTS="1")
    env.pop("BALLOON_FRAME_CADENCE_DIAGNOSTICS", None)
    env.pop("BALLOON_HOTSPOT_TRAJECTORY", None)
    base = ["swift", "test", "-c", "release", "--skip-build", "--disable-sandbox"]
    commands = [("full-slow-nine-workers", base + ["--parallel", "--num-workers", "9"] + [v for name in GUI for v in ["--skip", name]]), ("shared-screen-serial", base + ["--filter", "|".join(GUI)])]
    result = {"started_at_utc": utc(), "head": frozen["head"], "runner_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(), "source_freeze": str(HERE / "initial-regression/inputs.json"), "requested_environment": {"VECLIB_MAXIMUM_THREADS": "1", "BALLOON_SLOW_TESTS": "1", "BALLOON_HOTSPOT_TRAJECTORY": None}, "stages": []}
    manifest = out / "run-summary.json"
    manifest.write_text(json.dumps(result, indent=2))
    for name, argv in commands:
        assert hashes() == frozen["source_sha256"]
        print(f"Starting {name}", flush=True)
        start = time.monotonic()
        stage = {"name": name, "argv": argv, "started_at_utc": utc()}
        with (out / f"{name}.log").open("w") as log:
            child = subprocess.run(argv, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=1200)
        stage.update(finished_at_utc=utc(), wall_s=time.monotonic() - start, exit_code=child.returncode)
        result["stages"].append(stage)
        manifest.write_text(json.dumps(result, indent=2))
        print(f"Finished {name}: exit={child.returncode}, wall={stage['wall_s']:.3f}s", flush=True)
        if child.returncode != 0:
            break
    result.update(finished_at_utc=utc(), source_drift=hashes() != frozen["source_sha256"], head_drift=frozen["head"] != subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip())
    result["passed"] = len(result["stages"]) == 2 and all(s["exit_code"] == 0 for s in result["stages"]) and not result["source_drift"] and not result["head_drift"]
    manifest.write_text(json.dumps(result, indent=2))
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
