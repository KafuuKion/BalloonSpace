# 修颈根：窗口挤压与气球互碰把颈根撑成喇叭口、λ 一接触就越过 λ_max

- 日期：2026-09-17。承接决策186（量出、未修）与 `data/investigations/neck-contact-path/README.md`。
- 改动文件：`Sources/BalloonCore/SoftBalloon.swift`、`Sources/BalloonCore/ContactSolver.swift`、
  `scripts/dev/neck_contact_main.swift`（扩了 `--stage`／`--fix`／`--ring` 等模式）、
  新增 `Tests/BalloonCoreTests/NeckRootStretchTests.swift`。**没有碰** `PhysicsWorld.swift`、
  `PhysicsSettings.swift`、`WorldSnapshot.swift`、`RetreatStateMachine.swift`、`Sources/BalloonSpace/*`。
- 全程离屏。所有数字都是本机实测；凡是推测都会写明「推测」。
- 口径沿用决策186：颈长沿颈自己的中线量；**从 `git archive HEAD` 的干净快照编译**，只覆盖本轨改的文件
  （工作树里另有两位 agent 的半成品，`amalgamate.py` 会把它们卷进来）。

```bash
SNAP=/tmp/neck-root-fix && mkdir -p $SNAP && git archive HEAD | tar -x -C $SNAP
cp Sources/BalloonCore/{SoftBalloon,ContactSolver}.swift $SNAP/Sources/BalloonCore/
cp scripts/dev/neck_contact_main.swift $SNAP/scripts/dev/
cp Tests/BalloonCoreTests/NeckRootStretchTests.swift $SNAP/Tests/BalloonCoreTests/
cd $SNAP
python3 scripts/dev/amalgamate.py --harness scripts/dev/neck_contact_main.swift -o /tmp/nc.swift
swiftc -O /tmp/nc.swift -o /tmp/nc            # 本机约 20 s
/tmp/nc --fix off                             # 改前（与决策186 的主扫描逐位相同）
/tmp/nc --fix neck --ring 2                   # 改后（产品默认）
/tmp/nc --fix global                          # A/B：全部边都夹到 λ_max
/tmp/nc --stage --fix off --shape round --scenario top --target 0.95   # 逐阶段根因
```

## 1. 根因：不是接触把边推开的，是腔面积硬约束把颈挤出去、而 λ_max 那条帽子不收敛

新加的 `--stage` 模式借 `SoftBalloon.diagnosticStageHook`（默认 nil，产品路径只多几次 nil 判断）
在子步内部逐阶段读边 λ。`PhysicsWorld` 把子步的各阶段拆开逐球调用，从外面只看得到帧末。

round / top 压到面积比 0.9500、窗口冻结后的准静态平衡（四个子步读数**逐位相同**，是真平衡）：

| 子步阶段 | λ颈根峰 | λ全球峰 | 越 λ_max 的边数 | 前 5 大边 |
|---|---|---|---|---|
| 1 预测＋膜（`beginSubstep`） | 10.596 | 10.596 | 6 | 0:10.596 2:9.679 92:8.140 94:7.392 4:6.975 |
| 2 **接触后**（墙＋窗口 SDF＋球间） | **10.596** | 10.596 | 6 | 0:10.596 2:9.679 94:7.392 4:6.975 92:**6.722** |
| 3 腔面积后（`projectGasArea`，零柔度） | **33.672** | 33.672 | 12 | 2:33.672 92:28.309 93:11.625 1:11.523 0:10.596 |
| 4 逐边后（`projectEdges`，含 λ_max 硬帽） | **16.272** | 16.272 | 10 | **91:16.272** 0:11.159 2:8.364 94:6.732 93:6.560 |
| 5 形状匹配后 | 15.665 | 15.665 | 8 | 91:15.665 0:11.183 2:8.484 94:6.965 4:6.382 |
| 6 `clampEdgeStretch(8.715)` 后 | 8.711 | 8.724 | 11 | 90:8.724 91:8.711 0:8.709 92:8.709 2:8.484 |
| 7 附着＋`PhysicsWorld` 6.5 再兜底后 | 8.709 | 8.709 | 11 | — |

三条读法，每条都能逐位复现（`raw/stage-round-notes-treble.txt` 另有 notes 与 treble 两组）：

