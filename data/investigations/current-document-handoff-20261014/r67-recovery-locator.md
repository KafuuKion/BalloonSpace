# r67 RECOVERY原件定位

核对日期：2026-11-16。r67是2026-10-14T05:55:51.817545Z的历史cloud恢复快照。原件历史路径为`data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-RECOVERY.json`，原文件3,128,848字节，SHA256为`7318c566c5b9c695e013405a9b5ff6413f86f8aac901eacd8d0ad25ae34da5ff`。身份依据为[当时文件版本记录](../storage-consolidation-20261014/docs/document-versions-before-final-closeout-20261014.json)及[成员清单](../storage-consolidation-20261014/root/preliminary-r2-member-manifest.json)。[对应HANDOFF](../storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-HANDOFF.md)是独立文件。

历史载体`data/archives/archive-reviewed-delivery-donut-ordinary-integration-20261014-05/archive-reviewed-delivery-donut-ordinary-integration-20261014-05.tar.xz`的[来源清单](../../archives/archive-reviewed-delivery-donut-ordinary-integration-20261014-05/source-manifest.json)记录成员`preliminary-r2-restoration/data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-RECOVERY.json`及同一SHA；当前载体路径未发现文件。该记录保留历史来源，不作为当前可读取载体。

11月15日已批准A-G批次中，E批次[退役计划](../project-cleanup-audit-20261115/execution/E-retirement-plan.json)按此原路径、3,128,848字节和inode 34488221将其列为「已提炼条件的历史原始数组」，[执行日志](../project-cleanup-audit-20261115/execution/E-moves.jsonl)第61301至61302行记录同一文件移入回收目录完成；[用户批准记录](../project-cleanup-audit-20261115/EXECUTION-APPROVAL.json)覆盖A-G及无需保留的历史大型原始数据。计划指定的内容后继为`preservation/runs/20261115T101325Z-8a8af3c4/condition-summaries.jsonl.xz`第17278条，另可参阅[历史源码与条件提炼](../project-cleanup-audit-20261115/preservation/README.md)。这些是摘要和后继材料，完整JSON原字节当前保全检索未返回。原文件的Git blob SHA1及是否属于711个Git大blob批次未在此次定向核对中确认。

正常保全reader按`BalloonSpace-CURRENT-RECOVERY.json`与上述完整SHA检索均返回0条。后续如发现正常来源，先用以下命令查询并按返回的source和SHA读取，核对完整SHA后才能作为原件：

```sh
python3 data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py --find 'BalloonSpace-CURRENT-RECOVERY.json' --limit 200
```

`PROJECT_STATUS.md`和`PROJECT_MAP.md`的[2026-11-16历史副本](../../../docs/handoff/entry-history-20261116/HISTORY.md)曾将r67 JSON/RECOVERY标注误链到保全reader说明页；原始字节保留，准确身份和可用性以本页为准。该reader说明仅介绍检索方法。
