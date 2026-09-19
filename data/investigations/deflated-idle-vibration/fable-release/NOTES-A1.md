# C2放气态静置颤动：发布修复（a1实施记录）

分支`claude/c2-release-fix`，起点main`90fa600`，worktree`~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix`。
机器MacBook Air、Apple M5、10核、16GB，macOS 26.5.1（25F80），Apple Swift 6.3.3；测量期间本机还有别的agent在跑，耗时的p99因此带噪声，中位数才是可比的量。
原始输出全部在`data/investigations/deflated-idle-vibration/fable-release/raw/`（本文件里每个数字都注明来源文件）。本目录下`a3-`开头的文件是另一位agent的，不是本轨产物。

## 1. 真因（实测）

真因是**目标冲突**，不是某个阶段注入能量：自碰撞屏障要求同一只球的两段膜之间至少留`r`，而放气态的形状目标（关键形态插值加零柔度腔面积约束）在同一处要求的间距远小于`r`。每个子步接触把顶点推开、面积与逐边与形状匹配再把它压回，下一子步重来，形成不衰减的极限环。

证据（treble，seed7，零重力，标准240帧加toEmpty480帧加静置600帧，`raw/treble-before.raw.txt`与`raw/treble-before.barrier.csv`）：

- 改前hold段去刚体形变速度RMS峰值`0.101622m/s`、形变位移二阶差RMS峰值`0.00201392m`、λmax`15.59`、自交边对峰`21`、最大顶点速度`1.08654m/s`、全谱主峰`0.1Hz`。这份逐帧CSV与归档的`corrected/treble-baseline.csv`**1320行零处差异**，所以本轨的量具与归档基线同源。
- hold段2400个子步里，自碰撞屏障真正出力（`pen<0`）的候选共`121892`个，其中`r > g`（接触间距目标大过目标形状在该处的间距）`82880`个，占个数`68.0%`；按穿透量`r - dist`合计算，`r > g`那一类`136.84m`、其余`27.11m`，占`83.5%`。没有关键形态可比的候选`0`个。
- **被推的顶点就是位移最大的那一族**：每个子步「2接触后」相对子步起点累计位移最大的那个顶点，`2400/2400`个子步都落在屏障出力的顶点集合里（候选顶点，或被它顶回去的那条边的两个端点，修正是三点质量加权的）；只看位移超过9mm的`605`个子步，同样是`605/605`。
- **推的量就是限幅值**：同一子步（frame 929、substep 836）「1预测+膜」的单顶点峰值`3.978mm`，「2接触后」`10.060mm`，接触这一步把单个顶点推到约`10mm`，正是`ContactSolver.maxCorrection`。
- 振幅随`r`单调（归档逐旗子数据）：16mm壳`0.10162`、一律3mm`0.03345`、一律0.5mm`0.000098707m/s`。

**出力候选的分布纠正了一条先验判断**：把振动全归给16mm厚壳是不准的。出力候选里环距大于等于26（壳吃满16mm）的只有`6353`个、占`5.2%`（其中跨环候选`6109`个，`ringDistance`返回`Int.max`，环距过渡直接吃满）；`r > g`那一类的环距均值中位数是`4.76`，也就是说**绝大多数冲突发生在近端，那里`r`恒等于球间口径3mm**。这一点决定了修法必须同时处理近端取值，见第2节。

## 2. 16mm壳过去保护了什么，以及三件事的分工

决策122立这层厚壳时，自碰撞屏障只在子步末采样一次、没有内外判定，厚壳是**用空间余量补时间分辨率的不足**（notes贴墙掰折实测一个子步两瓣间距从14.3mm合到0）。决策204之后，「防新跨越」由连续碰撞检测承担（`sweptSelfContact`、`freshCrossTarget`、`SoftBalloon.clampFreshSelfCrossings`），那是时间维判据，与壳厚无关。要分清的三件事：

1. **防新跨越**：CCD，时间维，本次一行未动。
2. **接触间距**：屏障的平衡间距`pen = dist - r`，就是与放气几何冲突的那一项，本次改的是它。
3. **旧交叉恢复**：解缠`(depth + r) × untangleRelaxation`，判据未动，只是推量里的`r`跟着接触间距走。

## 3. 改了什么

一条几何定义：**自碰撞的接触间距由目标形状与乳胶厚度决定，不由球间接触的标定值决定。**

对每个自碰撞候选（顶点v对同球边e0e1）：