1. **接触本身没有拉长颈根边**：阶段 1→2 的 λ颈根峰 10.596 → 10.596 一位不动，边 92 反而从 8.140
   被压短到 6.722。notes 是 14.406 → 13.921（降），treble 10.510 → 10.510（不动）。
   决策186 里「接触修正没有把气嘴区当成一段有刚度的材料」这句话在方向上是对的，但**推开颈根的不是接触**。
2. **真正把它撑开的是腔面积零柔度硬约束**：窗口把主腔压扁，`projectGasArea` 必须把面积还回来，
   而整只球唯一还能外扩的地方就是颈——**一个阶段** λ颈根 10.6 → **33.7**（notes 13.9 → 49.9、treble 10.5 → 18.9）。
3. **`projectEdges` 里那条 λ_max 硬帽只扫一遍高斯-赛德尔，只能把违约挪给邻边**：
   33.7 只收到 16.3（notes 49.9 → 32.0、treble 18.9 → 8.2），而且**峰值换了一条边**——
   边 91 在面积阶段还进不了前五，边阶段之后成了最大的 16.272。夹住一条边就把相邻那条拉得更长，
   这正是决策113 给 `clampEdgeStretch` 写 8 轮扫掠的原因。

**一句话根因**：`Sources/BalloonCore/SoftBalloon.swift:1549` 的 `projectEdges` 里那条 λ_max 硬帽
（`len > cap` 一支、柔度 0）是**单遍**高斯-赛德尔，在一整串超限的轮廓上只会把违约挪给邻边；
子步里唯一收敛的限幅器只剩 `clampEdgeStretch`（`SoftBalloon.swift:648`，8 轮扫掠、带链式传播），
而它的上限是 1.5×λ_max 的兜底线 8.715——**平衡态的 λ 由「最后一个收敛的限幅器」决定，
颈根于是停在兜底线上，而不是材料上限上**。

这条推论还解释了候选乙为什么无效（见下）：在 `projectEdges` 那一步做得再好，后面的形状匹配、
附着、翻转兜底都会把它顶回去，只有最后那个收敛的限幅器算数。

## 2. 候选对照（round / notes / treble，从上压，四档；原始输出 `raw/candidates-top.txt`）

| 候选 | 做法 | λ颈根峰（round 0.99/0.95/0.90/0.85） | notes 同四档 | treble 同四档 | 判定 |
|---|---|---|---|---|---|
| **off**（改前） | — | 8.71 / 8.71 / 8.94 / 9.31 | 12.03 / 12.23 / 12.34 / 12.35 | 6.19 / 8.37 / 8.71 / 8.71 | 基准 |
| **甲-颈根**（采用） | 子步末尾对颈根／气嘴区的边做 λ ≤ λ_max 的收敛硬投影，超出部分按质量分回两端 | **5.81 / 5.81 / 5.81 / 5.81** | 5.81 / 5.81 / 5.81 / 5.81 | 5.81 / 5.81 / 5.81 / 5.81 | **采用** |
| 甲-全局 | 同上，但对**全部**边 | 5.81 / 5.81 / 5.82 / 5.88 | 5.81 / 5.81 / 5.81 / 5.83 | 5.81 / 5.81 / 5.89 / 6.02 | 否，**A 到 E 变了**（见 §5） |
| 乙 | 颈根／气嘴区的**边约束**额外扫 8 遍（`neckEdgeExtraSweeps`） | 6.20 / 8.71 / 8.71 / 8.99 | 9.18 / 11.02 / 11.40 / 11.28 | 5.71 / 5.80 / 6.20 / 8.71 | 否 |
| 丙 | 接触修正按「该顶点所在边的当前 λ」衰减（0.8 λ_max 起，λ_max 时归零），窗口与球间同一套系数 | 6.42 / 8.71 / 11.00 / 13.41 | 12.03 / 12.37 / 12.81 / 12.66 | 5.85 / 6.56 / 8.61 / 11.20 | 否，**更糟** |

- **乙为什么无效**：它把力气花在 `projectEdges` 那一步，而平衡态由最后一个收敛的限幅器决定。
  副作用还很大：notes 的**自由态** λ颈根 从 4.90 被改成 6.30（它改的是每子步都跑的产品路径约束）。
