# 0.10.0 显示回归（「一只气球都看不到」）排查记录

2026-09-17。范围：查清机理、重做决策179、补一条回归测试。全部离屏，不开 NSWindow、不读真实
`NSScreen`、不截屏、不调 `nextDrawable`。

## 结论

**真因在配置迁移，不在多屏路径。**

`SettingsStore.load`（`Sources/BalloonSpace/SettingsStore.swift:38`）是
`migrate(...).clamped()`。`migrate` 在 `schemaVersion < 2` 时把「默认气球大小」置成哨兵值 0
（`SettingsStore.swift:57`），让启动时的 `backfillDefaultBalloonSize` 按当前主屏重新回填；
而紧接着的 `clamped()` 无条件把它夹到下限 0.1（改前 `AppSettings.swift:521`）。于是
`AppDelegate.backfillDefaultBalloonSize` 的「`<= 0` 才回填」判据，对**任何已经存在
settings.json 的用户**永远不成立，「默认气球大小」被钉死在 **0.1 %**。

0.9.0 / 0.10.1 启动时不调 `applyDisplayScale()`，`displayScale` 一直是出厂的 1/8，这个 0.1 %
是死的，看不出来。0.10.0 把 `applyDisplayScale()` 加到启动路径上（决策179），0.1 % 当场被换算成
`displayScale = 9.6457e-4`、`pointsPerMeter = 4.96`，**一只标准 round 球在屏幕上只有 1.5 点宽**，
允许区域 304.8 m × 197.9 m。归属、区域、表面全部正确，所以原有的 24 条判据一条都不报。

同一条链也解释了长期未破的那条：0.9.0 下「关掉『仅在主显示器上运行』后气球全消失、只能重开应用」——
`settingsChanged` 里调 `applyDisplayScale()` 是 0.9.0 里**唯一**会把 0.1 % 换算出来的地方，
而重开应用时启动路径不调它，比例回到 1/8，气球就又回来了。

## 数字

### 老配置读出来的「默认气球大小」（走真实 `SettingsStore`，`raw/probe-legacy-settings.txt`）

| 配置来源 | 读到的 percent | 回填判据 `<= 0` |
|---|---|---|
| 全新安装（无 settings.json） | 0.0000 | 成立（会回填） |
| 老配置（`{"schemaVersion":1}`，无该键） | **0.1000** | **不成立，永远不回填** |
| 已被钉住（文件里就是 0.1） | **0.1000** | **不成立，永远不回填** |

主屏 1512 点 / 294 mm：baseline = 12.9592 %，出厂值 = 9.0714 %。

| percent | displayScale | pointsPerMeter | 气球屏幕宽 | 区域宽 |
|---|---|---|---|---|
| 12.9592 %（= 0.9.0 / 0.10.1 的 1/8） | 0.125 | 642.857 | 195.9 点 | 2.35 m |
| 9.0714 %（出厂，本机排查者量到的那一档） | 0.0875 | 450.000 | 137.2 点 | 3.36 m |
| **0.1000 %（需求方的老配置）** | **9.6457e-4** | **4.9606** | **1.51 点** | **304.80 m** |

### 逐条候选（双屏 1512×982@294mm 主屏 + 2560×1440@597mm 副屏 origin.x = −2560，「仅主屏」开）

启动序列 `applyDisplaySelection → refresh → backfillDefaultBalloonSize → applyDisplayScale →
refresh → configureWorld` 的两条分支，区域数与表面数**都是 1 和 3**（仅主屏下副屏根本不参与）。

| 候选 | 结论 | 证据 |
|---|---|---|
| (a) 两次 refresh 之间比例变了，谁没跟着更新 | **否定（启动路径上没有陈旧持有者）** | 区域、表面、世界、`router.pointsToMeters`、渲染器的 `origin`/`sizeMeters` 全部在第二次 `refresh()` 之后建立或每帧现算。全量枚举见下「ppm 消费者」。真正的陈旧持有者在**设置变更**路径上：`router.pointsToMeters` 只在 `configureInteraction()` 设过一次，比例改了不跟 —— 独立缺陷，不是本回归 |
| (b) `DisplayManager` 去重在双屏加仅主屏下产出什么 | **否定（恒等）** | `select(mainOnly: true)` 只返回主屏，`seen` 去重对 1 块屏是恒等；regions=1、surfaces=3 |
| (c) `LayerManager` 最近表面退回把球画到哪 | **否定（不可能触发）** | 仅主屏下每个层级只有 1 张表面，`surfaceIndex` 的退回分支只会退回到那一张，与正常分支同一张 |
| (d) `WorldPersistence` 旧位置在新比例下落到哪 | **否定** | `resetCountOnLaunch` 默认 true，根本不读存档；即便读，旧位置（区域 2.35×1.53 m 内）在新区域 3.36×2.18 m 里全部 `contains`，换算后仍在屏幕内（`raw/probe-restore.txt`，6/6「是」）。且「添加新气球也看不到」本身就排除了只影响存档的解释 |
| (e) 推测甲：`makeSurface` 的 contentRect 原点 | **否定（不可达）** | 仅主屏下只在 origin=(0,0) 的主屏上建表面，`contentRect` 与 screen 坐标系口径一致与否都不产生偏移 |
| 「比例小三成让球消失」这个框架本身 | **否定** | 见下 ppm 连续扫描 |

