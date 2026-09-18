# 分辨率变更后渲染不可见、设置窗口阻挡点击（第三十批第 21 条，轨八）

需求方 1.1.0（`revision=08f89f6`）实机症状：

- **(甲)** 接入或断开镜像的外接显示器之后，整个渲染不可见；选「释放所有资源」再「启动渲染」也不恢复。
- **(乙)** 应用的设置窗口异常阻挡其他应用的点击（点到别的应用点不进去）。

本目录的 `logs/` 是需求方本机那一次故障的**原始证据**（不是构造的）：应用自己写的六份
`display-state-*.log`，以及从系统日志里数出来的逐秒抓屏计数
`logs/screencapturekit-per-second.tsv`。

---

## 一、重配当时实际发生了什么（逐行）

### 1.1 现场时间线（全部实测）

应用是在**外接 4K 当主屏**时启动的（displayID=3，3840×2160 pt @1x，物理宽 1204.1 mm），
21:24 前后外接屏断开，回到内置屏（displayID=1，1710×1112 pt @2x，物理宽 290.5 mm）。

| 时刻 | 日志 | 屏幕 | displayScale | pointsPerMeter | 结论 |
|---|---|---|---|---|---|
| 21:21:32 | `自检发现异常` | id=3，3840×2160 | 0.362660（应为 0.362660） | 1156.5133 | 三只球在区域外（与本条无关，用户当时在拖球） |
| 21:23:56 | 屏幕参数变化 | id=3，3840×2160 | 0.362660（应为 0.362660） | 1156.5133 | **没有发现异常** |
| 21:24:04 | 屏幕参数变化 | **id=1，1710×1112** | 0.362660（**应为 0.087500**） | **2134.5524** | **致命 `displayScaleDrift`，差 314.5%** |
| 21:24:13 | 屏幕参数变化 | id=1 | 同上 | 同上 | 同上 |
| 21:24:16 | 屏幕参数变化 | id=1 | 同上 | 同上 | 同上 |
| 21:24:16 之后 | **再也没有任何日志** | | | | 见 §1.3 |
| 21:30:39 | `自检发现异常` | id=1 | 0.087500（应为 0.087500） | 515.0099 | 应用已被重开，比例恢复正常 |

一次插拔连发了四条 `didChangeScreenParametersNotification`，相隔 8.3 / 8.8 / 2.9 秒；
**前一条读到的还是旧几何**（21:23:56 那条屏幕还是 3840×2160）。

### 1.2 `screensChanged()` 改前逐行做了什么

```
refreshScreenProbeCache()      ← 做了：屏幕探针缓存刷新（WindowTracker 的主屏上沿常数跟着对）
displays.refresh()             ← 做了：pointsPerMeter 与 DisplayRegion 重算
NSScreen.screens.isEmpty ?
  layers.teardown()            ← 做了：零屏时撤掉表面
  : layers.rebuild(displays:)  ← 做了：表面整套销毁重建（窗口 setFrame、contentsScale、
                                       drawableSize、window level、ignoresMouseEvents=true 全部按新屏重来）
latestObstacles.displays = …   ← 做了：新区域推给世界
writeDisplayState(reason:)     ← 做了：落一份诊断
```

**没做的四件事**，每一件都由日志或系统日志坐实：

| 没做的事 | 后果 | 证据 |
|---|---|---|
| `applyDisplayScale()` 没重算 | `displayScale` 停在旧主屏的物理宽度上，`pointsPerMeter` 整体差「两块屏物理宽之比」 | 日志里的致命项 `displayScaleDrift`（21:24:04 起三份） |
| `CADisplayLink` 没重建 | 帧循环整个停摆，渲染/点击穿透/自检落盘全停 | §1.3 |
| 点击穿透没强制复位 | 覆盖窗口的 `ignoresMouseEvents` 永久停在停摆那一刻的值 | §3 |
| 气球位置没映射、重建失败没兜底 | 区域缩放后球落到区域外或挤在角落 | 21:21:32 那份的 `balloonOutsideAllRegions`（同一机制） |

