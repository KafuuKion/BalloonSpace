# 逐形状颈部与气嘴形态：工作记录与原始数据（2026-09-17／18）

对应队列第 1 项剩下的三条（逐形状颈宽颈长、round 放气态接近椭圆、四个形状的具体抱怨）。
给需求方的验收材料在 `data/assets/shape-review-2026-09-17/README.md`（含渲染图与备选方案）；
这一份是过程、原始输出与可复现命令。

基线：分支 `main`，HEAD `ba19a18`（工作树在开工时 `git status` 干净）。
构建一律 `--disable-sandbox --scratch-path .build-agent-s --jobs 3`。

## 0. 可复现命令

```bash
swift build -c release --disable-sandbox --scratch-path .build-agent-s --jobs 3
.build-agent-s/release/balloonc --all --overrides balloon-assets/overrides \
    --out <scratch>/out --preview <scratch>/preview --report <scratch>/report.md
# 渲染（离屏）：cwd 下的 Resources/meshes 就是被渲染的资产
<某个二进制>/BalloonSpace --render-preview <outdir>
# 参考对照 A 到 E
python3 scripts/dev/amalgamate.py -o <scratch>/amalgam.swift
swiftc -O <scratch>/amalgam.swift -o <scratch>/harness
<scratch>/harness A B C D E --time > <scratch>/run.json
python3 scripts/dev/compare_reference.py <scratch>/run.json -o <scratch>/p1.md
# 按压守门与关键形态偏离
python3 scripts/dev/amalgamate.py --harness scripts/dev/press_main.swift -o <scratch>/press.swift
swiftc -O <scratch>/press.swift -o <scratch>/press
<scratch>/press --quasi --grab 5
<scratch>/press --keyframes
```

## 1. 第一件事：先证明管线是确定性的

任何「逐字节相同／不同」的说法都建立在这上面。用 HEAD 的源码编出的 `balloonc`，配仓库里现有的覆盖
（当时 `balloon-assets/overrides/` 已经有 `donut.json`、`round.json`、`treble.json` 三个，**队列里写的「仍是空目录」
已经过时**），重跑七个形状：

```
SAME bunny / donut / heart / notes / rabbit-cookie / round / treble   （7/7 与 Resources/meshes 逐字节相同）
```

## 2. 量现状

`balloonc` 的报告里新增了「合成颈」一列（`Sources/balloonc/main.swift`），直接打印构造用的根宽／唇宽／长度，
不用再从网格反推。改前的真值：

| 形状 | 根宽 mm | 唇宽 mm | 颈长 mm | 主体宽×高 mm | 颈宽占主体宽 | 颈长占主体高 |
|---|---|---|---|---|---|---|
| round | 19.4 | 17.5 | 32.3 | 280.5×354.5 | 6.9% | 9.1% |
| heart | 21.3 | 19.2 | 35.5 | 349.9×280.3 | 6.1% | 12.7% |
| bunny | 21.5 | 19.3 | 17.9 | 269.8×384.8 | 8.0% | 4.7% |
| donut | 17.2 | 15.4 | 14.3 | 325.7×304.5 | 5.3% | 4.7% |
| treble | 19.2 | 17.3 | 32.0 | 336.4×392.3 | 5.7% | 8.2% |
| notes | 18.6 | 16.8 | 15.5 | 366.1×291.4 | 5.1% | 5.3% |
| rabbit-cookie | 10.1 | 9.1 | 21.4 | 418.3×322.5 | 2.4% | 6.6% |

「主体宽×高」去掉了整条颈：判据是**从气嘴角点沿外环走，到颈轴的垂距超过角点自身 1.5 倍处即肩**。
（第一版判据用的是「相对上一个顶点跳增 1.35 倍」，在粗颈上不成立，见第 4 节那个 bug。）

气嘴区（六个顶点）口径与改后对照见 `raw/m-before.md`、`raw/m-after.md`。

**两个口径必须分清**，否则数字对不上：
- **构造口径**：`NozzleSynthesis` 按 `NeckSpec` 造出来的颈，唇宽恒等于根宽 × 0.9。
- **气嘴区口径**：重采样之后 `Partitioner` 取的六个顶点 `[n-3…2]`，唇的两个点落在末端横边的**中段**而不是角上，
  所以量出来的「唇宽」比构造值窄，且各形状不一样（改前 41% 到 64%）。需求方看到的是后者。

