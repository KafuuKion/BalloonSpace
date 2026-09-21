#!/usr/bin/env python3
"""把u6b的summary JSON拼成对照表（临时脚本，不提交）。"""
import json
import pathlib
import sys

D = pathlib.Path("data/investigations/rehaul-2026-09/single-ball/u6b-dynamics")


def load(shape, tag):
    p = D / shape / f"{tag}.json"
    if not p.exists():
        return {}
    return json.load(p.open()).get("scenarios", {})


def fmt(v):
    if v is None:
        return "—"
    if isinstance(v, str):
        return v
    a = abs(v)
    if a == 0:
        return "0"
    if a >= 1000 or a < 0.001:
        return "%.4g" % v
    return "%.4f" % v


def show(shape, scen, keys, tags=(("legacy", "legacy-S457"), ("unified", "unified-S457"))):
    cols = {}
    for name, tag in tags:
        cols[name] = load(shape, tag).get(scen, {})
    print(f"### {shape} {scen}")
    print("|读数|" + "|".join(cols) + "|")
    print("|---|" + "|".join("---:" for _ in cols) + "|")
    for k in keys:
        print(f"|{k}|" + "|".join(fmt(cols[n].get(k)) for n in cols) + "|")
    print()


if __name__ == "__main__":
    shape = sys.argv[1]
    scen = sys.argv[2]
    tag = sys.argv[3] if len(sys.argv) > 3 else "S457"
    a = load(shape, f"legacy-{tag}").get(scen, {})
    b = load(shape, f"unified-{tag}").get(scen, {})
    keys = sorted(set(a) | set(b))
    show(shape, scen, keys, tags=(("legacy", f"legacy-{tag}"), ("unified", f"unified-{tag}")))
