# 轨U3b：合并U1与U2、driver接通、动态对照与成本

任务包`docs/handoff/fable-single-ball-batch-2026-09-19.md`第七节「U3b」。本目录只放本轨的原始输出与命令，不复述任务包。

## 机器与构建

|项|值|
|---|---|
|机器|Apple M5、macOS 26.5.1|
|工具链|Apple Swift 6.3.3（swiftlang-6.3.3.1.3）、target arm64-apple-macosx26.0|
|worktree|`/private/tmp/balloon-u3/integration`，分支`claude/unified-integration`，从main`6dacadf`分出|
|合并|`git merge --no-ff worktree-agent-aed456a7c59210e6d`（U1 `7dbe1a2`）→`1a49887`；`git merge --no-ff worktree-agent-a08ad8c0200014f1b`（U2 `da29960`）→`cc55739`；本轨收尾前又合入同一分支上的U3a（`fe2cd8b`）→`83acb74`，全部零冲突|
|构建目录|`--scratch-path .build-agent-u3b`；探针用`swiftc -O`合并单文件|
|探针种子|`RandomSource(seed: 7)`，显示区2.317×1.506 m，dt = 1/60 s，子步`PhysicsWorld.substepDuration` = 1/240 s（每帧4个）|

## 0. 合并：三次都零冲突

本文件分两轮：第2到第6节是合并U1（`7dbe1a2`）与U2（`da29960`）之后的第一轮，第7节是再合并U3a（`fe2cd8b`，环向横档能量）之后的第二轮。两轮的数据分别在`runs/`与`runs2/`，都保留。

三次`git merge --no-ff`都是零冲突。`Sources/BalloonCore/UnifiedRows.swift`不需要裁决：U1对它只做纯新增（`UnifiedSolveRejection`枚举、`UnifiedSolveReport`的`objectiveBacktracks`与`rejection`），U2一字未改，git直接取到U1那一版。两轨的其余文件完全不相交（U1全是新建，U2改的四个既有文件U1没碰）。合并后`swift build`一次通过。

## 1. 改了什么

|文件|改动|
|---|---|
|`Sources/BalloonCore/UnifiedWorldDriver.swift`|**新建**，313行（含第二轮为U3a加的三处）。`UnifiedWorldDriver: UnifiedSubstepDriver`：组装四项能量、每外层重建硬行、可行步长取两家最小、观测回灌、按口径提交或拒绝、逐子步记账|
|`scripts/dev/unified_main.swift`|接`--solver unified`（挂driver、`--outer`／`--inner`／`--commit`）；预热段一律legacy、被测段才切求解路径；S3加120帧legacy静置预热；S3与S4加逐帧墙钟耗时；每个场景的汇总加求解读数（耗时分位数、外层与内层次数、拒因分布、结口位移、新自交子步数、观测条数、抓取力峰值）。+144/-9行|
|`Tests/BalloonCoreTests/UnifiedWorldHookTests.swift`|新增3项、+126行（原7项一字未改）|

不改U1的能量与求解文件，不改U2的`SoftBalloon.swift`／`PhysicsWorld.swift`／`ContactSolver.swift`／`UnifiedDriver.swift`／`UnifiedContactRows.swift`／`UnifiedRows.swift`。两处本该改U2文件、但改在了driver里的地方见第5节。

## 2. 第1项：合并后legacy逐位不变（实测，全绿）

|证据|本轨实测|U2的`after/`|
|---|---|---|
|A到E `compare_reference`|68项0失败|68项0失败|
|A到E 紧凑口径md5|`5f3d81379cfd2a76207b7d702f27de96`|同|
|A到E 默认口径md5|`bdcf5a12deee0385682f45ed7305dacd`|同|
|A到E 对照表|与U2 `after/p1-reference-comparison.md`逐字节相同|—|
|`press --quasi --grab 5`|内陷20.09 mm、max_lambda5.957、质心漂移27.78 mm、面积比0.9962；整份输出与U2 `after/`**逐字节相同**|同|
|`deflated_idle_main --shape treble --case baseline`|1333行，剔除3行`TIMING,`（墙钟）后与U2 `after/`**逐字节相同**|同|

原始输出在`legacy-invariance/`。两个md5与门禁基线（决策193、199）相同。`TIMING`三行差的是`median_us`一类墙钟数，按定义不可复现，与A到E的`elapsedSeconds`同类。

命令：

```bash
python3 scripts/dev/amalgamate.py -o <tmp>/amalgam.swift
swiftc -O <tmp>/amalgam.swift -o <tmp>/harness && <tmp>/harness A B C D E --time > <tmp>/swift-reference-run.json
python3 scripts/dev/compare_reference.py <tmp>/swift-reference-run.json -o <tmp>/p1-reference-comparison.md
python3 scripts/dev/amalgamate.py --harness scripts/dev/press_main.swift -o <tmp>/press.swift
swiftc -O <tmp>/press.swift -o <tmp>/press && <tmp>/press --quasi --grab 5
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o <tmp>/idle.swift
swiftc -O <tmp>/idle.swift -o <tmp>/idle && <tmp>/idle --shape treble --case baseline
```

测试（`swift test --scratch-path .build-agent-u3b --filter ...`，实际执行数）：