- `g` = 目标形状里`goal[v]`到线段`goal[e0]goal[e1]`的距离。`goal`取`SoftBalloon.keyframeGoalPositions()`，按`deformationGoalWidth`同一个面积对齐系数`sqrt(aGoal/aShape)`缩放（距离对平移旋转不变，对缩放不变，所以只缩放、不对齐）。
- `r_eff = min(r_环距, max(g/2, r_floor))`，其中`r_环距`的**近端由`r_floor`起步**（不再是球间胶囊半径3mm），远端仍按决策122线性过渡到`selfCapsuleRadius`16mm，过渡区间`[12, 26]`原样不动。
- `r_floor = 2 × BalloonCalibration.unstretchedThickness = 0.541177mm`（两层未拉伸乳胶的厚度）。实算比`ContactSolver.selfCCDMinSkin`的0.5mm略大，所以CCD里`back = min(max(|sStart|, selfCCDMinSkin), skin)`在`skin = r_eff`时不会倒挂。取乳胶厚度而不是直接复用`selfCCDMinSkin`：后者是「夹回去别从零开始判」的数值余量，与「两层膜能贴多近」不是同一个量，只是碰巧同量级。
- `g/2`是两层各占一半间隙的对称分割：另一层的顶点在它自己的候选里同样只要`g/2`，两边加起来正好是目标间距`g`。
- `r_eff`用在该候选**全部**用到`r`的地方：屏障`pen = dist - r`、解缠`(depth + r)`、CCD的`skin`、候选乙的`gap`。
- 没有关键形态集（程序化几何、参考试验A到E）时`g`不存在，`r`连同近端取值全部原样不动；球间接触（`isSelf == false`）完全不参与。

**为什么近端也要改**：先只做封顶、近端保持3mm的那一版实测过，treble从`0.101622`降到`0.000873m/s`（过门禁），但notes只从`0.045681`降到`0.00343606m/s`，仍在`0.002m/s`门禁之上。查下去是因为：notes改后仍在出力的候选**全部落在环距4到5**，`r`恒为3mm，而那里的`g`是`9.699mm`。环上只差4到5步的两段不是「两层膜」，是**一个弯**，`g`量到的是沿轮廓的弧长，所以`g/2 = 4.85mm`封不住3mm这个近端值。3mm是`capsuleRadius`，按**两只球**的接触标定的，对同一只球的两段膜没有物理含义；两层乳胶之间的最小间距就是两层的厚度。近端改用`r_floor`之后notes降到`6.124e-06`。两版的逐项数据都在下面第5节。

A/B开关一个：`ContactSolver.selfGoalGapBound`（默认开）。关掉即回到改前行为，逐位相同（`raw/treble-before.raw.txt`与归档`corrected/treble-baseline.csv`零差异即此证据）。

### 逐处改动

| 文件 | 改动 | 理由 |
|---|---|---|
| `Sources/BalloonCore/SoftBalloon.swift` | 新增`selfContactGoal`存储与`refreshSelfContactGoal()` | 目标形状每帧算一次给求解读。`keyframeGoalPositions()`要遍历全部区域并逐顶点插值，一帧里每只球有成百上千个自碰撞候选，逐候选现算等于把这份O(顶点数)乘上候选数 |
| `Sources/BalloonCore/PhysicsWorld.swift` | `buildCandidates`之前刷新一次`selfContactGoal` | 候选在每帧`buildCandidates`时建，目标形状必须在那之前就位；开关关掉且没挂诊断口时连这一次都不做，参照留空 |
| `Sources/BalloonCore/ContactSolver.swift` | 新增`selfGoalGapBound`、`selfContactGapFloor`、`diagnosticSelfBarrierHook`；`project()`里算`g`并定`r_eff` | 上面那条定义的落点。每个候选只多一次点到线段距离（`PolygonMath.closestPoint`已有） |
| `scripts/dev/deflated_idle_main.swift` | 加`--timing-out`、`--barrier-out`与A/B用例`selfGoalGapBoundOff`、诊断用例`gapFloorZero` | 先量再改所需的输出口 |
| `Tests/BalloonCoreTests/DeflatedIdleStabilityTests.swift` | 由`pending-tests/`用`mv`移入，加`BALLOON_C2_DISABLE_FIX=1`的红绿入口 | 门禁落地 |

