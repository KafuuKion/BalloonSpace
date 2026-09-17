# 「挤压」退避的返回门限：一档扫描与定值（2026-09-18）

分支 main，起点 `ba19a18`。交接段第九节第2条：决策187 把「挤压」的返回判据改成重叠比门限时
**沿用了「压扁」的 `crushReleaseMaxOverlap = 0.25`，没有为挤压单独标定**。本文是那次标定。

所有数字本机实测（`swiftc -O` 合并单文件，或 `swift test`），推测处逐条标注。

## 0. 一句话

门限拆成两个常量，挤压这条走新的 `RetreatStateMachine.squeezeReleaseMaxOverlap`，
**定值 0.30**（原来沿用的 0.25 确实偏严）。压扁那条的 `PhysicsWorld.crushReleaseMaxOverlap` 不动，仍是 0.25。

## 1. 工具与构造

`scripts/dev/band_main.swift` 新增 `--squeeze-release` 模式，另加一个对所有模式都生效的
`--squeeze-threshold <x>`（把挤压这条的返回门限设成 x，用来做「同一条命令只换这一个数」的 A/B）。

```
python3 scripts/dev/amalgamate.py --harness scripts/dev/band_main.swift -o /tmp/band.swift
swiftc -O /tmp/band.swift -o /tmp/band
./band --squeeze-release --calm 0.02 --settle-cap 1500                 # 全表
./band --squeeze-release --truth --calm 0.02 --settle-cap 1500          # 地面真相列（门限1.0，必然返回）
./band --squeeze-release --shapes heart,bunny --covers 0.25,0.30 --thresholds 0.25,0.30,0.35
```

参数：`--shapes`、`--covers`（缩回后窗口盖住包围盒的比例 X）、`--thresholds`、`--truth`、
`--calm`（落定判据的速度阈值 m/s）、`--settle-cap`、`--trace-settle`。

每一格的构造（几何沿用 `--grow --pin-top`，这是唯一会走到「挤压」那条退避的构造，
居中生长太柔和、只会走「压扁」）：

1. 空屏落定 180 帧，球停在底墙上；
2. 横带上边缘钉住、下边缘往下压，直到「挤压」退避成立；**窗口就地冻住**；
3. **等球落定**再摆窗口。退避那一刻球还带着压强，之后几十帧里会飞出去
   （决策181 的位移上限只消掉单帧瞬移、不消掉那股速度）。不等的话按飞行中的包围盒摆窗口，
   等于让窗口追着球，缩窗之后球一落地就自己掉出窗口，门限形同虚设。
   判据取「质心速度连续 30 帧低于 `--calm`」；
4. 前三步里两条返回门限都按成 **-1**（重叠比恒 ≥ 0，于是永不返回），保证各档门限在缩窗之前
   走的是**同一条轨迹**；门限只在缩窗那一刻置成被扫的值；
5. 窗口上边缘不动、下边缘往上收，收到只盖住包围盒的 X；`previousFrame` 填成与当前相同
   （＝「窗口早就在这儿」，接触在返回那一帧全额施加，是更严的一侧）；
6. 观察 420 帧：返回帧、返回后 120 帧的亏空峰与挤压峰与窗口接触数、返回后 300 帧内是否再退避、返回后换层次数。

**`--calm` 取 0.02 而不是 0.01 的原因（实测）**：treble 退避后有一股约 13.5 mm/s 的常驻残余
（`--trace-settle` 打出来的，900 帧里一直是 0.0134 到 0.0140），0.01 那一档它永远落不定、整列作废。
两档 calm 下 round/notes 的读数**只差最后一位**（重叠比最大差 0.001、挤压峰最大差 0.005，
「已松开／仍在挤」的判定一格没变），treble 则从整列「落不定」变成第 312 帧落定。
即这个参数只挪了一点点落定时刻，不改结论。

## 2. 地面真相：窗口缩到 X 之后，它到底还挤不挤

门限取 1.0（重叠比不可能超过 1，于是**必然**在缩窗那一帧返回），量放回普通层之后 120 帧的峰值。
原始输出 `raw/truth-column.txt`、`raw/sweep-round-treble-notes.txt`（门限 1.00 那些行）、
`raw/sweep-extra-shapes.txt`。

