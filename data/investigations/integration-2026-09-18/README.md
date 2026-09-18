# 四个 worktree 分支合进 main（2026-09-18 集成）

编排者派工：把四个基于 `d738a09` 的分支按顺序合进 main（HEAD `8b4abc5`，主工作树六条轨
`b3d52f2..9092fa7` 加文档提交），每合一个验证一次并单独提交；四个都合完后落两处遗留 hunk，
最后做一次整体全量 `swift test`。全程不开窗口、不跑 `scripts/build_app.sh`（需求方正在用
`build/BalloonSpaceDev.app`），不 push、不 rebase。

构建口径：所有 swift 命令带
`--disable-sandbox --scratch-path .build-merge --jobs 6`。
参考对照 A 到 E 口径：`scripts/dev/amalgamate.py --harness scripts/dev/harness_main.swift`
→ `swiftc -O` → `./kernel A B C D E --time`，JSON 去掉 `elapsedSeconds` 后按
`json.dumps(sort_keys=True, separators=(",",":"))` 规范化算 md5，基线
`data/tests/swift-reference-run-2026-09-17.json` 同口径为
`5f3d81379cfd2a76207b7d702f27de96`；另跑 `compare_reference.py` 看 68 项容差。
本次四次合并加一次落 hunk **每次都是从主工作树当前的 `Sources/BalloonCore` 直接合并**
（主工作树干净，另一位 agent 在独立 worktree 上，不需要 `git archive` 隔离快照）。

## 一、四次合并（按顺序，各一条提交）

| # | 分支 | 提交 | 冲突 | 套件（执行/失败） | A 到 E md5 |
|---|---|---|---|---|---|
| 1 | `worktree-agent-a1eb7ab29a2629420`（b35b171）热压力改温度 | `f3d923b` | 无 | 100 / 0 | `5f3d8137…` 逐位同 |
| 2 | `worktree-agent-a193d17733f479c7e`（18fd539）耳朵吸入 | `7b52ffc` | 无（自动合并后逐处核对） | 30 / 0 | 同上 |
| 3 | `worktree-agent-aefed3c70671339f5`（1d660cb）点击与挤压 | `5c33c1f` | `AppDelegate.swift` 2 处 | 60 / 0 | 同上 |
| 4 | `worktree-agent-aec6f1cba30048d7f`（f55aa21）四项菜单 | `2f6ddf6` | 4 个文件 10 处 | 77 / 0 | 同上 |

每次合并都跑了 `swift build`（EXIT 0）与 `compare_reference.py`（`failures=0`，68 项全过）。

### 1. 热压力判据改温度数值（零冲突）

`AppDelegate`／`Localization`／`PowerGovernor` 三方自动合并，与主线六条轨没有重叠改动。
核对了三处接线仍在：`thermalMonitor = ThermalPressureMonitor(temperatureSource: HIDTemperatureSource.shared)`、
`checkThermalPressure` 的 5 秒轮询、`SettingsStore.powerPolicy` 多带的 `thermalThresholdCelsius`。

套件：`ThermalPressureMonitorTests` 22、`DieSensorNameFilterTests` 3、`PowerGovernorTests` 32、
`SettingsTests` 43 = **100 执行 0 失败**，0.11 秒。与分支 README 第六节的 100/0 逐项吻合。
本轨没动 `Sources/BalloonCore`，A 到 E 本就不该变，实测确认不变。

### 2. bunny 耳朵吸入放气球（自动合并，但这是风险最高的一次）

`ContactSolver.swift` 与 `PhysicsWorld.swift` 文本层面自动合并、没有冲突标记，
但**两条修法落在同一个函数**（`ContactSolver.project` 的候选循环），所以逐处核对了一遍：

- notes 轨（`d8062b5`）的连续碰撞在 `isSelf` 那一支（`signedSelfSide` 定向、带符号距离）；
  耳朵轨的一致侧判定在 `else if side >= 0` 与 `else` 两支（`wrappedEscape`）。两者**分支互斥**。
- `collectIntrusions` 预扫只统计 `vertexBalloon != edgeBalloon` 的候选，碰不到自碰撞那一路。
- 子步开头的逐球复位一行现在同时清 notes 的 `penFade` 与耳朵轨的 `intrusions`／`wrappedPairs`
  （`git diff` 对分支侧唯一的三行「删除」就是被 notes 轨取代的这两处，没有丢东西）。
- `PhysicsWorld` 侧只多了候选丙（`earFixMode == "c"`／`"ac"`）那段，默认永不执行。

套件：`AssetRuntimeTests` 2（260.2 s）、`ContactTests` 4（0.3）、`EarCaptureTests` 3（42.8）、
`FoldThroughTests` 2（14.5）、`SpawnFitTests` 6（12.1）、`SurfaceForceTests` 13（65.1）
= **30 执行 0 失败**，395.0 秒。`FoldThroughTests`（notes 轨守门）与 `EarCaptureTests`（耳朵轨守门）
同时绿，是「两条修法并存」的直接证据。

