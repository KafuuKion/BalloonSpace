#!/usr/bin/env python3
"""Export committed source snapshots and an explicitly separate research overlay."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import subprocess
import tarfile
import time
from history_identity import resolve_commit

ROOT = Path(__file__).resolve().parents[2]
V1 = "d9075a688d43ab5ba6e7992a0513fe8756ee8e26"
V2 = "372efc0111ea73e6f90eb63f1a8595b0048c2fa7"
ROOT_NAME = "BalloonSpace-source-handoff-2026-10-01"
OVERLAY_DIRS = (
    "data/investigations/accelerate-threading-control-2026-10-01",
    "data/investigations/cohort-assembly-abba-2026-10-01",
    "data/investigations/scalar-buffer-candidate-2026-10-01",
    "data/investigations/sparse-refactor-research-2026-10-01",
    "data/investigations/solver-hotspots-2026-10-01",
    "data/investigations/presentation-cadence-2026-10-01",
)
SAFE_CODE = {".swift", ".swiftfrag", ".py", ".sh", ".h", ".c", ".m", ".mm", ".cpp", ".metal", ".js", ".ts", ".html", ".css", ".md", ".diff", ".patch"}
NON_SOURCE_DATA = {".png", ".jpeg", ".jpg", ".webp", ".gif", ".mp4", ".mov", ".gz", ".zip", ".xz", ".tar", ".npz", ".docx", ".bytes", ".bin"}
BUILD_SUFFIXES = {".pyc", ".pyo", ".o", ".a", ".dylib", ".so", ".pcm", ".swiftmodule", ".swiftdoc", ".swiftsourceinfo", ".metallib", ".air"}
SECRET_SUFFIXES = {".pem", ".key", ".p12", ".pfx", ".jks", ".keystore", ".mobileprovision"}
SECRET_PATTERNS = (
    ("private_key", re.compile(rb"-----BEGIN (?:RSA |EC |OPENSSH |DSA |ENCRYPTED )?PRIVATE KEY-----")),
    ("github_token", re.compile(rb"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})\b")),
    ("openai_token", re.compile(rb"\bsk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{32,}\b")),
    ("aws_access_key", re.compile(rb"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b")),
    ("slack_token", re.compile(rb"\bxox[baprs]-[0-9A-Za-z-]{24,}\b")),
    ("google_api_key", re.compile(rb"\bAIza[0-9A-Za-z_-]{35}\b")),
    ("authenticated_url", re.compile(rb"https?://[^\s/@:]{1,80}:[^\s/@]{4,80}@")),
)
MAGIC_BUILD = (b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf", b"\xce\xfa\xed\xfe", b"\xfe\xed\xfa\xce", b"\xca\xfe\xba\xbe", b"\x7fELF", b"!<arch>\n")
CONSOLIDATION_PREFIX = ("data", "investigations", "storage-consolidation-20261014")
LOCAL_METADATA_SUFFIXES = {".json", ".csv", ".tsv", ".ndjson", ".log", ".txt"}
MAX_LOCAL_METADATA_BYTES = 1024 * 1024


def excluded(path, size=None):
    p = PurePosixPath(path)
    if p.is_absolute() or ".." in p.parts:
        return "unsafe_path"
    if p.parts and p.parts[0] == "__deprecated":
        return "deprecated_history"
    if p.parts[:2] in {("data", "archives"), ("data", "worktrees"), ("data", "build-cache"), ("data", "build-evidence"), ("data", "exports")}:
        return "archived_or_local_payload"
    if p.parts[:3] == ("data", "source-handoff-2026-10-01", "verification-source-bundle-02e4f20") or p.parts[:4] == ("data", "investigations", "source-handoff-2026-10-01", "verification-source-bundle-02e4f20"):
        return "local_recipient_repository"
    if p.parts[:3] == CONSOLIDATION_PREFIX and p.name != "README.md":
        if (len(p.parts) > 3 and p.parts[3] == "cloud") or p.suffix not in SAFE_CODE:
            return "local_storage_report_payload"
    if p.parts and p.parts[0] == "data" and p.suffix.lower() in LOCAL_METADATA_SUFFIXES and size is not None and size > MAX_LOCAL_METADATA_BYTES:
        return "large_local_metadata"
    for part in p.parts:
        if part in {".git", "build", "build-cache", "DerivedData", "module-cache", "core-module-cache", "world-module-cache", "__pycache__", "exports", "local-runtime", "local-builds"} or part.startswith(".build") or part.endswith((".git", ".app", ".dSYM")):
            return "build_or_local_cache"
    name = p.name.lower()
    if name == ".env" or name.startswith(".env.") or name in {"id_rsa", "id_ed25519", "credentials", "credentials.json", "secrets.json", "secrets.toml", "auth.json"} or p.suffix.lower() in SECRET_SUFFIXES:
        return "credential_file"
    if p.suffix in BUILD_SUFFIXES:
        return "compiler_product"
    if p.parts and p.parts[0] == "data" and p.suffix in NON_SOURCE_DATA:
        return "non_source_recording_or_user_state"
    return None


def content_exclusion(data):
    if data.startswith(MAGIC_BUILD):
        return "compiled_binary"
    if b"\x00" not in data[:8192]:
        for label, pattern in SECRET_PATTERNS:
            if pattern.search(data):
                return "credential_content:" + label
    return None


def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args]).decode().strip()


def add_bytes(archive, name, content, mode=0o644):
    item = tarfile.TarInfo(name)
    item.size = len(content)
    item.mode = mode
    item.mtime = 0
    item.uid = item.gid = 0
    item.uname = item.gname = ""
    archive.addfile(item, io.BytesIO(content))


def export_snapshot(archive, commit, folder, manifest):
    source_commit = commit
    commit = resolve_commit(ROOT, source_commit)
    proc = subprocess.Popen(["git", "-C", str(ROOT), "archive", "--format=tar", commit], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    records, omissions = [], []
    try:
        with tarfile.open(fileobj=proc.stdout, mode="r|") as source:
            for member in source:
                if member.isdir():
                    continue
                reason = excluded(member.name, member.size)
                if not member.isfile():
                    reason = reason or "non_regular_file"
                if reason:
                    omissions.append({"path": member.name, "bytes": member.size, "reason": reason})
                    continue
                data = source.extractfile(member).read()
                reason = content_exclusion(data)
                if reason:
                    omissions.append({"path": member.name, "bytes": len(data), "reason": reason})
                    if member.name.startswith(("Sources/", "Tests/", "Resources/", "packaging/")):
                        raise RuntimeError("Required source rejected; inspect locally: " + member.name + " (" + reason + ")")
                    continue
                add_bytes(archive, f"{ROOT_NAME}/{folder}/{member.name}", data, member.mode & 0o777)
                records.append({"path": member.name, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest(), "mode": oct(member.mode & 0o777)})
        error = proc.stderr.read().decode(errors="replace")
        if proc.wait() != 0:
            raise RuntimeError("git archive failed: " + error)
    finally:
        if proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=5)
    version = json.loads(json.dumps({"source_commit": source_commit, "resolved_source_commit": commit, "tree": git("rev-parse", commit + "^{tree}"), "content": "committed snapshot; excluded payloads listed in export-manifest.json"}))
    add_bytes(archive, f"{ROOT_NAME}/{folder}/SOURCE_COMMIT.json", json.dumps(version, indent=2).encode())
    manifest[folder] = {**version, "files": records, "excluded": omissions}
    print(f"snapshot {folder}: {len(records)} files, {sum(r['bytes'] for r in records)} bytes", flush=True)


def export_overlay(archive, manifest):
    paths = set()
    for prefix in OVERLAY_DIRS:
        for p in (ROOT / prefix).rglob("*"):
            if p.is_file():
                paths.add(p.relative_to(ROOT).as_posix())
    for p in (ROOT / "docs/handoff").glob("*2026-10-01*.md"):
        paths.add(p.relative_to(ROOT).as_posix())
    paths.update({"CLAUDE.md", "PROJECT_STATUS.md", "PROJECT_MAP.md", "docs/development-guide.md", "scripts/dev/export_source_handoff.py"})
    records, omissions = [], []
    for name in sorted(paths):
        reason = excluded(name, (ROOT / name).lstat().st_size)
        p = ROOT / name
        if p.is_symlink():
            reason = "non_regular_file"
        if reason:
            omissions.append({"path": name, "reason": reason})
            continue
        data = p.read_bytes()
        reason = content_exclusion(data)
        if reason:
            omissions.append({"path": name, "bytes": len(data), "reason": reason})
            continue
        add_bytes(archive, f"{ROOT_NAME}/current-research-overlay/{name}", data, 0o755 if os.access(p, os.X_OK) else 0o644)
        records.append({"path": name, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
    manifest["current-research-overlay"] = {"origin": "working-tree research snapshot; NOT part of either source commit", "files": records, "excluded": omissions}
    print(f"research overlay: {len(records)} files, {sum(r['bytes'] for r in records)} bytes", flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=ROOT / "data/exports" / (ROOT_NAME + ".tar.xz"))
    args = parser.parse_args()
    output = args.output.resolve()
    if output.exists():
        raise SystemExit("Refusing to overwrite " + str(output))
    output.parent.mkdir(parents=True, exist_ok=True)
    manifest = {"schema": "balloonspace-source-handoff-v1", "created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "v1_commit": V1, "v2_commit": V2, "compression": "xz -9e --threads=4 --block-size=64MiB --memlimit-compress=3GiB", "credential_detection": "credential filenames, private-key/token signatures and authenticated URLs; matching files excluded without recording values", "raw_data_note": "Compiler products, caches, cold build evidence, Git/bare-recipient repositories, local storage receipts, user-state bytes, data screenshots/videos and embedded archives are excluded. Data-only text metadata larger than 1 MiB is omitted; retained small numerical records preserve their original bytes. Source scripts, current documentation, Tests fixtures and Resources inputs retain their normal export rules. All required core source files are exported from Git objects."}
    readme = f"""# BalloonSpace源码接手包

