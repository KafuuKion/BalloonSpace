# 退避之后不会自动返回普通层（需求方 2026-09-18 优先缺陷）

需求方补的触发场景：**「重启就在后面」**——应用重启后气球一开始就在后层、永不返回；
右键菜单的「移动到所有窗口后面」是勾选的（决策182 之后菜单显示真实层级，说明它确实在 `.behind`）。

基线 `a4322fc`（1.0.0）。所有测量都在隔离快照里做（`git archive HEAD` 展开后只覆盖本轨文件），
因为工作树上另外两位正在改 `ContactSolver.swift`／`SoftBalloon.swift`／`Resources/`，
期间工作树一度编不过，直接在工作树上量到的数会混进他们的改动（第一次「改前」矩阵就踩到了，已作废重量）。

## 1. 根因

| # | 根因 | 文件:行（改前） | 证据 |
|---|---|---|---|
| 1 | **存档恢复的 `.behind` 气球没有任何退避状态**。`endFrame` 那一整段返回判定的入口是 `else if b.retreat.isRetreated`，恢复出来的球状态机全新（`isRetreated == false`），四条返回判据一条都不进，于是被当成决策187 口径里的「用户显式摆的层级」永不归还 | `PhysicsWorld.swift:1023-1025`（`spawn` 里 `if let restore { inst.layer = restore.layer }`），入口在 `PhysicsWorld.swift:2289`；存档侧 `WorldPersistence.swift:71`／`103-109` 只存／只还 `layer` | 离屏实测：`restoreBalloon(layer:.behind)` 之后 `retreat.isRetreated = false`，窗口全部消失后 **600 帧内从未返回** |
| 2 | **遮盖退避的返回线会塌到 0**。`observeCoverageRelease` 用 `max(threshold - hysteresis, 0)`，而遮盖比按定义非负，线一旦是 0，`coverage >= 0` 恒成立 | `RetreatStateMachine.swift:291-296` | 「退避遮盖阈值」滑块下限 5%（`AppSettings.swift:765`、`SettingsTabs.swift:268`，范围 5…100），回滞固定 0.15（`PhysicsSettings.swift:165`）。实测喂 `coverage = 0`（窗口已完全让开）：阈值 0.05／0.10／0.15 三档 `observeCoverageRelease` **一律 false**，0.20 起才 true |

根因 1 有**两条**触发路径，都不需要用户做任何事：

- 重启 + 「记住气球数量与类型」（`resetCountOnLaunch == false`）→ `AppDelegate.startupBalloonCommands()`（`AppDelegate.swift:460-467`）→ `WorldPersistence.restoreCommands`。需求方报的就是这条。
- 节能模式 `released` 恢复：`AppDelegate.reconfigureWorldAfterRelease()`（`AppDelegate.swift:1052-1059`）复用同一个 `startupBalloonCommands()`，**连重启都不用**（决策200）。

根因 2 是潜伏项：默认阈值 0.90 不受影响，只有用户把滑块调到 15% 及以下才会踩到。一并修掉。

## 2. 返回矩阵（离屏，构造窗口表）

屏幕 2.317 × 1.506 m（13.6 英寸口径），dt = 1/60，让开之后最多跑 600 帧。
工具 `raw/retreat_matrix_main.swift`（`amalgamate.py --harness` → `swiftc -O`）。
「让开方式」五种：

- **平移走**：按「刚好不再压住包围盒外扩安全区的最短位移」拖走，尽量让窗口仍留在屏幕上。
- **缩小**：锚在左上角缩到原尺寸的 8%（macOS 窗口从右下改尺寸）。
- **关闭（离表）**：从窗口表里删掉。
- **最小化**：与关闭**完全等价**。`WindowTracker.refresh()` 用的是
  `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements])`（`WindowTracker.swift:228`），
  最小化窗口不在 on-screen 列表里，所以它根本不进 `obstacles`。
- **换到另一屏**：两块显示器（第二块摆在右边），窗口整体搬到第二块屏的区域。

### 改前（`raw/matrix-before.md`）／改后（`raw/matrix-after.md`）

**两张表逐位相同**，只有下面「存档恢复」与「遮盖门限」两节不同（`diff` 只报这两处）。
也就是说本次改动对既有的四条退避路径**没有任何行为变化**。

