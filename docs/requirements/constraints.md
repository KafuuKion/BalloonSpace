# BalloonSpace现行工作约束

核对日期：2026-10-14。本页是项目约束摘要；执行时仍需读取[AGENTS.md](../../AGENTS.md)、[CLAUDE适配入口](../../CLAUDE.md)、[开发指引§2/§3](../development-guide.md)、[目录与恢复入口](../../PROJECT_LAYOUT.md)及精确任务范围。最新直接用户指令优先；cloud已记录用户指令的来源ID保留在[r67 HANDOFF](../../data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-HANDOFF.md)。本页不把项目历史任务预算扩大为一般权限或永久限制。

## 产品和证据边界

- 继续2D；不启动3D引擎调查或原型。软、弹、形状辨识、颈部伸长变宽、自然交互等正向要求保留。2.x不以旧实现轨迹/精确物理数值为默认硬门，变更判据须记录算法语义和必要红绿/负控。
- 禁止私有macOS API（开发指引§3.5）。平台能力未知时保留调查范围，不把「限定SDK没找到」写成所有系统永远不支持。
- source、commit、实际嵌入profile、capability、资源、toolchain、测试夹具及消费者必须对应。syntax/leaf typecheck、detached几何证书、测试进度、归档上传或参数调度都不替代实际World/App/GPU/互动验收。
- 同一源码和夹具的已认证证据可复用，改变材料、几何、profile或组合身份需重算相关身份并验证受影响行为。用户视觉批准只覆盖原图/视频和对应资产；不外推到其它场景或新版本。
- gas、cold及C1源码限定验收不构成七family正式发布。当前不因文档整理启动App、安装、分发签名、激活、打开或迁移用户存储。`MIGRATION-OPTION.md`仍为提案。
- 颈部柔软度越大，应更易在气压和水重等实际负载下张开/形变；用户已明确作废Q71旧时序解释，不能把旧出生默认/覆盖存档或标准/MAX固定规则当作重新确认。既有记录和字段保留为历史，具体新物理映射、UI/持久化适用性分别核验；本轮只改文档。
- 用户`Sentinel_fee91c69f3b081919e82781b30b102af`允许在Donut完成时，若Notes与Treble两者均仍无可用方案，当前版本同时省略并延后两者；Donut仍阻塞。保持此时间条件、双项条件与可选许可，不即时移除源码/资产/UI，当前修复继续。
- Notes本机无GUI Core精确计时：baseline `13730934` 与candidate `fcfccd11` 各完成1000步；同机轨迹完全一致、0 mismatch。candidate held均值97.150ms/1⁄240子步，约为4.167ms预算的23.32倍，不含UI/rendering，仍不能证明可用发布性能。Native/cloud比较仍从step400起差异、每次2322字段不匹配，原因未定位。先前约766ms/步是cloud初报，不是本机值；它与已完成的native证据分开记录。[结果](../../data/investigations/notes-core-native-20261014/RESULTS.md)、[释放回执](../../data/investigations/notes-core-native-20261014/COMPLETED.json)。
- d754fff3的运行开关default-off是发布设置；freecycle和严重回归在出生前持续启用，不能写成「default-off测试通过」。限定1920严重回归通过不等于交互性能、最终App策略/整合、通用family或整体发布验收。frame1494前驱视频单点认可不自动转移到非逐位相同的新候选。

## 协作、测试和资源

- cloud主任务继续；适当Mac独立工作按效率、上下文和稳定性选择。r67记录cloud默认5/最多6个worker（不含协调者），Mac数量独立；可用容量是上限而非必须占满。此为已记录历史会话的调度偏好，实际平台并发槽位与任务指令另遵守。
- r67记录native困难任务用6.1 Sol、Ultra仅必要时；简单任务用6 Luna；此前native Astra例外窗口已结束。不要把native模型约定推广成cloud模型禁令，也不要把requested model当运行模型证明。
- 新Mac测试离屏，不抢焦点、不改系统设置、不打断用户App或活动任务；真实手工压力标定另安排。长idle Sol小通知不唤醒长历史任务；需要新工作时按上下文依赖决定。
- 先核实已有早晨/历史实施，避免重复。portable测试优先cloud，真实macOS/Metal/API验证留适合的Mac环境。保留失败与中断，不把UNKNOWN回调当执行恢复或进程结束。
- 编译与测试运行分别限流，高RAM阶段错峰；本机10核独立测试适用时8路、必要9路；先构建后`--skip-build`复用，屏幕资源冲突串行、性能独占测量。旧特定任务的128MiB、单编译器、2GiB可回收内存底线不是全项目用户限制。
- 根据实际持续内存压力、owned RSS、swap增量、剩余磁盘和输出预算安排。r67用户允许10GB Mac空间余量，但活动envelope若写10GiB不得静默转换降低；Mac余量不能直接套用cloud8GiB等特定预算。更高预算不放松几何/材料/接受门。
- 用户在本任务2026-10-14补充：「还有其他项目和事项在本机并行，因此剩余空间波动是符合预期的」。这条当前任务消息没有提供Sentinel ID。空间升降不能归因于本轮整理或当作回收量。一般与后续任务仍以10GiB为检查底线；另有本日明确、限于已核验的`__deprecated`和项目自有`/tmp`精确材料的临时释放授权，运行期最低5GiB，绝不扩至边界外、无关临时文件、Trash清理或重启。原授权见[user-release-space-approval](../../data/investigations/storage-consolidation-20261014/root/user-release-space-approval-20261014.json)。
- 预计≥1小时跑数按开发指引§2.7交用户本机一行bash，含任务标识、时间、输入/commit、预估和增量输出；30至60分钟先估算。不要子agent静默长轮询/sleep或为等待空转。r67的特定cloud执行安排不视为撤销这一一般约定。
- 不主动查询额度；当前任务不启动保活/自动化。2026-10-02既有28分钟提醒已PAUSED，不自动恢复。旧「quota未重置」与已确认05:20重置分开保留，不能推断当前额度。

