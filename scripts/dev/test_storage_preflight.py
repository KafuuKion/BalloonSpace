import argparse
import json
import os
from pathlib import Path
import tempfile
import time
import unittest
from unittest.mock import patch

import storage_preflight as s


class PreflightTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        # macOS /var may itself be a symlink; use the actual canonical temp root.
        self.root = Path(self.tmp.name).resolve()
        (self.root / "cache").mkdir()
        (self.root / "cache" / "data").write_bytes(b"test" * 100)
        self.args = argparse.Namespace(project_root=str(self.root), candidate=["cache"],
            baseline=None, accounting=None, owner=None, proposed_bytes=None,
            max_accounting_age=300, max_entries=100000, max_seconds=10)

    def tearDown(self):
        self.tmp.cleanup()

    def ledger(self, reservations=None):
        value = {"schema": 1, "project_root": str(self.root), "device": self.root.stat().st_dev,
                 "generation": "test-1", "observed_at": time.time(),
                 "reservations": reservations or []}
        (self.root / "accounting.json").write_text(json.dumps(value))
        self.args.accounting = "accounting.json"
        return value

    def test_report_and_growth(self):
        first = s.run(self.args)
        self.assertEqual(first["admission"], "not_requested")
        self.assertGreaterEqual(first["totals"]["logical_bytes"], 400)
        (self.root / "baseline.json").write_text(json.dumps(first))
        self.args.baseline = "baseline.json"
        with (self.root / "cache" / "data").open("ab") as f:
            f.write(b"grow")
        second = s.run(self.args)
        self.assertEqual(second["growth_since_baseline"]["cache"]["logical_bytes"], 4)

    def test_parent_escape(self):
        self.args.candidate = ["../other"]
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_absolute_candidate(self):
        self.args.candidate = [str(self.root / "cache")]
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_symlink_candidate(self):
        (self.root / "escape").symlink_to(self.root / "cache", target_is_directory=True)
        self.args.candidate = ["escape"]
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_intermediate_symlink(self):
        (self.root / "escape").symlink_to(self.root / "cache", target_is_directory=True)
        self.args.candidate = ["escape/data"]
        with self.assertRaises(OSError): s.run(self.args)

    def test_nested_symlink(self):
        (self.root / "cache" / "escape").symlink_to("../../outside")
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_overlapping_candidates(self):
        self.args.candidate = ["cache", "cache/data"]
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_negative_budget(self):
        self.args.proposed_bytes = -1
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_missing_accounting(self):
        self.args.proposed_bytes = 1
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_budget_floor_and_concurrent_reserves(self):
        self.ledger([{"owner": "other", "observed_at": time.time(), "remaining_bytes": 2*s.GIB}])
        self.args.owner, self.args.proposed_bytes = "new-build", 3*s.GIB
        class FS:
            f_bavail, f_frsize = 14*s.GIB, 1
        with patch.object(s.os, "fstatvfs", return_value=FS()):
            result = s.run(self.args)
        self.assertEqual(result["admission"], "refused")
        self.assertEqual(result["required_bytes"], 15*s.GIB)
        FS.f_bavail = 15*s.GIB
        with patch.object(s.os, "fstatvfs", return_value=FS()):
            self.assertEqual(s.run(self.args)["admission"], "conditional_budget_fit")

    def test_stale_reservation_not_silently_expired(self):
        self.ledger([{"owner": "other", "observed_at": time.time()-1000, "remaining_bytes": 1}])
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_stale_ledger(self):
        ledger = self.ledger()
        ledger["observed_at"] -= 1000
        (self.root / "accounting.json").write_text(json.dumps(ledger))
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_concurrently_changed_ledger(self):
        self.ledger()
        original = s.scan
        def changed(*args):
            result = original(*args)
            ledger = json.loads((self.root / "accounting.json").read_text())
            ledger["generation"] = "test-2"
            (self.root / "accounting.json").write_text(json.dumps(ledger))
            return result
        with patch.object(s, "scan", side_effect=changed):
            with self.assertRaises(s.Refused): s.run(self.args)

    def test_duplicate_reservations(self):
        entry = {"owner": "other", "observed_at": time.time(), "remaining_bytes": 1}
        self.ledger([entry, entry])
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_already_reserved_proposed_owner(self):
        self.ledger([{"owner": "same", "observed_at": time.time(), "remaining_bytes": 1}])
        self.args.owner, self.args.proposed_bytes = "same", 0
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_scan_bound(self):
        self.args.max_entries = 1
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_negative_accounting(self):
        self.ledger([{"owner": "other", "observed_at": time.time(), "remaining_bytes": -1}])
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_nested_section_preserves_old_index(self):
        ledger = self.ledger()
        index = {"old_schema": "preserve-me", "tasks": ["existing"], "storage_budget": ledger}
        raw = json.dumps(index)
        (self.root / "accounting.json").write_text(raw)
        result = s.run(self.args)
        self.assertEqual(result["reserved_remaining_bytes"], 0)
        self.assertEqual((self.root / "accounting.json").read_text(), raw)

    def test_accounting_symlink(self):
        self.ledger()
        (self.root / "ledger-link.json").symlink_to("accounting.json")
        self.args.accounting = "ledger-link.json"
        with self.assertRaises(OSError): s.run(self.args)

    def test_future_accounting(self):
        ledger = self.ledger()
        ledger["observed_at"] += 1000
        (self.root / "accounting.json").write_text(json.dumps(ledger))
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_invalid_scan_time(self):
        self.args.max_seconds = float("nan")
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_baseline_mismatch(self):
        baseline = s.run(self.args)
        baseline["project_root"] += "-wrong"
        (self.root / "baseline.json").write_text(json.dumps(baseline))
        self.args.baseline = "baseline.json"
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_hardlinks_counted_once(self):
        before = s.run(self.args)
        os.link(self.root / "cache" / "data", self.root / "cache" / "link")
        after = s.run(self.args)
        # Directory metadata may grow; the extra file payload must not be counted.
        delta = (self.root / "cache").stat().st_size
        self.assertEqual(after["totals"]["logical_bytes"], delta+400)

    def test_read_only_snapshot(self):
        before = sorted(p.relative_to(self.root) for p in self.root.rglob("*"))
        s.run(self.args)
        self.assertEqual(before, sorted(p.relative_to(self.root) for p in self.root.rglob("*")))

    def test_swiftpm_debug_alias_no_double_count(self):
        cache = self.root / "cache"
        (cache / "arm64-apple-macosx" / "debug").mkdir(parents=True)
        (cache / "arm64-apple-macosx" / "debug" / "output").write_bytes(b"x" * 4096)
        (cache / "debug").symlink_to("arm64-apple-macosx/debug", target_is_directory=True)
        (cache / "another-debug").symlink_to("arm64-apple-macosx/debug", target_is_directory=True)
        result = s.run(self.args)
        expected = sum(p.lstat().st_size for p in [cache, *cache.rglob("*")])
        allocated = sum(p.lstat().st_blocks * 512 for p in [cache, *cache.rglob("*")])
        self.assertEqual(result["totals"]["logical_bytes"], expected)
        self.assertEqual(result["totals"]["allocated_bytes"], allocated)
        self.assertEqual(result["totals"]["internal_aliases"], 2)

    def test_internal_parent_relative_file_alias(self):
        cache = self.root / "cache"
        (cache / "nested").mkdir()
        (cache / "nested" / "data-alias").symlink_to("../data")
        self.assertEqual(s.run(self.args)["totals"]["internal_aliases"], 1)

    def test_multihop_alias(self):
        cache = self.root / "cache"
        (cache / "first").symlink_to("data")
        (cache / "second").symlink_to("first")
        with self.assertRaises((s.Refused, OSError)): s.run(self.args)

    def test_alias_intermediate_symlink(self):
        cache = self.root / "cache"
        (cache / "real").mkdir()
        (cache / "real" / "data").write_text("x")
        (cache / "directory-alias").symlink_to("real", target_is_directory=True)
        (cache / "file-alias").symlink_to("directory-alias/data")
        with self.assertRaises((s.Refused, OSError)): s.run(self.args)

    def test_alias_cannot_normalize_away_symlink(self):
        cache = self.root / "cache"
        (cache / "real").mkdir()
        (cache / "directory-alias").symlink_to("real", target_is_directory=True)
        (cache / "file-alias").symlink_to("directory-alias/../data")
        with self.assertRaises((s.Refused, OSError)): s.run(self.args)

    def test_dangling_alias(self):
        (self.root / "cache" / "alias").symlink_to("missing")
        with self.assertRaises(OSError): s.run(self.args)

    def test_absolute_internal_alias_rejected(self):
        (self.root / "cache" / "alias").symlink_to(self.root / "cache" / "data")
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_alias_outside_candidate_inside_project(self):
        (self.root / "elsewhere").write_text("x")
        (self.root / "cache" / "alias").symlink_to("../elsewhere")
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_alias_special_target(self):
        os.mkfifo(self.root / "cache" / "pipe")
        (self.root / "cache" / "alias").symlink_to("pipe")
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_alias_self_directory_cycle(self):
        (self.root / "cache" / "alias").symlink_to(".", target_is_directory=True)
        with self.assertRaises(s.Refused): s.run(self.args)

    def test_alias_changes_during_readlink(self):
        alias = self.root / "cache" / "alias"
        alias.symlink_to("data")
        original = s.os.readlink
        changed = False
        def readlink(*args, **kwargs):
            nonlocal changed
            result = original(*args, **kwargs)
            if args[0] == "alias" and not changed:
                changed = True
                alias.unlink()
                alias.symlink_to("missing")
            return result
        with patch.object(s.os, "readlink", side_effect=readlink):
            with self.assertRaises(s.Refused): s.run(self.args)

    def test_alias_target_changes_during_stat(self):
        cache = self.root / "cache"
        (cache / "alias").symlink_to("data")
        original = s.os.stat
        changed = False
        def stat_file(*args, **kwargs):
            nonlocal changed
            result = original(*args, **kwargs)
            if args[0] == "data" and not changed:
                changed = True
                (cache / "data").rename(cache / "old-data")
                (cache / "data").write_text("replacement")
            return result
        with patch.object(s.os, "stat", side_effect=stat_file):
            with self.assertRaises(s.Refused): s.run(self.args)

    def test_regular_targets_are_never_opened(self):
        (self.root / "cache" / "alias").symlink_to("data")
        original = s.os.open
        def open_file(*args, **kwargs):
            self.assertNotEqual(args[0], "data", "Regular targets must not be opened")
            return original(*args, **kwargs)
        with patch.object(s.os, "open", side_effect=open_file):
            self.assertEqual(s.run(self.args)["totals"]["internal_aliases"], 1)

    def test_regular_to_fifo_swap_never_opens_target(self):
        cache = self.root / "cache"
        (cache / "alias").symlink_to("data")
        original_stat, original_open = s.os.stat, s.os.open
        changed = False
        def stat_file(*args, **kwargs):
            nonlocal changed
            result = original_stat(*args, **kwargs)
            if args[0] == "data" and not changed:
                changed = True
                (cache / "data").rename(cache / "old-data")
                os.mkfifo(cache / "data")
            return result
        def open_file(*args, **kwargs):
            self.assertNotEqual(args[0], "data", "Swapped special target must not be opened")
            return original_open(*args, **kwargs)
        with patch.object(s.os, "stat", side_effect=stat_file), patch.object(s.os, "open", side_effect=open_file):
            with self.assertRaises(s.Refused): s.run(self.args)


if __name__ == "__main__":
    unittest.main()
