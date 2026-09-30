#!/usr/bin/env python3
"""Bounded packaged-app acceptance, including normal quit in a finally block."""
import argparse
import datetime
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import time


def utc():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def run(argv, timeout=10):
    p = subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
    return {"argv": argv, "returncode": p.returncode, "stdout": p.stdout, "stderr": p.stderr}


def exact_processes():
    return run(["pgrep", "-x", "BalloonSpace"])


def ping(socket_path):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(2)
        s.connect(str(socket_path))
        s.sendall(b'{"command":"ping","args":{}}\n')
        data = bytearray()
        while b"\n" not in data:
            block = s.recv(65536)
            if not block:
                raise ConnectionError("closed before newline")
            data.extend(block)
        result = json.loads(data.split(b"\n", 1)[0])
        if result.get("ok") is not True:
            raise AssertionError(result)
        return result["result"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--cap", type=int, required=True)
    parser.add_argument("--phase", choices=("startup", "released-wake"), required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[3]
    app = args.app.resolve()
    args.output.mkdir(parents=True, exist_ok=False)
    ctl = app / "Contents/MacOS/balloonctl"
    target = str(app / "Contents/MacOS/BalloonSpace")
    socket_path = Path.home() / "Library/Application Support/BalloonSpace/control.sock"
    info = {"app": str(app), "revision": args.revision, "cap": args.cap,
            "phase": args.phase, "startedUTC": utc(), "screenCapture": False,
            "VECLIB_MAXIMUM_THREADS": os.environ.get("VECLIB_MAXIMUM_THREADS"),
            "passed": False}
    launched = False
    try:
        info["preflightProcesses"] = exact_processes()
        if info["preflightProcesses"]["returncode"] != 1:
            raise AssertionError("an existing BalloonSpace instance must not be disturbed")
        info["launch"] = run(["open", "-n", str(app)])
        if info["launch"]["returncode"] != 0:
            raise AssertionError("launch failed")
        launched = True
        expiry = time.monotonic() + 20
        attempts = []
        while True:
            try:
                ready = ping(socket_path)
                attempts.append({"utc": utc(), "ping": ready})
                if ready.get("build") != args.revision:
                    raise AssertionError("wrong revision instance")
                if ready.get("world2IslandParallelism") != args.cap:
                    raise AssertionError("configured cap differs")
                if ready.get("world2Failure") is not None:
                    raise AssertionError("solver failure")
                if ready.get("world2Authority") == "published":
                    break
            except (OSError, ConnectionError, json.JSONDecodeError) as error:
                attempts.append({"utc": utc(), "error": repr(error)})
            if time.monotonic() > expiry:
                raise TimeoutError("startup did not publish")
            time.sleep(0.2)
        info["startup"] = attempts
        proc = exact_processes()
        pids = proc["stdout"].split()
        if len(pids) != 1:
            raise AssertionError("ambiguous app process")
        pid = pids[0]
        info["identity"] = run(["ps", "-p", pid, "-o", "pid=,command="])
        if target not in info["identity"]["stdout"]:
            raise AssertionError("PID path does not match target app")
        if args.phase == "startup":
            argv = [sys.executable, str(root / "scripts/dev/sample_release_runtime.py"),
                    "--ctl", str(ctl), "--expected-revision", args.revision,
                    "--expected-parallelism", str(args.cap), "--samples", "32",
                    "--interval-seconds", "0.25", "--output-dir", str(args.output)]
            info["measurement"] = run(argv, timeout=80)
            report = json.loads((args.output / "release-runtime-sample.json").read_text())
            summaries = [r["summary"] for r in report["records"]]
            if len(summaries) != 32 or report["stop_reason"] is not None:
                raise AssertionError("sampling incomplete")
            if any(s["world2_authority"] != "published" or s["world2_failure"] is not None or
                   s["tick_regressed"] or s["sim_time_regressed"] or s["balloon_ids_changed"] or
                   not s["island_parallelism"]["ping_matches"] or not s["island_parallelism"]["metrics_matches"]
                   for s in summaries):
                raise AssertionError("published state, cap or identity regressed")
            if summaries[-1]["tick"] <= summaries[0]["tick"] or summaries[-1]["sim_time"] <= summaries[0]["sim_time"]:
                raise AssertionError("simulation did not advance")
        else:
            script = Path(__file__).parent / "v2.1-reenable-current-20260930/released_wake_acceptance.py"
            argv = [sys.executable, str(script), "--app-path", str(app), "--revision", args.revision,
                    "--expected-cap", str(args.cap), "--output", str(args.output / "controller")]
            info["measurement"] = run(argv, timeout=195)
        if info["measurement"]["returncode"] != 0:
            raise AssertionError("acceptance child failed")
        info["passed"] = True
    except Exception as error:
        info["error"] = repr(error)
    finally:
        if launched:
            try:
                current = ping(socket_path)
                if current.get("build") != args.revision:
                    raise AssertionError("refusing to quit another revision")
                info["quit"] = run([str(ctl), "quit", "--raw"])
                end = time.monotonic() + 10
                while time.monotonic() < end:
                    check = exact_processes()
                    if check["returncode"] == 1:
                        break
                    time.sleep(0.2)
                info["postQuitExactNameProcessCheck"] = exact_processes()
                if info["postQuitExactNameProcessCheck"]["returncode"] != 1:
                    info["passed"] = False
                    info["cleanupError"] = "normal quit did not terminate; no other process was killed"
            except Exception as error:
                info["passed"] = False
                info["cleanupError"] = repr(error)
        info["finishedUTC"] = utc()
        (args.output / "launch-and-shutdown.json").write_text(json.dumps(info, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({key: info.get(key) for key in ("passed", "error", "cleanupError", "startedUTC", "finishedUTC")}, ensure_ascii=False))
    return 0 if info["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