**镜像态无法从这批日志判断**：四份快照里始终是 1 块屏、1 个 displayID，而当时的日志格式里
没有 `CGDisplayIsInMirrorSet`，所以「这是真镜像还是合盖/换主屏」看不出来。
（`DisplayManager.refresh()` 里那段按 displayID 去重本来就是为镜像共用 id 写的，这条路径没问题。）
本轮已经把这一位加进 `ScreenProbe` 与报告，下一次日志里会直接标「**镜像组**」。

**没有出现的中间态**：四份快照里 `NSScreen` 都是 1 块，没有「0 块屏」那一瞬间，
`layers.teardown()` 那条分支这次没走到。表面窗口的 `frame` 与 `screenFrame` 每次都对得上
（`surfaceWindowOffScreen` 没报），`drawableSize`/`contentsScale` 也跟着屏幕换成了 3420×2224 @2.00
——**表面重建本身是好的**，问题不在表面。

### 1.3 帧循环在 21:24:02 停了（决定性证据）

需求方开着「窗口参与光照计算」，采色在 `LayerManager.render()` 的第一行，而 `render` 只由
`frameTick` 调。逐秒数系统日志里 BalloonSpace 的 ScreenCaptureKit 行
（`logs/screencapturekit-per-second.tsv`）：

```
21:23:58  126     ← 正常节奏（20 到 150 行/秒）
21:24:00  147
21:24:01   23
21:24:02    2     ← 最后一条：21:24:02.152
（此后到 21:30:26 应用重开为止，一行也没有）
```

配套的三条旁证：

1. **自检不再落盘**。`checkDisplayHealth()` 挂在 `frameTick` 里（每 60 帧一次，≥30 秒限流，
   一次运行最多 20 份）。21:24:04 起 `displayScaleDrift` 是**持续成立的致命项**，这一轮总共才写了
   10 份（没到 20 的上限），却从 21:24:16 到应用被重开的五六分钟里一份都没有。
2. **物理线程还在跑**。21:24:04 / 21:24:13 / 21:24:16 三份快照里同一只球的质心一直在变
   （5 号球 0.5730 → 0.5244 → 0.5068）。所以**不是**节能档位把 `CADisplayLink` 按 `isPaused` 停了
   ——`>= frozen` 会连物理线程一起停（`PowerRuntimeController`），`idle` 又不会让 `render` 停。
   排除了「`displayAsleep` 卡住」这条竞争假设。
3. 系统日志在 21:24:16 记下 `CGSDisplayNotifyProc: kCGSDisplayDisplaySystemStateChanged` 与
   `NSApplication._react(to:) displaySetChanges=1`，时间点对得上。

`displayLink` 是启动时 `NSScreen.main?.displayLink(target:selector:)` 建的一条，绑在**当时那块屏**
（外接 4K，id=3）上，而且此后再没有任何代码重建过它——`restartRendering()` 没有，
`startRenderingFromRelease()`→`reconfigureWorldAfterRelease()` 也没有（后者只 `layers.rebuild`，
`PowerRuntimeController` 的 display 动作只是 `isPaused = false`，对一条已经不回调的 link 没有意义）。
这正是需求方说「选『释放所有资源』再『启动渲染』也不恢复」的原因。

---

## 二、(甲) 的真因

**实测部分**：`screensChanged()` 不重算 `displayScale`，`pointsPerMeter` 整体差一个
「新旧主屏物理宽度之比」。本次是 1204.1 / 290.5 = **4.14 倍**。

- 断开外接屏（大屏 → 小屏）：`pointsPerMeter` 2134.55 而不是 515.01，一只 12 英寸（0.3048 m）的球
  被画成 651 点宽 = 内置屏宽的 38%；允许区域同时缩到 0.80×0.52 m（正常是 3.32×2.16 m），
  三只球被硬边界挤在一个只有 2.6×1.7 个球直径的盒子里。
- 接上外接屏（小屏 → 大屏）：同一只球只剩 85 点 = 4K 屏宽的 2.2%，而且因为区域被夸大到
  13.76×7.74 m，全部挤在左下角——**这就是「整个渲染不可见」的观感**。

**实测部分**：帧循环在重配那一刻停摆（§1.3），此后一帧也不画。表面又刚被 `rebuild` 清空过，
所以屏幕上是彻底的空白，而且「重启渲染」「释放所有资源＋启动渲染」都不重建 link，所以不恢复。

