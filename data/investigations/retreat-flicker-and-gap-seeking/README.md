# 退避闪动与钻缝（需求方 1.1.0 实机反馈第 4、5 条）

调查日期：2026-09-18 夜。分支 `worktree-agent-a8b0be03bca34e954`，从 main `5afcee9` 分出。
探针 `scripts/dev/retreat_flicker_main.swift`，原始输出在 `raw/`。

需求方原话：

- (甲) 气球已能与窗口互动，但「主动恢复到窗口层」过于激进：窗口挤着气球时它**频繁跳动，观感接近闪动**；
  跳动的瞬间是未被挤压的形状。同时能看到**两帧共同绘制、透明度加倍**。
- (乙) 气球从屏幕上方被窗口挤压直到退避后，会寻找窗口之间**任何缝隙**主动挤进去，
  一瞬间把自己挤成不合理的形状，然后要么进入 (甲) 的闪动、要么退避成功继续下落。

## 一、结论先写

**实测确认的真因两条**：

1. **透明度加倍是决策203 的交接规则本身**（不是推测，是代码事实加测试事实）。
   `LayerManager.handoverKeys` 在换表面那一帧**把同一只球画在新旧两张表面上**，
   决策203 的注释写「只持续一帧，看不出来」。但两张表面是两个**半透明** `NSWindow`，
   由 WindowServer 叠加合成：同一只球画两遍，用户透明度 α 的球会被合成成 1-(1-α)²，
   α=0.5 时由 0.50 变成 0.75。换层越频繁这一下越显眼，正是需求方看到的
   「两帧共同绘制、透明度加倍」。1.1.0 的 `ClickFlickerTests` 有三条用例**正面钉着这个行为**
   （`…DrawsOnBothSurfaces…`），所以它不是回归、是当时定下的契约，这一轮把契约改了。

2. **退避层里的球每帧被 `driftOutOfCover` 平移，最大吃满决策181 的 40 mm 单帧位移帽，
   而「放它回去」的判据只问包围盒被窗口盖住多少、不问那里放不放得下它**（实测）。
   场景一 round 的逐帧追踪（`raw/` 里 `--trace` 那次）：退避成立后连续 4 帧质心位移
   36／41／41／38 mm，球被推着离开窗口，重叠比一掉到门限以下就放回普通层。
   在只有一扇窗的构造里它就此逃掉；在需求方那种十七扇窗的屏幕上，
   「窗口外」只剩窗口之间的缝，这条平移就等于**主动把球推进最近的一条缝**。
   这是 (乙) 的机制。

**用数字推翻的两条**：

3. **「回去的那一刻窗口立刻重新挤它、形成定频振荡」在本轮三类几何里复现不出来。**
   21 格（3 场景 × 7 形状，每格 30 s）最高只有 **0.7 次换层每 10 s**，
   「回普通层之后 300 帧内又退避」**21 格全是 0 次**，
   「回去之后 120 帧的最小面积比」在有返回的 10 格里是 0.920 到 1.000。
   也就是说判据把球放回去的那些位置**确实是松开了的**。
   需求方看到的「频繁跳动」不来自单扇／双扇窗口的几何本身；
   要么来自更复杂的窗口布局（本轮没造出来），要么它本来就是第 1 条那个「透明度加倍」被看成了跳动。

4. **「返回判据该改量静止形状的覆盖比」这条改法是个空操作。**
   实现了（`RetreatStateMachine.restShapeReleaseEnabled`）并全表 A/B：
   21 格**逐位相同**。原因是退避层不与窗口碰撞，球在退避层里本来就是舒展的，
   `max(goalWidth, 当前包围盒)` 恒等于当前包围盒。旗子留着，默认关。

## 二、量了什么

探针三场景，七个形状全跑，每格 30 s（1800 帧）：

- `--press` 一扇窗口从屏幕上方匀速压下来（300 点每秒），压到球退避或压到设定深度就停住。
  **要有「深度」与「窗宽」两档才量得到东西**：一扇铺满屏宽、一压到底的窗口把球整只盖住，
  重叠比恒为 1.000，四条返回判据一条也不成立，球安静待在退避层，0 次换层（实测 round）。
  标准格取深度 0.95 球高、窗宽 0.45 屏。
- `--gap` 屏幕中部一条横带被两扇窗口铺满、正中留一条宽 0.5／0.7／0.9 倍球宽的竖缝，
  球从横带上方落下，再由一扇从天花板降下来的横带把它按下去。
  三扇窗一共只盖掉四成多屏幕，`windowLayerCrowding` 远在 1.0 以下——
  第一版用「从天花板到某处」的大矩形，三扇盖掉九成，成因全变成「拥挤」，量到的就不是要量的那条。