- **丙为什么更糟，而且必须否**：它按设计就是「越接近材料上限推得越少」，于是窗口压不动气球——
  round 目标 0.95 只压到 **0.9740**、目标 0.90 只压到 0.8785，窗口力从 12.2 N 掉到 **2.3 N**；
  treble 目标 0.85 反而冲到 0.7999。λ 峰值不降反升（round 0.90 档 8.94 → **11.00**、0.85 档 9.31 → **13.41**），
  因为衰减把位移转给邻居之后，形变集中到更少的几条边上。这一条直接踩中「改动不应让窗口压不动气球」。

## 3. 采用的修法

三处改动，全部在本轨拥有的文件里，都带开关、默认开、关掉逐位回旧行为：

1. `SoftBalloon.clampEdgeStretch` 改成**两档上限在同一组扫掠里一起夹**：颈根／气嘴区那一档是
   `law.lambdaMax`，其余边仍是传进来的 `options.maxEdgeStretch`。
   *为什么要合在一起*：先夹松的再夹紧的时，紧的那一轮把超出部分挤给窗口外的邻边，而松的那一轮已经跑完，
   实测 round/top 0.95 档颈根回到 5.806、**紧挨着窗口外的边 90 却被顶到 14.677**，只是把喇叭口往外挪一格。
2. 颈根窗口 `neckStretchRing = 2`：从气嘴区顶点沿环再往主体走 2 步，正好等于探针「站 0 到 4」的口径。
   `nozzle == nil` 时掩码全假，**参考试验 A 到 E 结构上不进这条路**（§5 已逐位证明）。
3. `unfoldInvertedRegions` 末尾补一次颈根投影。
   *为什么*：`PhysicsWorld` 在 6.5 的逐边兜底**之后**还有一步翻转区兜底（决策123），它按刚体拟合把翻转的
   区域拉回参考形状，会重新拉长颈根边。实测 round/top 0.95 档「兜底后 5.806 → 翻转兜底之后 **6.370**」，
   把 `PhysicsWorld.unfoldRate` 设成 0 时全档回到 5.81（`--unfold 0`，逐位可分离）。
   那一步的调用顺序在 `PhysicsWorld` 里、不归本轨改，所以在它自己末尾补。

开关（都在 `SoftBalloon` 上，没有进 `PhysicsSettings`）：
`neckStretchClamp`（`.off` / `.neck` 默认 / `.global`）、`neckStretchRing = 2`、`clampSweeps = 8`、
`neckEdgeExtraSweeps = 0`（候选乙）、`contactLambdaFalloff = false` 与 `contactFalloffOnset = 0.8`（候选丙）。
候选丙在 `ContactSolver.project` 里也接了同一套系数（+9 行），默认关。

**扫掠轮数不是瓶颈**：`--clamp-sweeps 8 / 24 / 64` 三档读数逐位相同（`round/top` 四档），
残差来自翻转兜底那一步，不是没收敛。

## 4. 逐形状逐档验收（7 形状 × 3 场景 × 4 档 = 84 行）

完整表在 `raw/table.md`（改前/改后并列，另带全局版一列）；原始输出 `raw/scan-off.txt`、
`raw/scan-neck2.txt`、`raw/scan-global.txt`。摘要：

- **λ颈根峰：84 行全部回到 λ_max 以内**。改前 4.36 到 12.38，改后最大 **5.83**（λ_max = 5.806，
  0.4% 的残差出现在 notes 0.85 与 0.90 这两档，是翻转兜底与 8 轮扫掠的共同残差，不是系统性越界）。
  `--fix off` 的 84 行与决策186 主扫描的对应行逐位相同，A/B 是干净的。
- **λ全球峰**：改前 4.43 到 12.38，改后 4.43 到 8.73。颈根窗口外的主腔边仍然会顶到 1.5×λ_max 的兜底线
  （本来就是那样），但**没有因为夹了颈根而变得更糟**；rabbit-cookie／bunny／notes 那几行原来冲到
  10.0 到 12.4 的，现在都被压回 8.7 一线。
