"""Functional lifecycle checks on the fixed build6 App; do not measure performance."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import socket
import subprocess
import time
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[4]
HERE = Path(__file__).resolve().parent
PRIVATE = ROOT / "build/native-energy-functional-2026-10-01"
APP = ROOT / "build/BalloonSpace-2.1.0.app"
BINARY = APP / "Contents/MacOS/BalloonSpace"
SUPPORT = Path.home() / "Library/Application Support/BalloonSpace"
stamp = lambda: datetime.now(timezone.utc).isoformat()
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()

def save(name, value):
    (HERE / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")

assert not PRIVATE.exists() and not (HERE / "execution.json").exists()
assert subprocess.run(["pgrep", "-x", "BalloonSpace"], capture_output=True).returncode == 1
assert sha(BINARY) == "384f8c9ec5eb880ba80c88e26e5f0b1352ae6c91f8d33e62cfc1b6e8d8f20347"
PRIVATE.mkdir(parents=True)
original = {}
for name in ["settings.json", "world.json"]:
    path = SUPPORT / name
    assert path.is_file(), "Expected existing user file; leave absent-file recovery to a separate reviewed fixture"
    original[name] = path.read_bytes()
    (PRIVATE / (name + ".original.bytes")).write_bytes(original[name])
report = {"status": "running", "started_at": stamp(), "runner_sha256": sha(Path(__file__)),
          "app_revision": "859bb58", "app_version": "2.1.0build6", "app_sha256": sha(BINARY),
          "performance_measurement": False, "screen_capture": False, "new_permissions_requested": False,
          "original_file_hashes": {name: hashlib.sha256(data).hexdigest() for name, data in original.items()}, "checks": []}
save("execution.json", report)
app_process = None
app_log = None
helper_processes = []
helper_markers = []

def check(name, **fields):
    report["checks"].append({"name": name, "passed": True, **fields})
    save("execution.json", report)
    print("PASS " + name, flush=True)

def request(command, args=None):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        connection.settimeout(2)
        connection.connect(str(SUPPORT / "control.sock"))
        connection.sendall((json.dumps({"command": command, "args": args or {}}) + "\n").encode())
        received = bytearray()
        while not received.endswith(b"\n"):
            chunk = connection.recv(65536)
            assert chunk, "IPC closed before response"
            received.extend(chunk)
        response = json.loads(received)
        assert response["ok"], response.get("error")
        return response["result"]

def wait_for(predicate, name, timeout=15):
    deadline = time.monotonic() + timeout
    last_error = None
    while time.monotonic() < deadline:
        try:
            value = predicate()
            if value: return value
        except (ConnectionError, FileNotFoundError, socket.timeout) as error:
            last_error = repr(error)
        time.sleep(0.1)
    raise AssertionError(f"{name} did not reach its functional state; {last_error}")

def power(expected, source=None):
    def matches():
        value = request("ping")
        if value["powerLevel"] != expected: return None
        if source and source not in value["powerExplanation"]: return None
        if expected in {"frozen", "frozenHidden", "released"} and not value["displayLinkPaused"]: return None
        return {key: value[key] for key in ["powerLevel", "powerExplanation", "displayLinkPaused", "build"]}
    return wait_for(matches, "power " + expected)

def set_setting(key, value):
    request("settings.set", {"key": key, "value": value})
    wait_for(lambda: request("settings.get", {"key": key})[key] == value, "setting " + key)

def start_app(label):
    global app_process, app_log
    env = os.environ.copy()
    for key in list(env):
        if key.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_")): env.pop(key)
    app_log = (PRIVATE / (label + ".log")).open("wb")
    app_process = subprocess.Popen([str(BINARY)], env=env, stdout=app_log, stderr=subprocess.STDOUT)
    wait_for(lambda: request("ping").get("pong"), "App startup")
    report.setdefault("owned_app_pids", []).append(app_process.pid)

def stop_app():
    global app_process, app_log
    if app_process is not None and app_process.poll() is None:
        request("quit")
        assert app_process.wait(timeout=15) == 0
    if app_log is not None: app_log.close()
    app_process = None; app_log = None

def start_helper():
    marker = PRIVATE / ("target-" + str(len(helper_markers)))
    helper_markers.append(marker)
    completed = subprocess.run(["open", "-n", "-a", str(helper), "--args", str(marker)], capture_output=True, text=True, timeout=15)
    assert completed.returncode == 0, completed.stderr
    started = Path(str(marker) + ".started")
    wait_for(lambda: started.is_file(), "helper startup")
    pid = int(started.read_text())
    helper_processes.append(pid)
    return marker, pid

def helper_is_live(pid):
    result = subprocess.run(["ps", "-p", str(pid), "-o", "comm="], capture_output=True, text=True)
    return result.returncode == 0 and "EnergyTarget" in result.stdout

def stop_helper(marker, pid):
    Path(str(marker) + ".stop").write_text("stop")
    wait_for(lambda: not helper_is_live(pid), "helper exit")

try:
    helper = PRIVATE / "EnergyTarget.app"
    macos = helper / "Contents/MacOS"; macos.mkdir(parents=True)
    identifier = "dev.kion.balloonspace.functional-energy-target.20261001"
    metadata = {"CFBundleIdentifier": identifier, "CFBundleExecutable": "EnergyTarget", "CFBundlePackageType": "APPL", "CFBundleName": "EnergyTarget", "CFBundleVersion": "1", "LSUIElement": True}
    (helper / "Contents/Info.plist").write_bytes(plistlib.dumps(metadata))
    with (PRIVATE / "helper-build.log").open("wb") as log:
        completed = subprocess.run(["swiftc", str(HERE / "EnergyTarget.swift"), "-o", str(macos / "EnergyTarget"), "-framework", "AppKit"], stdout=log, stderr=subprocess.STDOUT, timeout=60)
    assert completed.returncode == 0
    subprocess.run(["codesign", "--force", "--sign", "-", str(helper)], check=True, capture_output=True)
    settings = json.loads(original["settings.json"])
    for key in ["powerSavingNoBalloonsEnabled", "powerSavingScreenLockEnabled", "powerSavingFullscreenEnabled", "powerSavingQuietMotionEnabled", "powerSavingSpaceHiddenEnabled", "powerSavingThermalEnabled", "energySavingModeManualEnabled", "energySavingModeOnBatteryEnabled", "energySavingModeLowPowerEnabled", "windowLighting"]:
        settings[key] = False
    settings.update(applicationEnergySavingTargetBundleIdentifiers=[identifier], applicationEnergySavingBehavior="freeze", applicationEnergySourceAutoDeactivate=True, applicationEnergySourceRetained=False)
    (SUPPORT / "settings.json").write_text(json.dumps(settings))
    marker, pid = start_helper()
    start_app("first-start")
    check("already-running-target-freezes-at-App-startup", state=power("frozen", "energySavingApplications"))
    for behavior, level in [("reduced", "reduced"), ("freeze", "frozen"), ("freezeHidden", "frozenHidden"), ("release", "released")]:
        set_setting("applicationEnergySavingBehavior", behavior)
        check("independent-behavior-" + behavior, state=power(level, "energySavingApplications"))
    stop_helper(marker, pid)
    check("last-target-exit-automatically-restores-full", state=power("full"))
    assert request("settings.get", {"key": "applicationEnergySourceRetained"})["applicationEnergySourceRetained"] is False
    set_setting("applicationEnergySavingBehavior", "freeze")
    set_setting("applicationEnergySourceAutoDeactivate", False)
    marker, pid = start_helper()
    check("later-target-launch-freezes", state=power("frozen", "energySavingApplications"))
    wait_for(lambda: request("settings.get", {"key": "applicationEnergySourceRetained"})["applicationEnergySourceRetained"] is True, "retained activation")
    stop_helper(marker, pid)
    check("retained-source-remains-after-target-exit", state=power("frozen", "energySavingApplications"))
    stop_app()
    assert json.loads((SUPPORT / "settings.json").read_text())["applicationEnergySourceRetained"] is True
    start_app("retained-restart")
    check("retained-source-restores-across-real-App-restart", state=power("frozen", "energySavingApplications"))
    set_setting("applicationEnergySourceRetained", False)
    check("cleared-retention-with-no-target-restores-full", state=power("full"))
    set_setting("energySavingBehavior", "release")
    set_setting("energySavingModeManualEnabled", True)
    power("released", "energySavingManual")
    set_setting("applicationEnergySavingTargetBundleIdentifiers", [])
    check("removing-application-source-preserves-manual-release", state=power("released", "energySavingManual"))
    set_setting("energySavingModeManualEnabled", False)
    check("clearing-last-independent-source-restores-full", state=power("full"))
    stop_app()
    report["status"] = "native-energy-functional-checks-passed"
except BaseException as error:
    report.update(status="failed", failure=repr(error))
    raise
finally:
    cleanup_errors = []
    try: stop_app()
    except BaseException as error: cleanup_errors.append("App exit: " + repr(error))
    for marker, pid in zip(helper_markers, helper_processes):
        if helper_is_live(pid):
            try: stop_helper(marker, pid)
            except BaseException as error: cleanup_errors.append("helper exit: " + repr(error))
    live = app_process is not None and app_process.poll() is None
    if not live:
        for name, original_bytes in original.items():
            (PRIVATE / (name + ".post-exit.bytes")).write_bytes((SUPPORT / name).read_bytes())
            (SUPPORT / name).write_bytes(original_bytes)
        report["original_files_restored_byte_for_byte"] = all((SUPPORT / name).read_bytes() == data for name, data in original.items())
    else: cleanup_errors.append("Owned App remains live; original files not overwritten while App could save")
    report.update(finished_at=stamp(), cleanup_errors=cleanup_errors,
                  owned_helpers_live=[pid for pid in helper_processes if helper_is_live(pid)],
                  no_BalloonSpace_process=subprocess.run(["pgrep", "-x", "BalloonSpace"], capture_output=True).returncode == 1)
    if cleanup_errors: report["status"] = "cleanup-incomplete"
    save("execution.json", report)
    print(json.dumps(report, ensure_ascii=False), flush=True)
