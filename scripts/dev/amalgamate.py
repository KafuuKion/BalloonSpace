#!/usr/bin/env python3
"""把BalloonCore的多个Swift源文件合并成一个可单文件编译的Swift程序。

用途：沙盒内没有Swift工具链时，把合并结果提交到在线编译器（Compiler Explorer的Swift编译器）编译并运行，
拿到参考试验的JSON输出，与Python结果对照。也可本机 `swiftc -O amalgam.swift` 直接编。

用法：
    python3 scripts/dev/amalgamate.py [--harness scripts/dev/harness_main.swift] [--exclude 名字,...] [-o 输出路径]

规则：
- 每个源文件只去掉顶层`import`行，其余原样保留；合并文件开头统一放一次`import Foundation`。
- `--exclude`默认排除仍在迁移中的旧版`PhysicsWorld.swift`（其类型名与新内核可能重名）。
- `public`/`internal` 修饰在单文件中不影响编译。
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCES = ROOT / "Sources" / "BalloonCore"
IMPORT_RE = re.compile(r"^\s*import\s+\w+\s*$")


def strip_imports(text: str) -> tuple[str, set[str]]:
    kept: list[str] = []
    mods: set[str] = set()
    for line in text.splitlines():
        if IMPORT_RE.match(line):
            mods.add(line.split()[1])
            continue
        kept.append(line)
    return "\n".join(kept).rstrip() + "\n", mods


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--harness", default=str(ROOT / "scripts" / "dev" / "harness_main.swift"))
    ap.add_argument("--exclude", default="")
    ap.add_argument("-o", "--output", default=str(ROOT / "data" / "tests" / "amalgam.swift"))
    ap.add_argument("--order", default="", help="逗号分隔的文件名顺序（可选，其余按字母序追加）")
    args = ap.parse_args()

    exclude = {s.strip() for s in args.exclude.split(",") if s.strip()}
    files = sorted(p for p in SOURCES.glob("*.swift") if p.name not in exclude)
    if args.order:
        first = [SOURCES / n.strip() for n in args.order.split(",") if n.strip()]
        rest = [p for p in files if p not in first]
        files = [p for p in first if p.exists()] + rest

    modules: set[str] = set()
    parts: list[str] = []
    for p in files:
        body, mods = strip_imports(p.read_text(encoding="utf-8"))
        modules |= mods
        parts.append(f"// ===== {p.relative_to(ROOT)} =====\n{body}")
    harness = pathlib.Path(args.harness)
    if harness.exists():
        body, mods = strip_imports(harness.read_text(encoding="utf-8"))
        modules |= mods
        parts.append(f"// ===== {harness.relative_to(ROOT) if harness.is_relative_to(ROOT) else harness} =====\n{body}")

    # 在线编译器只保证Foundation可用；其他模块（如Metal/AppKit）不应出现在BalloonCore中。
    header = "".join(f"import {m}\n" for m in sorted(modules)) + "\n"
    out = pathlib.Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(header + "\n".join(parts), encoding="utf-8")
    total = sum(len(x) for x in parts)
    print(f"wrote {out} ({total} chars, {len(files)} sources + harness={harness.exists()}); modules={sorted(modules)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
