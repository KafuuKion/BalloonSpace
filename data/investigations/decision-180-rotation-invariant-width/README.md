# 决策180 形变判据旋转不变化：实施与A/B原始数据

日期 2026-09-17。基线 HEAD `d7d83e7`（分支 main）。改动留在工作树，未提交。

## 1. 改法

唯一改动文件：`Sources/BalloonCore/SoftBalloon.swift`。

- `SoftBalloon.rotationInvariantWidthEnabled`（`static var`，默认 `true`）：`:711` 附近。关掉即回到2026-09-17之前的行为，只为A/B保留。
- `SoftBalloon.restFrameRotation()`（`:722` 附近）：质量加权2D Kabsch，`θ = atan2(Σ m_i (r_i × p_i), Σ m_i (r_i · p_i))`，r、p 分别是静息与当前位置相对**各自质量加权质心**的偏移，返回 `(cosθ, sinθ)`，退化（`len ≤ 1e-18` 或非有限）时返回恒等。
- `SoftBalloon.goalWidth(along:)`（`:749` 附近）：探测方向 n 先按 `R⁻¹` 转回静息坐标系再投影 `restPositions`，缩放 s 不变。

**口径为什么放在 `goalWidth` 自己身上**：`goalWidth` 有两类调用者，交互侧经 `widthRatio` / `squeezeFraction` / `deformationRisk`（`PhysicsWorld.swift:948`、`:1018`、`:1028`、`:1443`），退避侧 `RetreatStateMachine.swift:95` **直接调 `goalWidth` 并自己算 `q = 1 - width/free`**，不经 `squeezeFraction`。把旋转放进 `goalWidth`，两侧必然共用同一条口径；放在任何一个调用者身上都会漏掉另一侧。改后 `squeezeFraction`、`worstSqueezeFraction`、`widthRatio`、`deformationRisk` 与 `RetreatStateMachine.observe` 的 `q` 语义一致：都是「这个方向相对同一块材料方向被压掉了多少」。

新增测试文件（只打印，不加判据）：`Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift`。
未改 `Tests/BalloonCoreTests/DragBrakeOrientationTests.swift`。

## 2. 旋转不变性为什么是精确的（构造证明，非实测）

设当前构型 X，任取刚体旋转 R(φ)。
- 分子：`projectedWidth(n | R·X) = projectedWidth(R⁻¹n | X)`。
- 分母：Kabsch 拟合角满足 `θ(R·X) = θ(X) + φ`，故 `goalWidth(n | R·X) = goalWidth_old(R(θ(X)+φ)⁻¹·n) = goalWidth(R(φ)⁻¹n | X)`。

两者以同一个 `R(φ)⁻¹` 变换，比值逐位不变。`deformationRisk` 取 x、y 两轴的较大者：转90度时 `{(1,0),(0,1)} → {(0,1),(-1,0)}`，投影宽度对方向取反不变，是**同一个方向集**，所以0度与90度两列**精确相等**（下表实测确认）。转15度等非90度倍数时采样的是另外两条材料方向，因此扫描曲线是连续变化而不是恒定值——实测这7个形状在参考朝向下濒危度本来就是0.000，整条扫描线因此全是1.00。

## 3. 数字一：濒危度与拖拽刹车（`RotationInvariantWidthReportTests.testRiskAndBrakeTableBeforeAndAfter`）

`limit = max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05) = 0.2`。绕质心纯刚体旋转，形变量按定义为零。

### 改前（`rotationInvariantWidthEnabled = false`）

| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |
|---|---|---|---|---|
| round | 0.000 | 1.000 | 1.000 | 0.000 |
| heart | 0.000 | 0.367 | 1.000 | 1.000 |
| treble | 0.000 | 1.000 | 1.000 | 0.000 |
| notes | 0.000 | 0.807 | 1.000 | 0.645 |
| donut | 0.000 | 0.094 | 1.000 | 1.000 |
| bunny | 0.000 | 1.000 | 1.000 | 0.000 |
| rabbit-cookie | 0.000 | 0.886 | 1.000 | 0.380 |

与 `docs/development-guide.md` 决策180 那张表**逐形状逐位一致**（该表按濒危度降序排，此处按测试里的形状顺序排，只是行序不同）。

### 改后（`rotationInvariantWidthEnabled = true`）

| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |
|---|---|---|---|---|
| round | 0.000 | 0.000 | 1.000 | 1.000 |
| heart | 0.000 | 0.000 | 1.000 | 1.000 |
| treble | 0.000 | 0.000 | 1.000 | 1.000 |
| notes | 0.000 | 0.000 | 1.000 | 1.000 |
| donut | 0.000 | 0.000 | 1.000 | 1.000 |
| bunny | 0.000 | 0.000 | 1.000 | 1.000 |
| rabbit-cookie | 0.000 | 0.000 | 1.000 | 1.000 |

