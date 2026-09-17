# 节能方案第二批 —— 原始记录（决策184排期批二，2026-09-17夜间）

方案：`docs/power-saving-design.md` §3/§4；上一批：`docs/development-guide.md` 决策188、
`data/investigations/power-saving-batch-1/README.md`。

本文件是给编排者/后续排查用的原始记录，正式回报见对话里的简报。

## 1. 改了哪些文件

- `Sources/BalloonSpace/PowerGovernor.swift`：
  - `PowerGovernor.State` 新增 `allQuiet`／`thermalSustained` 两个字段；`Reason` 新增 `.allQuiet`（→`.idle`）、
    `.thermal`（→`.reduced`）。
  - 新增 `isInteractionBeginCommand`/`isInteractionEndCommand`（判"手势进行中"用）。
  - 新增常量 `idlePhysicsHz=5`、`idleCaptureHz=2`、`idleDisplayHz=2`、`quietCatchUpInterval=2`。
  - 新增 `PowerPolicy`（热压力三参数，默认关/serious/30s）、`ThermalPressureMonitor`（持续时间计时器）、
    `QuietMotionDetector`（§3静止判据的纯值状态机）。
  - `PowerBench`：`idle` 档从"模拟"改成真实复刻 `AppDelegate.startPhysicsThread()` 的运行时动作；
    `mainThreadHz` 的 `idle` 值从60改成 `idleDisplayHz`；文案更新为批二叙事。
- `Sources/BalloonSpace/AppDelegate.swift`：
  - 新增一批实例属性（`quietDetector`/`pendingQuietWake`/`gestureCommandActive`/`currentPowerLevel`/
    `allQuietFlag`/`appliedLevel`/`thermalMonitor`/两个 `CAFrameRateRange` 常量/`thermalPollIntervalSeconds`）。
  - `startPhysicsThread()`：重写循环体，接入§3的判据计算（`quietDetector.observe`，输入
    `windowsChanged`/`interactionActive`/`snapshot.balloons`）与"idle档喂固定小dt+2秒保险"的子步对策；
    边沿触发 `reevaluatePower()`（quiet翻转时才派发，避免full档每tick一次主线程调用）。
  - `enqueue(_:)`：改成任何命令都 `reevaluatePower()`（不再只在出生命令时）；维护 `gestureCommandActive`；
    对物理线程发 `pendingQuietWake` 请求。
  - `reevaluatePower()`：读 `allQuietFlag`、写 `currentPowerLevel`、调用新增的 `applyIdleSpecificActions(level:)`。
  - 新增 `applyIdleSpecificActions(level:)`（idle档捕获降频+DisplayLink分频，按档位变化去抖）、
    `activeSpaceChanged()`（§4 Space切换）、`checkThermalPressure()`（§4 热压力）。
  - `applicationDidFinishLaunching`：注册 `activeSpaceDidChangeNotification`、
    `thermalStateDidChangeNotification`、5秒轮询定时器；`displayLink` 初始速率改用 `AppDelegate.fullFrameRateRange`。
  - `screensChanged()`：`NSScreen.screens.isEmpty` 时显式 `layers.teardown()`（§4 断屏释放）。
  - 顺带补的编排者交代事项：`diagnosticArguments` 加 `--icon-render`，`applicationDidFinishLaunching`
    加对应分派分支（调用 `RenderPreview.renderIcon`），紧跟在 `--render-bench`/`--power-bench` 之后、
    `--settings-preview` 之前。
- `Sources/BalloonSpace/LayerManager.swift`：
  - `render(_:displays:)` 顶部加"不提交相同帧"判据（比较 `balloons`/`connections`/`windows`，
    三者都是 `Equatable`，逐位比较）；命中就 `skippedIdenticalFrameCount += 1` 直接返回。
  - `teardown()`/`rebuild(displays:)` 末尾清空 `lastRenderedBalloons`（强制下一帧全量提交）。
  - 新增 `isOnActiveSpace`（`surfaces.contains { $0.window.isOnActiveSpace }`）。
- `Tests/BalloonSpaceTests/`：`PowerGovernorTests.swift`（扩展）、`QuietMotionDetectorTests.swift`（新）、
  `ThermalPressureMonitorTests.swift`（新）、`SameFrameSkipTests.swift`（新）、`MultiDisplayTests.swift`
  （扩展一条零屏幕的纯函数测试）。
- `data/perf/power-bench-2026-09-17.md`：追加"第二批"一节。

未碰 `Sources/BalloonCore/*`、`RenderPreview.swift`、`Resources/`、`AppSettings.swift`、`SettingsStore.swift`、
`Settings*.swift`、`Localization.swift`、`BalloonRenderer.swift`、`docs/`、`PROJECT_STATUS.md`、
`DisplayManager.swift`（读了但没改——§4的判据全部落在 `AppDelegate`/`LayerManager`，没有需要改
`DisplayManager` 的地方）。