| 原因 | 平移走 | 缩小 | 关闭(离表) | 最小化 | 换到另一屏 |
|---|---|---|---|---|---|
| 遮盖（构造） | 1 | 1 | 1 | 1 | 1 |
| 拥挤（自然触发，第36帧退避） | 1 | 1 | 1 | 1 | 1 |
| 压扁（自然触发，第210帧退避） | **191** | 1 | 1 | 1 | 1 |
| 挤压（自然触发，第78帧退避） | 1 | 1 | 1 | 1 | 1 |
| 出生后层（构造） | 1 | 1 | 1 | 1 | 1 |

（格子里是「让开之后第几帧回到普通层」，没有「从未」。）

三条说明：

1. **「压扁 × 平移走」的 191 帧不是缺陷**。那一格窗口是 95% 的全宽横带，最短位移之后仍与安全区留着
   0.236 的重叠（门限 0.25），球要先自己沉一点才跨过门限。量到的末态重叠比就在表里。
2. **「遮盖」这一格必须构造**（`forceRetreat(covered:)`，与产品路径同一条调用）。
   实测在能构造的每个几何里，「遮盖」都抢不过「挤压」：两条看的是同一份形变，
   而挤压的驻留期是 0.16 s、遮盖是 0.6 s，只要窗口与墙形成一对反向接触，挤压一定先触发。
   「遮盖」要成立必须同时满足「单窗盖住包围盒 ≥ 0.9」与「最坏挤压量 ≥ 0.5」，
   后者只能由另一处接触提供，而那处接触与窗口就是反向对。**这条属实测，不是推测**；
   把它写下来是因为它意味着 `observeCoverageRelease` 在默认设置下几乎跑不到，
   根因 2 因此更像潜伏项而不是需求方这次踩到的那条。
3. **「出生后层」这一格也是构造的**：矩阵的跑法里气球在触发窗口出现**之前**先落定 90 帧
   （否则 `spawnPosition` 的 `fits` 判定会把每个场景都变成「出生后层」），
   落定过的球不再挂自交观察窗口。`observeSpawnBehindRelease` 本身由
   `RetreatRestoreTests` 与决策196 的 `SpawnFitTests` 覆盖。

### 存档恢复路径（本次缺陷的主线）

| | 改前 | 改后 |
|---|---|---|
| `restoreBalloon(layer:.behind)` 之后 `retreat.isRetreated` | `false`（原因「无」） | `true`（原因「后层出生或存档恢复」） |
| 窗口全部消失之后 600 帧内返回普通层 | **从未** | **第 1 帧** |

### 遮盖返回判据的门限恒真检查（喂 `coverage = 0`，即窗口已完全让开）

| 阈值 | 0.05 | 0.10 | 0.15 | 0.20 | 0.50 | 0.90 |
|---|---|---|---|---|---|---|
| 改前 `observeCoverageRelease` | false | false | false | true | true | true |
| 改后 | true | true | true | true | true | true |

阈值 ≥ 0.30 时 `threshold - hysteresis ≥ threshold / 2`，返回线**逐位不变**（0.90 两边都是 0.75）。

## 3. 窗口表口径（任务第 4 项）

- **返回判据与触发用的是同一个集合**：`lastObstacles.windows` 里 `layer == .normal` 的那些。
  `WindowTracker.refresh()` 给每个障碍物**一律**写 `layer: .normal`（`WindowTracker.swift:263-264`），
  所以这个筛选在真机上等于「全部窗口」。
- **桌面／壁纸**：`CGWindowListCopyWindowInfo` 带了 `.excludeDesktopElements`，桌面窗口不进表；
  `filter.desktopWidgets` 默认 false，负层级的桌面部件也被挡掉。**不会出现「重叠比恒为 1」**。
- **菜单栏**：`filter.systemUI` 默认 false，不进表。
- **Dock**：`filter.dock` **默认 true**（决策157，需求方要气球能与 Dock 交互），所以 Dock 在表里。
  这带来一条**结构性风险**：「压扁」与「后层出生／存档恢复」的返回判据看的是**所有**普通层窗口的
  重叠比，与当初压它的是谁无关，于是一条与退避毫无关系的 Dock 也能把返回判据顶住。
  实测（球贴地，Dock 占屏宽一半、高度按 pt 折算）：

  | Dock 高度 pt | 50 | 70 | 90 | 110 | 130 |
  |---|---|---|---|---|---|
  | Dock 单独对安全区的重叠比 | 0.237 | 0.335 | 0.387 | 0.345 | 0.362 |

  门限 `crushReleaseMaxOverlap = 0.25`——**70 pt 起就越过门限了**。
  端到端复现没做成：带着 Dock 去压球时先成立的是「拥挤」或「挤压」（那两条的返回判据不看 Dock），
  所以「Dock 把压扁退避锁死」目前是**推测**，不是实测。
  **对本次修复的影响已经实测过**：存档恢复的球落在 Dock 上方时仍然回得来
  （50／70／90 pt 分别是第 1／6／12 帧，因为球会略微上浮、重叠比跌回门限以下），
  但 0.246 对 0.25 的余量很薄，值得后续单独看一眼。
