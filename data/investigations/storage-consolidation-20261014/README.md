# BalloonSpace 本机工作区整合 — 2026-10-14

已执行安全整合：59项普通路径迁移、21棵注册Git工作树搬迁、2个xz -9冷归档及完整恢复验证；根目录没有.build前缀目录、孤立任务目录或编译产物。BalloonSpace-data已经合入项目data/，.claude只保留工具配置。产品Sources/Tests未由本任务修改，实验分支没有被强行合并；没有启动App、切换焦点、删除文件、Git剪枝或改写历史。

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

- [普通迁移台账](migration-ledger.json)：每个旧/新路径、文件数、逻辑字节数和原始逐文件SHA回执的SHA。59项均verified。exports整树444819成员，包括359817普通文件及FIFO拒绝测试夹具；特种成员按类型/metadata验证，没有读取FIFO。
- [Git保全](git/README.md)、[精确映射](git/worktree-relocation-map.json)、[执行journal](git/move-journal.json)：21树、250767文件、6链接、21847222086逻辑字节逐项前后比对；branch/HEAD/index/dirty状态、inode/mode/uid/gid/flags/mtime/ACL/xattr保全。34个注册入口只改变指定21路径，其余13不动；208个baseline之外的独立commit保留。3棵dirty树及原本机dirty代码没有覆盖。
- 六个纯SwiftPM cache另经Package.swift、源码输入、toolchain、空依赖/checkouts/artifacts及新鲜句柄/index/status核查，移入本次可丢弃批次；缓存退休不等于分支合入。约19.3GB工作树非缓存材料留在data/worktrees，不能因年代/名称丢弃。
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

r67三件云资料都匹配给定SHA。后续父任务供给的Notes1920真实气体循环通过及1494颈邻跳动视觉批准只按其具体范围更新；严重交互回归未完成，精确新source/profile/receipt/user-ID仍待cloud补齐。本机60999dd是产品整合baseline，组织文档提交不是新的物理验收。

[引用修复记录](repaired-reference-report.md)列当前build/test/profile/export入口及Notes生成器。冻结收据/历史命令保持当时路径；用[只读旧路径查询](resolve_legacy_path.py)查当前目标或冷归档成员，避免一片兼容链接。旧v2-integ-bfd重新运行目录是data/worktrees/v2-integ-bfd-2026-09-24；运行前仍需核实其branch/source和判据，不能沿旧README恢复过时优先级。

## 防止再积累

[scripts/dev/storage_check.py](../../../scripts/dev/storage_check.py)只读检查根cache/孤立输出、暂存大文件、当前链接、当前manifest重复、归档恢复可发现性、缓存用量及10GiB余量。build/test入口固定main/dev或登记中的task variant；任务结束必须整合有用代码/摘要、记录证据/保全元数据及cache disposition。源码导出排除缓存、worktrees、冷归档、二进制证据和大收据；既有storage_preflight及其测试原样保留。57项测试、shell语法及Python解析通过；最终实地检查结果在[prevention/final.json](prevention/final.json)。

.gitignore和.git-ai-ignore排除新大数据/编译产物。GitAI上游支持递归glob，但本机定制1.4.49-trip因daemon锁无法核实运行行为；不宣称它以后零增长，linked worktree自己的策略也需按其生命周期继承。没有停止daemon或改全局配置。

## 空间和需具体批准的动作

本次移动释放0B。可丢弃新批次逻辑2778384972B、名义分配2834104320B（约2.64GiB）；删除后的实际增益受APFS共享影响，待用户删除后测量。两个冷包合计2248988B；恢复验证副本约43.4MB也在可丢弃批次内。前后余量及计量时点见[storage-accounting.json](storage-accounting.json)。用户确认其他项目/事项并行，余量波动不归因本任务；定期观测最低约11.4GiB，没有连续全机监控。

[具体批准项](approval-only-actions.json)：用户最终删除这个精确deprecated批次；审阅现有已入Git的编译大文件并另批untrack/对象整理；GitAI约5.05GiB生命周期整理；如以后关闭研究worktree，先做bundle/dirty patch/untracked archive及恢复验证再批Git支持的remove。当前Git约2.73GiB loose对象、134MiB pack，45个可达blob超过10MiB；不读取blob内容，不推断历史对象无价值。已有ignore不会移除已跟踪blob或释放Git对象。未执行rm/Trash清空/gc/prune/history rewrite/worktree remove。

## 独立验证与交接

[数据/归档独立验证](inventory/independent-validation.md)通过35项第一批实际目的成员与两个冷包全inventory/hash；[Git独立验证](inventory/git-independent-validation.md)通过21组全捕获manifest/pin及新鲜Git状态，并作3个实体源码抽样。Git实体21GB未第三遍全量哈希，边界已写明。后续cache退休/main额外证据抽出及export最终台账在追加独立验证中核对。源目录读取和校验完全离屏，未读其他项目或个人资料。

Cloud同步交付保留稳定CURRENT身份，不覆盖r67/后续cloud修复。父任务负责最终cloud reconciliation，交付包含canonical paths、doc hashes、requirements mapping、冲突、路径台账、冷包及恢复控制。后续cloud实验不是全部已集成到本机源码。
