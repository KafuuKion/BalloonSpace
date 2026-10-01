#!/usr/bin/env python3
"""One exclusive build, followed by parallel functional tests and serial screen tests."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import time
import xml.etree.ElementTree as ET
from serial_xctest_log import write_xunit
from feature_test_inventory import feature_methods
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
PARALLEL = ["InputRouterTests", "ConnectionRestorationTests", "PersistenceAndIPCTests",
            "PowerGovernorTests", "PowerRuntimeControllerTests", "SettingsTests",
            "WindowLifecycleEventTests", "WindowLifecycleSceneTests", "World2SnapshotReadbackTests",
            "WindowEdgeAnchorTests", "WindowEdgeConnectionTests", "WindowEdgePersistenceTests",
            "ApplicationEnergySourceMonitorTests", "ApplicationEnergySourceControllerTests",
            "ApplicationEnergySettingsTests", "ApplicationEnergyPowerGovernorTests", "ConnectionBandTests",
            "ConnectionHitTests", "SingleConnectionDisconnectTests", "ScopedConnectionCommandQueueTests",
            "ClickThroughLayerTests", "AttachmentTests", "WorldTests", "World2BackendCandidateTests"]
SERIAL = ["ContextMenuTests", "MenuStructureTests", "DisplayRebuildTests", "ClickFlickerTests",
          "SameFrameSkipTests", "VerticalDualDisplayTests", "RenderSurfaceTests", "FrameLoopProbeTests",
          "WindowContactRendererGeometryTests", "SingleConnectionInteractionTests"]
NEW_FILES = ["Tests/BalloonCoreTests/WindowEdgeAnchorTests.swift",
             "Tests/BalloonWorld2Tests/WindowEdgeConnectionTests.swift",
             "Tests/BalloonSpaceTests/WindowEdgePersistenceTests.swift",
             "Tests/BalloonSpaceTests/ApplicationEnergySourceMonitorTests.swift",
             "Tests/BalloonSpaceTests/ApplicationEnergySourceControllerTests.swift",
             "Tests/BalloonSpaceTests/ApplicationEnergySettingsTests.swift",
             "Tests/BalloonSpaceTests/ApplicationEnergyPowerGovernorTests.swift",
             "Tests/BalloonSpaceTests/ContextMenuTests.swift",
             "Tests/BalloonSpaceTests/InputRouterTests.swift",
             "Tests/BalloonCoreTests/ConnectionHitTests.swift",
             "Tests/BalloonWorld2Tests/SingleConnectionDisconnectTests.swift",
             "Tests/BalloonSpaceTests/SingleConnectionInteractionTests.swift",
             "Tests/BalloonSpaceTests/ScopedConnectionCommandQueueTests.swift"]

def stamp():
    return datetime.now(timezone.utc).isoformat()

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def save(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")

def inputs():
    files = [ROOT / "Package.swift"]
    for directory in ["Sources", "Tests", "Resources", "packaging"]:
        files += [p for p in (ROOT / directory).rglob("*") if p.is_file() and not p.is_symlink() and p.name != ".DS_Store"]
    return {str(p.relative_to(ROOT)): sha(p) for p in sorted(files)}

def parse_xml(path, suites):
    tree = ET.parse(path)
    cases = tree.findall(".//testcase")
    identifiers = [(c.attrib.get("classname", ""), c.attrib.get("name", "")) for c in cases]
    assert cases and len(identifiers) == len(set(identifiers)), "Empty or duplicate XCTest records"
    assert all(c.rsplit(".", 1)[-1] in suites for c, _ in identifiers), "Unexpected suite in filter"
    failures = [dict(c.attrib) for c in cases if c.find("failure") is not None or c.find("error") is not None]
    skipped = [dict(c.attrib) for c in cases if c.find("skipped") is not None]
    return {"tests": len(cases), "failures_or_errors": failures, "skipped": skipped,
            "passed": len(cases) - len(failures) - len(skipped), "identifiers": identifiers}

def run(command, env, output, deadline):
    began = time.monotonic()
    result = {"command": command, "started_at": stamp()}
    with output.open("wb") as log:
        process = subprocess.Popen(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            result["exit_code"] = process.wait(timeout=deadline)
        except subprocess.TimeoutExpired:
            result["timed_out"] = True
            os.killpg(process.pid, signal.SIGTERM)
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait(timeout=10)
            result["exit_code"] = process.returncode
    result.update(finished_at=stamp(), wall_seconds=time.monotonic() - began, log_sha256=sha(output))
    return result

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--run-id", required=True)
    args = parser.parse_args()
    assert re.fullmatch(r"[a-z0-9][a-z0-9-]{0,63}", args.run_id)
    destination = HERE / "runs" / args.run_id
    assert not destination.exists(), "Use a new run ID to preserve prior evidence"
    required = feature_methods(ROOT, NEW_FILES)
    assert all(cls in PARALLEL + SERIAL for cls, _ in required)
    destination.mkdir(parents=True)
    frozen = inputs()
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    env = os.environ.copy()
    removed = [key for key in env if key.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_"))]
    for key in removed:
        env.pop(key)
    env["VECLIB_MAXIMUM_THREADS"] = "1"
    report = {"started_at": stamp(), "head": head, "runner_sha256": sha(Path(__file__)),
              "input_count": len(frozen), "parallel_suites": PARALLEL, "serial_suites": SERIAL,
              "removed_opt_in_environment_names": removed, "requested_veclib_maximum_threads": 1,
              "required_feature_method_count": len(required), "status": "running", "stages": {}}
    save(destination / "source-hashes-before.json", frozen)
    save(destination / "execution.json", report)
    try:
        base = ["swift", "test", "--disable-sandbox", "-c", "release", "--skip-build", "-Xswiftc", "-enable-testing"]
        stages = [
            ("build", ["swift", "build", "--disable-sandbox", "-c", "release", "--build-tests", "--jobs", "4", "-Xswiftc", "-enable-testing"], 600, None),
            ("parallel", base + ["--parallel", "--num-workers", "9", "--filter", "(^|\\.)(" + "|".join(PARALLEL) + ")/", "--skip", "World2BackendCandidateTests/testRoundBunnyProductFrameCostBreakdown", "--xunit-output", str(destination / "parallel.xml")], 600, PARALLEL),
            ("serial", base + ["--filter", "(^|\\.)(" + "|".join(SERIAL) + ")/", "--xunit-output", str(destination / "serial.xml")], 240, SERIAL)]
        observed = set()
        skipped_methods = set()
        for name, command, deadline, suites in stages:
            assert inputs() == frozen, "Source inputs changed before stage"
            print("START " + name, flush=True)
            result = run(command, env, destination / (name + ".log"), deadline)
            report["stages"][name] = result
            save(destination / "execution.json", report)
            assert result["exit_code"] == 0 and not result.get("timed_out"), name + " failed; see raw log"
            if suites:
                xml_path = destination / (name + ".xml")
                result["xunit_origin"] = "swiftpm"
                if name == "serial" and not xml_path.exists():
                    write_xunit(destination / "serial.log", xml_path)
                    result["xunit_origin"] = "derived-from-serial-xctest-log"
                result["xunit"] = parse_xml(xml_path, suites)
                assert not result["xunit"]["failures_or_errors"], name + " contains XCTest failures"
                observed.update((c.rsplit(".", 1)[-1], n) for c, n in result["xunit"]["identifiers"])
                skipped_methods.update((c["classname"].rsplit(".", 1)[-1], c["name"]) for c in result["xunit"]["skipped"])
                print("DONE " + name + " tests=" + str(result["xunit"]["tests"]) + " passed=" + str(result["xunit"]["passed"]), flush=True)
            else:
                print("DONE build", flush=True)
            save(destination / "execution.json", report)
            assert inputs() == frozen, "Source inputs changed during stage"
        assert required <= observed, "New test methods were missed by filter"
        assert not required & skipped_methods, "Required feature methods were skipped"
        assert subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip() == head
        report["status"] = "functional-regression-passed-only"
        report["required_feature_methods_observed"] = len(required & observed)
    except BaseException as error:
        report.update(status="failed", failure=str(error))
        raise
    finally:
        final = inputs()
        save(destination / "source-hashes-after.json", final)
        report.update(finished_at=stamp(), inputs_unchanged=final == frozen)
        save(destination / "execution.json", report)

if __name__ == "__main__":
    main()
