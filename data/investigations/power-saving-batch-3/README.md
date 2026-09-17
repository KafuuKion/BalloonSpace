# 节能方案第三批：原始输出索引

本目录存放本批实施过程中的原始命令输出（回报正文只放结论，细节在这里）。方案见
`docs/power-saving-design.md`，排期第三批：「节能模式、三个触发条件、四种行为、设置项、菜单栏两项」。

机器锁屏，本批全程不开窗口、不截屏；设置界面（SwiftUI）只验证了编译与`AppSettings`模型层逻辑
（单测），没有也不可能做到肉眼核对布局/渲染是否符合预期——这一点对本批新增的全部界面代码
（`SettingsView.swift`两个新Section、菜单栏两项、`LayerManager.setOverlayHidden`、
`BalloonRenderer.setSubdivisionLevel`）同样成立。

## 文件

- `swift-build-debug.log`：`swift build`（debug）最终一次成功输出。
- `swift-test-balloonspacetests.log`：`swift test --filter BalloonSpaceTests`全量输出。
- `power-bench-release-run.log`：`swift build -c release`之后跑`--power-bench`（离屏、输出到
  临时目录，不覆盖`data/perf/power-bench-2026-09-17.md`）的原始输出，第三批新增
  `reduced（批三真运行时动作，maxSubsteps=4）`一行的数字来源。

## 本批做的（要点，细节见各源文件顶注与`AppDelegate.swift`里`MARK: §5 节能模式`一段）

1. **`PowerLevel`新增`frozenHidden`**（插在`frozen`与`released`之间），节能模式「冻结并隐藏」落在
   这一档；批一二那三条（锁屏/显示器休眠/会话切换）按原样留在`frozen`，没有顺带升级
   （不在本批任务范围内，避免给已测试过的批一行为引入风险）。
2. **`PowerGovernor.State`新增**：六个「逐项开关」（`noBalloonsSavingEnabled`等，默认true=
   逐位不变）、§2骨架（`fullscreenCovered`/`fullscreenSavingEnabled`，前者恒为false、未接线）、
   §5三个触发（`energySavingManual`/`Battery`/`LowPower`）加`energySavingBehaviorLevel`。
3. **`FullscreenPauseEvaluator`**（新类型，`PowerGovernor.swift`）：§2判据的纯值实现，按批一
   「新增待办一」的结论——`allowedBounds`用`frame`，判据加「气球质心不在菜单栏/Dock留白内」
   兜底、前方层气球例外。**只实现判据，不接运行时探测**（`AppDelegate`里`fullscreenCovered`
   恒为false）：真实探测需要遍历`NSScreen`与实时窗口/气球位置，机器锁屏无法验证渲染层面的
   正确性，为了不引入一段验证不了的运行时路径，留给下一批接线，设置项与判据骨架已经就绪。
4. **`reduced`档真运行时动作**：物理侧用真实`elapsed`（不像`idle`那样喂固定小dt/慢动作——
   `reduced`必须保持真实时间流逝），把`maxSubsteps`封顶在4（`PhysicsWorld.step`的新参数，
   决策196/决策188给核心轨的建议hunk），避免外层Hz降低、`delta`变大时子步数按比例升高
   （批一记的根因）。演算Hz/渲染fps/捕获Hz都改读`AppSettings`新字段（默认20/15/10）。
5. **热压力三个参数从写死改成设置驱动**：`SettingsStore.powerPolicy`按
   `powerSavingThermal*`三个字段组装`PowerPolicy`，每次设置变更都重新回填。
6. **节能模式「降低速率」三项附带降级**（关光照/降细分/固定扫掠），每项默认关：
   - 关光照：与既有`lightingEnabled`的门控相与（`applyLightingSettings`），不新建渲染路径。
   - 降细分：`BalloonRenderer.setSubdivisionLevel(_:)`重建全部已注册资产的网格（复用
     `register(asset:)`），2降到1。
   - 固定扫掠：直接改`PhysicsWorld.membraneIterations`（`BalloonCore`公开的`static var`，
     从`BalloonSpace`改不需要碰`BalloonCore`任何文件），4降到2（决策95的安全下限）。
7. **`released`恢复**（§7第1点）：`teardownWorldForRelease()`（落盘一份`saveWorldState()`
   →`layers.teardown()`→换新`PhysicsWorld`→重发`registerMesh`）与
   `reconfigureWorldAfterRelease()`（`layers.rebuild`→复用`startupBalloonCommands()`+
   `deferredStartupCommands`延迟出生机制，与应用真正启动时同一条路径）。触发条件用
   `decision.level >= .frozen`/`< .frozen`而不是`>= / < .released`，避免"released退到frozen但
   仍锁屏"这种中间态里出现一次没有意义的重建（见`reevaluatePower()`注释）。
8. **菜单栏两项**：`systemActionItems()`里加「节能模式」（镜像`energySavingModeManualEnabled`）
   与「使用电池时启用节能模式」（镜像`energySavingModeOnBatteryEnabled`，两处文案改成完全
   同名，方案§6理由4写的是"镜像同名勾选"）。
9. **「使用电池时自动启用」的电源查询**：`IOPSCopyPowerSourcesInfo`等IOKit只读API，5秒轮询
   写入缓存（`isOnBatteryPowerCached`），`reevaluatePower()`只读缓存——电源状态没有公开的
   "变了"通知，轮询是唯一选择；低电量模式不轮询，直接读`ProcessInfo.isLowPowerModeEnabled`
   （`frameTick()`已经在高频调用`reevaluatePower()`，另加`NSProcessInfoPowerStateDidChange`
   通知在被冻结时也能立刻反应）。

## 已知缺口 / 留给下一批或需求方复核

- §2全屏判据只有骨架，没有真实运行时探测（见上第3点）。
- `released`恢复没有独立的AppDelegate级集成测试——`teardownWorldForRelease`/
  `reconfigureWorldAfterRelease`是`private`方法，且依赖`SettingsStore.shared`/
  `WorldPersistence.shared`两个进程级单例，直接实例化`AppDelegate`测试会污染真实用户配置，
  这个仓库至今也没有任何测试这样做过。改为在`PersistenceAndIPCTests.swift`里逐字复刻
  `startupBalloonCommands()`的两条分支（`resetCountOnLaunch`真假各一次），核对它依赖的
  `WorldPersistence.restoreCommands`与设置字段行为正确——这是policy层面的验证，不是端到端集成
  验证，光锁屏也没有别的路能走。
- 「降低速率」三项附带降级的**视觉效果**（光照真的变暗了吗、细分真的变粗糙了吗）没有也不能
  肉眼验证，只验证了编译与状态机去抖逻辑正确。
- `applyRateSpecificActions`按"档位是否变了"去抖：`reduced`档内部三个可配Hz数字变化时，
  `settingsChanged()`里强制重置`appliedLevel`来补救（见该方法注释），这是一个务实的修补，
  不是最干净的设计——更彻底的做法是把"目标值"也纳入去抖判据，本批没有为此重构。