**「濒危度90度」列等于「濒危度0度」列，7个形状全中。**

## 4. 数字二：逐15度扫描的拖拽刹车（`testBrakeSweepBeforeAndAfter`）

### 改前

```
round： 0度=1.00 15度=1.00 30度=1.00 45度=0.54 60度=0.00 75度=0.00 90度=0.00 105度=0.00 120度=0.00 135度=0.51 150度=1.00 165度=1.00 180度=1.00
heart： 0度=1.00 15度=1.00 30度=1.00 45度=1.00 60度=1.00 75度=1.00 90度=1.00 105度=1.00 120度=1.00 135度=1.00 150度=1.00 165度=1.00 180度=1.00
treble： 0度=1.00 15度=0.00 30度=0.00 45度=0.00 60度=1.00 75度=1.00 90度=0.00 105度=0.00 120度=0.00 135度=0.00 150度=0.00 165度=1.00 180度=1.00
notes： 0度=1.00 15度=1.00 30度=0.93 45度=1.00 60度=1.00 75度=0.80 90度=0.64 105度=1.00 120度=1.00 135度=1.00 150度=1.00 165度=1.00 180度=1.00
donut： 0度=1.00 15度=1.00 30度=1.00 45度=1.00 60度=1.00 75度=1.00 90度=1.00 105度=1.00 120度=1.00 135度=1.00 150度=1.00 165度=1.00 180度=1.00
bunny： 0度=1.00 15度=1.00 30度=1.00 45度=1.00 60度=0.52 75度=0.00 90度=0.00 105度=0.00 120度=0.52 135度=1.00 150度=1.00 165度=1.00 180度=1.00
rabbit-cookie： 0度=1.00 15度=1.00 30度=0.57 45度=0.00 60度=0.00 75度=0.00 90度=0.38 105度=1.00 120度=1.00 135度=1.00 150度=0.60 165度=0.94 180度=1.00
```

treble 是 `1.00 0.00 0.00 0.00 1.00 1.00 0.00 …`，随角度乱跳，正对应需求方「转到横躺丢手、转回去又抓住」。

### 改后

7个形状全部 `0度到180度逐15度 = 1.00`，一格不掉。

## 5. 数字三：纯刚体旋转下的 `worstSqueezeFraction()`

退避判据用的是**原始**挤压量、不除以 limit，默认门限 `squeezeThreshold = 0.50`。

### 5.1 `band_main.swift --rotate` 探针（与 `PROJECT_STATUS.md` 第七节第1条同一条命令）

`git show wip/retreat-and-notes-2026-09-17:scripts/dev/band_main.swift` 取出后，**能直接对着当前 main 的内核 amalgamate + `swiftc -O` 编过**，不依赖 wip 分支上的 `PhysicsWorld` 改动。这条探针把球在零重力下先跑180帧稳定，再绕质心整体转（`positions` 与 `previousPositions` 同步转）。

改前（开关关）：

```
形状	0度	15度	30度	45度	60度	75度	90度	120度	180度
bunny	0.001	0.000	0.020	0.086	0.163	0.269	0.336	0.177	0.001
donut	0.000	0.006	0.021	0.040	0.063	0.040	0.017	0.039	0.000
heart	0.000	0.007	0.034	0.081	0.025	0.021	0.069	0.020	0.000
notes	0.002	0.079	0.146	0.121	0.121	0.153	0.159	0.000	0.002
rabbit-cookie	0.004	0.105	0.161	0.223	0.307	0.299	0.180	0.072	0.004
round	0.000	0.015	0.070	0.164	0.263	0.278	0.283	0.265	0.000
treble	0.015	0.218	0.245	0.279	0.107	0.077	0.221	0.402	0.015
```

改后（开关开）：

```
形状	0度	15度	30度	45度	60度	75度	90度	120度	180度
bunny	0.002	0.001	0.002	0.001	0.002	0.001	0.002	0.002	0.002
donut	0.000	0.001	0.000	0.000	0.000	0.000	0.000	0.000	0.000
heart	0.000	0.000	0.001	0.002	0.000	0.000	0.000	0.001	0.000
notes	0.000	0.001	0.001	0.000	0.000	0.000	0.000	0.001	0.000
rabbit-cookie	0.000	0.000	0.000	0.000	0.000	0.000	0.000	0.000	0.000
round	0.000	0.001	0.001	0.002	0.000	0.000	0.000	0.001	0.000
treble	0.000	0.000	0.000	0.000	0.000	0.000	0.000	0.000	0.000
```

