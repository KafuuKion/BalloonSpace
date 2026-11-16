#!/usr/bin/env python3
"""Conserve remaining reviewed test inputs and retire their old task directories."""
import importlib.util
import json
import lzma
import os
from pathlib import Path

from apply_structure import HERE, ROOT, AUDIT, move, preserve_runtime, sha


def main():
    review = json.loads((HERE / "retirement-review/retirement-review.json").read_text())["test_data_review"]
    manifest = review["hashed_file_manifest"]
    source_roots = [r["path"] for r in review["root_summaries"]]
    library = AUDIT / "preservation/read_preserved_source.py"
    spec = importlib.util.spec_from_file_location("source_reader", library)
    reader = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(reader)
    records = []
    for row in manifest:
        path = ROOT / row["path"]
        info = path.stat()
        identity = (info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns)
        expected = (row["device"], row["inode"], row["size"], row["mtime_ns"])
        if identity != expected:
            raise RuntimeError("Reviewed input changed: " + row["path"])
        records.append({**row, "sha256": row.get("sha256") or sha(path)})
    wanted = {r["sha256"] for r in records}
    existing = {}
    for index in [*reader.run_manifests(), *reader.normal_indexes()]:
        for row in reader.jsonl_rows(index):
            identity = row.get("sha256")
            if identity not in wanted or identity in existing:
                continue
            pool = row.get("pool_path") or row.get("pool")
            if not pool:
                continue
            if not Path(reader.clean_pool_ref(pool)).is_absolute():
                pool = str(AUDIT / pool) if pool.startswith("preservation/") else str(index.parent / pool)
            if reader.pool_archive_candidates(pool, identity) or Path(reader.clean_pool_ref(pool)).is_file():
                existing[identity] = {"pool_path": pool, "index": str(index.relative_to(ROOT))}
    active = json.loads((AUDIT / "preservation/active-release-inputs.json").read_text())
    for row in active["files"]:
        if row["sha256"] in wanted:
            existing.setdefault(row["sha256"], {"pool_path": str(ROOT / row["path"]) + " (active release manifest)",
                                               "index": str((AUDIT / "preservation/active-release-inputs.json").relative_to(ROOT))})
    normal = AUDIT / "preservation/test-inputs-20261116"
    new_rows = [{"source": row["path"], "source_sha256": row["sha256"]} for row in records if row["sha256"] not in existing]
    saved = preserve_runtime(new_rows, normal=normal,
                             purpose="Retained reports, configuration, input recipes, source and supplementary forensic metadata from stopped historical test tasks.")
    recovery_rows = []
    for row in records:
        recovery = existing.get(row["sha256"])
        if recovery is None:
            recovery = {"pool_path": str(normal / "pool/sha256" / row["sha256"][:2] / (row["sha256"] + ".blob")),
                        "index": str((normal / "members.jsonl").relative_to(ROOT))}
        recovery_rows.append({"source_path": str(ROOT / row["path"]), "sha256": row["sha256"], "size": row["size"],
                              "pool_path": recovery["pool_path"], "recovery_index": recovery["index"],
                              "original_metadata": {k: row[k] for k in ("mtime_ns", "device", "inode")},
                              "purpose": "Historical test input/report or optional metadata; task conclusions are discoverable without restoring the raw carrier."})
    (normal / "members.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in recovery_rows))
    (normal / ".gitignore").write_text("*.xz\n")
    (normal / "README.md").write_text("""# 已停止测试资料的正常保留入口

2026-11-16。45个旧tmp/untracked任务目录退出原位置。有正常来源的成员复用原池，其余有用报告、源、配置、输入配方及辅助元数据按内容去重冷存；成员原路径与SHA位于members.jsonl。原运行环境不重建。

历史目标、方法、条件和结论见[正式历史索引](../../../../indexes/experiment-history.md)及[逐任务说明](../../followup-review/implementation-20261116/retirement-review/README.md)。日常查询可直接读取这些结论；原始取证清单只在需要追溯时恢复。原路径通过上级read_preserved_source.py的--source与--sha256读取，文件来自正常载体。

verification.json记录新载体的独立完整恢复及成员核对。当前用户应用状态、生产输入及tracked测试夹具保持原有归属。
""")
    with lzma.open(HERE.parent / "raw/symlink-review.json.xz", "rt") as stream:
        links = json.load(stream)
    for link in links:
        source = ROOT / link["path"]
        if not source.is_symlink() or not source.exists():
            continue
        target = os.path.abspath(source.parent / os.readlink(source))
        if any(target == str(ROOT / old) or target.startswith(str(ROOT / old) + "/") for old in source_roots) and not any(link["path"].startswith(old + "/") for old in source_roots):
            raise RuntimeError("Live alias needs relocation before retirement: " + link["path"])
    link_definitions = []
    for source in source_roots:
        path = ROOT / source
        current = {p.relative_to(ROOT).as_posix() for p in path.rglob("*") if p.is_file() and not p.is_symlink()}
        expected = {r["path"] for r in records if r["path"].startswith(source + "/")}
        if current != expected:
            raise RuntimeError("Task member set changed: " + source)
        for item in path.rglob("*"):
            if item.is_symlink():
                info = item.lstat()
                link_definitions.append({"source_path": str(item), "target": os.readlink(item),
                                         "mode": info.st_mode, "mtime_ns": info.st_mtime_ns})
        selected = [r for r in records if r["path"].startswith(source + "/")]
        move(source, "__deprecated/project-structure-20261116/test-data/" + source, "settled-test-task",
             {"index": str((normal / "members.jsonl").relative_to(ROOT)), "reader": str(library.relative_to(ROOT))},
             {"files": len(selected), "logical_bytes": sum(r["size"] for r in selected),
              "allocated_bytes": sum(r["allocated_bytes"] for r in selected)})
    result = {"task_roots": len(source_roots), "source_files": len(records), "reused_normal_files": sum(r["sha256"] in existing for r in records),
              "new_carrier": saved, "normal_index": str((normal / "members.jsonl").relative_to(ROOT))}
    if link_definitions:
        (normal / "symlinks.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in link_definitions))
        result["preserved_link_definitions"] = len(link_definitions)
    (HERE / "test-data-disposition.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    ledger_path = ROOT / "data/indexes/data-lifecycle.json"
    ledger = json.loads(ledger_path.read_text())
    for section in ("roots", "packages"):
        for entry in ledger[section]:
            old = []
            recovery = entry.get("recovery", "")
            if any(recovery == source or recovery.startswith(source + "/") for source in source_roots):
                old.append(recovery)
                entry["recovery"] = str((normal / "README.md").relative_to(ROOT))
            refs = []
            for reference in entry.get("references", []):
                if any(reference == source or reference.startswith(source + "/") for source in source_roots):
                    old.append(reference)
                    reference = str((normal / "README.md").relative_to(ROOT))
                if reference not in refs:
                    refs.append(reference)
            entry["references"] = refs
            if old:
                entry["historical_references_20261116"] = old
                entry["latest_disposition"] = {"date": "2026-11-16", "scope": "Stopped task input/report conserved; former scratch reference resolved through normal source reader.",
                                               "entry": str((normal / "README.md").relative_to(ROOT))}
    ledger_path.write_text(json.dumps(ledger, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