- **其他显示器上的窗口**：`WindowTracker` 不按显示器过滤，第二块屏上的窗口照样进表
  （米制坐标落在另一块区域）。对返回判据无害（与气球的包围盒不相交）。
  **但对「拥挤」有影响**：`windowLayerCrowding()` 的分母是 `lastObstacles.allowedBounds`，
  也就是**所有参与显示器的并集外接矩形**。双屏「广域」下分母翻倍，只盖住一块屏根本压不出拥挤；
  反过来，一旦拥挤成立，把窗口从一块屏搬到另一块屏并不会让覆盖面积变小，判据也就不会解除。
  矩阵里「拥挤 × 换到另一屏」那一格为了能触发，两块屏都铺了窗口，搬走之后覆盖面积减半才返回。
- **全屏窗口**：`filter.fullScreenWindows` 默认 false，`isFullScreen` 按「尺寸与某块屏完全重合（±2 pt）」
  判定并整条剔除。最大化到与屏幕等大的普通窗口也会被这条剔掉。

## 4. 节能 `released`／`frozen` 交互（任务第 3 项）

- `frozen`／`frozenHidden`：物理线程停、世界对象保留。退避状态（值类型，存在 `BalloonInstance` 上）
  原样留着；恢复后第一帧 `endFrame` 照常跑返回判据。**没有「恢复后不再判定」的路径**。
- `released`：世界整个换掉（`AppDelegate.teardownWorldForRelease()`，`AppDelegate.swift:1034`），
  恢复时走 `startupBalloonCommands()` → `restoreCommands` → **根因 1**。已修。
- `resetVelocityHistory()`（`AppDelegate.swift:1092`、`1727`）让下一份窗口表里每个 `previousFrame == nil`。
  **四条返回判据一个都不读 `previousFrame`**（只读 `frame`），所以不影响返回；
  它影响的是决策173 的新窗口接触斜坡（`previousFrame == nil` 的窗口接触渐进加上），那是触发侧。
- `frozen` 恢复后追踪线程要过一个采样周期才给出第一份新窗口表，这期间 `latestObstacles` 是冻结前那份。
  最多让返回晚几帧，不会锁死。

## 5. 改法

### 根因 1

- `WorldCommand.restoreBalloon` 加容缺关联值 `layerIsExplicit: Bool = false`。
- `BalloonInstance.layerIsExplicit`：只有 `.setLayer` 把它置真；退避、抓取前移、贴住、
  `unpin`、`returnToNormal` 一律清假。`BalloonSnapshot.layerIsExplicit` 把它带给应用层。
- `WorldPersistence.SavedBalloon.layerIsExplicit: Bool?`（`Optional` → 合成 `Codable` 走
  `decodeIfPresent`，老存档解出 `nil` 且不会把整份存档带崩，与 `decor` 同一手法）。
  **`nil` 按「退避层级」处理**（可归还）：需求方从来没有手动把球放到后层过，
  而把老存档一律当成「显式」正是这条缺陷本身。代价是真在旧版本里手动摆过层级的用户，
  升级后那一摆会在窗口让开时归还一次，之后再摆就存得下了。
- `PhysicsWorld.spawn`：`restore.layer != .normal && !layerIsExplicit` 时
  `forceRetreat(spawnedBehind: true)`，返回口径沿用 `observeSpawnBehindRelease`（决策196 那条，
  语义正是「没有致压窗口可记，等所有普通层窗口让开就回去」）。

### 根因 2

`RetreatStateMachine.coverageReleaseThreshold(threshold:hysteresis:) = max(threshold - hysteresis, threshold * 0.5)`。
阈值 ≥ 0.30 时逐位不变，只有原本会塌到 0 的那一段被抬起来。

