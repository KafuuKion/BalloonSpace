"""Build current production mirrors with the independently adapted harness; never changes production or old objects."""
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import time
from datetime import datetime, timezone

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    spec = importlib.util.spec_from_file_location("current_red_driver", HERE / "math/red_runner_current.py")
    driver = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(driver)
    driver.PROTOTYPE = HERE / "behavior-prototype-adapted"
    driver.ROOT = ROOT
    out = ROOT / "build/red-current-2026-10-01-adapted-base"
    evidence = HERE / "adapted-base"
    out.mkdir(exist_ok=False)
    evidence.mkdir(exist_ok=False)
    cache = out / "module-cache"
    cache.mkdir()
    src = driver.sources()
    start_sha = {name: sha(driver.PROTOTYPE / name) for name in src}
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    commands = []
    original_call = driver.call

    def recorded_call(argv, cwd, log, env=None):
        item = {"command": argv, "cwd": str(cwd), "log": str(log), "started_at_utc": datetime.now(timezone.utc).isoformat()}
        commands.append(item)
        (evidence / "commands.json").write_text(json.dumps(commands, indent=2) + "\n")
        seconds, code = original_call(argv, cwd, log, env)
        item.update(wall_s=seconds, exit_code=code)
        (evidence / "commands.json").write_text(json.dumps(commands, indent=2) + "\n")
        return seconds, code

    driver.call = recorded_call
    tick = time.monotonic()
    base, seconds = driver.base_objects(out, src, cache)
    binary = out / "unmodified-world-tests"
    link_s, code = driver.call(["swiftc", "-framework", "Accelerate", "-module-cache-path", str(cache)] + [str(base[name]) for name in src] + ["-o", str(binary)], out, out / "base-link.log")
    end_sha = {name: sha(driver.PROTOTYPE / name) for name in src}
    end_commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    drift = start_sha != end_sha or commit != end_commit
    meta = {"commit": commit, "mode": "fast", "selected": [], "missing_diff": [], "jobs": 9, "build_jobs": 4, "base_build_s": seconds, "base_link_s": link_s, "source_sha256": start_sha, "end_source_sha256": end_sha, "object_sha256": {name: sha(base[name]) for name in src}, "input_drift": drift, "link_exit_code": code, "runner_wall_s": time.monotonic() - tick, "driver_sha256": sha(HERE / "math/red_runner_current.py"), "prototype": str(driver.PROTOTYPE), "compiled_sources": 13, "tests_run": False}
    if binary.exists():
        meta["binary_sha256"] = sha(binary)
    (out / "metadata.json").write_text(json.dumps(meta, indent=2) + "\n")
    for name in ["metadata.json", "base-build.log", "base-link.log"]:
        shutil.copy2(out / name, evidence / name)
    print(json.dumps({key: meta[key] for key in ["commit", "base_build_s", "base_link_s", "input_drift", "link_exit_code", "compiled_sources"]}))
    if code or drift:
        raise SystemExit(code or 1)


if __name__ == "__main__":
    main()
