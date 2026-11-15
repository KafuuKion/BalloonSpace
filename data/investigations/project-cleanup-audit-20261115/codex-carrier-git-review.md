# Codex Oct03共享Git工作树与保全核对（2026-11-15）

## 只读核对结果

`external-scan.json#/roots`中Documents/Codex下有19个`.git`标记根。逐个运行`rev-parse --show-toplevel/--git-common-dir/HEAD`及status核对后，确认这些不是19个互不相关的仓库：18个marker落在共享candidate common目录，另1个是`patch-readback`，由单独bare库托管。

共享common库`~/Documents/Codex/2026-10-03/task/recovered-native/candidate/.git`的只读`git worktree list`列26棵实体工作树且路径均存在。清单另有8棵未出现在19个marker子集里，均只读查得存在、干净。第二个common库`~/Documents/Codex/2026-10-03/task/recovered-native/bundle-readback.git`是bare库；它的list列bare入口和`patch-readback`checkout各1项。因此实际实体worktree为27棵，另有1个bare Git库；Git登记列表共28项（26+2，其中bare入口不计实体checkout）。主agent初步的14棵加本次新增27棵，项目统计应为41棵实体worktree，另有1个bare库。完整26棵工作树绝对路径及bare根见[codex-additional-worktree-roots.json](codex-additional-worktree-roots.json)。

当前状态摘要：共享candidate库26棵中25棵status干净；`pixel-stability/candidate`有1个tracked修改（`scripts/native-pixel-diagnostic/NativePixelFailureProbe.swift`，35,414B）和1个untracked探针（6,413B）。`patch-readback`有10个untracked源/报告/脚本文件，逐项路径与大小记录在随附JSON。其他17个扫描到的candidate工作树干净；另8棵未标记的登记树也干净。只查路径和状态，没有读整树、完整哈希、构建或测试。

| Common库 | live只读元数据 | 原保全记录 |
|---|---|---|
| `recovered-native/candidate/.git` | 26 worktree登记；37 refs；`count-objects`为613 loose+19,917 packed entries。`cat-file`唯一OID为20,406个。与主库raw OID set比较，有3,675个不在主库，94 commits、528 trees、3,053 blobs；合计logical 101,805,291B、objectsize:disk 20,212,450B。 | 2026-10-15 capsule记录26棵、37 refs、20,348 objects，含3个unreachable。 |
| `recovered-native/bundle-readback.git` | bare库；4 refs（3 heads+1 notes）；`count-objects`为27 loose+16,716 packed entries。`cat-file`唯一OID为16,738个。与主库raw OID set比较，有70个不在主库，4 commits、30 trees、36 blobs；合计logical 72,837,378B、objectsize:disk 14,056,509B；另有1个`patch-readback`checkout。 | 旧capsule记录1 branch ref和16,711 objects。当前计数比旧记录高；本轮只做metadata集合比较，没有核对象内容。 |

两store各自不在主仓库raw集合中的OID有64个重叠，因此联合增量是3,681个unique OID、101,806,463B逻辑对象大小。64个重叠OID在两套pack里的`objectsize:disk`表示不同；不把两个store的disk计量相加，也不据此预测回收。主仓库raw inventory为128,946条记录；比较按OID去重，不读blob payload。`count-objects`与`cat-file`数字不同，因为前者计pack条目，后者按唯一OID列对象。

## 历史保全记录与当前差异

10月15日历史[报告](../storage-consolidation-20261014/report/codex-oct03-20261015/README.md)记载当时曾构建20,348条source object records的canonical object library，并记录refs/shallow恢复资料和独立恢复结果。当前该报告路径下的`object-library.git`与`object-library-identity.json`均不存在，旧README是形成时状态，不表示实体当前仍在；主树全量metadata也没有该library大文件。旧载体可按实际价值选择性恢复，本方案直接从仍存在的两个live common store提取必要源码、refs和结论，不先重建整库。当前candidate的`cat-file`唯一OID比历史record数多58；`count-objects`的packed/loose entry数为20,530，二者统计口径不同。无需将全部current trees或两个common store复制进主仓库。