### ppm 连续扫描（`raw/probe-ppm-cliff-scan.txt`）

6 只 round、300 帧、hard 边界、仅主屏，`displayScale = k/8`，k 从 0.10 扫到 3.00
（ppm 64.3 → 1928.6）。可见性按屏幕点算：`behind` 层再减掉窗口盖住的部分。

| k | ppm | 气球宽(点) | 空桌面 可见 | 50% 桌面 可见 | 96% 桌面 可见 |
|---|---|---|---|---|---|
| 0.10 | 64.3 | 20 | 6 | 6 | 6 |
| 0.30 | 192.9 | 59 | 6 | 6 | 6 |
| 0.50 | 321.4 | 98 | 6 | 6 | 6 |
| **0.70（0.10.0）** | **450.0** | **137** | **6** | **6** | **6** |
| 0.85 | 546.4 | 166 | 6 | 6 | 6 |
| **1.00（0.9.0 / 0.10.1）** | **642.9** | **196** | **6** | **6** | **0（6 只全退到 behind）** |
| 1.20 | 771.4 | 235 | 6 | 6 | 0 |
| 1.50 | 964.3 | 294 | 6 | 6 | 1 |
| 3.00 | 1928.6 | 587 | 6 | 6 | 1 |

**没有任何断崖出现在 450 这一侧**；唯一会「看不见」的方向是 ppm 更大（世界在米下更小 →
`PhysicsWorld.windowLayerCrowding` 判定拥挤 → 无条件退避到 `behind` → 被窗口盖住），
那是 0.10.1 的方向而不是 0.10.0 的。桌面覆盖率扫描（`raw/probe-coverage-sweep.txt`，
0 / 25 / 50 / 76 / 96 %）结论一致：0.10.0 在每一档都不比 0.10.1 差。

**这一步是决定性的**：它把「换算比例小三成 ⇒ 一只都看不到」这个前提整体推翻，逼出「比例不是
642.86 → 450，而是 642.86 → 4.96」。

### ppm 的全部消费者（`grep` 全量，排除 BalloonCore 与诊断文件）

`DisplayManager.toWorld/toPoints/metersFromPoints/regions`；`tracker.pointsToMeters`（窗口矩形换米）；
`router.toWorld` / `router.pointsToMeters`；`LayerManager` 的 `toPoints(centroid)`（表面归属）、
`toWorld(screenFrame)`（渲染 origin 与 sizeMeters）、连接线半宽、辉光 reach、框选矩形；
`IPCCommands` 的窗口矩形输出与快照字段。没有别的。

### 决策179 原本要修的缺陷（改前 / 改后）

`StartupDisplayScaleTests.testMeasureScaleJumpOnFirstSettingsChange`（全新安装、出厂百分比）：

- 改前（0.10.1 的行为）：启动 `pointsPerMeter = 642.86`，第一次改任何显示设置后 = 450.00，
  已有气球**最大横向跳变 384.8 点**（与决策179 当初量到的数字逐位一致）。
- 改后：启动与设置变更都走 `AppDelegate.displayScale(percent:screenWidthPoints:screenWidthMillimeters:)`，
  算出同一个 0.0875，**跳变 0 点**（`testStartupAndSettingsChangeAgreeOnScale` 钉住）。

## 改动

