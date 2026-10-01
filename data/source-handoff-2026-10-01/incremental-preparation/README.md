# 增量Git提交对象审计

审计基线为`859bb58f965f0530d722a805c1bdc365942a095f`，当前tip为`ade5bbb4c3d5766bec47c97764861a0ae7328228`。基线是tip祖先，区间共6个提交。脚本逐提交检查各变更路径在该提交中的blob，因此中间提交加入、后来撤回的内容仍会检查；未只比较当前工作树或区间端点。

本次扫描389次变更blob出现记录，涉及332个唯一blob对象。未发现凭据文件名、凭据签名匹配、`settings.original`/`world.original`私有运行状态路径、编译二进制或构建/App/cache路径。扫描结果只保存路径、类别与脱敏标记，不写出命中的内容。当前审计JSON为`blob-audit-859bb58-ade5bbb.json`。

凭据文件名与内容签名直接复用`scripts/dev/export_source_handoff.py`的`excluded`和`content_exclusion`规则；扫描脚本额外识别`settings.original`与`world.original`路径，以及构建/App/cache和编译产物。增量bundle保留真实提交和合法历史证据，因此没有依据源码导出范围排除`__deprecated`、普通图片/文档或编译日志；这些路径不会仅因导出脚本不收录而判定为风险。脚本不删除、改写或过滤Git对象。

Root完成parser/preview最终提交后，用下列命令把`--tip`替换为最终提交，再生成最终JSON：

`python3 data/source-handoff-2026-10-01/incremental-preparation/audit_incremental_blobs.py --base 859bb58f965f0530d722a805c1bdc365942a095f --tip <final-tip> --output data/source-handoff-2026-10-01/incremental-preparation/blob-audit-final.json`