|套件|项数|结果|
|---|---:|---|
|UnifiedWorldHookTests（原7项加本轨3项）|10|0失败|
|UnifiedEnergyTests|6|0失败|
|ReferenceExperimentTests|7|0失败|
|WorldTests|13|0失败|
|LegacyPhysicsWorldTests（被`WorldTests`过滤串带上）|5|0失败|
|ContactTests|4|0失败|
|SurfaceForceTests|13|0失败|
|合计|**58**|**0失败**|

本轨新增3项各自检测的具体失败：

1. `testDriverKeepsInputWhenSolveIsRejected`：driver把`UnifiedSolver`返回的中间迭代点当成解提交。外层1的线搜索就耗尽时求解器返回的是**子步起点**x_n而不是预测位置y，提交它等于把预测位移整个抹掉，是一次位置复位。用`predictSubstep`造出真实的(x_n, y)，`maxOuter = 1`保证不收敛，断言`balloon.positions`与y逐位相同、`previousPositions`没被动过、提交计数为0。
2. `testGroundContactObservationsReachFrameContacts`：driver忘了调`context.recordContact`，或World那6行去重把观测全挡掉——两种情况下`frameContacts`恒空、`RetreatStateMachine.observe`在`contacts.isEmpty`处短路，退避语义整个失效而位置读数看不出来。带重力把round放到离地1 mm，20帧内必须读到非空观测，且法向朝上、`windowID`为nil、`isBalloon`为false。**读法**（第3项要求写进测试）：`frameContacts`没有公开读口、`PhysicsWorld.balloons`是private，测试用`Mirror(reflecting: world).children`取`balloons`存储属性拿到`BalloonInstance`再读它，这正是产品里`b.retreat.observe(contacts: b.frameContacts, ...)`读的那条链路。实测触发帧：第1帧，观测非空。
3. `testFoldedStartDoesNotFreezeTheSolve`：driver直接用`UnifiedContactRows.maxFeasibleStep`这条**落点**判据。先断言它在已自交的起点上确实返回0（把一段圆弧翻到对面造真自交），再断言driver在同一起点上外层次数仍大于0且`foldedStartSubsteps`记到1。

## 3. 第2项：S1到S6 unified对legacy（同探针、同种子）

### 3.0 先说结论：当前模型加当前求解器，产品子步长下一个子步都不收敛

三次运行的原始数据在`runs/`：`legacy-*.csv`／`legacy-summary.json`、`unified-*.csv`／`unified-strict-summary.json`、`unified-best-*.csv`／`unified-best-summary.json`。

```bash
python3 scripts/dev/amalgamate.py --harness scripts/dev/unified_main.swift -o <tmp>/unified.swift
swiftc -O <tmp>/unified.swift -o <tmp>/unified
<tmp>/unified --solver legacy  --out runs --summary-out runs/legacy-summary.json
<tmp>/unified --solver unified --out runs --summary-out runs/unified-strict-summary.json
<tmp>/unified --solver unified --commit bestIterate --out runs --summary-out runs/unified-best-summary.json
```

**收敛情况（实测）**：六个场景合计11520个子步（strict口径），`converged`为真的**0个**。逐场景的拒因分布见下表。driver用的是瞬态门`r <= m*2e-4/h`（复核f3），按最小顶点质量取，实测：round 1.451e-05 N、treble标准态9.286e-06 N、treble放空9.010e-08 N。S3与S4另按静置门（复核f2的速度形式）判，实测3.55e-07 N与3.0e-09 N。两种门之下的实测残差中位数从treble放空的1.4 N到round按压的1.0e+06 N，差5到11个数量级。

因此**任务包纪律口径**（未收敛即拒绝、位置留在预测点）下，unified路径等于「完全没有膜」：六个场景全部退化成自由飞行，S1的球被表面力推出显示区8.3 m、面积掉到标准的29%、边λ冲到682。这一档的读数对模型没有信息量，但它是纪律要求的读数，如实列在下面的`strict`列。

为了让第2项与第4项有内容，另跑一档**诊断口径**`--commit bestIterate`：把求解器返回的最好迭代点也提交，报告里的`converged`与拒因照实不变。这一档与U1的准静态松弛同口径（U1的`relax`本来就是每步提交求解器返回值，不管收没收敛），回答的是「统一路径**在动**的时候是什么样」。它**不用来判绿**。为避免它变成一次位置复位，driver只在求解器真的接受过至少一次外层步（返回值不等于x_n）时才提交；外层1就线搜索耗尽的子步仍然保留预测位置。

**预热段一律走legacy**（本轨对探针的改动）：S1、S2、S6的120帧静置、S3新加的120帧静置、S4的240帧标准态加480帧放空斜坡都在legacy下跑完，被测段才切到`--solver`指定的路径。不这么做的话unified在标准态第一帧就把球放飞，被测段拿到的不是「产品的标准态」而是一只自由膨胀开的球，A/B比的是两个不同的起点。改完之后两次运行的**被测段起点逐位相同**。代价：本轨的legacy S3读数与U2存档的`legacy-baseline/`不同（多了120帧预热），其余五个场景的legacy读数与U2存档一致。

### 3.1 逐场景对照（实测）

`strict`＝纪律口径（提交0个子步），`best`＝诊断口径。

