# 工作树实验源码与条件提炼（2026-11-15）

本清单记录实际可定位的源码、参数、结果与边界，供主agent提炼去重源码/小配置，原大raw不要求保留。历史路径在退役后应映射到实际提取池；HEAD仅标识已提交版本，dirty文件需另提取。报告的未核条件不得补猜。

依据：H1 `data/investigations/external-agent-handover-20261030/external-agent-progress-20261030/LOCAL-CONTINUATION-20261031.md`、工作树审计`../worktrees-review.md`、各条列出的实际报告及`../codex-carrier-git-review.md`。

## h1-newwin-20261030（b78b8eaf）

方法：新窗口触发退避。
条件：普通层首次出现的窗口、阈值0.30、flag默认ON；539→1800无触发对照及A4/76 appear单元。
观察：无触发逐帧相同；p80保留13拒绝，dragcorner 951停；已存在移动窗口未覆盖。
适用边界：仅排除该静态新窗实现对已有移动窗的直接覆盖；真实App未知。

最小源码/配置/报告提取：
- `data/worktrees/h1-newwin-20261030/Sources/BalloonCore/PhysicsWorld.swift`
- `data/worktrees/h1-newwin-20261030/Sources/BalloonCore/RetreatStateMachine.swift`
- `data/test-data/untracked/h1-continuation-20261030/eval-newwin/newwin.patch`
- `data/test-data/untracked/h1-continuation-20261030/eval-newwin/README.md`

## h1-rollback-20261030（86ee90e47）

方法：拒绝后事务回滚/退避。
条件：539→1800，A1 p80/抓取/sweep，无头App；transactionalFrames默认false。
观察：无拒绝流flag开关相同；注入回滚通过；A4八球3次非正面积拒绝，普通App开启状态未证实。
适用边界：不能仅凭夹具排除默认App不能回滚；preflight不进入拒绝计数。

最小源码/配置/报告提取：
- `data/worktrees/h1-rollback-20261030/Sources/BalloonCore/PhysicsWorld.swift`
- `data/worktrees/h1-rollback-20261030/Sources/BalloonCore/SoftBalloon.swift`
- `data/worktrees/h1-rollback-20261030/Sources/BalloonSpace/R141OwnedAppRuntime.swift`
- `data/test-data/untracked/h1-continuation-20261030/eval-txn/rollback.patch`
- `data/test-data/untracked/h1-continuation-20261030/eval-txn/README.md`

## h1-zerostep-20261030（a060b238）

方法：gate1零步与自接触。
条件：sweep0.3、接触边界0.1–2mm。
观察：gate1局部修复使原拒绝转为持续gate2零步冻结；pin只消除舍入级接触，真实自交保留且有回归。
适用边界：排除单独采用该gate1修复解决sweep0.3；Newton仅NumPy重放。

最小源码/配置/报告提取：
- `data/worktrees/h1-zerostep-20261030/Sources/BalloonCore/ContactSolver.swift`
- `data/worktrees/h1-zerostep-20261030/Sources/BalloonCore/PhysicsWorld.swift`
- `data/test-data/untracked/h1-continuation-20261030/eval-zerostep/zero-step.patch`
- `data/test-data/untracked/h1-continuation-20261030/eval-zerostep/README.md`

## liquid-product-loop-20261028（56ea988e）

方法：同tick湿态异步发布、并行湿态和面积梯度。
条件：1/60固定步、隐藏产品循环，6体，pending上限3；核心和App身份见专项报告。
观察：异步378步58.1784模拟Hz；并行湿态317步48.974Hz低于对照58.307Hz；面积梯度378步58.307Hz。
适用边界：仅可在相同架构和负载下排除该并行组合的明显收益；真实可见帧率与手感未知。

最小源码/配置/报告提取：
- `data/build-evidence/liquid-product-loop-20261028/ASYNC-WET-PUBLICATION.md`
- `data/build-evidence/liquid-product-loop-20261028/WET-PAIR-APP.md`
- `data/build-evidence/liquid-product-loop-20261028/AREA-GRADIENT-APP.md`
- `data/worktrees/liquid-product-loop-20261028/Sources/BalloonSpace/R141OwnedAppRuntime.swift`
- `data/worktrees/liquid-product-loop-20261028/Sources/BalloonCore/PhysicsWorld.swift`

## liquid-slow-step-20261029（823e1e6b）

方法：接触跳段与慢步诊断。
条件：BALLOON_SLOW_STEP_SUMMARY=1，隐藏12.5s、固定1/60、600步。
观察：48.131模拟Hz、48.810离屏唯一GPUHz；诊断负载开销未测。
适用边界：排除直接把该诊断窗口当产品FPS；具体跳段实现各提交依据另保存。

最小源码/配置/报告提取：
- `data/test-data/untracked/liquid-slow-step-app-20261029/SUMMARY.json`
- `data/worktrees/liquid-slow-step-20261029/Sources/BalloonCore/ContactSolver.swift`
- `data/worktrees/liquid-slow-step-20261029/Sources/BalloonCore/PhysicsWorld.swift`

## svg-next-native-20261028（9f621436）

方法：SVG本机创作及恢复。
条件：自定义形状、窗口障碍、候选1.5.12及冻结输入。
观察：已有构建和保存恢复记录；交互路径仍需另查对应报告。
适用边界：无法仅靠构建判定用户实际操作与手感。

最小源码/配置/报告提取：
- `data/worktrees/svg-next-native-20261028/packaging/liquid/build-profile.json`
- `data/worktrees/svg-next-native-20261028/packaging/liquid/runtime-seed/recorded-obstacles.json`
- `data/investigations/external-agent-handover-20261030/external-agent-progress-20261030/PROGRESS.md`

## edr-msaa-coverage（ca4145d7）

方法：EDR 4×MSAA覆盖口径。
条件：macOS26.5.1、Swift6.3.3 debug；冻结七形状、不透明金属alpha、SDR/EDR。
观察：heart 1.6846px/1.6876px，七形状相差0.002–0.003px；强制1×红检失败。
适用边界：排除将旧水晶alpha阈值CV当覆盖质量分叉；只适用于此素材和离屏测量。

最小源码/配置/报告提取：
- `~/.codex/worktrees/__deprecated/edr-msaa-coverage/BalloonSpace/Sources/BalloonSpace/BalloonRenderer.swift`
- `~/.codex/worktrees/__deprecated/edr-msaa-coverage/BalloonSpace/Tests/BalloonSpaceTests/EDRMSAACoverageTests.swift`
- `~/.codex/worktrees/__deprecated/edr-msaa-coverage/BalloonSpace/data/investigations/edr-msaa-coverage/README.md`

## v2-c2g-ccd-opt-2026-09-27（d222128d）

方法：流式CCD宽相候选。
条件：Swift6 -O，Accelerate单线程，1.5s，depth3，诊断关；W48 400随机和2000非有限。
观察：161帧全部通过但单次CPU 16.492s对14.898s，wall 18.20s对16.47s，候选拒用。
适用边界：仅在该设置下无实测提速，单次计时噪声未分离。

最小源码/配置/报告提取：
- `~/.codex/worktrees/__deprecated/v2-c2g-ccd-opt-2026-09-27/BalloonSpace/Sources/BalloonWorld2/Kernel.swift`
- `~/.codex/worktrees/__deprecated/v2-c2g-ccd-opt-2026-09-27/BalloonSpace/data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/math/c2g-ccd-stream-rejected/streaming-ccd.diff`
- `~/.codex/worktrees/__deprecated/v2-c2g-ccd-opt-2026-09-27/BalloonSpace/data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/math/c2g-ccd-stream-rejected/README.md`

## q71-world2-port-2026-09-27（e8dc3a683195）

方法：Test Q71 World2 local-fill timing port。
条件：真实notes局部地图；40档、全局柔软度0旁路、NaN及越界控制；需先推进0.5s全局过渡。
观察：短门1/1通过；固定场景未登记局部地图、覆盖命令未映射。
适用边界：排除将短门视为滑块已接入产品；出生与恢复语义仍待接线。

最小源码/配置/报告提取：
- `~/.codex/worktrees/__deprecated/q71-world2-port-2026-09-27/BalloonSpace/Sources/BalloonWorld2/WorldLocalFill.swift`
- `~/.codex/worktrees/__deprecated/q71-world2-port-2026-09-27/BalloonSpace/Tests/BalloonWorld2Tests/Q71World2NeckSoftnessTests.swift`
- `~/.codex/worktrees/__deprecated/q71-world2-port-2026-09-27/BalloonSpace/data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/Q71-WORLD2-PORT.md`
- `~/.codex/worktrees/__deprecated/q71-world2-port-2026-09-27/BalloonSpace/phase3-product-integration-2026-09-27/README.md`

## q82-gate-prep（ba4e8e242d25）

方法：test: compare Q82 triangle fill delta metrics。
条件：notes瘪态真实World，P3LF_Q82_DIAGNOSTICS=1，最多120段0.5s，44区域。
观察：120/120段通过；三角delta 0.021545，旧顶点delta 0.084687；面积残差接近零。
适用边界：三角与顶点delta定义不同，不能直接套用旧0.02门；完整新诊断及2秒静置未跑。

最小源码/配置/报告提取：
- `~/.codex/worktrees/__deprecated/q82-gate-prep/BalloonSpace/Tests/BalloonWorld2Tests/WorldLocalFillIntegrationTests.swift`
- `~/.codex/worktrees/__deprecated/q82-gate-prep/BalloonSpace/data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/Q82-GATE-PREP.md`

## v2-p3c2-integration-2026-09-27（bec9afc7252e）

