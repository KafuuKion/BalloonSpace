# notes「贴着屏幕边缘抓住一瓣往另一瓣掰 → 两瓣交错」：复现、根因、防穿入修法

需求方 2026-09-18 实机反馈的优先缺陷。决策196 修掉的是**出生**被窗口压穿那一路（状态文件第十节、
`data/investigations/notes-spawn-two-stage/`），这一条入口完全不同：气球已经稳定，用鼠标抓住一瓣往另一瓣掰。

基线 HEAD `a4322fc`（过程中 main 前进到 `bfe575c`，只有 `PROJECT_STATUS.md` 的文档提交，
`Sources/` 与 `Resources/` 逐位相同，A/B 不受影响）。
全部实验在 `git archive HEAD` 展开的**隔离快照**里做，只覆盖本轨自己的文件
（`Sources/BalloonCore/ContactSolver.swift`、`Sources/BalloonCore/SoftBalloon.swift`、
`scripts/dev/notes_fold_main.swift`、`Tests/BalloonCoreTests/FoldThroughTests.swift`），
工作树里另外几位 agent 的在制品（`Resources/meshes/*`、`Sources/BalloonSpace/*` 等）一概不进快照。

构建口径：

```
python3 scripts/dev/amalgamate.py --harness scripts/dev/notes_fold_main.swift -o <out>/fold.swift
swiftc -O <out>/fold.swift -o <out>/fold
cd <snapshot> && <out>/fold --sweep
```

## 1. 复现工具 `scripts/dev/notes_fold_main.swift`

为什么要新的工具：`press_main --whip`／`--corner` 是「沿锚点到质心的轴来回甩」，
`notes_spawn_main` 的入口是出生挤压，两者都不是需求方的手势。需求方的手势是
**球被墙挡住、抓住远侧那一瓣径直往近侧那一瓣推**——墙提供反作用力，抓取弹簧的位移
全部变成折叠而不是平移。

场景：2.317×1.506 m 一块显示器、无窗口、重力 0；notes 出生后包围盒贴到左墙、静置 180 帧；
`grabBegin` 抓住**离墙远**那个音符头的外缘顶点；`grabMove` 以恒定光标速度朝**靠墙**那个音符头
的头心推指定位移，然后保持。判据与 `PhysicsWorld.hasTrueSelfIntersection`、
`press_main`／`notes_spawn_main` 的 `bodyCrossings` 同一口径（环距 > 3、排除气嘴区的真相交边对数）。

模式：`--sweep`（速度×幅度×贴墙／自由）、`--shapes`（逐形状）、`--variants`（候选对照）、
`--follow`（`GrabAnchorTests` 口径的跟随比）、`--stages`（子步内逐阶段读数）、默认单跑。
A/B 开关：`--noccd`／`--nofade`／`--rigid`／`--nountangle`／`--noself`。

## 2. 复现门限（改前，`raw/sweep_before.txt`）

一律 notes、保持 120 帧；「首交错帧」是真交错第一次出现的帧，「尾 60 帧均值」是最后 60 帧的平均对数。

| 墙 | 幅度 100 mm | 150 mm | 200 mm | 250 mm | 300 mm |
|---|---|---|---|---|---|
| left 0.30 m/s | 从不 | 第31帧 2对 | 第31帧 4对 | 第31帧 4对 | 第31帧 4对 |
| left 0.50 m/s | 从不 | 第21帧 2对 | 第20帧 5对 | 第20帧 5对 | 第20帧 6对 |
| left 0.75 m/s | 从不 | 第25帧 2对 | 第15帧 6对 | 第15帧 5对 | 第15帧 6对 |
| left 1.00 m/s | 从不 | 第15帧 2对 | 第12帧 3对 | 第12帧 4对 | 第12帧 5对 |
| left 1.25 m/s | 从不 | 第15帧 2对 | 第11帧 2对 | 第10帧 4对 | 第10帧 6对 |
| left 1.50 m/s | 从不 | 从不 | 第10帧 3对 | 第9帧 6对 | 第9帧 5对 |
| none（自由空间）| 从不 | 从不 | 从不 | 从不 | 从不 |

**门限的主变量是幅度，不是速度**：100 mm 任何速度都干净，150 mm 起开始交错（1.50 m/s 那一格例外，
推程只有 6 帧、力还没建起来），200 mm 起六档速度全部交错。原因看峰值抓取力：
100 mm 档 0.16 到 0.28 N，150 mm 档 0.57 到 0.85 N，200 mm 起普遍顶到 `grabMaxForce` 上限 2.000 N。
贴墙时墙吃掉平移，跟随误差一路涨，弹簧力饱和——这是一个**准静态的力门限**，不是速度门限。

**贴墙是必要条件**：自由空间（`none`）30 格**全部从不交错**，与决策145「正常拖拽下已干净」一致。
自由空间下峰值抓取力只有 0.07 到 0.34 N，因为球跟着走、跟随误差不积累。
尾段交错一旦出现就**永不自解**（尾 60 帧均值 2.00 到 3.00），与状态文件第十节真因(c) 同一现象。

补充：四面墙 × 有无重力（`raw/walls_gravity.txt`，格式「首交错帧｜峰对数｜尾60帧均值」）：