### 3. 点击穿透与挤压延迟（`AppDelegate.swift` 两处冲突）

1. **字段声明区**。本分支基线上是 `pendingQuietWake`；退避轨已把它换成 `QuietWakeLatch`
   加 `physicsWakeSignal`（唤醒要参与档位求值、还要打断物理线程那一觉），本分支则在同一处
   新增 `pendingObstacleDiscontinuity`。解法：保留退避轨的闩与信号量，把
   `pendingObstacleDiscontinuity` 追加在后面；它注释里对已不存在的 `pendingQuietWake` 的引用
   改写成「与上面那个唤醒闩同一条约定」，并在括号里注明这是合并时改的。
2. **物理线程取状态**。`forcedWake` 用 `quietWakeLatch.consume()`，紧跟本分支的
   `discontinuity` 取用与清零，两者在同一把 `lock` 的同一个临界区里。

`LayerManager`／`PhysicsWorld`／`InputRouter` 自动合并，核对 `clickThroughFlags`、
`balloonLayer(at:)`／`capturesRegardlessOfHit`、`clampContactTransport`、
`isInFrameDisplacementClampScope` 均在；决策181 的作用域仍是
`(retreat.isRetreated && speedLimitRemaining > 0) || normalLayerEntryRemaining > 0`，一个字符没动。

套件：`ClickFlickerTests` 5、`ClickThroughLayerTests` 9、`FrameDisplacementCapTests` 12（545.6 s）、
`QuietMotionDetectorTests` 13、`QuietWakeLatchTests` 6、`ScaleChangeFollowersTests` 5、
`WindowFrameInterpolationTests` 10 = **60 执行 0 失败**，546.9 秒。
退避轨的 `QuietWakeLatch` 与本轨改过判据的 `QuietMotionDetector` 同时绿。

### 4. 四项菜单变更（4 个文件 10 处冲突）

全部是「退避轨的存档字段 × 菜单轨的新字段」，两边并存。两处需要定口径的：

1. `PhysicsWorld.apply` 的 `setLayer`：`b.layerIsExplicit = sticky && (layer != .normal)`。
   **只有 `sticky` 才算显式摆放**——「仅移动一次」本来就该被退避的返回判据收回去，
   存成显式层级会让它重启之后永远留在那一层，正是退避轨这个字段要治的毛病。
   `!sticky` 那一支照菜单轨登记 `forceRetreat(manualOnce: true)`，并按其余几处 `forceRetreat`
   的同一口径补 `retreatEnteredTick = tick`（诊断量）。
2. `spawnBalloon` 里「存档恢复的非普通层要带一份可返回的退避状态」那一段**不看 `retreatDisabled`**：
   `retreatDisabled` 关的是退避的四个**触发**原因，那一段挂的是**返回**路径。理由写进了代码注释。

其余：`RestoreState`／`BalloonInstance` 两个字段并列；`WorldCommand.restoreBalloon` 的容缺参数
按 `decor`、`layerIsExplicit`、`retreatDisabled` 排在最后；`SavedBalloon` 两个 `Optional` 并存，
`save`／`restoreCommands` 两头各传各的；测试文件两边新增用例全留，`restoreBalloon` 的模式匹配
由 10 个关联值改成 11 个（`PersistenceAndIPCTests` 4 处、`CustomGasTests` 3 处，纯连带修改）。

核对了 `retreatDisabled` 的四个拦截口都在：`recoverCollapsedBalloon`、出生装不下的观察窗口、
`applyCrowdingRetreat`（拥挤／遮盖／压扁三条）、`endFrame` 的挤压。

套件：`ContextMenuTests` 26、`MenuStructureTests` 5、`PersistenceAndIPCTests` 27、
`RetreatCoverageTests` 5、`RetreatRestoreTests` 8、`SpawnFitTests` 6 = **77 执行 0 失败**，59.1 秒。
`PersistenceAndIPCTests` 的 27 = 退避轨的层级归属 2 条与菜单轨的 IF-9 4 条同时在跑。

## 二、两处遗留 hunk（一条提交）

### (a) 光照轨的三处（`data/investigations/lighting-cpu-hang/README.md` 第三节原文）

1. `LayerManager` 属性区新增 `var powerLevel: PowerLevel = .full`，注释里写明**不要**加
   `didSet { invalidateFrameCache() }`（档位变化本身不改画面，加了会把 `idle` 档省下的提交还回去）。
2. 新增私有方法 `sampleWindowColours(displays:)`（矩形换算在主线程做完再交给采样器，
   顺手 `windowSampler.powerLevel = powerLevel`），并在 `render(_:displays:)` 的
   **「不提交相同帧」早退之前**调用它。原来采色写在渲染体里，世界静止时整帧逐位相同、早退生效，
   `sampleIfNeeded` 一次都调不到，于是 `colors` 永远空——而窗口配色恰恰是气球不动时才变。
