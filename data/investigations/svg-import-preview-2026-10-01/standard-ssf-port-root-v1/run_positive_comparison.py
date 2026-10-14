#!/usr/bin/env python3
"""Compare the frozen function and bytes port on the same explicit regression input."""
from pathlib import Path
import hashlib
import importlib.util
import json
import os
import struct
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[4]
BASE = ROOT / "data/investigations/svg-import-preview-2026-10-01"
FREEZE = BASE / "standard-ssf-reference-freeze-v1"
PREP = BASE / "standard-ssf-port-preparation-v1"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def load_module(name, path, package=False):
    spec = importlib.util.spec_from_file_location(
        name, path, submodule_search_locations=[str(path.parent)] if package else None
    )
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def frozen_inputs():
    manifest = json.loads((FREEZE / "manifest.json").read_text())
    paths = {}
    for entry in manifest["files"]:
        path = FREEZE / entry["frozenPath"]
        data = path.read_bytes()
        assert len(data) == entry["bytes"] and sha(data) == entry["sha256"]
        paths[Path(entry["source"]).name] = path
    return paths


def child(mode, out):
    out.mkdir(exist_ok=False)
    paths = frozen_inputs()
    mesh_path = paths["round.balloonmesh"]
    data = mesh_path.read_bytes()
    params = json.loads(paths["round.ssf.json"].read_bytes())["params"]
    if mode == "oracle":
        for name in ["areatable_replica", "hole_bem"]:
            load_module(name, paths[name + ".py"])
        module = load_module("frozen_standard_generator", paths["ssf_generator_rn3.py"])
        t0 = time.monotonic()
        asset, sidecar, _ = module.generate(str(mesh_path), params=dict(params), cache=None)
        elapsed = time.monotonic() - t0
        mesh = json.dumps(asset, separators=(",", ":"), allow_nan=False).encode()
        sc = json.dumps(sidecar, indent=1, default=float, allow_nan=False).encode()
        status = "frozen original function result; uncertified"
    elif mode == "port":
        package = PREP / "package/standard_ssf_port/__init__.py"
        module = load_module("candidate_standard_ssf_port", package, package=True)
        limits = module.ResourceLimits(8 * 1024 * 1024, 4096, 4096, 20000, 500000, 2000000, 1024, 64)
        t0 = time.monotonic()
        result = module.generate_standard_mesh(
            data, expected_input_sha256=sha(data), source_id=str(mesh_path),
            recipe_id=module.RECIPE_ID, params=params, limits=limits
        )
        elapsed = time.monotonic() - t0
        assert result.status == "generatedUncertified" and result.input_sha256 == sha(data)
        mesh, sc, status = result.mesh_bytes, result.sidecar_bytes, result.status
    else:
        raise ValueError(mode)
    for name, payload in [("generated.balloonmesh", mesh), ("generated.ssf.json", sc)]:
        with (out / name).open("xb") as file:
            file.write(payload)
    import numpy
    report = {
        "mode": mode, "python": sys.version, "numpy": numpy.__version__,
        "inputRole": "post-generated round-v3 mesh used as standard-state regression input; not historical normal",
        "inputSHA256": sha(data), "sourceId": str(mesh_path), "status": status,
        "meshSHA256": sha(mesh), "sidecarSHA256": sha(sc), "elapsedSeconds": elapsed,
        "blasThreadEnvironment": {key: os.environ.get(key) for key in [
            "OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS", "VECLIB_MAXIMUM_THREADS", "MKL_NUM_THREADS"
        ]}, "legacyMainCalled": False, "certificationCalled": False, "passiveReportCalled": False,
    }
    (out / "execution.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({key: report[key] for key in ["mode", "status", "meshSHA256", "sidecarSHA256"]}))


def differences(a, b, path="$", counts=None):
    if counts is None:
        counts = {"numericLeaves": 0, "allLeaves": 0}
    if type(a) is not type(b):
        return [{"path": path, "kind": "type", "old": type(a).__name__, "new": type(b).__name__}]
    if isinstance(a, dict):
        if set(a) != set(b):
            return [{"path": path, "kind": "keys", "oldOnly": sorted(set(a) - set(b)), "newOnly": sorted(set(b) - set(a))}]
        return [diff for key in a for diff in differences(a[key], b[key], path + "." + key, counts)]
    if isinstance(a, list):
        if len(a) != len(b):
            return [{"path": path, "kind": "length", "old": len(a), "new": len(b)}]
        return [diff for index, value in enumerate(a) for diff in differences(value, b[index], path + f"[{index}]", counts)]
    counts["allLeaves"] += 1
    if type(a) in (int, float):
        counts["numericLeaves"] += 1
    same = struct.pack("!d", a) == struct.pack("!d", b) if type(a) is float else a == b
    return [] if same else [{"path": path, "kind": "value", "old": a, "new": b}]


def snapshot():
    paths = [ROOT / "Package.swift"]
    for folder in ["Sources", "Tests", "Resources", "scripts"]:
        paths.extend(p for p in (ROOT / folder).rglob("*") if p.is_file() and "__pycache__" not in p.parts)
    paths.extend(p for folder in [FREEZE, PREP] for p in folder.rglob("*") if p.is_file() and "__pycache__" not in p.parts)
    return {str(p.relative_to(ROOT)): sha(p.read_bytes()) for p in sorted(paths)}


def main():
    out = Path(__file__).parent / (sys.argv[1] if len(sys.argv) > 1 else "positive-comparison-v1")
    out.mkdir(exist_ok=False)
    before = snapshot()
    (out / "inputs-before.json").write_text(json.dumps(before, indent=2) + "\n")
    env = os.environ.copy()
    for key in list(env):
        if key.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_")):
            env.pop(key)
    env.update(PYTHONDONTWRITEBYTECODE="1", OPENBLAS_NUM_THREADS="1", OMP_NUM_THREADS="1", VECLIB_MAXIMUM_THREADS="1", MKL_NUM_THREADS="1")
    stages = []
    for mode in ["oracle", "port"]:
        command = [sys.executable, str(Path(__file__).resolve()), "--child", mode, str(out / mode)]
        with (out / (mode + ".log")).open("w") as log:
            t0 = time.monotonic()
            result = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=180)
        stages.append({"mode": mode, "command": command, "exitCode": result.returncode, "elapsedSeconds": time.monotonic() - t0})
        print(mode + " exit=" + str(result.returncode), flush=True)
        if result.returncode != 0:
            break
    report = {"stages": stages, "exactnessScope": "same explicit post-generated input, no historical-normal/golden claim", "differences": []}
    if len(stages) == 2 and all(stage["exitCode"] == 0 for stage in stages):
        for name in ["generated.balloonmesh", "generated.ssf.json"]:
            a = (out / "oracle" / name).read_bytes()
            b = (out / "port" / name).read_bytes()
            counts = {"numericLeaves": 0, "allLeaves": 0}
            diff = differences(json.loads(a), json.loads(b), name, counts)
            report[name] = {"byteEqual": a == b, "oldSHA256": sha(a), "newSHA256": sha(b), **counts, "differences": diff}
            report["differences"].extend(diff)
    after = snapshot()
    (out / "inputs-after.json").write_text(json.dumps(after, indent=2) + "\n")
    report["inputsUnchanged"] = before == after
    report["passed"] = len(stages) == 2 and all(stage["exitCode"] == 0 for stage in stages) and before == after and not report["differences"]
    (out / "summary.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report), flush=True)
    raise SystemExit(0 if report["passed"] else 1)


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--child":
        child(sys.argv[2], Path(sys.argv[3]))
    else:
        main()