| 墙 | 重力 | 光标/幅度 | 改前 | 改后 |
|---|---|---|---|---|
| left | 0 | 1.0 m/s × 200 mm | 12｜3｜2.00 | 从不｜0｜0.00 |
| left | 0 | 1.5 m/s × 300 mm | 9｜5｜2.28 | 从不｜0｜0.00 |
| left | 9.807 | 1.0 m/s × 200 mm | **8**｜3｜2.00 | 从不｜0｜0.00 |
| left | 9.807 | 1.5 m/s × 300 mm | **6**｜3｜2.00 | 从不｜0｜0.00 |
| right | 0 | 1.0 m/s × 200 mm | 11｜5｜2.00 | 从不｜0｜0.00 |
| right | 0 | 1.5 m/s × 300 mm | 8｜3｜2.00 | 从不｜0｜0.00 |
| right | 9.807 | 1.0 m/s × 200 mm | 从不｜0｜0.00 | 从不｜0｜0.00 |
| right | 9.807 | 1.5 m/s × 300 mm | 16｜4｜2.00 | 从不｜0｜0.00 |
| top / bottom | 0 与 9.807 | 两档 | 从不 | 从不 |

**重力让它更早发生**（左墙 12 → 8 帧、9 → 6 帧），因为重力把球压在墙上、跟随误差涨得更快。
上下两面墙不触发：notes 的两瓣是**横向**排列的，把一瓣往另一瓣推的方向是横向，
上下墙提供不了这个方向的反作用力。

## 3. 根因（逐条给数字）

判决性证据是 `--stages`：用 `SoftBalloon.diagnosticStageHook` 把子步内
「1预测+膜 → 2接触后 → 3面积后 → 4边后 → 5形状后 → 6兜底后 → 7附着+再兜底后」
全串起来逐阶段数交错与最小远环间距（`raw/stages_before_0.3x150.txt`、`raw/stages_before_1.0x200.txt`）。

0.30 m/s × 150 mm，首次交错那一帧（第31帧）的逐阶段读数：

```
子步	阶段	交错对	最小远环间距mm
0	1预测+膜	0	0.08
0	2接触后	0	16.44
0	3面积后	0	13.26
...
2	1预测+膜	2	0.00     ← 交错在这里被造出来
2	2接触后	0	1.14     ← 接触求解解掉了
2	3面积后	2	0.29     ← 腔面积约束又把它压出来
2	5形状后	0	0.88
3	1预测+膜	2	0.21
3	2接触后	2	1.30     ← 这一次接触求解解不掉了，此后永久
```

**一句话根因**：自碰撞屏障是**无符号**的近距排斥（`ContactSolver.swift:462-473`，
`dist = bestDist; n = dvec/dist; pen = dist - r`），只在子步**末位置**采样一次、没有内外判定；
贴墙时抓取弹簧饱和到 2 N，一个子步里两瓣间距就从 14.3 mm 合到 0（屏障半径在那个环距上只有 15.1 mm），
顶点从「带子外」一步跨到「对面」，屏障从来没在「正在靠近」的那一刻看见它；
而穿过去之后 `dvec` 翻向，屏障**反过来把它往里推**，成了一台棘轮
（实测交错形成后两瓣间距被压到 0.03 mm）。

逐条对照任务给的五个候选：

| 候选 | 判决 | 数字 |
|---|---|---|
| (a) 候选带宽不够、一子步推过去 | **半对：候选带宽够，时间分辨率不够** | 首交错帧交叉的边对 **2/2 都在本帧候选表里**（`world.debugCandidates`），候选不是瓶颈；但子步内的合拢量 14.3 mm ≥ 该环距上的屏障半径 15.1 mm，而屏障只在子步末采样一次 |
| (b) 解缠 `maxCorrection` 上限不足 | **否** | 深度约 3 到 8 mm、`r` 约 15 mm，解缠位移 =(depth+r)×`untangleRelaxation`(0.10)≈1.8 mm/子步，**远低于** `maxCorrection` 10 mm，限幅从来没起作用；限速的是松弛系数与持续外力 |
| (c) 环距过滤把近邻对滤掉 | **否（对本缺陷）** | 交叉边对的环距实测 19 到 28，都 ≥ `untangleMinRing` 8，没被滤掉。被环距挡掉的是每帧 235 到 280 个候选（占 384 的 60% 到 70%），那些是正常折叠 |
| (d) 墙约束与自碰撞方向相反、后投影抵消 | **否，但同类问题真实存在——凶手是腔面积** | 墙与窗口在同一个第 4 步、**在**自碰撞之前投影，「2接触后」的读数 16.44 mm 是含墙的结果，墙没有抵消它；真正抵消的是**跑在接触之后**的 `projectGasArea`：16.44 → 13.26 mm（每子步吃掉 3.2 mm），并且在间距已经接近零时直接把交叉**重新造出来**（接触后 0 对 → 面积后 2 对） |
| (e) `deformationBrake` 对整体折叠读不出形变 | **是** | 首次交错之前 33 帧刹车读数**一路 1.000**（`raw/stages_before_0.3x150.txt` 对应的逐帧表）。`deformationRisk` 量的是两个主轴上的投影宽度比，而「一瓣折到另一瓣上」几乎不改变投影宽度 |

还有一条实测出来的、任务清单里没有的机制：**间距是被一点点磨下去的**。
1.00 m/s × 200 mm 那一档，最小远环间距逐帧 18.6 → 18.1 → 13.4 → 10.7 → 10.0 → 10.6 → 0.26（第12帧交错）。
每个子步「预测合拢 14 mm → 接触推开 16 mm → 面积吃掉 3 mm」净亏约 1 mm，
积累几十个子步就把 15 mm 的缓冲磨光——所以门限看起来像幅度门限（推得久就磨得多）。