方法：Record product bridge Q79 selector mirror。
条件：Q79球窗权重相加选择器，W16/W25/N7a/N7b/N7c及定向变异。
观察：短门5/5、变异1/1检出；产品桥镜像7/7、包级1/1。
适用边界：零范数无排名；App正常循环仍1.x，动态及长红控待验。

最小源码/配置/报告提取：
- `~/.codex/worktrees/__deprecated/v2-p3c2-integration-2026-09-27/BalloonSpace/docs/handoff/claude-v2-progress-2026-09-23.md`

## world2-g-app-experiment（ab3c33556c19）

方法：接通2.x全局柔软度设置。
条件：World2FixedScene映射PhysicsSettings.softness，有限0–100；零及50柔软度。
观察：短门2/2；零柔软度逐点漂移低于1.1mm，50可形变。
适用边界：Q71逐球覆盖仍拒绝；真实App、JSON存档和全部形状未验。

最小源码/配置/报告提取：
- `~/.codex/worktrees/__deprecated/world2-g-app-experiment/BalloonSpace/Sources/BalloonWorld2/World2FixedScene.swift`
- `~/.codex/worktrees/__deprecated/world2-g-app-experiment/BalloonSpace/Sources/BalloonWorld2/World2ProductProbe.swift`
- `~/.codex/worktrees/__deprecated/world2-g-app-experiment/BalloonSpace/Tests/BalloonWorld2Tests/FixedSceneFrameTests.swift`
- `~/.codex/worktrees/__deprecated/world2-g-app-experiment/BalloonSpace/data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/README.md`
- `~/.codex/worktrees/__deprecated/world2-g-app-experiment/BalloonSpace/docs/handoff/claude-v2-progress-2026-09-23.md`

## oct03/recovered-native（0adb97c0ddd4）

方法：chore: ignore and untrack deprecated paths。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：2026-10-03 UTC。10:40云文件系统重置使尚未上传的原e0a722c0d836e004f40317d7fedc1b07f6f12215候选与279968字节packet遗失。本次在恢复的03a6715c358b7ae5cd6b8c4f54513b4a3403062b组合基线上完成同一实现的恢复和重新验证，不新增物理或native功能。 这恢复了review后的完整膜packet等值检查、canonical Double相态权威、15项原测试及亚像素薄膜/干隙边界，并非只近似重写实现。9000字节early-source backup先于长验证封存、逐字节解包复核，随后已保存到Library并读回核验。该早期包中的「未重新测试」是备份当时状态，不能当作最终结果。 实际完整BalloonCore Release构建成功（Swift 6.4.0、Swift 5语言模式、2路编译，101.98秒）。所有346个Core XCTest方法用8路独立进程、BALLOON_SLOW_TESTS=1执行：343通过、2失败、1跳过、0错误/未分类。34个新增诊断/事务/render/Swift形状接线方法全部通过，原喷流15方法及2个nozzle recoil方法通过。不是full-Core全绿。 两个失败与未改9e9428f的同夹具相同，完整断言文本及数值一致，测试未改弱： 精确接口恢复输入：Library`libfile_bdc1857d8e38819182ff6ff6d540b7b6`，version0，263204字节，SHA256=`1ad286acc38912ae354c328104fe07c6e929756cde7e1b91db479663cbcdee17`。两包实际通过当前Library流程下载到Mac并核验，未使用云端workspace_path、浏览器或文本补丁。 原4个`NativeCompleteMesh*.swift`逐字节保留，完整旧适配器补丁SHA256仍为`d941e11aebaa9a0f8f992c757cbf59eed924a0eea7c23045fe92cd692915de0f`。`BalloonRenderer.swift`与`BalloonMeshBuffers.swift`和已审阅9e9428f逐字节相同，原生Vertex40字节、Uniforms880字节。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/recovered-native/candidate/docs/investigations/canonical-liquid-publication-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/recovered-native/candidate/docs/investigations/v1-composed-integration-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/recovered-native/candidate/docs/investigations/native-complete-mesh-phase-20261003/REPORT.md`

## oct03/analytic-minimum-native（e08a219f04f7）

方法：Verify analytic q9 sample optics and trace minimum Core costs。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：基线4abc215d453839caa979f8fc46a4ecf5704eb781，隔离分支native/q9-analytic-minimum-20261004。一个真实接受half[0,0.0005]的起点、中点、终点，在实际native采样点计算解析距离/法向及非线性材料着色，通过原SDR≤1LSB和HDR逐通道1e-3×max(1,|参考|)门。产品连续光学准入保持关闭。当前仍是已有q9九坐标机械后端，云H32/C1及新五坐标后端未接入App。 显式诊断契约q9-reference-polygon-analytic-native-sample-v1使用现有闭合参考多边形的最近线段距离。每个原始材料三角形使用已接受world位置给出的仿射变形，Double预计算逆转置矩阵；解析参考距离梯度通过该矩阵转到world，沿用既有scale与regularization。原2226顶点、3526面不细分，UV/lambda/shape仍使用既有原面PWL材料值。此路径避开细长三角形上的距离插值求梯度及节点平均，不靠顶点着色后的颜色细分。 隔离分支native/gpu-scene-20261004基于da04c8fd79838c564ae3803536664a8ab953ecc7，base tree48b751c2bb2e03094da145532746bd085b03fbb6。只修改隔离BalloonSpace renderer模块及诊断脚本；Core/World2/MeshKit、物理网格、原接受half轨迹、用户存档/设置、安装App及实时仓库均未修改。没有启用默认选项或集成云H32/C1。实时仓库HEAD74262c55adc76cdf6784121e9a0f834c40e51fee，原git status字节SHA256 bce92b32ee6aea54232f1f6a77fa496c6fbaa62fd767026d3e0116fefc3ca493保持相同。原22,205,024字节0a1-to-0cba合并包及85,832字节0cba-to-da04增量保留。 每个SceneScratch slot增加独占coverage scratch：候选count/scan/scatter/list、裁剪atlas、fault buffer及一块坐标buffer。不同body的CPU坐标写入独立切片，直到该帧command完成都不覆盖；GPU atlas/list按encoder顺序复用。精确屏幕坐标仍无舍入地转换为Int64，原45位例子扩展为动态共同小数位，超过51位或整数范围时拒绝。tile从2开始，必要时扩大以把两级scan限制在65536tiles；实际512x512和384x256测试使用既定范围。全候选计数及exact128 fallback保留，不用早退隐藏重叠。每帧scratch全部纳入原maximumScratchBytes预算，资源池最多3帧；默认预留2^21个UInt32候选indices。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/Sources/BalloonCore/NotesFiniteMapCarrier.swift`
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/Sources/BalloonCore/NotesFiniteMapCarrierSession.swift`
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/Sources/BalloonCore/NotesFiniteMapMaterialProvider.swift`
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/Sources/BalloonCore/NotesFiniteMapSource.swift`
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/Sources/BalloonCore/NotesNativeMinimumCostTrace.swift`
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/scripts/native-scene/Q9AnalyticSample.metal`
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/scripts/native-scene/Q9AnalyticSampleProbe.swift`
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/scripts/native-scene/Q9MinimumCoreProbe.swift`
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/docs/investigations/native-q9-analytic-minimum-20261004/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/analytic-minimum-native/candidate/docs/investigations/native-gpu-scene-20261004/REPORT.txt`

## oct03/analytic-native（4954a690db2e）

方法：Combine native pixel diagnostics and q9 intake evidence。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：合并在独立performance-native/candidate、分支native/notes-optical-cpu-20261003进行。三个精确输入分别为5ea7aa55b1230bce6840a523aab2e500b7bad1cc、c47098bb5af4637f65422ec9a05062bae5c91f58、4f27a095c25f4d993b0d6a50b213ade5585cdf5d，合并节点162ef0efa8753d82550214ad078864b9d044185a。先合入前两项才下载第三项，三个输入的文件长度、SHA256、包内清单及Git bundle前置均通过。原本机视觉、场景和性能提交保留，不整体覆盖source树。 原云源码在Swift6.3.3首次Release构建有类型检查超时：NotesFiniteMapFlow的长SIMD RK表达式、NotesFiniteMapCarrier的reference boundary weight闭包。拆分带State/Vector2/Double类型的中间值，保留系数、原括号和左结合加减顺序。完整BalloonSpace Release产品构建通过（120.23s），未运行App。保持现有C++17、-fno-fast-math及-ffp-contract=off；原q7代码、默认路径和App配置未改。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/analytic-native/candidate/docs/investigations/native-q9-platform-20261003/REPORT.md`

## oct03/analytic-native/query-baseline（b79639900378）

方法：压缩q9力学零填充临时场并验证逐位等价。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：当前仅定位提交标题及源码；该树未定位到可用结果摘要。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/analytic-native/query-baseline/Sources/BalloonCore/NotesFiniteMapMaterialProvider.swift`
- `~/Documents/Codex/2026-10-03/task/analytic-native/query-baseline/Tests/BalloonCoreTests/NotesFiniteMapCompactMechanicsTests.swift`

## oct03/binding-strategy-native（29a78be058a4）