|场景|读数|legacy|unified strict|unified best|
|---|---|---:|---:|---:|
|S1 按压5 N|内陷|11.10 mm|-138.27 mm|-1.48 mm|
||对侧位移／占内陷|0.241 mm／0.0217|30.51 mm／-0.221|4.01 mm／-2.72|
||质心漂移|14.65 mm|8302 mm|7.08 mm|
||面积比／max λ|0.9901／6.354|0.4321／681.8|1.0179／7.322|
|S1 按压14 N|内陷|26.21 mm|-238.33 mm|2.377 mm|
||对侧位移／占内陷|0.814 mm／0.0310|21.07 mm／-0.088|0.168 mm／0.0705|
||质心漂移／面积比／max λ|107.96 mm／0.9775／8.709|8318 mm／0.3311／659.6|10.64 mm／1.0156／8.120|
|S1 按压20 N|内陷|37.54 mm|-281.78 mm|2.231 mm|
||对侧位移／占内陷|0.860 mm／0.0229|19.70 mm／-0.070|1.285 mm／0.576|
||质心漂移／面积比／max λ|187.53 mm／0.9643／8.709|7264 mm／0.2936／637.4|8.63 mm／1.0195／9.347|
|S2 按压20 N保持1.5 s后松手|峰值内陷|37.41 mm|92.30 mm|7.531 mm|
||回弹峰速|3.911 m/s|8.912 m/s|0.0968 m/s|
||RMS降到0.002 m/s的帧|未达到|第4帧|第17帧|
||末态与按压前刚体对齐RMS|0.00200 mm|27.92 mm|16.15 mm|
||末态面积比／max λ|1.000／4.437|0.7525／34.07|1.0234／5.852|
|S3 treble标准态静置240帧|末帧与关键形态RMS|0.1233 mm|0.5914 mm|**59.21 mm**|
||全程最大RMS|0.1234 mm|0.5914 mm|59.21 mm|
||末帧／全程最大形变速度RMS|7.21e-4／7.22e-4 m/s|4.67e-4／7.18e-4 m/s|3.23e-3／0.9765 m/s|
||末帧面积比／真自交|1.000／0|1.0008／0|1.0344／0|
||静置残差门／实测残差中位数|3.55e-07 N／—|3.55e-07 N／313.4 N|3.61e-07 N／9.77e+04 N|
|S4 treble放空静置600帧|末帧／全程最大形变速度RMS|3.4e-07／3.4e-07 m/s|3.0e-09／3.35e-07 m/s|1.3e-08／2.96e-03 m/s|
||真自交 末帧／全程最大|0／0|0／0|**0／0**|
||面积÷A_defl|1.00379|1.00379|1.00777|
||包围框 宽×高|85.68×96.97 mm|85.67×96.98 mm|85.87×97.38 mm|
||与放空关键形态RMS|0.0981 mm|0.0981 mm|**0.1819 mm**|
||静置残差门／实测残差中位数|3.0e-09 N／—|3.0e-09 N／1.409 N|3.0e-09 N／1.904 N|
|S5 由S4末态再充到标准480帧|面积恢复比|1.000|0.0529|1.0325|
||末帧与关键形态RMS|0.1233 mm|123.59 mm|83.67 mm|
||全程最大λ|17.775|26.43|**6.613**|
||真自交 末帧／全程最大|0／**17**|0／0|**0／0**|
|S6 抓取拖动0.3 m用时1 s|跟随误差 峰值／末态|19.38／5.13 mm|297.24／297.24 mm|288.96／273.20 mm|
||抓点局部凹陷 峰值|0.115 mm|0|0|
||抓取力峰值|0.1117 N|6.149 N|5.937 N|
||质心实际位移|234.51 mm|1.29 mm|14.63 mm|

### 3.2 发散与拒因（实测）

「发散」这里按任务包口径取「残差跨过1e3 N的第一帧」与「λ跨过20的第一帧」。

|场景|口径|首个残差>1e3 N|最大残差|首个λ>20|收敛帧|
|---|---|---|---:|---|---:|
|S1|strict|press5N第8帧（6104 N）|1.03e+11 N（press5N第73帧）|press5N第16帧（20.50）|0|
|S1|best|press5N第3帧（2619 N）|2.19e+05 N（press20N第120帧）|无|0|
|S2|strict|press第5帧（9.46e+04 N）|3.21e+09 N（release第94帧）|无|0|
|S2|best|press第4帧（8.14e+04 N）|1.87e+05 N（press第85帧）|无|0|
|S3|strict|无（全程最大315 N）|315 N（第240帧）|无|0|
|S3|best|idle第1帧（8.68e+04 N）|9.91e+04 N（第178帧）|无|0|
|S4|strict|无|残差中位1.409 N|无|0|
|S4|best|无|残差中位1.904 N|无|0|
|S5|strict|reinflate第3帧（3.58e+04 N）|1.48e+05 N（第186帧）|第354帧（20.04）|0|
|S5|best|reinflate第3帧（2897 N）|1.13e+05 N（第9帧）|无|0|
|S6|strict|hold第156帧（1001 N）|2072 N（第180帧）|无|0|
|S6|best|drag第1帧（1089 N）|1.36e+05 N（第180帧）|无|0|

逐场景拒因（strict口径，子步数／提交数／`lineSearchExhausted`／`maxOuterReached`／`nonFiniteState`／平均外层次数）：

|场景|子步|提交|lineSearchExhausted|maxOuterReached|nonFiniteState|外层均值|起点已自交子步|
|---|---:|---:|---:|---:|---:|---:|---:|
|S1 5 N|1680|0|1527|76|77|8.50|1164|
|S1 14 N|1680|0|1591|60|29|8.95|1351|
|S1 20 N|1680|0|1576|82|22|8.90|1424|
|S2|1800|0|1712|53|35|6.85|1482|
|S3|960|0|960|0|0|2.00|0|
|S4|2400|0|2400|0|0|4.19|0|
|S5|1920|0|412|1507|1|15.46|0|
|S6|720|0|720|0|0|2.00|0|