## 4. 修法

三条都实现了，开关都在 `ContactSolver`／`SoftBalloon` 的 static 上，可以单独 A/B。

### 甲 自碰撞的连续碰撞检测（默认开，`ContactSolver.selfCCDEnabled`）

三个部分，都在 `Sources/BalloonCore/ContactSolver.swift` 与 `SoftBalloon.swift`：

1. **内外判定来自时间方向**（`ContactSolver.signedSelfSide`，用在 `project` 的内外判定处）：
   子步起点的构型不交叉，所以「子步起点时顶点在边的哪一侧」就是正确的一侧。
   把法向按那一侧定向、距离取**带符号**的，屏障就有了方向：穿过去时 `dist` 为负、
   `pen = dist - r` 更负，修正把它往回推而不是往里推。棘轮被拆掉。
2. **本子步穿越的 Jacobi 修正**（`sweptSelfContact` 顶点换侧 + `freshCrossTarget` 边横着滑进来，
   `project` 的 1.5 步）：夹回子步起点那一侧，走与普通接触**完全相同的三点质量加权**
   （不是解缠那种单边推——决策190 已经为单边推付过一次角动量的代价）。
3. **子步末端的兜底夹持**（`SoftBalloon.clampFreshSelfCrossings`，在 `endSubstep` 开头）：
   仍然「现在相交、子步起点不相交」的，把两条边四个顶点的**本子步位移**按比例往回夹，
   最多 6 趟、每趟 0.5。**必须放在这里**：接触求解跑在子步第 4 步，腔面积、逐边、形状匹配、
   附着全跑在它之后，实测接触后已经解干净的子步会被 `projectGasArea` 重新压出交叉。
   夹完做一次刚体补偿抵掉注入的净动量与净角动量。候选对由 `ContactSolver.project`
   通过 `SoftBalloon.selfCCDWatch` 递过来，`endSubstep` 才不用做 O(n²) 扫描。

作用范围 `selfCCDMinRing = 8`，与 `untangleMinRing` 同口径：环上相邻两段贴合是正常折叠，
拦住它会把按压凹坑封死（决策122 记过 5 N 按压内陷会掉下去）。

### 乙 自穿透预测对外力的衰减（默认开，`ContactSolver.grabPenetrationFade`）

`project` 的 1.4 步：本子步这一对之间的靠近量大于剩余间距，就说明照这个劲头再走一个子步一定穿过去，
系数取 `剩余/靠近`，写进 `SoftBalloon.selfPenetrationFade`，由 `SoftBalloon.deformationBrake` 乘出去。

**为什么挂在 `deformationBrake` 上**：`PhysicsWorld.applyGrabSpring`（`:1349-1350`）唯一的「对合力打折」
入口就是它，而 `PhysicsWorld.swift` 本轮归另一位 agent。真正该落的位置见第 8 节的 hunk。
没有预测到穿透时系数恒为 1，`DragBrakeOrientationTests` 一类直接调用 `deformationBrake` 的用例逐位不变。

### 丙 刚体拟合兜底（默认**关**，`SoftBalloon.foldRigidFallbackEnabled`）

真自交连续存在超过 `foldRigidFallbackSubsteps`（24 个子步 = 0.1 秒）就走决策123 的刚体拟合一次性复位，
与决策196 给「出生压穿」用的是同一口径（`resetShapeToGoal` + `rescaleToGas` + 速度清零）。
默认关的理由见下表与第 6 节。

## 5. 候选对照表（`raw/variants.txt`）

同一组门限点上跑五种组合，每行是 notes、保持 120 帧：

| 方案 | 贴墙 0.50/200 | 0.75/200 | 1.00/200 | 1.50/200 | 1.50/300 | 自由 1.00/200 | 自由跟随误差 |
|---|---|---|---|---|---|---|---|
| 基线（全关）| 第20帧 峰5 尾2.00 | 第15帧 峰6 尾2.00 | 第12帧 峰3 尾2.00 | 第10帧 峰3 尾2.00 | 第9帧 峰5 尾2.28 | 从不 | 61.4 mm |
| 甲 CCD | 第27帧 峰2 尾2.00 | 第22帧 峰2 尾2.00 | 第20帧 峰2 尾2.00 | 第18帧 峰2 尾2.00 | 第10帧 峰4 尾2.00 | 从不 | 61.4 mm |
| 乙 衰减 | **从不** | **从不** | **从不** | **从不** | **从不** | 从不 | 61.4 mm |
| 丙 刚体兜底 | 第20帧 峰5 尾1.05 | 第15帧 峰4 尾1.15 | 第12帧 峰4 尾1.33 | 第10帧 峰4 尾1.00 | 第9帧 峰3 尾1.48 | 从不 | 61.4 mm |
| 甲+乙（**产品默认**）| **从不** | **从不** | **从不** | **从不** | **从不** | 从不 | 61.4 mm |
| 甲+乙+丙 | **从不** | **从不** | **从不** | **从不** | **从不** | 从不 | 61.4 mm |

读法：

- **甲单独不够**：把首交错推后 5 到 8 帧、峰值对数从 3 到 6 压到 2，但间距照样被磨到零。
  它治的是「穿过去之后回不来」（棘轮）和「一子步跳过去」，治不了「持续外力把缓冲磨光」。
