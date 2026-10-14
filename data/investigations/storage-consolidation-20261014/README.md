# BalloonSpace 本机工作区整合 — 2026-10-14

已执行安全整合：59项主整合迁移及2项交付验证副本退休、21棵注册Git工作树搬迁、2个xz -9冷归档及完整恢复验证；根目录没有.build前缀目录、孤立任务目录或编译产物。BalloonSpace-data已经合入项目data/，.claude只保留工具配置。产品Sources/Tests未由本任务修改，实验分支没有被强行合并；没有启动App、切换焦点或改写历史。后续按用户条件批准完成Git保值打包/精确冗余副本清理及GitAI COW去重，范围与证明见下文。

## 目录前后

```text
之前
BalloonSpace/
  .build*                         17根，缓存/证据/1棵Git树混杂
  .claude/worktrees/              20棵Git树及历史工作流脚本
  exports/                       58.01GB，359817普通文件
  quota-window-20261013/          102个任务输出文件
  <8个孤立Swift编译文件>
  data/  Sources/  Tests/  docs/  build/
BalloonSpace-data/                外部副本、归档、试点索引与缓存

之后
BalloonSpace/
  AGENTS.md  README.md  CLAUDE.md(adapter)
  PROJECT_STATUS.md  PROJECT_MAP.md  PROJECT_LAYOUT.md
  Sources/  Tests/  Resources/  balloon-assets/  scripts/  packaging/
  docs/requirements/             现行需求、约束、完整输入补充与原始规格
  build/                         原有版本化App
  data/
    README.md
    build-cache/swiftpm/{main,dev,task-variants.json}
    build-cache/quarantine/      原外部试点，保留审核记录
    build-evidence/              来源缺口/混合证据，不当作缓存自动丢弃
    worktrees/                   21棵由Git支持搬迁的独立研究树
    exports/                     原出站包和恢复交付，全部SHA保全
    archives/                    统一恢复索引、既有归档及两个新冷归档
    investigations/              既有主题、原根任务输出及本报告
    <原有领域数据目录>
  __deprecated/storage-consolidation-20261014/  本次唯一可丢弃边界
```

没有新增转发symlink。缓存内部既有debug/release相对链接、工作树中原有链接均保全。

## 实际迁移与保护

- [普通迁移台账](migration-ledger.json)：每个旧/新路径、文件数、逻辑字节数和原始逐文件SHA回执的SHA。61项均verified，其中2项为生成交付验证副本退休。exports整树444819成员，包括359817普通文件及FIFO拒绝测试夹具；特种成员按类型/metadata验证，没有读取FIFO。
- [Git保全](git/README.md)、[精确映射](git/worktree-relocation-map.json)、[执行journal](git/move-journal.json)：21树、250767文件、6链接、21847222086逻辑字节逐项前后比对；branch/HEAD/index/dirty状态、inode/mode/uid/gid/flags/mtime/ACL/xattr保全。34个注册入口只改变指定21路径，其余13不动；208个baseline之外的独立commit保留。3棵dirty树及原本机dirty代码没有覆盖。
- 六个纯SwiftPM cache另经Package.swift、源码输入、toolchain、空依赖/checkouts/artifacts及新鲜句柄/index/status核查，移入本次可丢弃批次；缓存退休不等于分支合入。六缓存移出后，其余工作树材料约19.3GB继续留在data/worktrees；其中独立研究、混合证据及未判可丢弃材料不能因年代/名称退休。
- main缓存的源码/fixture/bare recipient等11个非标准子树已移至data/build-evidence/main-cache-extras，防止下一次把混合证据当缓存处理。来源未明的agent-c2-b3、agent-n和菜单诊断独立保全。
- 外部三件出站副本逐SHA等于保留原件后退休；870MB既有冷归档/control、67MB缓存隔离、来源审核及索引已逐文件搬迁验证。旧控制收据保持字节不变，新RESTORE-HERE入口说明当前位置。外部根只剩空架构/Finder metadata时才进入deprecated。

## 冷归档和恢复

[恢复索引](archive-recovery-index.json)与[统一归档入口](../../archives/README.md)记录完整成员、来源、SHA及边界。两个新包使用xz -9 -T1，压缩流测试、所有成员类型/mode/uid/gid/大小/SHA验证及新空目录真实解压均通过，然后原件/恢复测试副本才退休：

| 归档 | 原内容 | 归档字节 / SHA-256 |
|---|---|---|
| workflow-scripts-202609 | 9个历史JS、10成员、118445B | 30072B / d691d12a6ab7cf107b49699d8e675882bdec353ff2dd1cd50916c05fe2a8405b |
| build-diagnostics-20261014 | 10个旧build诊断根、53成员、43282796B | 2218916B / 5b5e6cd444b8ab9728359d41ac83170bdb750b8b01a4ee737f0b1601fb7286c5 |

