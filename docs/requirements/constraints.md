## 2026-11-28 BalloonSpace 原始性能采集文件清理

仅限 BalloonSpace：已用完、并明确仅由性能测试生成的原始采集文件，例如 `xctrace`、Instruments 临时记录、原始录屏和逐帧日志，可直接永久删除，不用再次确认。先结束采集并保留必要的小结，清理后核对这些文件实际释放的空间。用户已经明确确认（`Sentinel_82cb9d161b408191b1c741bd88c35087`），对应原规则说明为 `Sentinel_f1919cb996588191a9ab46a12d0ec2be`。

这是原有存储规则的窄例外。不扩大到仍在使用的采集、其他 QA 证据、源码、构建交付、项目数据、恢复材料或 Git 历史；其他不可恢复删除仍按原规则列清单、逐批确认，下面的存储和 QA 要求不变。

## 2026-11-25 3D 与 BalloonBox 本机工作范围

2026-11-25 用户明确授权本机推进 3D 模型、资产和物理，并新增独立的 Apple Silicon macOS 项目 BalloonBox（`Sentinel_c734b4b47af48191b6041d1dc502a342`）。BalloonBox 现阶段开发主要在本机完成，与 3D 资产和物理工作并行，按实际进展合流。本机测试优先离屏，保护使用中的窗口、进程和草稿；大体积原始数据优先留云端。〔注 2026-12-07：2026-12-05 约 22:55 用户「允许上屏测试」，2026-12-06「screen takeover也是允许的」（confirmed-current.md 2026-12-06 节）；不改系统设置、不打断用户 App 等其余要求仍有效。〕

## 2026-11-15 暂停期清理的当前约束

本轮A-G已获用户批准。最终保留1棵工作树及1.5.17生产源码；有用历史代码和输入条件先归并，旧工作树、缓存、raw及原Git载荷移入`__deprecated`，用户负责最终清空。清理不增加产品验证或重启已停止的物理实验；新压缩载体按项目既有规则核验恢复。以下旧owner预留、工作树保护及上传前置保留形成时的语境，本轮已列对象以[本次批准及执行记录](../../data/investigations/project-cleanup-audit-20261115/EXECUTION-APPROVAL.json)为准。〔注 2026-12-07：该暂停期已结束，见 confirmed-current.md「2026-11-16 暂停期目录与历史入口整理」一节的注。〕

## 2026-11-07 2D 算法交接及完整清理前置

当日 R44 安全拒绝后结束相应 2D 算法运行，精确源码、输入和失败值交给云端既有任务。用户 Sentinel_846e36c485948191a5e4e7ba5098448d规定收束、适当项目提交及云端同步实收核验完成后再完整空间清理。不得抢先清理、自动push、损坏其他未提交改动、重跑已闭合测试、重试TextEdit中止动作或清除用户进程/未保存工作；永久删除唯一内容或Git历史仍另批。

## 2026-11-06 当日 2D 单主线交接（历史）

用户较新消息`Sentinel_998e62a53dc48191b926a1da61cda16f`要求合适节点减至最多1项，覆盖较早最多2条与增并行历史。低气量线已安全交接后idle，唯一产品主线顺序接续真实同层交叠、挤压保持/释放和必要组合验证；不新建并行主线或并行求解，不绕共享锁，测试后核对自有进程结束，不动用户进程，TextEdit中止操作不重试。来源与交接见[当前需求](confirmed-current.md)及其中的本地索引。〔注 2026-12-07：并行与子代理数量的规则此后多次变更，最新见 confirmed-current.md 顶部「2026-12-05 至 12-07 用户裁决补记」第 5 条。〕

# BalloonSpace现行工作约束

## 本机测试与 2026-11-06 的 2D 调度

用户另要求：测试自然结束后退出本轮启动的App、host与子进程并核对残留；不关闭用户自己的进程、窗口或未保存工作，不强停必要计算。若核对API会自动拉起已退出App，应避免再次调用，明确采用的退出证据与无法做的PID核对。