- **乙单独就够**：门限内 30 格全部从不交错。代价是贴墙时跟随误差涨到 304 到 540 mm——
  也就是「掰不动了、光标跑掉了」，这正是想要的观感。**自由空间的跟随误差逐位不变**
  （30.6／46.0／61.4／86.8／92.0 mm，与基线同一串数字），所以正常拖拽零代价。
- **丙单独治标**：交错照样形成，只是 0.1 秒后被复位一次，尾段均值从 2.00 降到 1.0 到 1.5。
  而且复位是**整只球**的（`resetShapeToGoal`），发生在用户手里会看见一次形状跳变——
  决策196 那条路专门写了「手上正抓着的球不动」。所以默认关。
- **甲+乙**取全开的结果，且 `--pressdrag treble` 的既有自交被**治好**（见下）。

产品默认取 **甲+乙**。丙作为第二道防线留着，默认关，等需求方决定是否接受「手里跳变」。

## 6. 回归对跑（改前／改后两个二进制，同一台机器、同一隔离口径）

| 项目 | 改前 | 改后 | 结论 |
|---|---|---|---|
| 参考对照 A 到 E（`json.dumps(sort_keys=True)` 口径 md5）| `5f3d81379cfd2a76207b7d702f27de96` | `5f3d81379cfd2a76207b7d702f27de96` | **逐位不变** |

A 到 E 为什么结构上就不可能变（不只是 md5 相同）：`ReferenceExperiments` 全部直接调
`SoftBalloon.substep`（`:67/150/152/165/168/244/295/324/369/378`），**不走 `PhysicsWorld`、
不走 `ContactSolver.project`**。于是 `selfCCDWatch` 每个子步被 `beginSubstep` 清空后再没人往里写，
`clampFreshSelfCrossings` 第一行就 `guard !isEmpty else { return }` 返回；
`selfPenetrationFade` 恒为 1 且那条路径根本不调 `deformationBrake`；候选丙默认关。
本次改动落在 A 到 E 上的是**零条语句**。md5 是这条推理的实测自证。
| 按压守门 `press --quasi --grab 5` | 20.10 mm（整行逐位）| 20.10 mm | **逐位相同** |
| `--pressdrag 5 --shape round/notes/donut/rabbit-cookie/heart` | — | — | **逐位相同** |
| `--pressdrag 5 --shape treble` | 自交 2 对、腔间 1 对，全程不解 | **自交 0、腔间 0** | **改善**（既有缺陷被治好）|
| `--pressdrag 5 --shape bunny` | 面积比 0.998…0.985 | 0.999…0.986 | 末位微动，自交两边都 0 |
| 跟随比（`GrabAnchorTests` 口径，光标 0.12 m）| round 1.002 / heart 1.033 / treble **1.226** / notes 0.966 / donut 1.053 / bunny 1.066 / rabbit-cookie 1.653 | **同上，逐位相同** | 不变 |
| 逐形状贴墙掰折（`--shapes`）| notes 第13帧 峰3 尾3.00；bunny 第11帧 峰1 尾0.00；其余从不 | notes **从不**；bunny 第11帧 峰1 尾0.07（贴墙）/0.32（自由）；其余从不 | notes 修好；bunny 见下 |

### 决策196 那条路（出生被窗口压穿）没有退化，但有一处副作用

`notes_spawn_main --scene band:0.63/0.82/0.90/0.92、tiles --frames 600`（`raw/notes_spawn_before_after.txt`）：

| 场景 | 尾段交错 改前／改后 | 帧内最大顶点位移峰值 改前／改后 | 累计自转度 改前／改后 | 尾 \|ω\| 改前／改后 |
|---|---|---|---|---|
| band:0.63 | 0.00 / 0.00 | 27.4 / 27.4 | 5.81 / 5.83 | 0.0379 / 0.0379 |
| band:0.82 | 0.00 / 0.00 | 48.0 / 48.0 | -3.44 / **-23.99** | 0.0290 / **0.0062** |
| band:0.90 | 0.00 / 0.00 | 49.0 / **114.8** | -12.60 / **-35.93** | 0.0039 / 0.0072 |
| band:0.92 | 0.00 / 0.00 | 50.0 / **113.0** | -12.51 / **-35.68** | 0.0039 / 0.0069 |
| tiles | 0.00 / 0.00 | 35.9 / 35.8 | -15.12 / -15.08 | 0.0060 / 0.0060 |

**尾段交错全部仍然是 0.00**，决策196 的成果不受影响（`SpawnFitTests` 6 项也全绿）。
拆开看是**甲**造成的：单独开乙（`raw` 里的「只乙」行）与改前**逐位相同**，单独开甲得到改后的数字。
副作用是出生被 90% 覆盖的窗口挤压那一瞬间，帧内最大顶点位移峰值从 49 mm 涨到 115 mm、
10 秒累计自转从 -12.6 度涨到 -35.9 度（合 -3.6 度/秒，仍是小量）。
原因是带符号的自碰撞屏障让一批原本 `pen >= 0` 直接跳过的深穿透候选开始出力
（每顶点每子步仍受 `maxCorrection` 10 mm 限幅）。**未进一步收敛**，列为遗留项。