方法：chore: ignore and untrack deprecated paths。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：基线4abc215d453839caa979f8fc46a4ecf5704eb781，隔离分支native/q9-analytic-minimum-20261004。一个真实接受half[0,0.0005]的起点、中点、终点，在实际native采样点计算解析距离/法向及非线性材料着色，通过原SDR≤1LSB和HDR逐通道1e-3×max(1,|参考|)门。产品连续光学准入保持关闭。当前仍是已有q9九坐标机械后端，云H32/C1及新五坐标后端未接入App。 显式诊断契约q9-reference-polygon-analytic-native-sample-v1使用现有闭合参考多边形的最近线段距离。每个原始材料三角形使用已接受world位置给出的仿射变形，Double预计算逆转置矩阵；解析参考距离梯度通过该矩阵转到world，沿用既有scale与regularization。原2226顶点、3526面不细分，UV/lambda/shape仍使用既有原面PWL材料值。此路径避开细长三角形上的距离插值求梯度及节点平均，不靠顶点着色后的颜色细分。 The minimum reference-polygon analytic optical field is now integrated into the actual owned nine-coordinate Scene producer, sealed binding, coverage compute and material draw in this isolated source checkout. A short real accepted trajectory passes the original colour gates. One explicit numerical strategy reduces repeated full-mesh geometry work and passes the minimum interaction, source, recovery and finite conservation comparisons. Neither change is enabled by default or installed into the user's application. No new reduced five-coordinate cloud backend is installed. Base commit: `e08a219f04f7f26a87100facffb44fcd910ff31d`. Branch: `native/q9-binding-strategy-20261004`. Checkout: `~/Documents/Codex/2026-10-03/task/binding-strategy-native/candidate`. The final exact commit, tree, archive digest and independent restore receipt are recorded in the sibling `final-delivery-state.json` and archive `evidence/commit-receipt.json`. Evidence was completed on 2026-10-04, after the original 2026-10-03 online window; no claim of pre-07:05 saving is made. 基线2a94287ec81d2d7a1b6e824166012ff4e0629643，隔离分支native/q9-rootcause-20261004。连续候选保持未准入；生产Sources/Tests无变更，用户App和设置不动，默认不开启，上传暂停。未安装新五坐标或云H32/C1后端。 一个真实Core请求推进0.001秒、保留3帧，只分析首个接受half[0,0.0005]。两个实现分别在0、0.00025、0.0005秒使用完全相同的world数组、源geometry、localOrigin与材料权重；重复渲染同一packet的HDR误差为0。显示时间单独记录，派生packet的metadata仍锚定half终点0.0005秒，shader不从此metadata读取动画时间；它尚无生产连续显示binding。不存在两实现比较错时刻的证据。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/binding-strategy-native/candidate/docs/investigations/native-q9-analytic-minimum-20261004/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/binding-strategy-native/candidate/docs/investigations/native-q9-binding-strategy-20261004/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/binding-strategy-native/candidate/docs/investigations/native-q9-rootcause-20261004/REPORT.md`

## oct03/bounded-runtime-native（e3fb0aac1de6）

方法：Add isolated resumable native preparation and separate physical events from raster motion。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：Base commit:f04fb434f9fbbfa72bd35ccd0191c9982e1b956a. Worktree:`bounded-runtime-native/candidate`, branch:`native/q9-bounded-runtime-20261004`. The final exact commit/tree are in the delivery receipt. Actual final verification took place2026-10-04UTC, after the originally quoted online window. There is no claim of a pre-07:05 completion. The new five-coordinate cloud candidate and A/B/C/D/MAX-neck assets are still pending integration. A constrained Hermite evaluation was also made within the accepted normal-history half interval[0.008333333333333333,0.012500000000000001]s. Both positions and endpoint velocities come from the same accepted states and native physical equation. Five sampled points differ from the admitted linear display by at most4.437093217722954e-6m; the whole cubic's convex control bound on that displacement is5.916402770549062e-6m. Four straight chords through those samples pass the existing geometry admission, with minimum material-area lower bound4.690491847171155e-8. Those four certificates do not certify the complete curved trajectory. The native admission API currently certifies straight chords, so this curve is an evaluation only and is never published. No stock, state or time outside the accepted interval is interpolated.。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/bounded-runtime-native/candidate/Sources/BalloonCore/NotesFiniteMapCarrierSession.swift`
- `~/Documents/Codex/2026-10-03/task/bounded-runtime-native/candidate/Sources/BalloonSpace/NativeFiniteMapSceneSession.swift`
- `~/Documents/Codex/2026-10-03/task/bounded-runtime-native/candidate/scripts/native-scene/Q9BoundedProbe.swift`
- `~/Documents/Codex/2026-10-03/task/bounded-runtime-native/candidate/docs/investigations/native-q9-bounded-runtime-20261004/REPORT.md`

## oct03/continuity-runtime-native（f04fb434f9fb）

方法：Audit native global joins and add isolated serial scheduling boundary。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：The measured normal/grab/near-D combination is frozen in `FROZEN-COMBINATION.md`, with its exact finite states and policies. This increment adds a source-bound accepted-history dispatcher and one serial worker in an isolated CLI harness. It runs a genuine 31ms normal, strong grab, hold, release, relaxation and existing-policy recovery sequence. Seven actual requests retain20accepted halves with zero rejected trials. Source positions and endpoint images agree at all19internal/request joins. The current linear display is nevertheless not globally C1: the largest velocity jump is0.0886175m/s at release. The candidate remains unsuitable for interactive product enablement. Base`fab6696fb69aef15c7596a88803ead92711b4b7b`;branch`native/q9-continuity-runtime-20261004`;checkout`~/Documents/Codex/2026-10-03/task/continuity-runtime-native/candidate`. Final commit, tree, archive hashes and fresh restore evidence are in sibling`final-delivery-state.json`. This increment adds only two CLI probes and two investigation documents. It links the unchanged9116Core/App objects, with `analyticAcceptedGeometryV1`,10µm actual Core tolerance, unchanged physical/numerical equations and full accepted-half/chord/work/stock admissions. No App installation or activation, production default, asset, fixture, test or package change occurs. The cloud reduced five-coordinate backend and A/B/C/D/MAX neck variants remain separate and unmerged.。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/continuity-runtime-native/candidate/scripts/native-scene/Q9CoverageJumpProbe.swift`
- `~/Documents/Codex/2026-10-03/task/continuity-runtime-native/candidate/scripts/native-scene/Q9RuntimeContinuityProbe.swift`
- `~/Documents/Codex/2026-10-03/task/continuity-runtime-native/candidate/docs/investigations/native-q9-continuity-runtime-20261004/REPORT.md`

## oct03/continuous-scene-native（2a94287ec81d）

方法：Add isolated q9 continuous optics admission and cadence evidence。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：隔离分支native/gpu-scene-20261004基于da04c8fd79838c564ae3803536664a8ab953ecc7，base tree48b751c2bb2e03094da145532746bd085b03fbb6。只修改隔离BalloonSpace renderer模块及诊断脚本；Core/World2/MeshKit、物理网格、原接受half轨迹、用户存档/设置、安装App及实时仓库均未修改。没有启用默认选项或集成云H32/C1。实时仓库HEAD74262c55adc76cdf6784121e9a0f834c40e51fee，原git status字节SHA256 bce92b32ee6aea54232f1f6a77fa496c6fbaa62fd767026d3e0116fefc3ca493保持相同。原22,205,024字节0a1-to-0cba合并包及85,832字节0cba-to-da04增量保留。 每个SceneScratch slot增加独占coverage scratch：候选count/scan/scatter/list、裁剪atlas、fault buffer及一块坐标buffer。不同body的CPU坐标写入独立切片，直到该帧command完成都不覆盖；GPU atlas/list按encoder顺序复用。精确屏幕坐标仍无舍入地转换为Int64，原45位例子扩展为动态共同小数位，超过51位或整数范围时拒绝。tile从2开始，必要时扩大以把两级scan限制在65536tiles；实际512x512和384x256测试使用既定范围。全候选计数及exact128 fallback保留，不用早退隐藏重叠。每帧scratch全部纳入原maximumScratchBytes预算，资源池最多3帧；默认预留2^21个UInt32候选indices。 基线86c9786a25d37927c4d4cadbc7cde516f29f7c3a，隔离分支native/q9-continuous-scene-20261004。仅新增两份独立CLI验证脚本；Core、World2、MeshKit、生产渲染源码和Tests字节不变。所有选项仍默认关闭，用户App未启动、安装或修改，上传暂停。设备Apple M5、arm64、Swift6.3.3。云H32/C1或新五坐标后端未安装，本次是已有q9真实Core路径的显示派生验证。 连续候选拒绝准入。132项真实接受区间的边界/中点屏幕收敛检查，0项通过。SDR最大差47LSB，HDR最大绝对差0.184814453。标准为SDR最大1LSB，HDR每通道绝对/相对1e-3，未放宽误差预算。0.01m与0.005m采样不收敛已经足以拒绝；更细场也不是解析光学真值，不能以两者一致反推完全准入。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/continuous-scene-native/candidate/scripts/native-scene/Q9ContinuousPlan.swift`
- `~/Documents/Codex/2026-10-03/task/continuous-scene-native/candidate/scripts/native-scene/Q9ContinuousProbe.swift`
- `~/Documents/Codex/2026-10-03/task/continuous-scene-native/candidate/docs/investigations/native-gpu-scene-20261004/REPORT.txt`
- `~/Documents/Codex/2026-10-03/task/continuous-scene-native/candidate/docs/investigations/native-q9-continuous-scene-20261004/REPORT.md`

## oct03/coverage-native（0cba04e043da）