1.x：已发布1.2.2build16，commit `{V1}`，目录`v1-1.2.2-build16-d9075a6/`。正式构建记录为`data/tests/release-1.2.2-build-2026-09-20.md`。

2.x：当前2.1.0build5源码，commit `{V2}`，目录`v2-2.1.0-build5-372efc0/`。它尚未正式发布，原生持续发布/呈现诊断约30次/秒，性能仍是发布阻塞。两份核心源码、资源、测试和脚本均从对应Git对象导出，未混入工作区候选。

`current-research-overlay/`是单独捕获的当前研究资料，不属于上述commit。先读其中`data/investigations/sparse-refactor-research-2026-10-01/external-performance-review.md`、最新build5的`data/investigations/scalar-buffer-candidate-2026-10-01/native-profile-372efc0/analysis.json`及`docs/handoff/external-platform-work-package-2026-10-01.md`。Markdown中的本机绝对路径应按相应源码或overlay目录映射读取，不代表压缩包内的路径。不要把overlay覆盖到已提交源码上。

远程性能任务可探索每body整岛临时数组/有序merge、装配行收集的中间Array成本。SparseRefactor独占numeric session由本地主线验证，外部不要重复实施或改这些冻结候选。修订候选v2已通过21项初步数值检查，剩余检查、性能测量和新故障注入尚未执行，未接入生产。