### 诊断

`balloonctl retreat [--write false]`。数据由物理线程算进 `WorldSnapshot.retreatDiagnostics`
（IF-2 口径：跨线程只走快照），应用层 `RetreatDiagnostics.report/write` 只排版，**不重算任何判据**。
落盘 `~/Library/Logs/BalloonSpace/retreat-state-<时间>.log`，与 `display-state` 同目录同风格。
逐球输出：层级、是不是用户显式摆的、贴住、退避与否、原因、进入退避的帧（`tick`）、已退避秒数、
致压窗口与其中仍在表里的那些、遮盖比/返回线、全窗重叠比/门限、致压窗重叠比/门限、拥挤度、
面积亏空、最坏挤压量、当前返回判据是否已成立，外加一句话结论。
其中一句话结论会直接把这次的缺陷说出来：
「**异常**：在非普通层却没有任何退避状态，四条返回判据都不会跑，它永远回不来」。

开销：便宜的量（矩形求和）对每只球都算；`standardAreaDeficit()`／`worstSqueezeFraction()`
这两个 O(顶点数) 的量只对**非普通层或退避中**的球现算，普通层的球直接读帧首
`applyCrowdingRetreat` 已经算过的那一份（新增 `BalloonInstance.frameAreaDeficit/frameWorstSqueeze`）。

## 6. 顺带修（编排者追加）：仅主屏强制硬边界

`AppDelegate.effectiveBoundaryMode(_:) = s.mainDisplayOnly ? .hard : s.multiDisplayMode`，
四个同步点全部经过它：`applyDisplaySelection()`（`displays.mode`）、启动建世界、
`released` 恢复建世界、`settingsChanged` 的 `.applySettings`，以及诊断快照。
`DisplayDiagnostics.analyze` 的 `boundaryModeMismatch` 跟着按「应当的模式」比，
否则仅主屏 + 软边界会被误报成漂移。

## 7. 追加：「只开仅主屏时窗口对气球完全不起作用」（需求方2026-09-18，上下双屏、主屏在下方小屏）

**根因未确认。** 本机只有一块屏，`WindowTracker.refresh()` 读的是真实 `CGWindowListCopyWindowInfo`
与 `NSScreen`，离屏摆不出真窗口。做了三件事：

**(一) 把坐标换算抽成纯函数并按两种布局逐条验过，口径是对的。**
新增 `WindowTracker.mainScreenTopPoints(screens:)`、`pointsFrame(cgBounds:mainScreenTop:insetPoints:)`、
`isFullScreen(_:screens:)`（口径与改前逐位相同，只是可测了，理由与决策184 对 `velocity` 做的一样）。
`WindowTrackerLayoutTests` 9 项覆盖：上下布局主屏在下（1512×982 下、2560×1440 上）、
上下布局主屏在上、左右布局，各验「主屏上的窗口换算完仍落在主屏允许区域内」；
另验副屏窗口落到主屏上沿之上、内缩与 y 翻转的先后、全屏判定、速度历史清空。
**全部通过——所以「上下布局不翻 y 就把两屏对调」这个首要假设，在屏幕列表正常的前提下不成立。**

**(二) 找到两处真缺陷，都在这条路径上，都已改。**

| 缺陷 | 位置（改前） | 后果 |
|---|---|---|
| 主屏上沿的退路取 `NSScreen.main`，那是「**键窗口所在的屏**」，不是主屏 | `WindowTracker.swift:229` | 本应用是菜单栏应用、常常一个键窗口都没有，这时 `NSScreen.main` 给的是**光标所在的屏**。上下布局里光标一到上面那块 2560×1440，这个常数就从 982 变成 2422，**整张窗口表在世界坐标里上移 1440 pt**——窗口全部落到主屏区域之外。症状与需求方描述一致，而且会随光标所在的屏时好时坏 |
| `NSScreen.screens` / `NSScreen.main` 在**追踪线程**上读 | 同上，`refresh()` 里 | `NSScreen` 是主线程 API。拿到空数组时 `mainScreenTop = 0`，所有窗口的 y 变成负的，同样是「窗口完全不起作用」 |

改法：屏幕几何改由 `AppDelegate` 在主线程抓好缓存（`cachedScreenProbes`，启动／屏幕参数变化／
显示相关设置变更三处刷新），追踪线程只读这份缓存；退路改成「原点在 (0,0) 的屏 → 包含原点的屏 →
最高的那块」，不再碰 `NSScreen.main`。

