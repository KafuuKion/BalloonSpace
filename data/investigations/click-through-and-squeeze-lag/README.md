# 后层退避球抢前方窗口点击（缺陷A）＋ 窗口挤压延迟与瞬移（缺陷B）

需求方 2026-09-18 实机验收 1.0.0 的第 6 条与第 10 条。分支 `worktree-agent-aefed3c70671339f5`（基于 `d738a09`）。
本文件里凡标「实测」的都是本机跑出来的数字，凡标「推测」的都是没有实测支撑的判断。

## 1. 根因

### A：后层退避中的气球抢前方窗口的点击

`Sources/BalloonSpace/LayerManager.swift:282`（改前）：

```swift
let capture = router.shouldCapture(at: screenPoint)
for s in surfaces {
    let interactive = capture && s.layer != .behind && s.screenFrame.contains(screenPoint)
    ...
}
```

`InputRouter.shouldCapture` 只答「光标下有没有球」，**不看那只球在哪一层**。
`BalloonHitTest.topmost`（`Sources/BalloonCore/HitTest.swift:22`）的层序是 前 → 普通 → 后，
后方层的球照样算命中；于是一只退避到窗口**后面**的球，只要光标落在它身上，就会把**普通层与前层**
两张表面的 `ignoresMouseEvents` 一起关掉。这两张表面盖在窗口**之上**，点击因此被它们吃掉、
进 `InputRouter.mouseDown`，`grabBegin` 再把球提到 `.front`（决策187／`PhysicsWorld.swift:303` 那段）
挡住窗口，松开才还回去——正是需求方描述的「被临时提到前台挡住窗口、松开即回」。

**改法**：把判据抽成纯值函数 `LayerManager.clickThroughFlags`，只否决「因为光标下有球」这一条理由：
命中的是 `.behind` 层的球、且光标的世界点落在某个 `layer == .normal` 的窗口矩形里时，
三张表面全部保持穿透。其余一概不变——

- 前层／普通层的球不受影响（它们画在窗口之上）；
- 同一点前层也有球时 `topmost` 先返回前层那只，以球为准；
- 手势进行中／右键菜单开着／「连接」拾取模式（新抽出的 `InputRouter.capturesRegardlessOfHit`）一律照收，
  否则一个已经开始的拖动会在球跑到窗口后面的那一刻丢掉后续事件、球永远粘在光标上；
- 窗口表为空（还没拿到第一份采样、或被设置过滤光）时不否决任何东西，等于回到改前行为。

配套：`AppDelegate.frameTick` 里 `layers.windows = latestObstacles.windows` 从渲染分支里**提到**
`updateClickThrough` 之前。原来它只在 `renderingSuspended == false` 的分支里刷，
节能暂停渲染期间窗口表会停在旧值上，分层判据就会按过时的窗口位置判。

### B：挤压延迟与瞬移

两处：

1. **搬运一口气施加**。`AppDelegate` 物理线程每轮从 `latestObstacles` 取一份窗口快照直接喂给
   `world.step`。`WindowTracker` 按 `captureHz` 采样（默认 30 Hz，节能静止档 `PowerGovernor.idleCaptureHz`
   降到 2 Hz），物理按 `physicsHz`（默认 60）推进，**同一份快照被连续几个物理帧消费**，
   两次采样之间的窗口位移于是在换快照的那一帧被当成一次搬运全额施加
   （`SoftBalloon.resolveContact` 的「新增穿透」在那一帧等于整段位移，决策172；
   采样间扫掠 `PhysicsWorld.projectWindows` 的 `teleport` 同理）。
2. **决策181 的位移闸够不着这条路径**。`PhysicsWorld.clampFrameDisplacement`（`PhysicsWorld.swift:861` 一带）
   的作用域是「正在退避中的限速窗口」与「刚进普通层的 0.35 s」两段；
   球一直在普通层、被窗口推着走这一条，`retreat.isRetreated` 为假、`normalLayerEntryRemaining` 为 0，
   两个条件都不成立。

**改法**（三件，互不重叠）：

1. `Sources/BalloonCore/WindowFrameInterpolation.swift`：`WindowFrameInterpolator`，纯值变换。
   记住上一物理帧真正喂进去的矩形（`presented`），每来一份新采样就开一段「从当前呈现位置走到新采样位置」
   的插值，时长取**真实采样间隔**（两份快照 `timestamp` 差分，不是猜的），随后每个物理帧按本帧的 `dt` 推进。
   `previousFrame` 换成上一帧真正呈现过的矩形（否则采样间扫掠与 `windowContactRamp` 会按整段位移再走一次，
   等于白插值）；`velocity` 照抄原始采样值（窗口真实速度不因插值而变）。
   放在 `BalloonCore` 是为了 `band_main` 的 amalgamate 能直接用来量改前改后；接线在 `AppDelegate` 物理线程，
   `dt` 用喂给世界的 `realElapsedForStep`（与 `world.step` 同一把尺子，`idle` 档的慢动作世界里才不会跑快）。
