#!/usr/bin/env python3
"""Query the project history index; source text and code identities remain explicit."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import sys

from history_identity import locate_path, resolve_identity, legacy_identity

ROOT = Path(__file__).resolve().parents[2]
INDEX = ROOT / "data/indexes/experiment-history.jsonl"
READER = ROOT / "data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py"
FIELDS = ("goal", "method", "conditions", "conclusion", "adoption", "code", "evidence", "unknown")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--query", action="append", default=[], help="Repeat to require all text fragments")
    parser.add_argument("--field", action="append", choices=FIELDS)
    parser.add_argument("--category", choices=("physics", "product"))
    parser.add_argument("--case", help="Exact stable navigation ID")
    parser.add_argument("--limit", type=int, default=12)
    parser.add_argument("--json", action="store_true")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--identity", help="Resolve an old main-Git identity or ref")
    action.add_argument("--path", help="Locate a current/historical document or migrated path")
    action.add_argument("--source", help="Read a preserved source body by original path")
    parser.add_argument("--sha256", help="Source version selector, used with --source")
    parser.add_argument("--store", choices=("main", "legacy"), default="main")
    parser.add_argument("--legacy-store", choices=("candidate", "readback"))
    args = parser.parse_args()
    try:
        if args.identity:
            result = (legacy_identity(ROOT, args.identity, args.legacy_store) if args.store == "legacy"
                      else resolve_identity(ROOT, args.identity))
        elif args.path:
            result = locate_path(ROOT, args.path)
        elif args.source:
            command = [sys.executable, "-B", str(READER), "--source", args.source]
            if args.sha256:
                command += ["--sha256", args.sha256]
            result = subprocess.run(command, stderr=subprocess.PIPE)
            sys.stderr.buffer.write(result.stderr)
            if result.returncode and any(text in result.stderr for text in
                                         (b"no preserved body", b"unavailable from a normal pool")):
                print("如需查询冷存的历史源码，请按data/indexes/cold-archive-20261219.md恢复第04组。", file=sys.stderr)
            return result.returncode
        else:
            rows = []
            with INDEX.open(encoding="utf-8") as stream:
                for line in stream:
                    row = json.loads(line)
                    if args.category and row["category"] != args.category:
                        continue
                    if args.case and row["id"] != args.case:
                        continue
                    fields = args.field or ("title", "topic", "aliases", *FIELDS)
                    text = " ".join(json.dumps(row.get(k, ""), ensure_ascii=False) for k in fields).casefold()
                    if all(q.casefold() in text for q in args.query):
                        rows.append(row)
            result = {"matched": len(rows), "shown": rows[:max(0, args.limit)],
                      "index": str(INDEX.relative_to(ROOT)),
                      "scope": "文字导航；方法版本、条件和来源类型见各条记录。"}
            if not args.json:
                print(f"匹配{len(rows)}条，显示{min(len(rows), max(0, args.limit))}条。")
                for row in result["shown"]:
                    print(f"\n{row['id']} | {row['title']}")
                    for key, label in (("goal", "目标"), ("method", "做法"), ("conditions", "条件"),
                                       ("conclusion", "观察和结论"), ("adoption", "采用状态"),
                                       ("code", "代码身份"), ("evidence", "来源"), ("unknown", "待定位")):
                        value = row.get(key)
                        if value:
                            print(label + "：" + (value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)))
                    print("核查范围：" + row.get("review_scope", "按所列材料使用"))
                return 0
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    except (OSError, ValueError, KeyError) as exc:
        parser.exit(2, "error: " + str(exc) + "\n")


if __name__ == "__main__":
    raise SystemExit(main())