用户已确认额度恢复，可继续使用本机必要构建与测试；随后要求在自然节点逐渐将本机2D并行会话收敛到2个或以下，不急停正在进行的关键计算。约19.7GB的空间变化由用户本人操作造成，不归因于项目清理。仍保单一产品写入者与互斥源码/产物集合；用户并行使用Mac，不抢窗口、鼠标、键盘或覆盖草稿。无高优事项后，再按现行保全与精确不可恢复删除审批原则清理项目数据。2026-11-23 起的 2D 并行安排见[项目状态](../../PROJECT_STATUS.md)。来源：父协调线程01a1a7bc本轮传递的明确用户说明，2026-11-06。〔注 2026-12-07：并行与子代理数量的规则此后多次变更，最新见 confirmed-current.md 顶部「2026-12-05 至 12-07 用户裁决补记」第 5 条。〕

## 2026-10-22 当前并行调度补充

用户明确Mac资源充足，重资源任务不必串行。独立构建和运行可并行，允许脏数据判断方向，不为性能净负载反复跑；同一源码、构建目录、IPC/checkpoint根和App身份文件仍由单一写入者协调，避免覆盖。此项覆盖历史统一串行/独占安排，未取消明确项目CPU上限，也不扩大UI或系统设置权限。当前主线负责Core集成与原双/三体、Treble方向，Notes中途保存/冷恢复/自然平顺离场由独立产品会话负责，互不重复执行。

核对日期：2026-10-15。本页是项目约束摘要；执行时仍需读取[AGENTS.md](../../AGENTS.md)、[开发指引§2/§3](../development-guide.md)、[目录与恢复入口](../../PROJECT_LAYOUT.md)及精确任务范围。旧 CLAUDE 适配入口已在 `a154f600` 删除。最新直接用户指令优先；[r67 HANDOFF](../../data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-HANDOFF.md)是历史快照，r3a用户决策来源和回执见[当前文档交接](../../data/investigations/current-document-handoff-20261014/README.md)及[DELTA-RECEIPT](../../data/investigations/current-document-handoff-20261014/cloud-docs-r3a/cloud-docs-r3a/DELTA-RECEIPT.json)。本页不把项目历史任务预算扩大为一般权限或永久限制。

## 产品和证据边界

- BalloonSpace 桌面产品沿用 2D 路线。软、弹、形状辨识、颈部伸长变宽、自然交互等正向要求保留。2.x不以旧实现轨迹/精确物理数值为默认硬门，变更判据须记录算法语义和必要红绿/负控。
- 禁止私有macOS API（开发指引§3.5）。平台能力未知时保留调查范围，不把「限定SDK没找到」写成所有系统永远不支持。〔注 2026-12-07：已由用户 2026-10-17 的私有 API 政策取代：显著提升性能或让实现方便、稳定很多时可以接受，但需确认兼容性（private-api-policy-2026-10-17.md）。〕
- source、commit、实际嵌入profile、capability、资源、toolchain、测试夹具及消费者必须对应。syntax/leaf typecheck、detached几何证书、测试进度、归档上传或参数调度都不替代实际World/App/GPU/互动验收。
- 同一源码和夹具的已认证证据可复用，改变材料、几何、profile或组合身份需重算相关身份并验证受影响行为。用户视觉批准只覆盖原图/视频和对应资产；不外推到其它场景或新版本。
- gas、cold及C1源码限定验收不构成七family正式发布。当前不因文档整理启动App、安装、分发签名、激活、打开或迁移用户存储〔注 2026-12-07：开发中的屏上测试已获允许，条件见本页第 9、56 行的注与 takeover-guide 第 3 节〕。`MIGRATION-OPTION.md`仍为提案。
- 颈部柔软度越大，应更易在气压和水重等实际负载下张开/形变；用户已明确作废Q71旧时序解释，不能把旧出生默认/覆盖存档或标准/MAX固定规则当作重新确认。既有记录和字段保留为历史，具体新物理映射、UI/持久化适用性分别核验；本轮只改文档。
- 用户`Sentinel_fee91c69f3b081919e82781b30b102af`允许在Donut完成时，若Notes与Treble两者均仍无可用方案，当前版本同时省略并延后两者；Donut仍阻塞。保持此时间条件、双项条件与可选许可，不即时移除源码/资产/UI，当前修复继续。
- Notes本机无GUI Core精确计时：baseline `13730934` 与candidate `fcfccd11` 各完成1000步；同机轨迹完全一致、0 mismatch。candidate held均值97.150ms/1⁄240子步，约为4.167ms预算的23.32倍，不含UI/rendering，仍不能证明可用发布性能。Native/cloud比较仍从step400起差异、每次2322字段不匹配，原因未定位。先前约766ms/步是cloud初报，不是本机值；它与已完成的native证据分开记录。[结果](../../data/investigations/notes-core-native-20261014/RESULTS.md)、[释放回执](../../data/investigations/notes-core-native-20261014/COMPLETED.json)。
- d754fff3的运行开关default-off是发布设置；freecycle和严重回归在出生前持续启用，不能写成「default-off测试通过」。限定1920严重回归通过不等于交互性能、最终App策略/整合、通用family或整体发布验收。frame1494前驱视频单点认可不自动转移到非逐位相同的新候选。