## 3. 参考区间与一条算术冲突（本轮最重要的发现）

编排给的工程口径是颈宽 15% 到 22%、颈长 8% 到 14%。**颈长照做了，颈宽做不到**，理由是算术的：

颈在放气态几乎不收缩（`Partitioner.Options.nozzleLambdaStd` = 1.15），主体收缩 λ_std = 4.354 倍，于是
`颈宽/放气态主体宽 = (颈宽/标准态主体宽) × 3.79`。真实 12 英寸气球平铺后主体约 7 cm 宽、颈约 2 cm 宽 = 29%，
而改前 round 的 6.9% 正好推出 28%——**放气态是准的**。把标准态提到 15% 会让放气态变成 57%。

实测三档（渲染图都在 `data/assets/shape-review-2026-09-17/`）：

| round 颈根宽 | 标准态占比 | 推出的放气态占比 | 观感（读图，属推测） |
|---|---|---|---|
| 19.4 mm | 6.9% | 28% | 颈像一颗小钉子 |
| **28.0（采用）** | **10.0%** | **40%** | 标准态是一段能看出是颈的短管；放气态颈偏粗但还能看 |
| 34.0 mm | 12.1% | 47% | 标准态更饱满；放气态开始像喇叭 |
| 42.0 mm | 15.0% | 57% | **标准态其实最好看**；放气态是一只大喇叭 |

结论写进了给需求方的 README 第 4 节，一行覆盖即可切换。**这条冲突只能靠动 `nozzleLambdaStd` 根治**，
那是物理参数（决策154、163 都围着它调），不在本轮范围。

## 4. round 放气态椭圆化

### 4.1 成因与做法

`KeyframeGenerator.generateDeflated` 把团块腔按 1/λ_std **等比**缩小，水滴缩小之后还是水滴。
新增 `Options.deflatedEllipseAxisRatio`（默认 nil）与 `ellipsedStandard(plan:ratio:rampRatio:)`：
把标准形态的团块腔在颈坐标系里沿质心极径映到**等面积**椭圆（长轴沿颈轴），颈本身与颈根带权重为 0、
再走 `rampRatio`（默认 2）倍颈根宽平滑升到 1。

**关键设计点：动的是「标准形态」而不是直接改放气帧。** 放气帧是准静态松弛出来的，松弛里开着形状匹配
（`projectShapeMatching` 的目标 = `restPositions` 按面积比缩放后的刚体拟合）。只改起始位置，形状匹配每子步
都会把它拽回水滴形。所以 `generateDeflated` 里引入一个 `ref`，它同时是**起点的来源**和
**`makeBalloon(positions:)` 的参考几何**。`deflatedEllipseAxisRatio == nil` 时 `ref` 就是 `plan.positions`
本身，每一处算术逐位不变（这一点用「新代码 + 旧覆盖 = 仓库原资产逐字节相同」实测过）。

面积守恒靠对椭圆半轴做一次二分：让椭圆化之后腔多边形的面积精确回到原值（实测差 0.05%）。
`A_defl = A_std/λ_std²` 是运行期的账本基准，不能因为换形状而漂移。

### 4.2 一个**静默失效**的 bug（值得留档）

第一版的肩判据是「垂距相对上一个顶点跳增超过 1.35 倍」。它在细颈上成立（改前 round 实测最大跳增 1.41 倍），
但**颈越粗、肩越平缓**：28 mm 颈上实测最大跳增只有 1.32 倍，判据永不触发，`ellipsedStandard` 返回 nil，
整条特性静默退化成「不椭圆化」，而且外表看不出来——因为颈加粗本身就把放气态改圆了一些。

**是被 A/B 抓到的**：同一份覆盖去掉 `deflatedEllipseAxisRatio` 重跑，放气帧逐顶点位移 **max 0.00 mm**。
判据改成「超过角点自身垂距的 1.5 倍」之后，位移变成 max 3.04 mm、mean 1.62 mm，标准帧与极限帧仍然 0.00。

