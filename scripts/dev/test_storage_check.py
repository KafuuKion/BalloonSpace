import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import storage_check as s
import export_source_handoff as source_export


class StorageCheckTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name).resolve()
        (self.root / s.CACHE / "main").mkdir(parents=True)
        (self.root / "data/archives/example").mkdir(parents=True)
        (self.root / "data/archives/README.md").write_text("[example](example/)\n")
        (self.root / "data/README.md").write_text("[archives](archives/README.md)\n")
        (self.root / "README.md").write_text("[data](data/README.md)\n")
        subprocess.run([s.GIT, "-C", str(self.root), "init", "-q"], check=True)
        self.args = s.parser().parse_args(["--project-root", str(self.root), "--document", "README.md", "--document", "data/README.md", "--document", "data/archives/README.md"])

    def tearDown(self):
        self.tmp.cleanup()

    def ledger(self, **updates):
        evidence = "data/investigations/example"
        (self.root / evidence).mkdir(parents=True, exist_ok=True)
        entry = dict(name="example", status="active", evidence=evidence, started_at="2026-10-14T00:00:00Z")
        entry.update(updates)
        (self.root / s.LEDGER).write_text(json.dumps(dict(schema=1, variants=[entry])))

    def codes(self, report):
        return {row["code"] for row in report["issues"]}

    def test_read_only_clean_layout(self):
        before = sorted(str(path.relative_to(self.root)) for path in self.root.rglob("*"))
        report = s.run(self.args)
        self.assertTrue(report["ok"], report["issues"])
        self.assertEqual(report["git_probe"], "/usr/bin/git")
        self.assertEqual(before, sorted(str(path.relative_to(self.root)) for path in self.root.rglob("*")))

    def test_root_cache_and_task_outputs_refused(self):
        (self.root / ".build-task").mkdir()
        (self.root / "quota-window-20261013").mkdir()
        (self.root / "Probe.swiftmodule").write_bytes(b"compiler")
        codes = self.codes(s.run(self.args))
        self.assertIn("root_build_cache", codes)
        self.assertIn("orphan_root_output", codes)

    def test_pre_build_floor_without_git_probe(self):
        self.args.pre_build = True
        self.args.scratch_path = str(s.CACHE / "main")
        class FS:
            f_bavail, f_frsize = 10*s.GIB - 1, 1
        with patch.object(s.os, "statvfs", return_value=FS()), patch.object(s, "git", side_effect=AssertionError("No Git needed before a build")):
            report = s.run(self.args)
        self.assertFalse(report["ok"])
        self.assertIn("free_space_floor", self.codes(report))
        FS.f_bavail = 10*s.GIB
        with patch.object(s.os, "statvfs", return_value=FS()):
            self.assertTrue(s.run(self.args)["ok"])

    def test_temporary_task_requires_active_registration_and_completion(self):
        task = self.root / s.CACHE / "tasks/example"
        task.mkdir(parents=True)
        self.args.scratch_path = str(s.CACHE / "tasks/example")
        self.assertIn("missing_task_ledger", self.codes(s.run(self.args)))
        self.ledger()
        self.assertTrue(s.run(self.args)["ok"])
        self.ledger(status="completed")
        self.assertIn("invalid_task_ledger", self.codes(s.run(self.args)))
        self.ledger(status="completed", completed_at="2026-10-14T00:10:00Z", disposition="retained")
        self.assertIn("invalid_scratch_path", self.codes(s.run(self.args)))
        self.args.scratch_path = None
        self.assertTrue(s.run(self.args)["ok"])

    def test_arbitrary_and_forwarded_scratch_refused(self):
        for path in (".build", "data/build-cache/swiftpm/new-variant", "../outside", str(self.root.parent / "outside")):
            self.args.scratch_path = path
            self.assertIn("invalid_scratch_path", self.codes(s.run(self.args)))
        (self.root / s.CACHE / "dev").symlink_to("main", target_is_directory=True)
        self.args.scratch_path = str(s.CACHE / "dev")
        self.assertIn("invalid_scratch_path", self.codes(s.run(self.args)))

    def test_cache_measurement_no_alias_double_count_and_bound(self):
        path = self.root / s.CACHE / "main/object"
        path.write_bytes(b"object")
        os.link(path, path.with_name("hardlink"))
        (self.root / s.CACHE / "main/alias").symlink_to("object")
        usage = s.cache_usage(self.root, 100, 10)
        expected = sum(p.lstat().st_size for p in (self.root/s.CACHE, self.root/s.CACHE/"main", path, self.root/s.CACHE/"main/alias"))
        self.assertEqual(usage["logical_bytes"], expected)
        self.assertTrue(usage["complete"])
        self.assertFalse(s.cache_usage(self.root, 1, 10)["complete"])

    def test_oversized_staged_binary_and_compiler_output(self):
        # All staging is confined to this throwaway fixture Git repository.
        (self.root / "data/binary.dat").write_bytes(b"\x00" * (s.MIB + 1))
        (self.root / "data/module.swiftmodule").write_bytes(b"module")
        s.git(self.root, "add", "data/binary.dat", "data/module.swiftmodule")
        index_before = (self.root / ".git/index").read_bytes()
        self.args.max_staged_file_mib = 1
        report = s.run(self.args)
        self.assertIn("oversized_staged_file", self.codes(report))
        self.assertIn("staged_build_output", self.codes(report))
        self.assertEqual((self.root / ".git/index").read_bytes(), index_before)

    def test_staged_batch_and_unusual_filename(self):
        for name in ("data/first\tfile.bin", "data/second\nfile.bin"):
            (self.root / name).write_bytes(b"\x00" * (600 * 1024))
            s.git(self.root, "add", "--", name)
        self.args.max_staged_total_mib = 1
        report = s.run(self.args)
        self.assertEqual(report["staged_additions"]["files"], 2)
        self.assertIn("oversized_staged_batch", self.codes(report))

    def test_current_links_only_and_archive_discoverability(self):
        (self.root / "README.md").write_text("[missing](data/missing.md)\n[external](https://example.com/file)\n[anchor](#heading)\n```md\n[example](not-real.md)\n```\n")
        (self.root / "data/archives/unindexed").mkdir()
        report = s.run(self.args)
        self.assertEqual(len(report["current_links"]["broken"]), 1)
        self.assertIn("broken_current_link", self.codes(report))
        self.assertIn("unindexed_archive", self.codes(report))

    def test_duplicate_manifests_report_without_deletion(self):
        for name in ("data/first-manifest.json", "data/second-manifest.json"):
            (self.root / name).write_text('{"schema":1}\n')
        self.args.manifest = ["data/first-manifest.json", "data/second-manifest.json"]
        report = s.run(self.args)
        self.assertEqual(len(report["manifests"]["duplicates"]), 1)
        self.assertIn("duplicate_manifest", self.codes(report))
        self.assertTrue(all((self.root / name).exists() for name in self.args.manifest))

    def test_source_export_excludes_consolidated_payloads(self):
        for name in ("data/build-cache/swiftpm/main/description.json", "data/exports/package/README.md", "data/worktrees/check/Sources/main.swift", "data/archives/topic/manifest.json", "data/build-evidence/main-cache-extras/binary"):
            self.assertEqual(source_export.excluded(name), "archived_or_local_payload")
        self.assertIsNone(source_export.excluded("Sources/BalloonSpace/App.swift"))
        self.assertIsNone(source_export.excluded("data/investigations/topic/README.md"))

    def test_source_export_excludes_raw_receipts_and_large_metadata(self):
        prefix = "data/investigations/storage-consolidation-20261014/"
        for name in ("root/move.json", "git/blob-audit.tsv", "cloud/recovery.json", "cloud/INPUT.md", "inventory/filesystem-inventory.json"):
            self.assertEqual(source_export.excluded(prefix + name), "local_storage_report_payload")
        for name in ("README.md", "root/README.md", "root/consolidate.py", "prevention/README.md"):
            self.assertIsNone(source_export.excluded(prefix + name))
        self.assertEqual(source_export.excluded("data/metadata.json", 1024*1024 + 1), "large_local_metadata")
        self.assertIsNone(source_export.excluded("data/metadata.json", 1024*1024))
        self.assertIsNone(source_export.excluded("Tests/Fixtures/input.json", 2*1024*1024))
        self.assertIsNone(source_export.excluded("Resources/meshes/input.json", 2*1024*1024))
        self.assertEqual(source_export.excluded("data/source-handoff-2026-10-01/verification-source-bundle-02e4f20/config"), "local_recipient_repository")
        self.assertEqual(source_export.excluded("data/topic/recipient.git/config"), "build_or_local_cache")

    def test_excessive_usage_and_scan_bound_are_review_warnings(self):
        usage = dict(logical_bytes=41*s.GIB, allocated_bytes=41*s.GIB, entries=1, complete=False)
        with patch.object(s, "cache_usage", return_value=usage):
            report = s.run(self.args)
        self.assertTrue(report["ok"])
        self.assertIn("excessive_cache_usage", self.codes(report))
        self.assertIn("cache_scan_incomplete", self.codes(report))

    def test_root_archive_media_and_manifest_outputs(self):
        for name in ("handoff.tar.xz", "results.json", "video.mp4"):
            (self.root / name).write_bytes(b"output")
        report = s.run(self.args)
        self.assertEqual(report["orphan_root_outputs"], ["handoff.tar.xz", "results.json", "video.mp4"])

    def test_unselected_forwarding_cache_variant_refused(self):
        (self.root / s.CACHE / "dev").symlink_to(self.root.parent, target_is_directory=True)
        self.assertIsNone(self.args.scratch_path)
        self.assertIn("invalid_cache_variant", self.codes(s.run(self.args)))
        tasks = self.root / s.CACHE / "tasks"
        tasks.mkdir()
        (tasks / "example").symlink_to("../main", target_is_directory=True)
        self.ledger()
        self.assertIn("invalid_cache_variant", self.codes(s.run(self.args)))

    def test_scan_bound_checked_before_child_enumeration(self):
        observed = dict(children=0, closed=0)
        class Children:
            def __iter__(self):
                return self
            def __next__(self):
                observed["children"] += 1
                raise AssertionError("No child should be requested once max_entries is reached")
            def close(self):
                observed["closed"] += 1
        with patch.object(s.os, "scandir", return_value=Children()):
            usage = s.cache_usage(self.root, 1, 10)
        self.assertFalse(usage["complete"])
        self.assertEqual(observed, dict(children=0, closed=1))

    def test_staged_type_change_cannot_bypass_size_limit(self):
        path = self.root / "data/changed.bin"
        path.symlink_to("missing-target")
        s.git(self.root, "add", "data/changed.bin")
        s.git(self.root, "-c", "user.name=Storage Fixture", "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "fixture")
        temporary = path.with_name("replacement.bin")
        temporary.write_bytes(b"\x00" * (s.MIB + 1))
        os.replace(temporary, path)
        s.git(self.root, "add", "data/changed.bin")
        self.args.max_staged_file_mib = 1
        self.assertIn("oversized_staged_file", self.codes(s.run(self.args)))

    def test_archive_name_substring_is_not_a_recovery_link(self):
        (self.root / "data/archives/README.md").write_text("example-longer is pending\n")
        report = s.run(self.args)
        self.assertEqual(report["archives"]["unindexed"], ["example"])

    def test_legacy_payload_requires_exact_ledger_index(self):
        (self.root / s.CACHE / "legacy/frozen-example").mkdir(parents=True)
        self.assertIn("invalid_legacy_ledger", self.codes(s.run(self.args)))
        self.ledger()
        ledger = json.loads((self.root / s.LEDGER).read_text())
        ledger["legacy_variants"] = [dict(name="frozen-example", evidence="data/investigations/example")]
        (self.root / s.LEDGER).write_text(json.dumps(ledger))
        self.assertTrue(s.run(self.args)["ok"])
        self.args.scratch_path = str(s.CACHE / "legacy/frozen-example")
        self.assertIn("invalid_scratch_path", self.codes(s.run(self.args)))


if __name__ == "__main__":
    unittest.main()