**为什么这两条能解释「只有开仅主屏时才坏」**（这一段是**推测**，没有实测）：常数错 1440 pt 之后，
窗口全部落在主屏区域**上方**。关掉仅主屏时允许区域覆盖两块屏，气球会跑到上面那块屏去，
仍然会撞到（错位到上屏的）窗口，所以「看起来一切正常」；打开仅主屏后气球被关在下面那块小屏里，
错位的窗口一个都够不着，于是「完全不起作用」。

**(三) 给需求方一条能当场判定的命令。** `balloonctl windows` 增加四项：
`mainScreenTopPoints`（就是那个常数）、`mainDisplayOnly`、`screens`（各屏的 AppKit 矩形与谁是主屏）、
`regions`（参与的允许区域，屏幕点）、`windowsOutsideRegions`（落在所有区域之外的窗口数）。
**仅主屏时 `windowsOutsideRegions` 等于窗口总数，就坐实了换算错位**；
若 `mainScreenTopPoints` 不等于主屏高度（他那台应当是 982），就是上面第一条。

**未做**：真机验证（需要双屏，且不能开窗口打扰需求方正在进行的测试）。

## 8. 另两条新反馈的落点（记录，不做）

- **窗口快照 30／60 Hz 与物理 60 Hz 之间的搬运一口气施加**：`PhysicsWorld.swift` 的
  `frameWindows` 组装处（`movement = w.frame.center - prev.center`，约 2025-2030 行）
  与 `ContactSolver` 的扫掠／`transportOnlyNewPenetration`（决策172）。
  窗口两帧之间的位移被当成一个整块位移在**一个子步**里施加，采样率越低这一块越大。
- **决策181 的位移上限不拦窗口接触修正**：`clampFrameDisplacement()` 只在
  「退避限速窗口内」或「刚进普通层的 0.35 s 内」生效（`PhysicsWorld.swift` 的
  `guard (b.retreat.isRetreated && b.retreat.speedLimitRemaining > 0) || b.normalLayerEntryRemaining > 0`），
  普通层常态下窗口接触把球推多远都不进这道闸。这是决策181 有意收窄的作用域，改它要重做那一轮的 A/B。

## 9. 层级与点击穿透的现有口径（交给改 `LayerManager` 的那位）

需求方反馈「后层的球仍会截住前面窗口的点击并被临时提到前台」。现有口径：

1. `LayerManager.updateClickThrough(at:)`（`LayerManager.swift:313-320`）：
   `interactive = capture && s.layer != .behind && s.screenFrame.contains(screenPoint)`，
   然后 `window.ignoresMouseEvents = !interactive`。
   **后层表面自己确实不收事件**，但 `capture` 为真时**同一块屏的普通层与前方层表面都会变成可交互**，
   而那两张表面是整屏大的 → 点击被覆盖窗口吞掉。
2. `capture = InputRouter.shouldCapture(at:)`（`InputRouter.swift:106-108`）
   `= captureEverything || gesture != nil || menuOpen || balloon(at:) != nil`。
   `balloon(at:)`（`InputRouter.swift:99-103`）走 `BalloonHitTest.topmost`，
   **对所有层级的气球一视同仁**（`HitTest.swift:21-28` 的 `layerOrder` 只决定谁在上，不排除后层），
   而且**完全不知道窗口的存在**。所以「光标下有一只后层气球」就足以让覆盖窗口吃掉这次点击。
3. 吃掉之后 `InteractiveView.mouseDown` → `InputRouter.mouseDown` → 左键发 `.grabBegin`
   → `PhysicsWorld.apply` 里「点中正在退避的气球就提到最前层」（`grabBegin` 分支）。
   这一下自决策187 起**是临时的**：`grabEnd`／`surfaceForceEnd` 经 `restoreGrabPromotedLayer` 还回去。
   右键自决策182 起不发 `grabBegin`（`InputRouter.swift:166-176`），所以只有左键与球皮外力会前移。

要修需要的两样东西现在都拿得到，但都没有成文契约，建议一并补：

- **窗口表**：`AppDelegate.latestObstacles.windows`（`lock` 保护）。`InputRouter` 目前只拿得到
  `snapshot()`，要把窗口表也接进去。