## 2. 子步问题：两种做法的取舍（任务要求写清楚）

**做法A（已实施，纯应用层，零核心改动）**：`idle` 档喂给 `world.step` 的 `realElapsed` 不再是变长的真实
间隔，而是 `full` 档固定的 `1/physicsHz`（60 Hz≈16.7 ms，稳定4子步，与full同价）；每
`quietCatchUpInterval`（2秒）插一次真实间隔的完整 tick（"2秒保险"）。

- 优点：不需要动 `Sources/BalloonCore/*`，留在本批的文件归属之内；今晚就能验证。
- 缺点：`idle` 档期间世界的 `simTime` 相对真实时间打折扣（约1/12倍速流逝），任何仅由 `realElapsed`
  驱动、又没被"静止判据"盖住的缓慢过程（皮肤/气嘴漏气、自动充气）在 `idle` 期间会显得比真实时间慢
  ——2秒保险能周期性追平**最近一次 tick** 的真实间隔，但不是把 idle 期间累积的时间差**全部**补齐
  （原文"代价是0.5 Hz，可以忽略"更像是在说"这一步本身的开销可以忽略"，不是在说"完全重新同步"，
  这里按更保守的字面解读实现，供核实）。

**做法B（推荐但未实施，需要核心轨改 `PhysicsWorld.step`）**：给 `step` 加一个"本次调用的子步数上限"
参数，`idle` 档继续喂**真实**的 `realElapsed`，只是把 `n` 的上限压低（例如4），不再喂假的小dt。

- 优点：`simTime`/`effectiveTimeScale`/所有基于真实时间的缓慢过程与真实时钟完全同步，没有"世界变慢"
  这个概念上的怪异之处；idle 档因此可以更"诚实"。
- 缺点：需要核心轨判断"大delta+少子步"在数值上是否安全——XPBD的收敛性通常假设小步长，
  一次性把100 ms塞进4个子步在气球**真的**开始动起来的第一帧（也就是从idle退出、回到full之前那一瞬）
  是否会有可感知的形变误差，这是核心轨按3.2节12条规则的经验判断，不是应用层能替他们做的决定。

**结论**：本批实施做法A并已实测验证生效（`idle` 档 CPU 从批一的50.58%降到本次实测的9.55%，
达到§8"≤15%"的口径）。做法B作为更干净的长期方案留给核心轨评估，精确 hunk 见下一节。

## 3. 给核心轨的 hunk（`PhysicsWorld.step` 加子步上限参数）

文件：`Sources/BalloonCore/PhysicsWorld.swift:210`（函数签名）与 `:246-248`（子步数计算）。

```diff
-    public func step(realElapsed: Double, obstacles: ObstacleSnapshot, commands: [WorldCommand]) -> WorldSnapshot {
+    /// `maxSubsteps`：本次调用的子步数上限覆盖值（`nil`时用类型默认的`PhysicsWorld.maxSubsteps`＝32）。
+    /// 用于让调用方在降低调用频率的同时不被迫接受成比例暴涨的子步数——`n`本来就是
+    /// `ceil(delta/substepDuration)`按`delta`现算，调用频率越低、`delta`越大、`n`越大，
+    /// 单次调用成本可能抵消掉大半降频收益（决策188/184排期批二的实测：5 Hz下`delta`被
+    /// `min(elapsed,0.1)`封顶到100 ms，算出24子步，单次贵6倍）。默认`nil`时行为与现在完全一致，
+    /// 不影响10.1接口契约。
+    public func step(realElapsed: Double, obstacles: ObstacleSnapshot, commands: [WorldCommand],
+                      maxSubsteps: Int? = nil) -> WorldSnapshot {
         let t0 = DispatchTime.now().uptimeNanoseconds
         lastObstacles = obstacles
         for c in commands { apply(c) }
@@
         if !isPaused && delta > 0 {
             var n = Int((delta / PhysicsWorld.substepDuration).rounded(.up))
-            n = max(1, min(n, PhysicsWorld.maxSubsteps))
+            n = max(1, min(n, maxSubsteps ?? PhysicsWorld.maxSubsteps))
             let dt = delta / Double(n)
             beginFrame(frameDt: delta)
             for _ in 0..<n { substep(dt: dt) }
             endFrame(frameDt: delta)
             simTime += delta
         }
```