**bunny 的那一条要说清**：改前改后都在第 11 帧出现 1 对真交错，峰值都是 1 对，
峰穿透反而从 5.3 mm 降到 2.7 mm（贴墙）。差别只在尾段均值 0.00 → 0.07／0.32，
也就是这一对浅交叉多留了一会儿。它的环距 < 8（解缠命中数全程 0，说明不在解缠与 CCD 的作用范围内），
是「耳朵折到自己身上」这类正常折叠里的浅交叉，不是本缺陷那种远环缠绕。
探针对 bunny 用的还是 notes 的音符头顶点编号，抓点本身是任意的，这一格属于压力测试而不是守门。

## 7. 新增守门测试

`Tests/BalloonCoreTests/FoldThroughTests.swift`：

- `testWallFoldDoesNotSelfIntersect`：贴左墙，光标 (0.30 m/s, 150 mm)、(1.00, 200)、(1.50, 300) 三个门限点，
  全程真交错必须为 0。
- `testFreeSpaceFoldStaysClean`：自由空间对照（决策145 的口径）。

**改前红**（`BALLOON_FOLD_DISABLE_FIX=1` 把 `selfCCDEnabled`／`grabPenetrationFade` 关掉，
等价于 2026-09-18 之前的行为）：

```
| 0.30 | 150 | 29 | 2 | 2 |
| 1.00 | 200 | 12 | 6 | 2 |
| 1.50 | 300 |  9 | 4 | 2 |
XCTAssertEqual failed: ("2") is not equal to ("0") - 光标0.30 m/s × 150 mm 贴墙掰折掰出了2对真交错（首次第29帧）
XCTAssertEqual failed: ("6") is not equal to ("0") - 光标1.00 m/s × 200 mm 贴墙掰折掰出了6对真交错（首次第12帧）
XCTAssertEqual failed: ("4") is not equal to ("0") - 光标1.50 m/s × 300 mm 贴墙掰折掰出了4对真交错（首次第9帧）
Executed 2 tests, with 3 failures
```

**改后绿**：

```
| 0.30 | 150 | 从不 | 0 | 0 |
| 1.00 | 200 | 从不 | 0 | 0 |
| 1.50 | 300 | 从不 | 0 | 0 |
自由空间 1.00 m/s × 200 mm：首交错从不 峰0对 末0对
Executed 2 tests, with 0 failures (0 unexpected) in 20.093 seconds
```

两次完整输出在 `raw/gate_test_red.txt`、`raw/gate_test_green.txt`。

## 8. 建议落到 `PhysicsWorld.swift` 的 hunk（本轨没有改这个文件）

候选乙现在挂在 `SoftBalloon.deformationBrake` 里，是因为那是 `applyGrabSpring` 唯一的打折口，
而 `PhysicsWorld.swift` 归另一位 agent。更干净的落法是把这一乘法搬到 `applyGrabSpring` 里显式写出来，
同时把 `deformationBrake` 恢复成纯形变口径：

`Sources/BalloonCore/PhysicsWorld.swift:1349-1350`（`applyGrabSpring` 内），改前：

```swift
        let brake = PhysicsWorld.dragBrakeEnabled
            ? body.deformationBrake(limit: Swift.max(settings.surfaceForceMaxDepthFraction, 0.05)) : 1.0
```

改后：

```swift
        var brake = PhysicsWorld.dragBrakeEnabled
            ? body.deformationBrake(limit: Swift.max(settings.surfaceForceMaxDepthFraction, 0.05)) : 1.0
        // 自穿透预测的衰减（2026-09-18 候选乙）：`deformationBrake`读的是整体形变（投影宽度比），
        // 而「贴着墙把一瓣折到另一瓣上」几乎不改变投影宽度——实测首次交错之前刹车一路 1.000。
        // 这个系数由`ContactSolver.project`每子步按「本子步靠近量 vs 剩余间距」算出来写在球上。
        if ContactSolver.grabPenetrationFade { brake *= body.selfPenetrationFade }
```

同时把 `Sources/BalloonCore/SoftBalloon.swift` 的 `deformationBrake` 恢复成不乘 `selfPenetrationFade`
（那段代码里已经写明了这一点）。**注意 `applySurfaceForce`（`:1430`）也调 `deformationBrake`**：
现在球皮外力同样吃到这份衰减；搬走之后要决定球皮外力要不要一起衰减，
本轨的实测是「一起衰减」时按压守门与 `--pressdrag` 逐位不变（系数在那些场景下恒为 1）。

子步顺序**不需要改**。

**行号会漂**（2026-09-18 下午核对）：上面的 `:1349-1350` 是 HEAD `6ba0622` 的行号（`git show HEAD:` 下
`deformationBrake` 出现在 1350 与 1430 两处）。退避轨在工作树里已经把 `PhysicsWorld.swift` 往下推了 63 行，
同两处现在是 **1413（`applyGrabSpring`）与 1493（`applySurfaceForce`）**。落 hunk 时按
`grep -n deformationBrake Sources/BalloonCore/PhysicsWorld.swift` 的两处定位，不要按行号硬套。

## 9. 文件清单

改动（都在本轨归属内）：

- `Sources/BalloonCore/ContactSolver.swift`：`selfCCDEnabled`／`selfCCDMinRing`／`selfCCDMinSkin`／
  `selfCCDPasses`／`selfCCDClampStep`／`grabPenetrationFade`／`grabPenetrationFadeFloor`／
  两个诊断计数；`project` 的 1.4 步（乙）、1.5 步（甲的 Jacobi 修正）、自碰撞内外判定改带符号、
  候选对递给 `SoftBalloon`；新增 `signedSelfSide`、`sweptSelfContact`、`freshCrossTarget`。
