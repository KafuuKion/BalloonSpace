#!/usr/bin/env python3
"""Build and independently verify a committed incremental handoff.

This is the final-delivery variant of incremental-preparation/build_incremental_bundle.py.
It is intentionally not run during preparation. It requires an explicit validation
checklist whose source files and SHA256 values are checked and preserved in the archive.
"""
import argparse
import hashlib
import importlib.util
import json
import re
import shutil
import struct
import subprocess
import tarfile
from pathlib import Path
from pathlib import PurePosixPath

ROOT = Path(__file__).resolve().parents[4]
PREP = ROOT / "data/investigations/source-handoff-2026-10-01/incremental-preparation"
HERE = Path(__file__).resolve().parent
DEFAULT_BASE = "02e4f209f3375ad50918e42b2364acb6ec4ec112"
BUILD22_REFERENCE = {
    "version": "2.1.0",
    "build": 22,
    "source_commit": "7ed2f5ea48576882919da803c0829e79c6d17e42",
    "packaging_checks": 16,
    "evidence": "docs/handoff/root-startup-2026-10-01-current.md",
    "evidence_at_build22_sha256": "b0e8181625034bcdb3976e2ce4eccdb58cc4a9c03eaa516069bda8c5e2e1a3ab",
    "evidence_commit": "7ed2f5ea48576882919da803c0829e79c6d17e42",
    "archive_member": "validation-sources/preparation-baseline/docs/handoff/root-startup-2026-10-01-current.md",
    "scope_note": "Known packaged-app snapshot at preparation time; not a claim about the eventual final tip/package.",
}


def git(*args, cwd=ROOT):
    return subprocess.check_output(["git", "-C", str(cwd), *map(str, args)])


def run(label, command, evidence, cwd=ROOT, check=True):
    result = subprocess.run(list(map(str, command)), cwd=cwd, capture_output=True)
    (evidence / (label + ".log")).write_bytes(result.stdout + result.stderr)
    if check:
        result.check_returncode()
    return result


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def file_record(path):
    data = path.read_bytes()
    return {"filename": path.name, "bytes": len(data), "sha256": sha256(data)}


