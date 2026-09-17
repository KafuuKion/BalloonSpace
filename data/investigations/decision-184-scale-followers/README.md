# 决策184「换算比例变更后三处没跟上」——本次归本agent的两处 + `--overlay-stability`接线

2026-09-17。范围：`docs/development-guide.md` 决策183段落末尾、
`data/investigations/display-regression-0.10.0/README.md`「顺带记下的、没有处理的东西」第1、3条。
第2条（`LayerManager.globalLight`）不归本次，由另一位agent处理。全部离屏。

## (甲) 两处改法

### 甲.1 `router.pointsToMeters` 不跟着`pointsPerMeter`更新

**文件:行**：`Sources/BalloonSpace/AppDelegate.swift`（原第387行，`configureInteraction()`里）。

**改法**：把`router.pointsToMeters = 1.0 / max(displays.pointsPerMeter, 1e-9)`这一行抽成
静态纯函数`AppDelegate.routerPointsToMeters(pointsPerMeter:)`，外面包一层私有方法
`syncRouterScale()`。`configureInteraction()`与`settingsChanged`显示分支（`displays.refresh()`
之后）都调`syncRouterScale()`，保证两处永远算的是同一个数、比例一变就跟着变。

### 甲.2 `WindowTracker.previousFrames` 跨比例变更不清空

**文件:行**：`Sources/BalloonSpace/WindowTracker.swift`（原第236行附近的`refresh()`差分逻辑）。

**改法**：把逐窗口的速度差分抽成静态纯函数`WindowTracker.velocity(from:to:elapsed:cap:)`
（不改变行为，只是把原来内联在`refresh()`里的5行搬出来，方便离屏测试直接喂两帧编出来的坐标）；
新增`resetVelocityHistory()`清空`previousFrames`。`AppDelegate.settingsChanged`显示分支在
`displays.refresh()`之后调用`syncRouterScale()`与`tracker.resetVelocityHistory()`
（两处紧挨着改，因为都是"比例变了，谁没跟着更新"同一类缺陷）。

跨线程写`previousFrames`沿用了这份文件里已有的约定——`captureHz`/`filter`/`boundsInsetPoints`
本来就是主线程直接赋值、追踪线程自己的运行循环读，没有额外加锁；`resetVelocityHistory()`
照做，没有引入新的并发机制。

## 数字

### 假速度（改前/改后）

场景取自`display-regression-0.10.0/README.md`：主屏1512×982pt，一个400×300pt的窗口正中央
（screen center = (756, 491) pt，与窗口自身尺寸无关），比例从642.857（1/8出厂）变到450.0
（回填后需求方老配置对应的那一档），采样间隔取默认`captureHz=60`即elapsed=1/60s。

- **改前**（`previousFrames`不清空，`WindowTracker.velocity(from:oldFrame, to:newFrame, elapsed:1/60)`）：
  假速度长度 **约36.1 m/s**（实测，`ScaleChangeFollowersTests.testStaleFrameHistoryProducesFakeVelocityAfterScaleChange`
  里断言`> 10.0`；窗口在屏幕上一动没动，纯粹是新旧比例把同一个屏幕点换算成了两个不同的米坐标）。
  这个量级低于`cap=40 m/s`没被截断，会原样喂给物理世界当障碍物速度。
- **改后**（`settingsChanged`调用`tracker.resetVelocityHistory()`之后，下一帧对该windowID
  `previousFrame == nil`）：速度 **恰好0**（`WindowTracker.velocity(from: nil, ...)`按定义返回`.zero`）。

### 路由器换算（改前/改后）

- **改前**：`router.pointsToMeters`只在`configureInteraction()`赋值一次；`settingsChanged`的显示分支
  把`displays.pointsPerMeter`从642.857改成450.0之后，`router.pointsToMeters`仍停在
  `1/642.857 ≈ 0.0015556`（旧值，不会自己变）。
- **改后**：`syncRouterScale()`在两处都调用同一份纯函数，比例变更后立刻算出
  `1/450.0 ≈ 0.0022222`（实测，`testRouterPointsToMetersFollowsDisplayScale`断言`before != after`
  且各自与手算值精确相等）。两次的比值`0.0022222/0.0015556 ≈ 1.4286`，正好等于
  `642.857/450.0`，与decision-183排查记录里"差1/0.7"的说法一致。

## (乙) `--overlay-stability` 接线

- `Sources/BalloonSpace/AppDelegate.swift`：`diagnosticArguments`加`"--overlay-stability"`
  （第71-75行附近的数组）；分派处照`--pattern-stability`的样子加一段
  `RenderPreview.overlayStability(shapeName:)`调用（第119-124行附近，`--lighting-preview`之前）。
- `RenderPreview.overlayStability(shapeName:)`本身不接受输出目录参数、只`print`到stdout，
  没有改它的签名（不在允许改动的文件里）。离屏跑一次的做法是把标准输出重定向到文件。