- **窗口的 z 序**：`WindowObstacle` **没有**这个字段。`CGWindowListCopyWindowInfo([.optionOnScreenOnly])`
  返回的是**前到后**的顺序，`WindowTracker.refresh()` 按原顺序追加到 `obstacles`，
  所以数组下标目前隐含就是 z 序——但这只是实现巧合，没有写进任何注释或测试，
  真要用它判「气球和窗口谁在上」应当先把它变成显式字段。

## 10. 验收

见回报正文。原始输出：`raw/matrix-before.md`、`raw/matrix-after.md`、
`raw/retreat_matrix_main.swift`、`raw/swift-reference-run-agent.json`。

---

# 第三位接手（2026-09-18 午后）：续做记录

前两位分别被会话回滚与额度限制杀掉。接手时工作树里是它们未提交但能编译的半成品，
上面第 1 到 9 节是它们写的，逐条复核后**全部续用**，只补了一处编译错误
（`QuietWakeLatchTests.swift:52` 把 `decision.allActive` 当成 `[Reason]` 用，
它实际是 `[ReasonVerdict]`，改成 `contains { $0.reason == .allQuiet }`）。

## 11. 「拥挤」判据的窗口覆盖**重复计**（双屏轨转来的发现，本轮修）

### 真因

`PhysicsWorld.windowLayerCrowding()` 原来把每个窗口**裁剪到允许区域之后的面积直接求和**
当作「被窗口盖掉的面积」（改前 `Sources/BalloonCore/PhysicsWorld.swift:2303-2308`）。
那一段的注释还写着「重叠会被重复计，因此对并集是偏大的估计，判据偏保守（更早退避），
这正是需要的方向」——**在小屏上这不是偏保守，是恒真**：

```
free = max(regionArea - min(covered, regionArea), 0)
if free <= 1e-9 { return .infinity }
```

求和一旦越过屏幕面积，`min` 把它夹到 `regionArea`，`free` 变成 0，拥挤度变成 `.infinity`，
于是 `windowLayerCrowding() > 1.0` 恒成立、**与气球有多大、有几只完全无关**，
而且窗口怎么挪都解除不了。桌面上的窗口天然层层重叠，越过一整屏是常态。

### 量化（`WindowCrowdingUnionTests.testOverlappingWindowsOverCountTheCoveredArea`，实测）

主屏取 1512×982 pt（需求方那台的主屏，映射成 2.317 × 1.506 m，与退避矩阵同口径）：

| 摆法 | 求和 `covered` | 真并集 | 倍数 | 改前 `free` | 改后 `free` |
|---|---|---|---|---|---|
| 两个半屏窗口叠 20% | 1.199 屏 | 0.999 屏 | 1.20 | 0.0000 屏 | 0.0008 屏 |
| 浏览器＋编辑器＋终端互相压着（常态） | 1.693 屏 | 0.821 屏 | **2.06** | 0.0000 屏 | 0.179 屏 |
| 同一 App 的三个近重合窗口 | 1.413 屏 | 0.503 屏 | **2.81** | 0.0000 屏 | 0.497 屏 |

后两行的真并集只有 0.821 / 0.503 屏，屏幕其实空着一大半。

**「改前」那一列要说清是实测还是推导**：求和值（1.199 / 1.693 / 1.413 屏）是**实测**，
`free` 那一列是把它代进改前那三行算术得到的——
`free = max(regionArea - min(covered, regionArea), 0)`，`covered ≥ regionArea` 时恒为 0，
随后 `if free <= 1e-9 { return .infinity }`。这是**确定性算术**，没有别的分支，
但它不是「把改前的二进制跑起来量的」（改前的 `PhysicsWorld` 缺 `layerIsExplicit`，
与本轨其余改动编不到一起，单独回退一个函数去跑没有意义）。

端到端（`testOrdinaryOverlappingDesktopDoesNotCrowdEveryBalloonAway`，三只球跑 300 帧，**实测**）：
「三窗常态」下改后 `free = 0.179` 屏、**拥挤度 0.2332**（门限 1.0），没有一只球因「拥挤」退避；
同一份窗口表按改前那三行算术是 `free = 0` → `.infinity`。

双屏轨在真实窗口表上独立算过同一件事（`data/investigations/vertical-dual-display/README.md` 第九节）：
同一份窗口表按重复计口径两种配置都判 `.infinity`，按并集口径是 0.386 与 0.051。
两条路径结论一致。

### 改法