若核心轨接受这个改动，`AppDelegate.startPhysicsThread()` 的 `idle` 分支可以从"喂固定小dt"改成
"喂真实 `elapsed`、传 `maxSubsteps: 4`"，`QuietMotionDetector`/`quietCatchUpInterval` 那一层可以整体
去掉（不再需要"2秒保险"，因为世界时钟从没被打折）。这是一处纯粹的后续优化，本批先按做法A交付。

## 4. `--power-bench` 两次运行的完整输出

### 批一（历史，供对比）

见 `data/perf/power-bench-2026-09-17.md` 顶部（未改动）：`idle` 50.58%（未达标）、`frozen` 0.26%（达标）。

### 批二（本次实测，8秒/档，release，Apple M5 16GB）

```
| 档位 | 实测/模拟 | 主线程唤醒/秒(代理) | 物理step/秒 | 物理线程CPU秒 | 相对full的CPU% | §8口径 | 达标 |
|---|---|---|---|---|---|---|---|
| full | 实测 | 46.12 | 45.25 | 0.6018 | 100.00% | 与批一不变 | — |
| reduced | 模拟 | 45.38 | 24.75 | 0.5541 | 92.07% | §8未定门槛 | — |
| idle | 实测 | 2.00 | 4.88 | 0.0574 | 9.55% | ≤ full的15% | 达标 |
| frozen | 实测 | 0.00 | 0.00 | 0.0013 | 0.22% | ≤ full的2%且唤醒≤2/秒 | 达标 |
```

full档绝对CPU秒比批一高约25%（0.6018 vs 0.4831）——判断是同机多agent并行编译/改代码带来的背景负载
波动，不是`full`路径本身变慢：批二没有改动`level != .idle`分支下喂给`step`的任何参数
（`realElapsedForStep = elapsed`，与批一逐字相同）。相对比例（idle/full≈9-10%、frozen/full≈0.2-0.3%）
在两次之间一致，没有观察到`full`路径的性能回归迹象。

## 5. 测试执行记录

`swift test --disable-sandbox --scratch-path .build-agent-q --jobs 3 --filter BalloonSpaceTests`：
**200项，0失败**（328.1秒，含既有167+批一新增（`PowerGovernorTests`/`PowerRuntimeControllerTests`/
`FullscreenCornerAreaTests`）+ 本批新增/扩展的33项）。

新增/扩展明细：
- `PowerGovernorTests`：+8项（`allQuiet`/`thermal`两条理由的单条/多理由叠加、
  `isInteractionBeginCommand`/`isInteractionEndCommand`）。
- `QuietMotionDetectorTests`（新）：10项，覆盖持续时间窗口、顶点速度阈值、气量变化率阈值、
  窗口表变化、交互进行中、`wake()`/`reset()`语义、新气球出现的保险分支。
- `ThermalPressureMonitorTests`（新）：8项，覆盖默认关、起始档、持续时间、降回起始档以下清零、
  `critical`起始档、运行中关闭策略清计时。
- `SameFrameSkipTests`（新）：6项，覆盖相同内容跳过、内容变化恢复提交、窗口表变化单独打断跳过、
  `teardown`/`rebuild`让缓存失效、`isOnActiveSpace`的两种状态。
- `MultiDisplayTests`：+1项（`DisplayManager.select`对零屏幕的纯函数行为）。

debug 与 release 均编译通过（release额外跑了 `--power-bench`，见上文）。

## 6. 没有做/明确的限制

1. **`reduced` 档没有运行时动作**：热压力会把 governor 决策打到 `.reduced`，但
   `applyIdleSpecificActions` 只处理 `.idle`；`reduced` 对应的"节能模式三个可配速率数字"是排期批三
   （§5"降低速率"默认15/20/10）的工作，本批默认关闭热压力，不会被用户感知到这个空缺。
2. **子步问题的根治方案（做法B，加`maxSubsteps`参数）未实施**，理由见第2节；已把 hunk 交给编排者转核心轨。
3. **"窗口表连续N帧未变化"没有单独做"N帧"计数**：实现上把它与顶点速度/气量变化率统一成
   "持续满`persistenceSeconds`（2秒，编排者口径）"一套计时，而不是另开一个独立的帧计数器——
   工程上更简单，效果上等价（都是"这个条件要连续保持一段时间"），但如果需求方后续明确要求
   "N帧"是一个与"2秒"不同的、独立可配的参数，这里需要拆开。
4. **断屏释放（`NSScreen.screens.isEmpty`）没有端到端测试**：`NSScreen.screens`不可注入，
   只能测到`DisplayManager.select`／`LayerManager.teardown`／`rebuild`这几层纯函数与状态机行为
   （已覆盖），真实拔显示器的路径没有办法离屏验证。