没有改：`diagnosticsCapsuleRadius`与`selfCapsuleRadius`的默认值、环距过渡区间、子步顺序、球间接触、气液网络、Region体积模型、资产。没有给treble或notes加任何形状特判、帽或旗子，没有关接触、没有锁速度、没有加阻尼。

## 4. 关键行为前后表

seed7、零重力、关球皮和气嘴漏气、单球；标准240帧，`toEmpty`480帧，无输入静置600帧；下表全部取hold段（`raw/seven-before.raw.txt`与`raw/seven-after.raw.txt`）。

| 形状 | 形变速度RMS峰m/s改前→改后 | 二阶差RMS峰m | λmax | 自交峰 | 主频Hz | 最大顶点速度m/s |
|---|---|---|---|---|---|---|
| round | 7.898e-06 → 8.316e-06 | 0 → 0 | 1.222 → 1.222 | 0 → 0 | 0.1 → 0.1 | 1.988e-04 → 2.094e-04 |
| heart | 1.8153e-05 → 1.6109e-05 | 0 → 0 | 1.020 → 1.020 | 0 → 0 | 0.1 → 0.1 | 4.289e-04 → 4.184e-04 |
| treble | **0.101622 → 2.9761e-05** | **0.00201392 → 0** | 15.59 → 1.012 | 21 → 0 | 0.1 → 1.1 | **1.08654 → 7.002e-04** |
| notes | **0.0456809 → 6.124e-06** | **0.00142993 → 0** | 1.418 → 1.003 | 0 → 0 | 28.2 → 0.1 | **0.24124 → 3.389e-04** |
| donut | 4.55467e-04 → 4.55467e-04 | 0 → 0 | 1.554 → 1.554 | 0 → 0 | 0.1 → 0.1 | 0.0101295 → 0.0101295 |
| bunny | 0.00126136 → 0.00126292 | 0 → 0 | 2.122 → 2.122 | 0 → 0 | 0.1 → 0.1 | 0.0278012 → 0.0278775 |
| rabbit-cookie | 1.8836e-05 → 1.8836e-05 | 0 → 0 | 1.293 → 1.293 | 0 → 0 | 0.1 → 0.1 | 0.00102821 → 0.00102821 |

「二阶差0」是探针按`%.9f`打印的0，不是恰好为零；改前那两个非零值是真的。
改前七个数与归档README的七形状基线逐位相同（round 7.898e-6、heart 1.8153e-5、treble 0.10162、notes 0.04568、donut 0.000455、bunny 0.00126、rabbit-cookie 1.8836e-5），donut与rabbit-cookie改前改后逐位相同（修法在它们身上从不生效）。

**长期CPU负担的入口**：`PowerGovernor.QuietMotionDetector`要求最大顶点速度低于`0.005m/s`才进节能档。改前treble`1.08654`、notes`0.24124`、bunny`0.0278`、donut`0.0101`，四个形状都进不去；改后treble`7.0e-04`、notes`3.4e-04`都远低于门槛，可以进节能档。**bunny`0.0279`与donut`0.0101`仍在门槛之上，本次没有改善它们**（修法在这两个形状上几乎不生效），它们不在C2的报告范围内，但会同样挡住节能档，建议单列。

### 屏障出力（hold段2400子步，`raw/*.barrier.csv`）

| | treble改前 | treble改后 | notes改前 | notes改后 |
|---|---|---|---|---|
| 屏障出力候选数 | 121892 | **0** | 14197 | **0** |
| 其中`r > g` | 82880 | 0 | 6102 | 0 |
| 「2接触后」单顶点位移中位数 | 7.967mm | 无（不出力） | 0.812mm | 无 |
| 「2接触后」单顶点位移峰值 | 11.173mm | 无 | 9.483mm | 无 |

改后hold段自碰撞屏障**一次都没有出力**，`--barrier-out`的CSV只剩表头；同一条运行里各阶段相对子步起点的累计位移按`%.9f`打印全是0。也就是说不是「推得小了」，而是接触与形状两个目标在放气态不再互相矛盾。

### 每帧`world.step`墙钟耗时（µs，中位数/p99）