best口径的提交率：S1 1341到1454／1680，S2 1093／1800，S3 677／960，**S4 176／2400**，S5 908／1920，S6 355／720。

S1与S2 strict那一列「起点已自交」上千个子步，是球在没有膜的情况下自己揉成一团之后的读数，不能当成「放空态起点自交」的证据；真正的那条证据见第5节。

### 3.3 这些数字说明什么（实测与推测分开）

**实测**：

- 纪律口径下零提交，六个场景都没有物理内容；下面的解读全部基于诊断口径。
- **S4是唯一正向的一档**：放空静置600帧，真自交全程0、面积／A_defl 1.0078（legacy 1.0038）、包围框85.87×97.38 mm（legacy 85.68×96.97）、与放空关键形态刚体对齐RMS 0.182 mm（legacy 0.098 mm）、形变速度RMS末帧1.3e-08 m/s。放空球既没被压成薄带也没撑成硬壳，形态与legacy差0.08 mm量级。但它同时是提交率最低的一档（176／2400 = 7.3%），也就是说这个「稳」里有很大一部分是「预测位移本来就接近0、求解器没动它」，不能读成「统一求解把放空态解对了」。
- **S5能从放空回到标准形态且比legacy更干净**：面积恢复比1.0325（legacy 1.0000），全程最大λ 6.61（legacy 17.78），全程真自交0对（legacy峰值17对）。再充气瞬态在新路径上没有legacy那种「先穿过去再解开」的过程。代价是末态形状偏离关键形态83.7 mm。
- **S3是模型问题不是数值爆炸**：treble标准态在第1帧就跳到27.7 mm的RMS（形变速度RMS峰值0.977 m/s出现在第1帧），随后稳定在56到59 mm，残差量级1e5 N但不发散、λ不超过20、无自交。也就是说统一模型在treble标准态有一个与关键形态差59 mm的「自己的平衡形状」。这与U1静态实测的11.1 mm（孔环缩到45.3%）同源，动态下更大。
- **S1、S2的按压几乎没有局部凹陷**：20 N按压末态内陷2.23 mm（legacy 37.54 mm），球整体反而涨了1.5%到2.0%的面积。松手后末态与按压前差16.1 mm，回不到原形。
- **S6抓取不跟手**：目标走了300 mm，锚点只走了约27 mm（跟随误差273 mm），质心走14.6 mm（legacy 234.5 mm）；抓取合力峰值5.94 N（legacy 0.112 N）。

**推测**（与代码事实相符，未单独做数值实验）：

- S6不跟手有一个与收敛无关的口径差：legacy的`applyGrabSpring`把合力按质量分摊到**全部**顶点（`grabBodyShare`），unified按任务包§3.4只有锚点权重那一撮顶点进能量项，合力要靠膜传到整只球上；膜本身没解收敛，传不过去。legacy那0.112 N是过了形变刹车与力上限之后的读数，与unified的5.94 N不是同一个量，两者不可直接比大小。
- S1「按压反而变大」的方向与U1静态第5项「整环椭圆化」一致：长波长形态刚度不足时，压下去的那一点被弹回、面积重分配到别处。

## 4. 第4项：成本（实测）

每子步耗时。`substep_us`是整帧墙钟除以该帧子步数（含气体网络、表面力、速度回算等全部阶段），`solve_us`是`UnifiedSolveReport.seconds`，只含求解阶段。本机跑这批时另有agent在编译，绝对值不可跨机比，同一列内可比。

|场景|legacy 每子步 中位／p99|unified strict 每子步 中位／p99|unified strict 求解 中位／p99|unified best 每子步 中位／p99|unified best 求解 中位／p99|
|---|---|---|---|---|---|
|S3 treble标准态|157.8／172.1 µs|6555／10208 µs|6248／11729 µs|17500／37250 µs|15383／40884 µs|
|S4 treble放空|249.9／274.5 µs|6456／14257 µs|6252／14560 µs|1972／5500 µs|1806／5821 µs|

倍数：S3 strict约42×、best约111×；S4 strict约26×、best约7.9×。S1的每子步均值：legacy 154到167 µs，strict 10214到10980 µs，best 20444到23846 µs。

求解耗时几乎就是整步耗时（S3 strict 6248 µs对6555 µs），也就是说unified下这一步的开销全在求解里，World其余阶段可以忽略。

**外层与内层怎么分布**：本轨给driver的预算是16外层×96内层（U1的准静态松弛用8×300，本轨按「每帧4个子步跑得完」把同一量级改成16×96；它是预算不是判据，残差与耗时都随它变）。实测外层均值S3 2.00、S4 4.19、S5 15.46、S1约8.9，也就是说除S5外多数子步不是用满外层预算才停，而是**线搜索先耗尽**（strict口径下`lineSearchExhausted`占S1／S2／S3／S4／S6的91%到100%）。内层扫掠数＝外层数×96。

**加预算有没有用**：跑了一档`--outer 64 --inner 300`（预算大4倍×3.1倍），原始数据`runs/unified-strict-budget64x300-summary.json`：