**推测部分**（无法在本机复现，留给需求方复测）：帧循环停摆的直接原因是
`NSScreen.displayLink(...)` 建出来的 link 绑在被拔掉的那块显示器上。证据链是完整的
（停摆时刻与显示器重配时刻重合、物理线程仍在跑排除了节能冻结、此后无任何重建路径），
但「link 本身失效」这一步没有直接观测到——当时的诊断快照里根本没有这一项。
本轮已经把 `powerLevel` / 距上一帧秒数 / link 是否存在与是否 `isPaused` / 看门狗重建次数
四项加进快照，下一次一眼可见。

---

## 三、(乙) 的真因

**与 (甲) 同源，不是设置窗口本身的问题。**

`updateClickThrough` 有两个调用点：`frameTick` 每帧一次，以及一个全局鼠标移动监视器。
`NSEvent.addGlobalMonitorForEvents` **只收其他应用的事件**——覆盖窗口一旦变成可交互、
光标又落在它上面，鼠标移动就归本应用，监视器不再触发（`AppDelegate.configureInteraction()` 里
那段注释写的就是这条，需求方 2026-09-16 已经栽过一次）。于是帧循环一停，
`ignoresMouseEvents` 就**永久**停在停摆那一刻的值上。

如果那一刻光标正好在某只气球上（或有手势/右键菜单在进行中），普通层与前方层两张**整屏**表面
（level 3 与 24，盖在所有普通窗口之上）就一直吃掉全屏的点击。表面是透明的、气球又因为
帧循环停了而没画出来，用户只看得见当时开着的设置窗口，就归咎于它。

排除了两条竞争解释（读代码核对）：`SettingsWindowController` 的窗口是 660×620、`level = .normal`、
不带 `.canJoinAllSpaces`，重配后既不会被撑到整屏也不会被抬高层级。

---

## 四、改前与改后的对照

| 步骤 | 改前 | 改后 |
|---|---|---|
| 多条通知 | 每条立刻整套重建 | 去抖 **0.4 s**，最后一条为准（`ScreenChangeCoalescer`） |
| 屏幕探针缓存 | 刷 | 刷 |
| 「哪些屏参与」 | 不动 | `applyDisplaySelection()` |
| 「默认气球大小」回填 | 不做 | `backfillDefaultBalloonSize()` |
| **`displayScale`** | **不重算** | **`applyDisplayScale()`（(甲) 的主修）** |
| `pointsPerMeter` / `DisplayRegion` | 重算 | 重算 |
| `router.pointsToMeters` | 不同步 | `syncRouterScale()` |
| `WindowTracker` 米制帧历史 | 不清 | `resetVelocityHistory()`（不清会把比例跳变差分成假速度，决策184归2） |
| 表面（frame / contentsScale / drawableSize / level） | 整套重建 | 整套重建（不变） |
| 允许区域推给世界 | 推 | 推 |
| **气球位置** | **不动**（区域缩放后落到区域外或挤在角落） | 按相对位置映射 + 夹回可见区（见 §5） |
| **`CADisplayLink`** | **不重建**（绑在已拔掉的屏上） | 无条件重建，并按当前档位重设速率 |
| **点击穿透** | **不动**（永久卡在旧值） | `releaseClickCapture()` 后立刻按光标重判一次 |
| 兜底 | 无 | 见 §6 |
| 诊断快照 | 没有帧循环任何一项 | 加 `powerLevel` / 距上一帧 / link 状态 / 看门狗次数，并新增三条判据 |
| 「重启渲染」 | 只 teardown+rebuild | 另加重算比例、`syncRouterScale`、重建 link、复位穿透 |
| 「释放所有资源→启动渲染」 | 只 rebuild | 同上（`reconfigureWorldAfterRelease()`） |
| 常态保护 | 无 | 每秒一次帧循环看门狗（`Timer`，与显示器无关） |

## 五、位置映射规则（一句话）

**按在旧主屏允许区域里的相对位置（两轴各自归一化并夹到 0 到 1），落到新主屏区域的同一相对位置，
再夹回新区域内、四边各留一个气球半宽的边距；其余状态（形状、颜色、气量、气体、打结、自动充气、
层级与是否显式、图案、禁用退避）一字不改。**