## Git、打包、资料和恢复

- 本轮统一SwiftPM入口、任务缓存登记、只读空间/链接/暂存检查和完成处置记录见[开发指引§2.9](../development-guide.md#29-存储与swiftpm入口2026-10-14)。日常scratch为`data/build-cache/swiftpm/main/`，dev为`data/build-cache/swiftpm/dev/`，任务变体用登记后的`tasks/<task-slug>/`。保留构建证据为`data/build-evidence/{agent-c2-b3,agent-n,menu-status-diagnostic}`，不凭旧「legacy」目录建议推断已建立或已清理缓存。一般与后续任务的余量检查仍为10GiB；仅2026-10-14获准的限定空间释放阶段可临时采用5GiB。
- 保留用户/其它agent dirty修改，提交显式路径，不reset/clean、不改远程可见性。2026-10-01private milestone push授权须先核对项目private remote；public push未授权。文档核对任务本身不执行push。
- 用户2026-10-14明确批准项目Git/GitAI历史对象整理，条件是有价值数据已确认不会不可逆损坏且动作可追溯：[完整原文](../../data/investigations/storage-consolidation-20261014/root/user-git-maintenance-approval.json)。完全保全的维护不再笼统列「待用户批准」；损失有用历史/数据、全面expiry/rewrite或跨项目/全局服务操作仍不在该批准内。早期独立文档writer未stage/commit或写Git；协调者在保全完成后负责正常路径整合提交。原生保全已完成，[完成回执](../../data/investigations/storage-consolidation-20261014/git-maintenance/object-conservation-after.json)记录守恒/fsck通过。六个GitAI capture、实际恢复与Stage14删除已完成，其owner已释放；正常文档/路径提交可继续，不继承早期全局refs/index禁令；历史整合README中的旧阶段说明须对照后续root release receipts。
- 大数据、编译缓存、视频、二进制产物不入Git；正常源码/测试/参数与小型索引进入项目。build只保留版本化交付App，出站交付和原回执使用`data/exports/`，版本只改`packaging/Info.plist`；同identifier的build号持续递增，旧包原位保留。源码验收不自动出包或发布。
- 目录名、`.gitignore`、旧备份通过都不是删除依据。混合`.build`、嵌套候选源码、活动句柄、注册worktree、未知/缺失裁决证据不得整根清理；Git worktree使用生命周期管理。
- 本轮本机项目资料统一在项目`data/`下，覆盖2026-10-05外部`BalloonSpace-data`只复制约定；cloud按自己的项目根采用相同相对职责，不把cloud绝对路径当Mac路径，也不把`/tmp`作为永久存储根。仍外置的历史保全控制集按既有恢复回执保留。目标冲突停止，不覆盖或猜替代名。
- 唯一研究数据须在可恢复的归档/manifest/来源及新鲜回读核验后再谈移动；按精确授权和owner分工收口inactive数据，hot/shared数据保留。当前用户明确允许删除经核验、逐项计划和CAS/零句柄检查的`__deprecated`内容，以及本项目自有且已审阅的`/tmp`精确材料；绝不直接删除其外文件。该授权已用于若干精确批次，例：[deprecated批次回执](../../data/investigations/storage-consolidation-20261014/root/release-deprecated-completed-20261014.json)、[stage11](../../data/investigations/storage-consolidation-20261014/root/release-reviewed-final-nongit-stage11-20261014.completed.json)、[stage12](../../data/investigations/storage-consolidation-20261014/root/release-conserved-gitai-forensic-stage12-20261014.completed.json)。批次原件、哈希与恢复说明须在可持久位置；`__deprecated`本身无回滚保证，不得承载唯一有价值副本。维护冻结仅按活动owner的精确阶段和回执解释，不当作永久禁令；原生Git packing及六个GitAI capture已完成并解除阶段冻结，历史namespace仍保留精确手动重载门禁。
- r67 incident correction记录：稳定source delta在owner结束前应上传并新鲜读回；CURRENT目录可随后批次更新。本地sealed handoff本身不保证cloud重置后可恢复；工具链/cache可按pin recipe重建，丢失原型不得继承历史PASS。
- 文档结论需回溯来源与处理脚本，生成文件不手改。原始需求、被取代决策、失败、已知缺失和提案均保留，不靠重写消除冲突；本轮索引存在不表示每条历史内容都读过。