2. 静止判据改看**插值前**的真实量：`windowsChanged = raw.windows != previousWindows
   || WindowFrameInterpolator.anyWindowMoving(raw.windows)`。只看第一条不够——2 Hz 采样下一份快照要被 30 个
   物理帧消费，其中 29 帧「窗口表没变」，静止判据会在窗口**正在被拖动**时成立、采样再降一档；
   只看第二条也不够——窗口瞬间跳位时差分速度可能落在 epsilon 以内，但窗口表实实在在变了。
3. `PhysicsSettings.maxContactTransportPerFrame`（默认 40 mm，可调，取无穷即关）＋
   `PhysicsWorld.clampContactTransport()`，来路记成 `.contactTransport`，写进决策181 既有的
   `frameDisplacementClampLog`。它是**兜底**，不是主对策：插值管不到的路径（采样真断了一大段、
   窗口瞬间跳到别处、显示器重排把窗口表整体平移）仍然会一口气推一大段。
   **两道闸严格互斥**：`isInFrameDisplacementClampScope` 由两处共用，决策181 管得着的两段（退避限速窗口内、
   刚进普通层的 0.35 s）这道闸一律不插手，哪怕用户把决策181 那档调成无穷大；
   反过来这道闸只认 `frameContacts` 里 `windowID != nil` 的观测，屏幕边墙与气球间接触不算
   （那是决策147 说的不该碰的刚体运动）。**决策181 的作用域一个字符没改。**

   **实际生效的上限是「设定值」与「这一帧接触到的窗口自己走过的距离（`velocity × frameDt`）」取大者**。
   写死 40 mm 的第一版把 `WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse`
   打挂了（决策172 采样间扫掠的既有契约：窗口 54 m/s、一帧跨过 0.9 m，顶点要被搬到窗口前沿之外；
   夹到 40 mm 之后最左顶点停在 1.213 而不是 >1.5）。取大者之后：贴着窗口走的球本来就可以跟窗口一样快，
   这是合法搬运；要拦的是「位置一口气跳了一大段，而窗口报出来的速度根本没那么快」——
   采样间搬运的特征正是位移远大于 `velocity × frameDt`（2 Hz 静止档下差 15 倍）。
   产品里 30 Hz 采样、窗口 600 点每秒时一次采样位移只有 27 mm，这道闸根本不响；
   静止档 2 Hz 同样速度时一次采样位移 204 mm、`velocity × frameDt` 只有 6.8 mm，夹到 40 mm。

跨线程的一次性不连续（换算比例变化、追踪线程从冻结恢复——原来就在这两处调
`tracker.resetVelocityHistory()`）新增 `pendingObstacleDiscontinuity` 标志，物理线程消费后对插值器
`reset()`，否则它会拿旧比例下的呈现位置当新一段插值的起点。

## 2. 改前／改后实测（`scripts/dev/band_main.swift`，本机）

口径：屏上「点」换世界「米」用 `bandPointsPerMeter = 735.7`（与 `LayerManager.globalLight` 注释同一个数）。
采样 30 Hz、物理 60 Hz。**改前** ＝ `--capture-hz 30 --transport-cap inf`（不插值、关搬运闸）；
**改后** ＝ `--capture-hz 30 --interpolate`（插值＋出厂 40 mm 搬运闸）。
「更新间隔」＝窗口真在动的那些帧里，**喂进物理的**窗口矩形平均多少帧才变一次（1.00 ＝ 每帧都在变）。

### 2.1 `--sweep` 等位移（窗口横扫 1.36 m 就停，日常那种「窗口扫一下」）

原始输出：`sweep_{100,300,600}_{before,after}.txt`。

| 窗口速度 | 单帧位移峰值 改前→改后 | 均值 改前→改后 | 更新间隔 改前→改后 | >40 mm 尖峰 改前→改后 |
|---|---|---|---|---|
| 100 点每秒 | 1.3 → 1.3 mm | 0.43 → 0.42 mm | 2.00 → 1.00 帧 | 0 → 0 |
| 300 点每秒 | 10.3 → **1.5** mm | 1.70 → 0.84 mm | 2.01 → 1.01 帧 | 0 → 0 |
| 600 点每秒 | 17.9 → 16.8 mm | 1.96 → 2.45 mm | 2.02 → 1.01 帧 | 0 → 0 |

### 2.2 `--sweep` 全穿越（窗口一路扫出屏幕，把球顶在右墙上埋住再放开；极端档）

原始输出：`cross_{100,300,600}_{before,after}.txt`。

