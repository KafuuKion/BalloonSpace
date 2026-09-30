"""Frozen numerical checks first; trajectory timings run without concurrent tests."""
from datetime import datetime, timezone
import hashlib
import json
import os
import signal
from pathlib import Path
import subprocess
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]


def utc():
    return datetime.now(timezone.utc).isoformat()


def source_hashes():
    paths = sorted(list((ROOT / "Sources").rglob("*.swift")) + list((ROOT / "Tests").rglob("*.swift")) + list((ROOT / "Resources").rglob("*.balloonmesh")) + [ROOT / "Package.swift", ROOT / "packaging/Info.plist"])
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}


def main():
    frozen = json.loads((HERE / "inputs.json").read_text())
    assert source_hashes() == frozen["source_sha256"], "Sources changed after preparation"
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    assert head == frozen["head"], "HEAD changed after preparation"
    manifest = HERE / "run-summary.json"
    assert not manifest.exists(), "Refusing to replace an existing run"
    env = dict(os.environ, BALLOON_SLOW_TESTS="1", VECLIB_MAXIMUM_THREADS="1")
    env.pop("BALLOON_FRAME_CADENCE_DIAGNOSTICS", None)
    env.pop("BALLOON_SPARSE_BUFFER_NIL_BENCH", None)
    env.pop("BALLOON_SPARSE_BUFFER_TRAJECTORY", None)
    env.pop("BALLOON_WORLD2_SPARSE_BASE_BUFFER", None)
    env.pop("BALLOON_SCHUR_TRAJECTORY", None)
    env.pop("BALLOON_COHORT_TRAJECTORY", None)
    env.pop("BALLOON_SCHUR_FOURMESH_600", None)
    env.pop("BALLOON_COHORT_NIL_BENCH", None)
    env.pop("BALLOON_EDGE_CACHE_BENCH", None)
    env.pop("BALLOON_EDGE_CACHE_TRAJECTORY", None)
    env["BALLOON_SCHUR_FOURMESH_OUTPUT"] = str(HERE / "schur-fourmesh-data")
    env["BALLOON_TEST_REVISION"] = head
    base = ["swift", "test", "-c", "release", "--skip-build", "--disable-sandbox"]
    gui = ['DisplayRebuildTests', 'ClickFlickerTests', 'SameFrameSkipTests', 'VerticalDualDisplayTests', 'RenderSurfaceTests', 'FrameLoopProbeTests', 'WindowContactRendererGeometryTests']
    commands = [
        ("build", ["swift", "build", "-c", "release", "--build-tests", "--jobs", "4", "-Xswiftc", "-enable-testing", "--disable-sandbox"]),
        ("full-slow-nine-workers", base + ["--parallel", "--num-workers", "9"] + [value for name in gui for value in ["--skip", name]]),
        ("shared-screen-serial", base + ["--filter", "|".join(gui)]),
        ("buffer-independent-collision-benchmark-exclusive", base + ["--filter", "SparseBufferNilObserverBenchmarkTests"]),
    ]
    result = {"head": head, "started_at_utc": utc(), "runner_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(), "requested_environment": {"BALLOON_SLOW_TESTS": "1", "VECLIB_MAXIMUM_THREADS": "1", "BALLOON_FRAME_CADENCE_DIAGNOSTICS": None, "BALLOON_SCHUR_TRAJECTORY": None, "BALLOON_COHORT_TRAJECTORY": None, "BALLOON_SCHUR_FOURMESH_600": None, "BALLOON_COHORT_NIL_BENCH": "exclusive benchmark stage only", "BALLOON_EDGE_CACHE_BENCH": None, "BALLOON_EDGE_CACHE_TRAJECTORY": None, "BALLOON_SCHUR_FOURMESH_OUTPUT": str(HERE / "schur-fourmesh-data"), "BALLOON_TEST_REVISION": head}, "stages": []}
    manifest.write_text(json.dumps(result, indent=2))
    for name, command in commands:
        assert source_hashes() == frozen["source_sha256"], "Source drift between stages"
        print(f"Starting {name}", flush=True)
        stage = {"name": name, "argv": command, "started_at_utc": utc()}
        stage_env = dict(env)
        if name == "buffer-independent-collision-benchmark-exclusive": stage_env["BALLOON_SPARSE_BUFFER_NIL_BENCH"] = "1"
        stage["environment_overrides"] = {key: stage_env.get(key) for key in ["BALLOON_COHORT_NIL_BENCH", "BALLOON_SPARSE_BUFFER_NIL_BENCH", "BALLOON_SPARSE_BUFFER_TRAJECTORY", "BALLOON_WORLD2_SPARSE_BASE_BUFFER", "VECLIB_MAXIMUM_THREADS"]}
        started = time.monotonic()
        with (HERE / f"{name}.stdout.log").open("w") as log, (HERE / f"{name}.stderr.log").open("w") as error:
            child = subprocess.Popen(command, cwd=ROOT, env=stage_env, stdout=log, stderr=error, start_new_session=True)
            deadline = 300 if name == "build" else 240
            stage["timeout_s"] = deadline
            try:
                child.wait(timeout=deadline)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGTERM)
                try: child.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    os.killpg(child.pid, signal.SIGKILL); child.wait()
                stage["timed_out"] = True
        stage.update(exit_code=child.returncode, finished_at_utc=utc(), wall_s=time.monotonic() - started)
        result["stages"].append(stage)
        manifest.write_text(json.dumps(result, indent=2))
        print(f"Finished {name}: exit={child.returncode}, wall={stage['wall_s']:.3f}s", flush=True)
        if child.returncode != 0 or stage.get("timed_out"):
            break
    after = source_hashes()
    (HERE / "source-hashes-after.json").write_text(json.dumps(after, indent=2))
    result.update(finished_at_utc=utc(), source_drift=after != frozen["source_sha256"], head_drift=head != subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip())
    result["passed"] = len(result["stages"]) == len(commands) and all(s["exit_code"] == 0 and not s.get("timed_out") for s in result["stages"]) and not result["source_drift"] and not result["head_drift"]
    manifest.write_text(json.dumps(result, indent=2))
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