## 协作、测试和资源

- 用户`Sentinel_06b2b17e2dcc819191e24efb8dafc0c0`确认云端默认5、最多6个subagent（不含Dot协调者）；如有空位，可核对owner/租约/已有结果后推进有益的后续事项，避免重复或抢占。Mac数量独立；可用容量是上限，实际平台并发槽位与任务指令另遵守。
- r67记录native困难任务用6.1 Sol、Ultra仅必要时；简单任务用6 Luna；此前native Astra例外窗口已结束。不要把native模型约定推广成cloud模型禁令，也不要把requested model当运行模型证明。
- 用户最新明确（2026-10-15）：后续启动本机 Luna 任务默认使用 XHigh 或 Max；只有任务难度确实非常低时才降低 effort。该项记录为今后的调度偏好，不把此前结果未达预期归因于较低 effort，也不把请求配置当作实际运行配置的证明。
- 用户`Sentinel_c40264320ec08191940b75e5140ef35a`确认每项任务的主动清理立即覆盖正在进行与刚完成的任务；各owner及时保留必要source/命令/pin/结果和独有证据，再按现有范围处置自己可再生、低价值的材料。这不授权清理他人活动内容、独有证据、受保护worktree或跳过既有确认门。
- Windows/AtlasOS安装探索与移植原则上放在长期收尾阶段；相关接口和核心行为稳定且过时资料已核查时，可判断提前开始。不是必须等所有收尾结束的硬禁令，也不是当前自动开工要求（`Sentinel_7f69fe6abbac81918b866bc532612735`）。〔注 2026-12-07：PROJECT_STATUS.md 与 user-guidance-20261030/USER-REQUIREMENTS.md 记 Windows 移植冻结、用户通知前不启动（仓库内只有转述，未见原话）；以用户最新原话为准，待用户确认。〕
- 新Mac测试离屏，不抢焦点、不改系统设置、不打断用户App或活动任务；真实手工压力标定另安排。长idle Sol小通知不唤醒长历史任务；需要新工作时按上下文依赖决定。〔注 2026-12-07：2026-12-05 约 22:55 用户「允许上屏测试」，2026-12-06「screen takeover也是允许的」（confirmed-current.md 2026-12-06 节）；不改系统设置、不打断用户 App 等其余要求仍有效。〕
- 先核实已有早晨/历史实施，避免重复。BalloonSpace 2D 的可移植测试优先云端，macOS、Metal 和平台 API 在本机验证；3D 与 BalloonBox 按本页 2026-11-25 范围安排。保留失败与中断，不把UNKNOWN回调当执行恢复或进程结束。
- 编译与测试运行分别限流，高RAM阶段错峰；本机10核独立测试适用时8路、必要9路；先构建后`--skip-build`复用，屏幕资源冲突串行、性能独占测量。旧特定任务的128MiB、单编译器、2GiB可回收内存底线不是全项目用户限制。
- 根据实际持续内存压力、owned RSS、swap增量、剩余磁盘和输出预算安排。r67用户允许10GB Mac空间余量，但活动envelope若写10GiB不得静默转换降低；Mac余量不能直接套用cloud8GiB等特定预算。更高预算不放松几何/材料/接受门。
- 用户在本任务2026-10-14补充：「还有其他项目和事项在本机并行，因此剩余空间波动是符合预期的」。这条当前任务消息没有提供Sentinel ID。空间升降不能归因于本轮整理或当作回收量。一般与后续任务仍以10GiB为检查底线；另有本日明确、限于已核验的`__deprecated`和项目自有`/tmp`精确材料的临时释放授权，运行期最低5GiB，绝不扩至边界外、无关临时文件、Trash清理或重启。原授权见[user-release-space-approval](../../data/investigations/storage-consolidation-20261014/root/user-release-space-approval-20261014.json)。
- 预计≥1小时跑数按开发指引§2.7交用户本机一行bash，含任务标识、时间、输入/commit、预估和增量输出；30至60分钟先估算。不要子agent静默长轮询/sleep或为等待空转。r67的特定cloud执行安排不视为撤销这一一般约定。
- 不主动查询额度；当前任务不启动保活/自动化。2026-10-02既有28分钟提醒已PAUSED，不自动恢复。旧「quota未重置」与已确认05:20重置分开保留，不能推断当前额度。