- `--slide` 球贴底墙靠左缘，一扇竖向罩住球全身、宽 0.45 屏的窗口左右来回（200 点每秒），
  最左把球顶在左墙上。本轮这一档**七个形状都没走到退避**（最小面积比 0.758 到 0.999），
  是一条合格的阴性对照。

每格记：换层次数与每 10 s 次数、换层那一帧的面积比、全程最小面积比、
**回到普通层之后 120 帧的最小面积比**、回去后 300 帧内的再退避次数、退避停留时长的 min/中位/max、
主要退避成因、以及 `--gap` 专有的「缝宽比／球身探进缝里时的最小面积比」。
面积比 = 1 - `standardAreaDeficit()`，未挤压为 1.000。

## 三、改前改后

**核心侧的默认值改动在这三类几何里逐位不改任何一个数**（`raw/before-all.txt` 与 `raw/after-all.txt`
除首行旗子说明外 `diff` 为空）。这是有意的：本轮核心侧加的是**上界**，不是新行为。

改前（= 改后，1.1.0 与本分支默认值同结果）：

### 场景一 窗口从上方压下再停住（300 点每秒，窗宽 0.45 屏，压入深度 0.95 球高）

| 形状 | 换层 | 每10s | 全程最小面积比 | 回去后120帧最小面积比 | 再退避 | 停留 min/中位/max s | 主因 |
|---|---|---|---|---|---|---|---|
| round | 2 | 0.7 | 0.183 | 0.999 | 0 | 0.63/0.63/0.63 | 压扁 |
| heart | 1 | 0.3 | 0.250 | - | 0 | 27.02/27.02/27.02 | 压扁 |
| bunny | 1 | 0.3 | 0.350 | - | 0 | 27.02/27.02/27.02 | 压扁 |
| donut | 0 | 0.0 | 0.729 | - | 0 | 29.98/29.98/29.98 | 挤压 |
| treble | 1 | 0.3 | 0.132 | - | 0 | 27.05/27.05/27.05 | 压扁 |
| notes | 1 | 0.3 | 0.174 | - | 0 | 27.05/27.05/27.05 | 压扁 |
| rabbit-cookie | 0 | 0.0 | 0.986 | - | 0 | 29.98/29.98/29.98 | 挤压 |

### 场景二 缝宽 0.5 倍球宽

| 形状 | 换层 | 每10s | 全程最小面积比 | 回去后120帧最小面积比 | 再退避 | 停留 s | 主因 | 缝宽比／缝内面积比 |
|---|---|---|---|---|---|---|---|---|
| round | 0 | 0.0 | 0.871 | - | 0 | - | - | 0.50／0.871 |
| heart | 2 | 0.7 | 0.031 | 0.999 | 0 | 1.95 | 挤压 | - |
| bunny | 2 | 0.7 | 0.049 | 0.999 | 0 | 1.57 | 压扁 | 0.50／1.000 |
| donut | 1 | 0.3 | 0.920 | 0.920 | 0 | 0.70 | 挤压 | - |
| treble | 2 | 0.7 | 0.034 | 0.996 | 0 | 0.90 | 挤压 | 0.50／0.999 |
| notes | 2 | 0.7 | 0.019 | 0.985 | 0 | 0.85 | 挤压 | 0.50／0.997 |
| rabbit-cookie | 1 | 0.3 | 0.997 | 0.998 | 0 | 1.68 | 挤压 | - |

0.7 与 0.9 两档的数字同量级（`raw/before-all.txt` 有全表）：全程最小面积比
heart 0.022／0.019、treble 0.028／0.025、notes 0.032／**0.007**、bunny 0.033／0.058。

**这一列就是 (乙) 的「不合理的形状」**：球被挤到标准面积的 **0.7% 到 5.8%**。
但要说清楚——**这一下发生在普通层、退避之前**，是接触求解把球压进缝里，
不是返回判据把它放回缝里（回去之后 120 帧的最小面积比是 0.985 到 1.000）。
换句话说在本轮构造里退避机器是**救它的那一方**，不是把它塞进去的那一方。
把球压成 0.7% 面积的那一步属于 `ContactSolver`／`SoftBalloon`（本轮轨一与轨二的地盘），
本轨不碰，只把数字留在这里。

### 场景三 窗口在球上方左右滑动（200 点每秒）

七个形状全部 0 次换层，全程最小面积比 0.758（donut）到 0.999（heart）。阴性对照。

## 四、三档候选的逐条 A/B

全部在同一份 21 格上跑（`raw/ab-*.txt`）：