- **主腔面积压缩比不变，窗口照样压得动**：84 行的「保持面积比」两两对照，绝大多数逐位或到小数点后三位相同；
  最大的两处是 heart/top 0.85 档 0.8678 → 0.8380（压得**更深**）与 treble/pair 0.90 档 0.9046 → 0.9186
  （压得浅 1.4%）。窗口力同档相差多在 ±0.5 N 以内。
- **颈长／颈根宽**：颈长的虚假增幅显著回落（round/top 0.95 档 +65.5% → +46.3%、treble/top 0.90 档
  +143.2% → +95.7%、notes/top 0.85 档 +86.8% → +50.0%）；**颈根宽只小幅改善**
  （round/top 0.95 档 +432% → +371%）。说明白：**λ 越界修好了，喇叭口的几何还在**——
  主腔被压掉的面积必须去别处，零柔度的腔面积约束还是会把轮廓挤进颈里，只是球皮不再被拉到材料上限之外。
  这是本次改动**没有**解决的部分。
- **notes 的永久形变**（`raw/notes-release900.txt`，撤走窗口 900 帧＝15 s）：

  | 场景/档 | 撤走后颈长% 前→后 | 撤走后气嘴长% 前→后 | 撤走后 λ颈根 前→后 | 撤走后面积比 前→后 |
  |---|---|---|---|---|
  | top 0.95 | +16.1% → **−2.4%** | +146.8% → **+6.6%** | 10.18 → **5.81** | 0.9988 → 0.9984 |
  | top 0.90 | +17.4% → −1.8% | +149.9% → +4.6% | 9.90 → 5.81 | 0.9981 → 0.9984 |
  | side 0.95 | +15.4% → −1.8% | +146.7% → +12.1% | 10.13 → 5.81 | 0.9990 → 0.9978 |
  | side 0.90 | +14.2% → −2.9% | +152.0% → +15.4% | 9.60 → 5.81 | 0.9980 → 0.9976 |
  | pair 0.95 | +14.5% → −3.2% | +152.6% → +7.1% | 9.86 → 5.81 | 0.9989 → 0.9982 |
  | pair 0.90 | +14.7% → +2.2% | +150.3% → +16.2% | 9.70 → 5.43 | 0.9981 → 1.0000 |

  **几何上的永久形变基本消掉了**（颈长 +14~17% → −3~+2%，气嘴长 +147~153% → +5~16%），
  但 λ 残留停在 **5.81 = λ_max**，**没有回到判据要求的 4.5 以内**。做不到的原因（实测，不是推测）：
  撤走窗口之后腔面积约束仍然要求把颈根撑过 λ_max，夹子于是一直在起作用；
  把 `PhysicsWorld.unfoldRate` 设成 0 后读数不变（5.81），**不是翻转兜底造成的**。
  notes 的自由态全球最大边本来就是 6.032 > λ_max（决策186 §2 已记），它是最难的一只。
- **新出现的残留（要记一笔的代价）**：84 行里有 2 行原来能完全回落、现在留下了一个被 λ_max 夹住的残留
  （`raw/residual-release900.txt`，900 帧口径）：
  bunny/side/0.90 撤走后 λ 4.36 → **5.81**、面积比 1.0000 → 0.9994；
  rabbit-cookie/pair/0.95 撤走后 λ 4.36 → **5.81**、面积比 0.9999 → **0.9946**。
  两行都是「夹子把颈根钉在材料上限上之后，卸载时那一段没能自己缩回去」。量级远小于 notes 原来的 10.x，
  但方向上是变差的，**没有进一步追**。

## 5. 参考试验 A 到 E

流程按 `data/tests/p1-reference-comparison.md`：`amalgamate.py` → `swiftc -O` → `./kernel_ref A B C D E --time`
→ 去掉 `elapsedSeconds` 后规范化 JSON 取 md5。

| 模式 | md5 | 判定 |
|---|---|---|
| 仓库基线（决策187、190 记录） | `bdcf5a12deee0385682f45ed7305dacd` | — |
| `neckStretchClamp = .off` | `bdcf5a12deee0385682f45ed7305dacd` | 逐位相同 |
| **`.neck`（产品默认）** | **`bdcf5a12deee0385682f45ed7305dacd`** | **逐位相同**，`compare_reference.py` failures=0 |
| `.global` | `5fa90e6f7bf40a42d168c83ef5814d44` | **变了**，failures=5 |

