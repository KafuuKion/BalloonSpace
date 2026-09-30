"""Scheduling-only tests: no Swift compiler or physical benchmark is launched."""
import concurrent.futures
import importlib.util
from pathlib import Path
import tempfile
import threading
import time
import unittest
from unittest.mock import patch
from types import SimpleNamespace

spec = importlib.util.spec_from_file_location("red_runner", Path(__file__).with_name("red_runner.py"))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class SchedulingTests(unittest.TestCase):
    def setUp(self):
        runner.BUILD_SLOTS = threading.BoundedSemaphore(4)
        runner.PROCESS_SLOTS = threading.BoundedSemaphore(9)

    def test_eight_runs_overlap_and_builds_never_exceed_four(self):
        lock = threading.Lock()
        eight_runs = threading.Event()
        counts = {"build": 0, "run": 0}
        peaks = dict(counts)
        def work(kind):
            with runner.PROCESS_SLOTS:
                with lock:
                    counts[kind] += 1
                    peaks[kind] = max(peaks[kind], counts[kind])
                    if counts["run"] == 8:
                        eight_runs.set()
                try:
                    if kind == "run":
                        self.assertTrue(eight_runs.wait(5), "run workers must not wait for initial compile locks")
                    else:
                        time.sleep(0.01)
                    return kind
                finally:
                    with lock:
                        counts[kind] -= 1
        with patch.object(runner, "_compile_one_unlimited", side_effect=lambda row: work("build")):
            results = list(runner.scheduled_controls(range(24), runner.compile_one,
                          lambda row, compiled: work("run"), 4, 8))
        self.assertEqual(len(results), 24)
        self.assertTrue(all(future.result() == "run" for _, future in results))
        self.assertEqual(peaks["run"], 8)
        self.assertEqual(peaks["build"], 4)
        self.assertEqual(counts, {"build": 0, "run": 0})

    def test_result_is_delivered_while_another_build_is_still_blocked(self):
        release = threading.Event()
        blocked = threading.Event()
        def compile_fn(row):
            if row == "slow":
                blocked.set()
                if not release.wait(5):
                    raise RuntimeError("test did not release slow compiler")
            return row
        stream = runner.scheduled_controls(["slow", "fast"], compile_fn,
                                           lambda row, compiled: compiled, 4, 8)
        try:
            row, future = next(stream)
            self.assertTrue(blocked.is_set())
            self.assertFalse(release.is_set())
            self.assertEqual(row, "fast")
            self.assertEqual(future.result(), "fast")
        finally:
            release.set()
        remaining = list(stream)
        self.assertEqual([(row, future.result()) for row, future in remaining], [("slow", "slow")])

    def test_fallback_and_initial_build_share_limit_and_release_on_error(self):
        lock = threading.Lock()
        active = 0
        peak = 0
        def build(label):
            nonlocal active, peak
            with lock:
                active += 1
                peak = max(peak, active)
            try:
                time.sleep(0.01)
                if label == "error":
                    raise RuntimeError("simulated compiler error")
                return 0.01, 0
            finally:
                with lock:
                    active -= 1
        with patch.object(runner, "_compile_one_unlimited", side_effect=build), patch.object(runner, "call", side_effect=build):
            with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
                futures = [pool.submit(runner.compile_one if i % 2 else runner.compile_call,
                                      "error" if i == 3 else str(i)) for i in range(24)]
                failures = 0
                for future in futures:
                    try:
                        future.result()
                    except RuntimeError:
                        failures += 1
        self.assertEqual(failures, 1)
        self.assertEqual(peak, 4)
        self.assertEqual(active, 0)
        for _ in range(4):
            self.assertTrue(runner.BUILD_SLOTS.acquire(blocking=False))
        self.assertFalse(runner.BUILD_SLOTS.acquire(blocking=False))
        for _ in range(4):
            runner.BUILD_SLOTS.release()

    def test_process_slots_bound_calls_and_release_after_subprocess_exception(self):
        lock = threading.Lock()
        active = 0
        peak = 0
        def subprocess_run(argv, **kwargs):
            nonlocal active, peak
            with lock:
                active += 1
                peak = max(peak, active)
            try:
                time.sleep(0.01)
                if argv == ["error"]:
                    raise OSError("simulated launch failure")
                return SimpleNamespace(returncode=0)
            finally:
                with lock:
                    active -= 1
        with tempfile.TemporaryDirectory() as folder, patch.object(runner.subprocess, "run", side_effect=subprocess_run):
            root = Path(folder)
            with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
                futures = [pool.submit(runner.call, ["error" if i == 0 else "fake"], root, root / f"{i}.log") for i in range(32)]
                failures = 0
                for future in futures:
                    try:
                        future.result()
                    except OSError:
                        failures += 1
        self.assertEqual(failures, 1)
        self.assertEqual(peak, 9)
        self.assertEqual(active, 0)
        for _ in range(9):
            self.assertTrue(runner.PROCESS_SLOTS.acquire(blocking=False))
        for _ in range(9):
            runner.PROCESS_SLOTS.release()


if __name__ == "__main__":
    unittest.main()