| 候选 | 旗子 | 试的值 | 21 格结果 | 定案 |
|---|---|---|---|---|
| 一 最短停留时间（滞回） | `RetreatStateMachine.minRetreatDwellSeconds` | 0.35 s | 与改前**逐位相同** | **默认开 0.35** |
| 二 静止形状覆盖比 | `RetreatStateMachine.restShapeReleaseEnabled` | true | 与改前**逐位相同**（空操作） | 默认关 |
| 三 自由缝宽 | `RetreatStateMachine.freeSpanReleaseFactor` | 0.95（竖向下限 0.25） | 有变化：round 停留 0.63→0.77 s；notes 0.5 与 0.7 两档由「探进缝里」变成**根本没探进去**；回去后最小面积比 0.985→0.993、0.996→0.997 | 默认关，见下 |
| 三 同上 | 同上 | 0.60 与 0.80（竖向下限 0.50） | 与改前**逐位相同**（这一档从不发声） | 默认关 |

**候选一为什么默认开、尽管它一个数都没改**：它是**上界**而不是新行为。
1.1.0 的四条返回判据全是无记忆的几何比较，换层频率没有任何上界；
决策164 的注释里记过一次实测「600 帧里来回 301 次」，即每秒 30 次，那时的解法是换判据，
没有给任何一条加时间滞回。0.35 s 取自已有的 `PhysicsWorld.retreatSpeedLimitSeconds`，
不另立时间常数；那一段本来就是「刚换完层、别乱动」的窗口。
新增用例 `testDwellBoundsTheLayerFlipRateUnderWorstCaseGeometry` 用一条
「窗口在门限两侧每帧来回抖」的最坏输入直接量：改前 10 s 里 300 次换层，改后 ≤30 次。

**候选三为什么默认关**：竖向下限取 0.50（与决策194 标定过的那一族几何严格分开）时它从不发声，
**没有实测收益**；取 0.25 才有收益，但那一档会把「全屏宽窗口从上方压进包围盒 27%」也判成挡路，
正是决策194 用 253 格扫出来的那一族，等于把 0.30 这条门限偷偷改成 0——
就是 1.0.0 那条「退避后不回来」的入口。要开它必须先重跑决策194 那套扫描。
函数本身（`freeSpanWidth`）与「一条 0.5 倍球宽的缝拦住返回」各有用例钉着。

## 五、两层重绘：改成原子切换

`LayerManager.atomicSurfaceHandover`（默认开）：

- `handoverKeys` 换表面那一帧**只返回新表面**，任意一帧任意一只球只画在一张表面上。
- 决策203 当初要躲的反向风险（两张都还没画上、漏出一帧空白）改由**提交顺序**兜住：
  新增纯函数 `surfaceCommitOrder`，把「这一帧拿到球的表面」排在「这一帧交出球的表面」之前提交。
  最坏情况由「少画一帧」变成「多画一帧」，而且只在两次 `present` 落进不同合成周期时才发生。
- 关掉旗子逐位回到决策203 的行为，`testHandoverKeysFallsBackToDecision203WhenTheFlagIsOff` 钉着。

**`ClickFlickerTests` 因此改了四条用例**（红的原因是**判据钉的是旧契约**，不是实现错）：
`testHandoverKeysDrawsOnBothSurfacesOnlyOnTheSwitchFrame`、
`testLayerPromotionDrawsOnBothSurfacesForOneFrameThenReleasesTheOldOne`、
`testLayerRestoreOnReleaseAlsoHandsOver`、
`testBalloonIsNeverAbsentFromEverySurfaceDuringAnyLayerChange` 的中间那一断言，
四条原本正面断言「换表面那一帧必须两张都画」，而那正是需求方报的缺陷。
改成断言「只画一张、且新表面先提交」，并新增两条（旗子回退、提交顺序）。
`testSteadyStateDrawsEachBalloonExactlyOnce` 不动，原样绿。

离屏能测的边界写在文件顶注里：谁先呈现是合成器的账，测不了；
能测的是分派表上每只球每帧只出现一次、以及提交顺序里加在清之前。

## 六、改了哪些文件

- `Sources/BalloonCore/RetreatStateMachine.swift`：三个新旗子与 `dwellSatisfied`／`releaseBlocked`／
  `freeSpanWidth`；`observeRetreated`／`observeCrushRelease` 多一个 `restBox` 参数（默认 nil，
  不传就是 1.1.0 口径）；`observeCoverageRelease` 加滞回闸。
- `Sources/BalloonCore/PhysicsWorld.swift`：新增 `restReleaseBox(_:)`；两处返回判定调用点传 `restBox`。
- `Sources/BalloonSpace/LayerManager.swift`：`atomicSurfaceHandover`、`surfaceCommitOrder`、
  `lastCommitOrder`，提交循环按顺序走。