`.neck` 逐位不变是**实测**，不是靠「A 到 E 没有 nozzle」这条推理；两者互相印证。

`.global` 变在哪（留给编排者判断要不要另立项重标基线）：试验 C 的「全程最大边 λ」8.5481 → 6.2483、
最小面积比 0.94248 → 0.93345（跌破 Python 参考的 0.9425，`compare_reference.py` 判红）、
终态平衡压差 9653 → 9351；试验 E 的 `standard_to_empty` 0 s 阶跃最大边 λ **34.291 → 7.080**、
最大顶点速度 36.73 → 11.11 m/s。也就是说全局硬投影在物理上更干净（放空阶跃时那个 λ = 34 的瞬态直接没了），
但它要重标 A 到 E 的基线，不是这条轨能定的事。

## 6. 守门测试

新增 `Tests/BalloonCoreTests/NeckRootStretchTests.swift`：窗口从上把 round 压到主腔面积比 0.95，
断言颈根边（站 0 到 4，与探针同口径）λ 峰值 ≤ λ_max×1.001。冲击瞬态的前 120 帧不计峰值，
守的是准静态平衡。

- **改前（`neckStretchClamp = .off`）红**（`raw/guard-red.txt`）：
  `XCTAssertLessThanOrEqual failed: ("8.708580837989667") is greater than ("5.811519999999999")`
  `— 颈根边 λ 峰值 8.709 越过材料上限 5.806（自由态 4.366，面积比 0.9500）`
- **改后（默认 `.neck`）绿**（`raw/guard-green.txt`）：`Executed 1 test, with 0 failures ... (35.901 seconds)`

## 7. 已验收行为的回归

- **`press_main --quasi --grab 5` 守门**：`indent_mm` 20.09 → **20.10**（+0.05%），
  `cm漂移` 27.83 → 27.79 mm、`面积/标准` 0.9964 → 0.9962、`max_lambda` **6.803 → 5.957**。
  微动的成因清楚：这一档按压本来就把某几条边拉过了 λ_max（6.803），夹子在颈根那一段生效了，
  球皮局部变硬，压痕差 0.01 mm。
- **鼠标手势路径**（`neck_main`，`raw/neck-o*-{wall,press}.txt`）：
  - `--force 5 --amps 40 --grab`（round/heart/treble/notes 四形状）：**整份输出逐字节相同**。
  - `--force 7.5 --amps 40 --grab --wall`（鼠标能造出的最强挤压）：颈根 λ round 5.78 → **5.81**、
    heart **5.86 → 5.81**（heart 那一行原来就越过了 λ_max，现在正好被夹到线上）；
    颈长 +16.4% → +17.1%、主腔压 4431 → 4448 Pa（+0.4%）。都是夹子第一次生效造成的微动。
- **`press_main --pressdrag 5` 逐形状**（`raw/pressdrag-per-shape.txt`，末帧）：

  | 形状 | 面积比 前/后 | 最大边λ 前/后 | 自交 前/后 |
  |---|---|---|---|
  | round | 1.000 / 1.000 | 5.98 / **5.81** | 0 / 0 |
  | heart | 0.998 / 0.998 | 5.76 / 5.76 | 0 / 0 |
  | bunny | 0.980 / **0.977** | 6.43 / **5.81** | 1 / 1 |
  | donut | 0.986 / 0.986 | 5.97 / 5.78 | 0 / 0 |
  | rabbit-cookie | 0.999 / 0.999 | 4.58 / 4.58 | 0 / 0 |
  | notes | 1.000 / 1.000 | 5.51 / 5.51 | 0 / 0 |
  | treble | 0.999 / 0.999 | 6.65 / **5.85** | 1 / 1 |

  面积比只有 bunny 动了 0.3%；自交与腔间自交一个不多一个不少。
- **退避行为**：主扫描退避关；产品默认（退避开）那一组没有重跑，**未做**。

## 8. 测试套件（干净快照＋只覆盖本轨文件）

`swift test --disable-sandbox --scratch-path … --jobs 3 --filter <套件>`，原始输出 `raw/suites.txt`、
`raw/suites-extra.txt`。