方法：Add native single-coverage reference and independent material checks。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：失败输入为已保存的q7光学适配half：epoch native-notes-dry-D357C2D4-E693-43B0-81AF-A64146767D97、revision5、ordinal2、time0.005000000000000001。另一个既有已接受half为revision6、ordinal2、time0.006000000000000002；本轮不是重新求解物理。mesh为94762个40字节顶点、188112个三角形、564336个UInt32索引，原880字节uniform。新包附真实vertex/index/uniform输入及安全原子捕获的vertex clip，既有大MRT留本机。 覆盖/helper与sample语义 ONE+ONE颜色attachment计数来自最终存储的MRT贡献，不是device atomic。Apple官方Helper Threads规则明确其无输出；不能用helper invocation解释本轮7处3/5贡献。仍须限定到捕获管线：新增MRT、front_facing/sample_mask输入、flat字段和vertex副作用均可能改变编译/调度。 参考https://developer.apple.com/library/archive/documentation/Miscellaneous/Conceptual/MetalProgrammingGuide/WhatsNewiniOS10tvOS10andOSX1012/WhatsNewiniOS10tvOS10andOSX1012.html，Fragment Functions/MSAA/Helper Threads。 隔离工作树native/robust-coverage-20261004基于c581ffc3cb0e5b8500c46353443daacde456aa44。合并增量从已交付0a1b4a3d4ef87bfaea21081a788cffc870ed13aa开始，同时保留c581失败源码/报告/输入证据。生产Sources、物理网格、完整已接受half轨迹、默认开关、用户App/存档/设置均未改变；原始c581的3,655,416字节包及SHA256c0344cbe43602a18ad44ca118e155da1f344937960a2737cdf1829674250877e保持原样。 本次选择稳健覆盖参考路径。原物理网格1980顶点/3061 painted面；原显示计划94762顶点/188112三角形。CPU以实际提交Float坐标/uniform独立Double投影、经误差过滤的既有orient2d精确符号谓词和top-left边界规则为每个设备sample寻找唯一原显示面。重复归属直接拒绝，未按朝向丢弃。三项谓词自测均触发精确fallback；实际fixture不需fallback。GPU只画一个全屏面，每个sample读取面序号/Float重心坐标，调用未改算术的原顶点材料公式，仿射插值全部18材料字段，再调用完整原片元公式。保留既有shader自身规则，没有新增normal clamp、backface cull、颜色容差、材质开关或生产API。linear-gather仍是独立控制；此原型不将它称覆盖修复。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/coverage-native/candidate/scripts/native-pixel-diagnostic/NativeCoverageAtlas.swift`
- `~/Documents/Codex/2026-10-03/task/coverage-native/candidate/scripts/native-pixel-diagnostic/NativePixelFailureProbe.swift`
- `~/Documents/Codex/2026-10-03/task/coverage-native/candidate/scripts/native-pixel-diagnostic/analyze_coverage_atlas.py`
- `~/Documents/Codex/2026-10-03/task/coverage-native/candidate/scripts/native-pixel-diagnostic/build_coverage_probe.py`
- `~/Documents/Codex/2026-10-03/task/coverage-native/candidate/scripts/native-pixel-diagnostic/plot_coverage_comparison.py`
- `~/Documents/Codex/2026-10-03/task/coverage-native/candidate/docs/investigations/native-raster-20261004/REPORT.txt`
- `~/Documents/Codex/2026-10-03/task/coverage-native/candidate/docs/investigations/native-coverage-20261004/REPORT.txt`

## oct03/difficult-request-native（247ee016b2dc）

方法：Measure original difficult grab with bounded frozen search and attributable native costs。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：本轮在隔离分支`native/q9-difficult-budget-20261004`对同一真实困难请求完成一组串行原生对照。基点为`eeb53597bd57463e6716831bb2cd17c9c392814f`，此前冻结切线实验来自`e3fb0aac1de6d714af966e27ab4a8d50ce7a3431`。原请求完整Core、九帧光学与Scene准备从500.849ms降到326.040ms，实测1.536倍；最长不可中断安全单元从59.909ms降到33.078ms。这仍不满足交互延迟准入，不能由前一轻量抓取例推出10倍总提速。 直接读取先前正常历史的16.667ms检查点，保持九坐标材料历史、气体、姿态、动量、源状态及时间。仅在显式选择新搜索策略时改写`modelIdentity`和`sourceSchedule.routingIdentity`两项身份，逆向归一后整个检查点完全相等；模型验证再次核对相同provider、kernel、质量与转动惯量。抓取顶点150、刚度100N/m、目标位移25/-12µm、持续8.333ms、softness50、加速度0/-0.3、源`.none`，初始数值步长仍为0.001870415671088211s。相机、样式、九帧完整光学和绑定预算与原495ms探针相同。基线物理publication与原金本逐值相等，规范JSON指纹为`a6c418ca6bad4363effdcd3c6d56aeb21d83ee5f489b45cca10108234cfcc780`。计时边界包含完整准备与路径绑定，排除输入构建、证据IO、提交及随后真实释放事件。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/difficult-request-native/candidate/Sources/BalloonCore/NotesFiniteMapCarrier.swift`
- `~/Documents/Codex/2026-10-03/task/difficult-request-native/candidate/Sources/BalloonCore/NotesFiniteMapCarrierSession.swift`
- `~/Documents/Codex/2026-10-03/task/difficult-request-native/candidate/Sources/BalloonCore/NotesNativeMinimumCostTrace.swift`
- `~/Documents/Codex/2026-10-03/task/difficult-request-native/candidate/scripts/native-scene/Q9DifficultRequestProbe.swift`
- `~/Documents/Codex/2026-10-03/task/difficult-request-native/candidate/docs/investigations/native-q9-difficult-budget-20261004/REPORT.md`

## oct03/dispatch-native（fab6696fb69a）

方法：Evaluate current-state tangent error seed without changing q9 physics。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：Base`9d3bdcdc65ef1eeaa95dc5785f94a08c994457d8`;branch`native/q9-dispatch-20261004`;checkout`~/Documents/Codex/2026-10-03/task/dispatch-native/candidate`. Final exact commit/tree are in sibling`final-delivery-state.json`. Only the new probe and this report change; Core/App/defaults/assets/tests remain byte-unchanged. The exact existing analyticAcceptedGeometryV1 Core binary is reused. No App installation or product operation is introduced. The single request offered9ordered creates (the8dependency packages plus32KB9d3bdcdc source-only package),then a replacement of index`libfile_d02b766105b48191817fc15f113949a7` guarded by expected version0. Total source bytes40132696. The current three official helpers were fetched unchanged into a new private directory. Helper exit1,zero result bytes,error`hosted apps tools/list request failed: TLS`. Thus no upload preparation or index replacement was reached. Per-item records in`data/library-batch-receipt.json` mark all9files unsent and index replacement not reached, with zero new success IDs. There is no ambiguous finalized item to retry or duplicate. The original index snapshot is preserved under`__deprecated/library-index-v0` and its identity/version remain retained on the local edited file.。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/dispatch-native/candidate/scripts/native-scene/Q9DispatchProbe.swift`
- `~/Documents/Codex/2026-10-03/task/dispatch-native/candidate/docs/investigations/native-q9-dispatch-20261004/REPORT.md`

## oct03/endpoint-native（de2a4e1b9f14）