|场景|预算|外层均值|残差中位|求解耗时中位|拒因|
|---|---|---:|---:|---:|---|
|S3 treble标准态|16×96|2.00|313.4 N|6248 µs|全部lineSearchExhausted|
|S3 treble标准态|64×300|2.00|1082 N|8169 µs|全部lineSearchExhausted|
|S4 treble放空|16×96|4.19|1.409 N|6252 µs|全部lineSearchExhausted|
|S4 treble放空|64×300|7.00|0.622 N|21011 µs|全部lineSearchExhausted|

两个场景方向相反：放空态加预算有效（残差降2.3倍，代价3.4倍耗时），标准态加预算**反而变糟**（313 → 1082 N），且外层次数一点没多——线搜索仍在第2轮耗尽。诊断harness上对treble标准态单子步（不带硬行）逐档看得更清楚：

|内层扫掠|外层|残差|
|---:|---:|---:|
|96|2|312 N|
|300|2|1083 N|
|1000|3|9880 N|

内层扫得越多，冻结二次问题解得越「彻底」，被接受的那一步落到一个残差更大的点上，然后线搜索再也走不动。这与U1接续点第5条（内层Gauss-Seidel在300次扫掠后仍未解完冻结二次问题）指向同一处：**冻结二次问题本身在h = 1/240 s下已经接近一组互不相容的硬约束**（实测材料边`alpha/diag`：treble标准态1.03e-03、treble放空2.30e-04；U1在h = 5e-4 s下是8e-03），Gauss-Seidel给出的方向不再是merit的下降方向。放空态那一档`alpha/diag`更小却反而受益，说明标准态的困难不只是条件数——两者的差别是标准态有189.8 N量级的腔膜张力在颈根无处终止（U1第2条），放空态没有。

**可疑方向（只记录不实施，按任务包纪律）**：

1. 内层求解质量。把`BandedCholesky`做预条件，或对材料边这一段直接做直接解，是U1接续点第5条已经点名的方向。上面的「扫得越多越糟」说明问题不在扫掠次数，在**Gauss-Seidel本身对这个条件数的适用性**。
2. merit与步长的配合。`mu = 2*max|lambda|/h² + 1`随反力放大，h越小`mu`越大；线搜索在merit里被违约项主导时，一个让Phi明显下降但让某条硬行多穿入一点的步会被整体拒掉。是否该按行分别取罚系数，属于求解器设计，不在本轨范围。
3. 产品子步长。U1的静态口径h = 5e-4 s比产品子步长小8.3倍，`alpha/diag`大69倍。若模型定案后仍要用这套求解器，子步长是一个显式的设计参数而不是常数。

## 5. 两处「本该改U2文件、改在了driver里」（任务包要求先写明）

### 5.1 落点可行判据在已自交的起点上恒判不可行

`UnifiedContactRows.maxFeasibleStep`是**落点**判据：落点只要`hasTrueSelfIntersection()`为真就不可行，折半20次仍不可行就返回0。问题在于它没有排除「起点本来就自交」这一档：这时候alpha折半到2^-20落点还是自交，函数返回0，求解器的线搜索循环一次都进不去（`while step > minStep`当场为假），`sawFinite`留在false，被记成`nonFiniteState`。

**这不是假想**：在诊断harness上按legacy跑出产品的放空treble（240帧标准态加`inflate toEmpty`加480帧沉降），实测`hasTrueSelfIntersection() == true`（2对环内相交边）、`UnifiedContactRows.maxFeasibleStep(from: x, to: x) == 0`。也就是说legacy自己交出来的放空形态就带着真自交——legacy下它无害（`clampFreshSelfCrossings`只管**新造**的自交，存量不管），到了unified的落点判据下就变成「一步都不许走」。这一档里S4与S5每个子步都以alpha = 0被拒，整段没法测量。

**处理**：driver的`maxFeasibleStep`闭包在调U2那条判据之前先问一次「线段起点是否已经真自交」（口径直接复用`SoftBalloon.hasTrueSelfIntersection`），是就退回`UnifiedLoopFeasibility.maxStep`的逐环符号判据，并把这样的子步计进`foldedStartSubsteps`。代价说清楚：这些子步里防自交的保护只剩逐环有向面积符号，本子步**新造**出来的自交不再被拦，只由`SoftBalloon.diagnosticUnifiedFreshPairs`如实量出来（探针每帧的`u_fresh_crossing_pairs`列、汇总的`fresh_crossing_substeps`）。改在driver里而不是U2的文件里，是因为正确的修法是把落点判据换成真CCD（U2自己在README第5节已经写了这条待办），那不是最小改动。

本轨最终三次运行里S4的`folded_start_substeps`是0——探针那条路径跑出来的放空treble恰好不自交；触发的是S1与S2 strict口径下球揉成一团之后的子步。所以这条回退在最终读数上没有改变S4／S5的结论，它挡的是「换一个放空形态就整段测不了」。守门用例`testFoldedStartDoesNotFreezeTheSolve`。

### 5.2 形态能量的交界死区取0

`UnifiedShapeEnergy`用`options.membraneDeadBand`算跨度行的死区，产品默认0.25。U1实测在新模型下必须取0（legacy的死区是「目标跨度长度的25%」，round颈根跨度4与8的目标弦长12到32 mm，比膜边本身10 mm还宽；新模型里除形态能量外没有别的抗弯项，死区内的颈根顶点完全没有回复力，保留0.25时颈根边λ冲到5.7、残差发散）。任务包第十节把它记成U1的实测口径。driver为此只改传给`UnifiedShapeEnergy`的那一个字段的副本，`context.options`本身不动，legacy的膜投影不经过这里。