| 文件:行 | 改动 |
|---|---|
| `Sources/BalloonSpace/AppSettings.swift:248` | `currentSchemaVersion` 7 → 8 |
| `Sources/BalloonSpace/AppSettings.swift:521` 附近 | `clamped()` 不再把哨兵值 0 抬到下限 0.1（**真因**） |
| `Sources/BalloonSpace/SettingsStore.swift` migrate 末尾 | 新增 `schemaVersion < 8`：把恰好等于下限 0.1 的百分比放回 0，修已经被钉住的配置 |
| `Sources/BalloonSpace/AppDelegate.swift:161` 附近 | 重新加回 `applyDisplayScale()` + `displays.refresh()`（决策179 重做） |
| `Sources/BalloonSpace/AppDelegate.swift` `backfillDefaultBalloonSize` / `applyDisplayScale` / `expectedDisplayScale` | 抽出纯函数 `AppDelegate.backfillPercent(...)` 与 `AppDelegate.displayScale(...)`，产品与测试共用；回填新增「读不到屏幕物理尺寸就不回填」的守卫 |
| `Sources/BalloonSpace/AppDelegate.swift` `settingsChanged` 显示分支 | 加一次 `backfillDefaultBalloonSize()`：设置界面「恢复默认」会把百分比写回 0，要当场重新回填 |
| `Sources/BalloonSpace/DisplayDiagnostics.swift` | 新判据 `balloonTooSmallToSee`（致命）与门限 `minVisibleBalloonPoints = 4.0` |
| `Tests/BalloonSpaceTests/StartupDisplayScaleTests.swift` | 新增，5 项 |
| `Tests/BalloonSpaceTests/SettingsTests.swift:186` | 该断言原来把 0.1 当成正确行为（连注释都写着「clamped 的下限是 0.1」），改成断言 0 |

### 为什么要新加一条判据

任务给的两个候选判据都**区分不了**这个形态：0.10.0 下每只气球都在区域内、都归属到正确的表面、
没有「区域外」也没有「退回!」，渲染器每张表面的绘制计数也是正常的——球确实被画出来了，
只是 1.5 点宽。所以必须量「屏幕上有多大」。门限取 4 点：比这更小的球在 retina 屏上只剩几个
像素、又是半透明的，等于没画。

## 回归测试红绿两次输出

原始日志：`raw/regression-BEFORE.log`（修真因之前）、`raw/regression-AFTER.log`（修之后）。

改前（`Executed 5 tests, with 4 failures`）：

```
StartupDisplayScaleTests.swift:221: error: ... XCTAssertGreaterThan failed: ("1.662525567482776") is not greater than ("4.0")
  - 老配置走决策179 的启动序列：默认气球大小=0.1000%、displayScale=0.00096457、
    pointsPerMeter=4.9606、最宽的气球只有1.66点、区域宽304.80 m。
    致命项：balloonTooSmallToSee、balloonTooSmallToSee、balloonTooSmallToSee
StartupDisplayScaleTests.swift:172: error: ... XCTAssertNotNil failed
  - 老配置也必须回填：现在读到的是0.1000%，`migrate`置的哨兵0被`clamped()`抬到了下限0.1
StartupDisplayScaleTests.swift:181: error: ... XCTAssertNotNil failed
  - 钉在下限0.1的老配置要被迁移修回来：现在读到0.1000%
```

改后（`Executed 5 tests, with 0 failures`）：

```
== 老配置加决策179 启动序列（双屏加仅主屏） ==
老配置走决策179 的启动序列：默认气球大小=9.0714%、displayScale=0.08750000、
pointsPerMeter=450.0000、最宽的气球只有137.80点、区域宽3.36 m。致命项：（无）

== 第一次改显示设置时的比例跳变（0.10.1 的行为） ==
启动pointsPerMeter=642.86 → 设置变更后=450.00；已有气球最大横向跳变384.8点
```

## 顺带记下的、没有处理的东西

1. **`router.pointsToMeters` 在设置变更后不跟着更新**（`AppDelegate.swift:382` 只在
   `configureInteraction()` 设一次）。比例改了之后拖拽增益按旧比例算，差 1/0.7。独立缺陷。
2. **`LayerManager.globalLight` 把屏幕矩形的「点」当成「米」用**（`LayerManager.swift:219-223`：
   `position` 取 `f.minX/f.maxY`、`radius` 取屏幕对角线，单位都是点，而消费方按米）。
   与换算比例无关，两个版本都一样，所以不是本回归；但光源实际落在世界上方约 982 m 处。
3. **`WindowTracker.previousFrames` 跨比例变更不清空**（`WindowTracker.swift:236`）：
   `pointsPerMeter` 一变，同一个窗口的米坐标整体平移，差分出来的 `velocity` 是假的
   （按 642.86 → 450 算，屏幕中央的窗口一帧假动 0.5 m，合 15 m/s，上限 40 m/s），
   扫掠会把气球弹开。只在**设置变更**路径上发生（启动时 `previousFrames` 是空的），
   是「关掉开关后气球乱飞」那类现象的候选成因。
4. `defaultBalloonSizePercent` 的合法下限 0.1 % 在 1512 点宽的屏上就是 1.5 点。设置界面
   允许用户手动调到这里。是否要把下限抬到「至少 4 点」是产品口径问题，没动。
