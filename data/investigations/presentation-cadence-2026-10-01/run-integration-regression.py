"""Build first, run pure tests with nine workers, then run shared-screen suites serially."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
GUI = ["DisplayRebuildTests", "ClickFlickerTests", "SameFrameSkipTests", "VerticalDualDisplayTests", "RenderSurfaceTests", "FrameLoopProbeTests", "WindowContactRendererGeometryTests"]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def utc():
    return datetime.now(timezone.utc).isoformat()


def sources():
    paths = sorted(list((ROOT / "Sources").rglob("*.swift")) + list((ROOT / "Tests").rglob("*.swift")) + [ROOT / "Package.swift", ROOT / "packaging/Info.plist"])
    return {str(path.relative_to(ROOT)): sha(path) for path in paths}


def main():
    out = HERE / "integration-regression"
    out.mkdir(exist_ok=False)
    inputs = sources()
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    (out / "source-hashes-before.json").write_text(json.dumps(inputs, indent=2))
    (out / "tracked-worktree-at-start.diff").write_bytes(subprocess.check_output(["git", "diff", "HEAD", "--", "Sources", "Tests", "Package.swift", "packaging/Info.plist"], cwd=ROOT))
    for rel in ["Sources/BalloonSpace/FrameCadenceDiagnostics.swift", "Sources/BalloonSpace/BalloonRenderer.swift", "Sources/BalloonSpace/LayerManager.swift", "Sources/BalloonSpace/AppDelegate.swift", "Sources/BalloonSpace/IPCCommands.swift", "Tests/BalloonSpaceTests/FrameCadenceDiagnosticsTests.swift"]:
        dest = out / "source-at-start" / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / rel, dest)
    env = dict(os.environ, BALLOON_SLOW_TESTS="1", VECLIB_MAXIMUM_THREADS="1")
    env.pop("BALLOON_FRAME_CADENCE_DIAGNOSTICS", None)
    base = ["swift", "test", "-c", "release", "--skip-build", "--disable-sandbox"]
    targeted = "FrameCadenceDiagnosticsTests|IslandParallelProductConfigurationTests|WindowContactRenderGeometryTests|ClickThroughLayerTests|DockGeometryTests|InputRouterTests|DisplayRebuildTests"
    commands = [
        ("build", ["swift", "build", "-c", "release", "--build-tests", "--jobs", "4", "-Xswiftc", "-enable-testing"]),
        ("counter-and-product", base + ["--parallel", "--num-workers", "9", "--filter", targeted, "--skip", "DisplayRebuildTests"]),
        ("full-slow", base + ["--parallel", "--num-workers", "9"] + [item for name in GUI for item in ["--skip", name]]),
        ("shared-screen-serial", base + ["--filter", "|".join(GUI)]),
    ]
    result = {"head": head, "started_at_utc": utc(), "requested_environment": {"BALLOON_SLOW_TESTS": "1", "VECLIB_MAXIMUM_THREADS": "1", "BALLOON_FRAME_CADENCE_DIAGNOSTICS": None}, "compiler_workers": 4, "test_workers": 9, "shared_screen_suites_serial": GUI, "stages": []}
    manifest = out / "run-summary.json"
    manifest.write_text(json.dumps(result, indent=2))
    for name, command in commands:
        print(f"Starting {name}", flush=True)
        stage = {"name": name, "argv": command, "started_at_utc": utc()}
        started = time.monotonic()
        with (out / f"{name}.log").open("w") as log:
            child = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
        stage.update(exit_code=child.returncode, finished_at_utc=utc(), wall_s=time.monotonic() - started)
        result["stages"].append(stage)
        manifest.write_text(json.dumps(result, indent=2))
        print(f"Finished {name}: exit={child.returncode}, wall={stage['wall_s']:.3f}s", flush=True)
        if child.returncode != 0:
            break
    after = sources()
    (out / "source-hashes-after.json").write_text(json.dumps(after, indent=2))
    result.update(finished_at_utc=utc(), source_drift=inputs != after,
                  head_drift=head != subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip())
    result["passed"] = len(result["stages"]) == len(commands) and all(stage["exit_code"] == 0 for stage in result["stages"]) and not result["source_drift"] and not result["head_drift"]
    manifest.write_text(json.dumps(result, indent=2))
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