- `scripts/dev/retreat_flicker_main.swift`（新）、`Tests/BalloonCoreTests/RetreatFlickerHysteresisTests.swift`（新）、
  `Tests/BalloonSpaceTests/ClickFlickerTests.swift`（改判据）、
  `Tests/BalloonCoreTests/SqueezeReleaseThresholdTests.swift`（夹具补一句 `tickRetreated`）。

`MenuStructure.canMoveOnce` **没动**：本轮没有改「仅移动一次」那条判据的口径
（滞回明确不作用于它），决策213 的同源关系原样成立。

## 七、验收

**参考对照 A 到 E 逐位不变**：去掉 `elapsedSeconds` 后规范化 JSON 的 md5
= `5f3d81379cfd2a76207b7d702f27de96`（`sort_keys=True, separators=(',',':')` 口径）
= `bdcf5a12deee0385682f45ed7305dacd`（只 `sort_keys=True` 口径），
两个口径都与 1.1.0 记的那两个数**逐位相同**。结构上也说得通：`ReferenceExperiments`
直接调 `SoftBalloon.substep`，不经过退避状态机，也不经过 `LayerManager`。

**测试**（本分支，debug）：

| 套件 | 用例 | 失败 | 秒 |
|---|---|---|---|
| `RetreatCoverageTests` | 5 | 0 | 55.5 |
| `RetreatFlickerHysteresisTests`（新） | 9 | 0 | 0.004 |
| `RetreatRestoreTests` | 8 | 0 | 13.5 |
| `SqueezeReleaseThresholdTests` | 2 | 0 | 22.7 |
| `WindowCrowdingUnionTests` | 8 | 0 | 35.1 |
| `WindowFrameInterpolationTests` | 10 | 0 | 0.003 |
| `ClickFlickerTests`（判据改写，5→7） | 7 | 0 | 0.4 |
| `ClickThroughLayerTests` | 9 | 0 | 0.003 |
| `ContextMenuTests` | 33 | 0 | 0.29 |
| `MenuStructureTests` | 7 | 0 | 0.002 |
| `MultiDisplayTests` | 14 | 0 | 402.2 |
| `RenderSurfaceTests` | 5 | 0 | 0.013 |
| `SameFrameSkipTests` | 9 | 0 | 0.089 |
| `SelectionOutlineTests` | 5 | 0 | 0.002 |
| `VerticalDualDisplayTests` | 9（1 跳过：要第二块屏） | 0 | 0.019 |
| `ContactTests` | 4 | 0 | 0.5 |
| `CoveredScreenTests` | 12 | 0 | 2155.2 |
| `FrameDisplacementCapTests` | 12 | 0 | 509.6 |
| `SpawnFitTests` | 6 | 0 | 10.9 |
| `SurfaceForceTests` | 13 | 0 | 64.8 |

三批合计 **187 项、1 跳过、0 失败**（核心快批 42、应用批 98、核心慢批 47）。
`CoveredScreenTests` 12 项一次跑齐 0 失败，是退避这条线的端到端守门，
本次两道改动（滞回与原子换层）都没有把它变红。

**新增回归测试的红绿两次实跑**：

- 把 `dwellSatisfied` 改成恒 `true`、`freeSpanReleaseFactor` 改成恒 0（两道闸都拆掉）后，
  `RetreatFlickerHysteresisTests` **9 项里 4 项红、共 11 条断言失败**
  （`testSqueezeReleaseWaitsOutTheMinimumDwell`、`testCrushReleaseWaitsOutTheSameDwell`、
  `testDwellBoundsTheLayerFlipRateUnderWorstCaseGeometry`、
  `testFreeSpanGateBlocksAGapNarrowerThanTheBalloon`）；改回来 9 项全绿。
- 把 `LayerManager.atomicSurfaceHandover` 默认改成 false（回到决策203）后，
  `ClickFlickerTests` **7 项里 4 项红、共 12 条断言失败**；改回来 7 项全绿。

## 八、没做的

- 需求方那种十七扇窗的布局没有造出来，(甲) 的「频繁跳动」在本轮离屏构造里复现不出来（见第一节第 3 条）。
- 把球压成 0.7% 面积的那一步在 `ContactSolver`／`SoftBalloon`，本轨不碰，只留数字。
- `driftOutOfCover` 挑脱离方向时仍然不问「那边放不放得下」。改它要动 `PhysicsWorld` 的平移逻辑，
  且没有能验收的量具（本轮探针量不到收益），留给下一轮。
- 候选三要开的话，决策194 那 253 格扫描要重跑一遍。
- 实机未验（需求方自己的 1.1.0 实例正在跑，本轮一律离屏）。