本项目要求macOS14+与Swift。AppKit/Metal及Accelerate路径须在macOS验证；Linux可先做源码和算法审查，不能把另一平台的耗时当作Mac原生性能证明。仅在确有需要时构建，通常先以4路完成Release测试构建，再以9路测试复用产物；屏幕测试串行，性能测量独占。不要申请新系统权限。离线分析不应启动App，确需启动时须先通知并在结束后退出。

这是源码快照，没有`.git`历史。若需要Git记录，可在自己的独立目录初始化并记录SOURCE_COMMIT.json中的上游标识。部分研究runner硬编码了本机路径及Git HEAD，不能在此无Git快照里原样使用；先审阅其输入/环境/测试代码，独立适配runner，保留上游输入SHA。不得绕过物理正确性门。完成后交回patch、改前改后完整SHA、实际命令及原始结果；不修改h、子步预算、Newton/接触/能量数学以冒充性能提升。

解包：`tar -xJf BalloonSpace-source-handoff-2026-10-01.tar.xz`。完整文件校验与排除清单见`export-manifest.json`。构建产物、密钥/凭据文件及匹配凭据签名的文件均排除；数值代码中的「key」「token」等普通命名不属于凭据。该排除策略与原始文件SHA可审计，不修改仓库内原件。
"""
    with output.open("wb") as dest:
        compressor = subprocess.Popen(["xz", "-9e", "--threads=4", "--block-size=64MiB", "--memlimit-compress=3GiB", "-c"], stdin=subprocess.PIPE, stdout=dest)
        try:
            with tarfile.open(fileobj=compressor.stdin, mode="w|", format=tarfile.PAX_FORMAT) as archive:
                add_bytes(archive, ROOT_NAME + "/START_HERE.md", readme.encode())
                export_snapshot(archive, V1, "v1-1.2.2-build16-d9075a6", manifest)
                export_snapshot(archive, V2, "v2-2.1.0-build5-372efc0", manifest)
                export_overlay(archive, manifest)
                add_bytes(archive, ROOT_NAME + "/export-manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2).encode())
            compressor.stdin.close()
            if compressor.wait() != 0:
                raise RuntimeError("xz failed")
        except BaseException:
            compressor.terminate()
            compressor.wait(timeout=10)
            archive_bad = ROOT / "__deprecated/source-export-incomplete-2026-10-01"
            archive_bad.mkdir(parents=True, exist_ok=True)
            output.rename(archive_bad / (output.name + "." + str(os.getpid())))
            raise
    sidecar = output.with_name(output.name + ".manifest.json")
    sidecar.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    digest = hashlib.sha256(output.read_bytes()).hexdigest()
    output.with_name(output.name + ".sha256").write_text(digest + "  " + output.name + "\n")
    print(json.dumps({"archive": str(output), "bytes": output.stat().st_size, "sha256": digest, "manifest": str(sidecar)}, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