## Git、打包、资料和恢复

- 本轮统一SwiftPM入口、任务缓存登记、只读空间/链接/暂存检查和完成处置记录见[开发指引§2.9](../development-guide.md#29-存储与swiftpm入口2026-10-14)。日常scratch为`data/build-cache/swiftpm/main/`，dev为`data/build-cache/swiftpm/dev/`，任务变体用登记后的`tasks/<task-slug>/`。保留构建证据为`data/build-evidence/{agent-c2-b3,agent-n,menu-status-diagnostic}`，不凭旧「legacy」目录建议推断已建立或已清理缓存。一般与后续任务的余量检查仍为10GiB；仅2026-10-14获准的限定空间释放阶段可临时采用5GiB。
- 保留用户/其它agent dirty修改，提交显式路径，不reset/clean、不改远程可见性。2026-10-01 private milestone push授权须先核对项目private remote；public push未授权。文档核对任务本身不执行push。〔注 2026-12-07：2026-12-06 用户允许推送 `claude/2d-continuation` 及其旁支，包括未完成工作（「未完成工作也可以push」）；当时合入 main、签名、公证仍未授权。注 2026-12-15：本轮用户授权直接推送至远端 `main`，仅限本轮范围，替代此前本轮范围内不得合入 main 的限制；后续推送按当次明确授权确认目标分支。对外发布、签名、公证及个人资料边界仍按原约束。推送前回读远端并确认可快进，禁止强推。〕
- 用户2026-10-14明确批准项目Git/GitAI历史对象整理，条件是有价值数据已确认不会不可逆损坏且动作可追溯：[完整原文](../../data/investigations/storage-consolidation-20261014/root/user-git-maintenance-approval.json)。完全保全的维护不再笼统列「待用户批准」；损失有用历史/数据、全面expiry/rewrite或跨项目/全局服务操作仍不在该批准内。早期独立文档writer未stage/commit或写Git；协调者在保全完成后负责正常路径整合提交。原生保全已完成，[完成回执](../../data/investigations/storage-consolidation-20261014/git-maintenance/object-conservation-after.json)记录守恒/fsck通过。六个GitAI capture、实际恢复与Stage14删除已完成，其owner已释放；正常文档/路径提交可继续，不继承早期全局refs/index禁令；历史整合README中的旧阶段说明须对照后续root release receipts。
- 大数据、编译缓存、视频、二进制产物不入Git；正常源码/测试/参数与小型索引进入项目。build只保留版本化交付App，出站交付和原回执使用`data/exports/`，版本只改`packaging/Info.plist`；同identifier的build号持续递增，旧包原位保留。源码验收不自动出包或发布。
- 目录名、`.gitignore`、旧备份通过都不是删除依据。混合`.build`、嵌套候选源码、活动句柄、注册worktree、未知/缺失裁决证据不得整根清理；Git worktree使用生命周期管理。
- 本轮本机项目资料统一在项目`data/`下，覆盖2026-10-05外部`BalloonSpace-data`只复制约定；cloud按自己的项目根采用相同相对职责，不把cloud绝对路径当Mac路径，也不把`/tmp`作为永久存储根。仍外置的历史保全控制集按既有恢复回执保留。目标冲突停止，不覆盖或猜替代名。
- 唯一研究数据须在可恢复的归档/manifest/来源及新鲜回读核验后再谈移动；按精确授权和owner分工收口inactive数据，hot/shared数据保留。当前用户明确允许删除经核验、逐项计划和CAS/零句柄检查的`__deprecated`内容，以及本项目自有且已审阅的`/tmp`精确材料；绝不直接删除其外文件。该授权已用于若干精确批次，例：[deprecated批次回执](../../data/investigations/storage-consolidation-20261014/root/release-deprecated-completed-20261014.json)、[stage11](../../data/investigations/storage-consolidation-20261014/root/release-reviewed-final-nongit-stage11-20261014.completed.json)、[stage12](../../data/investigations/storage-consolidation-20261014/root/release-conserved-gitai-forensic-stage12-20261014.completed.json)。批次原件、哈希与恢复说明须在可持久位置；`__deprecated`本身无回滚保证，不得承载唯一有价值副本。维护冻结仅按活动owner的精确阶段和回执解释，不当作永久禁令；原生Git packing及六个GitAI capture已完成并解除阶段冻结，历史namespace仍保留精确手动重载门禁。
- r67 incident correction记录：稳定source delta在owner结束前应上传并新鲜读回；CURRENT目录可随后批次更新。本地sealed handoff本身不保证cloud重置后可恢复；工具链/cache可按pin recipe重建，丢失原型不得继承历史PASS。
- 文档结论需回溯来源与处理脚本，生成文件不手改。原始需求、被取代决策、失败、已知缺失和提案均保留，不靠重写消除冲突；本轮索引存在不表示每条历史内容都读过。

### Preserved Codex worktree roots

Future tasks use the primary BalloonSpace checkout and the verified archive/recovery index in [data/archives](../../data/archives/README.md). The seven roots mapped in the [2026-10-15 worktree audit](../../data/investigations/codex-worktree-registration-repair-20261015/README.md) are historical preservation targets, not runtime, build, test-resource, or recovery prerequisites. If their contents are needed, follow the independent archive instructions and restore into a new project-owned location; do not depend on the old absolute paths or manager registrations. Historical handoffs keep their original path and branch wording; resolve those identities through the audit table and the [conservation archive](../../data/archives/worktree-conservation-20261014/README.md).

The audit verifies current ignored and changed path inventories and hashes against the preserved archives and captured metadata. Its final equality comparison read the original trees read-only; archive reconstruction was performed without original-tree or object-store access. Independent-store reachability is supported by the retained full-fsck/ref receipt and matching bundle tips; the old store is absent, so no current live-store query is claimed. The seven per-tree nonbaseline commit counts sum to 71, not a cross-tree deduplicated count. The original trees and their manager associations were left untouched and remain unresolved. The audit records the exact temporary restore-copy cleanup paths and actions; its 3,142,488,064-byte figure is only the whole-volume free-space increase observed across that interval, not an attributable deletion yield.

## 当前云端同步与owner边界

当前cloud固定恢复索引为r85（按本次云端确认）。r75（695 records）仅为历史基线；stable HANDOFF/catalog Drive ID、精确source pins及本地可用的来源路径见[document-sources](document-sources.json)，作为该历史材料的来源身份。r67本机导入件只代表更早快照。不要把cloud工作区相对路径当本机路径，也不要用本地旧快照覆盖更新的Drive CURRENT。

最新owner更新称Donut permitted-v2的111 arithmetic、548 exact-sign、2,388 fixture queries及五视图688,030 samples通过；仍有7个coverage discrepancies且App Gate B未跑。Treble cloud trajectory结束于World494 clean-entry domain refusal；target residual升至15.36%，候选拒绝promotion。不得把限定进度写成发布通过、启动该候选native任务或修改owner任务文件。四个held上传及七个manager-protected worktrees仍按来源地图标记；Donut parent reservation保持活动。
- 用户最新明确（2026-10-17，父任务从原始用户对话恢复）：允许适度物理/手感变化；已确认资产/视觉以及真实负载下颈部的定性行为必须保留。10月1日启动文案中的逐位全过、性能阶段独占是当时实验安排，不恢复为当前产品硬门；相关报告中的60次/秒只保留为历史诊断语境〔注 2026-12-07：现行帧率目标见 confirmed-current.md 第 69 行：2D 首版暂以 3 只气球 50 fps 为目标，之后回到 60 fps〕，不能单独当成本次确认的发布接受阈值。