方法：Record native endpoint verification and isolate full-material raster stability probes。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：源码与范围 云端最终端点修复9ceca456143bd51c0b4e97c9154472765ef0c70c已完整合并到原生4954a690db2eb038aff589f36743cd830a2151a6，合并提交7fc5082542f2c14167083eef6e250049d486e862，树3dc3817fdcf742b5a913daca41c106c4aa025727。接入包148976字节、SHA25673d825ce127dc9cbca21229e7d3b6dc93f84d3bde34d906430ed2003ec453933；32项清单、bundle最终SHA和独立patch最终树均核对一致。前三次Library授权传输失败，随后已提供的精确附件ID授权下载成功，Library身份已写回本地。 Apple验证 新增固定owner7项、free owner2项端点XCTest共9项通过，41.055秒。直接受影响的既有固定/free owner各3项，共6项通过，4.757秒。Core-only harness的全部生产源码逐字节匹配上述隔离原生树。App Release产品构建通过，125.66秒、jobs2、编译但未运行或安装。未重复之前53/57项analytic总套件或5031048位默认结果基线。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/endpoint-native/candidate/scripts/native-pixel-diagnostic/NativeNewFrameEndToEndProbe.swift`
- `~/Documents/Codex/2026-10-03/task/endpoint-native/candidate/scripts/native-pixel-diagnostic/NativePixelFailureProbe.swift`
- `~/Documents/Codex/2026-10-03/task/endpoint-native/candidate/docs/investigations/native-endpoint-pixel-20261003/REPORT.txt`

## oct03/gpu-coverage-native（da04c8fd7983）

方法：Probe exact GPU tiled coverage and isolate native color conversion。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：失败输入为已保存的q7光学适配half：epoch native-notes-dry-D357C2D4-E693-43B0-81AF-A64146767D97、revision5、ordinal2、time0.005000000000000001。另一个既有已接受half为revision6、ordinal2、time0.006000000000000002；本轮不是重新求解物理。mesh为94762个40字节顶点、188112个三角形、564336个UInt32索引，原880字节uniform。新包附真实vertex/index/uniform输入及安全原子捕获的vertex clip，既有大MRT留本机。 覆盖/helper与sample语义 ONE+ONE颜色attachment计数来自最终存储的MRT贡献，不是device atomic。Apple官方Helper Threads规则明确其无输出；不能用helper invocation解释本轮7处3/5贡献。仍须限定到捕获管线：新增MRT、front_facing/sample_mask输入、flat字段和vertex副作用均可能改变编译/调度。 参考https://developer.apple.com/library/archive/documentation/Miscellaneous/Conceptual/MetalProgrammingGuide/WhatsNewiniOS10tvOS10andOSX1012/WhatsNewiniOS10tvOS10andOSX1012.html，Fragment Functions/MSAA/Helper Threads。 隔离分支 native/gpu-coverage-20261004，基于 CPU 参考提交 0cba04e043da45e1ebadb69d86ecc54c121d6346（tree 987429f3c24f118525c1ef98ae5d24cf31a65f3f）。生产 Sources 与基线完全相同，仅增加独立诊断脚本及报告，并把原 coverageSource 生成器从 private 改为模块内部可用。没有修改物理网格、完整已接受 half 轨迹、材料坐标、默认选项、用户 App、存档或设置；云 H32/C1 没有进入安装应用。实时仓库仍是 ~/Documents/Dev/BalloonSpace，HEAD 74262c55adc76cdf6784121e9a0f834c40e51fee，git status 原始字节 SHA256 bce92b32ee6aea54232f1f6a77fa496c6fbaa62fd767026d3e0116fefc3ca493，全部保留。 直接重放 0cba 已捕获的 revision5/ordinal2/time0.005000000000000001 和 revision6/ordinal2/time0.006000000000000002，未重新求解或抽短轨迹。原物理网格 1980 顶点/3061 painted 面；显示输入 94762 顶点、188112 三角形，VertexIn stride40，实际 uniform 880 字节。所有原 source indices、UV、boundary、lambda、normal references 保留。仅构建空间候选表，不改变显示拓扑或剔除三角形。 隔离工作树native/robust-coverage-20261004基于c581ffc3cb0e5b8500c46353443daacde456aa44。合并增量从已交付0a1b4a3d4ef87bfaea21081a788cffc870ed13aa开始，同时保留c581失败源码/报告/输入证据。生产Sources、物理网格、完整已接受half轨迹、默认开关、用户App/存档/设置均未改变；原始c581的3,655,416字节包及SHA256c0344cbe43602a18ad44ca118e155da1f344937960a2737cdf1829674250877e保持原样。 本次选择稳健覆盖参考路径。原物理网格1980顶点/3061 painted面；原显示计划94762顶点/188112三角形。CPU以实际提交Float坐标/uniform独立Double投影、经误差过滤的既有orient2d精确符号谓词和top-left边界规则为每个设备sample寻找唯一原显示面。重复归属直接拒绝，未按朝向丢弃。三项谓词自测均触发精确fallback；实际fixture不需fallback。GPU只画一个全屏面，每个sample读取面序号/Float重心坐标，调用未改算术的原顶点材料公式，仿射插值全部18材料字段，再调用完整原片元公式。保留既有shader自身规则，没有新增normal clamp、backface cull、颜色容差、材质开关或生产API。linear-gather仍是独立控制；此原型不将它称覆盖修复。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/NativeColorReplayProbe.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/NativeCoverageAtlas.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/NativeGPUTileProbe.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/NativeGPUTileRender.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/analyze_color_replay.py`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/analyze_gpu_interpolation.py`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/build_gpu_coverage_probe.py`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/color_replay_control.metal`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/gpu_tile_coverage.metal`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/scripts/native-pixel-diagnostic/prepare_color_replay.py`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/docs/investigations/native-raster-20261004/REPORT.txt`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/docs/investigations/native-gpu-coverage-20261004/REPORT.txt`
- `~/Documents/Codex/2026-10-03/task/gpu-coverage-native/candidate/docs/investigations/native-coverage-20261004/REPORT.txt`

## oct03/gpu-scene-native（f4625c03669c）

方法：Integrate opt-in GPU coverage with Scene leases and verify q9 display contract。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：隔离分支native/gpu-scene-20261004基于da04c8fd79838c564ae3803536664a8ab953ecc7，base tree48b751c2bb2e03094da145532746bd085b03fbb6。只修改隔离BalloonSpace renderer模块及诊断脚本；Core/World2/MeshKit、物理网格、原接受half轨迹、用户存档/设置、安装App及实时仓库均未修改。没有启用默认选项或集成云H32/C1。实时仓库HEAD74262c55adc76cdf6784121e9a0f834c40e51fee，原git status字节SHA256 bce92b32ee6aea54232f1f6a77fa496c6fbaa62fd767026d3e0116fefc3ca493保持相同。原22,205,024字节0a1-to-0cba合并包及85,832字节0cba-to-da04增量保留。 每个SceneScratch slot增加独占coverage scratch：候选count/scan/scatter/list、裁剪atlas、fault buffer及一块坐标buffer。不同body的CPU坐标写入独立切片，直到该帧command完成都不覆盖；GPU atlas/list按encoder顺序复用。精确屏幕坐标仍无舍入地转换为Int64，原45位例子扩展为动态共同小数位，超过51位或整数范围时拒绝。tile从2开始，必要时扩大以把两级scan限制在65536tiles；实际512x512和384x256测试使用既定范围。全候选计数及exact128 fallback保留，不用早退隐藏重叠。每帧scratch全部纳入原maximumScratchBytes预算，资源池最多3帧；默认预留2^21个UInt32候选indices。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/Sources/BalloonSpace/NativeCanonicalCoverage.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/Sources/BalloonSpace/NativeCanonicalPhaseAdapter.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/Sources/BalloonSpace/NativeCanonicalScene.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/Sources/BalloonSpace/NativeCompleteMeshMetalUpload.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/Sources/BalloonSpace/NativeFiniteMapOpticalMapping.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/scripts/native-scene/NativeCoverageSceneProbe.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/scripts/native-scene/NativeCoverageSceneReference.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/scripts/native-scene/NativeCoverageSceneSmoke.swift`
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/scripts/native-scene/build_coverage_scene.py`
- `~/Documents/Codex/2026-10-03/task/gpu-scene-native/candidate/docs/investigations/native-gpu-scene-20261004/REPORT.txt`

## oct03/optical-native（01e1e7ec1a33）

方法：chore: ignore and untrack deprecated paths。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：2026-10-03 UTC。10:40云文件系统重置使尚未上传的原e0a722c0d836e004f40317d7fedc1b07f6f12215候选与279968字节packet遗失。本次在恢复的03a6715c358b7ae5cd6b8c4f54513b4a3403062b组合基线上完成同一实现的恢复和重新验证，不新增物理或native功能。 这恢复了review后的完整膜packet等值检查、canonical Double相态权威、15项原测试及亚像素薄膜/干隙边界，并非只近似重写实现。9000字节early-source backup先于长验证封存、逐字节解包复核，随后已保存到Library并读回核验。该早期包中的「未重新测试」是备份当时状态，不能当作最终结果。 实际完整BalloonCore Release构建成功（Swift 6.4.0、Swift 5语言模式、2路编译，101.98秒）。所有346个Core XCTest方法用8路独立进程、BALLOON_SLOW_TESTS=1执行：343通过、2失败、1跳过、0错误/未分类。34个新增诊断/事务/render/Swift形状接线方法全部通过，原喷流15方法及2个nozzle recoil方法通过。不是full-Core全绿。 两个失败与未改9e9428f的同夹具相同，完整断言文本及数值一致，测试未改弱： 本阶段在49a0af5dc7fb0939a0558da8347cf0de318e213c上新增隔离原生候选。主仓库仍是74262c55adc76cdf6784121e9a0f834c40e51fee。没有启动、安装或改写用户应用，没有读写用户存档或设置，也没有在AppDelegate/PhysicsWorld中默认创建或启用新后端。 * UV沿用原生材料参考语义：固定N参考包围盒内u=(x-minX)/width、v=1-(y-minY)/height，形变、刚体运动和相机移动不改UV。 * boundaryDistance是N参考点到完整绘制边界的最近欧氏距离，按1980图的最大内部点距离归一化。897个真实边界点的值必然为0，1083个内部点均大于0。 * 标准lambda取已批准资产chamber/throat的lambdaStd，共享角保留chamber值；新增点按冻结材料行及内部配方插值。每帧再乘sqrt(当前相邻绘制三角形面积总和/N参考面积总和)，限制在[1,asset.lambdaMax]。这是显式面积代理，不是旧区域周长法，也不宣称等于真实局部双轴材料拉伸。 * regionShape由相邻绘制面积在当前模型D/N/M的对数面积参考间分段标定，三个参考恰为0/1/2。它连续，N处不宣称一阶导数连续；现有Metal不读取这个字段。 * 边界法线由当前真实轮廓相邻边的外法向平均得到；内部法线由固定参考距离场在当前真实三角形上的面积加权梯度得到。归一化使用固定参考最大梯度的1%作为光学平滑尺度，避免零梯度附近方向突然放大。该数值是新显示规则，不改变物理公差或准入。初始1e-6比例的候选未通过连续性响应界，失败日志保留；修正规则通过。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/optical-native/candidate/docs/investigations/canonical-liquid-publication-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/optical-native/candidate/docs/investigations/v1-composed-integration-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/optical-native/candidate/docs/investigations/native-notes-optical-20261003/REPORT.md`

## oct03/optical-scene-native（86c9786a25d3）