实现走的是「当前快照 → `WorldPersistence.saved(from:)` → `remapped(_:from:to:margin:)` →
`WorldPersistence.restoreCommands`」，与启动时从存档恢复**完全同一条代码路径**，不另写一套出生逻辑。

三道「不做」的闸：

1. 主屏区域没变（需求方那次四条通知里有三条）；
2. **每只球都已经在新区域里**。比例修好之后允许区域的**宽度**（米）其实与屏幕无关：
   `displayScale` 正比于主屏物理宽度，`pointsPerMeter = 点/毫米 × displayScale × 1000` 里的物理宽度
   因此约掉，区域宽恒等于 3.32 m——两份日志里外接 4K 与内置屏都是 3.3203，正是这个道理。
   随屏幕变的只有**高度**（1.8677 对 2.1592，宽高比不同）。所以绝大多数重配根本不需要动气球，
   只有被新区域切掉的那几只才需要；
3. **世界里有活着的连接**。重生走的是「删掉再按存档恢复」，而连接的恢复要等新 ID 出来
   （`WorldPersistence.connectionCommands` 至今没有调用点，启动路径同样不恢复连接），
   这时候重映射会把用户连好的绳子弄丢。宁可让被切掉的那几只球靠世界自己的硬边界推回来。

## 六、去抖与兜底

- **去抖**：0.4 s（需求给的范围是 200 到 500 ms）。比一次插拔里相邻通知的常见间隔宽，
  又远小于现场那四条之间的 2.9 到 8.8 秒——那四条是四次真正的几何变化，本来就该各执行一次。
- **兜底触发条件**（`DisplayManager.needsFallbackRestart`，有屏幕时才判）：
  1. 有屏幕却没算出任何允许区域；
  2. 有屏幕却一张表面都没建出来；
  3. 表面数 ≠ 区域数 × 层级数（3）；
  4. 有表面的 `CAMetalLayer` 没绑 Metal 设备（`nextDrawable()` 恒为 nil，决策98）。

  零屏幕（合盖、切换中的一瞬间）**不算**失败，等下一条通知。触发后走 `restartRendering()`
  ——保持世界（气球不动），整套重开渲染，而它现在真的重建到新几何（重算比例 + 重建 link）。
- **帧循环看门狗**：每秒一次的 `Timer`（不是 `CADisplayLink`，监视器不能与被监视者同生共死）。
  档位 `< frozen` 且距上一帧超过 **3.0 s**（`idle` 档最低速率 1 Hz 的三倍）时：复位点击穿透、
  重建 link、落一份诊断（只报前三次）。

## 七、复现到了什么程度

| 手段 | 结果 |
|---|---|
| 需求方本机故障当时的原始日志 | **有**，六份，(甲) 的比例漂移与帧循环停摆都由它坐实（§1） |
| 单元层面：比例、区域、映射、去抖、兜底、诊断判据 | `DisplayReconfigurationTests` 14 项，其中比例那两条直接钉着日志里的 1156.5133 / 2134.5524 / 515.0099 三个实测数 |
| 进程层面：真实 `CADisplayLink` 停摆 → 看门狗判定 → 重建 → 恢复 | `FrameLoopProbeTests` 3 项，在真实进程真实显示器上跑通（link 失效用 `invalidate()` 等价模拟） |
| 进程层面：真实覆盖窗口的点击穿透复位 | 同上（不上屏，`suppressesOrderFrontForTesting`） |
| 本机真实切分辨率 | **没做**。`displayplacer` 未安装（不装）；`system_profiler` 显示当前只有内置屏一块、Mirror: Off。切换分辨率会同时打到需求方正在测的那一份应用上（它会收到同一条通知），按约定不做 |

**留给需求方插拔显示器复测的**：

1. 真的接上/断开镜像外接屏，确认气球大小与位置正确、渲染不消失、点击穿透正常；
2. 复测时若仍有问题，`~/Library/Logs/BalloonSpace/display-state-*.log` 现在会直接写出
   「节能档位 / CADisplayLink 状态 / 距上一帧秒数 / 看门狗重建次数」，把文件发过来即可定论；
3. 「link 绑在被拔掉的屏上」这条推测，只有真机插拔才能直接证实（看门狗重建次数 > 0 即坐实）。