### 5.3 另外两条只记录、没改

- **`UnifiedSubstepContext`没有带球下标**，而`UnifiedContactRows`的两个入口要用它过滤同球候选。driver从`context.selfCandidates.first?.vertexBalloon`取（候选已由World按`selfCandidates(of:in:)`筛过，顶点球与边球同为这一只）。单球阶段这样取是准确的，多球时World应当把下标放进上下文。
- **U1求解器的拒因标签**：`maxFeasibleStep`返回0导致线搜索一次都没进时，被记成`nonFiniteState`而不是「不可行」。第5.1节的回退把触发条件去掉了，标签本身没动。

## 6. driver的装配要点（对照U2 README第4节的十条）

|口径|落地|
|---|---|
|1 提交只用`setPositions(_:resetVelocity: false)`|是；不碰`previousPositions`，守门用例第1项|
|2 硬行每外层重建，`ContactSolver`按`beginFrame`同一批旋钮配|是（`configureContactSolver`抄那8行）。`selfContactRows`读的是`balloon.positions`不是传进来的x，所以候选位置与当前位置不同时临时写入再逐位还原，做法与`UnifiedContactRows.hardViolation`一致|
|3 行的梯度约定|照搬，driver不改|
|4 可行步长取两家最小|是，外加第5.1节的回退|
|5 driver之后还有`projectKnot`|`PhysicsWorld.diagnosticUnifiedKnotDisplacement`进每个场景的汇总：strict最大1.129 mm（S2）、best最大6.46 mm（S5）；S4两档都是0|
|6 观测回灌|在**提交后的位置**上重建一次硬行、把观测逐条交给`context.recordContact`。整段运行的条数进汇总`recorded_contact_observations`|
|7 不读`region.perimeter`；`prepareBending`每子步一次|driver每子步只构造一次能量项，`prepareBending`由`UnifiedShapeEnergy.init`调一次；外层循环里只重算矢高|
|8 违约扫两处|driver的`hardViolation`闭包只管墙与自接触，材料极限由`UnifiedMaterialEnergy.unilateralViolation`出，**并集在`UnifiedSolver.violation`里取**（`max(p.hardViolation(x), 各term.unilateralViolation(x))`），线搜索的merit与`report.maxUnilateralViolation`用的都是这个并集。driver不再重复扫一遍，避免每个候选点把材料违约算两次|
|9 逐子步诊断|`UnifiedWorldDriver.records`（耗时、外层、内层、残差、违约、拒因、硬行数、是否提交、起点是否自交）|
|10 S3与S4判绿看残差|探针汇总同时给`static_residual_gate_N`与`residual_median_N`；两个场景都没过门（见3.1）|
|7'（第二条7）未收敛就拒绝|默认`commitPolicy = .convergedOnly`；`.bestIterate`是显式的诊断口径，见3.0|

抓取：`UnifiedGrabEnergy`的目标在`hardRows`闭包里每外层从`context.grab`重读一次。本子步内`UnifiedGrabContext`是World在子步开头造的值类型，目标不变，这一步读出来与组装时逐位相同；写在那里是为了让「目标来自上下文、不是组装时的快照」这条口径在代码里成立。抓取合力按legacy同一约定（每子步覆盖一次）写`PhysicsWorld.diagnosticGrabForce`，探针逐帧取max的读法因此不必改，同时driver自己也记峰值（汇总的`driver_peak_grab_force_N`，与探针读数一致）。

## 7. 第5项：合并U3a之后重跑（第二轮）

本轨收尾前分支`worktree-agent-aed456a7c59210e6d`已经从`7dbe1a2`推进到`fe2cd8b`（U3a：环向横档能量、子午份额0.5、喉道体积份额、去掉标准态对气嘴的硬钉）。按任务包第五项`git merge --no-ff`合入（零冲突）并重跑S1到S6。**前后两份汇总都保留**：第一轮（U1模型）在`runs/`，第二轮（加U3a）在`runs2/`，上面第2到第4节写的是第一轮，本节写第二轮与差别。

driver为此改了三处（都在`UnifiedWorldDriver.swift`，按U3a README的接续点1、2）：

1. `UnifiedGasEnergy`传`throat:`与`throatRegionIndex:`（取自`UnifiedGasEnergy.oneEndedThroat(of:in:)`）。不传就退回U1的纯腔口径，去钉之后颈根照样发散。
2. 新增`UnifiedHoopEnergy(balloon:options:hoopShare:)`进`terms`。
3. driver加`hoopShare`字段（默认0.5），材料项与横档项用**同一个值**：材料边的子午系数是`2·(1 - hoopShare)`，只构造材料项而不构造横档项时子午刚度只剩U1那版的一半。

### 7.1 legacy仍然逐位不变（U3a动过`SoftBalloon.swift`，这是它的证据）

U3a给`prepareBending`加了`targetAreas: [Double]? = nil`参数（纯新增，legacy调用点未改），U3a自己没跑A到E。本轨合并后重跑，原始输出在`legacy-invariance2/`：

|证据|实测|
|---|---|
|A到E `compare_reference`|68项0失败；对照表与U2 `after/`逐字节相同|
|A到E 两种md5|`5f3d81379cfd2a76207b7d702f27de96`、`bdcf5a12deee0385682f45ed7305dacd`，与基线相同|
|`press --quasi --grab 5`|20.09 mm／5.957，整份输出与U2 `after/`逐字节相同|
|`deflated_idle treble baseline`|剔除3行`TIMING,`后与U2 `after/`逐字节相同|
|S1到S6 legacy读数|与第一轮`runs/legacy-summary.json`**逐字段相同**，只有`substep_us_*`（墙钟）不同|