| 形状 | standard改前→改后 | empty | hold |
|---|---|---|---|
| round | 410/443 → 417/456 | 522/976 → 527/1052 | 538/571 → 552/621 |
| heart | 409/449 → 415/448 | 538/1165 → 506/2499 | 545/617 → 517/1678 |
| treble | 635/679 → 637/813 | 1733/6066 → 1084/5893 | **1778/2920 → 1061/3588** |
| notes | 436/527 → 428/467 | 678/1090 → 583/1093 | **698/948 → 600/1261** |
| donut | 692/907 → 691/1539 | 994/2697 → 922/3082 | 944/1154 → 1009/1509 |
| bunny | 334/437 → 368/484 | 472/1055 → 529/1590 | 482/598 → 514/661 |
| rabbit-cookie | 427/773 → 382/455 | 567/1180 → 492/1447 | 588/801 → 502/547 |

单形状单独跑的一组（`raw/treble-*.timing.csv`、`raw/notes-*.timing.csv`）：treble hold`1808/2882 → 1122/1658`、notes hold`661/740 → 583/640`。
**能说的**：treble的hold段中位数降了约40%、notes约12%到14%，来源是屏障不再出力、解缠与夹持也随之闲下来。其余五个形状的中位数变化在±7%以内，与本机噪声同量级（同一配置两次跑之间就有这个量级的差）。**不能说的**：p99这一列本次全部不可比，测量期间本机有别的agent在跑；empty段的p99本来就被放气过渡那几帧支配。这些都是单球场景的每帧耗时，不能和任何「CPU百分比」或多球场景直接比。

### 按压标定（`press_main --quasi --grab 5`，临时副本加开关，副本在`/private/tmp`不入库）

| 配置 | 内陷mm | 质心漂移mm | 面积/标准 | 角速度rad每s | max_lambda |
|---|---|---|---|---|---|
| 关掉修法 | 20.09 | 27.78 | 0.9962 | 0.01 | 5.957 |
| 只封顶（近端仍3mm） | 20.09 | 27.78 | 0.9962 | 0.01 | 5.957 |
| 采用版（封顶加近端） | 20.09 | 27.78 | 0.9962 | 0.01 | 5.957 |

三档**逐字段相同**，按压回弹与柔软程度不受影响。附带一条记录核对：决策191与214记的守门值是`20.10mm`，本机在**关掉修法**的那一档也读到`20.09`，所以这0.01mm的差不是本次改动造成的，是归档值与当前main之间既有的差（未追查）。

## 5. 只封顶与封顶加近端的对照（为什么采用后者）

| 配置 | treble形变速度RMS峰m/s | notes | 是否过0.002门禁 |
|---|---|---|---|
| 关掉修法 | 0.101622 | 0.0456809 | 否 |
| 只封顶（`r_近端 = 3mm`） | 0.000873046 | 0.00343606 | treble过，**notes不过** |
| 只封顶且`r_floor = 0` | 5.5136e-05 | 0.00343606 | treble过，notes不过 |
| 封顶加一律0.5mm半径（`selfSkinHalfMillimeter`，诊断参照，非候选） | 8.9783e-05 | 4.072e-06 | 过 |
| **采用：封顶加近端用`2t0`** | **2.9761e-05** | **6.124e-06** | **过** |

「只封顶且`r_floor = 0`」那一行说明treble的残余来自`r_floor`与放气目标的残余冲突（它的目标形状在薄部两层间距小于`2 × 0.541mm`），notes的残余与`r_floor`无关、完全来自近端3mm。两条残余的机理不同，所以判断不是「再调一次参数」，而是近端取值本身用错了量。

## 6. 测试

| 项 | 命令 | 结果 |
|---|---|---|
| 红 | `BALLOON_C2_DISABLE_FIX=1 swift test --disable-sandbox --scratch-path .build-agent-c2-a1 --jobs 4 --filter DeflatedIdleStabilityTests` | 执行1个用例、**4处断言失败**，109.1秒。treble`0.1128030648831409m/s`与`0.0024043353002538496m`，notes`0.045680904626794264m/s`与`0.001429925823132377m`，与归档`old-core-deflated-idle-xctest-red.log`的四个数逐位相同。日志`raw/xctest-red.log` |
| 绿 | 同上去掉环境变量 | 执行1个用例、**0失败**，105.5秒。日志`raw/xctest-green.log` |
| 烟测 | `swift test ... --filter "FoldThroughTests\|DeflatedGrabTests\|EarCaptureTests\|ReferenceExperimentTests\|ContactTests"` | **执行20个用例、0失败**，263.1秒：ContactTests 4、DeflatedGrabTests 4、EarCaptureTests 3、FoldThroughTests 2、ReferenceExperimentTests 7。日志`raw/xctest-smoke.log` |