逐形状最大值对照（`PROJECT_STATUS.md` 记的一组与本次「改前」逐位一致，本条同时把那组数复现了一遍）：

| 形状 | `PROJECT_STATUS` 记录 | 本次改前 | 本次改后 | 门限0.50 |
|---|---|---|---|---|
| treble | 0.402（120度） | 0.402（120度） | 0.000 | 从未越过 |
| round | 0.283 | 0.283（90度） | 0.002 | 从未越过 |
| bunny | 0.336 | 0.336（90度） | 0.002 | 从未越过 |
| rabbit-cookie | 0.307 | 0.307（60度） | 0.000 | 从未越过 |
| notes | 0.159 | 0.159（90度） | 0.001 | 从未越过 |
| heart | 0.069 | 0.069（90度） | 0.002 | 从未越过 |
| donut | 0.063 | 0.063（60度） | 0.001 | 从未越过 |

改后残留的 0.000 到 0.002 不是旋转带来的：0度那一列本来就是 0.000 到 0.002（180帧自由演化后的真实微形变），改后整行与0度那一格同量级。

### 5.2 单元测试里的等价扫描（`testWorstSqueezeUnderRigidRotationBeforeAndAfter`）

这一项用的是**刚实例化、未跑帧**的球（5.1 是跑满180帧稳定之后的球），所以数值与5.1不完全相同，趋势一致。

改前：

| 形状 | 最大挤压量(15度网格) | 出现角度 | 最大挤压量(5度网格) | 出现角度 | 越过0.50门限 |
|---|---|---|---|---|---|
| round | 0.283 | 90度 | 0.283 | 90度 | 否 |
| heart | 0.076 | 45度 | 0.076 | 45度 | 否 |
| treble | 0.427 | 135度 | 0.434 | 140度 | 否 |
| notes | 0.161 | 270度 | 0.187 | 85度 | 否 |
| donut | 0.064 | 240度 | 0.064 | 245度 | 否 |
| bunny | 0.336 | 90度 | 0.336 | 90度 | 否 |
| rabbit-cookie | 0.312 | 60度 | 0.343 | 250度 | 否 |

改后：**7个形状全部 0.000**（两档网格都是）。

## 6. 参考对照 A 到 E：逐位不变（实测）

流程按 `data/tests/p1-reference-comparison.md`：`amalgamate.py` → `swiftc -O` → `harness A B C D E` → `compare_reference.py`。

跑之前 `git status` 确认 `Sources/BalloonCore` 下**只有 `SoftBalloon.swift`** 有改动（另一位 agent 的改动都在 `Sources/BalloonSpace` 与 `Tests/BalloonSpaceTests`，不进 amalgam；`amalgamate.py` 只 glob `Sources/BalloonCore/*.swift`）。

三份 JSON：本次开关开、本次开关关（同一份 amalgam 只把默认值 sed 成 false）、仓库内基线 `data/tests/swift-reference-run-2026-09-17.json`。

```
ON  vs OFF （去掉 elapsedSeconds 后）：逐字节相同
ON  vs 基线（去掉 elapsedSeconds 后）：逐字节相同
md5 = bdcf5a12deee0385682f45ed7305dacd（三份相同）
```

唯一的字节差异在 `elapsedSeconds`（墙钟耗时），三份全文其余部分完全一致。

`compare_reference.py` 判定：**全部通过，failures=0，68项**。生成的报告 `p1-reference-comparison-after.md` 与仓库内 `data/tests/p1-reference-comparison.md` **除标题里的文件名外逐行相同**。

这同时证明了 `goalWidth` 确实只被交互与退避路径调用：参考试验 A 到 E 完全不触碰它。

## 7. 测试套件（`--disable-sandbox --scratch-path .build-agent-d --jobs 4`，逐套件 `--filter`）

| 套件 | 执行 | 失败 | 耗时 |
|---|---|---|---|
| CoveredScreenTests | 9 | 0 | 1309.6 s |
| RetreatCoverageTests（文件是 `RetreatTests.swift`） | 5 | 0 | 24.1 s |
| SurfaceForceTests | 13 | 0 | 58.9 s |
| GrabAnchorTests | 3 | 0 | 53.5 s |
| ContactTests | 4 | 0 | 0.2 s |
| WorldTests（`--filter WorldTests` 同时命中 `LegacyPhysicsWorldTests`） | 18 | 0 | 24.5 s |
| DragBrakeOrientationTests | 2 | 0 | 0.1 s |
| RotationInvariantWidthReportTests（本次新增） | 3 | 0 | 1.1 s |
| **合计** | **57** | **0** | |

`CoveredScreenTests` 逐项：