这些源没有xattr；Python归档不承诺一般ACL/xattr保全。工作树搬迁采用完整Darwin metadata验证，不用这些诊断包替代Git备份。三个既有迁入包重新xz -t通过，先前恢复限制继续有效。项目外既有临时恢复/GitAI控制集合按原要求留在原处。__deprecated没有回滚保证，任何有用数据和恢复说明都已另存。

## 现行文档与引用

[当前状态](../../../PROJECT_STATUS.md)、[源码地图](../../../PROJECT_MAP.md)、[现行需求](../../../docs/requirements/confirmed-current.md)、[约束](../../../docs/requirements/constraints.md)、[完整长期输入](../../../docs/requirements/input-interaction-long-term-2026-10-14.md)以及[版本/hash清单](docs/document-versions.json)形成一套入口。完整旧status/map、v1 MD/DOCX和Q1–83正文保全；25组需求映射30个原文章节及8组约束，冲突/待验/提案有独立标记。并未逐字审阅全部历史会话或554个cloud证据条目，不能据本次目录整合宣称整体发布。

r67三件云资料都匹配给定SHA。后续小型cloud alignment来源已核对：Notes source d754fff3的1920 freecycle和1920严重组合回归从出生前开启并通过，31MB严重证据包的ID/SHA及2031 payload核验由父任务提供；不下载该大包，不冒称本机重跑。default-off是发布设置，1494单点视觉认可针对前驱视频，新候选相近不等于另获目检。交互性能、最终App策略/整合、通用family和本机合入仍未验；Treble交叉及Donut ring38拒绝仍开。R14与Q72活动依赖改用用户October11确认的物理颈柔软度语义，Q71原正文保留为明确作废历史。本机60999dd是产品整合baseline，组织文档提交不是新的物理验收。较新用户裁决为有条件的发布范围：仅在Donut结束时，若Notes和Treble两者仍无可用方案，才可本版同时不含这两形状并延后；Donut仍是阻塞项，当前修复继续，不立即移除代码/asset/UI。Notes约766ms/physical-step的hook-free cloud Release严重hold计时是初步Core观测，远超4.167ms/240Hz预算；完整计时/trajectory parity仍待核，不是Mac FPS或整体性能验收。

[引用修复记录](repaired-reference-report.md)列当前build/test/profile/export入口及Notes生成器。冻结收据/历史命令保持当时路径；用[只读旧路径查询](resolve_legacy_path.py)查当前目标或冷归档成员，避免一片兼容链接。旧v2-integ-bfd重新运行目录是data/worktrees/v2-integ-bfd-2026-09-24；运行前仍需核实其branch/source和判据，不能沿旧README恢复过时优先级。

## 防止再积累

[scripts/dev/storage_check.py](../../../scripts/dev/storage_check.py)只读检查根cache/孤立输出、暂存大文件、当前链接、当前manifest重复、归档恢复可发现性、缓存用量及10GiB余量。build/test入口固定main/dev或登记中的task variant；任务结束必须整合有用代码/摘要、记录证据/保全元数据及cache disposition。源码导出排除缓存、worktrees、冷归档、二进制证据和大收据；既有storage_preflight及其测试原样保留。57项测试、shell语法及Python解析通过；最终实地检查结果在[prevention/final.json](prevention/final.json)。

.gitignore和.git-ai-ignore排除新大数据/编译产物。GitAI上游支持递归glob，但本机定制1.4.49-trip因daemon锁无法核实运行行为；不宣称它以后零增长，linked worktree自己的策略也需按其生命周期继承。没有停止daemon或改全局配置。

## 已授权的Git/GitAI保值整理

直接用户批准保全有用数据且可追溯的历史对象整理，原文在[root/user-git-maintenance-approval.json](root/user-git-maintenance-approval.json)。两个owner操作不同文件集合；先完整核验和独立审阅，再执行具体表示变更。

[原生Git回执](git-maintenance/object-conservation-after.json)：61,813个松散ID全部打包，原有61,814个ID/type/展开大小集合保持一致，包括dangling和603个GitAI引用；refs/reflogs、34组index和worktree admin状态不变。严格index-pack、verify-pack、隔离无alternates完整恢复与前后full fsck通过，547,088,510B旧blob真实内容SHA256一致。仅用supported prune-packed清除精确匹配的61,813个已完整代表松散副本；旧pack/index保留，新旧pack以.keep保护，没有按可达性/年龄过期、历史改写或worktree remove/prune。失败的sandbox/尺寸解释尝试及随后修复收据保留。原生Git阶段冻结已解除，可继续正常开发/提交；历史空maintenance.lock按原状保留，不是本次锁。