3. 「窗口作为光源」那一段由**二选一**改成**叠加**：`var extra = globalLight(displays:)`，
   开了窗口取色再 `extra += windowSampler.lights(for:intensity:0.8)`。改前采不到颜色时
   （没权限、刚开启还没采到第一张）连全局光一起关掉，屏幕只会更暗，正是需求方说的「看不出效果」。
4. `AppDelegate.reevaluatePower()` 在 `applyRateSpecificActions(level:)` 之后加一行
   `layers.powerLevel = decision.level`。

### (b) notes 轨的整洁性 hunk（`data/investigations/notes-drag-intersection/README.md` §8）

按 README 的叮嘱用 `grep -n deformationBrake Sources/BalloonCore/PhysicsWorld.swift` 定位
（合并后是 1530 `applyGrabSpring` 与 1610 `applySurfaceForce`，与 README 记的 1413/1493 又漂了）：

- `SoftBalloon.deformationBrake` 恢复成**纯形变口径**，不再乘 `selfPenetrationFade`。
- `PhysicsWorld.applyGrabSpring` 里 `brake` 改成 `var`，其后显式
  `if ContactSolver.grabPenetrationFade { brake *= body.selfPenetrationFade }`。
- 连带效果（README §8 已写明并实测过）：`applySurfaceForce` 也调 `deformationBrake`，
  搬走之后**球皮外力不再吃这份衰减**。`SurfaceForceTests` 13 项与 A 到 E 都没有变化，
  与 README 记的「那些场景下系数恒为 1」一致。

### 验证

套件：`LightingTests` 15、`SameFrameSkipTests` 9、`FoldThroughTests` 2、`GrabAnchorTests` 3、
`SurfaceForceTests` 13、`DragBrakeOrientationTests` 2（顺带，它直接调 `deformationBrake`）
= **44 执行 0 失败**，190.2 秒。A 到 E md5 `5f3d81379cfd2a76207b7d702f27de96`，逐位不变，
`compare_reference` failures=0。

## 三、追加的第五个分支（编排者中途派工，排在两处 hunk 之后）

`worktree-agent-a0edadd2142083ef5`（51733a1，基于 `8b4abc5`）图案设置窗口六条缺陷修复，
提交 `47a55d7`，**零冲突**。`Localization.swift` 补的 `L("图案")`／`L("着色")` 与温度轨、菜单轨的
新键三方自动合并并存；`SettingsView.swift` 本轨把 620/520 抽成 `SettingsView.minimumWindowWidth/Height`
常量、给 `ValidatedDoubleField`／`ValidatedIntField`／`SliderWithField` 加了带默认值的
`fieldWidth`／`titleWidth`，温度轨新增的温度阈值输入框照旧走默认值、逐位不受影响。
本轨未碰 `Sources/BalloonCore` 与 `AppDelegate.swift`，所以 A 到 E 按构造不受影响
（落 hunk 之后与合完第五个分支之后各跑一次，md5 都是 `5f3d81379cfd2a76207b7d702f27de96`）。

套件：`OverlayEditorTests` 29、`PatternCanvasPreviewTests` 9、`PatternImageTests` 12、
`SettingsTests` 43、`ContextMenuTests` 26、`PersistenceAndIPCTests` 27 = **146 执行、1 失败**。

### 那一条失败：`PatternCanvasPreviewTests.testCanvasPreviewFollowsEverySlotParameter`

`PatternCanvasPreviewTests.swift:149`，「不透明度降下来，纯红像素应当变少」：
`XCTAssertLessThan failed: ("7884") is not less than ("7884")`。

**判定：分支自带，不是本次合并引入。** 证据两条，都是实测：

1. 合并后 `OverlayCanvasView.swift`／`SettingsTabs.swift`／`PatternCanvasPreviewTests.swift`
   与分支**逐位相同**（`git diff worktree-agent-a0edadd2142083ef5 -- <这三个文件>` 为空）。
2. 把分支 `51733a1` 单独 `git archive` 展开到隔离快照（scratchpad，独立 `.build`）重跑同一条用例，
   **失败的数字一模一样**（7884 不小于 7884），且主工作树里单跑也是同一个数（确定性失败，不是抖动）。

机理（读代码所得，**推测**，没有做进一步实验）：`inkPixels` 的匹配函数只看 RGB
（`r > 0.45 && g < 0.35 && b < 0.35`）、不看 alpha，而 0.35 不透明度的红画在透明底上时
`colorAt(x:y:)` 取回的仍是纯红，计数因此一位不变——判据看不见它想判的那个量。
这一条与位图是否 premultiplied 有关，可能在分支 agent 那次运行的环境下恰好成立
（其 README 记的是 `PatternCanvasPreviewTests` 9/0）。按派工要求**不修**。