**教训**：加了开关的特性，必须用「开／关两份产物逐位对照」证明它真的做了事，不能只看最终渲染。

### 4.3 效果

| 口径 | 改前 | 只改颈、不椭圆化 | 颈 + 椭圆 |
|---|---|---|---|
| 放气态主体宽×长 mm | 64.4×81.6 | 64.4×81.0 | 59.9×83.4 |
| 长短轴比 | 1.267 | 1.258 | **1.392** |
| 最佳拟合等面积椭圆比 | 1.25 | 1.25 | **1.38** |
| 与该椭圆 RMS mm | 2.19 | 2.38 | **1.58** |
| 与该椭圆最大偏离 mm | 7.12 | 7.61 | **5.27** |
| 腔放气面积 mm² | 3846.7 | 3862.5 | 3860.4 |

目标比取 1.35：真实 12 英寸气球平铺后约 7 cm × 9.5 cm = 1.36，且本工程的 `LatexLaw.flatBodyWidth` 就是 7 cm。
**改前的长短轴比 1.267 本来就在要求的 1.25 到 1.4 里**——这一条改的是轮廓形状，不是长宽比。

### 4.4 只对 round 生效的证明

- 数据侧：只有 `round.json` 写了这个字段。
- 代码侧：另有结构判据「单环、单团块腔、除气嘴外无喉道」。
- **实测**：HEAD 的 `balloonc` 二进制（不认识这个字段）配新覆盖，与新二进制配同一份覆盖，
  七个里**六个逐字节相同，只有 round 不同**。

## 5. 逐形状取值与依据

见各 `balloon-assets/overrides/<shape>.json` 的 `note` 字段（每个数字都写了为什么）。摘要：

| 形状 | 覆盖 | 一句话 |
|---|---|---|
| round | `neckWidth 0.028`、`neckLength 0.042`、`deflatedEllipseAxisRatio 1.35` | 「过窄」；宽度取到 10.0%（未到 15%，见第 3 节） |
| bunny | `neckLength 0.043` | 「太短」，4.7% → 11.1%；宽度已是七个里最粗，不动 |
| donut | `neckWidth 0.021`、`neckLength 0.034` | 「太短」，4.7% → 11.2%；宽度从七个里第二细提到与 heart／bunny 同档 |
| rabbit-cookie | `neckWidth 0.020`、`neckLength 0.016` | 「太细太尖」，10.1 mm 是唯一掉出 17 到 21.5 档的。颈**缩短**是被分区门槛逼的（第 6 节）；唇/根 44% → 54%（未达 60%），但气嘴根宽 11.1 → 17.7、唇宽 4.9 → 9.5 mm |
| notes | `neckLength 0.026` | 需求方没点名，但气嘴轴向跨度是 **0.0 mm**（六顶点共线，决策154 记的位形）、唇/根 41%，两项最差；只加长到刚进区间下沿 |
| heart／treble | 不动 | 需求方认可／决策177 |

新增的覆盖字段（`Sources/balloonc/main.swift` 的 `OverridesFile`）：
`nozzleLipWidthRatio`、`nozzleKnotWidthRatio`（颈的锥度，本轮**没有动**，留给需求方试）、
`deflatedEllipseAxisRatio`。

## 6. rabbit-cookie：颈只能加粗、不能加长（第一版踩了分区门槛，已撤回）

第一版取 20.0 × 30.0 mm，`Partitioner` 把**左耳也配成了喉道**：1 腔 1 喉道 → 1 腔 **2** 喉道，
腔顶点 69 → 56。方向上更正确（形状本来就有两只对称耳朵；决策155 里「rabbit-cookie 的 t0」只提到一个，
说明左耳一直被算在主腔里、过充时长不大），**但它改掉了需求方已验收的形态与耳朵动力学
（决策114、121、123），1.0.0 之前不能带这种未验证的分区变化**，所以撤回。

**逐档扫描的门槛（看 `balloonc rabbit-cookie --report` 的喉道数）**：

