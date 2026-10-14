#!/usr/bin/env python3
"""Run the real frozen round chain and its original round-only red controls."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import traceback

ROOT = Path(__file__).resolve().parents[4]
BASE = Path(__file__).resolve().parent
FROZEN = BASE / "frozen"
REF = FROZEN / "references"
PREP = BASE / "validation-preparation-v1"
INPUT_PATHS = {"source_mesh": REF / "round-v3/round.balloonmesh", "source_sidecar": REF / "round-v3/round.ssf.json", "round_final_reference_mesh": REF / "round-final/round.balloonmesh", "round_final_sidecar": REF / "round-final/round.ssf.json", "q67_reference_mesh": REF / "Q67/round.balloonmesh", "q67_reference_sidecar": REF / "Q67/round.ssf.json"}

def sha(raw):
    return hashlib.sha256(raw).hexdigest()

def save(path, value):
    path.write_text(json.dumps(value, indent=2, allow_nan=False) + "\n")

def snapshot():
    paths = [ROOT / "Package.swift", Path(__file__).resolve(), PREP / "manifest.json", PREP / "red_cert_nc.original.py", PREP / "round_mutations.extracted.py"]
    for folder in ["Sources", "Tests", "Resources", "scripts/ssf_reference"]:
        paths += [p for p in (ROOT / folder).rglob("*") if p.is_file() and "__pycache__" not in p.parts]
    paths += [p for p in FROZEN.rglob("*") if p.is_file() and "__pycache__" not in p.parts]
    for row in json.loads((FROZEN / "freeze-manifest.json").read_text())["files"]:
        paths.append(ROOT / row["source"])
    return {str(p.relative_to(ROOT)): sha(p.read_bytes()) for p in sorted(set(paths))}

def cli(target):
    cmd = [sys.executable, "-m", "scripts.ssf_reference"]
    for name, path in INPUT_PATHS.items():
        cmd += ["--" + name.replace("_", "-"), str(path)]
    return cmd + ["--output-directory", str(target)]

def run_command(command, log, timeout=300):
    started = time.monotonic()
    with log.open("w") as handle:
        try:
            code = subprocess.run(command, cwd=ROOT, stdout=handle, stderr=subprocess.STDOUT, timeout=timeout).returncode
        except subprocess.TimeoutExpired:
            code = "timeout"
    return {"command": command, "exitCode": code, "elapsedSeconds": time.monotonic() - started, "log": str(log.relative_to(ROOT))}

def differences(a, b, path="", result=None):
    result = [] if result is None else result
    if type(a) != type(b):
        result.append({"path": path, "expectedType": type(a).__name__, "actualType": type(b).__name__})
    elif isinstance(a, dict):
        for key in sorted(set(a) | set(b)):
            sub = path + "/" + key
            if key not in a or key not in b:
                result.append({"path": sub, "missingIn": "expected" if key not in a else "actual"})
            else:
                differences(a[key], b[key], sub, result)
    elif isinstance(a, list):
        if len(a) != len(b):
            result.append({"path": path, "expectedLength": len(a), "actualLength": len(b)})
        for i, (av, bv) in enumerate(zip(a, b)):
            differences(av, bv, path + "/" + str(i), result)
    elif a != b:
        row = {"path": path, "expected": a, "actual": b}
        if isinstance(a, (float, int)) and not isinstance(a, bool):
            row["absoluteDifference"] = abs(a - b)
        result.append(row)
    return result

def positive(out):
    record = run_command(cli(out / "artifacts"), out / "cli.log")
    assert record["exitCode"] == 0, record
    generated = (out / "artifacts/round.balloonmesh").read_bytes()
    expected = INPUT_PATHS["round_final_reference_mesh"].read_bytes()
    diff = differences(json.loads(expected), json.loads(generated))
    save(out / "mesh-differences.json", diff)
    report = json.loads((out / "artifacts/static-report.json").read_text())
    raw = report["originalV3Report"]
    v32 = report["v32Report"]
    checks = {"exactMeshJSONEqual": not diff, "exactMeshBytesEqual": generated == expected, "sidecarCopyExact": (out / "artifacts/round.ssf.json").read_bytes() == INPUT_PATHS["round_final_sidecar"].read_bytes(), "originalFailuresPreserved": raw["failed"] == ["C8", "C11", "C12"] and raw["passedAll"] is False, "originalC1ThroughC12Present": set(raw["checks"]) >= {"C" + str(i) for i in range(1, 13)}, "v32PassedIncludingC2": v32["passedAllWithC2"] is True and v32["failed"] == [], "roundScopeOnly": report["arbitrarySVG"] == "unsupported" and report["localFillPhysicalCertification"] == "not performed"}
    summary = {"checks": checks, "differenceCount": len(diff), "meshSHA256": sha(generated), "referenceSHA256": sha(expected), "generation": record}
    assert all(checks.values()), summary
    return summary

def red(name, out):
    sys.path.insert(0, str(ROOT))
    import numpy as np
    from scripts.ssf_reference import api, ncasset as NA, closing_nc as CN, ncmesh as MESH
    context = {"np": np, "NA": NA, "CN": CN, "MESH": MESH}
    exec(compile((PREP / "round_mutations.extracted.py").read_text(), str(PREP / "round_mutations.extracted.py"), "exec"), context)
    controls = {r["name"]: r for r in json.loads((PREP / "manifest.json").read_text())["controls"]}
    control = controls[name]
    mesh = json.loads(INPUT_PATHS["round_final_reference_mesh"].read_bytes())
    v3 = json.loads(INPUT_PATHS["source_mesh"].read_bytes())
    n = next(loop["count"] for loop in mesh["loops"] if loop["kind"] == "outer")
    ctx = {"v3delta": v3["maxNeckDisplacement"], "v3max": NA.kf(v3, "max"), "D": NA.kf(mesh, "deflated"), "nrow": 83, "n": n}
    context[control["function"]](mesh, ctx)
    candidate = api.encode_json(mesh)
    (out / "candidate.balloonmesh").write_bytes(candidate)
    report = api.certify_round(mesh=candidate, sidecar=INPUT_PATHS["round_final_sidecar"].read_bytes(), round_final_reference_mesh=INPUT_PATHS["round_final_reference_mesh"].read_bytes(), q67_reference_mesh=INPUT_PATHS["q67_reference_mesh"].read_bytes(), q67_reference_sidecar=INPUT_PATHS["q67_reference_sidecar"].read_bytes())
    (out / "static-report.json").write_bytes(api.encode_json(report))
    adapted = report["v32Report"]
    c12bad = [k for k, v in adapted["checks"]["C12"].items() if k.endswith("OK") and not v]
    detected = [t for t in control["target"] if t in adapted["failed"] or t in c12bad]
    summary = {"target": control["target"], "detected": detected, "failed": adapted["failed"], "C12failed": c12bad, "originalV3Failed": report["originalV3Report"]["failed"], "candidateSHA256": sha(candidate), "allTargetsRed": detected == control["target"]}
    assert summary["allTargetsRed"], summary
    return summary

def guards(out):
    sys.path.insert(0, str(ROOT))
    from scripts.ssf_reference import api
    inputs = {k: p.read_bytes() for k, p in INPUT_PATHS.items()}
    mesh = json.loads(inputs["round_final_reference_mesh"])
    cert_inputs = {"sidecar": inputs["round_final_sidecar"], "round_final_reference_mesh": inputs["round_final_reference_mesh"], "q67_reference_mesh": inputs["q67_reference_mesh"], "q67_reference_sidecar": inputs["q67_reference_sidecar"]}
    checks = []
    def refused(name, operation):
        try:
            operation()
        except (ValueError, TypeError) as exc:
            checks.append({"name": name, "refused": True, "errorType": type(exc).__name__, "message": str(exc)})
        else:
            checks.append({"name": name, "refused": False})
    for key in inputs:
        drift = dict(inputs)
        drift[key] += b" "
        refused("generationSHA:" + key, lambda values=drift: api.generate_round(**values))
    for key in ["shape", "maxNeckDisplacement"]:
        altered = dict(mesh)
        if key == "shape":
            altered[key] = "custom-forged-round"
        else:
            altered.pop(key)
        refused("candidate:" + key, lambda value=altered: api.certify_round(mesh=api.encode_json(value), **cert_inputs))
    altered = dict(mesh)
    altered["maxNeckDisplacement"] = [{"x": 0.0, "y": 0.0} for _ in range(mesh["vertexCount"])]
    refused("candidate:zeroDelta", lambda: api.certify_round(mesh=api.encode_json(altered), **cert_inputs))
    summary = {"checks": checks, "allRefused": all(row["refused"] for row in checks)}
    save(out / "guard-checks.json", summary)
    assert summary["allRefused"], summary
    return summary

def child(case, out):
    started = time.monotonic()
    result = {"case": case, "startedUTC": datetime.now(timezone.utc).isoformat()}
    try:
        result["details"] = positive(out) if case == "positive" else guards(out) if case == "guards" else red(case, out)
        result["passed"] = True
    except Exception as exc:
        traceback.print_exc()
        result.update(passed=False, errorType=type(exc).__name__, error=str(exc))
    result.update(finishedUTC=datetime.now(timezone.utc).isoformat(), elapsedSeconds=time.monotonic() - started)
    save(out / "result.json", result)
    print(json.dumps({"case": case, "passed": result["passed"], "elapsedSeconds": result["elapsedSeconds"]}), flush=True)
    return 0 if result["passed"] else 1

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--case")
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    if args.case:
        return child(args.case, args.out)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    for name in ["OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS", "MKL_NUM_THREADS", "VECLIB_MAXIMUM_THREADS", "NUMEXPR_NUM_THREADS"]:
        os.environ[name] = "1"
    os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
    before = snapshot()
    save(out / "inputs-before.json", before)
    execution = {"startedUTC": datetime.now(timezone.utc).isoformat(), "head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(), "python": sys.executable, "parallelWorkers": 9, "BLASThreadsPerProcess": 1, "appStarted": False, "physicalOrPerformanceTests": False, "cases": []}
    controls = json.loads((PREP / "manifest.json").read_text())["controls"]
    def dispatch(case):
        folder = out / case
        folder.mkdir()
        row = run_command([sys.executable, str(Path(__file__).resolve()), "--case", case, "--out", str(folder)], folder / "process.log")
        row["case"] = case
        if (folder / "result.json").exists():
            row["result"] = json.loads((folder / "result.json").read_text())
        return row
    execution["cases"].append(dispatch("positive"))
    save(out / "execution.json", execution)
    print("Positive finished: " + str(execution["cases"][-1]["exitCode"]), flush=True)
    with ThreadPoolExecutor(max_workers=9) as pool:
        pending = [pool.submit(dispatch, row["name"]) for row in controls] + [pool.submit(dispatch, "guards")]
        for task in as_completed(pending):
            row = task.result()
            execution["cases"].append(row)
            save(out / "execution.json", execution)
            print("Case finished: " + row["case"] + " exit=" + str(row["exitCode"]), flush=True)
    artifacts = out / "positive/artifacts"
    if artifacts.exists():
        keep_before = {p.name: sha(p.read_bytes()) for p in artifacts.iterdir() if p.is_file()}
        overwrite = run_command(cli(artifacts), out / "overwrite-refusal.log")
        keep_after = {p.name: sha(p.read_bytes()) for p in artifacts.iterdir() if p.is_file()}
        execution["outputOverwriteRefusal"] = {**overwrite, "refused": overwrite["exitCode"] != 0 and keep_before == keep_after, "outputUnchanged": keep_before == keep_after}
    after = snapshot()
    save(out / "inputs-after.json", after)
    execution.update(finishedUTC=datetime.now(timezone.utc).isoformat(), inputsUnchanged=before == after, changedInputs=sorted(k for k in set(before) | set(after) if before.get(k) != after.get(k)))
    save(out / "execution.json", execution)
    summary = {"caseCount": len(execution["cases"]), "caseNames": sorted(row["case"] for row in execution["cases"]), "casesPassed": all(row["exitCode"] == 0 and row.get("result", {}).get("passed") is True for row in execution["cases"]), "inputsUnchanged": before == after, "outputOverwriteRefused": execution.get("outputOverwriteRefusal", {}).get("refused", False)}
    summary["passed"] = summary["caseCount"] == 12 and all(summary[k] for k in ["casesPassed", "inputsUnchanged", "outputOverwriteRefused"])
    save(out / "summary.json", summary)
    print(json.dumps(summary), flush=True)
    return 0 if summary["passed"] else 1

if __name__ == "__main__":
    raise SystemExit(main())
