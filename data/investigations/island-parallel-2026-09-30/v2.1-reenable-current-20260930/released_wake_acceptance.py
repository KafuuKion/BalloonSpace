#!/usr/bin/env python3
"""Explicitly invoked IPC acceptance only; never launches/quits the App or restores world.json."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import plistlib
import re
import socket
import time
import traceback


KEYS = ("resetCountOnLaunch", "energySavingBehavior", "energySavingModeManualEnabled")
TRIGGERS = ("energySavingModeManualEnabled", "energySavingModeOnBatteryEnabled", "energySavingModeLowPowerEnabled")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def same(a, b):
    return type(a) is type(b) and a == b


def report_clock(report):
    match = re.search(r"世界：tick=(-?\d+)\s+simTime=([0-9]+(?:\.[0-9]+)?) s\s+暂停=(是|否)", report)
    if not match:
        raise AssertionError("retreat.report does not match production clock format")
    return {"tick": int(match[1]), "simTime": float(match[2]), "paused": match[3] == "是"}


class Controller:
    def __init__(self, args):
        self.args = args
        self.started = time.monotonic()
        self.overall = self.started + 180
        # Reserve 35 seconds for bounded settings rollback even after a failed work stage.
        self.work_end = self.overall - 35
        self.limit = self.work_end
        self.out = args.output.resolve()
        data_root = Path(__file__).resolve().parents[3]
        if not self.out.is_relative_to(data_root) or data_root.name != "data":
            raise ValueError("output must be a fresh directory under project data")
        self.out.mkdir(parents=True, exist_ok=False)
        self.log = (self.out / "requests.ndjson").open("a", encoding="utf-8", buffering=1)
        self.before = None
        self.original = {}
        self.touched = []
        self.summary = {"app_path": str(args.app_path.resolve()), "revision": args.revision,
                        "expected_cap": args.expected_cap, "passed": False, "cleanup_errors": []}

    def event(self, kind, **fields):
        self.log.write(json.dumps({"kind": kind, "elapsed": time.monotonic() - self.started, **fields},
                                  ensure_ascii=False, allow_nan=False) + "\n")
        self.log.flush()

    def remaining(self):
        left = self.limit - time.monotonic()
        if left <= 0:
            raise TimeoutError("overall/work deadline reached")
        return left

    def request(self, command, **args):
        request = {"command": command, "args": args}
        self.event("request", request=request)
        try:
            # A single deadline bounds connect, send and all reads, rather than 5 seconds per read.
            expiry = time.monotonic() + min(5, self.remaining())
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
                client.settimeout(max(0.001, expiry - time.monotonic()))
                client.connect(str(self.args.socket))
                client.settimeout(max(0.001, expiry - time.monotonic()))
                client.sendall((json.dumps(request) + "\n").encode())
                payload = bytearray()
                while b"\n" not in payload:
                    left = expiry - time.monotonic()
                    if left <= 0:
                        raise TimeoutError("IPC response exceeded 5 seconds")
                    client.settimeout(left)
                    block = client.recv(65536)
                    if not block:
                        raise ConnectionError("IPC closed without complete JSON line")
                    payload.extend(block)
                    if len(payload) > 16 * 1024 * 1024:
                        raise ValueError("IPC response exceeds 16 MiB")
            response = json.loads(payload.split(b"\n", 1)[0])
            self.event("response", request=request, response=response)
            if response.get("ok") is not True or not isinstance(response.get("result"), dict):
                raise AssertionError(f"IPC rejected {command}: {response}")
            return response["result"]
        except Exception as error:
            self.event("request_error", request=request, error=repr(error))
            raise

    def poll(self, seconds, probe, predicate, label):
        prior = self.limit
        self.limit = min(prior, time.monotonic() + seconds)
        try:
            while True:
                self.remaining()
                value = probe()
                if predicate(value):
                    return value
                time.sleep(min(0.25, self.remaining()))
        except TimeoutError as error:
            raise TimeoutError(label) from error
        finally:
            self.limit = prior

    def set_verified(self, key, value):
        if key not in KEYS:
            raise AssertionError("settings write outside whitelist")
        # Track before send, since transport failure does not prove mutation failed.
        if key not in self.touched:
            self.touched.append(key)
        prior = self.limit
        self.limit = min(prior, time.monotonic() + 10)
        try:
            self.request("settings.set", key=key, value=value)
            self.poll(10, lambda: self.request("settings.get", key=key),
                      lambda result: same(result.get(key), value), f"settings readback: {key}")
        finally:
            self.limit = prior

    def observe(self):
        ping = self.request("ping")
        metrics = self.request("metrics")
        balloons = self.request("list")
        for source in (ping, metrics):
            if source.get("world2IslandParallelism") != self.args.expected_cap:
                raise AssertionError("configured cap changed")
            if source.get("world2Failure") is not None:
                raise AssertionError(f"solver failure: {source['world2Failure']}")
        if ping.get("build") != self.args.revision:
            raise AssertionError("IPC revision does not match packaged revision")
        return {"ping": ping, "metrics": metrics, "list": balloons}

    def archive(self):
        try:
            raw = self.args.world.read_bytes()
            value = json.loads(raw)
            if not isinstance(value.get("balloons"), list) or not isinstance(value.get("connections"), list):
                return None
            saved = value.get("savedAt")
            if not isinstance(saved, (int, float)) or isinstance(saved, bool) or not math.isfinite(saved):
                return None
            return raw, value
        except (FileNotFoundError, json.JSONDecodeError):
            return None

    def run(self):
        app = self.args.app_path.resolve()
        build_info = (app / "Contents/Resources/BuildInfo.txt").read_text()
        revisions = [line[9:] for line in build_info.splitlines() if line.startswith("revision=")]
        if revisions != [self.args.revision]:
            raise AssertionError("app bundle revision mismatch")
        with (app / "Contents/Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        self.summary["bundle"] = {key: info.get(key) for key in ("CFBundleShortVersionString", "CFBundleVersion")}
        initial = self.observe()
        if any(initial[key].get("powerLevel") not in ("full", "idle") or
               initial[key].get("world2Authority") != "published" for key in ("ping", "metrics")):
            raise AssertionError("requires full/idle, published precondition")
        if initial["list"].get("paused") is not False or initial["list"].get("count", 0) <= 0:
            raise AssertionError("requires nonpaused, nonempty world")
        if initial["ping"].get("world2IsolatedPreview") is not False:
            raise AssertionError("isolated preview does not persist world")
        self.before = self.request("settings.get")
        # Enabled battery/low-power preferences do not mean their system reasons are active.
        # Published full/idle above proves there is no current stronger power reason. Keep those
        # user preferences intact and require only the manual switch, which this test changes, off.
        if self.before.get("energySavingModeManualEnabled") is not False:
            raise AssertionError("requires manual energy-saving switch disabled")
        self.summary["original_energy_trigger_preferences"] = {key: self.before.get(key) for key in TRIGGERS}
        # Individual getters validate the exact key-level return shape before any mutation.
        for key in KEYS:
            result = self.request("settings.get", key=key)
            if key not in result or not same(result[key], self.before[key]):
                raise AssertionError("settings changed during backup")
            self.original[key] = result[key]
        (self.out / "settings-before.json").write_text(json.dumps(self.before, ensure_ascii=False, indent=2))
        old_raw = self.args.world.read_bytes() if self.args.world.exists() else None
        if old_raw is not None:
            (self.out / "world-before.bin").write_bytes(old_raw)
        self.summary["world_before"] = {"present": old_raw is not None,
                                        "sha256": digest(old_raw) if old_raw is not None else None}
        self.set_verified("resetCountOnLaunch", False)
        self.set_verified("energySavingBehavior", "release")
        before_release = self.observe()["list"]["balloons"]
        self.summary["before_release"] = before_release
        # Snapshot disk immediately before trigger, as the earlier backup may precede a periodic save.
        trigger_disk = self.archive()
        self.set_verified("energySavingModeManualEnabled", True)
        consecutive = 0

        def released(observation):
            nonlocal consecutive
            valid = all(observation[key].get("powerLevel") == "released" and
                        observation[key].get("world2Authority") == "not-published" for key in ("ping", "metrics"))
            valid = valid and observation["list"].get("count") == 0
            consecutive = consecutive + 1 if valid else 0
            return consecutive >= 2

        self.poll(20, self.observe, released, "released teardown not observed twice")

        def updated(value):
            return value is not None and (trigger_disk is None or
                (digest(value[0]) != digest(trigger_disk[0]) and value[1]["savedAt"] > trigger_disk[1]["savedAt"]))

        released_raw, released_world = self.poll(10, self.archive, updated, "release archive update not proven")
        (self.out / "world-released.json").write_bytes(released_raw)
        if [b["shape"] for b in released_world["balloons"]] != [b["shape"] for b in before_release]:
            raise AssertionError("release archive ordered shapes/count changed")
        self.summary["released_archive_sha256"] = digest(released_raw)
        self.set_verified("energySavingModeManualEnabled", False)
        self.request("resume")
        ready = self.poll(30, self.observe, lambda value: all(
            value[key].get("world2Authority") == "published" and value[key].get("powerLevel") in ("full", "idle")
            for key in ("ping", "metrics")) and value["list"].get("paused") is False and
            value["list"].get("count") == len(released_world["balloons"]), "restoration not published")
        restored = ready["list"]["balloons"]
        if [b["id"] for b in restored] != list(range(1, len(restored) + 1)):
            raise AssertionError("restored IDs differ from ordinal contract")
        if [b["shape"] for b in restored] != [b["shape"] for b in released_world["balloons"]]:
            raise AssertionError("restored ordered shapes differ")
        first_clock = report_clock(self.request("retreat", write=False)["report"])
        second_clock = self.poll(10, lambda: report_clock(self.request("retreat", write=False)["report"]),
            lambda value: not value["paused"] and value["tick"] > first_clock["tick"] and
            value["simTime"] > first_clock["simTime"], "restored clock did not advance")
        self.summary["restored_clock"] = [first_clock, second_clock]
        self.summary["restored_ids"] = [b["id"] for b in restored]
        # Existing IPC has no full archive getter/save command. Wait for its 60-second periodic save.
        after_raw, after_world = self.poll(65, lambda: (self.observe(), self.archive())[1],
            lambda value: value is not None and value[1]["savedAt"] > released_world["savedAt"],
            "post-wake periodic archive not observed")
        (self.out / "world-after-wake.json").write_bytes(after_raw)
        if [b["shape"] for b in after_world["balloons"]] != [b["shape"] for b in released_world["balloons"]]:
            raise AssertionError("post-wake archive ordered shapes/count differ")
        canonical = lambda rows: sorted(json.dumps(row, sort_keys=True) for row in rows)
        if canonical(after_world["connections"]) != canonical(released_world["connections"]):
            raise AssertionError("restored connection contents changed (including window identity)")
        self.summary["connection_count"] = len(after_world["connections"])
        self.summary["nonempty_connection_coverage"] = bool(after_world["connections"])
        self.summary["passed"] = True

    def cleanup(self):
        self.limit = self.overall
        if self.touched:
            # Safe order: remove release reason before restoring its behavior and reset preference.
            for key in ("energySavingModeManualEnabled", "energySavingBehavior", "resetCountOnLaunch"):
                if key in self.original:
                    try:
                        self.set_verified(key, self.original[key])
                    except Exception as error:
                        self.summary["cleanup_errors"].append({"key": key, "error": repr(error), "original": self.original[key]})
        if self.before is not None:
            try:
                after = self.request("settings.get")
                (self.out / "settings-after.json").write_text(json.dumps(after, ensure_ascii=False, indent=2))
                differences = {key: {"before": self.before.get(key), "after": after.get(key)}
                               for key in sorted(set(self.before) | set(after))
                               if not same(self.before.get(key), after.get(key))}
                self.summary["settings_differences"] = differences
                if differences:
                    self.summary["cleanup_errors"].append({"settings_differences": differences})
            except Exception as error:
                self.summary["cleanup_errors"].append({"audit": repr(error)})
        self.summary["passed"] = self.summary["passed"] and not self.summary["cleanup_errors"]
        self.summary["elapsed"] = time.monotonic() - self.started
        self.summary["world_file_restored"] = False
        self.event("summary", summary=self.summary)
        (self.out / "summary.json").write_text(json.dumps(self.summary, ensure_ascii=False, indent=2))
        self.log.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app-path", required=True, type=Path)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--expected-cap", required=True, type=int, choices=range(1, 5))
    parser.add_argument("--output", required=True, type=Path)
    base = Path.home() / "Library/Application Support/BalloonSpace"
    parser.add_argument("--socket", type=Path, default=base / "control.sock")
    parser.add_argument("--world", type=Path, default=base / "world.json")
    args = parser.parse_args()
    controller = Controller(args)
    try:
        controller.run()
    except Exception as error:
        controller.summary["error"] = repr(error)
        controller.event("failure", error=repr(error), traceback=traceback.format_exc())
    finally:
        controller.cleanup()
    return 0 if controller.summary["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
