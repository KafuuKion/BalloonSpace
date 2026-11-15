# 项目暂停期保全与清理裁决（2026-11-15）

## 范围与当前裁决

本文件是方案审计，不是执行授权。本轮未移动、压缩、删除、合并文件或改Git。用户2026-11-15的新审批门优先于历史清理许可；任何执行仍待该门下的明确批准。

主要原则来自[用户空间清理原文](../../../docs/requirements/user-guidance-20261030/SPACE-CLEANUP-USER-TEXT.md#L11-L24)：按实际价值保最小工作集；已无价值的历史只提炼结论与概述；旧reservation、曾经失败或完整归档都不是单独保留理由；低价值且不可恢复的删除需按精确批次批准。暂停是重新确认旧依赖的依据，旧`ACTIVE`台账不构成永久阻断。项目约10GB是弹性目标。

## 必须保留的最小工作集

| 材料 | 保留范围 | 依据 |
|---|---|---|
| 当前主树源码及用户dirty工作 | 保护当前`Sources/`、`Tests/`、`Resources/`和用户未提交内容原位；先以当前源、明确用途及关键dirty差异为准，不能把`DIRTY-TRACKED.patch`当完整备份，因为它不含未跟踪文件内容。若提炼后要清理旧工作树，只保留尚未合入且仍有正面价值的具体源码片段、结论和来源映射。 | `cleanup/README.md`第16-18行记录主树60项修改、70项删除、26,743项未跟踪，补丁不覆盖未跟踪文件；`SPACE-CLEANUP-USER-TEXT.md`第22-24行要求保护当前有效源码和用户改动。 |
| 用户批准艺术与资产来源 | 保留正在使用的批准轮廓、原始艺术源、批准记录/来源身份和当前实际依赖的气嘴资产；不保留未采用变体的完整实验环境。 | `PROJECT_LAYOUT.md`第8行把`Resources/`和`balloon-assets/`定义为运行资产及艺术来源；外审入口`docs/reviews/external-audit-20261114/README.md`第24-26、60行区分版本、资产身份与逐项用户批准。 |
| 当前结论和用户裁决 | 保留`PROJECT_STATUS.md`、当前需求与约束、清理原则全文、批准/否决原文索引，以及每个主题足以说明结论、来源和下一步的短摘要。负结果只留足够支持决策的结论、关键输入身份和必要反证，不要求保留整套废弃环境。 | `SPACE-CLEANUP-USER-TEXT.md`第11-15、22-24行；`data/README.md`各主题入口是当前发现路径。 |
| 必要恢复输入 | 只留当前源码/批准艺术/正在使用候选所需的精确输入、恢复脚本或来源hash。保留`build/BalloonSpace-1.2.2.app`作为历史比较基准；保留当前确实需要的可运行候选（含f175e8d15所指1.5.17候选，确认归属后）。其余App按正式用途和当前依赖选最小集合，不因版本号不同就永久保留。 | `cleanup/APP-CURRENT-CLASSIFICATION.json`包含55个App；其中1.2.2标记为基线保护，1.5.16仍是待用途核实的比较包；`PROJECT_LAYOUT.md`第13行规定只保直接运行App。 |

## 可提炼结论后列入删除方案的材料

| 候选批次 | 证据与处置建议 | 目前边界 |
|---|---|---|
| 旧实验工作树及其专属产物 | 六棵已盘点工作树为`data/worktrees/h1-newwin-20261030`、`h1-rollback-20261030`、`h1-zerostep-20261030`、`liquid-product-loop-20261028`、`liquid-slow-step-20261029`、`svg-next-native-20261028`。记录显示约1.74GiB；其中后两棵大树分别15,131和11,431项tracked变化。暂停期间优先把已证伪/替代路线的结果提炼为短结论，并保留唯一仍有价值的源差异；工作树本体及中间产物随后可列入精确批次。 | `cleanup/WORKTREE-CURRENT-CLASSIFICATION.json`记录HEAD与dirty数；这些历史分类仍称依赖/恢复未核完整。不要整棵重建或保留为默认条件。任何Git worktree解除注册用支持的worktree lifecycle操作；不可恢复删除仍等本轮批准。 |
| 停止的SwiftPM任务缓存 | `data/build-cache/swiftpm/tasks/`旧task变体优先按当前暂停状态重新认领/释放，不接受旧`active`标签作为事实；已完成且无当前consumer的缓存可列为释放候选。`cleanup/REMAINING-CACHE-EXACT.json`中列36目录、合计6,205,288,448分配B；较大项含`wet-to-gas-native-20261104`565,297,152B、`cloud-composed-native-20261113`496,242,688B、4个h1 cache合计约1.49GB及R22 370,425,856B。 | R22记录曾为R31当前release对象/模块，f175最新候选另有自己的构建身份。先在方案中标注“暂停后不再需要”或确切依赖，再按批次批准；不因可重编译就称字节可恢复。 |
| 旧App、build中间产物和旧验证输出 | `build/`原分配3,253,858,304B；55个App总约2.96GiB。保留1.2.2和当前明确用途的正式/候选App，提炼旧版本关键差异与结论后，将旧候选App和非正式中间构建按组列清理批次。 | `APP-CURRENT-CLASSIFICATION.json`显示不同App可执行文件SHA均不同，故不是简单重复件；需以新暂停后的用途裁决替代“SHA不同所以长期留下”。需要不可恢复删除时给精确路径、字节、影响和单批审批。 |
| 低价值历史原始实验与归档 | 对`data/investigations/native-2d-continuation-20261105`（2,636,650,664B）及`cloud-composed-native-20261113`（2,133,449,149B）等大目录，优先保留现行结论、关键反证/源pin、当前必要输入，提炼后把过时raw、重复中间产物列入批次；逐目录按价值，不要求整包归档或重建所有历史。 | `cleanup/DIRECTORY-DISPOSITION.csv`把它们列为VALUE_AND_RECOVERY_REVIEW；是待价值归并的入口，不是永久保留或整目录删除结论。Git普通代码历史优先避免；低价值大blob可作为独立Git审阅批次。 |

## 已有精确恢复来源和已处理重复件

1. 十份下载回读副本已按执行回执移除，逻辑22,646,262B、分配22,667,264B。逐项`remove`、`restore_from`、SHA-256见`cleanup/EXECUTION-RECEIPT.json#/deleted_recoverable`；源包留存，执行前独立复制恢复并校验。它们是已完成项，不重复列为待删候选。
2. 九个停止缓存目录已同卷可逆移入Trash，646文件、509,016,769逻辑B；分批路径和源对应见`cleanup/TRASH-BATCH-PLAN.json`、`TRASH-BATCH3-PLAN.json`，回执见对应`*-RECEIPT.json`。这一步实际物理回收0B。若目标包括物理释放，可把这些精确Trash批次列作待批准永久删除；本轮不清空Trash。
3. 后续`ARCHIVE-DUPLICATE-CANDIDATES.json`和`READBACK-DUPLICATE-CANDIDATES.json`仍只是候选。十月已有`.tar.xz`或同尺寸不自动证明内容相同；执行方案前仅对候选副本核对现有来源hash/身份，已经由执行回执处理的readback不重复计数。

## 现有.xz与Git裁决

不重压已存在且已核验的`.xz`。沿用`data/archives/README.md`中仍有价值载体的既有恢复入口；例如`data/investigations/external-audit-20261114/cleanup/FULL-FILE-INVENTORY.ndjson.xz`已有`INVENTORY-CARRIER.json`精确核验。对无价值原始材料，不为其新造xz或备份；对有价值内容，先挑选需保留的源/输入/结论，再判断是否复用现有carrier。用户原则允许价值提炼、选择性重组，不要求为所有历史数据验证可重建（`SPACE-CLEANUP-USER-TEXT.md`第11-12、17-19行）。

本轮不改Git。f175e8d15是`external_audit_solutions`分支的单点修复提交，修改`SoftBalloon.swift`三行并更新状态、约束、包装版本和`data/investigations/external-audit-20261114/`续接记录。建议作为一个可审阅的源提交合入主树，落点为`Sources/BalloonCore/SoftBalloon.swift`的backoff成功提交路径及同主题续接入口；避免将整棵实验worktree的中间产物带入。主树现有大量dirty修改，`SoftBalloon.swift`与`PROJECT_STATUS.md`也已dirty，合入时须保留现状并精确处理这些重叠文件，不直接cherry-pick覆盖工作区。可核身份：主树HEAD `ee2a58cc5`，f175e8d15目前仅由`external_audit_solutions`分支包含。

## 审批与下一步

本次清理只形成方案。可恢复重复件已由旧回执处置；需要从Trash永久清除、删除唯一/不可恢复raw、删历史App或worktree、整理Git大对象的候选，先按组列精确路径/大小/原因/影响与不可恢复性，提交本轮新审批门。审批只覆盖列明对象。全树占用复核和实际可回收量由主agent继续负责；本报告未重扫全树、未重新哈希载体或做恢复测试。