[GitAI完整交接](gitai-maintenance/README.md)：4,209个精确重复archived blob改为APFS private-write COW，各路径/字节及约定的mode、owner、mtime、birthtime、flags、ACL/xattr保全；旧inode/ctime有记录而非承诺恢复。32,337个blob路径与4,741个control一致，全量目标hash/metadata及独立审阅通过，无未完成交换。233.17MiB是逻辑重复池，实际独占物理回收unknown。2,509,352,410B baseline742日志继续原位保留；未退休日志根/checkpoint/marker或动全局daemon。fork运行行为仍未认证。

## 空间与剩余具体动作

本次同卷移动释放0B。可丢弃新批次逻辑2,848,174,005B、名义分配2,904,903,680B（约2.71GiB）；最终删除留给用户，删除后的实际增益受APFS共享影响。原生Git文件计量占用减少1,423,773,696B（约1.33GiB）；这与整盘free-space变化分开，不能宣称相同数量的独占块已释放。GitAI物理回收也无法精确归因。两个新冷包合计2,248,988B；恢复验证副本约43.4MB已在可丢弃批次内。前后时点与口径见[storage-accounting.json](storage-accounting.json)。用户确认其它项目/事项并行，余量波动不归因本任务；定期观测最低约11.4GiB，没有连续全机监控。

[剩余具体项](approval-only-actions.json)：用户最终删除精确deprecated批次；若以后untrack已提交大数据或清除历史内容，须先完成其准确用途/保值审阅；若关闭研究worktree，先做bundle、dirty patch、untracked archive和恢复验证，再决定Git支持的remove。现有ignore不会移除已跟踪文件。未执行deprecated删除、rm/Trash清空、可达性/年龄GC、丢失历史的改写或worktree remove/prune；已批准并完成的精确冗余表示清理不列为待批。

## 独立验证与交接

[数据/归档独立验证](inventory/independent-validation.md)通过35项第一批实际目的成员与两个冷包全inventory/hash；[Git独立验证](inventory/git-independent-validation.md)通过21组全捕获manifest/pin及新鲜Git状态，并作3个实体源码抽样。Git实体21GB未第三遍全量哈希，边界已写明。后续cache退休/main额外证据抽出及export最终台账在[追加验证](inventory/final-independent-validation.md)中核对。当前文档的[独立审阅索引](inventory/doc-independent-review-index.md)逐SHA核对版本清单，历史review另有日期/版本入口；最终closeout验证见inventory/completion-validation.md。独立复核发现可丢弃empty-external-root/.DS_Store在搬迁核验之后出现字节变化；原SHA收据不回写，精确前后哈希另存。该项仅为Finder元数据，不承担有用数据或恢复职责；严格实体复查有这一项明确例外。源目录读取和校验完全离屏，未读其他项目或个人资料。

Cloud同步交付保留稳定CURRENT身份，不覆盖r67/后续cloud修复。父任务负责最终cloud reconciliation，交付包含canonical paths、doc hashes、requirements mapping、冲突、路径台账、两个实际冷包及恢复控制、Git/GitAI保值metadata证明；58GB exports、21GB工作树、原生Git pack和2.509GB GitAI baseline日志未重复上传，因此不是完整项目/服务备份。最终Drive回执会单列ID、SHA及新鲜字节回读结果。后续Notes接入的正常checkout是本项目根，main/dev缓存分别为data/build-cache/swiftpm/main和dev；研究树准确入口见git/worktree-relocation-map.json。新cloud候选须先按精确source/profile接回，不能把60999dd或某棵旧实验树冒称d754fff3。后续cloud实验不是全部已集成到本机源码。

Git组织里程碑：a8d85784b1a4及正常后续91036c7，最终组织交付提交见root/task-git-final-commit.json；只提交任务文档/工具/小索引，未提交Sources/Tests、未push或改写历史。工作树所有分支不变指的是搬迁基线；主项目分支后来正常增加这些组织提交。

交付预检补入旧路径查询器的小型duplicate-export索引。真实恢复另发现Python安全filter把只读Word副本0400转为0600；仅对新解压副本依据manifest复原安全普通mode，168文件内容/权限复核通过，原Word保持0400及原SHA。未上传的初版生成包和恢复副本已按2项完整迁移收据退休，其原始manifest/故障与修复证据留在root/。最终交付使用r3，不把预检包作为已完成备份。