- `Sources/BalloonCore/SoftBalloon.swift`：`selfCCDWatch`、`selfPenetrationFade`、
  `clampFreshSelfCrossings`、`hasTrueSelfIntersection`、`foldRigidFallbackTick` 与相关 static；
  `beginSubstep` 每子步清空两者；`endSubstep` 开头调夹持；`deformationBrake` 乘候选乙的系数；
  `projectInternalConstraints` 末尾调候选丙（默认关）。
- `scripts/dev/notes_fold_main.swift`（新建探针）。
- `Tests/BalloonCoreTests/FoldThroughTests.swift`（新建守门）。

没有改：`PhysicsWorld.swift`、`RetreatStateMachine.swift`、`Sources/BalloonSpace/*`、
`Sources/BalloonMeshKit/*`、`Resources/`、`docs/`、`PROJECT_STATUS.md`。没有 commit。

## 10. 验证（2026-09-18 下午，第三位 agent 独立复跑）

前两位 agent 分别被会话回滚与额度限制杀掉，第 1 到 9 节的数字是它们留下的。本节是**第三位在同一台机器上
从头复跑一遍**的结果：所有数字都是本次实跑得到的，与 `raw/` 里的旧产物逐位比对过。

### 10.1 复跑口径

工作树里同时躺着另外几条轨的半成品（`Resources/meshes/*`、`Sources/BalloonSpace/*`），
其中退避轨的 `Tests/BalloonSpaceTests/QuietWakeLatchTests.swift` **当前编不过**
（`PowerGovernor.ReasonVerdict` 没有 `.allQuiet`），所以在工作树里跑 `swift test` 会直接 fatalError。
本节一律在隔离快照里做：

```
git archive HEAD | tar -x -C <snap>          # HEAD 的 Resources/meshes、Tests、其余 Sources
cp Sources/BalloonCore/{ContactSolver,SoftBalloon}.swift  <snap>/Sources/BalloonCore/
cp Tests/BalloonCoreTests/FoldThroughTests.swift          <snap>/Tests/BalloonCoreTests/
cp scripts/dev/notes_fold_main.swift                      <snap>/scripts/dev/
cd <snap> && swift test --disable-sandbox \
    --scratch-path ~/Documents/Dev/BalloonSpace/.build-agent-p1 --jobs 3 --filter <套件>
```

探针同口径：`python3 scripts/dev/amalgamate.py --harness scripts/dev/notes_fold_main.swift -o fold.swift`
加 `swiftc -O`，在 `<snap>` 下运行。**同一个二进制**既跑改后（默认全开）也跑改前
（`--noccd --nofade`，等价于 HEAD 行为），所以改前改后是同一次编译的两个开关，没有编译器版本差。

### 10.2 门限表：改前 → 改后

notes、保持 120 帧，单元格是「首交错帧 峰对数 → **改后**」。改前列复跑与 `raw/sweep_before.txt`
**逐位相同**，改后列复跑与 `raw/sweep_after.txt` **逐位相同**（`diff` 无输出）。

| 墙 × 光标 | 100 mm | 150 mm | 200 mm | 250 mm | 300 mm |
|---|---|---|---|---|---|
| 贴左墙 0.30 m/s | 从不 → **从不** | 第31帧 2对 → **从不** | 第31帧 4对 → **从不** | 第31帧 4对 → **从不** | 第31帧 4对 → **从不** |
| 贴左墙 0.50 m/s | 从不 → **从不** | 第21帧 2对 → **从不** | 第20帧 5对 → **从不** | 第20帧 5对 → **从不** | 第20帧 6对 → **从不** |
| 贴左墙 0.75 m/s | 从不 → **从不** | 第25帧 2对 → **从不** | 第15帧 6对 → **从不** | 第15帧 5对 → **从不** | 第15帧 6对 → **从不** |
| 贴左墙 1.00 m/s | 从不 → **从不** | 第15帧 2对 → **从不** | 第12帧 3对 → **从不** | 第12帧 4对 → **从不** | 第12帧 5对 → **从不** |
| 贴左墙 1.25 m/s | 从不 → **从不** | 第15帧 2对 → **从不** | 第11帧 2对 → **从不** | 第10帧 4对 → **从不** | 第10帧 6对 → **从不** |
| 贴左墙 1.50 m/s | 从不 → **从不** | 从不 → **从不** | 第10帧 3对 → **从不** | 第9帧 6对 → **从不** | 第9帧 5对 → **从不** |
| 自由空间 0.30 m/s | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** |
| 自由空间 0.50 m/s | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** |
| 自由空间 0.75 m/s | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** |
| 自由空间 1.00 m/s | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** |
| 自由空间 1.25 m/s | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** |
| 自由空间 1.50 m/s | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** | 从不 → **从不** |

**贴墙 30 格里改前有 24 格交错，改后全部 0；自由空间 30 格改前改后都是 0。**

机理侧的三个数字解释了为什么（同一张扫描表的后几列，贴左墙，改前 → 改后）：

| 光标 | 幅度 | 峰抓取力 N | 峰子步位移 mm | 最小刹车 |
|---|---|---|---|---|
| 0.30 | 200 | 1.814 → **0.227** | 13.55 → **2.90** | 0.625 → **0.000** |
| 0.50 | 200 | **2.000**（饱和）→ **0.244** | 11.64 → **3.75** | 0.545 → **0.000** |
| 0.75 | 200 | **2.000** → **0.326** | 12.43 → **4.22** | 0.423 → **0.000** |
| 1.00 | 200 | 1.523 → **0.305** | 10.07 → **4.48** | 0.374 → **0.000** |
| 1.25 | 300 | **2.000** → **0.157** | 13.08 → **4.77** | 0.154 → **0.000** |
| 1.50 | 300 | **2.000** → **0.315** | 13.85 → **5.41** | 0.111 → **0.000** |