**判「还挤不挤」用的是挤压量，不是面积亏空**，理由：这条退避的触发量就是 `worstSqueezeFraction()`
（门限 `squeezeThreshold = 0.50`），取它的一半 0.25 当回滞，与 `observeCoverageRelease` 的
「阈值减回滞」同口径。**任务书写的「亏空峰低于退避门限一半」这条在本构造里判不出东西**：
亏空门限 0.45、一半是 0.225，而 43 格地面真相的亏空峰最大只有 0.183（donut/X=0.40），
即按亏空看「X 一直到 0.70 都算已松开」，那会把门限推到 0.69 以上。如实记下，实际采用挤压量那条。

| 形状 | X | 重叠比 | 亏空峰 | 挤压峰 | 判定 |
|---|---|---|---|---|---|
| round | 0.00 | 0.055 | 0.000 | 0.005 | 已松开 |
| round | 0.10 | 0.144 | 0.003 | 0.083 | 已松开 |
| round | 0.20 | 0.233 | 0.007 | 0.152 | 已松开 |
| round | 0.25 | 0.278 | 0.012 | 0.185 | 已松开 |
| round | 0.30 | 0.322 | 0.019 | 0.215 | 已松开 |
| round | 0.40 | 0.411 | 0.034 | 0.276 | 仍在挤 |
| round | 0.50 | 0.500 | 0.060 | 0.333 | 仍在挤 |
| round | 0.60 | 0.589 | 0.118 | 0.392 | 仍在挤 |
| round | 0.70 | 0.678 | 0.163 | 0.408 | 仍在挤 |
| treble | 0.00 | 0.037 | 0.000 | 0.024 | 已松开 |
| treble | 0.10 | 0.129 | 0.000 | 0.111 | 已松开 |
| treble | 0.20 | 0.222 | 0.000 | 0.199 | 已松开 |
| treble | 0.25 | 0.268 | 0.001 | 0.243 | 已松开 |
| treble | 0.30 | 0.315 | 0.001 | 0.284 | 仍在挤 |
| treble | 0.40 | 0.407 | 0.001 | 0.364 | 仍在挤 |
| treble | 0.50 | 0.500 | 0.003 | 0.434 | 仍在挤 |
| treble | 0.60 | 0.593 | 0.011 | 0.495 | 仍在挤 |
| treble | 0.70 | 0.685 | 0.035 | 0.522 | 仍在挤 |
| notes | 0.00 | 0.050 | 0.000 | 0.040 | 已松开 |
| notes | 0.10 | 0.140 | 0.002 | 0.124 | 已松开 |
| notes | 0.20 | 0.230 | 0.005 | 0.191 | 已松开 |
| notes | 0.25 | 0.275 | 0.008 | 0.230 | 已松开 |
| notes | 0.30 | 0.320 | 0.012 | 0.265 | 仍在挤 |
| notes | 0.40 | 0.410 | 0.020 | 0.331 | 仍在挤 |
| notes | 0.50 | 0.500 | 0.050 | 0.390 | 仍在挤 |
| notes | 0.60 | 0.590 | 0.058 | 0.448 | 仍在挤 |
| notes | 0.70 | 0.680 | 0.141 | 0.479 | 仍在挤 |
| heart | 0.20 | 0.230 | 0.002 | 0.226 | 已松开 |
| heart | 0.25 | 0.275 | 0.004 | 0.259 | 仍在挤 |
| heart | 0.30 | 0.320 | 0.005 | 0.291 | 仍在挤 |
| heart | 0.40 | 0.410 | 0.000 | 0.343 | 仍在挤 |
| bunny | 0.20 | 0.224 | 0.001 | 0.195 | 已松开 |
| bunny | 0.25 | 0.270 | 0.002 | 0.243 | 已松开 |
| bunny | 0.30 | 0.316 | 0.005 | 0.290 | 仍在挤 |
| bunny | 0.40 | 0.408 | 0.011 | 0.386 | 仍在挤 |
| rabbit-cookie | 0.20 | 0.225 | 0.001 | 0.188 | 已松开 |
| rabbit-cookie | 0.25 | 0.271 | 0.001 | 0.237 | 已松开 |
| rabbit-cookie | 0.30 | 0.317 | 0.001 | 0.285 | 仍在挤 |
| rabbit-cookie | 0.40 | 0.408 | 0.002 | 0.380 | 仍在挤 |
| donut | 0.20 | 0.231 | 0.071 | 0.203 | 已松开 |
| donut | 0.25 | 0.276 | 0.093 | 0.243 | 已松开 |
| donut | 0.30 | 0.321 | 0.118 | 0.283 | 仍在挤 |
| donut | 0.40 | 0.410 | 0.183 | 0.363 | 仍在挤 |