| 窗口速度 | 单帧位移峰值 改前→改后 | 均值 改前→改后 | 更新间隔 改前→改后 | >40 mm 尖峰 改前→改后 |
|---|---|---|---|---|
| 100 点每秒 | 1.3 → 1.3 mm | 0.43 → 0.42 mm | 2.00 → 1.00 帧 | 0 → 0 |
| 300 点每秒 | 75.8 → **3.5** mm | 9.14 → 1.79 mm | 2.00 → 1.00 帧 | 18 → **0** |
| 600 点每秒 | 101.2 → 78.4 mm | 5.55 → 6.86 mm | 2.00 → 1.00 帧 | 14 → 13 |

### 2.3 `--grow`（窗口下边缘往下压住停在底墙上的球）

原始输出：`grow_{100,300,600}_{before,after}.txt`。窗口只在前几百毫秒里动，后面几百帧不动，
所以峰值分「全程」与「窗口在动的那一段」两栏。

| 窗口边缘速度 | 峰值(窗口在动) 改前→改后 | 均值(窗口在动) 改前→改后 | 更新间隔 改前→改后 | >40 mm 尖峰 |
|---|---|---|---|---|
| 100 点每秒 | 40.0 → 40.0 mm | 7.32 → 7.19 mm | 2.01 → 1.00 帧 | 0 → 0 |
| 300 点每秒 | 40.0 → 40.0 mm | 13.45 → 14.18 mm | 2.00 → 1.01 帧 | 0 → 0 |
| 600 点每秒 | 40.0 → 40.0 mm | 13.34 → 13.23 mm | 2.05 → 1.03 帧 | 0 → 0 |

### 2.4 静止档那一挡（2 Hz 采样，旁证）

原始输出：`quiet2hz_{before,after}.txt`（300 点每秒、200 帧）。

| | 峰值 | 均值 | 更新间隔 |
|---|---|---|---|
| 改前 | 10.0 mm | 0.98 mm | 33.17 帧 |
| 改后 | 1.3 mm | 0.70 mm | 1.17 帧 |

### 2.5 怎么读这些数（实测与推测分开）

- **更新间隔**：全部六档从约 2 帧降到约 1 帧（2 Hz 那一挡 33.17 → 1.17），达成目标。**实测。**
- **>40 mm 尖峰**：等位移 `--sweep` 与 `--grow` 六档全部为 0；全穿越 300 点每秒那一档 18 → 0。
  **唯一没达成的是全穿越 600 点每秒：13 次、峰值 78.4 mm。** **实测。**
- 600 点每秒全穿越那一档的峰值出现在第 236 帧，而本次记到的 `.contactTransport` 夹住都在第 331 帧以后；
  同一次运行里第 240 帧的遮盖比只有 0.024（球几乎已经不在窗口里了）。据此**推测**：
  这个峰值是「窗口整个扫过去、把埋在里面的球从另一侧挤出来之后的自由飞行」，
  也就是决策147 明确说过不该夹的刚体运动，两道闸都**故意**够不着它。没有直接证据（没有逐帧打
  「这一帧有没有窗口接触」），要坐实得再跑一次带逐帧接触计数的版本。
- `--grow` 三档的峰值改前改后都正好是 40.0 mm：那一下是**退避／返回**事件，
  由决策181 的闸夹到 40.0（`位移闸夹住19到21次`），与本次要修的搬运不是同一回事。
  这个场景因此只能证明「更新间隔从 2 帧回到 1 帧」，证明不了搬运峰值的改善。**实测。**
- 均值在几档里改后略**升**（等位移 600：1.96 → 2.45 mm；全穿越 600：5.55 → 6.86 mm）。
  合理：插值把同样的总位移从「几帧跳完、其余帧不动」摊成「每帧都走一点」，均值必然上去、峰值下来。
  总位移不变这一条在单测 `testInterpolationAlsoCoversTheTwoHertzQuietBand` 里钉了。

## 3. 改了哪些文件

| 文件 | 改动 |
|---|---|
| `Sources/BalloonCore/WindowFrameInterpolation.swift` | 新增 `WindowFrameInterpolator`（前一位 agent 起的头，本次补完收尾吸附与测试） |
| `Sources/BalloonCore/PhysicsSettings.swift` | 新增 `maxContactTransportPerFrame`（默认 0.040 m） |
| `Sources/BalloonCore/PhysicsWorld.swift` | 新增 `.contactTransport` 来路、`clampContactTransport()`、`isInFrameDisplacementClampScope()`、`recordDisplacementClamp()`；`step` 末尾接线 |
| `Sources/BalloonSpace/InputRouter.swift` | 新增 `balloonLayer(at:)`、`capturesRegardlessOfHit` |
| `Sources/BalloonSpace/LayerManager.swift` | 新增纯值判据 `clickThroughFlags`，`updateClickThrough` 改走它 |
| `Sources/BalloonSpace/AppDelegate.swift` | 插值器接线、`windowsChanged` 改看原始快照、`pendingObstacleDiscontinuity`、`layers.windows` 提前刷新 |
| `scripts/dev/band_main.swift` | 新增 `BandCapture`／`BandTransportStats`／`--capture-hz`／`--interpolate`／`--transport-cap`／`--speed-points`／`--edge-speed-points`／`--frames`（sweep） |
| `Tests/BalloonCoreTests/WindowFrameInterpolationTests.swift` | 新增 10 项 |
| `Tests/BalloonCoreTests/FrameDisplacementCapTests.swift` | 6 → 11 项（新增接触搬运闸 5 项） |
| `Tests/BalloonSpaceTests/ClickThroughLayerTests.swift` | 新增 9 项 |
| `Tests/BalloonSpaceTests/QuietMotionDetectorTests.swift` | 10 → 13 项 |