读法：改前抓取力顶到 `grabMaxForce` 2.000 N、一个子步走 10 到 14 mm，**超过该环距上 15.1 mm 的屏障半径的量级**
（第 3 节的一子步合拢 14.3 mm）；改后力降到 0.16 到 0.33 N、子步位移压到 2.9 到 5.4 mm，
再没有哪个子步能一步跨过屏障带。「最小刹车 0.000」是候选乙在预测到穿透的那一瞬把抓取合力整个按掉
（`grabPenetrationFadeFloor = 0.0`），也就是需求方手上「掰不动了」的那一下。
**自由空间那 30 格的峰抓取力、峰子步位移、最小刹车（恒 1.000）改前改后逐位相同**，正常拖拽零代价。

### 10.3 候选对照表复跑核对

`fold --variants`（门限点 0.50/200、0.75/200、1.00/200、1.50/200、1.50/300，贴左墙与自由空间各一遍，
六种开关组合共 60 行）本次复跑与 `raw/variants.txt` **逐位相同**（`diff` 无输出），
第 5 节那张表的每一格都成立。本次输出另存 `raw/variants_rerun.txt`。

要点复述（数字取自本次复跑）：

| 方案 | 贴墙 5 个门限点 | 自由 1.00/200 跟随误差 | 判决 |
|---|---|---|---|
| 基线（全关） | 第20/15/12/10/9 帧，峰 5/6/3/3/5 对 | 61.4 mm | — |
| 甲 CCD | 第27/22/20/18/10 帧，峰 2/2/2/2/4 对 | 61.4 mm | 只推后、不根治 |
| 乙 衰减 | **五点全部从不** | 61.4 mm | 单独就够；贴墙跟随误差 304 到 540 mm |
| 丙 刚体兜底 | 第20/15/12/10/9 帧，尾均值 1.05/1.15/1.33/1.00/1.48 | 61.4 mm | 治标，手里会看见跳变 |
| **甲+乙（产品默认）** | **五点全部从不** | **61.4 mm** | 采用 |
| 甲+乙+丙 | 五点全部从不 | 61.4 mm | 丙冗余，默认关 |

**自由空间那一列六种组合全部 61.4 mm 逐位相同**——这是「正常拖拽零代价」的直接证据。

跟随比（`--follow`，`GrabAnchorTests` 口径）本次复跑与 `raw/follow_after.txt` 逐位相同，
且 `raw/follow_before.txt` 与 `raw/follow_after.txt` 本就逐位相同：
round 1.002 / heart 1.033 / treble 1.226 / notes 0.966 / donut 1.053 / bunny 1.066 / rabbit-cookie 1.653。

### 10.4 十一个套件逐套件实跑（全绿）

隔离快照里逐个 `--filter` 跑，原始输出在 `raw/suites_rerun.txt`：

| 套件 | 执行数 | 失败数 | 耗时 s |
|---|---|---|---|
| `ContactTests` | 4 | 0 | 0.5 |
| `SurfaceForceTests` | 13 | 0 | 137.6 |
| `GrabAnchorTests` | 3 | 0 | 120.2 |
| `DragBrakeOrientationTests` | 2 | 0 | 0.3 |
| `SpawnFitTests` | 6 | 0 | 17.0 |
| `NeckRootStretchTests` | 1 | 0 | 62.9 |
| `AssetRuntimeTests` | 2 | 0 | 508.1 |
| `WorldTests`（含 `LegacyPhysicsWorldTests`） | 18 | 0 | 47.8 |
| `CollapseResistanceTests` + `MembraneDegradationTests` | 4 + 1 = 5 | 0 | 98.5 + 339.6 |
| `CoveredScreenTests` | 9 | 0 | 2063.1 |
| `FoldThroughTests` | 2 | 0 | 31.5 |
| **合计** | **65** | **0** | — |

口径说明：`--filter WorldTests` 的字符串匹配同时命中 `LegacyPhysicsWorldTests`，所以 18 = WorldTests 类 13 + Legacy 5；
`MembraneDegradationTests` 与 `CollapseResistanceTests` 是 `CollapseResistanceTests.swift` 里的两个类。
执行数与派工单要求的（4／13／3／2／6／1／2／18／5／9）**逐项吻合**。

### 10.5 守门红绿（本次两次实跑）

**改前红**（`BALLOON_FOLD_DISABLE_FIX=1`，把 `selfCCDEnabled` 与 `grabPenetrationFade` 关掉，
原始输出 `raw/gate_test_red_rerun.txt`）：

```
| 光标 m/s | 幅度 mm | 首交错帧 | 峰对数 | 末帧对数 |
| 0.30 | 150 | 29 | 2 | 2 |
| 1.00 | 200 | 12 | 6 | 2 |
| 1.50 | 300 |  9 | 4 | 2 |
XCTAssertEqual failed: ("2") is not equal to ("0") - 光标0.30 m/s × 150 mm 贴墙掰折掰出了2对真交错（首次第29帧）
XCTAssertEqual failed: ("6") is not equal to ("0") - 光标1.00 m/s × 200 mm 贴墙掰折掰出了6对真交错（首次第12帧）
XCTAssertEqual failed: ("4") is not equal to ("0") - 光标1.50 m/s × 300 mm 贴墙掰折掰出了4对真交错（首次第9帧）
Executed 2 tests, with 3 failures (0 unexpected) in 31.713 seconds
```