| 套件 | 执行数 | 失败 | 耗时 |
|---|---|---|---|
| `SurfaceForceTests` | 13 | 0 | 87.9 s |
| `ContactTests` | 4 | 0 | 0.4 s |
| `CollapseResistanceTests` | 4 | 0 | 70.6 s |
| `MembraneDegradationTests` | 1 | 0 | 179.4 s |
| `WorldTests`（`--filter WorldTests` 同时命中 `LegacyPhysicsWorldTests`） | 18 | 0 | 28.2 s |
| `LegacyPhysicsWorldTests`（上一行的 5 项子集） | 5 | 0 | 0.0 s |
| `GrabAnchorTests` | 3 | 0 | 58.3 s |
| `DragBrakeOrientationTests` | 2 | 0 | 0.1 s |
| `AssetRuntimeTests` | 2 | 0 | 187.8 s |
| `RetreatCoverageTests`（附带跑的） | 5 | 0 | 23.7 s |
| **`NeckRootStretchTests`（本轨新增）** | 1 | 0 | 25.0 s |
| **合计** | **53** | **0** | |

`CoveredScreenTests`（9 项、决策187 记录耗时 1203 s）**没有跑**。

上表跑完之后又改过两处**纯注释与缓存键**（文档注释挪位、颈根掩码的缓存键加上 `nozzle` 本身，
防止运行期换了气嘴描述之后掩码失效）。改完复核：`--fix off` 与 `--fix neck` 的 round/top 0.95 档读数逐位相同、
A 到 E md5 仍是 `bdcf5a12deee0385682f45ed7305dacd`、`NeckRootStretchTests` 加 `ContactTests` 加
`WorldTests`（含 Legacy）共 23 项 0 失败。

## 8.1 若要把参数搬进 `PhysicsSettings`（本轨不改那个文件，hunk 留给编排者）

```diff
--- a/Sources/BalloonCore/PhysicsSettings.swift
+++ b/Sources/BalloonCore/PhysicsSettings.swift
@@
+    /// 颈根／气嘴区的边在接触下是否硬夹到材料上限 λ_max（2026-09-17，修颈根喇叭口）。
+    /// 关掉即回到「只有 1.5×λ_max 兜底」的旧行为。
+    public var neckStretchClampEnabled = true
+    /// 颈根窗口：从气嘴区顶点沿环再往主体走几步（2 = 探针的「站 0 到 4」口径）。
+    public var neckStretchRing = 2
```

接线一行（`PhysicsWorld` 里 `opts` 组装处，或 `PhysicsWorld.init`）：
`SoftBalloon.neckStretchClamp = settings.neckStretchClampEnabled ? .neck : .off`、
`SoftBalloon.neckStretchRing = settings.neckStretchRing`。
现在这两个值是 `SoftBalloon` 上的 static，默认就是上面那两个值，**产品路径已经是开的**。

## 9. 没做完的、从哪接

1. **喇叭口的几何本身**。λ 不再越界，但颈根宽在深压档仍然 +370% 到 +660%。要动它得动
   「主腔被压掉的面积往哪去」这条更上游的事（腔面积零柔度、或者给颈根一条形状约束），
   已经超出「修颈根 λ」的范围。
2. **notes 撤走后 λ 停在 5.81**，判据要的是 4.5 以内。几何已经回来了（颈长 −2%、气嘴长 +7%），
   剩下的是「卸载后腔面积约束仍要求颈根超过 λ_max」。要查得先弄清它卸载态的腔形态为什么还要那么多周长。
3. **两行新出现的残留**（bunny/side/0.90、rabbit-cookie/pair/0.95），见 §4 末。
4. **`.global` 要不要做**：它在物理上更干净（试验 E 放空阶跃的 λ=34 瞬态直接消失），
   但要重标 A 到 E 基线并重跑 `compare_reference.py` 的容差（C 的最小面积比会跌到 0.9334，
   低于 Python 参考的 0.9425，属容差内还是要改判据，需要编排者定）。
5. **退避开着（产品默认）那一组**没有重跑；**门限扫描**（`--threshold`）没有重跑；
   **600 点/秒**那一组 A/B 没有重跑。
6. **可调参数没有进 `PhysicsSettings`**（文件不归本轨）。若要暴露，建议只暴露 `neckStretchRing`
   与开关；hunk 见回报。