新增 `PhysicsWorld.rectUnionArea(_:clippedTo:)`：坐标压缩加逐竖条 y 区间归并，
O(n² log n)，n 是普通层窗口数。结果在 `step()` 里随窗口表算一次存进 `lastWindowUnionArea`
（`windowLayerCrowding()` 一帧要被读三次：帧首 `applyCrowdingRetreat`、帧末 `endFrame`、
出快照时的诊断），`windowLayerCrowding()` 改读这份缓存。

**不相交时并集恒等于求和**，所以单窗口与互不重叠的既有场景**逐位不变**——这一条有用例
（`testDisjointWindowsEqualTheOldSum`），也被两处独立验证坐实：

- `CoveredScreenTests` 9 项全过，其中 0.96 全退（`testExtremeCoverageStillRetreats`）
  与 `testOrdinaryWindowCoverageSquashesButDoesNotRetreat` 都是**单窗口**场景，未受影响。
- 第 2 节那张 25 格返回矩阵用改后的内核重跑，与 `raw/matrix-after.md`
  **逐字节相同**（`diff` 无输出），新输出 `raw/matrix-after-crowding-union.md`。

反向守门 `testTrulyFullScreenStillCrowds`：四块窗口互不重叠拼满整屏时并集正好等于一整屏，
拥挤判据仍然成立——换成并集口径之后最怕的是「再也压不出拥挤」，这条钉住那一头。

并集算法本身另有 4 条用例（两矩形闭式解、完全重合只算一遍、裁剪、随机矩形对栅格参照），
其中随机用例用一份 1200×800 的栅格做**独立参照**，与坐标压缩不共用一行代码。

## 12. `balloonctl retreat` 用法

```
balloonctl retreat              # 打印逐只气球的退避诊断，并写 ~/Library/Logs/BalloonSpace/retreat-state-<时间>.log
balloonctl retreat --write false   # 只打印不落盘
balloonctl retreat --raw           # 原始 JSON（逐球字段见 IPCCommands.retreatIPCValue）
```

气球卡在窗口后面回不来时跑第一条，把它打印出来的那个文件发出来即可。
报告里「== 结论 ==」一段只列**需要看的那几只**（非普通层、且不是用户显式摆的、也不是贴住的），
本次缺陷在那里会直接写成一句话：「**异常**：在非普通层却没有任何退避状态，
四条返回判据都不会跑，它永远回不来」。

## 13. 本轮重跑的验收数字（2026-09-18 午后，全部实测）

前一位启动的那一轮验收跨了编辑、结果不可信，这里是**在当前工作树上从头重跑**的。
本机同时有另外五到十路 agent 在跑测试，耗时列只说明「跑过了」，不作性能对照
（`CoveredScreenTests` 的 2026-09-18 全量基线是 854.8 s，本轮 2208 s，差异全部来自 CPU 争用）。

### 核心（`swift test --filter`，共 **66 项 0 失败**，2995.8 s）

| 套件 | 执行 | 失败 |
|---|---|---|
| `CoveredScreenTests` | 9 | 0 |
| `RetreatCoverageTests` | 5 | 0 |
| `SqueezeReleaseThresholdTests` | 2 | 0 |
| `SpawnFitTests` | 6 | 0 |
| `FrameDisplacementCapTests` | 6 | 0 |
| `ContactTests` | 4 | 0 |
| `WorldTests` | 13 | 0 |
| `LegacyPhysicsWorldTests` | 5 | 0 |
| `RetreatRestoreTests`（本轨新增） | 8 | 0 |
| `WindowCrowdingUnionTests`（本轮新增） | 8 | 0 |

`CoveredScreenTests` 的两条点名用例都过：`testExtremeCoverageStillRetreats`（0.96 全退）466.8 s、
`testOrdinaryWindowCoverageSquashesButDoesNotRetreat` 953.1 s。

### 应用层（共 **102 项 0 失败**，557.1 s）

| 套件 | 执行 | 失败 |
|---|---|---|
| `PersistenceAndIPCTests` | 23 | 0 |
| `MultiDisplayTests` | 14 | 0 |
| `DisplayRebuildTests` | 4 | 0 |
| `MainDisplayOnlyBoundaryTests`（本轨新增） | 4 | 0 |
| `WindowTrackerLayoutTests`（本轨新增） | 9 | 0 |
| `PowerGovernorTests` | 32 | 0 |
| `QuietMotionDetectorTests` | 10 | 0 |
| `QuietWakeLatchTests`（本轨新增） | 6 | 0 |