## 4. 验收

A 到 E 与 `press_main --throwtest` 的对照口径：用工作树里的 `scripts/dev/amalgamate.py` 合并、
`swiftc -O` 编、跑；改前的二进制取自改动**之前**的同一套流程（改前改后各编一次，不是同一个二进制）。

| 项 | 改前 | 改后 | 结论 |
|---|---|---|---|
| 参考试验 A 到 E（`json.dumps(sort_keys=True)` 规范化、去 `elapsedSeconds`）md5 | `5f3d81379cfd2a76207b7d702f27de96` | `5f3d81379cfd2a76207b7d702f27de96` | 逐位不变 |
| `press_main --throwtest round --puffs 2` 整份输出 md5 | `8bc1524456dc767124267fa23aca7350` | `8bc1524456dc767124267fa23aca7350` | 逐字节相同 |

### 测试结果（本机，`swift test --disable-sandbox --jobs 3`，逐套件单独跑）

| 套件 | 执行 | 失败 | 秒 |
|---|---|---|---|
| `CoveredScreenTests` | 9 | 0 | 1068.4 |
| `RetreatCoverageTests` | 5 | 0 | 45.4 |
| `FrameDisplacementCapTests`（6 → 12） | 12 | 0 | 547.1 |
| `ContactTests` | 4 | 0 | 0.5 |
| `SurfaceForceTests` | 13 | 0 | 117.6 |
| `WorldTests` | 13 | 0 | 44.7 |
| `LegacyPhysicsWorldTests` | 5 | 0 | 0.004 |
| `QuietMotionDetectorTests`（10 → 13） | 13 | 0 | 0.004 |
| `PowerGovernorTests` | 32 | 0 | 0.008 |
| `ScaleChangeFollowersTests` | 5 | 0 | 0.005 |
| `MultiDisplayTests` | 14 | 0 | 382.7 |
| `ClickThroughLayerTests`（新增） | 9 | 0 | 0.004 |
| `WindowFrameInterpolationTests`（新增） | 10 | 0 | 0.004 |

### 中途踩到的两条（记下来免得再踩）

1. **接触搬运闸的第一版写死 40 mm，把 `WorldTests` 第 4 条打挂了**（决策172 采样间扫掠契约，
   最左顶点 1.213 而不是 >1.5）。改成「设定值与窗口自己那一帧走过的距离取大者」之后契约恢复，
   `FrameDisplacementCapTests.testCapNeverFallsBelowTheWindowsOwnTravel` 用同一份构造把这条钉住。
2. **位置闸管不到脱离接触之后的自由飞行**：它只平移位置与上一帧位置，`endSubstep` 回算好的速度不动
   （决策181 那道同样如此）。被一次大搬运加速的球在脱离接触之后仍会以那个速度飞几帧
   （实测接触帧夹到 40 mm 之后，紧接着的两帧仍有 75、70 mm）。要管那一段只能夹刚体速度，
   而那正是决策147 判过不能加的东西——与决策181 末段「退避后 30 帧仍飞约 1 m」是同一件未决事项。
   测试因此分成 `peakWithContact`（这道闸的契约）与 `peakAfterRelease`（不在契约内，只作记录）。

## 5. 没做完的

- 全穿越 600 点每秒那一档仍有 13 次 >40 mm（见 2.5，推测是脱困后的自由飞行，未取直接证据）。
- 插值的代价是**至多一个采样间隔的滞后**（呈现值落在真实位置之后，30 Hz 采样时约 2 帧）。
  这是把「一次跳完」换成「逐帧走完」必然的代价，没有实机观感验证——机器锁屏、开不了窗口。
- `maxContactTransportPerFrame` 只做成了 `PhysicsSettings` 的字段，**没有接到设置界面**
  （决策181 的 `maxFrameDisplacement` 在设置里可调，这一项与它并列，日后应当一起放出来）。
- 缺陷A 的修复全部是离屏纯值验证，真机上「点窗口不再被气球抢」没有验过。