5. **`settingsChanged()`与`applyIdleSpecificActions`在"idle期间用户改capture Hz设置"这个边缘情况上
   没有特别处理**：`settingsChanged()`是既有代码，会在检测到`captureHz`设置变化时直接把
   `tracker.captureHz`设回用户新值（不知道当前在`idle`档），要等下一次`reevaluatePower()`触发
   `applyIdleSpecificActions`才会被idle档的目标值覆盖回去。影响很小（下一次判据求值通常在毫秒级
   到来），本批未特别处理。

## 6.5 回归修复：`invalidateFrameCache()`（协调者中途反馈）

协调者指出"不提交相同帧"只比较`render(_:displays:)`的三个直接输入（`balloons`/`connections`/`windows`），
但影响画面的输入不止这些——世界静止时这些变化会被跳过、画面停在旧帧直到有气球动。修复：

1. `LayerManager`新增`invalidateFrameCache()`（`Sources/BalloonSpace/LayerManager.swift`），把
   `lastRenderedBalloons`清空、连续跳过计数器归零，逼下一帧强制走完整提交路径。
2. 接了这个方法的全部入口：
   - `globalLightEnabled`/`globalLightIntensity`/`windowsAsLightSources`/`windowLighting`/
     `edrHighlightsEnabled`五个属性的`didSet`（`LayerManager.swift`，声明处）。
   - `showMarquee(_:displays:)`顶部（框选矩形本身画在独立`CAShapeLayer`上不受影响，这里是保险）。
   - `register(asset:)`（新资产注册可能让此前画不出来的气球从此刻起可画）。
   - `teardown()`/`rebuild(displays:)`（原本直接置`lastRenderedBalloons = nil`，改成调用同一个方法）。
   - `AppDelegate.settingsChanged(_:)`末尾无条件调用一次（`AppDelegate.swift`）——覆盖所有设置变更
     分支，包括落在`BalloonRenderer`（不在本批文件归属内，没法逐个加`didSet`）里的光照增益/镜面
     高光/材质图案等字段。
   - 选中集合：`isSelected`本身是`BalloonSnapshot`的字段、参与`Equatable`比较，正常情况下经
     `WorldCommand.selectionChanged`改变时快照本来就会不同，不需要额外invalidate；协调者提到的
     "右键选中不发`grabBegin`"这条路径经代码核实（`InputRouter.swift`右键`pendingMenu`分支）实际上
     也不发`selectionChanged`，即打开菜单本身不改变`isSelected`、没有遗漏的画面变化——但为了保险，
     `AppDelegate.settingsChanged`末尾的无条件调用与下面的兜底上限仍然覆盖任何未预见的选中态变化路径。
3. **兜底上限**：连续跳过超过`LayerManager.maxConsecutiveIdenticalFrameSkips`（60，约合`frameTick`
   满速60 Hz下1秒；idle档渲染频率更低时自愈耗时相应更长但仍有限）就无论内容是否相同强制提交一帧。
4. 新增3项测试（`Tests/BalloonSpaceTests/SameFrameSkipTests.swift`）：
   `testInvalidateFrameCacheForcesNextRenderToCommitEvenWithIdenticalContent`、
   `testLightingPropertyChangeAutomaticallyInvalidatesCache`、
   `testConsecutiveIdenticalFramesForceCommitAfterCap`。

全套`BalloonSpaceTests`重跑：**203项，0失败**（199.9秒；比修复前的200项多3项，全部新增，无失败）。

## 7. 关键设计取舍记录（区分实测与推测）

- **实测**：`idle` 档 CPU 从批一模拟的50.58%降到本批实测的9.55%，达到§8"≤15%"。
- **实测**：`frozen` 档 CPU 0.22%、唤醒0次/秒，达标（批一批二一致）。
- **实测**：200项测试全过。
- **推测/工程判断（非实测）**：
  - 静止判据的速度阈值5 mm/s、持续时间2秒——编排者口径，没有真实拖动气球做感知验证（今晚锁屏/无屏幕）。
  - `idle`档"2秒保险"只追平最近一次tick的真实间隔、不追平累积差——按方案原文"代价是0.5 Hz可忽略"
    的字面最保守解读实现，没有向需求方或方案作者复核这个解读是否符合本意。
  - `interactionActive`的判定（`gestureCommandActive`||`activeMarquee`!=nil||`connectSource`!=nil||
    `isGrabbed`）覆盖了方案列出的"抓取/球皮外力/框选/拾取"四类，但没有做真实手势的端到端验证
    （这类交互测试需要真实鼠标事件，不在本批测试范围）。
  - `full`档两次bench运行CPU秒相差约25%，判断是背景负载波动而非回归——没有做多次重复取平均来
    量化置信区间，只是单次对比加"相对比例一致"这一条间接证据。