def load_auditor():
    path = PREP / "audit_incremental_blobs.py"
    spec = importlib.util.spec_from_file_location("incremental_blob_audit", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def read_validation(path, rules, tip, audit_module):
    raw = path.read_bytes()
    filename_reason = rules.excluded(PurePosixPath(path.name).as_posix())
    if filename_reason:
        raise RuntimeError("Validation checklist filename rejected by shared export path rule: " + filename_reason)
    reason = rules.content_exclusion(raw)
    if reason:
        raise RuntimeError("Validation checklist rejected by shared export content rule: " + reason)
    doc = json.loads(raw)
    if doc.get("schema") != "balloonspace-incremental-validation-checklist-v1":
        raise ValueError("Unexpected validation checklist schema")
    app = doc.get("app_identity")
    if not isinstance(app, dict) or not all(app.get(key) for key in ("version", "build", "source_commit", "source_path")):
        raise ValueError("app_identity must include version, build, source_commit, and source_path")
    if not re.fullmatch(r"[0-9a-f]{40}", str(app["source_commit"])):
        raise ValueError("app_identity.source_commit must be a full commit SHA")
    subprocess.run(["git", "-C", str(ROOT), "merge-base", "--is-ancestor", app["source_commit"], tip], check=True)
    milestones = doc.get("milestones")
    if not isinstance(milestones, list) or not milestones:
        raise ValueError("Provide at least one milestone record; do not infer validation results")
    source_records = []
    source_payloads = {}
    for row in milestones:
        if not isinstance(row, dict) or not row.get("name") or row.get("status") not in {"passed", "partial", "not_run", "blocked"}:
            raise ValueError("Each milestone needs name and explicit status: passed, partial, not_run, or blocked")
        source = row.get("source")
        if not isinstance(source, dict) or not source.get("path") or not source.get("sha256"):
            raise ValueError("Each milestone must retain a source path and SHA256")
        source_path = PurePosixPath(source["path"])
        if source_path.is_absolute() or ".." in source_path.parts:
            raise ValueError("Validation source path must be a safe project-relative path")
        excluded = rules.excluded(source["path"])
        if excluded or audit_module.private_runtime_path(source["path"]):
            raise ValueError("Validation source excluded by shared export rule: " + str(source["path"]) + " (" + str(excluded) + ")")
        source_data = git("cat-file", "blob", tip + ":" + source["path"])
        if sha256(source_data) != source["sha256"]:
            raise ValueError("Validation source SHA256 does not match committed tip: " + str(source["path"]))
        source_reason = rules.content_exclusion(source_data)
        if source_reason:
            raise RuntimeError("Validation source rejected by shared export content rule: " + str(source["path"]) + " (" + source_reason + ")")
        source_payloads[source["path"]] = source_data
    app_path = PurePosixPath(app["source_path"])
    if app_path.is_absolute() or ".." in app_path.parts or rules.excluded(app["source_path"]) or audit_module.private_runtime_path(app["source_path"]):
        raise ValueError("app_identity source_path must be a safe exportable project-relative path")
    app_data = git("cat-file", "blob", tip + ":" + app["source_path"])
    if app.get("source_sha256") != sha256(app_data):
        raise ValueError("app_identity source_sha256 does not match committed tip")
    app_reason = rules.content_exclusion(app_data)
    if app_reason:
        raise RuntimeError("App identity source rejected by shared export content rule: " + app_reason)
    source_payloads[app["source_path"]] = app_data
    for source_path, source_data in sorted(source_payloads.items()):
        source_records.append({"path": source_path, "archive_path": "validation-sources/" + source_path, "bytes": len(source_data), "sha256": sha256(source_data)})
    if doc.get("limitations") != {
        "complete_svg_generation": "not_complete",
        "physical_authentication": "not_complete",
        "dynamic_registration": "not_complete",
        "formal_release": "not_released",
        "edr_investigation": "paused",
        "menu_bar_investigation": "paused",
        "blur_research": "low_priority_public_api_prototypes_only; screen-capture-then-blur excluded",
    }:
        raise ValueError("Checklist limitations must preserve the current product boundary exactly")
    app_source_record = next(row for row in source_records if row["path"] == app["source_path"])
    return raw, doc, source_records, app_source_record, source_payloads


def verify_bundle(base, tip, bundle, evidence, audit_module, rules):
    run("bundle-verify-source", ["git", "bundle", "verify", bundle], evidence)
    heads = run("bundle-heads", ["git", "bundle", "list-heads", bundle], evidence).stdout.decode().splitlines()
    if heads != [tip + " HEAD"]:
        raise RuntimeError("Bundle must advertise exactly the frozen final tip as HEAD")
    with bundle.open("rb") as stream:
        header = []
        while True:
            line = stream.readline()
            if not line:
                raise RuntimeError("Missing bundle pack header separator")
            if line == b"\n":
                break
            header.append(line.decode("utf-8").rstrip("\n"))
        pack_header = stream.read(12)
    if pack_header[:4] != b"PACK":
        raise RuntimeError("Bundle does not contain a valid PACK header")
    transmitted_count = struct.unpack(">I", pack_header[8:12])[0]
    prerequisites = [row.split(" ", 1)[0][1:] for row in header if row.startswith("-")]
    if prerequisites != [base]:
        raise RuntimeError("Bundle prerequisite must be exactly the selected base")

    fixture = ROOT / ".build" / "incremental-final-recipient" / (tip[:12] + ".git")
    if fixture.exists():
        raise RuntimeError("Refusing to overwrite existing recipient validation cache: " + str(fixture))
    fixture.parent.mkdir(parents=True, exist_ok=True)
    run("recipient-init", ["git", "init", "--bare", fixture], evidence)
    fixture_git = ["git", "--git-dir=" + str(fixture)]
    run("recipient-base-fetch", fixture_git + ["fetch", "--no-tags", str(ROOT), base + ":refs/heads/received-base"], evidence)
    run("recipient-bundle-verify", fixture_git + ["bundle", "verify", bundle], evidence)
    before = {p.name for p in (fixture / "objects/pack").glob("*.idx")}
    ref = "refs/heads/codex/local-sync-" + tip[:12]
    run("recipient-bundle-unbundle", fixture_git + ["bundle", "unbundle", bundle], evidence)
    run("recipient-ref", fixture_git + ["update-ref", ref, tip], evidence)
    after = {p.name for p in (fixture / "objects/pack").glob("*.idx")}
    new_indexes = sorted(after - before)
    if not new_indexes:
        raise RuntimeError("Recipient import did not create an incremental pack")

    expected_output = run("expected-delta-objects", ["git", "rev-list", "--objects", base + ".." + tip], evidence).stdout.decode()
    expected = {line.split(" ", 1)[0] for line in expected_output.splitlines() if line}
    if not expected:
        raise RuntimeError("Refusing to create an empty increment")
    base_output = run("base-reachable-objects", ["git", "rev-list", "--objects", base], evidence).stdout.decode()
    base_objects = {line.split(" ", 1)[0] for line in base_output.splitlines() if line}
    paths = {}
    for output in (expected_output, base_output):
        for line in output.splitlines():
            fields = line.split(" ", 1)
            if len(fields) == 2:
                paths.setdefault(fields[0], set()).add(fields[1])

    packed = set()
    pack_rows = []
    for index_name in new_indexes:
        index_path = fixture / "objects/pack" / index_name
        listing = run("verify-pack-" + index_name[:12], fixture_git + ["verify-pack", "-v", index_path], evidence).stdout.decode()
        ids = {row.split()[0] for row in listing.splitlines() if re.match(r"^[0-9a-f]{40} (commit|tree|blob|tag) ", row)}
        packed.update(ids)
        pack_rows.append({"index": index_name, "objects": len(ids)})
    missing = expected - packed
    extras = packed - expected
    if missing:
        raise RuntimeError("Imported pack is missing required delta objects: " + str(len(missing)))
    if not extras <= base_objects:
        raise RuntimeError("Imported pack contains objects outside delta and selected base")
    if not len(expected) <= transmitted_count <= len(packed):
        raise RuntimeError("Impossible transmitted/imported object counts")
    transmitted_base_count = transmitted_count - len(expected)
    borrowed_base_count = len(packed) - transmitted_count
    if transmitted_base_count + borrowed_base_count != len(extras):
        raise RuntimeError("Transmitted and thin-pack borrowed base counts do not reconcile")

    blob_count = 0
    findings = []
    for oid in sorted(packed):
        obj_type = subprocess.check_output(fixture_git + ["cat-file", "-t", oid], cwd=ROOT).decode().strip()
        if obj_type != "blob":
            continue
        payload = git("--git-dir=" + str(fixture), "cat-file", "blob", oid)
        blob_count += 1
        reasons = []
        content_reason = rules.content_exclusion(payload)
        if content_reason:
            reasons.append(content_reason)
        for path in paths.get(oid, set()):
            if audit_module.private_runtime_path(path):
                reasons.append("private_user_runtime_state")
            build_reason = audit_module.build_artifact(path, payload, rules)
            if build_reason:
                reasons.append(build_reason)
            if rules.excluded(path) == "credential_file":
                reasons.append("credential_filename")
        if reasons:
            findings.append({"oid": oid, "categories": sorted(set(reasons)), "matched_content": "[REDACTED]"})
    pack_audit = {"schema": "balloonspace-imported-pack-blob-audit-v1", "scanned_blobs": blob_count, "findings": findings, "scope": "Every object in each newly imported recipient pack, including transmitted and thin-pack repaired objects; path rules reused from scripts/dev/export_source_handoff.py"}
    if findings:
        raise RuntimeError("Imported pack blob audit found " + str(len(findings)) + " finding(s); values were redacted")

    received_tip = run("recipient-tip", fixture_git + ["rev-parse", ref], evidence).stdout.decode().strip()
    received_tree = run("recipient-tree", fixture_git + ["rev-parse", ref + "^{tree}"], evidence).stdout.decode().strip()
    source_tree = run("source-tree", ["git", "rev-parse", tip + "^{tree}"], evidence).stdout.decode().strip()
    if received_tip != tip or received_tree != source_tree:
        raise RuntimeError("Recipient tip or tree does not match the frozen source")
    return {
        "header_prerequisites": prerequisites,
        "advertised_heads": heads,
        "transmitted_objects": transmitted_count,
        "required_delta_objects": len(expected),
        "imported_pack_objects": len(packed),
        "transmitted_base_objects_reused": transmitted_base_count,
        "borrowed_thin_base_objects": borrowed_base_count,
        "missing_delta_objects": len(missing),
        "recipient_packs": pack_rows,
        "pack_blob_audit": pack_audit,
        "tip_matches": received_tip == tip,
        "tree_matches": received_tree == source_tree,
        "fixture_mode": "Fresh bare recipient; selected base fetched as its own history, then the bundle pack is unbundled and its tip assigned to a new sync ref; newly imported pack objects counted and checked directly.",
        "passed": True,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default=DEFAULT_BASE, help="Full commit SHA already delivered to recipient (default: 02e4f20...)")
    parser.add_argument("--tip", required=True, help="Frozen full commit SHA; must equal current HEAD")
    parser.add_argument("--validation", required=True, type=Path, help="Explicit milestone validation checklist JSON")
    parser.add_argument("--threads", type=int, default=4, help="xz worker limit, 1..9; default 4")
    parser.add_argument("--memlimit", default="3GiB", help="xz --memlimit-compress budget, matched to available memory")
    args = parser.parse_args()

    if not re.fullmatch(r"[0-9a-f]{40}", args.tip) or not re.fullmatch(r"[0-9a-f]{40}", args.base):
        raise SystemExit("--base and --tip must be full lowercase 40-character commit SHAs")
    if not 1 <= args.threads <= 9:
        raise SystemExit("--threads must be between 1 and 9")
    base = git("rev-parse", args.base + "^{commit}").decode().strip()
    tip = git("rev-parse", args.tip + "^{commit}").decode().strip()
    head = git("rev-parse", "HEAD^{commit}").decode().strip()
    if base != args.base or tip != args.tip:
        raise SystemExit("Resolved base/tip differs from the supplied full commit SHA")
    if tip != head:
        raise SystemExit("Frozen --tip must equal HEAD exactly; no moving-ref or working-tree export")
    if base == tip:
        raise SystemExit("Base and tip must differ")
    subprocess.run(["git", "-C", str(ROOT), "merge-base", "--is-ancestor", base, tip], check=True)
    validation_path = args.validation.resolve()
    if not validation_path.is_file():
        raise SystemExit("Validation checklist does not exist: " + str(validation_path))

    auditor = load_auditor()
    rules = auditor.load_export_rules()
    validation_raw, validation, validation_sources, app_source, validation_payloads = read_validation(validation_path, rules, tip, auditor)
    build22_evidence = git("cat-file", "blob", BUILD22_REFERENCE["evidence_commit"] + ":" + BUILD22_REFERENCE["evidence"])
    if sha256(build22_evidence) != BUILD22_REFERENCE["evidence_at_build22_sha256"]:
        raise RuntimeError("Historical build22 source evidence SHA256 did not match the frozen record")
    if rules.content_exclusion(build22_evidence) or rules.excluded(BUILD22_REFERENCE["evidence"]):
        raise RuntimeError("Historical build22 source evidence rejected by shared export rule")
    validation_payloads["preparation-baseline/" + BUILD22_REFERENCE["evidence"]] = build22_evidence
    validation_sources.append({"path": BUILD22_REFERENCE["evidence"], "archive_path": BUILD22_REFERENCE["archive_member"], "bytes": len(build22_evidence), "sha256": sha256(build22_evidence), "commit": BUILD22_REFERENCE["evidence_commit"]})
    evidence = HERE / ("delivery-" + tip[:12])
    if evidence.exists():
        raise SystemExit("Refusing to overwrite existing evidence directory: " + str(evidence))
    exports = ROOT / "data/investigations/source-handoff-2026-10-01/exports"
    exports.mkdir(parents=True, exist_ok=True)
    delivery_name = f"BalloonSpace-incremental-{base[:7]}-{tip[:7]}"
    delivery = exports / delivery_name
    archive_path = exports / (delivery_name + ".tar.xz")
    if delivery.exists() or archive_path.exists():
        raise SystemExit("Refusing to overwrite an existing delivery path")
    evidence.mkdir(parents=True)
    delivery.mkdir()

    # Perform the real per-commit scan at execution time; do not trust a supplied summary.
    blob_audit = auditor.audit(base, tip)
    (evidence / "blob-audit.json").write_text(json.dumps(blob_audit, ensure_ascii=False, indent=2) + "\n")
    if blob_audit["findings"]:
        raise RuntimeError("Per-commit blob audit found findings; export stopped")

    bundle = delivery / (delivery_name + ".bundle")
    if git("rev-parse", "HEAD^{commit}").decode().strip() != tip:
        raise RuntimeError("HEAD changed after the frozen tip check; refusing bundle creation")
    run("bundle-create", ["git", "-c", "pack.compression=9", "-c", "pack.threads=8", "-c", "pack.window=128", "-c", "pack.depth=128", "bundle", "create", bundle, "HEAD", "^" + base], evidence)
    if git("rev-parse", "HEAD^{commit}").decode().strip() != tip:
        raise RuntimeError("HEAD changed during bundle creation; refusing to continue")
    coverage = verify_bundle(base, tip, bundle, evidence, auditor, rules)
    (evidence / "object-coverage.json").write_text(json.dumps(coverage, ensure_ascii=False, indent=2) + "\n")

    commit_output = run("commit-list", ["git", "log", "--reverse", "--format=%H%x09%s", base + ".." + tip], evidence).stdout.decode()
    commits = [{"commit": line.split("\t", 1)[0], "subject": line.split("\t", 1)[1]} for line in commit_output.splitlines()]
    validation_sha = sha256(validation_raw)
    (delivery / "validation-checklist.json").write_bytes(validation_raw)
    for rel_path, payload in validation_payloads.items():
        target = delivery / "validation-sources" / PurePosixPath(rel_path)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(payload)
    validation_summary = {
        "checklist_schema": validation["schema"],
        "checklist_sha256": validation_sha,
        "checklist_archive_member": "validation-checklist.json",
        "app_identity": validation["app_identity"],
        "app_identity_source": app_source,
        "milestones": validation["milestones"],
        "milestone_source_files": validation_sources,
        "limitations": validation["limitations"],
        "known_build22_reference_at_preparation": BUILD22_REFERENCE,
        "external_candidate_work": validation.get("external_candidate_work", "waiting; does not block this local package"),
    }
    manifest = {
        "schema": "balloonspace-incremental-git-handoff-v2",
        "base": base,
        "tip": tip,
        "tip_is_head": True,
        "commit_count": len(commits),
        "commits": commits,
        "bundle": file_record(bundle),
        "blob_audit": blob_audit,
        "bundle_verification": coverage,
        "validation": validation_summary,
        "source_handoff_baseline": {
            "recommended_base": DEFAULT_BASE,
            "previous_delivery_tip": DEFAULT_BASE,
            "previous_859_package": "BalloonSpace-incremental-859bb58-02e4f20.tar.xz",
            "recipient_note": "A recipient that only has 859bb58 must first import and verify the previous package to obtain 02e4f20, or use an available compatible base and rerun the full audit.",
        },
        "contents": "Bundle contains the committed Git delta only. Archive also carries README, manifest, exact supplied validation checklist, and byte-identical copies of referenced validation sources from the frozen tip plus the historical build22 source note. No uncommitted working-tree files, App caches, credentials, or compiler/App products.",
    }
    readme = f"""# BalloonSpace本地增量交付

固定基线：`{base}`。固定终点：`{tip}`。共{len(commits)}个提交。bundle仅包含已提交Git对象；归档另附验证清单及其提交内证据原件。正式发布状态以当前核验清单为准，不由本增量包自动宣告。

## 接收基线

本包默认从上次已交付终点`{DEFAULT_BASE}`开始。上次包为`BalloonSpace-incremental-859bb58-02e4f20.tar.xz`，它把`859bb58f965f0530d722a805c1bdc365942a095f`推进到`02e4f209f3375ad50918e42b2364acb6ec4ec112`。接收方若仍只有859bb58，先导入并核验上次包；若不能导入，则选择接收方已有的兼容基线并重新生成完整审计。

## 导入

解压后在接收方BalloonSpace仓库运行：

```bash
git bundle verify "{bundle.name}"
git fetch "{bundle.name}" HEAD:refs/heads/codex/local-sync-{tip[:12]}
git log --oneline {base}..refs/heads/codex/local-sync-{tip[:12]}
```

这只创建同步分支。审核者可在接收方工作分支决定如何整合。

## 验证证据

manifest保留每个里程碑的状态、原始证据路径与SHA256；归档中的`validation-checklist.json`是本次提供的原始验证清单，引用的已提交证据原件保存在`validation-sources/`。build22的历史身份记录为2.1.0build22，来源commit `7ed2f5ea48576882919da803c0829e79c6d17e42`，16项包装检查；该历史快照及当时的接续文档原件SHA也放入归档，但不代表本包tip对应的当前App身份。当前App身份和实际验证范围见manifest中的`validation`。

## 当前范围限制

完整SVG生成、完整物理认证、动态注册及正式发布尚未完成。EDR和菜单栏调查按既定安排暂停。背景模糊研究保持低优先级，仅限公开API原型；排除屏幕捕获后自行模糊方案。依赖外部候选的工作可记录为等待，不阻塞本地增量包。

## 完整性

bundle先经真实逐提交blob审计，再导入新建的独立bare接收仓库。manifest记录所需增量对象覆盖、接收pack对象、复用基线对象及thin-pack修复借入对象；这些数量不要求彼此相等。接收端tip/tree必须与固定终点一致，全部新增导入pack blob均按项目现有凭据、私有运行态和编译产物规则扫描。压缩采用`xz -9e`，线程数为{args.threads}，压缩内存限制为`{args.memlimit}`。归档成员SHA256与字节数已逐一回读校验。

## 提交

""" + "\n".join(f"- `{row['commit']}`：{row['subject']}" for row in commits) + "\n"
    (delivery / "README.md").write_text(readme)
    (delivery / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")

    members = [bundle, delivery / "README.md", delivery / "manifest.json", delivery / "validation-checklist.json"]
    members.extend(sorted((delivery / "validation-sources").rglob("*")))
    members = [path for path in members if path.is_file()]
    member_paths = {item: delivery_name + "/" + item.relative_to(delivery).as_posix() for item in members}
    member_records = {member_paths[item]: file_record(item) for item in members}
    xz = shutil.which("xz")
    if not xz:
        raise RuntimeError("xz is required")
    with archive_path.open("xb") as output:
        proc = subprocess.Popen([xz, "-9e", "-T" + str(args.threads), "--memlimit-compress=" + args.memlimit, "-c"], stdin=subprocess.PIPE, stdout=output, stderr=subprocess.PIPE)
        with tarfile.open(fileobj=proc.stdin, mode="w|", format=tarfile.PAX_FORMAT) as tar:
            for item in members:
                info = tarfile.TarInfo(member_paths[item])
                info.size = item.stat().st_size
                info.mode = 0o644
                info.mtime = 0
                info.uid = info.gid = 0
                info.uname = info.gname = ""
                with item.open("rb") as content:
                    tar.addfile(info, content)
        proc.stdin.close()
        compression_log = proc.stderr.read()
        code = proc.wait()
    (evidence / "compression.log").write_bytes(compression_log)
    if code != 0:
        raise RuntimeError("xz compression failed with exit code " + str(code))
    readback = {}
    with tarfile.open(archive_path, "r:xz") as tar:
        for member in tar:
            if not member.isfile() or member.name not in member_records or member.name in readback:
                raise RuntimeError("Unexpected or duplicate archive member: " + member.name)
            content = tar.extractfile(member).read()
            readback[member.name] = {"filename": Path(member.name).name, "bytes": len(content), "sha256": sha256(content)}
    if readback != member_records:
        raise RuntimeError("Archive member readback mismatch")
    archive_record = file_record(archive_path)
    final_record = {"archive": str(archive_path), **archive_record, "compression": {"codec": "xz", "preset": "-9e", "threads": args.threads, "memlimit_compress": args.memlimit}, "members": readback, "passed": True}
    (evidence / "archive-verification.json").write_text(json.dumps(final_record, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"archive": str(archive_path), "bytes": archive_record["bytes"], "sha256": archive_record["sha256"], "base": base, "tip": tip, "commit_count": len(commits), "passed": True}, ensure_ascii=False))


if __name__ == "__main__":
    main()