**门禁余量**：门禁是`0.002m/s`与`0.0001m`。XCTest通过时不打印数值，同一场景探针量到的等价指标是treble`2.9761e-05`、notes`6.124e-06m/s`（余量67倍与327倍）与二阶差按`%.9f`打印的0。探针与测试的去刚体口径略有差别（探针用`rigidVelocity()`的刚体中心，测试用`centroid`），所以两者的绝对值不完全相等：改前同一条轨迹探针读`0.101622`、测试读`0.112803`。两种口径都远离门禁，余量不存在不足2倍的项。

烟测覆盖的正是本轨必须保住的行为：`FoldThroughTests`（notes贴墙掰折不交错，决策204的门）、`EarCaptureTests`（细部相互接触可分离，含放气球撞兔耳）、`DeflatedGrabTests`（放气态拖得动、被拖处不抽动、两只放气球不被判成缠绕，决策214的门）、`ContactTests`（含自碰撞排除邻边）、`ReferenceExperimentTests`（A到E）。

## 7. 参考试验A到E

`raw/reference-after.json`（改后）、`raw/reference-fix-disabled.json`（同一个二进制关掉修法）、`raw/reference-after-rerun.json`（改后再跑一次）。

**任务给的md5口径不可复现，这是一条记录更正**：`harness A B C D E`输出的JSON顶层带`elapsedSeconds`（墙钟秒数），所以整份JSON直接md5每次都不同。同一个二进制连跑两次实测`45a8ee22e41821a5910a3a84da030b8d`与`fff08e2a18366e105e72d8c97242015f`，任务里写的期望值`5f3d81379cfd2a76207b7d702f27de96`不可能在这个口径下复现。

去掉`elapsedSeconds`之后：

```
python3 -c "import json,hashlib,sys;d=json.load(open(sys.argv[1]));d.pop('elapsedSeconds',None);print(hashlib.md5(json.dumps(d,sort_keys=True).encode()).hexdigest())" <json>
```

改后、改后再跑、关掉修法三份全是`bdcf5a12deee0385682f45ed7305dacd`，正是决策187、190、191、194、214一直在用的那个值。逐键比对改后与关掉修法两份JSON，**除`elapsedSeconds`外零处差异**，A到E逐位不变。

结构上为什么不可能变，也和实测对上：`ReferenceExperiments`用程序化几何、没有`keyframeSet`，`keyframeGoalPositions()`返回nil，`selfContactGoal`为nil，`goalGap < 0`，`r`连同近端取值全部走改前那条路径；决策190还实测过A到E不进解缠分支。

## 8. 命令

```bash
cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix
swift build --disable-sandbox --scratch-path .build-agent-c2-a1 --jobs 4
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o /private/tmp/balloon-c2-fable/a1/idle.swift
swiftc -O /private/tmp/balloon-c2-fable/a1/idle.swift -o /private/tmp/balloon-c2-fable/a1/idle
R=data/investigations/deflated-idle-vibration/fable-release/raw
B=/private/tmp/balloon-c2-fable/a1/idle
SEVEN=round,heart,treble,notes,donut,bunny,rabbit-cookie
$B --shape treble --case selfGoalGapBoundOff --timing-out $R/treble-before.timing.csv > $R/treble-before.raw.txt
$B --shape treble --case baseline            --timing-out $R/treble-after.timing.csv  > $R/treble-after.raw.txt
$B --shape notes  --case selfGoalGapBoundOff --timing-out $R/notes-before.timing.csv  > $R/notes-before.raw.txt
$B --shape notes  --case baseline            --timing-out $R/notes-after.timing.csv   > $R/notes-after.raw.txt
$B --shapes $SEVEN --case selfGoalGapBoundOff --timing-out $R/seven-before.timing.csv > $R/seven-before.raw.txt
$B --shapes $SEVEN --case baseline            --timing-out $R/seven-after.timing.csv  > $R/seven-after.raw.txt
$B --shape treble --case selfGoalGapBoundOff --barrier-out $R/treble-before.barrier.csv > $R/treble-before.barrier-run.raw.txt
$B --shape treble --case baseline            --barrier-out $R/treble-after.barrier.csv  > $R/treble-after.barrier-run.raw.txt
$B --shape notes  --case selfGoalGapBoundOff --barrier-out $R/notes-before.barrier.csv  > $R/notes-before.barrier-run.raw.txt
$B --shape notes  --case baseline            --barrier-out $R/notes-after.barrier.csv   > $R/notes-after.barrier-run.raw.txt
BALLOON_C2_DISABLE_FIX=1 swift test --disable-sandbox --scratch-path .build-agent-c2-a1 --jobs 4 --filter DeflatedIdleStabilityTests
swift test --disable-sandbox --scratch-path .build-agent-c2-a1 --jobs 4 --filter DeflatedIdleStabilityTests
swift test --disable-sandbox --scratch-path .build-agent-c2-a1 --jobs 4 --filter "FoldThroughTests|DeflatedGrabTests|EarCaptureTests|ReferenceExperimentTests|ContactTests"
python3 scripts/dev/amalgamate.py -o /private/tmp/balloon-c2-fable/a1/amalgam.swift
swiftc -O /private/tmp/balloon-c2-fable/a1/amalgam.swift -o /private/tmp/balloon-c2-fable/a1/harness
/private/tmp/balloon-c2-fable/a1/harness A B C D E > $R/reference-after.json
```