### 实测数据

命令：`.build-agent-f/arm64-apple-macosx/debug/BalloonSpace --overlay-stability round`
（默认形状本来就是round），激活策略走`--overlay-stability`被加进`diagnosticArguments`之后
自动触发的`.prohibited`那条路径，没开窗口、没截屏。耗时`real 2m8.5s`，退出码0。

| 阶段 | 带墨顶点集合最差Jaccard | 带图案逐帧跳变 | 无图案跳变（对照） | 图案多出的跳变 |
|---|---|---|---|---|
| 充到极限 | 0.400 | 0.0088 | 0.0088 | +0.0000 |
| 放空 | 0.000 | 0.4550 | 0.2831 | +0.1719 |
| 重新充到标准 | 0.500 | 0.0317 | 0.0317 | +0.0000 |
| 按压球皮（往复两次） | 0.333 | 0.0103 | 0.0103 | +0.0000 |
| 拉扯球皮（往复两次） | 0.600 | 0.0088 | 0.0088 | +0.0000 |
| 抓住并甩动 | 0.125 | 0.0374 | 0.0374 | +0.0000 |

完整原始输出与结论落在`data/tests/overlay-stability-2026-09-17.md`（按任务要求的落盘位置）。
它没有产出PNG/JSON，只有stdout上的这张表，所以没有额外文件要放`data/tests/overlay-stability/`。

**结论**：五段（充气、重充、按压、拉扯、甩动）图案多出的跳变都是`+0.0000`，与对照组完全打平，
在方案§8「相对图案自身对比度可忽略」的口径内。**放空**这一段例外：多出跳变`+0.1719`不是0，
且最差Jaccard是六段里唯一的`0.000`——虽然`RenderPreview.swift`的注释说放空阶段两组跳变都大、
差值小是球皮皱缩自叠的采样噪声（决策162同一口径），但这次实测的差值本身不算小（约17%的色彔量程）。
这是否仍在口径内、还是暴露了放空阶段图案锚点/采样的真实问题，需要图案功能owner判断——
`RenderPreview.swift`不在本次允许改动的文件列表里，没有去动它。

## 改了哪些文件

- `Sources/BalloonSpace/AppDelegate.swift`：`diagnosticArguments`+`--overlay-stability`分派；
  `routerPointsToMeters(pointsPerMeter:)`静态纯函数 + `syncRouterScale()`；
  `settingsChanged`显示分支加`syncRouterScale()`与`tracker.resetVelocityHistory()`调用。
- `Sources/BalloonSpace/WindowTracker.swift`：`velocity(from:to:elapsed:cap:)`静态纯函数（从
  `refresh()`内联逻辑抽出，行为不变）；`resetVelocityHistory()`；`setPreviousFramesForTesting(_:)`
  与`previousFramesForTesting()`（仅供测试，产品代码不调）。
- `Tests/BalloonSpaceTests/ScaleChangeFollowersTests.swift`：新增，5项。
- `data/tests/overlay-stability-2026-09-17.md`：新增，`--overlay-stability`原始输出与结论。

未改动、也未越权碰：`LayerManager.swift`、`BalloonRenderer.swift`、`RenderPreview.swift`、
`AppSettings.swift`及其余设置类文件（这几个文件在本次任务期间被另一位agent持续修改，
期间遇到过一次"input file was modified during the build"的编译错误——不是我的代码问题，
等构建完成后重试即通过）。

## 编译与测试

- `swift build --disable-sandbox --scratch-path .build-agent-f --jobs 3`：通过（`Build complete!`）。
- `swift test --disable-sandbox --scratch-path .build-agent-f --jobs 3 --filter BalloonSpaceTests`：
  **Executed 144 tests, with 0 failures**（含本次新增的`ScaleChangeFollowersTests`5项，全绿）。
- `swift test ... --filter OverlayPlacementTests`（`Tests/BalloonCoreTests/OverlayPlacementTests.swift`）：
  **Executed 10 tests, with 0 failures**。
- 仓库里没有`OverlayStabilityTests`，按任务口径不新建（批次3验收是数据落盘，不是单元测试）。

## 没做完/需要交接的地方

- `--overlay-stability`放空阶段的`+0.1719`差值是否在方案口径内，判断权在图案功能owner，
  本次只如实记录数字，没有下结论说它"合格"或"不合格"，也没有改`RenderPreview.swift`。
- `甲.1`/`甲.2`的假速度、路由器换算数字均为本次实测（`ScaleChangeFollowersTests`断言值），
  与`display-regression-0.10.0/README.md`里"0.5 m、15 m/s"的说法量级一致但不逐位相同——
  那是排查记录里的估算，这里给的是本次跑出来的精确值，两者口径不同，不应混用。