| 扫描 | 1 腔 1 喉道 | 翻成 2 喉道 |
|---|---|---|
| 只动颈长（宽留默认 10.1） | ≤ 22.0 mm | ≥ 23.0 mm |
| 只动颈宽（长留默认 21.4） | ≤ 11.5 mm | ≥ 12.0 mm |
| **颈宽固定 20.0，扫颈长** | **≤ 16.5 mm** | ≥ 17.0 mm |

**两个旋钮是耦合的**，最初以为只有长度是触发源（按「往回调 neckLength」试到 21.4 仍是 2 喉道才发现）。
真正决定翻转的是**颈占掉多少弧长**：96 个重采样顶点是定额，颈吃得多，左耳那段窄腰就凑不齐
「每侧 ≥3 条膜边」的门槛。

**采用 20.0 × 16.0 mm**：留 4.7% 余量，腔顶点回到 **69**、喉道 **1**，与改前一致。
代价是颈长占主体高 6.6% → 5.0%（更低于参考区间下沿），唇/颈根宽只到 54%。
在安全区内扫过 14.0／15.0／16.0／16.5 mm，唇/根都只有 53% 到 55%；
再把 `nozzleLipWidthRatio` 由 0.9 提到 1.0 也只到 56%，而那会把颈改成严格平行、
动到需求方2026-09-15 定的形状，**没做**。

| rabbit-cookie `press --keyframes` | 改前 | 2 喉道版（撤回） | **采用版** |
|---|---|---|---|
| 标准 RMS／最大 mm | 0.56／1.41 | 5.30／24.65 | **1.17／7.03** |
| 极限 RMS／最大 mm | 0.16／0.57 | 0.22／1.02 | 0.34／2.25 |
| 未充气 RMS／最大 mm | 1.29／4.48 | 0.52／2.51 | 1.48／5.47 |

残下的 1.17 mm 与分区无关，是颈几何本身变了（96 个顶点沿轮廓的落点整体挪了一格）。

其余形状的分区结构不变（bunny 仍 1 腔 2 喉道、donut 仍 6 个环形扇区、notes 与 round 仍单腔），
只有边界顶点编号小幅移动。`balloonc` 的警告列改前改后逐条相同。

## 7. 回归

| 项目 | 结果 |
|---|---|
| `Tests/BalloonMeshKitTests` 全套 | **12 项 0 失败**（381 s，含 AssetRuntimeTests 的七形状连续性打印）；rabbit-cookie 改成 20.0×16.0 之后**重跑一次，仍 12 项 0 失败** |
| 参考对照 A 到 E | **68 项 0 失败**，md5 `5f3d81379cfd2a76207b7d702f27de96`，与 `data/tests/swift-reference-run-2026-09-17.json` 在同一套规范化下**逐位相同**（`raw/p1-ref-agent.md`、`raw/swift-reference-run-agent.json`） |
| `press --quasi --grab 5` 守门 | **20.10 mm、`max_lambda` 5.957**，与决策191 记录的一位不差 |
| 决策155／156 逐形状极限/标准线性比 | **七个全部不变**（round 1.3267、其余 1.3133；`maxLambdaFraction` 一个没动） |
| 核心与应用层七个套件一并跑 | **52 项 0 失败**（220 s）：SurfaceForceTests **13**、GrabAnchorTests **3**、DragBrakeOrientationTests **2**、ContactTests **4**、NeckRootStretchTests **1**、MaterialTests **19**、OverlayPlacementTests **10** |

合计 **64 项 0 失败**。

### 7.1 充放气循环的改前／改后 A/B（`press --cycle`，release 档，单帧位移上限 60 mm）

不动仓库里的 `Resources/meshes`：把改前的资产放进另一个工作目录，`press` 读的是 cwd 下的 `Resources/meshes`，
于是两边可以同一个二进制跑（原始输出 `raw/cycle-before.txt`、`raw/cycle-after.txt`）。

