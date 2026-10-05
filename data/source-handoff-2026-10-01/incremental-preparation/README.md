2026-10-01交付结果：基线859bb58f965f0530d722a805c1bdc365942a095f，终点02e4f209f3375ad50918e42b2364acb6ec4ec112，共7个提交。压缩包exports/BalloonSpace-incremental-859bb58-02e4f20.tar.xz为687228字节，SHA256=90c058ebffb0a6bcdd6f688c10201b435e890761965d64652ed68c0db50a24f7。479次逐提交blob记录、404个唯一blob及425个导入pack blob均扫描0匹配。全部540个必需增量对象实际存在于导入pack，终点commit/tree一致，归档恰为bundle、README、manifest三个常规文件且逐成员SHA一致。Git以新路径复用11个基线对象，thin pack修复借用38个基线对象，最初过严的计数假设已纠正并留档，不重建成功bundle。构建/校验脚本build_incremental_bundle.py和原始记录在delivery-02e4f20/；压缩包及交付指南只包含固定终点以前的提交，不包含交付后的工作树说明更新。

## 与后续固定交付的区别

本节上方记录的是早期859bb58至02e4f20的7提交包和当时的blob审计；它不是最终交付包。后续最终增量包为02e4f20至74262c5的18提交包，固定包路径、大小、SHA和读回结论见`PROJECT_STATUS.md`与`docs/handoff/root-startup-2026-10-01-current.md`文首。另一个23,276成员的完整source-handoff包有独立外置复制与冷恢复回执：`~/Documents/Dev/BalloonSpace-data/indexes/exports/source-handoff-2026-10-01-copy-verification.json`；该回执验证的是完整source-handoff包及其manifest/sidecar副本，不代表重新验证上述增量包。本次复用了既有回执，没有重复解包或冷恢复。

# 增量Git提交对象审计

审计基线为`859bb58f965f0530d722a805c1bdc365942a095f`，当前tip为`ade5bbb4c3d5766bec47c97764861a0ae7328228`。基线是tip祖先，区间共6个提交。脚本逐提交检查各变更路径在该提交中的blob，因此中间提交加入、后来撤回的内容仍会检查；未只比较当前工作树或区间端点。

本次扫描389次变更blob出现记录，涉及332个唯一blob对象。未发现凭据文件名、凭据签名匹配、`settings.original`/`world.original`私有运行状态路径、编译二进制或构建/App/cache路径。扫描结果只保存路径、类别与脱敏标记，不写出命中的内容。当前审计JSON为`blob-audit-859bb58-ade5bbb.json`。

凭据文件名与内容签名直接复用`scripts/dev/export_source_handoff.py`的`excluded`和`content_exclusion`规则；扫描脚本额外识别`settings.original`与`world.original`路径，以及构建/App/cache和编译产物。增量bundle保留真实提交和合法历史证据，因此没有依据源码导出范围排除`__deprecated`、普通图片/文档或编译日志；这些路径不会仅因导出脚本不收录而判定为风险。脚本不删除、改写或过滤Git对象。

Root完成parser/preview最终提交后，用下列命令把`--tip`替换为最终提交，再生成最终JSON：

`python3 data/source-handoff-2026-10-01/incremental-preparation/audit_incremental_blobs.py --base 859bb58f965f0530d722a805c1bdc365942a095f --tip <final-tip> --output data/source-handoff-2026-10-01/incremental-preparation/blob-audit-final.json`