测试59项0失败（`UnifiedEnergyTests`因U3a新增1项变成7项，其余不变）：UnifiedWorldHookTests 10、UnifiedEnergyTests 7、ReferenceExperimentTests 7、WorldTests 13、LegacyPhysicsWorldTests 5、ContactTests 4、SurfaceForceTests 13。

### 7.2 收敛：仍然是0个（实测）

第二轮11520个子步`converged`为真的仍是**0个**，拒因仍以`lineSearchExhausted`为主。逐场景（strict口径，子步／提交／lineSearchExhausted／maxOuterReached／nonFiniteState／外层均值／残差中位）：

|场景|子步|提交|lineExh|maxOuter|nonFinite|外层均值|残差中位|第一轮残差中位|
|---|---:|---:|---:|---:|---:|---:|---:|---:|
|S1 5 N|1680|0|1446|160|74|8.60|4.454e+05 N|7.408e+05 N|
|S1 14 N|1680|0|1544|108|28|9.29|4.544e+05 N|8.469e+05 N|
|S1 20 N|1680|0|1536|125|19|9.53|4.655e+05 N|1.028e+06 N|
|S2|1800|0|1673|99|28|6.29|4.063e+05 N|7.604e+05 N|
|S3|960|0|960|0|0|3.00|**121.2 N**|313.4 N|
|S4|2400|0|2400|0|0|6.00|**4.425 N**|1.409 N|
|S5|1920|0|1919|1|0|6.02|3.148e+05 N|9.031e+04 N|
|S6|720|0|720|0|0|2.35|**151.0 N**|353.9 N|

S3、S6的残差降到第一轮的四成左右，S1与S2降一半，S4反而涨了3.1倍，S5涨了3.5倍。门没变（3e-09到1.45e-05 N），仍差7到11个数量级。

### 7.3 第二轮的动态读数（诊断口径`bestIterate`）

|场景|读数|legacy|第二轮best（U1+U3a）|第一轮best（只U1）|
|---|---|---:|---:|---:|
|S1 按压5 N|内陷／对侧占内陷|11.10 mm／0.0217|**14.91 mm**／0.539|-1.48 mm／-2.72|
|S1 按压14 N|内陷／对侧占内陷|26.21 mm／0.0310|**16.20 mm**／0.511|2.38 mm／0.070|
|S1 按压20 N|内陷／对侧占内陷|37.54 mm／0.0229|**17.63 mm**／0.465|2.23 mm／0.576|
||面积比（20 N）|0.9643|**1.0026**|1.0195|
||质心漂移（20 N）|187.53 mm|17.04 mm|8.63 mm|
|S2|峰值内陷|37.41 mm|**24.48 mm**|7.53 mm|
||末态与按压前RMS|0.00200 mm|11.23 mm|16.15 mm|
||RMS降到0.002 m/s的帧|未达到|第23帧|第17帧|
|S3 treble标准态240帧|末帧与关键形态RMS|0.1233 mm|**27.06 mm**|59.21 mm|
||末帧面积比|1.000|0.9456|1.0344|
||真自交 末／最大|0／0|**3／6**|0／0|
||首个λ>20|无|idle第55帧|无|
|S4 treble放空600帧|面积÷A_defl 首／末|1.00379|**0.9177／0.8778**|1.0044／1.0078|
||与放空关键形态RMS 首／末|0.0981 mm|**1.664／2.458 mm**|0.0923／0.1819 mm|
||包围框|85.68×96.97 mm|83.71×89.18 mm|85.87×97.38 mm|
||真自交 末／最大|0／0|0／0|0／0|
||末帧形变速度RMS|3.4e-07 m/s|2.66e-07 m/s|1.3e-08 m/s|
|S5 再充气480帧|面积恢复比|1.000|0.9460|1.0325|
||末帧与关键形态RMS|0.1233 mm|**26.24 mm**|83.67 mm|
||全程最大λ|17.775|38.63|6.613|
||真自交 末／最大|0／17|3／12|0／0|
|S6 抓取0.3 m|跟随误差峰值|19.38 mm|274.51 mm|288.96 mm|
||质心实际位移|234.51 mm|34.29 mm|14.63 mm|
||抓取力峰值|0.1117 N|5.602 N|5.937 N|

成本（每子步，中位／p99）：S3 legacy 167.6／181.5 µs，strict 5808／8472 µs，best 2866／9230 µs；S4 legacy 258.3／275.1 µs，strict 8852／11223 µs，best 2273／3863 µs。S3的strict比第一轮便宜（5808对6555 µs，外层3.00对2.00但每外层更快），S4的strict贵37%（8852对6456 µs，外层6.00对4.19）。横档项与喉道份额加进来之后行数变多，单外层更贵，但收敛前停下来的位置不同，总账两个场景方向相反。

### 7.4 第二轮说明什么（实测与推测分开）

**实测**：