| 形状 | 充到极限 | 充到标准 | 放空 | 重新打结后充到标准 |
|---|---|---|---|---|
| round | 13.6 → 17.8 | 7.9 → 8.1 | 21.7 → 21.5 | 31.0 → 29.5 |
| **heart** | 15.1 → 15.1 | 4.3 → 4.3 | 19.6 → 19.6 | 32.3 → 32.3（**整份输出逐字符相同**） |
| bunny | 8.7 → 11.7 | 6.0 → 10.0 | 23.2 → 25.1 | 28.8 → 30.0 |
| donut | 6.3 → 10.1 | 4.0 → 4.1 | **27.1 → 22.5** | 34.2 → 38.3 |
| **treble** | 16.8 → 16.8 | 7.3 → 7.3 | 25.8 → 25.8 | 33.0 → 33.0（**逐字符相同**） |
| notes | **10.4 → 8.0** | 7.6 → 9.6 | 24.4 → 23.4 | 28.1 → 30.8 |
| rabbit-cookie | 6.4 → 9.0 | 5.7 → 5.2 | **24.5 → 18.8** | 30.7 → 30.8 |

（单位 mm/帧。）全部远低于 60 mm 的闸门，最大值仍是 donut 的 38.3。
副产品：donut 放空后的腔面积比由 0.065 收到 **0.058**（理想值 1/λ_std² = 0.053），
rabbit-cookie 放空的单帧位移降了 14%。

AssetRuntimeTests 的七形状连续性（改后，debug 档，单帧形变位移上限 60 mm）：

```
round 17.8 / 8.1 / 21.5 / 29.5      heart 15.1 / 4.3 / 19.6 / 32.3
bunny 11.7 / 10.0 / 25.1 / 30.1     donut 10.1 / 4.1 / 22.5 / 37.9
treble 16.8 / 7.3 / 25.8 / 48.3     notes  8.0 / 9.6 / 23.4 / 30.1
rabbit-cookie 9.0 / 5.2 / 18.1 / 30.9
（顺序：充到极限／充到标准／放空／重新打结后充到标准，mm/帧）
```

**注意 treble 与 heart 的资产逐字节没变**，它们的读数与决策177 记的（treble 17.4/7.3/25.8/38.2）
仍有出入，那是决策181、186、191、192 之后内核本身的变化，不是本轮引入的。

`raw/` 下的原始输出：`m-before.md`／`m-after.md`（量化表）、`keyframes-before.txt`／`keyframes-after.txt`
（`press --keyframes` 两份）、`p1-ref-agent.md` 与 `swift-reference-run-agent.json`（A 到 E）、
`tests-*.txt`（测试输出）。

## 8. 没做完的，以及从哪接

1. **颈宽到不到参考区间的 15%，需求方拍板**（第 3 节）。改一行 `round.json` 的 `neckWidth` 即可；
   四档的渲染都在 `data/assets/shape-review-2026-09-17/`。真要两头都满足，得动 `nozzleLambdaStd`
   让颈在放气态也收缩，那是另一件事。
2. **notes 的唇/颈根只到 52%，没到 60%**。继续加长会更好，但决策154／163 的 notes 拖拽实测没法复跑
   （工装 `--notes` 已不在 `AppDelegate.diagnosticArguments` 里）。要么先把那套工装恢复，要么等需求方在实机看。
3. **「颈部纵向伸长」**（气嘴区覆盖整条颈）按决策186 不做，后果是 round 的气嘴轴向跨度 6.3 → 5.2 mm。
   若哪天要做，入口是 `Partitioner` 的 `nozzleIDs = [n-3…2]` 与 `detectThroats` 的气嘴邻域排除半径。
4. **颈的锥度**没动（唇宽 = 根宽 × 0.9 是需求方2026-09-15 定的）。覆盖字段已经补上，
   想试 `nozzleLipWidthRatio: 0.6` 这种锥形只要写一行。
5. **rabbit-cookie 的唇/颈根只到 54%、颈长 5.0%**，两项都没达标，被「保住已验收的分区」这条硬约束卡着（第 6 节）。
   两条出路：(甲) 提高该形状的 `vertexCount`（`OverridesFile` 已有这个字段），让 96 个顶点的定额不再吃紧，
   左耳的窄腰就不会因为颈占了弧长而凑不齐膜边——但这会改掉所有区域的顶点数，要重新验一遍；
   (乙) 验证左耳变附肢之后的耳朵动力学（决策114、121、123），通过了就可以用 20.0×30.0 那一版。
6. **本轮的观感判断全部是代理读渲染图得出的，属推测**；量化数字、逐字节对照、测试执行数是实测。