```
testCrushedBalloonComesBackWithoutTeleporting            passed (238.657 s)
testCrushedRetreatDoesNotOscillate                       passed (199.910 s)
testExtremeCoverageStillRetreats                         passed (228.824 s)
testLowCoverageSpawnIsUnchanged                          passed (  0.021 s)
testOrdinaryWindowCoverageSquashesButDoesNotRetreat      passed (639.156 s)
testSetLayerAppliesToEveryGivenBalloon                   passed (  0.341 s)
testSetLayerRoundTripsThroughCodable                     passed (  0.013 s)
testSetLayerSticksAndIsNotUndoneByRetreat                passed (  2.541 s)
testSpawnFallsBackToTheLeastOverlappingSpot              passed (  0.144 s)
```

两项关键判据都过：`testExtremeCoverageStillRetreats`（0.96覆盖下仍然全部退避，且退避后面积亏空 < 0.2）与
`testOrdinaryWindowCoverageSquashesButDoesNotRetreat`（覆盖0.5与0.8下一只都不退，且0.8下面积亏空 > 0.05
——「看得出被压扁」这条**正向**判据也过，说明新口径没有把真实挤压一并抹掉）。

`RetreatCoverageTests` 逐项：`testDraggedBalloonRetreatsToFront`、`testFullScreenWindowMakesEveryoneRetreat`、
`testStaysRetreatedWhileWindowRemains`、`testThrownBalloonKeepsItsPathUnderFullScreenWindow`、
`testUnrecoverableBalloonIsResetAndRetreats`，5项全过。

**两条跑法上的坑，记下来免得下一个人再踩：**

1. `--filter RetreatTests` **匹配不到任何用例**：`Tests/BalloonCoreTests/RetreatTests.swift` 里的类名是
   `RetreatCoverageTests`，`swift test` 的 filter 匹配的是类名不是文件名。第一次跑出 `Executed 0 tests`
   且退出码为0，很容易被当成通过。要用 `--filter RetreatCoverageTests`。
2. `DragBrakeOrientationTests` 第一次 `exit=1`，是 `Sources/BalloonSpace/DisplayDiagnostics.swift:310`
   报 `type 'DisplayDiagnostics' has no member 'minVisibleBalloonPoints'` 的**编译错误**——那是另一位 agent
   正在改的文件，编辑到一半被我这次构建撞上，**与本次改动无关**。5秒后重跑即 2项全过。

## 8. 验收件的打印输出（改后，`DragBrakeOrientationTests`，判据未改）

```
| 形状 | 濒危度(参考朝向) | 濒危度(转90度) | 拖拽刹车(参考朝向) | 拖拽刹车(转90度) |
|---|---|---|---|---|
| round | 0.000 | 0.000 | 1.000 | 1.000 |
| heart | 0.000 | 0.000 | 1.000 | 1.000 |
| treble | 0.000 | 0.000 | 1.000 | 1.000 |
| notes | 0.000 | 0.000 | 1.000 | 1.000 |
| donut | 0.000 | 0.000 | 1.000 | 1.000 |
| bunny | 0.000 | 0.000 | 1.000 | 1.000 |
| rabbit-cookie | 0.000 | 0.000 | 1.000 | 1.000 |

treble：        0度=1.00 15度=1.00 … 180度=1.00
rabbit-cookie： 0度=1.00 15度=1.00 … 180度=1.00
round：         0度=1.00 15度=1.00 … 180度=1.00
```

## 9. 实测与推测的界线

**实测**：第3、4、5、6、7、8节的每一个数字，全部本机跑出来。参考对照三份 JSON 的 md5 相同是 `cmp` + `md5` 的输出。

**推测（未实测）**：
- 第2节的旋转不变性证明是构造性论证，不是数值实验；但第3节的0度/90度两列相等是它的直接实测确认。
- 性能：`goalWidth` 每次多走一遍 O(N) 的 Kabsch。按调用点数，每帧每球约3次（`worstSqueezeFraction` 2次 +
  `RetreatStateMachine.observe` 1次），未做 profile，**未观察到测试耗时异常**（`CoveredScreenTests` 1309 s
  与改前没有可比基线，因为改前没在同一台机器上跑过同一条命令）。若将来成为热点，可在每帧缓存一次转角。
- 需求方报的「treble 横躺拖不动」是否实机复原，**未实机验证**（本次不开窗口、不截屏）。数字上刹车已恒为1.00。

## 10. 未做完的

- 实机复测「拖动 treble 等它转到横躺」的手感（需要开窗口，本次任务范围外）。
- `PROJECT_STATUS.md` 第九节第3条「决策180 的 A/B 未做」可据本文件勾掉；文档更新不在本次文件归属内。
- 改动未提交，留在工作树：`Sources/BalloonCore/SoftBalloon.swift`（改）、
  `Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift`（新增）、本目录（新增）。