旧的`data/archives/codex-oct03-shared-git-recovery-20261015`目录现只保留README。`fifth-large-deletion-receipt-20261029.json#/paths`记录850,055,168B载体已退役。不要把旧README描述的850MB capsule当作当前仍在的carrier。它当时记录26棵candidate、1个bare repo和patch checkout的恢复；其中12个dirty/untracked文件（143,622B）曾放入delta carrier并独立恢复核对，但该carrier后来一并退役。

本次status读到的12项dirty/untracked内容为：

- `pixel-stability/candidate`：`NativePixelFailureProbe.swift`（tracked修改）及`NativeNewFrameEndToEndProbe.swift`（untracked）。
- `patch-readback`：`NativeCanonicalLiquidRenderer.swift`、`NativeCanonicalPhaseAdapter.swift`、4个`NativeCompleteMesh*.swift`、`docs/investigations/native-complete-mesh-phase-20261003/REPORT.md`、`scripts/native-phase/NativeCanonicalPhaseProbe.swift`、`native-shader-source.metal`、`run-stage-verification.sh`。

目前12项合计143,622B，与2026-10-15 recovery receipt记录的12份文件逻辑字节数相同；这只是路径和字节数相符，没有做新hash比对。已有`scene-native-bundle-verify-rescue-20261015/source-snapshot/manifest.json#/files`按路径收录其中2个`NativeCanonical*`文件，其他10项未在该manifest里命中。`REPORT.md`说明这是一条隔离的完整网格/规范液体呈现路径：候选包与原生probe有局部通过，但没有改Core物理或产品默认值、没有启动App；夹具不是流体物理演化验收。保留该结论即可避免整树保留。上述其余未跟踪源码路径在复制或退役前按用户要求做价值判断，优先仅把仍有用的源码/结论归入主仓库主题；不保整树，也不把不存在的旧delta carrier当恢复来源。

## 归入主仓库并退役的方案

1. 将26棵candidate工作树与`patch-readback`纳入主仓库同一清理批次，共27棵。除明确挑选的源差异、报告结论和refs/HEAD映射外，退役其余worktree目录及中间产物。采用受支持Git worktree生命周期命令；不通过删`.git`文件或目录处理。
2. 直接以仍存在的live stores为临时提取来源，按实际用途挑必要源码、ref/HEAD映射和结论。3,681个unique OID差集中有96 commits、531 trees、3,054 blobs；不批量导入全部对象，也不重建旧canonical library。提取完成后，将两个common store列入退役批次。目标是项目只保一个主worktree；无需完整保留旧pack布局。
3. 若dirty/untracked 12项经结论和现有主仓库快照比对后有保留价值，只将必要源/报告及来源身份存入`data/investigations/`对应主题，再更新主仓库迁移索引；其余以摘要保留。已知两个`NativeCanonical*`路径与scene snapshot有路径重叠，可优先复用，不重复复制；内容身份是否相同未在本轮核验。
4. 26个candidate worktree和patch checkout处置后，计划退役candidate与readback两个common store。旧library历史记录可用于判断来源；本轮不为清理全量重建，也不把它列作需永久保留的大型缓存。新审批门下不可恢复删除须单独精确列批，本轮没有执行。

## 依据

- 外部标记根：`data/investigations/project-cleanup-audit-20261115/external-scan.json#/roots`。
- 旧登记/dirty及恢复摘要：`data/investigations/storage-consolidation-20261014/report/codex-six-date-cleanup-acceptance-20261015.md`第14-20行；`data/archives/codex-oct03-shared-git-recovery-20261015/README.md`第3、8-12、22行。
- 载体退役：`data/investigations/storage-consolidation-20261014/git-maintenance/fifth-large-deletion-receipt-20261029.json#/paths`。
- 历史canonical对象库记录与恢复边界：`data/investigations/storage-consolidation-20261014/report/codex-oct03-20261015/README.md`第15-21、44-52行；这些是2026-10-15状态，不证明该对象库当前实体存在。
- 独立阶段结论：`~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/docs/investigations/native-complete-mesh-phase-20261003/REPORT.md`。