方法：Bind q9 production vertex optics to owned Scene commits and reuse immutable upload admission。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：隔离分支native/q9-optics-scene-20261004基于f4625c03669cd6651c512da282d1d5d6f4a634c8。默认GPU路径和新的Scene上传准入复用均关闭，不注册App或PhysicsWorld。Core、World2、MeshKit及Tests源码未改变。用户仓库HEAD74262c55adc76cdf6784121e9a0f834c40e51fee及原脏工作树、安装App、存档与设置保持原状。云H32/C1五坐标候选未接入。上传暂停，本轮不调用Library、Chrome或网络。 NativeFiniteMapOpticalContract是独立生产实现，不调用NativeFiniteMapOpticalMapping诊断实现。契约包含完整2226点、3526 painted面、3524 fluid面及2226个source reference。UV与boundary distance固定在真实q9参考chart；D/N/M incident-area、world gradient和normal在真实q9拓扑计算。正式实现按各顶点的稳定incident-face顺序gather，诊断实现逐面scatter；两者对完整两份3帧轨迹的120,204个Float字段逐位相同。批准资产的1980点lambda校准及246份冻结q9 recipe权重是明确的校准来源，不能称为q7几何替代。完整model/map/calibration/reference身份写入独立catalog。normal regularization沿用既有1%规则，未增加normal clamp。每个attribute的Double到Float误差拒绝阈值为1e-6×max(1,abs(value))；位置绝对误差为1e-6m；显示投影逐点对照Core Double位置并执行view的像素误差预算。 隔离分支native/gpu-scene-20261004基于da04c8fd79838c564ae3803536664a8ab953ecc7，base tree48b751c2bb2e03094da145532746bd085b03fbb6。只修改隔离BalloonSpace renderer模块及诊断脚本；Core/World2/MeshKit、物理网格、原接受half轨迹、用户存档/设置、安装App及实时仓库均未修改。没有启用默认选项或集成云H32/C1。实时仓库HEAD74262c55adc76cdf6784121e9a0f834c40e51fee，原git status字节SHA256 bce92b32ee6aea54232f1f6a77fa496c6fbaa62fd767026d3e0116fefc3ca493保持相同。原22,205,024字节0a1-to-0cba合并包及85,832字节0cba-to-da04增量保留。 每个SceneScratch slot增加独占coverage scratch：候选count/scan/scatter/list、裁剪atlas、fault buffer及一块坐标buffer。不同body的CPU坐标写入独立切片，直到该帧command完成都不覆盖；GPU atlas/list按encoder顺序复用。精确屏幕坐标仍无舍入地转换为Int64，原45位例子扩展为动态共同小数位，超过51位或整数范围时拒绝。tile从2开始，必要时扩大以把两级scan限制在65536tiles；实际512x512和384x256测试使用既定范围。全候选计数及exact128 fallback保留，不用早退隐藏重叠。每帧scratch全部纳入原maximumScratchBytes预算，资源池最多3帧；默认预留2^21个UInt32候选indices。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/Sources/BalloonSpace/NativeCanonicalCoverage.swift`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/Sources/BalloonSpace/NativeCanonicalPhaseAdapter.swift`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/Sources/BalloonSpace/NativeCanonicalScene.swift`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/Sources/BalloonSpace/NativeFiniteMapOpticalContract.swift`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/Sources/BalloonSpace/NativeFiniteMapSceneSession.swift`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/Sources/BalloonSpace/NativeGPUStageProfile.swift`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/Sources/BalloonSpace/NativeNotesOpticalMapping.swift`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/scripts/native-scene/NativeCoverageSceneProbe.swift`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/scripts/native-scene/NativeFiniteMapSceneChecks.swift`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/scripts/native-scene/build_coverage_scene.py`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/docs/investigations/native-q9-optical-scene-20261004/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/optical-scene-native/candidate/docs/investigations/native-gpu-scene-20261004/REPORT.txt`

## oct03/performance-native（3a850e3c196f）

方法：chore: ignore and untrack deprecated paths。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：合并在独立performance-native/candidate、分支native/notes-optical-cpu-20261003进行。三个精确输入分别为5ea7aa55b1230bce6840a523aab2e500b7bad1cc、c47098bb5af4637f65422ec9a05062bae5c91f58、4f27a095c25f4d993b0d6a50b213ade5585cdf5d，合并节点162ef0efa8753d82550214ad078864b9d044185a。先合入前两项才下载第三项，三个输入的文件长度、SHA256、包内清单及Git bundle前置均通过。原本机视觉、场景和性能提交保留，不整体覆盖source树。 原云源码在Swift6.3.3首次Release构建有类型检查超时：NotesFiniteMapFlow的长SIMD RK表达式、NotesFiniteMapCarrier的reference boundary weight闭包。拆分带State/Vector2/Double类型的中间值，保留系数、原括号和左结合加减顺序。完整BalloonSpace Release产品构建通过（120.23s），未运行App。保持现有C++17、-fno-fast-math及-ffp-contract=off；原q7代码、默认路径和App配置未改。 2026-10-03 UTC。10:40云文件系统重置使尚未上传的原e0a722c0d836e004f40317d7fedc1b07f6f12215候选与279968字节packet遗失。本次在恢复的03a6715c358b7ae5cd6b8c4f54513b4a3403062b组合基线上完成同一实现的恢复和重新验证，不新增物理或native功能。 这恢复了review后的完整膜packet等值检查、canonical Double相态权威、15项原测试及亚像素薄膜/干隙边界，并非只近似重写实现。9000字节early-source backup先于长验证封存、逐字节解包复核，随后已保存到Library并读回核验。该早期包中的「未重新测试」是备份当时状态，不能当作最终结果。 实际完整BalloonCore Release构建成功（Swift 6.4.0、Swift 5语言模式、2路编译，101.98秒）。所有346个Core XCTest方法用8路独立进程、BALLOON_SLOW_TESTS=1执行：343通过、2失败、1跳过、0错误/未分类。34个新增诊断/事务/render/Swift形状接线方法全部通过，原喷流15方法及2个nozzle recoil方法通过。不是full-Core全绿。 两个失败与未改9e9428f的同夹具相同，完整断言文本及数值一致，测试未改弱：。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/performance-native/candidate/docs/investigations/native-q9-platform-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/performance-native/candidate/docs/investigations/canonical-liquid-publication-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/performance-native/candidate/docs/investigations/v1-composed-integration-20261003/REPORT.md`

## oct03/pixel-diagnostic（bb8afa76e7da）

方法：Diagnose exact native half-step pixels and add explicit sample material interpolation。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：The strict pixel gate remains **failed**. No color tolerance has been approved or derived from the0.125px positional gate. All new options remain default false. The source recovery package for native727 was independently restored and saved as libfile_35f4fab20e608191b5d7b4a2a6a80930 v0,2708724bytes,SHA256b666f1f1a8599e8923528fc62ce6df6a1b7547093a64d4ab5b379c727df8066b. The scene route and an independent single-pass route reuse the same complete mesh and uniform draw. The direct route has no scene pool, reallocation or revision cache. Old-shader1280 submissions across scene/direct,HDR/SDR,1/4 samples and process ordering show sporadic4x variation on both routes.1x remains exact. Some4x differences happen after first use, so a cold-only claim is unsupported. 合并在独立performance-native/candidate、分支native/notes-optical-cpu-20261003进行。三个精确输入分别为5ea7aa55b1230bce6840a523aab2e500b7bad1cc、c47098bb5af4637f65422ec9a05062bae5c91f58、4f27a095c25f4d993b0d6a50b213ade5585cdf5d，合并节点162ef0efa8753d82550214ad078864b9d044185a。先合入前两项才下载第三项，三个输入的文件长度、SHA256、包内清单及Git bundle前置均通过。原本机视觉、场景和性能提交保留，不整体覆盖source树。 原云源码在Swift6.3.3首次Release构建有类型检查超时：NotesFiniteMapFlow的长SIMD RK表达式、NotesFiniteMapCarrier的reference boundary weight闭包。拆分带State/Vector2/Double类型的中间值，保留系数、原括号和左结合加减顺序。完整BalloonSpace Release产品构建通过（120.23s），未运行App。保持现有C++17、-fno-fast-math及-ffp-contract=off；原q7代码、默认路径和App配置未改。 基线来自隔离源码67a84fd272c88c8f07d40862a74d24b80464c201，仪表基线c14a9661d5eb93c2738d0fac89667a388435a41a。Mac M5/arm64/Swift6.3.3/SDK26.5；独立Mach-O入口只做离屏Metal，不启动App。未更改现场仓库、存档、设置、已安装App或默认后端。 CPU主耗时是同一个不可变显示网格的重复Data拷贝、比较和SHA256。单体一次旧编码包含9次完整网格审核，36份Data拷贝/36次SHA，约54.5MB审核流量。实验让四个MTLBuffer私有且无可写别名，初始化时仍审核全部真实Metal字节，新对象从不按revision命中；只有显式reuseReadOnlyAdmission=true可以复用该对象的审核结论。默认false，默认仍每帧完整审核。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/pixel-diagnostic/candidate/Sources/BalloonSpace/NativeCanonicalLiquidRenderer.swift`
- `~/Documents/Codex/2026-10-03/task/pixel-diagnostic/candidate/Sources/BalloonSpace/NativeCanonicalScene.swift`
- `~/Documents/Codex/2026-10-03/task/pixel-diagnostic/candidate/scripts/native-performance/NativeNotesAdmissionProbe.swift`
- `~/Documents/Codex/2026-10-03/task/pixel-diagnostic/candidate/scripts/native-pixel-diagnostic/NativePixelFailureProbe.swift`
- `~/Documents/Codex/2026-10-03/task/pixel-diagnostic/candidate/scripts/native-pixel-diagnostic/analyze_attribute_envelopes.py`
- `~/Documents/Codex/2026-10-03/task/pixel-diagnostic/candidate/docs/investigations/native-notes-pixel-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/pixel-diagnostic/candidate/docs/investigations/native-q9-platform-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/pixel-diagnostic/candidate/docs/investigations/native-notes-performance-20261003/REPORT.md`

## oct03/pixel-stability（4954a690db2e）

方法：Combine native pixel diagnostics and q9 intake evidence。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：The strict pixel gate remains **failed**. No color tolerance has been approved or derived from the0.125px positional gate. All new options remain default false. The source recovery package for native727 was independently restored and saved as libfile_35f4fab20e608191b5d7b4a2a6a80930 v0,2708724bytes,SHA256b666f1f1a8599e8923528fc62ce6df6a1b7547093a64d4ab5b379c727df8066b. The scene route and an independent single-pass route reuse the same complete mesh and uniform draw. The direct route has no scene pool, reallocation or revision cache. Old-shader1280 submissions across scene/direct,HDR/SDR,1/4 samples and process ordering show sporadic4x variation on both routes.1x remains exact. Some4x differences happen after first use, so a cold-only claim is unsupported.。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/pixel-stability/candidate/docs/investigations/native-notes-pixel-20261003/REPORT.md`

