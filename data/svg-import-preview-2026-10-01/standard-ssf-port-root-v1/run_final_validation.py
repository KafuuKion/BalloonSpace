#!/usr/bin/env python3
"""Validate the integrated package once and each refusal in an isolated child."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import hashlib
import importlib.util
import json
import os
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BASE = HERE.parent


def load(name, path, package=False):
    spec = importlib.util.spec_from_file_location(name, path, submodule_search_locations=[str(path.parent)] if package else None)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def tools():
    helper = load("root_positive_comparison_helper", HERE / "run_positive_comparison.py")
    harness = load("root_negative_harness", BASE / "standard-ssf-negative-tests-preparation-v2/negative_cases.py")
    return helper, harness


def child(mode, out, case_name=None):
    helper, harness = tools()
    package = ROOT / "scripts/ssf_standard/__init__.py"
    module = load("integrated_standard_ssf", package, package=True)
    paths = helper.frozen_inputs()
    mesh_path = paths["round.balloonmesh"]
    data = mesh_path.read_bytes()
    params = json.loads(paths["round.ssf.json"].read_bytes())["params"]
    limits = module.ResourceLimits(8 * 1024 * 1024, 4096, 4096, 20000, 500000, 2000000, 1024, 64)
    out.mkdir(exist_ok=False)
    if mode == "positive":
        result = module.generate_standard_mesh(data, expected_input_sha256=helper.sha(data), source_id=str(mesh_path), recipe_id=module.RECIPE_ID, params=params, limits=limits)
        oracle = HERE / "positive-comparison-v1/oracle"
        report = {"status": result.status, "inputSHA256": result.input_sha256, "oracleReused": str(oracle), "differences": []}
        for name, payload in [("generated.balloonmesh", result.mesh_bytes), ("generated.ssf.json", result.sidecar_bytes)]:
            (out / name).write_bytes(payload)
            old = (oracle / name).read_bytes()
            counts = {"numericLeaves": 0, "allLeaves": 0}
            diff = helper.differences(json.loads(old), json.loads(payload), name, counts)
            report[name] = {"byteEqual": old == payload, "sha256": helper.sha(payload), **counts}
            report["differences"].extend(diff)
        report["passed"] = result.status == "generatedUncertified" and not report["differences"] and all(report[name]["byteEqual"] for name in ["generated.balloonmesh", "generated.ssf.json"])
    elif mode == "negative":
        report = harness.run_cases(module, data, params, limits, "explicit post-generated regression input", case_names=[case_name])
        report["passed"] = report["attempted_calls"] == 1 and report["generation_attempts"] == 0 and not report["unexpected_successes"] and all(item["matched"] for item in report["results"])
    elif mode == "error-parity":
        raw = json.loads(data)
        raw["nozzle"]["axis"] = {"x": 0.0, "y": 1.0}
        changed = json.dumps(raw, separators=(",", ":")).encode()
        fixture = out / "flipped-axis.balloonmesh"
        fixture.write_bytes(changed)
        for name in ["areatable_replica", "hole_bem"]:
            load(name, paths[name + ".py"])
        original = load("frozen_error_parity_generator", paths["ssf_generator_rn3.py"])
        observed = {}
        for kind, call in [
            ("oracle", lambda: original.generate(str(fixture), params=dict(params), cache=None)),
            ("port", lambda: module.generate_standard_mesh(changed, expected_input_sha256=helper.sha(changed), source_id=str(fixture), recipe_id=module.RECIPE_ID, params=params, limits=limits)),
        ]:
            try:
                call()
                observed[kind] = {"unexpectedSuccess": True}
            except Exception as exc:
                observed[kind] = {"type": type(exc).__name__, "code": getattr(exc, "code", None), "detail": getattr(exc, "detail", None)}
        report = {"observed": observed, "passed": observed["oracle"] == observed["port"] and observed["oracle"].get("type") == "GenerationFailure", "inputSHA256": helper.sha(changed)}
    else:
        raise ValueError(mode)
    (out / "result.json").write_text(json.dumps(report, indent=2, default=float) + "\n")
    print(json.dumps({"mode": mode, "case": case_name, "passed": report["passed"]}))
    raise SystemExit(0 if report["passed"] else 1)


def main():
    helper, harness = tools()
    out = HERE / (sys.argv[1] if len(sys.argv) > 1 else "final-validation-v1")
    out.mkdir(exist_ok=False)
    before = helper.snapshot()
    (out / "inputs-before.json").write_text(json.dumps(before, indent=2) + "\n")
    env = os.environ.copy()
    for key in list(env):
        if key.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_")):
            env.pop(key)
    env.update(PYTHONDONTWRITEBYTECODE="1", OPENBLAS_NUM_THREADS="1", OMP_NUM_THREADS="1", VECLIB_MAXIMUM_THREADS="1", MKL_NUM_THREADS="1")

    def run(mode, name, case=None):
        command = [sys.executable, str(Path(__file__).resolve()), "--child", mode, str(out / name)] + ([case] if case else [])
        with (out / (name + ".log")).open("w") as log:
            t0 = time.monotonic()
            result = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=180)
        return {"mode": mode, "name": name, "case": case, "command": command, "exitCode": result.returncode, "elapsedSeconds": time.monotonic() - t0}

    stages = [run("positive", "positive")]
    if stages[0]["exitCode"] == 0:
        names = [spec["name"] for spec in harness._cases()]
        assert len(names) == len(set(names)) == 33
        with ThreadPoolExecutor(max_workers=9) as pool:
            stages.extend(pool.map(lambda item: run("negative", f"negative-{item[0]:02d}", item[1]), enumerate(names)))
        stages.append(run("error-parity", "error-parity"))
    after = helper.snapshot()
    (out / "inputs-after.json").write_text(json.dumps(after, indent=2) + "\n")
    report = {"processCases": len(stages), "negativeWorkers": 9, "blasThreadsPerProcess": 1, "inputsUnchanged": before == after, "stages": stages, "historicalNormalReproduced": False, "certificationExecuted": False, "appStarted": False, "holesExecuted": False}
    report["passed"] = len(stages) == 35 and all(stage["exitCode"] == 0 for stage in stages) and before == after
    (out / "summary.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({key: value for key, value in report.items() if key != "stages"}), flush=True)
    raise SystemExit(0 if report["passed"] else 1)


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--child":
        child(sys.argv[2], Path(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else None)
    else:
        main()