- **按压终于有内陷了**。第一轮5 N按下去反而外鼓（-1.48 mm），第二轮5／14／20 N分别内陷14.91／16.20／17.63 mm，面积比回到1.00附近（第一轮整只球涨1.5%到2.0%）。方向对了。
- **但局部性没有改善，反而更差**：对侧位移占内陷0.465到0.539，legacy是0.022到0.031，U1静态是0.429到0.446。也就是说按下去的深度有了，远端跟着动的比例反而上升。任务包的正向门是小于10%，**红**。
- **treble标准态好了一倍但没到位**：与关键形态的刚体对齐RMS从59.21 mm降到27.06 mm，代价是出现3到6对真自交、有边λ冲到20以上（第55帧）。
- **放空态变坏**：S4的面积÷A_defl从1.0078掉到0.8778，与放空关键形态的RMS从0.18 mm涨到2.46 mm，包围框从85.87×97.38 mm缩到83.71×89.18 mm，即放空球被环向项额外收紧了约12%的面积。它仍然静得住（末帧形变速度RMS 2.66e-07 m/s）、全程零自交，没有被撑成硬壳，但「与放空关键形态一致」这一条退步了一个数量级。U3a README第7项在静态上报的是环向项没有把放空球撑硬，本轨在动态上量到的是反方向的一点收紧。
- **再充气好了三倍**：末帧与关键形态RMS从83.67 mm降到26.24 mm，面积恢复比0.946。代价是全程最大λ 38.63（legacy 17.78、第一轮6.61）与3到12对真自交。
- **抓取仍然不跟手**：质心走34.29 mm（第一轮14.63 mm，legacy 234.51 mm）。

**推测**（未单独做数值实验）：

- S4收紧12%的方向与横档项的`lambda_h <= 1`时为0这条设计有关：放空态多数横档应当落在`lambda_h < 1`一侧不出力，实测收紧说明有一部分横档在放空形态上仍算出`lambda_h > 1`（静息宽度`w0 = w_std/lambda_std`是按标准态反推的，放空形态的宽度分布与它不是同一族）。要确认得逐横档统计放空态的`lambda_h`分布，本轨没做。
- 对侧比例上升与「内陷终于出现」大概率是同一件事的两面：环向项把整环连成一个更硬的整体，压下去的载荷更容易沿环传到对面。这与U1接续点第4条（长波长形态刚度不足）不是同一个机制，需要U3c那条中轴参考环向能量来判。

### 7.5 第一轮与第二轮的接续

第二轮的原始数据在`runs2/`（`legacy-*.csv`、`unified-*.csv`、`unified-best-*.csv`与三份summary），第一轮原样留在`runs/`。两轮用的是同一个探针二进制口径与同一批命令，只差合并的提交。

## 8. 老的第5项接续说明（第一轮写的，已由第7节执行）

第一轮收尾时分支`worktree-agent-aed456a7c59210e6d`的HEAD还是`7dbe1a2`；写完第一轮之后它推进到`fe2cd8b`，第7节已经按下面这套命令执行过一次。再有新提交时照样跑：

```bash
cd /private/tmp/balloon-u3/integration
git merge --no-ff worktree-agent-aed456a7c59210e6d
swift build --scratch-path .build-agent-u3b
python3 scripts/dev/amalgamate.py --harness scripts/dev/unified_main.swift -o <tmp>/unified.swift
swiftc -O <tmp>/unified.swift -o <tmp>/unified
<tmp>/unified --solver unified --out runs2 --summary-out runs2/unified-strict-summary.json
<tmp>/unified --solver unified --commit bestIterate --out runs2 --summary-out runs2/unified-best-summary.json
# legacy逐位不变要重跑一遍：U3a允许对SoftBalloon.swift做一处纯新增（prepareBending的targetAreas参数）
<tmp>/harness A B C D E --time > runs2/swift-reference-run.json   # 两个md5必须仍是5f3d8137…与bdcf5a12…
```

本轨的`runs/`原样保留，第二份写`runs2/`，两份并列。

## 9. 未做与接续点

1. **零收敛这件事本轨没有解决，也不该由本轨解决**。两轮加起来23040个子步、`converged`为真0个。残差第一轮停在1.4 N（treble放空）到1e+06 N（round按压）、第二轮4.4 N到4.7e+05 N，门是9.0e-08到1.45e-05 N。第4节列了三个可疑方向，按任务包纪律只记录。在模型（U3a的环向项）与求解器（内层质量）两头都没动之前，unified不可能在产品子步长下判绿。
2. **S4与S5的正向读数打了折扣**：S4提交率第一轮7.3%、第二轮5.7%，「稳」里有很大一部分是求解器没动它。真正能回答「放空态解对了没有」的读数要等收敛之后再取一次。
2b. **第二轮的S4收紧12%没有查到底**：只量到面积÷A_defl掉到0.8778、与放空关键形态RMS涨到2.46 mm，没有逐横档统计放空态的`lambda_h`分布来确认是哪一批横档在出力。最小接续：在`UnifiedHoopEnergy`上加一次只读统计（放空关键形态下`lambda_h > 1`的横档数、宽度与位置），不改能量。
3. **抓取的口径差没有拉齐**：legacy把抓取合力按质量分摊到全部顶点、还过形变刹车与力上限，unified只在锚点上加一条有限刚度能量行。S6的两列不是同一个量，本轨只如实记数，没有改任何一边。
4. **摩擦、球间行、窗口SDF、贴住、橡皮筋**在unified下仍然没有对应的行（U2 README第5节的清单），单球六场景里它们是空的。
5. **`maxFeasibleStep`仍是落点判据**，不是连续时间CCD；第5.1节的回退让它在折叠态下退化成只有逐环符号保护。接触阶段必须换成真CCD。
6. **多球**：driver从候选里反推球下标，只在单球成立。