**两条直接结论**：

1. **重叠比的分母是包围盒外扩 18 mm 的安全区，所以它与「盖住包围盒 X」差一截常数项**：
   43 格最小二乘拟合出 `重叠比 = 0.047 + 0.906·X`，残差最大 0.010（treble/X=0）。
   于是门限 0.25 其实是「盖住包围盒 22%」，0.30 是「27%」，0.35 是「33%」。
2. **真正的分界在 X = 0.25 与 X = 0.30 之间**，7 个形状里 6 个如此（round 宽一档，到 0.30 仍算松开；
   heart 窄一档，0.25 就已经算挤）。换成重叠比即 **0.278 到 0.315 之间**。

## 3. 全表扫描与计分

判据：(a) 地面真相判「已松开」的格子应当返回；(b) 判「仍在挤」的格子不许返回；(c) 返回后 120 帧不许振荡。
原始输出 `raw/sweep-round-treble-notes.txt`（round/treble/notes × 9 档 X × 7 档门限 = 189 格）、
`raw/sweep-extra-shapes.txt`（heart/bunny/rabbit-cookie/donut × 4 档 X × 门限 0.25/0.30/0.35/1.00 = 64 格）。

**round / treble / notes 的完整网格（27 格/列）**

| 门限 | 该返回没返回 | 不该返回却返回 | 返回后换层 | 300帧内再退避 |
|---|---|---|---|---|
| 0.15 | 7 | 0 | 0 | 0 |
| 0.20 | 7 | 0 | 0 | 0 |
| 0.25（决策187 沿用值） | 4 | 0 | 0 | 0 |
| **0.30（定值）** | **1** | **0** | **0** | **0** |
| 0.35 | 0 | 2 | 0 | 0 |
| 0.40 | 0 | 2 | 0 | 0 |
| 0.50 | 0 | 7 | 0 | 0 |

**并上另外 4 个形状之后（43 格/列，只跑了 0.25/0.30/0.35 三档）**

| 门限 | 该返回没返回 | 不该返回却返回 | 返回后换层 | 300帧内再退避 |
|---|---|---|---|---|
| 0.25 | 7（round/treble/notes/bunny/rabbit-cookie/donut 的 X=0.25 和 round 的 X=0.30） | 0 | 0 | 0 |
| **0.30** | **1**（round/0.30，重叠比 0.322） | **1**（heart/0.25，重叠比 0.275、挤压 0.259，刚过 0.25 一点点） | **0** | **0** |
| 0.35 | 0 | 7（六个形状的 X=0.30 加 heart/0.25，挤压 0.259 到 0.291） | 0 | 0 |

**0.30 是唯一两侧都只剩一格临界的档位**，而且那两格都贴着分界线（0.322 对门限 0.30；挤压 0.259 对回滞 0.25）。
0.25 与 0.35 各有 7 格错在同一侧。

**返回延迟一律是 0 帧**（判据每帧都在算，缩窗那一帧就放行），所以「N 帧内返回」这条在任何通过的档位上都是 N = 1。

**(c) 振荡：全表 253 格里返回后 120 帧的亏空峰一格都没越过退避门限 0.45（最大 0.183），
返回后换层 0 次、300 帧内再退避 0 次。** 这条判据在本构造里**区分不出门限**，
不能用它来支持放宽——treble 在 X = 0.70 时放回去挤压量已经到 0.522（越过 `squeezeThreshold = 0.50`），
只是没有连续 0.16 s 的反向接触，差一步就会再退避。

## 4. 为什么取偏严的一侧

0.30 与 0.35 在「不振荡」上打平，选 0.30 是因为**错的方向不对称**：
放回去时窗口还压着，正是决策169 那条「回到窗口内部被 SDF 逐顶点撕平」的入口
（那次实测 6 帧内亏空 0.000→0.997、随后 6.65 m/s 弹开）。本次扫描在 0.35 / 0.40 上没量到再退避，
但那只是这一种几何（一条全宽横带、球贴底墙），不足以支持再放宽。**这一句是判断，不是实测。**

