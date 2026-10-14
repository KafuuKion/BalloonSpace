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
        (self.root / "data/indexes").mkdir()
        self.index()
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
        self.index()

    def index_entry(self, path, **updates):
        entry = dict(path=path, purpose="Fixture storage purpose", lifecycle="retained",
                     source_identity="fixture-v1", recovery="data/archives/README.md",
                     owner="fixture", references=["data/README.md"])
        entry.update(updates)
        return entry

    def index(self):
        roots = [self.index_entry("data/" + path.name) for path in (self.root / "data").iterdir() if path.is_dir()]
        packages = [self.index_entry(str(path.relative_to(self.root))) for domain in ("archives", "exports", "investigations")
                    if (self.root / "data" / domain).is_dir() for path in (self.root / "data" / domain).iterdir()
                    if path.is_dir() or (domain in {"archives", "exports"} and path.name.endswith(s.ARCHIVE_SUFFIXES))]
        (self.root / "data/indexes/worktrees.json").write_text(json.dumps(dict(schema=1, worktrees=[])))
        (self.root / "data/indexes/duplicates.json").write_text(json.dumps(dict(schema=1, scope="fixture")))
        (self.root / s.DATA_LIFECYCLE).write_text(json.dumps(dict(schema=1, roots=roots, packages=packages,
            indexes=dict(worktrees="data/indexes/worktrees.json", duplicates="data/indexes/duplicates.json", archives="data/archives/README.md"))))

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
        self.assertNotIn("git_ai_footprint", s.run(self.args))

    def test_git_ai_logical_size_warns_and_reports_allocated_bytes(self):
        self.assertEqual(self.args.max_gitai_gib, 1.0)
        self.assertEqual(s.parser().parse_args(["--max-gitai-gib", "0.5"]).max_gitai_gib, 0.5)
        path = self.root / ".git/ai/review/payload.bin"
        path.parent.mkdir(parents=True)
        with path.open("wb") as stream:
            stream.truncate(s.GIB + 1)
        self.args.max_gitai_gib = 1
        report = s.run(self.args)
        footprint = report["git_ai_footprint"]
        self.assertEqual(footprint["path"], ".git/ai")
        self.assertTrue(footprint["present"])
        self.assertGreater(footprint["logical_bytes"], s.GIB)
        self.assertGreaterEqual(footprint["allocated_bytes"], 0)
        self.assertIn("gitai_storage_review", self.codes(report))
        self.assertIn("APFS", footprint["physical_space_note"])

    def test_git_ai_incomplete_walk_is_an_error(self):
        path = self.root / ".git/ai/review/payload.bin"
        path.parent.mkdir(parents=True)
        path.write_bytes(b"payload")
        self.args.max_entries = 1
        report = dict(issues=[])
        s.check_git_ai_usage(self.root, self.args, report)
        self.assertFalse(report["git_ai_footprint"]["complete"])
        self.assertIn("gitai_scan_incomplete", self.codes(report))
        self.assertEqual(next(row["level"] for row in report["issues"] if row["code"] == "gitai_scan_incomplete"), "error")

    def test_git_ai_symlink_roots_fail_without_following(self):
        outside = self.root / "outside"
        outside.mkdir()
        (outside / "private.bin").write_bytes(b"outside")
        ai = self.root / ".git/ai"
        ai.symlink_to(outside, target_is_directory=True)
        report = dict(issues=[])
        s.check_git_ai_usage(self.root, self.args, report)
        self.assertIn("gitai_scan_failed", self.codes(report))
        self.assertFalse(report["git_ai_footprint"]["complete"])
        ai.unlink()
        git_dir = self.root / ".git"
        moved = self.root / ".git-real"
        git_dir.rename(moved)
        git_dir.symlink_to(outside, target_is_directory=True)
        report = dict(issues=[])
        s.check_git_ai_usage(self.root, self.args, report)
        self.assertIn("gitai_scan_failed", self.codes(report))
        git_dir.unlink()
        moved.rename(git_dir)

    def test_git_worktree_pointer_does_not_follow_common_git_directory(self):
        git_dir = self.root / ".git"
        moved = self.root / ".git-real"
        git_dir.rename(moved)
        git_dir.write_text("gitdir: /outside/common-dir\n")
        report = dict(issues=[])
        s.check_git_ai_usage(self.root, self.args, report)
        footprint = report["git_ai_footprint"]
        self.assertTrue(footprint["complete"])
        self.assertFalse(footprint["present"])
        self.assertIn("not followed", footprint["scope_note"])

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
        self.assertEqual(source_export.excluded("data/investigations/source-handoff-2026-10-01/verification-source-bundle-02e4f20/config"), "local_recipient_repository")
        self.assertEqual(source_export.excluded("data/topic/recipient.git/config"), "build_or_local_cache")

    def test_excessive_usage_warns_but_incomplete_storage_scan_fails(self):
        self.assertEqual(self.args.max_cache_gib, 4)
        self.assertEqual(s.parser().parse_args(["--max-cache-gib", "7"]).max_cache_gib, 7)
        usage = dict(logical_bytes=41*s.GIB, allocated_bytes=41*s.GIB, entries=1, complete=False)
        with patch.object(s, "cache_usage", return_value=usage):
            report = s.run(self.args)
        self.assertFalse(report["ok"])
        self.assertIn("excessive_cache_usage", self.codes(report))
        self.assertIn("cache_scan_incomplete", self.codes(report))
        self.assertEqual(next(row["level"] for row in report["issues"] if row["code"] == "cache_scan_incomplete"), "error")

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

    def test_current_restore_recipes_are_ast_checked_and_report_exact_syntax_path(self):
        bad = self.root / "data/archives/example/restore_xattrs.py"
        bad.write_text("def restore():\n    if True:\n    return None\n")
        (self.root / "data/archives/example/README.md").write_text(
            "[recovery recipe](recovery-recipes/restore_metadata.py)\n")
        recipe = self.root / "data/archives/example/recovery-recipes/restore_metadata.py"
        recipe.parent.mkdir()
        recipe.write_text("def restore():\n    return None\n")
        report = s.run(self.args)
        summary = report["restore_recipes"]
        self.assertEqual(summary["checked_paths"], [
            "data/archives/example/recovery-recipes/restore_metadata.py",
            "data/archives/example/restore_xattrs.py",
        ])
        self.assertEqual(summary["checked_count"], 2)
        self.assertTrue(summary["complete"])
        self.assertIn("invalid_archive_restore_recipe", self.codes(report))
        error = next(row for row in summary["errors"] if "syntax" in row["error"])
        self.assertEqual(error["path"], "data/archives/example/restore_xattrs.py")

    def test_restore_recipe_scan_refuses_symlinks_and_fails_closed_on_budget(self):
        outside = self.root / "outside.py"
        outside.write_text("def safe():\n    pass\n")
        (self.root / "data/archives/example/restore_external.py").symlink_to(outside)
        report = s.run(self.args)
        self.assertIn("archive_restore_recipe_scan_incomplete", self.codes(report))
        self.assertTrue(any(row["path"] == "data/archives/example/restore_external.py"
                            for row in report["restore_recipes"]["errors"]))

        (self.root / "data/archives/example/restore_safe.py").write_text("def safe():\n    pass\n")
        with patch.object(s, "RESTORE_RECIPE_MAX_FILE_BYTES", 1):
            report = s.run(self.args)
        self.assertFalse(report["restore_recipes"]["complete"])
        self.assertIn("archive_restore_recipe_scan_incomplete", self.codes(report))
        self.assertNotIn("data/archives/example/restore_safe.py", report["restore_recipes"]["checked_paths"])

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

    def update_index(self, **updates):
        index = json.loads((self.root / s.DATA_LIFECYCLE).read_text())
        index.update(updates)
        (self.root / s.DATA_LIFECYCLE).write_text(json.dumps(index))

    def test_dated_topic_is_not_a_data_domain_and_mapping_is_actionable(self):
        old = "data/standalone-20261014"
        target = "data/investigations/standalone-20261014"
        (self.root / target).mkdir(parents=True)
        self.index()
        self.update_index(path_migrations=[dict(source=old, target=target)])
        (self.root / old).mkdir()
        report = s.run(self.args)
        self.assertIn("noncanonical_data_child", self.codes(report))
        self.assertIn("legacy_data_topic", self.codes(report))
        self.assertIn(old + " -> " + target, next(row["paths"] for row in report["issues"] if row["code"] == "legacy_data_topic"))

    def test_nested_deprecated_detected_but_root_boundary_is_allowed(self):
        (self.root / "__deprecated/batch").mkdir(parents=True)
        (self.root / "data/investigations/example/deep/__deprecated").mkdir(parents=True)
        (self.root / "data/investigations/symlink-topic").mkdir(parents=True)
        (self.root / "data/investigations/symlink-topic/__deprecated").symlink_to("../../archives/example", target_is_directory=True)
        self.index()
        report = s.run(self.args)
        self.assertEqual(report["deprecated_boundaries"]["nested"], ["data/investigations/example/deep/__deprecated"])
        self.assertIn("nested_deprecated_boundary", self.codes(report))
        self.assertNotIn("orphan_root_output", self.codes(report))

    def test_purpose_index_covers_new_exports_and_investigations(self):
        for domain in ("exports", "investigations"):
            (self.root / "data" / domain / "new-topic").mkdir(parents=True)
        report = s.run(self.args)
        self.assertEqual(report["data_lifecycle"]["unindexed_packages"], ["data/exports/new-topic", "data/investigations/new-topic"])
        self.assertIn("unindexed_data_purpose", self.codes(report))
        self.index()
        self.assertTrue(s.run(self.args)["ok"])

    def test_loose_archives_require_package_entries_but_sidecars_do_not(self):
        for domain in ("exports", "archives"):
            (self.root / "data" / domain).mkdir(exist_ok=True)
            (self.root / "data" / domain / "bundle.tar.xz").write_bytes(b"archive fixture")
            (self.root / "data" / domain / "bundle.tar.xz.sha256").write_text("fixture identity")
        report = s.run(self.args)
        self.assertEqual(report["data_lifecycle"]["unindexed_packages"], ["data/archives/bundle.tar.xz", "data/exports/bundle.tar.xz"])
        self.index()
        self.assertTrue(s.run(self.args)["ok"], s.run(self.args)["issues"])

    def test_missing_malformed_and_escaped_lifecycle_indexes_fail(self):
        ledger = self.root / s.DATA_LIFECYCLE
        ledger.unlink()
        self.assertIn("invalid_data_lifecycle_index", self.codes(s.run(self.args)))
        for value in ({"schema": 2}, [], {"schema": 1, "roots": "wrong"}):
            ledger.write_text(json.dumps(value))
            self.assertIn("invalid_data_lifecycle_index", self.codes(s.run(self.args)))
        self.index()
        index = json.loads(ledger.read_text())
        index["roots"][0]["recovery"] = "../outside.md"
        ledger.write_text(json.dumps(index))
        self.assertIn("invalid_data_lifecycle_index", self.codes(s.run(self.args)))

    def test_blank_purpose_and_missing_reference_are_not_coverage(self):
        for field, value in (("purpose", "  "), ("references", ["data/missing.md"]), ("source_identity", {})):
            self.index()
            ledger = json.loads((self.root / s.DATA_LIFECYCLE).read_text())
            ledger["packages"][0][field] = value
            self.update_index(packages=ledger["packages"])
            self.assertIn("invalid_data_lifecycle_index", self.codes(s.run(self.args)))

    def test_frozen_snapshot_and_registered_worktree_exclusions_are_explicit(self):
        frozen = "data/archives/example/restored"
        tree = self.root / "data/worktrees/registered"
        (self.root / frozen / "data/__deprecated").mkdir(parents=True)
        (tree / "data/__deprecated").mkdir(parents=True)
        self.index()
        self.update_index(scan_exclusions=[dict(path=frozen, purpose="Frozen full restoration fixture", reference="data/archives/README.md")])
        with patch.object(s, "registered_worktrees", return_value=[tree]):
            report = s.run(self.args)
        self.assertEqual(report["deprecated_boundaries"]["nested"], [])
        self.assertEqual(report["deprecated_boundaries"]["skipped_roots"], [frozen, "data/worktrees/registered"])
        self.assertIn("unindexed_worktree", self.codes(report))
        self.assertNotIn("orphan_worktree_directory", self.codes(report))

    def test_frozen_exclusion_cannot_hide_domain_or_deprecated_boundary(self):
        for path in ("data/archives", "data/archives/example/__deprecated", "data/exports/active-topic", "data/investigations/active-topic"):
            (self.root / path).mkdir(parents=True, exist_ok=True)
            self.update_index(scan_exclusions=[dict(path=path, purpose="Invalid scope", reference="data/archives/README.md")])
            self.assertIn("invalid_data_lifecycle_index", self.codes(s.run(self.args)))

    def test_nested_scan_bound_is_reported_without_false_acceptance(self):
        self.args.max_entries = 1
        report = s.run(self.args)
        self.assertFalse(report["deprecated_boundaries"]["complete"])
        self.assertIn("data_structure_scan_incomplete", self.codes(report))
        self.assertFalse(report["ok"])

    def test_internal_links_and_archive_discovery_do_not_follow_symlinks(self):
        (self.root / "data/real.md").write_text("recovery")
        (self.root / "data/link.md").symlink_to("real.md")
        (self.root / "README.md").write_text("[linked](data/link.md)\n")
        (self.root / "data/archives/example-alias").symlink_to("example", target_is_directory=True)
        (self.root / "data/archives/README.md").write_text("[alias](example-alias/)\n")
        report = s.run(self.args)
        self.assertIn("broken_current_link", self.codes(report))
        self.assertEqual(report["current_links"]["broken"][0]["target"], "data/link.md")
        self.assertEqual(report["archives"]["unindexed"], ["example"])

    def test_retired_admin_rows_are_classified_separately_from_active_worktrees(self):
        active = self.root / "data/worktrees/active"
        retired = self.root / "__deprecated/batch/registered-worktrees/retired"
        active.mkdir(parents=True)
        self.index()
        entries = [
            self.index_entry(str(active), lifecycle="active"),
            self.index_entry(str(retired), lifecycle="retired_working_directory_deleted_with_archived_recovery/admin_retained"),
        ]
        (self.root / "data/indexes/worktrees.json").write_text(json.dumps(dict(schema=1, worktrees=entries)))
        with patch.object(s, "registered_worktrees", return_value=[active, retired]):
            report = s.run(self.args)
        summary = report["worktree_lifecycle"]
        self.assertEqual(summary["active_registered"], [str(active)])
        self.assertEqual(summary["retired_admin_retained"], [str(retired)])
        self.assertNotIn("unindexed_worktree", self.codes(report))

    def test_active_cache_lease_is_visible_even_before_cache_directory_exists(self):
        evidence = "data/investigations/example"
        (self.root / evidence).mkdir(parents=True, exist_ok=True)
        lease = dict(name="native-check", status="active", evidence=evidence,
                     started_at="2026-10-14T00:00:00Z", owner="fixture owner",
                     source_identity="fixture-source", max_new_bytes=4096,
                     storage_budget_note="Bounded fixture reservation")
        (self.root / s.LEDGER).write_text(json.dumps(dict(schema=1, variants=[lease])))
        self.index()
        report = s.run(self.args)
        self.assertEqual(report["task_variants"]["leases"], [dict(
            name="native-check", cache_present=False, started_at=lease["started_at"],
            owner="fixture owner", source_identity="fixture-source", max_new_bytes=4096,
            storage_budget_note="Bounded fixture reservation")])

    def test_orphan_worktree_and_missing_registered_entry_fail(self):
        tree = self.root / "data/worktrees/orphan"
        tree.mkdir(parents=True)
        self.index()
        report = s.run(self.args)
        self.assertIn("orphan_worktree_directory", self.codes(report))
        with patch.object(s, "registered_worktrees", return_value=[tree]):
            report = s.run(self.args)
        self.assertIn("unindexed_worktree", self.codes(report))
        self.assertNotIn("orphan_worktree_directory", self.codes(report))

    def test_worktree_pending_is_warning_and_malformed_identity_is_error(self):
        tree = self.root / "data/worktrees/registered"
        tree.mkdir(parents=True)
        self.index()
        entry = self.index_entry(str(tree), lifecycle="approval_pending")
        worktrees = self.root / "data/indexes/worktrees.json"
        worktrees.write_text(json.dumps(dict(schema=1, worktrees=[entry])))
        with patch.object(s, "registered_worktrees", return_value=[tree]):
            report = s.run(self.args)
        self.assertTrue(report["ok"], report["issues"])
        self.assertIn("pending_worktree_disposition", self.codes(report))
        entry.pop("source_identity")
        entry.update(head="a" * 40, branch=None)
        worktrees.write_text(json.dumps(dict(schema=1, worktrees=[entry])))
        with patch.object(s, "registered_worktrees", return_value=[tree]):
            self.assertTrue(s.run(self.args)["ok"])
        entry["head"] = "not-a-source-identity"
        worktrees.write_text(json.dumps(dict(schema=1, worktrees=[entry])))
        with patch.object(s, "registered_worktrees", return_value=[tree]):
            self.assertIn("invalid_worktree_lifecycle_index", self.codes(s.run(self.args)))

    def test_manifest_and_worktree_discovery_require_real_index_files(self):
        (self.root / "data/indexes/duplicates.json").write_text("[]")
        self.assertIn("invalid_data_lifecycle_index", self.codes(s.run(self.args)))
        self.index()
        (self.root / "data/indexes/worktrees.json").write_text('{"schema":1}')
        self.assertIn("invalid_worktree_lifecycle_index", self.codes(s.run(self.args)))

    def test_symlink_data_domain_and_index_inputs_are_refused(self):
        (self.root / "data/exports").symlink_to("archives", target_is_directory=True)
        self.assertIn("noncanonical_data_child", self.codes(s.run(self.args)))
        ledger = self.root / s.DATA_LIFECYCLE
        ledger.unlink()
        ledger.symlink_to("duplicates.json")
        self.assertIn("invalid_data_lifecycle_index", self.codes(s.run(self.args)))


if __name__ == "__main__":
    unittest.main()