## oct03/raster-native（c581ffc3cb0e）

方法：Record native MSAA coverage and buffer-preserving submission controls。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：失败输入为已保存的q7光学适配half：epoch native-notes-dry-D357C2D4-E693-43B0-81AF-A64146767D97、revision5、ordinal2、time0.005000000000000001。另一个既有已接受half为revision6、ordinal2、time0.006000000000000002；本轮不是重新求解物理。mesh为94762个40字节顶点、188112个三角形、564336个UInt32索引，原880字节uniform。新包附真实vertex/index/uniform输入及安全原子捕获的vertex clip，既有大MRT留本机。 覆盖/helper与sample语义 ONE+ONE颜色attachment计数来自最终存储的MRT贡献，不是device atomic。Apple官方Helper Threads规则明确其无输出；不能用helper invocation解释本轮7处3/5贡献。仍须限定到捕获管线：新增MRT、front_facing/sample_mask输入、flat字段和vertex副作用均可能改变编译/调度。 参考https://developer.apple.com/library/archive/documentation/Miscellaneous/Conceptual/MetalProgrammingGuide/WhatsNewiniOS10tvOS10andOSX1012/WhatsNewiniOS10tvOS10andOSX1012.html，Fragment Functions/MSAA/Helper Threads。 源码与范围 云端最终端点修复9ceca456143bd51c0b4e97c9154472765ef0c70c已完整合并到原生4954a690db2eb038aff589f36743cd830a2151a6，合并提交7fc5082542f2c14167083eef6e250049d486e862，树3dc3817fdcf742b5a913daca41c106c4aa025727。接入包148976字节、SHA25673d825ce127dc9cbca21229e7d3b6dc93f84d3bde34d906430ed2003ec453933；32项清单、bundle最终SHA和独立patch最终树均核对一致。前三次Library授权传输失败，随后已提供的精确附件ID授权下载成功，Library身份已写回本地。 Apple验证 新增固定owner7项、free owner2项端点XCTest共9项通过，41.055秒。直接受影响的既有固定/free owner各3项，共6项通过，4.757秒。Core-only harness的全部生产源码逐字节匹配上述隔离原生树。App Release产品构建通过，125.66秒、jobs2、编译但未运行或安装。未重复之前53/57项analytic总套件或5031048位默认结果基线。 q9默认关闭的有界恢复选项：Apple限定验证，2026-10-04 UTC 精确云源码9ceca456143bd51c0b4e97c9154472765ef0c70c到5027205150c0fca9237b5a4f42f5df131d04e57b，目标树44566d1ec848e01732766e551f76ba7ec577f430。输入60508字节、SHA256af2cac84b3ef3bc5156e508f8c31970dceab82b38fc890cb73425480c2c589a2、Library libfile_440aa6820d3481919b1920ff33b9de5a v0。9项清单及独立patch树均一致。未下载云端73.9MB完整证据。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/raster-native/candidate/scripts/native-pixel-diagnostic/NativePixelFailureProbe.swift`
- `~/Documents/Codex/2026-10-03/task/raster-native/candidate/scripts/native-pixel-diagnostic/NativeRasterControls.swift`
- `~/Documents/Codex/2026-10-03/task/raster-native/candidate/scripts/native-pixel-diagnostic/analyze_raster_controls.py`
- `~/Documents/Codex/2026-10-03/task/raster-native/candidate/scripts/native-pixel-diagnostic/plot_raster_fold.py`
- `~/Documents/Codex/2026-10-03/task/raster-native/candidate/scripts/native-pixel-diagnostic/raster_quantization_oracle.py`
- `~/Documents/Codex/2026-10-03/task/raster-native/candidate/docs/investigations/native-raster-20261004/REPORT.txt`
- `~/Documents/Codex/2026-10-03/task/raster-native/candidate/docs/investigations/native-endpoint-pixel-20261003/REPORT.txt`
- `~/Documents/Codex/2026-10-03/task/raster-native/candidate/docs/investigations/native-bounded-recovery-20261004/REPORT.txt`

## oct03/recovery-native（0a1b4a3d4ef8）

方法：Record Apple default-off recovery policy validation and bounded cost-loss comparison。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：q9默认关闭的有界恢复选项：Apple限定验证，2026-10-04 UTC 精确云源码9ceca456143bd51c0b4e97c9154472765ef0c70c到5027205150c0fca9237b5a4f42f5df131d04e57b，目标树44566d1ec848e01732766e551f76ba7ec577f430。输入60508字节、SHA256af2cac84b3ef3bc5156e508f8c31970dceab82b38fc890cb73425480c2c589a2、Library libfile_440aa6820d3481919b1920ff33b9de5a v0。9项清单及独立patch树均一致。未下载云端73.9MB完整证据。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/recovery-native/candidate/docs/investigations/native-bounded-recovery-20261004/REPORT.txt`

## oct03/rootcause-native（4abc215d4538）

方法：Diagnose q9 spatial optics error and bound recovery caller clock。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：基线2a94287ec81d2d7a1b6e824166012ff4e0629643，隔离分支native/q9-rootcause-20261004。连续候选保持未准入；生产Sources/Tests无变更，用户App和设置不动，默认不开启，上传暂停。未安装新五坐标或云H32/C1后端。 一个真实Core请求推进0.001秒、保留3帧，只分析首个接受half[0,0.0005]。两个实现分别在0、0.00025、0.0005秒使用完全相同的world数组、源geometry、localOrigin与材料权重；重复渲染同一packet的HDR误差为0。显示时间单独记录，派生packet的metadata仍锚定half终点0.0005秒，shader不从此metadata读取动画时间；它尚无生产连续显示binding。不存在两实现比较错时刻的证据。 隔离分支native/gpu-scene-20261004基于da04c8fd79838c564ae3803536664a8ab953ecc7，base tree48b751c2bb2e03094da145532746bd085b03fbb6。只修改隔离BalloonSpace renderer模块及诊断脚本；Core/World2/MeshKit、物理网格、原接受half轨迹、用户存档/设置、安装App及实时仓库均未修改。没有启用默认选项或集成云H32/C1。实时仓库HEAD74262c55adc76cdf6784121e9a0f834c40e51fee，原git status字节SHA256 bce92b32ee6aea54232f1f6a77fa496c6fbaa62fd767026d3e0116fefc3ca493保持相同。原22,205,024字节0a1-to-0cba合并包及85,832字节0cba-to-da04增量保留。 每个SceneScratch slot增加独占coverage scratch：候选count/scan/scatter/list、裁剪atlas、fault buffer及一块坐标buffer。不同body的CPU坐标写入独立切片，直到该帧command完成都不覆盖；GPU atlas/list按encoder顺序复用。精确屏幕坐标仍无舍入地转换为Int64，原45位例子扩展为动态共同小数位，超过51位或整数范围时拒绝。tile从2开始，必要时扩大以把两级scan限制在65536tiles；实际512x512和384x256测试使用既定范围。全候选计数及exact128 fallback保留，不用早退隐藏重叠。每帧scratch全部纳入原maximumScratchBytes预算，资源池最多3帧；默认预留2^21个UInt32候选indices。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/rootcause-native/candidate/scripts/native-scene/Q9ContinuousProbe.swift`
- `~/Documents/Codex/2026-10-03/task/rootcause-native/candidate/scripts/native-scene/Q9RootCauseProbe.swift`
- `~/Documents/Codex/2026-10-03/task/rootcause-native/candidate/docs/investigations/native-q9-rootcause-20261004/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/rootcause-native/candidate/docs/investigations/native-gpu-scene-20261004/REPORT.txt`

## oct03/step-budget-native（9d3bdcdc65ef）

方法：Measure request-scale adaptive cap with unchanged q9 physics gates。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：Base: `9116d3128ddc05c8667dca260b0f216ee7d8bb7a`. Branch: `native/q9-step-budget-20261004`. Checkout: `~/Documents/Codex/2026-10-03/task/step-budget-native/candidate`. Final commit/tree and archive hashes are in sibling `final-delivery-state.json`. Only this report and `scripts/native-scene/Q9StepBudgetProbe.swift` change. All Core/App, assets, fixtures and production settings are byte-unchanged from the base. The probe links the exact same existing Core and App objects; no full build or full120-request suite is repeated. Observed grab physical dissipation changes7.5459785700e-6J to7.5282875137e-6J; target work4.1090418835e-7J to4.1052770836e-7J. Source work stays signed and closely agrees, but exact source inventory across caps is false: final moles differ by-1.0408340856e-16mol,15ULPs of the total0.032978mol stock (relative-3.1561e-15). Added and removed counters differ by-8.32667e-17mol and+2.08167e-17mol. Crucially, each run's exact binary ledger `final-initial-added+removed` is zero, recomputed with rational representations of the saved Double values. This is a step-dependent floating-point source accumulation difference, not an invented loss correction or a bit-equality pass. Source schedule revisions also differ because accepted segment counts differ.。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/step-budget-native/candidate/scripts/native-scene/Q9StepBudgetProbe.swift`
- `~/Documents/Codex/2026-10-03/task/step-budget-native/candidate/docs/investigations/native-q9-step-budget-20261004/REPORT.md`