按压那三档用的是`scripts/dev/press_main.swift`的临时副本（`/private/tmp/balloon-c2-fable/a1/press_c2.swift`，只多两行读`--c2fixoff`），仓库里的`press_main.swift`一字未动。

## 9. 记录更正与遗留

**两条记录更正（都在本轨复现过）**

1. A到E的md5口径：见第7节。整份JSON直接md5不可复现，必须剔除`elapsedSeconds`；剔除后与决策187以来一直在用的`bdcf5a12deee0385682f45ed7305dacd`一致。
2. `corrected/stage/treble-baseline.stage.csv`的阶段峰值与本轨在**同一条轨迹**上复算的不一致：归档「2接触后」`0.000723694m`/`9.707mm`@frame1315，本轨`0.001026220m`/`10.060mm`@frame929；而逐帧CSV与`corrected/treble-baseline.csv`零处差异。差别在归档那份阶段记录的探针版本，不在物理，两者支持同一条结论。本轨没有重做该调查，只登记差异。

**遗留（推测与未做分开）**

- 实测未做：多球密排场景（20/60/200只）的每帧耗时没量。修法给每只球每帧多一次`refreshSelfContactGoal()`（O(顶点数)的关键形态插值加一次`map`分配），单球场景看不出它的成本；200只密排时这是200次/帧，建议下一位在性能场景里单独量一次。
- 实测未做：`CoveredScreenTests`与全量Core套件（B阶段另有人跑）；窗口挤压放气球、两只放气球相撞这两条路径没有在本轨验证。
- 实测：bunny`0.0278775`与donut`0.0101295m/s`的最大顶点速度仍在`QuietMotionDetector`的`0.005m/s`之上，本次修法对这两个形状几乎不生效（donut与rabbit-cookie改前改后逐位相同）。它们的静置形变速度本来就低于C2门禁，不是C2缺陷，但同样挡住节能档，属另一条线索。
- 推测（未验证）：notes改前hold主频`28.2Hz`、改后`0.1Hz`，treble改前`0.1Hz`（全谱主峰，不是颤动频率）、改后`1.1Hz`。改后的主峰对应的位移量级是`%.9f`打印下的0，谱峰在这个量级上没有物理含义，不要拿它和改前的主频作对比。
- 推测（未验证）：`r > g`的候选里有`5.0%`是跨环候选（`ringDistance`返回`Int.max`，两条环之间，环距过渡直接吃满16mm）。本次它们同样被`g/2`封顶，行为没有单独验证过；如果将来有形状靠两条环之间的接触吃饭，这一类要单独看。
- 未做：放气态多边形锯齿本身（决策214的未做项）。notes在「只封顶」那一版残余的0.00343606m/s就是锯齿把环距4到5的两段压到2.7mm、屏障按3mm顶回去的结果；近端改用乳胶厚度只是让屏障不再和它较劲，锯齿本身还在。

## 10. 下一入口

- 采用版已在分支`claude/c2-release-fix`本地提交，未push、未合并。
- 要复查修法的作用面：`ContactSolver.selfGoalGapBound = false`即整条回退，探针用例名`selfGoalGapBoundOff`，测试环境变量`BALLOON_C2_DISABLE_FIX=1`。
- 要看屏障在任何场景下的出力分布：给`ContactSolver.diagnosticSelfBarrierHook`挂一个闭包（默认nil，热路径上只多一次静态读与nil判），参数是环距、`r_eff`、带符号距离、目标形状间距`g`、顶点号与被顶那条边的两个端点。