## 5. 改了什么

| 文件 | 改动 |
|---|---|
| `Sources/BalloonCore/RetreatStateMachine.swift` | 新增 `public static var squeezeReleaseMaxOverlap = 0.30`（含标定理由注释）；`observeRetreated` 的 `maxOverlap` 默认值由 `0` 改成这个常量 |
| `scripts/dev/band_main.swift` | 新增 `--squeeze-release` 扫描模式与全局 `--squeeze-threshold` |
| `Tests/BalloonCoreTests/SqueezeReleaseThresholdTests.swift` | 新增 2 条守门用例 |

**还差一处、不在本轨可改文件之列**：`PhysicsWorld.swift` 里 `observeRetreated` 的调用点仍然显式传
`PhysicsWorld.crushReleaseMaxOverlap`，因此**在这一行改掉之前，新常量对产品路径不生效**。要的 hunk
（行号会随另一位 agent 的改动漂，按 `observeRetreated` 这个调用点认；写这行时是第 2071 到 2072 行，
**另一个** `crushReleaseMaxOverlap` 调用点在第 2061 行、属于 `observeCrushRelease`，**不要动**）：

```diff
                 } else if b.retreat.observeRetreated(windows: lastObstacles.windows, boundingBox: b.body.boundingBox,
-                                                     maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
+                                                     maxOverlap: RetreatStateMachine.squeezeReleaseMaxOverlap) {
                     returnToNormal(b)
                 }
```

顺带可以删掉 `crushReleaseMaxOverlap` 声明后面那段「挤压这一条退避的返回门限，也用同一个重叠比例」的注释
（写这行时是第 161 到 165 行），它已经被 `squeezeReleaseMaxOverlap` 的注释取代。
**本文所有扫描数字都是在打了这个 hunk 的隔离快照上量的。**

## 6. 第七节基线数字：改前 / 改后

原始输出 `raw/grow-pintop-ab.txt`、`raw/band-baselines-ab.txt`。命令只差 `--squeeze-threshold` 一个数。

| 复现 | 量 | 改前 0.25 | 改后 0.30 | 参考 0.35 |
|---|---|---|---|---|
| `--grow --pin-top`（挤压退避那一条） | 退避帧 | 149 | 149 | 149 |
| | 返回帧 | 194 | **192** | 191 |
| | 末态层级 | normal | normal | normal |
| | 840 帧里换层次数 | 2 | 2 | 2 |
| | 最大单帧质心位移 | 40.0 mm | 40.0 mm | 40.0 mm |
| 横带 95%、3窗、6只、第300帧缩回 55% | 退避只数／成因 | 4 只全是**压扁** | 同 | 同 |
| | 换层次数 | 8 | 8 | 8 |
| | 普通层最大亏空 | 0.670 | 0.670 | 0.670 |
| 横带 70% | 退避只数 | 0（亏空 0.011） | 同 | 同 |
| 横带 85% | 退避只数 | 0（亏空 0.179） | 同 | 同 |
| 横带 90% | 退避只数 | 0（亏空 0.420） | 同 | 同 |

**横带那三档与 95% 缩回档逐位不变**，因为它们走的全是「压扁」那条退避（`bandReason` 打的就是「压扁」），
返回门限仍是 `crushReleaseMaxOverlap`，本次没动。**这条改动的影响面只有「挤压」那一条。**

**一条记录更正（实测）**：第七节记的「退避 165 帧、返回 189 帧」在今天的 main 上复现不出原样，
同一条 `--grow --pin-top` 得到 **149 / 194**。那组数是决策181、190、191 落地之前量的
（单帧位移上限、解缠动量补偿、颈根 λ 帽都会改这条轨迹），不是本次造成的。
性质一致：退避一次、返回一次、末态 normal。

`--grow --pin-top` 这一档的返回**不是靠窗口让开**，而是靠退避那下的压强把球弹出窗口覆盖区
（遮盖比 0.940 → 0.193），所以门限只影响它早回还是晚回两帧，这也是它对门限不敏感的原因。

## 7. 验收