**改后绿**（原始输出 `raw/gate_test_green_rerun.txt`）：

```
自由空间 1.00 m/s × 200 mm：首交错从不 峰0对 末0对
| 光标 m/s | 幅度 mm | 首交错帧 | 峰对数 | 末帧对数 |
| 0.30 | 150 | 从不 | 0 | 0 |
| 1.00 | 200 | 从不 | 0 | 0 |
| 1.50 | 300 | 从不 | 0 | 0 |
Executed 2 tests, with 0 failures (0 unexpected) in 31.479 seconds
```

红跑的三组数字与第 7 节记录的**逐字相同**（29／12／9 帧，2／6／4 对），守门确实钉住的是这个缺陷本身。
注意红跑里 `testFreeSpaceFoldStaysClean` 仍然 passed——自由空间在改前也是干净的（决策145），
所以是 2 个用例 3 条断言失败，不是 2 个用例全红。

### 10.6 A 到 E 参考对照（本次独立复算）

改前二进制由**纯 `git archive HEAD` 快照**（不覆盖任何文件）编出，改后由 10.1 的快照编出，
两个 `swiftc -O harness_main` 各跑一次：

| 口径 | 改前 | 改后 |
|---|---|---|
| `json.dumps(sort_keys=True, separators=(",",":"))`，剔除 `elapsedSeconds` | `5f3d81379cfd2a76207b7d702f27de96` | `5f3d81379cfd2a76207b7d702f27de96` |
| `json.dumps(sort_keys=True)`（默认分隔符），剔除 `elapsedSeconds` | `bdcf5a12deee0385682f45ed7305dacd` | `bdcf5a12deee0385682f45ed7305dacd` |

两套口径下**改前改后都相同**，且与状态文件第五节记的两个基线值对上
（`5f3d8137…` 与 `bdcf5a12…` 本来就是同一份 `data/tests/swift-reference-run-2026-09-17.json` 的两种算法，
差别只在 `json.dumps` 的分隔符；不剔除 `elapsedSeconds` 时两次运行本就不可复现，故不作判据）。
第 6 节的结构性论证（`ReferenceExperiments` 不走 `PhysicsWorld`／`ContactSolver.project`）由此再次自证。

### 10.7 按压与拖拽回归复跑（改前改后各一个二进制）

改前二进制由纯 `git archive HEAD` 快照编出，改后由 10.1 的快照编出，`press_main` 同一组命令各跑一次：

| 命令 | 改前 | 改后 | 结论 |
|---|---|---|---|
| `press --quasi --grab 5` | 力5.0 N 内陷 **20.10 mm**、cm漂移 27.79 mm、面积比 0.9962、λ 5.957 | 同上整行 | **逐位相同** |
| `--pressdrag 5 --shape round` | — | — | **逐位相同** |
| `--pressdrag 5 --shape notes` | — | — | **逐位相同** |
| `--pressdrag 5 --shape donut` | — | — | **逐位相同** |
| `--pressdrag 5 --shape rabbit-cookie` | — | — | **逐位相同** |
| `--pressdrag 5 --shape heart` | — | — | **逐位相同** |
| `--pressdrag 5 --shape treble` | 第11帧起 **自交2对、腔间1对**，到第88帧仍 自交1／腔间1（环距4+:1），并打出 9 条「解缠触发 边25×边29 环距4」 | **全程 自交0、腔间0**，解缠一条不触发 | **既有缺陷被治好** |
| `--pressdrag 5 --shape bunny` | 面积比 0.998→0.985，自交0 腔间0 | 面积比 0.999→0.986，自交0 腔间0 | 末位微动，两边都无交错 |

三条都与第 6 节前一位记的数字对上（20.10 mm；treble 2／1 → 0／0；bunny 0.998…0.985 → 0.999…0.986）。
treble 那一格值得说清：改前它在 `--pressdrag` 下**本来就有一对环距 4 的持久自交**、且全程不解，
带符号屏障把它一并解掉了——这是本轨的额外收益，不是回归。

### 10.8 本次复跑没覆盖的

- `notes_spawn_main` 的出生场景（第 6 节末那张 band／tiles 表，含「band:0.90／0.92 帧内峰值顶点位移 49 → 115 mm、
  10 秒累计自转 -12.6 → -35.9 度」这条**甲造成的副作用**）：本次**未重跑**，是前一位 agent 的实测，列为继承数据。
  它是本轨目前唯一已知的负面数字，需求方若在意，要先复跑再谈收敛。
- 第 8 节的 `PhysicsWorld` hunk 仍未落（那个文件归退避轨），候选乙目前仍挂在 `SoftBalloon.deformationBrake` 上，
  因此球皮外力 `applySurfaceForce` 也吃这份衰减；本轨实测在按压与 `--pressdrag` 场景下该系数恒为 1，故逐位不变。
- 实机手感没有验证（本轨不开窗口）：贴墙「掰不动」那一下的观感、贴墙跟随误差涨到 304 到 540 mm 是否可接受，
  要需求方实机看。
- 候选丙（刚体兜底）默认关，只有 A/B 数据，没有实机评价。