### A 到 E

隔离快照口径：`git archive HEAD` 展开后**只覆盖本轨的四个核心文件**
（`PhysicsWorld`／`RetreatStateMachine`／`WorldCommand`／`WorldSnapshot`），
再 `amalgamate.py` → `swiftc -O` → `A B C D E --time`。

- `compare_reference.py`：**68 项 0 失败**（`raw/p1-ref-agent-p3.md`）。
- 规范化 md5 **`5f3d81379cfd2a76207b7d702f27de96`**，与 `data/tests/swift-reference-run-2026-09-17.json`
  在同一套规范化下**逐位相同**。输出 `raw/swift-reference-run-agent-p3.json`。
- **md5 的口径写清楚**（`PROJECT_STATUS.md` 第二十九批只写了「json sort_keys」，照那样算不出这个数）：
  递归删掉所有 `elapsedSeconds` 键，然后
  `json.dumps(obj, sort_keys=True, separators=(",", ":"))`，再对 UTF-8 字节取 md5。
  不加 `separators`（即默认的 `", "`／`": "`）得到的是另一套口径的 `bdcf5a12deee0385682f45ed7305dacd`，
  两者对应同一份基线。

### 返回矩阵

用改后的内核重跑 `raw/retreat_matrix_main.swift`，输出 `raw/matrix-after-crowding-union.md`，
与前一位的 `raw/matrix-after.md` **逐字节相同**——并集口径的改动对那 25 格没有任何影响
（矩阵里的场景都是单窗口或互不重叠的窗口，并集恒等于求和）。
改前／改后的差异仍然只有第 2 节记的那两处（存档恢复路径、遮盖门限恒真检查）。

## 14. 需要落到别人文件的 hunk：核对结果

上一位与更早几条轨留下的 hunk，本轮逐条核对（按「现在的代码里在不在」判，不是按文档判）：

| 来源 | 要落到 | 状态 |
|---|---|---|
| 双屏轨：`windowLayerCrowding` 重叠重复计 | `PhysicsWorld.swift`（本轨） | **本轮已落**（第 11 节）。双屏轨 README 第九节已注明不再重复改 |
| 图标轨：`statusBarIcon()` 换 rabbit-cookie 剪影模板图 | `AppDelegate.swift`（本轨） | **本轮已落**。资产与 `build_app.sh` 的拷贝那一段是图标轨做好的，契约写在 `build_app.sh:75-76`（按文件名 `MenuBarIcon` 从 bundle 找、`@2x` 走标准倍率命名）；这里按 `NSImage(named:)` 接，18 pt，`isTemplate = true`，bundle 里没有资产时退回原来的 SF Symbol（`swift run` 直接跑时行为逐位不变） |
| EDR 轨：`settingsChanged` 加 `edrHighlightsEnabled` 判据 | `AppDelegate.swift`（本轨） | 已落（`AppDelegate.swift:1789`） |
| EDR 轨：`applyLightingSettings` 同步 `layers.edrHighlightsEnabled` | `AppDelegate.swift`（本轨） | 已落（`AppDelegate.swift:1693`） |
| 节能批二：`PhysicsWorld.step` 加 `maxSubsteps` 参数 | `PhysicsWorld.swift`（本轨） | 已落（`PhysicsWorld.swift:244`、`290`，调用侧 `AppDelegate.swift:724-740`） |
| 挤压返回门限轨：`observeRetreated` 改用 `squeezeReleaseMaxOverlap` | `PhysicsWorld.swift`（本轨） | 已落（`PhysicsWorld.swift:2443-2444`） |
| notes 轨：把 `selfPenetrationFade` 从 `SoftBalloon.deformationBrake` 搬进 `applyGrabSpring` | `PhysicsWorld.swift`（本轨）**＋** `SoftBalloon.swift`（notes 轨） | **未落，有意不落**。这是纯整洁性重构（notes 轨自己实测两种写法在按压守门与 `--pressdrag` 上逐位相同），而且**必须两个文件同时改**，其中一个正被 notes 轨改着。留给编排者在两轨都交出文件之后合并 |
| 颈根接触轨：把参数搬进 `PhysicsSettings` | `PhysicsSettings.swift`（都不是本轨） | 未落，不在本轨归属 |