隔离快照：`git archive HEAD` 后只覆盖本轨改的 3 个文件（工作树里另一位 agent 有未跟踪的
`BalloonDecor.swift` / `OverlayConfig.swift` / `OverlayResolver.swift`，不能直接拿工作树跑）。
命令统一带 `--disable-sandbox --scratch-path …/.build-agent-o --jobs 3`。

| 套件 | 执行数 | 失败数 | 耗时 |
|---|---|---|---|
| `SqueezeReleaseThresholdTests`（新增） | 2 | 0 | 10.6 s |
| `RetreatCoverageTests` | 5 | 0 | 25.1 s |
| `FrameDisplacementCapTests` | 6 | 0 | 294.7 s |
| `ContactTests` | 4 | 0 | 0.3 s |
| `SurfaceForceTests` | 13 | 0 | 82.1 s |
| `CoveredScreenTests` | 9 | 0 | 1747.7 s |

（`--filter RetreatTests` 匹配不到任何用例，类名是 `RetreatCoverageTests`；每一行的执行数都非零。）

参考试验 A 到 E（流程按 `data/tests/p1-reference-comparison.md`）：
去掉 `elapsedSeconds` 后规范化 JSON 的 md5 = **`bdcf5a12deee0385682f45ed7305dacd`**，
与仓库基线 `data/tests/swift-reference-run-2026-09-17.json` **逐位相同**；
`compare_reference.py` failures = 0、68 项；生成报告与 `data/tests/p1-reference-comparison.md`
除标题行外**逐行相同**（`raw/p1-reference-comparison-squeeze.md`）。
结构上也说得通：`ReferenceExperiments` 直接调 `SoftBalloon.substep`，根本不经过退避状态机。

## 8. 守门测试

`Tests/BalloonCoreTests/SqueezeReleaseThresholdTests.swift`，2 条：

- `testSqueezeReleaseUsesItsOwnThresholdNotTheCrushOne`（状态机层，0.001 s）：
  包围盒 0.3×0.3、窗口横向铺满安全区、竖向占 ratio，于是重叠比就是 ratio。
  重叠比 0.28 要返回、0.33 不返回；同一个 0.28 按 `crushReleaseMaxOverlap` 的口径**不返回**
  （两条门限分家的直接证据）；不在 `blockerIDs` 里的窗口盖满也不拦返回。
  **改回 0.25 即红**（实测：`("0.25") is not greater than ("0.25")` 等 3 处断言失败）。
- `testRetreatedBalloonReturnsOnlyAfterTheWindowStopsPressingIt`（世界层，8.4 s）：
  走完第 1 节那套构造，然后**两段缩窗**：先缩到盖住包围盒 40%（放回去会被挤到 0.28，不许返回，
  断言层级仍是 `.behind`），再缩到 20%（挤压只剩 0.15，必须在 5 帧内回 `.normal`），
  最后再跑 120 帧断言不再退避、不再换层。两段写在一条用例里是因为前半段的几何正是后半段的起点，
  分开写要把 700 帧的前置跑两遍。

  这一条**守的是行为不是数值**：20% 那一档重叠比 0.233，在 0.25 与 0.30 下都会返回，
  所以它在打 hunk 之前和之后都是绿的。数值本身由上面那条状态机用例守。

## 9. 没做的

1. **`PhysicsWorld.swift` 里 `observeRetreated` 的调用点没改**（第 5 节的 hunk），不在本轨可改文件之列。
   **在它落地之前，产品路径上的挤压返回门限仍然是 0.25。**
2. **只扫了一种几何**：一条全宽横带、球贴底墙、窗口下边缘往下压。
   窗口从侧面来、两个窗口对夹、窗口一边移动一边缩，都没扫。
3. **`--truth` 那一列的「已松开／仍在挤」分界用的是 `squeezeThreshold` 的一半（0.25）**，
   这个回滞系数本身没有标定，是沿用 `observeCoverageRelease` 的口径。
   分界挪到 0.30 的话 0.35 也能通过，挪到 0.20 的话只有 0.25 能通过——**定值对这个系数敏感**。
4. **没有实机评价**。0.30 对着的是「窗口盖住气球包围盒约 27%」，屏幕上好不好看没人看过。
5. 「压扁」那条的 0.25 同样没有标定过（决策169 定的），本次没动。
