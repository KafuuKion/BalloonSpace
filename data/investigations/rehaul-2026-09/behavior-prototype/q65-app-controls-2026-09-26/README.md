# Q65静止休眠与可选削减迭代：App接线检查点

日期：2026-09-26。分支`codex/v2-q65-controls-app-2026-09-26`，基于Q62 App提交`971734d`。本批按`docs/requirements-open-questions.md`的Q65及两条2.x原型证据实施设置存储和产品命令边界，不合入2.x世界。

## 已实施

- 新增静止气球休眠偏好，默认开、入睡时长3s，输入范围0.5至60s；写入`AppSettings`并映射到`PhysicsSettings.balloonSleepOptions`。这与1.x已有的「气球静止时降低演算频率」是两项独立设置。
- 新增过载时可选削减求解迭代偏好，默认关；写入`AppSettings`并映射到`PhysicsSettings.reduceSolverIterationsWhenOverloaded`。旧`applySettings`载荷缺少新键时可解码，默认行为不变。
- `PerformanceMonitor`按现有CPU或GPU大于100%的判据发出原始过载边沿，和警报缓冲计时分开。App将其入队为`WorldCommand.setOverloaded`。当前1.x`PhysicsWorld`显式忽略该命令；2.x适配层接入后转发到`World.setOverloaded`。监视停止时发出恢复边沿。
- 设置页准备了两项控件、重置和中英日字串。`SettingsModel.balloonSleepControlsAvailable`与`overloadIterationControlAvailable`默认都是`false`，当前产品用户看不到无效果的开关。

## 依据与边界

- 孤岛休眠原型：`data/investigations/rehaul-2026-09/behavior-prototype/q65-island-sleep-2026-09-26/README.md`（位于分支`codex/v2-q65-island-sleep-2026-09-26`）。原型的`WorldSleepConfiguration`虽默认`enabled=true`，但`maximumParticleSpeed=nil`使自动入睡不能发生。静止速度阈值和稳定接触入睡口径仍待需求方决定。本批只保存用户偏好，不设速度阈值，也不启用实际休眠。2.x适配层需在判据定案后将偏好与阈值一并传给`World.setSleepConfiguration`，并接上外力、输入及连接引起的唤醒。
- 可选迭代原型：`data/investigations/rehaul-2026-09/behavior-prototype/q65-overload-iterations-2026-09-26/README.md`（位于分支`codex/v2-q65-iteration-option-2026-09-26`）。该方案保持64次outer上限与只提交收敛片段，仅在开关和过载同时为真时把位移收敛容差从1e-7m放宽到1e-6m。App的2.x适配层需在设置整包更新时调用`World.setReduceSolverIterationsWhenOverloaded`，在过载命令到达时调用`World.setOverloaded`。当前两条2.x原型仍是独立分支，未进入产品`Sources/`。
- Q65的恢复系数+20%至+47%及未计入能量增益来自更早的固定预算削减原型，不是当前容差放宽方案的实测结果。界面说明明确区分旧原型与当前未测方案。当前App使用1.x世界，新增偏好及过载命令对物理求解没有效果，因此控件保持隐藏。
- 既有Q65慢动作性能动作已在基线生效，见`phase3-q65-slow-time-2026-09-26/README.md`；本批未改其时间缩放口径。

## 短门

命令：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-q65-clang-cache swift test --disable-sandbox --jobs 4 --scratch-path /private/tmp/balloon-q65-swiftpm --filter 'SettingsTests' --filter 'PerformanceMonitorTests' --filter 'PersistenceAndIPCTests.testLocalizationTablesCoverSameKeys' --filter 'PersistenceAndIPCTests.testSettingsSurviveIPCEncoding'`

结果：63/63通过，其中设置54、性能7、IPC/本地化2。新增定向短门2/2通过。覆盖旧配置缺键默认值、持久化回读、0.5至60s夹取、非有限值回退、`PhysicsSettings`映射、过载命令编解码，以及警报复位后原始过载状态维持和恢复/停止边沿。`git diff --check`通过。

## 下一步

产品集成时合入两条2.x原型和2.x适配层，按明确的休眠判据接`World.setSleepConfiguration`、`setReduceSolverIterationsWhenOverloaded`及`setOverloaded`，随后才将两个界面可用标志打开。新增长时序、真实多球过载、休眠唤醒、回弹和能量对照测试按需求方当前阶段策略延后；同一集成提交上统一运行相关红控与全量红控。
