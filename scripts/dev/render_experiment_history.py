#!/usr/bin/env python3
"""Regenerate the human history index from its canonical JSONL records."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = ROOT / "data/indexes"


def main():
    rows = [json.loads(line) for line in (HERE / "experiment-history.jsonl").read_text().splitlines() if line]
    lines = ["# 历史尝试查询", "", "更新时间：2026-11-16。正式记录集为`experiment-history.jsonl`，本页由`scripts/dev/render_experiment_history.py`生成。",
             "", f"当前{len(rows)}条导航，覆盖物理/接触/窗口及产品/输入/渲染/性能/资产。计划、诊断、汇总和实际尝试按各条类型与来源使用。",
             "", "## 查询方法", "", "在项目根运行：", "", "```sh",
             "python3 -B scripts/dev/experiment_history.py --query Q82逐顶点参考",
             "python3 -B scripts/dev/experiment_history.py --query gate1 --query sweep0.3",
             "python3 -B scripts/dev/experiment_history.py --field goal --query 1.5.17 --query 移动窗",
             "python3 -B scripts/dev/experiment_history.py --identity c3df95ef7",
             "python3 -B scripts/dev/history_identity.py --path 'PROJECT_STATUS.md#2026-11-07-mac已安全收束并范围提交两包同步仍被审核阻断'",
             "```", "", "旧路径查询直接读取Git内的[迁移表](document-history-map.json)和历史索引。需要旧源码正文或完整迁移明细时，按[冷存索引](cold-archive-20261219.md)在独立目录恢复第04组。", "", "可用`--field`限制目标、方法、条件、结论、采用、代码或来源字段；`--case`精确选择ID，`--json`输出结构化结果。默认按文字导航。",
             "", "源码正文读取用`--source <原路径> --sha256 <版本hash>`；独立旧库身份用`--identity <旧commit> --store legacy`。GitAI保留独立手动恢复入口：`python3 -B scripts/dev/history_identity.py --store gitai`。",
             "", "[原文与输入读取](../investigations/project-cleanup-audit-20261115/preservation/README.md)、[身份映射审计](../investigations/project-cleanup-audit-20261115/followup-review/history-mapping-review.md)、[全部202个分支发现入口](../investigations/project-cleanup-audit-20261115/followup-review/branch-discovery.md)、[文档历史及原锚点](../../docs/handoff/entry-history-20261116/HISTORY.md)。",
             "", "旧源码身份、未提交patch和现存载体分别定位。索引中的未知项按原材料保留；零命中可继续沿提交/分支发现层检索。历史研发阈值和旧候选门按原版本解释。", "", "## 逐条导航"]
    for row in rows:
        lines += ["", "### " + row["id"], "", "类型：" + row.get("record_type", "导航")]
        for key, label in (("goal", "目标"), ("method", "做法"), ("conditions", "条件"),
                           ("conclusion", "观察与结论"), ("adoption", "采用状态"),
                           ("code", "代码身份"), ("evidence", "来源"), ("unknown", "待定位")):
            value = row.get(key)
            if value:
                text = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)
                lines.append("\n" + label + "：" + text)
        lines.append("\n核查范围：" + row.get("review_scope", "按所列材料解释"))
    (HERE / "experiment-history.md").write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