## oct03/typed-native（473ba627df62）

方法：chore: ignore and untrack deprecated paths。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：2026-10-03 UTC。10:40云文件系统重置使尚未上传的原e0a722c0d836e004f40317d7fedc1b07f6f12215候选与279968字节packet遗失。本次在恢复的03a6715c358b7ae5cd6b8c4f54513b4a3403062b组合基线上完成同一实现的恢复和重新验证，不新增物理或native功能。 这恢复了review后的完整膜packet等值检查、canonical Double相态权威、15项原测试及亚像素薄膜/干隙边界，并非只近似重写实现。9000字节early-source backup先于长验证封存、逐字节解包复核，随后已保存到Library并读回核验。该早期包中的「未重新测试」是备份当时状态，不能当作最终结果。 实际完整BalloonCore Release构建成功（Swift 6.4.0、Swift 5语言模式、2路编译，101.98秒）。所有346个Core XCTest方法用8路独立进程、BALLOON_SLOW_TESTS=1执行：343通过、2失败、1跳过、0错误/未分类。34个新增诊断/事务/render/Swift形状接线方法全部通过，原喷流15方法及2个nozzle recoil方法通过。不是full-Core全绿。 两个失败与未改9e9428f的同夹具相同，完整断言文本及数值一致，测试未改弱： 精确接口恢复输入：Library`libfile_bdc1857d8e38819182ff6ff6d540b7b6`，version0，263204字节，SHA256=`1ad286acc38912ae354c328104fe07c6e929756cde7e1b91db479663cbcdee17`。两包实际通过当前Library流程下载到Mac并核验，未使用云端workspace_path、浏览器或文本补丁。 原4个`NativeCompleteMesh*.swift`逐字节保留，完整旧适配器补丁SHA256仍为`d941e11aebaa9a0f8f992c757cbf59eed924a0eea7c23045fe92cd692915de0f`。`BalloonRenderer.swift`与`BalloonMeshBuffers.swift`和已审阅9e9428f逐字节相同，原生Vertex40字节、Uniforms880字节。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/typed-native/candidate/docs/investigations/canonical-liquid-publication-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/typed-native/candidate/docs/investigations/v1-composed-integration-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/typed-native/candidate/docs/investigations/native-complete-mesh-phase-20261003/REPORT.md`

## oct03/usability-budget-native（eeb53597bd57）

方法：Test opt-in frozen carrier tangent with six-iteration ceiling on short grab release。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：Baseline uses analyticAcceptedGeometryV1. Candidate uses the new explicit analyticFrozenTangentV1:construct one exact analytic search tangent at the starting point of each carrier solve,hold it for subsequent Newton steps,and allow at most six Newton updates. Subsequent residual evaluations still calculate the real source/material/grab equation and adaptive centered grab-point Jacobian integral;only their dense search Hessian is omitted. The initial zero-length material chord has identical quadrature nodes;read-only memoization reuses the identical native kinematics sample while preserving the summation arithmetic. There is no approximation to the accepted force or replacement of the work equation. The source model has a distinct search identity. Each final endpoint is reevaluated with full geometry,then the unchanged residual<2e-10,work,momentum,material/world chain,full/two-half position estimate and both swept-chord admissions must pass. A six-iteration failure is a real numerical refusal and can make the existing adaptive controller halve the step;it does not publish an unconverged result. The original synchronous path and resumable owner API remain in place.。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/usability-budget-native/candidate/Sources/BalloonCore/NotesFiniteMapCarrier.swift`
- `~/Documents/Codex/2026-10-03/task/usability-budget-native/candidate/Sources/BalloonCore/NotesFiniteMapCarrierAnalyticDerivative.swift`
- `~/Documents/Codex/2026-10-03/task/usability-budget-native/candidate/Sources/BalloonCore/NotesFiniteMapDerivativeImplementation.swift`
- `~/Documents/Codex/2026-10-03/task/usability-budget-native/candidate/scripts/native-scene/Q9UsabilityBudgetProbe.swift`
- `~/Documents/Codex/2026-10-03/task/usability-budget-native/candidate/docs/investigations/native-q9-usability-budget-20261004/REPORT.md`

## oct03/visual-native（589fc6924831）

方法：chore: ignore and untrack deprecated paths。
条件：Oct03/04隔离native候选；精确输入/参数见所列报告。
观察：2026-10-03 UTC。10:40云文件系统重置使尚未上传的原e0a722c0d836e004f40317d7fedc1b07f6f12215候选与279968字节packet遗失。本次在恢复的03a6715c358b7ae5cd6b8c4f54513b4a3403062b组合基线上完成同一实现的恢复和重新验证，不新增物理或native功能。 这恢复了review后的完整膜packet等值检查、canonical Double相态权威、15项原测试及亚像素薄膜/干隙边界，并非只近似重写实现。9000字节early-source backup先于长验证封存、逐字节解包复核，随后已保存到Library并读回核验。该早期包中的「未重新测试」是备份当时状态，不能当作最终结果。 实际完整BalloonCore Release构建成功（Swift 6.4.0、Swift 5语言模式、2路编译，101.98秒）。所有346个Core XCTest方法用8路独立进程、BALLOON_SLOW_TESTS=1执行：343通过、2失败、1跳过、0错误/未分类。34个新增诊断/事务/render/Swift形状接线方法全部通过，原喷流15方法及2个nozzle recoil方法通过。不是full-Core全绿。 两个失败与未改9e9428f的同夹具相同，完整断言文本及数值一致，测试未改弱： 本阶段在49a0af5dc7fb0939a0558da8347cf0de318e213c上新增隔离原生候选。主仓库仍是74262c55adc76cdf6784121e9a0f834c40e51fee。没有启动、安装或改写用户应用，没有读写用户存档或设置，也没有在AppDelegate/PhysicsWorld中默认创建或启用新后端。 * UV沿用原生材料参考语义：固定N参考包围盒内u=(x-minX)/width、v=1-(y-minY)/height，形变、刚体运动和相机移动不改UV。 * boundaryDistance是N参考点到完整绘制边界的最近欧氏距离，按1980图的最大内部点距离归一化。897个真实边界点的值必然为0，1083个内部点均大于0。 * 标准lambda取已批准资产chamber/throat的lambdaStd，共享角保留chamber值；新增点按冻结材料行及内部配方插值。每帧再乘sqrt(当前相邻绘制三角形面积总和/N参考面积总和)，限制在[1,asset.lambdaMax]。这是显式面积代理，不是旧区域周长法，也不宣称等于真实局部双轴材料拉伸。 * regionShape由相邻绘制面积在当前模型D/N/M的对数面积参考间分段标定，三个参考恰为0/1/2。它连续，N处不宣称一阶导数连续；现有Metal不读取这个字段。 * 边界法线由当前真实轮廓相邻边的外法向平均得到；内部法线由固定参考距离场在当前真实三角形上的面积加权梯度得到。归一化使用固定参考最大梯度的1%作为光学平滑尺度，避免零梯度附近方向突然放大。该数值是新显示规则，不改变物理公差或准入。初始1e-6比例的候选未通过连续性响应界，失败日志保留；修正规则通过。。
适用边界：仅在所列报告对应输入、backend和配置范围使用；其他形状及产品路径未确认。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/visual-native/candidate/docs/investigations/canonical-liquid-publication-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/visual-native/candidate/docs/investigations/v1-composed-integration-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/visual-native/candidate/docs/investigations/native-notes-optical-20261003/REPORT.md`

## oct03/patch-readback（722596d8161e）

方法：完整网格与规范液体发布、显式覆盖mask。
条件：M5/arm64/Swift6.3.3，base 6dd2cf1，合成液体规范发布夹具，1x/4x及0.125pixel预算。
观察：75项规范液体检查及23次Metal绘制通过；1nm薄膜经显示省略后续发布可推进；夹具不验证真实流体演化。
适用边界：仅验证显式网格与显示消费，真实物理/App及HDR实屏未知。

最小源码/配置/报告提取：
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/Sources/BalloonSpace/NativeCanonicalLiquidRenderer.swift`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/Sources/BalloonSpace/NativeCanonicalPhaseAdapter.swift`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/Sources/BalloonSpace/NativeCompleteMeshAdapter.swift`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/Sources/BalloonSpace/NativeCompleteMeshMetalUpload.swift`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/Sources/BalloonSpace/NativeCompleteMeshPublication.swift`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/Sources/BalloonSpace/NativeCompleteMeshUniforms.swift`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/docs/investigations/native-complete-mesh-phase-20261003/REPORT.md`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/scripts/native-phase/NativeCanonicalPhaseProbe.swift`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/scripts/native-phase/native-shader-source.metal`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/scripts/native-phase/run-stage-verification.sh`
- `~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback/docs/investigations/native-complete-mesh-phase-20261003/REPORT.md`

## 缺口与执行

Oct03各树报告分布不均，未找到报告的条目只记录源码身份和提交标题，具体条件及结论暂缺，不能当作已完成提炼；须在退役前读取其对应历史报告或明确标记无法找回。部分路径来自工作树现状，提取时记录最终池路径与原HEAD/dirty哈希。H1 rollback须提取全部14个dirty源文件或完整patch及相同基底，而非仅表中代表文件；Oct03 pixel-stability另有两个dirty探针，patch-readback有10项未跟踪，均应进入源码池。Git代码历史保留需由主agent落实，旧Oct03对象库及旧归档的存在不能假定。

本轮仅检索与书写报告，未移动、删除、构建、物理测试或恢复。
