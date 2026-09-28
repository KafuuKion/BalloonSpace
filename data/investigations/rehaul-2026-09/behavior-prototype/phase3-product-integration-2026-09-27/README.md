# 2.x产品桥与C2/G、Q80集成检查点（2026-09-27）

2026-09-28 12:28运行已开始，任务标识`Q82-SEED-DETAIL-CYCLE-CONSTRAINTS-20260928`。目的是用当前失败行重跑与`q82-notes-seed-detail-cycle`相同的旧黏性notes 24秒循环，读出放气尾段12条种子约束的归属。构建含commit `1d537b5`的约束摘要，记录提交`3b6a53e`，`P3LF_Q82_CYCLE_TRIANGLE_SEED_RETRY=1`，不打开客观材料阻尼，子步1，形状notes。12:28进度日志已有`Q82_CYCLE_BEGIN`，尚无终点。预计约2小时，依据是同一循环上次失败墙钟6777.025秒。不要打断，不要提交下面三份正在写入的文件。完成后看`Q82_CYCLE_END`或`Q82_CYCLE_FAILED`，失败行应含`seedConstraintSummary=`。结果用任务标识、执行时commit、开始和结束时间识别。一行命令：

`cd ~/Documents/Dev/BalloonSpace && P3LF_Q82_FULL_CYCLE=1 P3LF_Q82_CYCLE_SHAPE=notes P3LF_Q82_CYCLE_SUBSTEPS=1 P3LF_Q82_CYCLE_TRIANGLE_SEED_RETRY=1 P3LF_NECK_ASSETS=~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-neck-chain-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/assets P3LF_Q82_CYCLE_LOG="$PWD/data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/math/q82-notes-seed-detail-constraints-progress.log" P3LF_Q82_CYCLE_VERTEX_LOG="$PWD/data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/math/q82-notes-seed-detail-constraints-vertices.json" CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-q82-seed-constraints-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-q82-seed-constraints-spm swift test --disable-sandbox --jobs 4 --scratch-path /private/tmp/balloon-q82-seed-constraints-20260928 --filter WorldLocalFillIntegrationTests/testQ82ExternalFullCycleWhenRequested > data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/math/q82-notes-seed-detail-constraints-xctest.log 2>&1`

2026-09-28N4盖板重新准入后再按30mm靠近3帧，8/8提交，98.947秒。前两步间隙约46.5mm和4.3mm，窗对保持admitted，接触为空。第3步采样距离约+0.0017mm，接触回到10和20，边进入深度和角落包含为0，没有再次冻结。F4仍为0。原始`math/n4-lid-reapproach30-{progress,xctest}.log`。

2026-09-28Q82旧黏性加已提交起点种子回退的notes完整循环在放气第2359段失败，6777.025秒。`seedTriangleInfeasible`，约束12条，可行比例0.804959，限制三角351，挡板`constraints`。约束非空时回退不会执行，也尚未判断已提交起点是否合法。失败行下一步会写每条约束的归属。短门确认空约束摘要是`none`，原始`math/q82-seed-constraint-summary-short.log`。Q82默认关闭。原始`math/q82-notes-seed-detail-cycle-{progress,xctest}.log`。

2026-09-28N4盖板160mm下压2帧、抬回2帧、原高度再停1帧，5/5提交，126.541秒。第4帧几何已合法（采样距离约+102.4mm，pairBlock为clear）但窗对仍是deferred，因为准入只看段起点。第5帧段起点合法，两窗重新admitted。采样距离约+89.3mm，接触列表为空，只说明没有接触力。F4为0。原始`math/n4-lid-return-settle-{progress,xctest}.log`。抬回4帧的先导见`math/n4-lid-160mm-return2-{progress,xctest}.log`与`math/n4-lid-return-admission-{progress,xctest}.log`。

2026-09-28N4等高双窗单帧141.761mm内压1/1、1610.172秒。内缘间距1.000493mm，窗口不相交。20段提交，额外F1为24，F2冻结岛1，窗口暂缓2，接触为空，采样SDF约-19mm，边进入深度20mm，角落包含各2。Q79和F4为0。正间隙可以触发冻结，这一帧没有连续计数读数。原始`math/n4-aligned-141mm-1frame-{progress,xctest}.log`。

2026-09-28细条夹具默认恢复阈值24下，连续8段冻结计数为1,0,0,0,0,0,0,0，恢复0次。第一段冻结后，后面的成功段清零。盖板真实round第2帧同样是`f2FrozenIslands=1`且帧末`consecutiveFreeze=0`。两条都说明一次冻结之后的成功段会打断24段累计。原始`math/n4-f4-streak-short.log`、`math/n4-lid-freeze-count-{progress,xctest}.log`。

2026-09-28N4盖板冻结后每帧再下移5mm，8帧，10/10提交，121.706秒。只有第2帧有F2和暂缓。缓压帧接触为空，边进入深度停在25mm，质心向上离开。继续下压没有恢复冻结。原始`math/n4-lid-creep5-8frame-{progress,xctest}.log`。

2026-09-28N4盖板在第2帧冻结后原地保持24帧，26/26提交，127.305秒。只有移动的那一帧出现F2和两次窗口暂缓。保持帧接触为空，穿透一度加深到采样距离约-17.9mm、边进入约19mm，末帧又离开盖板。连续冻结没有累到24段，F4为0。两窗始终相距1mm。原始`math/n4-lid-160mm-hold24-{progress,xctest}.log`。

2026-09-28N4盖板160mm/帧3帧1/1、129.770秒。水平缝保持1mm。第2帧`f2FrozenIslands=1`、`windowDeferrals=2`、接触为空，采样SDF约-5.79mm，边进入深度7.23mm和7.38mm，角落包含各3。Q79和F4为0。第3帧窗口继续下移后SDF回到约+5.18mm，冻结没有延续。原始`math/n4-lid-160mm-3frame-{progress,xctest}.log`。

2026-09-28N4盖板80mm/帧3帧1/1、182.189秒。水平缝1mm，未进窗，未触发Q79/F2/F3/F4，质心y到-0.407618m。圆高400.823mm，三帧后盖板离地面仍约185mm。原始`math/n4-lid-80mm-3frame-{progress,xctest}.log`。

2026-09-28N4盖板布局`P3_N4_LAYOUT=lid`，可选`P3_N4_GROUND=1`把地面放在外环最低点下方2mm。两扇窗水平缝1mm，只改变高度。几何短门确认下移0、0.2、0.4m时都不相交。真实round带地面、40mm/帧、2帧，1/1、9.791秒，水平缝保持1mm，未进窗，未触发Q79/F2/F3/F4，质心被向下推约21mm。原始`math/n4-lid-geometry-short.log`、`math/n4-lid-40mm-2frame-{progress,xctest}.log`。

2026-09-28N4等高双窗单帧100mm内压1/1、674.307秒。内缘间距84.522493mm，窗口矩形不相交。14段提交，普通拆分13次，额外F1为12，Q79/F2/F3/F4为0，两边进入深度和角落包含为0，采样距离为正。深压靠拆段完成，不是冻结。原始`math/n4-aligned-100mm-1frame-{progress,xctest}.log`。

2026-09-28Q82合成种子的默认拆段短门1/1、0.782秒。故意把一个内部顶点的单步预测设成材料三角不可行，回退关闭，`World.step`拆1次后`converged`，两段提交，拆段原因`seedTriangleInfeasible`。同一预测在`maxSplitDepth=0`时整步拒绝。原始`math/q82-seed-split-short.log`。完整循环诊断仍按请求的整段调用`advanceSegment`，不把这次拆段当成原步长已经通过。

2026-09-28N4错开布局20mm/帧3帧短门1/1、18.127秒。三帧窗口矩形不相交，边进入深度和角落包含为0，采样距离为正，质心沿x从0.273293m到0.287122m，接触保持10和20，Q79/F2/F3/F4为0。半高错开窗口把球推走，不是持续夹住。等高20mm/帧进度日志最终有4/4提交和`N4_REAL_END`，窗口不相交、未冻结；XCTest输出没有通过行。错开3帧原始`math/n4-stagger-20mm-3frame-{progress,xctest}.log`。

2026-09-28`balloonctl ping`现在带回`powerLevel`、`powerExplanation`、`displayLinkPaused`。这是最近一次节能求值的只读副本。`idle：allQuiet`不暂停显示链路，`frozen：screenLocked`会暂停。`PowerGovernorTests`这两条2/2通过，原始`math/power-ping-explanation-short.log`。未启动App，不能代替实机冻结采样。

2026-09-28N4真实round可选用`P3_N4_LAYOUT=staggered`。上窗和下窗各占半高，中间留1mm竖缝，因此继续内移也不会让两扇窗口的矩形相交；默认`aligned`仍是原先的等高双窗。几何短门确认内移0.16m时等高窗口相交，错开窗口在0.16m与0.20m都不相交。真实round错开布局、6mm/帧、2帧全部提交，测试1.336秒，`windowsIntersect=false`，两边进入深度0、角落包含0，接触从只有窗口10变成10和20，Q79/F2/F3/F4均为0。不能据此称持续受载、F3重接触或24段F4。原始`math/n4-stagger-6mm-2frame-{progress,xctest}.log`。自动入口仍关。

2026-09-28Q82种子诊断短门已通过，尚未重跑真实放气尾段。`testQ82CommittedSeedRetryStartsNewtonFromFeasibleMesh`1/1、0.477秒：默认路径`seedTriangleInfeasible`，`seedConstraints=0`，`seedScale=0.4977122199342696`，`seedTriangle=8`，`seedRetryBlock=disabled`；显式回退路径`converged`且回退1次。失败记录现在带直线可行比例、限制三角和回退挡板，挡板只可能是`disabled`、`noLocalFill`、`groupedSeed`、`constraints`或`committedStartIllegal`。真实notes放气第2359段的旧二进制日志没有这些字段，不能据此判断回退为何没发生。完整循环、账本和画面都未因这次短门改变。原始`math/q82-seed-retry-triangle-detail-short.log`。Q82默认关闭。

2026-09-28Q82显式二次面积求根的跨形状短门已通过：`testQ82QuadraticTriangleAreaRootMatchesReferenceWhenRequested`加载颈部链七形状资产，对均匀区域fill近0、0.5、近1以及一组非均匀状态和低中高目标面积比较原二分与二次面积二分；两路都满足面积包络、相对残差≤1e-12，三角fill和全局平移差≤2e-10。XCTest1/1、15.073秒，原始`math/q82-quadratic-root-equivalence-short.log`。连同首段事件功等价和约6.26倍斜率CPU改善，可作为继续优化的短证据；仍未覆盖真实60段开关开启后的长轨迹或所有夹点组合，默认不开。N4双窗17.5mm/帧向内8帧不交错长门`N4_REAL_END committedFrames=8 requestedFrames=8`，XCTest1/1、7953.219秒，末帧26个物理段、额外F1拆分36次、Q79/F2/F3/F4均0、两窗接触ID保持10/20；输入窗末帧间隙4.522493mm。旧二进制没记录新增边进入深度/窗口角落包含，测试仅保证提交及有限几何读回，不能记作严格无穿透、F2/F3/F4产品通过。原始`math/n4-real-round-17p5mm-no-overlap-retry-{progress,xctest}.log`。与20mm夹具窗口自身交错且触发F2/F3的结果分开解释；下次若要测默认F4，需设计有冻结持续24个已提交段且输入窗口本身不交错的真实工况。

2026-09-28Q82材料面积求根隔离加速首段已通过：`P3LF_Q82_FAST_TRIANGLE_ROOT=1`只影响`localFillReferenceDependentPotential`的诊断评价，不改默认`materialTriangleFill`或产品World路径。三角在瘪→标准及标准→最大两段顶点路径均线性，因此其有符号面积可按每段二次式预计算；每次二分仅代入当前triangle fill。真实notes首个充气段同一1/240秒夹具XCTest1/1，44区材料斜率CPU14.275120→2.279560秒（约6.26倍），同一阶段三角求根87次墙钟14.709138→2.108624秒（约6.98倍）；两次运行有不同其它后台测试，完整段CPU17.884444→5.000680秒不可当严格受控加速比。首段材料事件功0.000195656903438→0.000195656903459J，差约2.03e-14J，区域最大变化仍0.025、账本比仍约9.248%且高于5%。原始`math/q82-world-feedback-quadratic-root-oneframe-short.log`；全形状、三态交界0.5及0/1夹点的独立等价门尚未完结，不可默认启用。此优化不解决60段累计账本5.263%、完整LF12或真实App性能。

2026-09-28Q82两条长门完成且边界不同。热启动有界反馈的真实notes60段充气前缀60/60提交、XCTest1/1、991.069秒，气量到0.026003422mol，第60段累计材料事件功0.010707983J、账本残差0.001962784J、行幅0.037293870J，账本比5.263020%超过5%；第40/50段累计比分别5.551196%/5.571016%，不是第60段单点偶然值。逐三角平移0.007327910、相对面积残差0；仍只是0.25秒、单形状、单速率，夹具仅断言提交段数而不断言5%门，未验完整LF12、可见顺序、物理画面或实时性能。旧黏性加`q82TriangleSeedRetryFromCommittedStart`的notes24秒循环在放气第2359段仍因`seedTriangleInfeasible`拒绝，XCTest1项失败、8151.207秒；放气第9秒累计事件功0.597884629J，且截至已提交整秒`cumulativeTriangleSeedRetries=0`，原种子回退未覆盖这个真实失败点。它不能因合成单步门1/1而记作全循环修复。两条原始`math/q82-world-feedback-homotopy-60-{progress,xctest}.log`及`math/q82-notes-seed-retry-full-cycle-{progress,xctest}.log`。下一步先查真实尾段`feasibleSeed`拒绝发生于回退前还是回退候选亦不可行，并对受限反馈加逐段账本诊断及材料面积求根加速；若仍无法通过完整notes/bunny及画面，应按Cursor交接中的需求方发行范围裁决流程处理。实验默认关闭。

2026-09-28N4真实round20mm/帧双窗压紧8帧后反向退出8帧完成：`N4_REAL_END committedFrames=16 requestedFrames=16`，XCTest1/1、8117.179秒。前7帧普通有限提交，第7帧29段、额外F1拆分42次；第8帧15段、额外F1拆分16次、Q79重试1、F2冻结岛1、F3窗口暂缓2、接触列表转为空。回程第9帧3段，第10至16帧各1段，均提交，但接触列表一直为空，尚未观察到F3后球窗重新接触；F4为0符合冻结未累计到默认24段，不能称F4真实round过门。该输入第8帧两扇窗口自身交错35.477507mm，不是有效的正常产品不穿透场景。运行二进制较旧，日志没有新增的连续边入窗深度和窗口角落包含计数，测试本身只断言每帧提交、有限顶点、快照帧号，并不断言几何无穿透或F3重接触。原始`math/n4-real-round-20mm-return-{progress,xctest}.log`。不交错17.5mm/帧对照仍在后台，必须等其8/8及XCTest终点；之后再考虑带持续保持的默认24段F4长门。

2026-09-28Q82材料势能斜率细分短门1/1通过、42.835秒。材料斜率CPU为14.275120秒；其间三角目标求根累计14.709138秒墙钟/87次、均值0.169071秒，写入逐三角参考累计0.322952秒墙钟/86次、均值0.003755秒，能量求值累计0.159554秒墙钟/85次、均值0.001877秒。此计时区间与CPU不是同一种时钟，只用于阶段内比较；根搜索约占分项墙钟累计的96.8%，是已实测的主要成本。原始`math/q82-world-feedback-timing-breakdown-short.log`，只读汇总脚本及输出为`math/q82-world-feedback-timing-breakdown-summary.txt`和`scripts/summarize_q82_world_feedback_timing.py`。同次反馈事件功仍为0.001676910→0.000195657J、账本比17.896%→9.248%，没有改变物理读数；仍超5%且远非实时。下一步针对重复面积根搜索及其依赖的全三角面积计算优化，并保持梯度、事件功和真实段等价门；Q82默认关闭。

2026-09-28Q82热启动连续求解复测通过原失败点：真实notes充气9个1/240秒物理段全部提交，XCTest1/1、149.132秒；第9段气量0.010571525mol、区域fill0.023787至0.506043、逐三角偏移0.001168860、累计材料事件功0.001361041J、累计账本比3.120147%。原始`math/q82-world-feedback-homotopy-9-{progress,xctest}.log`，之前未热启动9段在第9段Newton线搜索停滞的日志单独保留。此结果只覆盖前9段，时间约16.6秒/物理段，远非实时；账本比是前缀累计，不代表每段都过5%。已启动独立60段前缀，进行中日志`math/q82-world-feedback-homotopy-60-{progress,xctest}.log`，逐1、10、20等段及终点写检查点；不得中断，也不得在出现`Q82_FEEDBACK_PREFIX_END committed=60 requested=60`及XCTest终点之前当通过。若通过，还要完整充放气、分速度、bunny、可见顺序及重大性能优化。

2026-09-28Q82有界图流量第9段失败已定位到Newton数值步长：相同9段复现仍前8段提交，第9段在迭代2、方程残差0.000104740479、候选最大压力步0.477558时找不到残差下降步，报`no decreasing Newton trial`，XCTest1项失败、139.934秒；原始`math/q82-world-feedback-prefix-9-debug-{progress,xctest}.log`。原区域解在±0.025限制中心，因此至少总面积约束有候选，现有证据倾向数值初值/活动边界问题，尚未证明所有耦合方程都有物理解。实验路径新增从原图流量解开始、按factor0.005/0.01/0.015/0.02/0.025热启动的继续求解；真实首段仍1/1、39.025秒，事件功与账本读数同原试探，原始`math/q82-world-feedback-homotopy-oneframe-short.log`。同一9段复测在写`math/q82-world-feedback-homotopy-9-{progress,xctest}.log`，等终点再判。仍默认关闭，不得将首段或热启动编译通过当连续门通过。

2026-09-28Q82有界材料反馈首个连续World前缀未通过：显式开关下计划10个1/240秒notes充气段，前8段提交，第9段`localFillFailed`，细节`bounded material graph solve body=0`，第10段未运行；XCTest1项失败、141.777秒。第1段已提交读数为气量0.008150836mol、区域fill0.035484至0.502164、逐三角偏移0.000265150、累计事件功0.000195657J、账本比9.248%。该夹具只在第1及每10段写摘要，不能从没有第2至8段逐行读数推定它们的逐段能量合格。原始`math/q82-world-feedback-prefix-10-{progress,xctest}.log`已终止。受限区间总包含原图流量解，故第9段需要进一步区分真实约束冲突与Newton初值/活动边界导致的数值失败；带`P3LF_Q82_DEBUG=1`的同9段复现正在写`math/q82-world-feedback-prefix-9-debug-{progress,xctest}.log`，不要中断或先下结论。当前路径仍默认关闭且远非实时，后续长循环需先解决第9段并优化计算成本。

2026-09-28Q82旋转不变材料黏性的真实notes24秒循环已有明确失败终点：充气10秒、静置2秒、放气前9秒共21个整秒检查点提交，放气第2358段以`seedTriangleInfeasible`拒绝，XCTest1项失败、7336.081秒；未到第10个放气秒及末2秒静置。失败前缀`cumulativeEvent=0.605504899J`，`cumulativeAllocationDissipation=0.014382384J`、行幅绝对值和1.595919121J，按LF12式子仅有0.094178340J允许量，超0.511326558J；即使反事实加上不属于该门的导管耗散0.003434731J仍超0.507891828J。充气前缀逐三角偏移最大0.066035，超过0.025临时警戒；整秒账本比在充气第2/4/5/8/9秒和充气后静置第2秒超过5%。这些是已提交前缀读数，正式全循环未完成，不能记作完整LF12通过或用末段可能的负事件功抵消而猜终点。原始`math/q82-notes-objective-full-cycle-{progress,xctest}.log`，派生`scripts/q82_cycle_summary.py --allow-failed`的`math/q82-notes-objective-failed-prefix-summary.txt`及`scripts/q82_event_headroom.py`的`math/q82-notes-objective-failed-prefix-headroom.txt`。旧黏性加种子回退的独立24秒循环仍在跑，不中断。新受限材料反馈真实World首段虽有改善，尚不能替代全循环证书。

2026-09-28Q82受限材料反馈已真正经过首个World物理段：仅`WorldConfiguration.q82BoundedMaterialFeedback=true`时，在原图流量分配后，以已提交段首球皮位置、目标气量和原分配fill计算材料面积斜率，factor0.025、每区相对原解限±0.025重新求图流量，然后按新三角参考重新求物理位置；默认false不变。真实notes首段提交，材料事件功从+0.001676910J降到+0.000195657J，约降88.3%，最大区域fill差0.025，球皮最大点位差0.846152mm；传输耗散从1.42299e-5降至5.99144e-6J，三角参考相对面积残差2.20e-16。同段账本残差比从17.896%降至9.248%，仍高于5%，并未通过LF12。原始`math/q82-first-charge-world-feedback-ledger-short.log`，定向1/1、42.383秒；换用下条快评估后的同口径`math/q82-first-charge-world-fast-feedback-ledger-short.log`定向1/1、38.496秒，读数一致。此实验尚未覆盖连续段、可见次序、bunny或性能，不能设为产品默认。

2026-09-28Q82材料斜率的性能准备：`Kernel.localFillReferenceDependentEnergy`只算随局部三角参考变化的形状能量和局部面积项，`World.localFillReferenceDependentPotential`仍按同一气量、三角面积及柔软度配置构造参考；固定总面积的共享气室项、距离弹簧等在区域扰动差分中抵消。真实notes首充段44区的段首面积有限差分中，快方法与完整World材料势能的最大斜率差4.33680e-11J/m²，定向1/1、48.030秒，原始`math/q82-fast-reference-gradient-equivalence-short.log`。实验World已改用快方法，首段结果与旧完整评估一致；这只是单帧等价和时间起点，长循环性能及其它资产/面积耦合仍未量出。正在跑的10段短前缀写`math/q82-world-feedback-prefix-10-{progress,xctest}.log`，等终点后再判。

2026-09-28Q82有界图反馈再核对可在求解物理位置之前取得的材料斜率：先用原图流量方程算首段基线区域fill，在已提交的段首球皮位置`x0`、本段末目标气量和该基线fill处做面积有限差分；不读取尚未求出的段末位置。factor0.025、每区相对基线限±0.025重解图流量后，把候选仍放到原方案已接受的段末位置`x1`评估，材料事件功为+0.000153741J，对照原+0.001676910J；段末斜率方案在同一`x1`为+0.000127191J。段首与段末材料斜率最大差47.447356J/m²，但预解仍约降90.8%；图残差6.94e-17、三角面积残差2.20e-16、区域上界断言通过。定向1/1、43.534秒，原始`math/q82-first-charge-prephysics-bounded-short.log`。这给单次段前预测加受限分配提供可实现的输入时序，但候选尚未在World中重新求物理末位置，也未验证连续段、能量账本和画面；不是生产改动或LF12证书。

2026-09-28Q82首个主动充气段改做真正的有界图流量求解，而不是沿无界解直线插值：新增仅诊断使用的`diagnosticFillBounds`，每区域限制在原World分配fill的±0.025/0.05/0.1内，材料压力仍取已接受物理姿态处的面积有限差分、factor0.025。真实notes首段三档均有解，最大fill变化精确为0.025/0.05/0.1；冻结姿态材料事件功从原+0.001676910J降至+0.000127191/+0.000120764/+0.000108861J，半径0.025约降92.4%。各档仅1区触边，图流量残差不超过3.47e-18、相对总面积残差不超过4.41e-16，逐三角参考括号成立，传输耗散约6.23e-6至6.32e-6J。定向1/1、26.721秒，带显式区间、图残差及三角断言的原始`math/q82-first-charge-bounded-feedback-validated-short.log`；首次未加这些断言的记录仍保留`math/q82-first-charge-bounded-feedback-short.log`。此前「小幅变化只能小幅降事件功」只适用于直线插值路径，不能推广到受限图求解。该结果只在原物理姿态冻结、单段充气、人工选factor0.025成立；未重算球皮、未验证后续段及notes可见顺序、没有完整LF12或产品性能证书。生产调用不传诊断区间和压力，默认行为不变。下一步高难验证是让材料压力、区域分配和球皮求解在每个段内一致，并按完整循环账本及画面判定；不能把这一冻结结果直接当修复。

2026-09-28N4真实round诊断增加可选`P3_N4_HOLD_FRAMES=0...30`，在向内移动完后让窗口停在最深位置指定帧数，再按原回程日程退出；默认0保持既有输入。日志现在含`holdFrames`、`requestedFrames`和逐帧`phase=hold`，终点仍要求每个请求帧提交。日程数学门验证向内2帧、保持3帧、回程2帧的深度序列`[1,2,2,2,2,1,0]`；同一真实round夹具17.5mm向内1帧、保持1帧提交2/2，保持帧两窗仍接触、采样SDF均正、球皮边入窗深度和窗口角落包含计数均0，未触发F2或F4。定向测试4/4、9.879秒，原始`math/n4-real-round-hold-short.log`。此工具仅备未来持续受载验证，尚无默认阈值24个连续冻结段的真实round证书；正在运行的17.5mm与20mm长门使用旧二进制，勿中断或把该新字段强加到旧日志。

2026-09-28Q82首个主动充气段冻结姿态反馈试探补图流量诊断：原解`transportDissipation=1.42299248e-5J`、`sourcePressure=1.14012986`，区域材料面积斜率在-17.0736至170.5675之间。factor0.001/0.005/0.01/0.025的反馈解把冻结材料事件功从+0.001676910J降至+0.001487401/+0.000957882/+0.000501838/+0.000061146J，同时图流量耗散为1.36314838e-5/1.16352447e-5/9.63571321e-6/6.81395094e-6J，区域fill最大改0.096749/0.399289/0.499203/0.499203。传输耗散并未随反馈升高，但数值降低也不能证明整体能量改善：这是固定原物理姿态、改了分配目标的候选，尚未复算位置、可见形态和完整账本。定向1/1、26.205秒，原始`math/q82-first-charge-feedback-transport-cost-short.log`。Q82产品入口默认关闭。

2026-09-28N4矩形窗口诊断补「窗口角落在球皮环内部」计数`containedWindowCorners`，覆盖此前球皮边完全绕开窗口却把整扇窗口包住的漏检反例。方形球皮包住小矩形时，旧`edgeInteriorDepthMM=0`而新字段为4；在外窗口为0，纯数学短门1/1、0.001秒，原始`math/n4-contained-window-math-short.log`。17.5mm/帧真实round首帧短门1/1、5.957秒，窗口10/20该字段均0，既有采样SDF为+0.002703/+0.002480mm、边进入深度均0，`N4_REAL_END=1/1`；原始`math/n4-contained-window-real-oneframe-{progress,xctest}.log`。这三项合起来覆盖本无圆角矩形夹具的外环边穿窗及窗口角落落在外环内两类平面交叠，仍须考虑多环、自交球皮、真实App圆角窗口及完整时间连续路径；本次只验首帧，不称8帧或回程不穿透。已运行的两条长门用旧二进制没有新字段，继续运行不打断。

2026-09-28N4回程长门的F4预期须按实际阈值解释：当前产品`WorldConfiguration.productRecoveryThreshold=24`，只累计连续提交的冻结段，不按窗口帧数计；已完成的20mm向内第8帧只有1个冻结岛段。若压紧后立即回程、冻结不持续，`f4Recoveries=0`是阈值尚未满足，不能据此判F4机制失败。现有细条短门用显式阈值1验证F4回正、能量边界跳及单球选择，但不证明真实round在默认24段阈值下触发。当前20mm压紧8帧加回程8帧长门优先核对16帧有限提交、F3暂缓之后窗口重新接触与几何距离；完整F4产品证据另需持续冻结达到24段的真实round工况，不强迫现有夹具承担它。

2026-09-28N4矩形窗口诊断补连续球皮边进入深度`edgeInteriorDepthMM`：先把每条边裁到窗口矩形内，再求边上四个仿射边距的最小值的最大值；检查区间端点与任意两条边距相交处，可精确覆盖「球皮边穿窗而两个端点都在窗外」。纯数学门1/1、0.000秒，含水平/对角穿窗、部分进入、完全在外四例；原始`math/n4-edge-depth-math-short.log`。独立scratch的17.5mm首帧真实round再次1/1、5.727秒，两个窗口的`edgeInteriorDepthMM`均为0，采样点SDF仍为+0.002703/+0.002480mm；原始`math/n4-real-round-edge-oneframe-{progress,xctest}.log`。本夹具窗口圆角半径为0，所以算法与World的矩形窗口一致；它量球皮边进入窗口的深度，但若整个窗口被球皮环包住而边不入窗，单凭该字段仍不能证明无交叠，也未覆盖App圆角窗口。两条既有长门继续旧二进制，不具备新增字段，后续若需核验整段应有目标地复跑。

2026-09-28N4真实round诊断新增球皮采样点到两扇窗口的带符号距离，单位mm：每条外环边取两个端点及中点，负值表示采样点进入窗口，日志字段`sampledWindowSDFmm`。该指标是离散采样的最深进入量下界，不覆盖边中点以外的连续线段或窗口内部完全包住球皮的情形，不能单独当不穿透证书。独立scratch重新编译成功，未设实验开关时原测试按预期SKIP；17.5mm/帧的首帧真实round短门1/1、5.879秒，`N4_REAL_END committedFrames=1 requestedFrames=1`，窗口10与20的最小采样距离分别为+0.002703mm、+0.002480mm，两窗均有接触读数。原始`math/n4-real-round-sdf-oneframe-{progress,xctest}.log`。当前17.5mm×8和20mm压紧回程长门仍用旧二进制，没有此字段；不要中断，只按既有逐帧读数判断并在有目标的复跑时使用新诊断。

2026-09-28N4真实round诊断夹具修正终点断言：此前无回程模式仅要求至少1帧提交，若后续帧失败，XCTest仍可能显示通过。现统一要求提交帧数等于请求帧数；逐帧失败仍在日志中记录，场景原子回滚断言不变。正在运行的17.5mm/帧和20mm回程测试均使用修正前编译的二进制，验收仍须核对`N4_REAL_END committedFrames`与`requestedFrames`、失败行及XCTest，不能单看XCTest成功。本次只改测试断言，未重启或中断长门，尚未重编译此修正。

2026-09-28N4真实round增加一条不交错窗口的压力对照：同一双窗夹具每扇17.5mm/帧向内走8帧，`scripts/n4_gap_schedule.py`由原round标准宽度算出第8帧两窗内缘还相距4.522493mm；20mm档第8帧则交错35.477507mm。新门后台运行，原始`math/n4-real-round-17p5mm-no-overlap-retry-{progress,xctest}.log`在写，勿中断。首个命令错指`/private/tmp/balloon-n4-real-20-spm`，该目录没有测试二进制，错误留`math/n4-real-round-17p5mm-no-overlap-xctest.log`；重试使用已有`/private/tmp/balloon-n4-real-20-build`二进制，`math/n4-gap-schedule-17p5mm.log`存输入几何。短时间内不能把几何计算当作物理通过；完成后逐帧读F1至F4、球窗接触及XCTest终点。

## G真实App画面启动尝试

在当前高难分支`d077ecf`用`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-g-dev-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-g-dev-spm scripts/build_app.sh debug dev`构建独立`build/BalloonSpaceDev.app`，构建成功，原始输出`math/g-app-dev-build-retry.log`。首次未设置可写模块缓存，SwiftPM在manifest阶段因`~/.cache/clang/ModuleCache`不可写失败，原始输出`math/g-app-dev-build-initial.log`。直接从终端运行`build/BalloonSpaceDev.app/Contents/MacOS/BalloonSpace --world2-authoritative-backend --world2-experimental-connections`立即以退出码1结束且无标准输出。此前未打包调试二进制同参数运行时只报告LaunchServices和hiservices连接错误，未获得可用的App画面。随后用界面工具按App路径打开开发包，能看到气球，但该次启动没有传实验参数，不能用于认定2.x连接画面。当前没有G真实App画面验收，也没有该画面的可复核图像文件；后续须以携带参数且能确认候选已发布完整2.x快照的实例重试。

源码审查又发现交互启动的未知参数校验原先没有允许`--world2-candidate-backend`、`--world2-authoritative-backend`、G和N4实验开关及`--debug-menu`。现在只把这些已知交互参数加入允许列表，拼错的其它`--`参数继续拒绝；定向参数门1/1通过，原始日志`math/world2-interactive-launch-argument-short.log`。重新打包成功，输出`math/g-app-dev-build-after-args.log`；直接执行包内二进制并带G双参数仍立即退出1且无输出。`codesign --verify --deep --strict`报告包有效，`spctl --assess`在当前沙盒报Code Signing子系统内部错误。这说明参数校验缺口已修，但终端直启失败另有原因，不能把本次改动称为G画面通过。

## N4自动让位的显式App实验入口

`--world2-experimental-seed-deferral`只有与`--world2-authoritative-backend`同时提供时才生效。App新建2.x候选及从2.x存档恢复时都把该布尔值传到`World2FixedScene.automaticSeedDeferralEnabled`，因而现有Q79无解选对、F1至F4与有界后备档可以在真实App画面上试验；正常启动及只启动候选的入口继续关闭。`World2BackendCandidateTests`10/10通过，含参数单独出现不启用、混气存档恢复的显式入口及既有候选命令，原始日志`math/n4-app-explicit-flag-short.log`。本次未运行真实App画面、持续窗口拖移、F1至F4真实round触发链或实时性能门，不能视为N4产品验收。

## Q82局部充盈的气嘴、光标与均匀输入源

当前Package实验沿用独立P3-D2b原型的本段源分组：皮肤漏气和非气嘴过充恢复先按均匀源分配，随后只允许一个气嘴或光标来源；自动充气、气嘴漏气、气嘴过充恢复及后续P3-D3的解结气嘴出流归气嘴源。预定充放气与按住充放气按所选位置归组。不同组相互抵消、气嘴和光标同时有非零输入时明确拒绝而不猜测顺序。光标从已提交真实物理网格的三角形映射到同一个材料点，落在球外时沿用气嘴回退。区域状态和气量仍随整段World提交或回滚。`World.setLocalFillPlacement`仅是显式实验入口，固定场景尚未把设置、光标命令或Q71映射接入，不能认为产品已有光标局部充气。

短门`WorldLocalFillIntegrationTests/testLocalFillStagesKeepUniformLossAndCursorSourceDistinct`1/1通过，核对皮肤漏气先行、光标三角定位、混合来源拒绝、球外回退和真实World光标输入单段提交。原始日志`math/q82-source-staging-short.log`；初版只验分组的输出保留在`math/q82-source-staging-planner-only.log`。`scripts/dev/check-world2-snapshot.sh`七份镜像一致；按`phase3-integration-bfd-2026-09-24/math/run-math.sh`的WorldTests同一源码清单执行Swift6类型检查退出0，空编译诊断在`math/q82-source-staging-prototype-typecheck.log`。未跑重复的120段或完整10秒真实轨迹，尚未量右头光标下的LF5物理顺序及多来源同时活动时的产品行为。

## Q82 notes瘪态到标准气量完整物理轨迹

显式设置`P3LF_NECK_ASSETS`与`P3LF_LONG_TRAJECTORY=1`后，真实颈部链notes资产从fill0.05以10秒斜坡输入至标准单腔气量，2400个1/240秒World物理段全部提交；`WorldLocalFillIntegrationTests/testExternalNotesDeflatedPhysicalProgressWhenProvided`为1/1、退出码0、墙钟1452.050秒。每秒区域fill最小到最大值见`math/q82-notes-full-physical-trajectory.log`；末段为0.394561818至0.517818039，气量0.734055152mol。此门没有追加标准气量后的静置，也未量LF3逐段面积偏移、LF4/LF5次序、其它充气速度和右头光标输入。完整提交不等于标准外形验收；先复用分配层夹具做短诊断，再选择必要的物理长门。

## Q82瘪态真实网格与逐三角局部材料目标

先前的World接线把区域fill平滑成逐顶点fill，再拼成一份全局参考网格。notes颈部链资产从瘪态首段按单腔气量推进时，分配器与面积括号均成功，但该参考在0.02秒快速进气档有66个翻向三角、0.5秒慢档有10个，均匀瘪态参考为0，Kernel因而拒绝。可复现的分配层诊断见`math/q82-embedded-reference-diagnostic-short.log`；逐三角面积偏移在这两个首段分别为0.003620和0.001727，均低于LF3的0.02上限，整条充气轨迹尚未测。当前Package专用默认关闭实验改为每个材料三角用同一局部fill取得作者三态的正向度量与面积目标，邻三角共享真实物理顶点但不要求中间参考能拼成无翻转的全局网格；逐三角面积通过一维偏移对齐单腔目标，Kernel的气量面积行仍取该目标。能量账本没有局部参考功，故此入口在账本模式仍拒绝。notes以10秒到标准气量的斜率，从瘪态连续推进120个1/240秒物理段，120/120提交；输入0.5秒等于初始至标准气量差额的5%，段末区域fill范围0.014834至0.498289、气量0.0441586mol。原始日志`math/q82-deflated-notes-world-short.log`，对应测试需要显式指向颈部链独立工作树资产。相邻局部充盈/资产/快照短门8/8见`math/q82-triangle-reference-adjacent-short.log`，旧红控源码清单的Swift6类型检查见`math/q82-triangle-prototype-typecheck-short.log`。仍需量LF3全程面积偏移上限、完整充放气顺序、三角目标对最终外环自交的影响、局部参考功账本及产品目检；这个结果不能当作P3-D2a验收。

## Q63 donut共享气体单元与Q82颈部链首段

Claude的单腔设计第2.2节要求donut六个旧扇区保留为局部区域，气体只用一个共享单元；P3-D2a原型README第68行仍记录六室登记被拒并按面积线性，没有真实气量。当前`WorldGasRegistration.make`只对六扇区且标准伸长、厚度、极限分数相同的donut资产聚合内外环面积、周长与管状体积，得一条共享气量/压力响应；六扇区区域体积仍用于质量和浮力，其它多气室资产仍拒绝。冻结柔软度时气体体积按内外环净面积。打包donut固定场景首段1/1（`math/q82-bundled-donut-short.log`）；显式读取颈部链独立工作树的七形状SSF侧车和网格，七份均有腰部区域，World局部充盈一个小进气段提交，donut渲染快照完整读回，短门1/1（`math/q82-neck-chain-world-short.log`）。相邻原有Q82资产及场景共7/7，原型WorldGas/World按旧红控源码清单的Swift6类型检查通过（`math/q82-donut-prototype-typecheck-short.log`），源码镜像7/7。测试里的外部颈部链门只有显式设置`P3LF_NECK_ASSETS`时执行，正常Package环境会跳过。七形状资产尚未并入当前产品资源，首段不能证明局部鼓起顺序、持续充放气、自相交、能量账本或产品画面。

## Q82逐段World接线实验

`World.enableLocalFill(map,body:)`是显式实验入口，仅在已注册气体、网格及面积相容且未启用能量账本时接受。每段沿用单腔气量目标，通过Q82守恒分配器生成区域fill，再把逐顶点局部材料参考交给Kernel；区域状态跟World trial一同提交，分配或参考更新失败则整段回滚。正常产品场景未调用，因此默认物理行为不变。真实notes短门2/2验证一次充气提交、下段状态持续和故障回滚，见`math/q82-world-local-fill-short.log`。旧红控直接编译原型World，Package专用编译条件把实验分支隔离；同一源码镜像7/7，按旧红控清单的Swift6类型检查通过，见`math/q82-prototype-typecheck-short.log`。还需颈部加腰资产、不同注入位置与速率、局部参考功账本及产品画面验证，不能把此检查点标为P3-D2a完成。

## 2026-09-27Q82七形状适配复核

独立Luna提交`3c9095e`的测试已移入当前主线；Package短门3/3，原始日志`math/q82-seven-shapes-package-short.log`。七份Q67资产在边界与内部顶点、三角拓扑、边界环、逐顶点最大颈位移的映射均过；缺少或损坏SSF侧车拒绝。notes在放气、标准、极限三态的单腔气体目标面积与局部充盈面积一致。Q67七份SSF侧车没有`bandSides`和`u_B`，本次没证明Q74颈部加腰资产上的分区，也没证明真实World逐段气流或产品形态。

## 2026-09-27Q82生产资产适配

独立分支`cab6583`已证明真实notes资产映射；当前主线把其`P3LFAssetAdapter`源码移入`BalloonWorld2`模块。原型`LFAssets.swift`和`run-gates.sh`与本主线历史版本有冲突，未整份合并。`BalloonMeshAsset`的边界点顺序保持原三态，内部点按均值权重行序生成，三角索引只允许逆时针标准化；SSF颈框、参考伸长与最大颈位移缺失均报错。Package编译通过，Package定向门1/1核对真实notes的96个边界点、82个内部点、258个三角形及缺SSF拒绝，日志`math/q82-package-asset-adapter-short.log`。最大颈位移仍须从同一mesh JSON补充解码，尚无七形状逐个核对、World区域状态或Kernel逐段局部参考接线，不构成P3-D2a验收。

## 2026-09-27环境气压、介质与重力接线

固定场景的`applySettings`预检现允许环境气压、介质与重力变更，并在候选World的同一输入时刻经`setEnvironment`安排有效时长至少0.5s的过渡。环境密度从已登记的内置或自定义介质及目标气压求出；液体水只允许作为环境介质。更改普通气体设置时，`setGasSettings`保留当前已提交环境气压及密度，避免注册后直接覆写环境。真实round新增短门检查零时间命令、首个物理段后的快照压力变化，以及过渡未完时再改充气量仍可提交；相邻`FixedSceneFrameTests|World2BackendCandidateTests`合计50/50，原始日志`math/world2-environment-adjacent-short.log`。出生时标准摩尔数是固定基准，不能用它的变化验证环境过渡。未完成全局柔软度、Q71逐球颈部与球皮外力接线，也未进行App画面或全量红控验收。

来源：当前C2/G分支`dad0dc9`、逐物种混气内核`b3b30d9`和产品桥`377dc35`。本工作树`codex/v2-product-merge-2026-09-27`只做本地集成，不触碰主工作树，不push。

## 合并口径

产品桥此前从较早的原型快照生成七份`Sources/BalloonWorld2`源码。合并时保留当前C2/G共享气嘴、帽区与连接求解语义，同时加入产品桥的N3显示器墙、N1/N2出生与窗口流、Q73物理尺寸及Q80逐物种气体状态。`World.swift`的两处真实冲突分别是输入错误枚举和`World`初始化；前者同时保留`invalidSizeReplacement`与共享气嘴错误，后者保留共享气嘴初始化并传入N3的`wallCount`。七份源码从合并后的data原型重新逐字同步，`scripts/dev/check-world2-snapshot.sh`核对7/7一致。

产品桥曾重锚的多数旧红控补丁针对较早的`World.swift`行号，与C2/G已重锚的补丁冲突。本检查点保留C2/G当前补丁，接入N3的RZ1至RZ4与Q80的RE16；全部红控的再重锚和全量运行留给红控集成轨，不能据此宣称完整红控通过。

## 已验证与边界

合并态Swift Package编译完成，Q80混气与Q73尺寸替换定向产品测试2/2通过；产品相邻短门`FixedSceneFrameTests`、`World2BackendCandidateTests`、`ProductAssetBridgeTests`、`World2ProductSmokeTests`、`WorldProductWallReadingsTests`合计41/41通过。原型Q80为1/1，C2G1/C2G2与N3a至N3f为8/8。原始输出依次见`math/package-q80-q73-short.log`、`math/package-adjacent-short.log`、`math/prototype-q80-short.log`、`math/prototype-c2g-n3-short.log`。`RE16`补丁静态可应用，源码差异的`git diff --check`通过。C2G3的长动态、真实桌面显示器和产品手感尚未在本检查点运行。

App正常循环仍由1.x`PhysicsWorld`生成唯一的`WorldSnapshot`。2.x当前仅显式参数候选；已有球与安全出生可以在真实显示器区域推进，无留白出生仍因自交转后层路径缺失而停用。未映射的还有连接及球皮手势、恢复存档、完整渲染快照和N4自动让位。F2/F3的账本边界正由独立高难轨裁决与实现。本检查点不代表产品循环或2.0.0发版验收。

## 真实显示器候选的有限开放

先前显式候选遇到任何显示器区域就停用。现在安全出生和已有球进入N3显示器墙可以继续推进；Q22的找位若报告无留白，候选在该帧明确停用，因为1.x的出生后10帧真自交监测、后层转移和形状复位尚未接入。离屏场景仍能记录无留白出生供诊断，该标记只在整个帧提交后改变，求解失败不提交。更新`World2BackendCandidateTests`三门：安全显示器继续、拥挤出生停用、未知连接命令停用，3/3通过，原始输出`math/display-candidate-short.log`。真实桌面与无留白后层恢复仍未验证或完成。

## 气球渲染快照适配检查点

`World2FixedScene.renderSnapshotBalloons()`从已提交的2.x世界构造单球`BalloonSnapshot`。顶点与拉伸比来自内核当前边长，区域形态来自当前面积与该资产面积表，气嘴位置、方向、唇宽来自当前顶点，接触法线、抓取及贴住来自2.x接触与手部状态，压力、总摩尔数、标准气量比例和主要气体来自逐物种气体单元。尺寸倍率、颜色、图案、选中和显式层级由场景记录的2.x命令元数据提供；退避禁用读取2.x退避状态。显式层级命令与物理层变更在同一求解提交后更新，零子步帧不提前声称已变更。液体体积非零、资产缺面积表或无法在产品气体注册表识别物种时明确拒绝读数。`math/render-adjacent-short.log`记录`FixedSceneFrameTests`与`World2BackendCandidateTests`31/31通过。

该读数只覆盖单球渲染字段，不能组成可发布的完整`WorldSnapshot`。尚无2.x真实来源或产品映射的字段与链路为：连接和共享气嘴节点的渲染快照，逐球退避诊断，全局位移夹限累计与完整性能读数，Q71逐球颈部柔软度覆盖值及出生默认值的物理作用，球皮外力、抓取时跨层前移、贴住、连接、解绑，以及App启动恢复命令的覆盖。普通层抓取和独立存档往返的后续进展见下节。F4自动让位入口仍关闭，待F3裁决及逐岛账通过再接线。App正常循环仍使用1.x快照；此适配是离屏可审查读数，不构成App切换验收。

## 普通层抓取与逐物种存档往返检查点

普通层的`grabBegin`、`grabMove`、`grabEnd`已映射到2.x手部约束，读数中的`isGrabbed`由2.x已提交手部状态生成。抓取中删除球会先结束约束。后层/前层抓取、同批命令把被抓球挪出普通层以及已排队的非普通层变更会明确拒绝；跨层前移与松手还层未接，不以普通层规则代替。N3边界场景在普通层抓取时携带被拖动球的ID。离屏候选短门覆盖安全出生、普通层抓取、真实显示器形状的墙输入、释放、存档与恢复后继续一步。

`WorldPersistence`增加独立2.x存档来源：逐物种摩尔分数、自动充气时捕获的气体、下一次手动充气的目标气体与既有单球字段一起编码。2.x恢复按保存的气量比例计算当前资产总摩尔数，再按各物种比例分配；恢复时一次性校准内容物质量，不能把少数派压成主要气体。`save(scene)`实际原子写入磁盘，测试从该文件读回，核对空气和氦气的非零组成、总摩尔数，以及恢复后设置氢气并继续充气的逐物种结果。旧版缺逐物种字段的存档按原有主要气体恢复成单气体，缺气体注册时按既有口径回退空气。

旧1.x`world.json`只有主要气体，没有少数派及其摩尔数，因此无法从这种历史存档逆推出原混气。该损失属于旧存档已缺的数据，2.x恢复代码不能补造；只有2.x新写入的逐物种存档能完整往返混气。

本段检查点形成时，存档与恢复对连接、Q71逐球覆盖与已变更出生默认值、非显式退避层级明确拒绝；连接的后续支持见文末「显式G参数的连接产品桥」。存档来源只接受可恢复的2.x场景，不用1.x快照填补混气。完整`WorldSnapshot`仍缺连接等字段的组合输出，App正常循环仍由1.x写`world.json`；2.x存档入口尚未挂到App自动保存和启动恢复，因此这是一条离屏产品候选闭环，不是可发布切换。若切换权威世界，必须保证`world.json`只有一名写入者，并把启动延后出生、连接恢复、屏幕重配恢复接到2.x路径。

本段检查点列出的最短缺口中，连接命令和端点/共享节点读回现有显式G参数的离屏路径，进展见文末；App候选仍拒绝这些命令。其余缺口为`restoreBalloon`启动与屏幕重配恢复、球皮外力、抓取后层时的临时前移与松手还层、贴住/取消贴住、逐球退避禁用与Q71覆盖；产品快照侧仍需退避诊断与完整全局状态；生命周期侧需把正常App的渲染、UI、IPC、自动保存、启动恢复都指向同一份2.x提交帧。连接产品参数还须等需求方对照裁决，F4自动让位须等F3裁决与逐岛账，真实桌面显示和性能门尚未通过。缺一项时维持候选，不能静默跳过命令或发布混合来源快照。

验证：`math/product-loop-short.log`为`FixedSceneFrameTests`、`World2BackendCandidateTests`、新旧存档容缺相关短门36/36；`math/product-archive-file-short.log`为真正磁盘保存与读回1/1，`math/legacy-save-short.log`为1.x原有存档往返1/1。七份打包原型源码核对7/7。尚未跑全量红控或真实桌面产品验收。

上述原定主线整合步骤已由合并提交`186094f`完成；下一步与C2G3及N4候选按各自门禁合并。F4自动让位保持关闭，等待F3裁决与逐岛账；G连接产品参数保持未定，等待需求方看定向对照。完成完整快照、全部必需命令、App自动存档恢复、真实桌面性能与显示验收之后才可把2.x设为App权威世界。

## 2026-09-27主线本地合并核对

编排者在`codex/v2-c2-g-integration-2026-09-27`的`39d8557`上以`--no-commit`纳入本分支`c543fec`，`WorldTests.swift`自动合并，无源码冲突。`scripts/dev/check-world2-snapshot.sh`确认七份原型/Package源码逐字一致。合并态运行`FixedSceneFrameTests|World2BackendCandidateTests|ProductAssetBridgeTests|World2ProductSmokeTests|WorldProductWallReadingsTests|PersistenceAndIPCTests/testWorld2MixedGasArchiveRoundTripAndLegacySingleGas`，共47/47通过，原始输出为`math/merged-root-product-short.log`。测试命令使用`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-clang-cache SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-spm-cache swift test --disable-sandbox --filter ...`；最初两次因本机外层沙盒与SwiftPM缓存/内部沙盒冲突，未进入测试，原始错误在`math/merged-root-product-initial-cache-fail.log`及`math/merged-root-product-nested-sandbox-fail.log`。此次只验证合并态的相邻短门和源码镜像，不代表App权威切换或完整红控。

合并提交为`186094f`，有`39d8557`与`c543fec`两个父提交；本地main未改动，未push。

## 显式G参数的连接产品桥

在主线合并后，`World2FixedScene`增加只由显式`ConnectionTuning`驱动的球球橡皮筋、球窗橡皮筋、共享气嘴绑定与按种类解绑命令。参数含刚度、阻尼比、绷紧阈值和绑定时长；App候选不传这组参数，所以需求方尚未对照裁决前不会静默启用未定产品默认值。`WorldProductReadings`直接读取已提交的G端点与共享气嘴组，`renderSnapshotConnections()`把稳定球ID、窗口ID、结中点和质量加权共享位置提供给渲染快照。绳珠`points`暂为空，表示直线；1.x的珠子链视觉状态尚未移植，完整产品画面不能据此宣称通过。

2.x独立存档现保存球球、球窗及共享气嘴连接。显式提供相同G参数时，从存档恢复逐物种混气与连接；窗口不再追踪时按Q10跳过旧球窗连接。没有显式G参数则拒绝带连接存档，避免载入后悄悄丢连接。定向短门2/2，随后相邻短门49/49，原始输出`math/connection-archive-short.log`及`math/connection-archive-adjacent-short.log`。首次定向短门曾因测试断言错误失败：断开球1仍应保留属于球2的窗口连接；修正断言后通过，原始失败日志`math/connection-archive-incorrect-assertion.log`留档。

再将贴住/取消贴住映射到2.x `pin`/`unpin`：只在调用方显式提供贴住阻尼比时开放，当前App候选没有这项参数，继续拒绝。单球真实结口点贴住后`isPinned=true`、取消后`false`，定向短门1/1，原始输出`math/connection-pin-short.log`。N4启用后的贴住抽签层级与快照元数据仍待一起核对，此短门仅证命令及物理状态读回。

本段形成时仍未完成：`World.removeWindow(at:)`没有更新G球窗索引和稳定窗口身份，连接窗口被运行期移除后不能保证读回或重新绑定正确窗口；此项已在文末「运行期球窗连接的稳定身份」检查点修复。球窗关闭与切Space的Q10产品区分、绳珠视觉、G参数定案、完整`WorldSnapshot`及App自动恢复仍是权威切换前的门。未跑真实桌面与全量红控。

## G参数首轮真实round对照

新增显式诊断`GProductParameterComparisonTests`，仅在`G_PRODUCT_COMPARE=1`时运行。两个相距0.6m的真实round以0.2m/s相对初速自由运动，建立自然长度橡皮筋后推进80个1/240s段；另以相同初速把一只round贴到固定点，推进80段。无重力、窗口、气体登记或App显示，故只能比较阻尼参数在这个孤立场景的方向，不是产品手感验收。完整命令为`G_PRODUCT_COMPARE=1 CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-clang-cache SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-spm-cache swift test --disable-sandbox --filter GProductParameterComparisonTests/testDiagnosticComparison`，原始输出`math/g-parameter-comparison.log`，1/1通过，测试自身耗时121.253s，未阻塞其他高难轨。

橡皮筋激活长度δ=1mm时，阻尼比ζ_b为0、0.5、0.9、1.5的最大拉伸分别2.210、1.413、1.215、1.077mm，80段末长度相对自然长分别-29.603、-10.438、-6.599、-4.153mm（负值表示绳已松弛，不能解释为压缩推力）。固定ζ_b=0.9时，δ改为5、20mm的最大拉伸1.998、2.192mm，末值-24.870、-29.191mm；激活长度增大会明显削弱此场景中的阻尼。贴住阻尼比c_p采用`World.pin`的比值口径：0、0.5、0.9、1.5的锚点最大偏离分别21.411、21.619、21.717、21.819mm，末值分别5.582、0.063、0.088、0.277mm。参数未定，下一步仍须加入GCD1至GCD3的窗口、牵引、氦球与离屏画面对照，再交需求方裁决。

## 运行期球窗连接的稳定身份

原先`World.removeWindow(at:)`压紧窗口表，但G橡皮筋仍保留旧整数索引。若前一扇窗口被移除，后面的连接可能指向错误窗口；若连接目标被移除，产品读回会失去稳定ID。当前检查点使球窗带记录产品稳定窗口ID：移除前按现有G开关能量账失活目标带，幸存目标的索引随窗口表压紧，缺席目标用仅限失活状态的索引-1保存；同一稳定ID重新进入追踪表时重新绑定并按G原有规则记恢复做功。读取缺席带时保留上一次已提交端点和稳定ID，标记`isActive=false`。没有稳定ID的原型直连带在窗口被移除后也保持失活，不会错误地连向别的窗口。

定向场景同时覆盖：先移除另一扇窗口使目标索引压紧、移除目标窗口、插入不相关窗口、再追踪原目标窗口。每一步核对连接窗口ID、活动状态和端点，1/1通过；`FixedSceneFrameTests`及2.x混气存档相邻短门33/33通过，原始输出`math/window-band-adjacent-short.log`。原型与Package的七份源码镜像7/7一致，`git diff --check`无差异。此门只验证追踪表的短时切换；Q10规定窗口关闭或最小化要解除连接，切Space才保留但不施力。当前2.x场景仍不能从缺失快照判定原因，App事件分流尚未接入，不能以本检查点宣布Q10产品循环完成。

## G参数第二轮窗口与牵引对照

`GProductParameterComparisonTests`增加两个显式运行的真实round场景。窗口场景用纯氦气round，窗口以0.2m/s移动60个固定步；最初把窗口放在球上方，绳在0.25s末松弛约201至205mm，四档阻尼无法充分区分，原始输出`math/g-window-helium-above-slack.log`。把窗口放在球下方-0.45m时与初态球身相交，按求解器门拒绝，失败输出`math/g-window-helium-intersection-fail.log`；随后把窗口放在-1.5m，得到持续受拉的可行场景，`math/g-window-helium-below-taut.log`为1/1通过、20.254s。第二个场景以0.5m/s抓取一只球向外牵引40个固定步，再松手40步，`math/g-balloon-tug-comparison.log`为1/1通过、46.901s。两者都没有App画面和完整GCD门。

|ζ_b|氦球拴窗最大伸长mm|氦球结口单步最大位移mm|球球牵引最大伸长mm|牵引后从球位移mm|牵引末伸长mm|
|---:|---:|---:|---:|---:|---:|
|0|178.350|4.460|27.782|-27.723|-20.806|
|0.5|108.802|3.009|15.326|-27.826|4.222|
|0.9|82.097|2.592|11.362|-28.458|5.389|
|1.5|59.820|2.324|8.324|-29.067|5.130|

这些值显示阻尼比主要影响持续受拉时的伸长和结口步进量；在松手后40步内，零阻尼档已经回到松弛区，其他档尚有4至5mm拉伸，不能仅凭终点量判断「振荡衰减」的长时手感。贴住0.5m/s、氦球绕单锚点转动、窗口跨Space重现时的能量账、绳珠画面仍需补门。产品默认ζ_b、δ和c_p继续未定。

混气产品读数补上`renderGasSpeciesInUse()`：从已提交2.x逐物种摩尔数找所有非零物种，按App气体注册顺序输出，少数派也包含在内；遇到未注册物种明确报错。空气+氦气存档恢复后仍同时读出两种，再注入氢气读出三种，定向短门1/1，原始输出`math/gas-usage-readback-short.log`。这解决完整`WorldSnapshot`所需的一项读数，尚未产生完整快照或切换App权威世界。

GCD3的0.5m/s运动round贴住参数对照也已完成，`G_PRODUCT_COMPARE_PIN=1`定向1/1通过、27.440s，原始输出`math/g-moving-pin-comparison.log`。c_p阻尼比0/0.5/0.9/1.5的锚点最大偏离为21.762/21.798/21.848/21.912mm，80固定步末偏离为5.855/0.478/0.501/0.679mm；所有档均未瞬移，非零阻尼档末偏离低于1mm。氦球绕单锚点上摆的方向和画面仍未验，此结果不能独自决定c_p默认值。

## N4逐岛求解与产品桥合并检查点

把独立分支`codex/v2-n3-product-bridge-2026-09-26`在`1df01d0..2e45549`的N4增量按显式文件补丁纳入当前C2/G主线。真实冲突保留共享气嘴的帽区包含检查、绑定等式的seed联合投影与目标时刻、G连接段势能和耗散，同时接入N4的逐岛seed、部分提交、冻结损失、F4重建与Q79真实窗口退让。分岛seed和冻结体静态重解现在也把绑定目标时刻传给联合投影；自动入口仍由`automaticSeedDeferralEnabled=false`关闭。`World2FixedScene`合并显式G参数、当前充气气体与N4开关，Q79重试后才提交显式层级元数据。七份原型/Package源码镜像7/7一致。

合并态`FixedSceneFrameTests|SeedDeferralPolicyTests|SeedDeferralRetryTests`为82/82通过，原始输出`math/n4-merged-short.log`；连接与App候选相邻短门`ConnectionBandTests|ConnectionRestorationTests|World2BackendCandidateTests`为11/11通过，原始输出`math/n4-g-adjacent.log`。独立轨的N4每项定向门、变异脚本和原始日志已复制到`phase3-product-bridge-2026-09-26/`，其中完整边界见该目录README第四十八检查点。合并态没有运行全部红控或真实桌面长动态。真实round原有绝对残差约-2.23e-4J仍未归因；F3冻结窗口的提交时序等待需求方裁决；自动产品入口及App权威切换继续关闭。此处只是本地高难集成检查点，不是N4发布验收。

## G连接珠子链的2.x离屏视觉状态

2.x产品场景为每根G连接按稳定带ID维护1.x的`RopeChain`八颗视觉珠子，在一帧物理状态提交后推进一次，不把珠子位置施力回气球。视觉链使用已提交端点、建连自然长度、当前松弛设置、重力、每秒0.4速度保留率和12轮单向长度投影；零子步建连可立即读到直线初态，断连删除链。球窗目标暂时缺席时快照珠子点为空，带的物理失活语义不变；同一稳定ID回来时从当前两端重建视觉链，避免把缺席期间的旧珠子错误连向新窗口。定向短门核对球球八点、断开后消失、球窗缺席为空与恢复后八点，2/2通过，原始输出`math/rope-visual-short.log`。真实App渲染、动态垂坠画面和Q10关闭/切Space事件分流尚未验收。

## 2.x产品退避控制入口

此前`World2FixedScene`未在构造的World里启用P3-H退避控制器，因而`setLayer(sticky:false)`的「仅单次移层」和`setRetreatDisabled`无法按产品语义提交。本批按`PhysicsSettings`的三种退避阈值、遮盖阈值/回滞、前后层开关及后层概率初始化P3退避，打开已实现的窗口分离势；`applySettings`变更这些字段时更新内核退避设置。产品命令改走`World.commandLayer`，并接入逐球`setRetreatDisabled`。真实round单球短门先单次移到前层并确认`layerIsExplicit=false`，再禁用退避，下一物理段回普通层且已提交读数为禁用，1/1通过。默认退避开启后的`FixedSceneFrameTests|World2BackendCandidateTests`为39/39通过；设置更新后单门与帧原子性门2/2，日志`math/product-retreat-adjacent.log`、`math/retreat-settings-short.log`。长动态退避、实际窗口扫入与App画面未验，完整权威切换仍不可用。

## C2/G三球候选并入N4主线

从独立分支`codex/v2-c2g-solver-2026-09-27`的`39d8557..2b56504`只纳入World候选、原型短门和证据，不把该分支较早的产品桥源码覆盖当前N4合并态。新增的结口链端接触势恢复Q81要求保护的颈根接触；三球绑定时，仅对round网格实际选中的12个边界点施加随体颈区预变形势，避免结口靠拢后在颈根零时刻碰撞处耗尽外层迭代。纯链端修正单独在第134帧失败，组合才跑完，负对照见`phase3-p3g-connections-2026-09-26/README.md`。

合并态Swift6优化构建首次因旧WorldTests夹具只拆两项变质量返回值而失败；N4现在返回总量和逐球量，已把夹具改为按字段读回，没有修改物理实现。原始失败及成功编译日志`math/c2g-merged-build-initial-fail.log`、`math/c2g-merged-build.log`。C2K、C5s、C5d、C5、C2G1、C2G2、C2G4至C2G7短门10/10，合并态三只round从0.3m汇合的C2G3 161帧1/1通过，默认拆分深度3下0拆分、0失败outer、终点结口残差6.23e-18m、最大单帧超量0.858mm、已提交段CPU18.45s；原始输出`math/c2g-merged-short.log`和`math/c2g-merged-three-round.log`。Package连接读回短门1/1，`math/c2g-package-connection-short.log`。七份原型/Package源码镜像7/7一致。

候选仍约为模拟时长的十余倍，末段中间颈宽6.91mm高于5.46mm目标，尚未做其它形状和三球汇合后抓取、氦气、窗口同时受载，也未建立N4部分提交与G连接的逐岛能量账。因此保留候选门控，不能视作P3-G产品完成；独立性能轨继续拆分耗时来源。

## 2.x启动恢复命令与非显式退避层存档

`World2FixedScene`现在接受App启动所用的`restoreBalloon`命令，在同一出生队列中按每tick出生上限插入。恢复时采用存档的质心、相对标准气量、单一气体、打结、自动充气、颜色、图案、层级、退避禁用和Q73有效尺寸；恢复一只氦气球后还原原来的`nextGas`，所以随后普通出生不会被误改为氦气。非显式的非普通层在恢复时登记「出生或存档恢复在后层」返回路径，2.x独立存档现也允许保存这一状态。Q71覆盖值或与当前形状设置不同的出生默认值仍明确拒绝，混气只能走`restoredWorld2Scene`的2.x独立存档入口，不能由单物种`restoreBalloon`命令伪造。

`FixedSceneFrameTests.testRestoreCommandPreservesLegacyGasSizeAndNextGasSelection`与`PersistenceAndIPCTests.testWorld2MixedGasArchiveRoundTripAndLegacySingleGas`合计2/2通过；原始输出`math/restore-command-short.log`。未接入App的自动保存与启动恢复权威切换；真实屏幕重配、Q71、长期退避回归及全量红控均未验收。

## Q10已确认消失窗口的断链增量

独立检查点`80de232`已并入当前分支`b41836e`。曾追踪窗口离开可见表时，`WindowTracker`查询完整CG窗口表；仅完整表也没有原ID时发一次性`removedWindowIDs`，App在锁内保留到物理帧，插值器透传，1.x与2.x只断相应窗口的橡皮筋。2.x不足一子步时保留事件到实际提交，切Space暂时不可见仍保留失活连接。独立轨14/14短门和具体限制见`phase3-q10-window-lifecycle-2026-09-27/README.md`；与上一节恢复命令合并后的相关门5/5，原始输出`math/q10-restore-merged-short.log`。

最小化后若窗口仍在完整CG表中，现有公开AX元素无法可靠按CG窗口ID映射，连接会继续失活而不会解除。因此Q10的最小化要求和真实桌面Space矩阵未达标，不能据此切换App权威循环。

## C2/G三球稀疏回代批量优化

独立性能检查点`29dc1b0`已并入当前分支`db362f3`，并把原型`Kernel.swift`的同一增量同步到Package。它对相同K0稀疏因子一次传入全部Schur右端列，替换每列一次`SparseSolve`；未改变线性方程、接触门或CCD判据。优化构建同条件C2G3 161帧墙钟20.48s降到16.47s，回代7.752s降到3.960s，已提交段CPU18.898s降到14.956s，0拆分、0失败outer；最终原型11项定向门11/11，详细剖析及原始日志见`phase3-p3g-connections-2026-09-26/README.md`。同步Package后编译并跑恢复及Q10相邻短门2/2，原始输出`math/c2g-batched-package-short.log`。

CCD约6.63s现为最大成本；161帧仍需16.47s，远非实时。三球中间气嘴宽6.91mm仍高于5.46mm目标。此批只是等价计算提速，不是P3-G产品证书或默认连接参数裁定。

## N4圆球首段残差的只读拆解

在`Tests/BalloonWorld2Tests/SeedDeferralRetryTests.swift`的`testN4GasMassResidualMatchesUnchangedGasAndPlainControls`中，临时于`advanceSegment`返回后逐岛打印`storedStart`、`storedEnd`、动能首末值、输入、耗散、冻结损失与`ledgerResidual`。测试探针编译运行1/1通过，原始全量输出保存在`math/n4-plain-row-probe.log`；临时打印和后续三段探查代码已移除，正式测试源码保持原样。复核时在该测试的`return zip(piece.islandEnergy, piece.islandKinetic)`前打印`piece.islandEnergy[index]`、`piece.islandKinetic[index]`的上述字段即可重建。三段探查未得到已提交段，不作为结论。

在无气体、零重力、两只round初速0.2m/s的首个1/240s段，每只round的储能从约`2.343473e-4J`降到`1.221447e-6J`，动能约`5.600000e-5→5.600031e-5J`，已记耗散约`1.008197e-5J`，无输入，残差约`-2.230436e-4J`；失败薄条岛冻结损失`0.025J`恰抵其动能降幅，残差0。故round残差主要伴随首段约`2.331259e-4J`的储能释放，且在未注册气体对照中已存在；不能归因于新增的换气或逐岛归属。是否属于隐式Euler离散损失、初始非平衡形态或遗漏的既有账口，仍需用针对当前参考形态的能量变化与二阶余项核对；本读数不证明绝对残差可接受。N4产品自动入口继续关闭。

## C2/G流式CCD候选未采用

独立实现尝试在连续碰撞检测中流式筛选候选对，保留原判定语义。W48随机覆盖和非有限数回退门1/1通过，三球C2G3仍完成161帧、0拆分、0外层失败，但优化构建同条件墙钟从基线16.47秒增至18.20秒，已提交段CPU从14.898秒增至16.492秒。仅有各一次计时，无法排除计时噪声，但没有显示提速；补丁不并入生产。原始日志、候选补丁和口径见`math/c2g-ccd-stream-rejected/`。C2/G性能与中间颈宽仍未过产品门。

## Q83 F3冻结窗口提前暂缓检查点

F1拆分已耗尽且部分提交因冻结岛遇真实窗口失败时，只检查属于冻结岛、段初严格合法、此前已加入的球窗对。如果冻结的球体在该段末与窗口相交，或窗口路径在两端合法的情况下穿过球体，就在提交前将这一对转为延迟加入，并从完全相同的已提交段起点重算；重算失败还原队列。静态障碍、显示器软墙及其它对不参与本选择，重算继续走原接受检查与能量账。实现位于原型和Package的`World.swift`，七份源码镜像7/7一致。

`SeedDeferralRetryTests.testF3DefersOnlyTheFrozenWindowPairBeforeTheImpossiblePiece`在窗口停于冻结球内部与窗口穿过冻结球但两端合法两例中检查提交、冻结位置、仅受影响对延迟、另一只球的已加入对保持不变及有限的释放能量和路径外功，1/1通过。`testN4FrozenWindowIngressCannotUseAnInfiniteNextStartRelease`继续直接调用段入口，验证未做F3重试时两例均拒绝非法段，1/1通过。命令使用`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-f3-q83-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-f3-q83-spm-cache swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-f3-q83-build --filter <上述测试名>`；原始输出分别为`math/f3-early-deferral-test.log`、`math/f3-conservative-regression.log`。首次未设置可写Clang缓存而未进入编译的输出另见`math/f3-early-deferral-initial.log`。

同一冻结岛在同段遇两扇窗口时，初版逐对重算会重复点名已排队暂缓的第0对，导致整段仍以`obstacleIntersection`回滚；原始失败输出为`math/f3-two-window-initial-fail.log`。选择器现在跳过已在队列中的对，最多尝试球数乘窗口数次，每次只新增一对，只有最终重算提交才保留这些转移，否则整体恢复原队列。双窗口同段穿入门1/1通过，原始输出`math/f3-two-window-test.log`。最终合跑`SeedDeferralRetryTests/testF3|SeedDeferralRetryTests/testN4FrozenWindowIngress`为3/3通过，原始输出`math/f3-three-gates-final.log`；七份World镜像7/7一致。

另用同一冻结薄条和真实窗口走三段：第1段窗口穿入并转延迟，第2段移出但段初尚不合法所以继续延迟，第3段起点严格合法后重新加入，核对`deferred→admitted`转移及累计时间，1/1通过。原始输出`math/f3-readmit-test.log`，定向门为`SeedDeferralRetryTests.testF3DeferredWindowReadmitsAfterItsPathLeavesTheFrozenBody`。

此处只证明单窗口、双窗口及短时恢复的薄条夹具。真实窗口长时间拖移、组合受载及产品观感尚未验收；N4产品自动入口保持关闭，不能据此称2.x产品循环完成。

## N4真实round首段残差拆解

既有N4无气体圆球对照的每球首段残差约-2.23e-4J，此前只知道它随初始储能释放出现，没有证明属于哪项。对同一夹具的每球已提交段计算隐式Euler速度变化损失`D_v=0.5Σm|v1-v0|²`，并沿实际位移用中心差分求段末储能方向导数，得到非线性余项`B=∇E(x1)·(x1-x0)-(E(x1)-E(x0))`。无输入时隐式Euler的账本残差应为`-(D_v+B)`；本门以1e-10J绝对容差核对。储能方向差分的比例步长为1e-3，整个试探只在诊断副本上求值，不改变已提交世界。

`SeedDeferralRetryTests.testN4GasMassResidualMatchesUnchangedGasAndPlainControls`新增这一核对。1/240秒时每球残差-2.230436e-4J，`D_v`约3.074e-10J，`B`约2.230433e-4J；1/480秒时残差-2.135021e-4J，`D_v`约1.147e-9J，`B`约2.135010e-4J。最大非刚体位移分别约0.172mm和0.168mm；把起点整体按已提交平均位移平移，储能与起点相同。定向门1/1通过，最终原始输出`math/n4-round-residual-identity-final.log`，前两轮只读拆解输出`math/n4-round-residual-decomposition.log`、`math/n4-round-residual-rigid-comparison.log`及`math/n4-round-residual-bregman.log`。复现命令：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-f3-q83-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-f3-q83-spm-cache swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-f3-q83-build --filter SeedDeferralRetryTests/testN4GasMassResidualMatchesUnchangedGasAndPlainControls`。

这一笔残差主要是该强非线性参考形态在首段释放储能时，隐式Euler已知的数值耗散余项；在此夹具中没有同量级漏记输入或耗散。它不能推出更长时间、多球接触、气体和窗口输入下的残差界限，也不能替代产品观感或自动兜底验收。

## N4离屏产品实验入口

`World2FixedScene`原有显式参数`automaticSeedDeferralEnabled`默认false；现在只有传true时才同时设置`WorldConfiguration.productIslandSeed`和`productIslandCommit`。此入口运行同一World里的Q79无解选对、F1额外有界拆分、F2冻结、Q83 F3提前暂缓及F4重建；失败仍由`World2SeedDeferralRetry`恢复整帧前状态。App当前构造`World2BackendCandidate`未传true，正常循环仍使用1.x权威快照，所以本批没有打开产品默认自动让位。

先用真实窗口进入冻结薄条的短例比较`diagnostics=.none`与账本开启，两边已提交位置、速度、配对状态逐位相同，`SeedDeferralRetryTests.testF3ProductDiagnosticsOffMatchesLedgerOnState`1/1通过，原始输出`math/f3-product-diagnostics-parity.log`。再以真实round资产比较显式入口开关两路的首个固定步，均成功且渲染顶点与质心相同，`FixedSceneFrameTests.testExperimentalIslandCommitOptInAdvancesARealRoundWhileDefaultRemainsOff`1/1通过，原始输出`math/n4-opt-in-round-smoke.log`。首次测试夹具误读帧体的顶点字段，未编译的原始输出`math/n4-opt-in-round-initial-compile-fail.log`；修正后才进入测试。相关场景门`FixedSceneFrameTests|SeedDeferralRetryTests/testF3ProductDiagnosticsOff`合跑39/39，输出`math/n4-opt-in-adjacent.log`。七份World镜像7/7一致。

这些短门没有在真实round上触发F2/F3，也没有覆盖持续窗口拖移、F4长时触发、可见交叠时长、App真实画面及整机性能。此实验入口继续默认关闭，不作为2.0.0自动让位验收。

## Q83两扇窗口整段穿越的F3补门

新短门把两扇真实窗口分别从冻结薄条左侧移到右侧，段初与段末的两对接触都严格合法，只有整段路径穿越。旧F3双窗口门只覆盖段末穿入。初版在第1对排队暂缓后仍返回`acceptPathContact`并整帧回滚，原始失败`math/f3-two-swept-window-short.log`。只读探针`math/f3-two-swept-window-retry-probe.log`确认：首次失败的冻结岛为`[[0]]`，首次选中窗口1；第1次暂缓重算仍因窗口0穿越而失败，但选对器返回nil。原因是排队暂缓要到重算的段首才改变已加入状态，选对器再用当前已提交状态做CCD时仍把窗口1当成最早的穿越事件，遮住了窗口0。

`frozenWindowIngressPair`现在只在选对用的World副本中将已排队暂缓的球窗对排除，再做该冻结球的整段CCD；原World、段首开关能量、求解与接受检查均保持原路径。重算提交后才保留队列，失败仍按F3原有原子回滚。双窗口整段穿越门与原F3四门合跑5/5，日志`math/f3-swept-regression.log`；`scripts/dev/check-world2-snapshot.sh`核对七份源码一致，`git diff --check`通过。复现命令：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-f3-swept-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-f3-swept-spm-cache swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-f3-swept-build --filter SeedDeferralRetryTests/testF3`。

此门仍使用薄条制造冻结；真实round持续受载、长时间窗口拖移与App画面没有因此得到验收。独立Cursor分支`codex/external-world2-snapshot-2026-09-27`从本次修复之前的`e3c799d`建立，只负责2.x产品快照与退避诊断；本主线集成时保留了这里的F3修复。

## F1拆分先于F2冻结的执行顺序

复核`advancePiece`发现实验性`productIslandCommit`原先在第0层只要求一个岛失败且盒复核通过，就允许其余岛提交、失败岛冻结。因此产品即使有普通三层拆分和F1额外预算，也可能在第一次大段失败时直接F2；此前F1短门没有同时打开`productIslandCommit`，未覆盖这个分支。现在由`advancePiece`在段求解前依据普通拆分深度及剩余F1预算计算`allowPartialCommit`，仅在两种拆分均不可用的叶段允许部分提交；Q79在第3层的选对重试也使用同一限制。直接调用`advanceSegment`的独立诊断门维持默认允许部分提交，原有的F2账本与F3夹具语义不变。实现同步到Package与原型的`World.swift`。

新门`testF1SplitsBeforeProductIslandFreeze`使用一只会失败的薄条与一只远处薄条、`maxSplitDepth=1`：整步先拆为两个第1层段，再出现失败岛冻结，1/1通过，原始输出`math/f1-before-f2-short.log`。`testF1ExtraBudgetIsUsedBeforeProductIslandFreeze`同时开启逐岛seed、逐岛提交和额外预算2，受挤压窗口夹具确实耗用2个额外段并走到第4层，冻结若发生只允许在第4层，1/1通过，原始输出`math/f1-extra-before-f2-short.log`，测试运行约29秒。F3五门与真实round实验入口短门合跑6/6，日志`math/f1-f3-product-regression.log`。本段当时未测真实round持续受载或最终手感，Q77有界后备档在后续检查点才实现，自动产品入口始终保持默认关闭。

## Q77 F2之前的有界未收敛提交检查点

普通三层拆分和F1额外预算用尽后，实验性产品入口先尝试一次有界后备档，再交F2逐岛冻结。后备档从该叶段的精确已提交起点复制World，仅在这个副本中使用旧`commitAtCap`求出候选；仍须通过原几何接受检查。当前只允许整个World恰好为一个岛且该岛因配置的outer上限（产品默认64次）仍未收敛的候选，以免另一岛的大耗散掩盖此岛的正能量增量。最近一次Newton位置修正须不超过1e-5m，正向未解释能量残差须同时不超过1e-5J以及段初动能的2%加1e-9J。残差计算含动能、储能、重力做功及候选的已记输入和耗散；负残差不构成额外能量上限违例。无论候选为何拒绝，副本状态都不提交，随后按F2、Q83 F3的原路径重算。默认和App当前入口均关闭；只有显式`automaticSeedDeferralEnabled=true`才设置此策略。

两项薄条短门检查：故意把outer上限设为1且给出较大未收敛速度，宽松策略的候选与直接诊断`commitAtCap`的位置、速度逐位相同；严策略拒绝后F2保持原位。标准策略对末次修正约2.06e-6m的微小速度候选提交，对约1.59e-3m的较大速度候选拒绝并冻结。与F3五门和真实round实验入口合跑8/8，原始输出`math/bounded-regression-short.log`。此前为寻找夹具或修复「F2先于候选提交」所得的失败与探针原始输出保留在`math/bounded-leaf-probe.log`、`math/bounded-leaf-probe-2.log`、`math/bounded-census-probe.log`、`math/bounded-replay-probe.log`，不能当成通过证据。

对已知的100/100摩擦挤压第75帧另做只读对照：第74帧后三路状态哈希均为`708f1813bc592a39`；第75帧旧的无界到预算即提交对照返回`completed`，原规则因outer预算用尽失败，有界入口没有提交任何未收敛候选，改由F2冻结岛`[0,1]`后完成。原始输出`math/bounded-fd5-probe.log`，临时WorldTests增量`math/bounded-fd5-probe.patch`。这个对照证明该已知危险帧没有走有界后备档，不证明所有摩擦周期都能被拦住。

`WorldSegmentDiagnostic`记录本次候选末次修正、能量残差和允许值；`World2FixedScene.Frame.boundedCommits`在实验入口逐段公开这些已提交值，供开发包记录。新增帧字段后的有界两门和真实round开关门合跑3/3，日志`math/bounded-frame-readout-short.log`；本门只核对无后备提交时列表为空，有提交时的数值由World层短门核对。又在上限1次、微小速度的已接纳薄条夹具中，以相同起点和64次收敛参照比较，全部顶点最大速度差为6.556637933259084e-6m/s，低于该夹具设定的1e-4m/s对照门，原始输出`math/bounded-reference-comparison.log`。这只是一个人工低预算短例。末次Newton修正是剩余位移的操作性代理，**不是**与精确收敛解之间距离或额外回弹的数学上界；没有产品上限64次触发场景的收敛参照或画面测量，因此不能宣称Q77要求的「额外回弹存在但比例小」已经验收。真实round持续受载、长窗口拖移、开发包可见回弹与能量曲线仍待测，自动入口保持关闭。
## 2.x已提交状态到产品快照的读回

Cursor提交`7a21922`已在当前高难主线与Q83 F3、F1拆分顺序及Q77有界后备档合并。原分支7/7短门仍是独立证据，合并态短门另行记录。窗口移除后退避致压索引与稳定ID可能失配，原Cursor工作树正在续修；在修复合入前，遇该状态仍明确拒绝整份快照。

`World2FixedScene.renderRetreatDiagnostics()`从已提交的退避原因、计时、轮廓和窗口读数生成逐球`RetreatDiagnostic`。进入帧号和致压窗口的稳定ID在该帧提交时记下：挤压、遮盖、压扁走控制器的`.retreat`事件，仅单次移动和后层出生不发这个事件，但致压窗口为空，于是用该帧提交前的产品tick补记。这个tick与1.x在`tick`自增之前赋值的口径相同。原因「仅单次移动」单独写出，不并进「挤压」。返回是否成立调用`P3RetreatController.returns`，不另写一套判据。

`renderWorldSnapshot()`把气球、连接、共享气嘴、气体使用列表、上述诊断和本帧墙钟步长收成一份`WorldSnapshot`。下面任一情况抛错，调用方拿不到对象：还没有成功返回过的`step`、退避中的球没有进入记录、致压窗口索引已经对不上进入时的稳定ID、活动连接没有珠子链、读数非有限。窗口缺席时珠子点为空，这是设计I节写明的状态，不是用空数组代替缺失的链。

三个0是已定义常量，不是缺测填零。`speedLimitRemaining`和`normalLayerEntryRemaining`对应第三阶段设计I节和P3-H控制器写明的「2.x没有退避限速」。`frameDisplacementClampCount`对应同一节「2.x没有位移夹取，恒为0」。没有已提交显示器时，拥挤度按1.x同一函数返回0。有显示器时，分子是`World.standardArea`乘`PhysicsWorld.crowdingSafetyFactor`，分母是显示器面积减去普通层窗口并集；并集调用`PhysicsWorld.rectUnionArea`，因此把该方法改为public，没有复制算法。这个分子是2.x标准参考净面积，不是1.x各非喉道区域标准面积之和。

命令：

`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-snapshot-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-snapshot-spm swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-snapshot-build --filter 'World2SnapshotReadbackTests|FixedSceneFrameTests/testExplicitConnectionCommands|FixedSceneFrameTests/testWindowBandKeepsStableIdentity'`

原始输出`math/world2-snapshot-readback-short.log`。编译98.48秒。XCTest选中7项，0失败，测试2.742秒：`World2SnapshotReadbackTests`5/5（未计步拒绝、正常球、有显示器时拥挤度为正、仅单次移动的进入帧号与下一帧返回、窗口缺席清空珠子再出现后重建、空气加氦气少数派），既有`testExplicitConnectionCommandsReadCommittedEndpointsAndSharedNode`和`testWindowBandKeepsStableIdentityThroughCompactionAndTrackingGap`2/2。日志末尾另有Swift Testing运行器「0 tests」，因为这批用例不在该框架里；XCTest结果以上面7项为准，进程退出码0。

未完成边界：

- App正常循环仍由1.x`PhysicsWorld`写权威快照。`World2BackendCandidate`没有改为把这份快照交给渲染。
- Q71逐球覆盖，以及与当前形状默认不同的出生默认，仍被命令拒绝。快照里`neckSoftnessOverride`为nil，表示没有已提交覆盖。`neckSoftnessDefault`读场景里冻结的形状默认。
- 液体体积非零仍拒绝。`liquidSurfaces`保持nil，表示没有液面，不是空数组。
- 控制器的`crowded`读数仍恒为false，所以拥挤原因不会被提交。上面的拥挤度只进诊断，不回写求解，返回判据也不改用这个比值。
- 窗口移除后，求解器不重编号退避致压索引。当时读回若发现索引对不上进入时的稳定ID，整份快照拒绝。下一节改为按稳定ID读回，不再因此拒绝。`World.removeWindow`仍未改。
- 当前`WorldSnapshot`没有`achievedTimeScale`和`interiorVertices`，本次不加字段。
- 未跑全量红控、真实窗口长时间拖移和App画面。N4自动入口仍关闭。P3-D2a、颈部资产和红控门限未改。

## 退避阻挡窗口按稳定ID读回

上一节在窗口表压紧后，用控制器里留下的旧索引去对当前`windowIDs`，对不上就拒绝整份`WorldSnapshot`。求解器仍保存进入时的索引，`World.removeWindow`不重编号，本次也不改`World.swift`。读回改为只用进入那一帧记下的稳定窗口ID。当前窗口表里的每一行先换成同一行的稳定ID，再交给`P3RetreatController.overlapRatio`和`returns`。旧索引不会选中压紧后占住该位置的另一扇窗口。

真实缺席沿1.x诊断合同：`blockerIDs`保留进入时的稳定ID；`blockersStillTracked`只含现在还在表里的那些；重叠只把这些仍在表里的阻挡窗口的当前矩形加进去。阻挡窗口不在表里时，重叠和为0，因为没有可测的矩形，不是把0填进一个未知窗口。返回是否成立仍走`returns`，所以遮盖在最短停留未满时即使阻挡窗口已经不在，`releaseSatisfied`仍为false。原ID重新进入追踪表后，按新索引上的稳定ID重新计入，不恢复旧索引。

短门用一只真实round、重力0、只开后层退避。窗口10和30远离球，窗口20盖住球的包围盒并保持延迟加入，约0.6秒后提交遮盖，阻挡ID为20。随后用1/240秒的三步：去掉窗口10、去掉窗口20、再把20接在30后面插回。

命令：

`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-snapshot-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-snapshot-spm swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-snapshot-build --filter World2SnapshotReadbackTests`

原始输出`math/retreat-blocker-identity-short.log`。`World2SnapshotReadbackTests`6/6，0失败，测试12.003秒。其中`testRetreatBlockerIdentitySurvivesEarlierRemovalBlockerRemovalAndReturn`10.351秒：前一窗口移除后阻挡仍是20且重叠大于0.2，阻挡窗口移除后ID仍是20、仍追踪列表为空、重叠为0、尚未满足返回，原ID回来后仍追踪20且重叠再次大于0.2。进入帧号三步不变。同组其余5项读回门仍过。日志末尾Swift Testing「0 tests」表示该框架没有这些用例。进程退出码0。未跑全量红控。

本主线纳入两笔Cursor提交后，快照6门、连接2门、有界后备档2门和F3五门合跑15/15，原始输出`math/snapshot-bounded-integration-short.log`，其中稳定窗口身份门在合并态通过。此合跑验证源码交叉处的短门，不包含App画面或全量红控。

仍未改的边界：App权威快照仍是1.x；Q71覆盖和液体液面仍拒绝；控制器的`crowded`仍恒为false，拥挤度不回写求解；窗口表行数和稳定ID表对不上时仍整份拒绝；求解器退避状态仍持有旧窗口索引，诊断读回正确不自动修复求解器的实际返回时序；N4自动入口关闭。

## 退避求解器窗口索引随稳定身份恢复

上一节只修产品诊断。求解器的`P3RetreatState.blockers`和`compressionBlockers`仍是当前窗口表的整数索引。移除前面的窗口时，幸存阻挡窗的旧索引可能指向后一扇不相关窗口，影响控制器判断返回普通层。现在`World.removeWindow(at:)`调用`WorldRetreat.removeWindow(at:)`，对两组索引同步删除移除项、压紧更高项。产品层保留进入退避时的稳定窗口ID，每次更新窗口表后、求解前，把仍追踪的阻挡窗重绑到当前索引；原ID暂时缺席时控制器索引为空，原ID重新追踪时恢复。窗口表与球表不一致时整帧拒绝，没有半提交。

短门在真实round遮盖退避场景复用上一节的窗口10、20、30。初始控制器索引[1]对应稳定ID20；移除前窗10后为[0]；目标20缺席时为[]；20以新位置重新插入后为[1]。产品诊断全程仍记录阻挡ID20。辅助门直接核对阻挡和挤压阻挡两组索引逐次压紧与删除。命令：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-bounded-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-bounded-spm-cache swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-bounded-build --filter 'World2SnapshotReadbackTests/testRetreatBlockerIdentity|SeedDeferralRetryTests/testRemovedWindowReindexes'`。原始输出`math/retreat-controller-window-rebind-short.log`，XCTest2/2，0失败，退出码0；`scripts/dev/check-world2-snapshot.sh`确认七份World源码镜像一致。

这证明求解器索引与当前追踪表一致，尚未测最短停留后的真实返回时序、长时间拖移及App画面。拥挤触发仍恒为false，N4默认入口仍关闭，App权威循环仍是1.x。上一节「求解器仍持有旧窗口索引」是修复前的历史状态，以本节为准。

## 显示器可用面积接入拥挤退避控制器

此前`World2FixedScene.renderRetreatDiagnostics()`能算出拥挤度，但`World.retreatReadings`给控制器的`crowded`始终为false，因此不会以「拥挤」原因退避。本次在每次物理步的窗口更新后、退避控制器运行前计算同一比值，并在候选World中设置布尔输入。分子取普通层或因拥挤退避、且未贴住未移除气球中的最大一只2.x标准净面积，乘现有安全系数2；分母取全部显示器允许区域减去普通层窗口矩形并集。窗口在步前按本帧目标时间的矩形计算，使新窗和拖移窗不晚一帧触发。无显示器、无合格球、区域面积过小等边界沿既有诊断合同返回0；候选求解失败不提交布尔状态。原型直接构造World时默认false，因为它没有产品显示器区域输入。快照诊断复用同一个计算函数，在已提交时间取窗矩形。

真实round短门用刚好容纳标准轮廓的狭窄显示区域，先确认拥挤度大于1，持续推进直到控制器以「拥挤」原因退到后层；随后把显示区域扩大到4m×4m，下一帧拥挤度小于1并回到普通层。定向命令：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-bounded-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-bounded-spm-cache swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-bounded-build --filter 'World2SnapshotReadbackTests/testCrowdedDisplayFeedsRetreatControllerAndReleasesWhenAreaReturns'`。原始输出`math/crowding-prestep-short.log`，1/1通过，运行11.218秒。此前首次构建时测试断言把后层写成不存在的`.back`，编译失败；改成产品枚举的`.behind`后才得到上述运行结果。

此短门只证实拥挤原因和返回通路，未测多球、多窗、长时间拖移或App真实画面。Q10窗口生命周期及App权威2.x循环仍在独立轨；N4自动入口仍默认关闭。

同组`World2SnapshotReadbackTests`随后合跑7/7，0失败，测试25.193秒，原始输出`math/crowding-snapshot-regression-short.log`；七份World源码镜像7/7一致。此合跑只覆盖已有快照和退避读回门，不替代多球与多窗动态验收。

静态复核后补齐一处帧末诊断口径：若某球在物理步已提交后被删除，`World.retreat.crowded`仍是本次控制器运行前的输入，而快照当前可用面积的最大球集合已变化。`renderRetreatDiagnostics()`的返回判据现在把当前已提交拥挤比值写入只读的稳定ID读数副本，物理控制器下一步仍照原路径读取新比值。拥挤与窗口身份两门复验2/2，原始输出`math/crowding-final-short.log`。该帧末删除差异尚无独立动态夹具，不能从这两门推断所有删除组合已验证。

## 候选步进带回完整快照

`World2BackendCandidate.step`在场景成功推进、且没有拥挤出生的自交缺口之后，调用`World2FixedScene.renderWorldSnapshot()`。成功结果是同一提交状态的`Frame`和完整`WorldSnapshot`。读回抛错时走原有`fellBack`：候选场景被清空，调用方拿不到帧，也拿不到半份快照；下一拍为`inactive`。场景求解失败仍是`2.x frame rejected`，快照失败是`2.x snapshot rejected`。`AppDelegate`仍只用1.x的`world.step`快照做权威渲染，只在候选`fellBack`时记日志。默认构造不传连接参数，所以未定的橡皮筋命令仍会停掉候选；测试要读连接时必须显式传入`ConnectionTuning`。

短门覆盖能直接造出的状态：两只球的ID、空气加一次氦气后的逐物种列表、仅单次移到前层的退避诊断、显式参数下的球球橡皮筋八点。快照失败用一次`setGas`把内容换成已注册的自定义气体，再从产品注册表去掉该气体，下一拍读回因认不出物种而停止。没有为了失败去改已提交摩尔数。

命令：

`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-snapshot-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-snapshot-spm swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-snapshot-build --filter World2BackendCandidateTests`

原始输出`math/candidate-snapshot-short.log`。Cursor独立分支上的`World2BackendCandidateTests`6/6，0失败，测试2.831秒。其中快照成功门1.214秒，读回失败后的原子停止0.130秒。日志末尾Swift Testing「0 tests」表示该框架没有这些用例。进程退出码0。未跑全量红控。此Cursor提交未改`World.swift`、颈部资产和物理门限；当前集成主线已另行修复World退避状态。

这次短门没有覆盖的产品命令：`restoreBalloon`、`removeBalloon`、除`once`以外的充放气模式、`inflateHoldBegin`、`inflateHoldSet`、`inflateHoldEnd`、`autoInflate`、`openNozzle`、`tieNozzle`、`surfaceForceBegin`、`surfaceForceMove`、`surfaceForceSet`、`surfaceForceEnd`、`dragBegin`、`dragMove`、`dragEnd`、`pin`、`unpin`、`connectToWindow`、`bindForever`、`disconnect`、`setLayer`的显式锁定、`setRetreatDisabled`、`setNeckSoftnessOverride`、`setColor`、`setDecor`、`applySettings`、`setOverloaded`、`pause`、`resume`。无显式连接参数时的`connect`仍按旧合同停掉候选，不是成功读数。

拣入当前主线后，以同一构建目录合跑`World2BackendCandidateTests|World2SnapshotReadbackTests`，13/13通过，0失败，原始输出`math/candidate-crowding-integration-short.log`。这覆盖候选快照与主线退避窗口索引、拥挤输入的交叉处，但没有让App改用2.x结果，也不构成尚未测试的命令、存档自动恢复或真实画面验收。
## N4真实round动态窗口短门

另新增显式`P3_N4_REAL_ROUND_PROBE=1`诊断，使用打包round与两扇真实移动窗口，默认每窗每帧内移6mm、共16帧、最大挤压100、退避关闭，逐帧记录提交段数、普通拆段、额外F1段、Q79种子暂缓重试、F2冻结岛、F3窗口转暂缓、F4恢复、有界提交、接触窗口ID和质心。失败帧须保持场景快照原子不变。`math/n4-real-round-6mm-progress.log`与`math/n4-real-round-6mm-xctest.log`为原始试验记录。

6mm×16帧已完成：16/16提交，定向1/1，测试用时3483.239秒。第11至16帧各有一次普通拆段；所有已记录帧的额外F1段、Q79重试、F2冻结岛、F3窗口转暂缓、F4恢复和有界提交均为0。双窗接触虽持续出现，这条轨迹没有触发N4自动让位失败链，不能作为F1至F4真实圆球闭环的证据；极长耗时也不符合产品帧率。为寻找接触速率导致的分支差异，另启动每窗每帧12mm、共8帧的独立诊断，进度和XCTest原始输出分别留在`math/n4-real-round-12mm-progress.log`及`math/n4-real-round-12mm-xctest.log`，尚未结束。

2026-09-28续跑结果：12mm×8帧也全部提交，定向1/1、1996.354秒；其中第1、3、4、5帧各普通拆段1次，第7、8帧各普通拆段2次，第2、6帧没有拆段。所有帧的额外F1、Q79重试、F2冻结岛、F3窗口暂缓、F4恢复、有界提交仍为0，不能称真实round失败链闭环。已启动20mm×8帧同夹具更高压缩对照，增量与XCTest日志为`math/n4-real-round-20mm-{progress,xctest}.log`；须读每帧`N4_REAL`结果及终点，不能把XCTest通过直接视为F1至F4触发。所有长试验只用显式诊断入口，App默认自动让位仍关闭。

20mm×8帧夹具的几何边界另按测试源码的窗口位置公式和`Resources/meshes/round.balloonmesh`标准外环计算，脚本`scripts/n4_gap_schedule.py`、原始输出`math/n4-real-round-20mm-gap-schedule.log`。标准外环宽280.522493mm，初始两窗内缘间距284.522493mm；第4帧间距124.522493mm，第6帧44.522493mm，第7帧4.522493mm，第8帧内缘交错35.477507mm。此处「间距」只是两矩形内侧竖边的水平几何量，不包含球皮形变或法向接触，不能据此断定穿透或N4分支已触发。第8帧已是两窗本身相交的极端压力夹具，其最终物理结果仍以正在写入的真实World逐帧日志为准。

20mm档已完成8/8帧提交，定向XCTest1/1、6817.281秒。第5帧6段提交、5次拆分、额外F1为2；第7帧29段提交、28次拆分、额外F1为42，仍有两窗接触；第8帧15段提交、14次拆分、额外F1为16、Q79重试1、F2冻结岛1、F3窗口暂缓2，F4恢复与有界提交仍为0，接触列表为空。第8帧两窗自身交错35.477507mm，故此结果只证明极端夹具可有限提交并触发上述分支，不证明正常桌面未穿透、F4恢复或产品帧率。原始逐帧`math/n4-real-round-20mm-progress.log`和XCTest`math/n4-real-round-20mm-xctest.log`，输入几何见同目录`n4-real-round-20mm-gap-schedule.log`。已另编译并启动同轨迹8帧压紧后8帧原路退出的真实round回程长门，显式`P3_N4_RETURN_FRAMES=8`，原始`math/n4-real-round-20mm-return-{progress,xctest}.log`仍在写，须等16/16帧、逐帧F4与接触读数后再判断恢复。N4产品入口仍默认关闭。

在`FixedSceneFrameTests`用打包round资产补了两项显式`automaticSeedDeferralEnabled=true`离屏门。单窗从球右侧连续12个1/240秒物理帧向内移动，每帧1.5mm；11帧有该窗口接触法线，质心最大位移14.0368mm，12帧均提交且完整`WorldSnapshot`可读。双窗从左右连续16帧同时内移，每窗每帧1.5mm；15帧两侧同时有接触法线，16帧均提交、快照顶点有限且与帧tick一致，最大已提交段数为1。合跑2/2，原始日志`math/n4-round-dynamic-regression-short.log`，测试用时23.520秒。另以每窗每帧2.5mm运行16帧强压缩探针，16帧两侧均接触且都提交，最大段数仍为1，但单门用时77.226秒；原始日志`math/n4-round-two-window-stress-probe.log`。正式测试源码保持1.5mm档；较早单门日志`math/n4-round-window-ingress-short.log`和`math/n4-round-two-window-squeeze-short.log`保留。

这些输入确有真实round与移动窗口接触，已提交段数显示没有F1拆段；现有帧读数没有逐岛冻结、F3暂缓或F4重建标记，不能判定这些路径是否触发。测试不能证明自动让位失败链在真实round上成功，也不证明没有边界穿透。2.5mm探针的77.226秒说明此强压缩路径远未达到实时，尚未拆解是接触求解还是N4开关带来的成本。实验入口继续默认关闭，App仍由1.x提供权威循环。

## P3-D2b局部充盈材料参考入口

`Kernel`现在可以在单个求解段接收与三态资产拓扑一致的逐顶点原始参考位置。输入先核对有限坐标、顶点数和材料三角形的方向，再原子更新三角材料度量与面积目标；非法输入不改变上一次已提交的局部参考。气量变化会清掉旧参考，避免下一段误用。未输入局部参考时继续走原有标量fill路径。

真实round短门把与普通fill相同的参考位置送入新入口，面积目标和材料应变能与标量路径完全相等；将局部参考横向放大1%时，面积目标同比变化，材料应变也改变；塌缩三角被拒绝且原值不变，换气量和显式清除都回到标量路径。`LocalFillMaterialReferenceTests`2/2，0失败，原始输出`math/local-fill-reference-short.log`；七份原型与Package源码镜像7/7一致。

这是材料层基础接口，World尚未把Q82区域fill或守恒通量结果接到它，尚无共享面积目标的δ校准或逐区域质量状态。该接口不构成P3-D2b、notes/treble充气顺序或产品观感验收，默认产品路径未开启。

## Q10窗口生命周期并入高难主线

把独立Cursor提交`24cdc9e`的窗口生命周期事件、1.x与2.x球窗断链处理及原始证据并入当前主线。`PROJECT_STATUS.md`和进展记录的文本冲突保留两边信息；源码自动合并。关闭和最小化只有在拿到明确的稳定窗口ID事件时才断链；完整窗口表仍含该ID的离屏、查询失败或切Space式暂时缺席均保留连接；同一帧仍在表内时取消终止事件，解除先于求解器窗口索引压紧。上述是已确认事件的处理能力，不表示macOS已可靠提供所有事件。

本主线合跑`WindowLifecycleEventTests|WindowFrameInterpolationTests|WindowTrackerLayoutTests|WindowLifecycleSceneTests|World2BackendCandidateTests`，38/38通过、0失败，原始输出`math/q10-merged-adjacent-short.log`。最小化与`orderOut`在现有CoreGraphics字典中不可区分；自有窗口释放并关闭后5.0秒仍在完整列表。自动最小化与进程仍在时的关闭识别尚缺可靠来源，Q10仍未完成。App权威快照仍为1.x，2.x候选在本检查点没有切换为正常循环。

## 2.x快照进入App的显式实验入口

新增启动参数`--world2-authoritative-backend`。只有「启动时重置气球数量」开启且2.x候选构造成功时，App物理线程才启用此实验入口；已有存档需要恢复时仍留在1.x，因为2.x混气存档虽然能独立恢复，尚未接进App启动及释放重建。默认启动和原有`--world2-candidate-backend`仍由1.x快照驱动App。

实验入口每步先要求2.x候选提交完整`WorldSnapshot`，随后在同一物理线程从同一场景生成完整2.x存档。只有两者均成功，才把快照与存档在同一把锁下发布：绘制、交互命中、安静判定与IPC取这份2.x快照；定期及退出保存取配对的2.x存档，保留混合气体逐物种比例。首个2.x完整帧发布后不再步进1.x影子世界。若首帧之前失败，可继续原1.x循环；已发布2.x帧后若候选或存档失败，保留最后完整2.x帧和存档，物理线程停止推进并记录原因，避免把不同世界的下一帧直接显示给用户。重建World时清除配对状态与停步标记。

Swift Package编译通过，原始输出`math/app-world2-authority-build.log`；混气存档往返和候选完整快照相邻短门2/2通过，原始输出`math/app-world2-authority-adjacent-short.log`。尚未运行真实App画面、窗口变化、全部命令、释放重建或启动恢复；连接参数默认未裁决，拥挤出生仍可能使候选停止。因此该入口仅供开发验证，不能标记2.x权威产品循环完成或在2.0.0默认开启。

## 2.x混气启动恢复与移除中的存档

上一节的「仅在重置出生设置下启用」是第一检查点的限制。本批在不重置出生时读取同一份2.x存档，候选先等待App延后发出的启动恢复命令，此时1.x仍可显示启动前空场景；恢复命令到达时，候选以本帧当前窗口表构造2.x场景，读取逐物种比例、下一次充气气体等已有存档字段，并跳过1.x影子世界为这些已恢复气球排队的重复出生。成功的第一份2.x快照和存档一起进入App；后续只步进2.x。若存档含连接且产品G参数尚未裁决，显式权威入口保持关闭，由1.x按既有流程恢复。`WorldPersistence.restoreCommands`仍供首帧之前的1.x影子世界使用，候选的跳过计数与存档气球数一致。

节能「释放所有资源」时，已提交的2.x存档值先留在内存，再用于新候选场景和后续启动命令，避免异步文件写尚未完成时读到旧存档。恢复仍延后到窗口表及出生恢复命令到达。移除中的气球此前令2.x存档拒绝，本批给存档增加可选`isRemoving`并在2.x场景恢复时重建移除状态；老存档缺键按未移除处理。真实round在显示区域内发移除命令后，零子步保留移除状态，存档及恢复后的帧都读到`isRemoving=true`。

编译日志`math/app-world2-restore-build.log`；候选首次有窗口表时恢复空气+氦气、跳过重复出生并继续下一帧的定向短门1/1，日志`math/app-world2-restore-short.log`；候选全组及混气存档相邻短门8/8，日志`math/app-world2-restore-adjacent-short.log`；移除存档短门1/1，日志`math/app-world2-removal-archive-short.log`。第一次写测试时遗漏`try`，编译失败后修正，未改变实现。这些均为离屏或Swift Package短门；App真实启动、释放重建、窗口场景以及保存文件写入时机尚未实测，默认入口仍为1.x。

恢复防错：候选等待存档恢复期间只接受资产注册；若先收到气体切换等产品命令，显式退出候选，由1.x继续。恢复命令在App中同一批放入队列，候选要求这一批的数量、顺序、形状和颜色与存档一致，才建立2.x场景，避免先显示一份与实际恢复计划不同的2.x世界。异常输入短门与候选原门合跑8/8，日志`math/app-world2-restore-guard-short.log`。首次在受限沙盒运行SwiftPM时模块缓存不可写，改为已获授权的沙盒外短测后通过；先前失败输出由本次成功日志覆盖。

### 2.x连接存档的显式App实验开关

新增`--world2-experimental-connections`。只有与`--world2-authoritative-backend`同时出现时，App才向`World2BackendCandidate`传入现有测试夹具参数：`ConnectionTuning(stiffness:1,dampingRatio:0.9,activationLength:0.001,bindDuration:1,pinDampingRatio:0.9)`。单独传实验开关或仅传权威开关均不配置连接参数；缺少新开关时原连接存档仍留在1.x恢复路径。实验连接存档由候选从初始存档直接恢复。集成审查发现`configureWorld2Backend`先于`startupBalloonCommands`，因此配置时清除1.x重放待办会被后者重新写入；现改为仅在首次完整2.x快照及存档都成功后清除「启动」重放待办，若2.x恢复失败则保留它供1.x回退使用，屏幕重映射产生的非启动重放待办不会被清掉。真实App启动时序与屏幕重映射仍未实测。

短门`World2BackendCandidateTests/testExperimentalConnectionArgumentRestoresConnectedStartupArchiveAndCandidateCommands`与既有连接快照短门合跑2/2通过。它验证参数组合门控、五项参数值、带两个已连接气球的存档启动恢复、候选存档连接保留及断开命令。复现命令：`CLANG_MODULE_CACHE_PATH=/private/tmp/world2-g-app-clang-cache SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/world2-g-app-swift-cache swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/world2-g-app-short-scratch --filter 'World2BackendCandidateTests/testExperimentalConnectionArgumentRestoresConnectedStartupArchiveAndCandidateCommands|World2BackendCandidateTests/testCandidateSnapshotReportsBalloonIDsMixedGasRetreatAndConnection'`。最终原始输出`math/world2-experimental-connections-app-short-final.log`；前两次夹具调试输出也保留在同目录`math/world2-experimental-connections-app-short.log`和`math/world2-experimental-connections-app-short-retry.log`。首次全量编译耗时42.93秒，最终增量构建3.35秒，两个测试用时1.10秒。此门未启动真实macOS App，也未验证屏幕重映射、释放重建、完整命令集或产品观感。连接试验仍是显式开发入口，不选择G产品默认，不启用N4，不改变`World.swift`、Kernel、颈部或红控；这不是2.x产品连接验收。

集成修正后候选恢复与回退防错短门2/2通过，日志`math/world2-experimental-connections-app-integration-short.log`；首次集成编译中途修改`AppDelegate.swift`，SwiftPM因此拒绝继续，原始错误留在`math/world2-experimental-connections-app-integration-build-interrupted.log`，随后源码稳定时重跑通过。短门只编译App接线，未实际启动App验证1.x待办的清除时点。

## P3-D2a分配器进入BalloonWorld2模块

从独立Q82原型分支`bf2c261`逐文件复制`P3LocalFill.swift`、`P3LFTransportAllocation.swift`、`P3LFTransportNetwork.swift`到`Sources/BalloonWorld2/`。原型的`bodyRegions`由测试夹具扩展提供，生产模块中按同一公式补入`P3LocalFillMap`计算属性，使文件本身可编译。首次Package构建报未定义`bodyRegions`，修复后完整Swift Package构建成功，成功日志覆盖于`math/q82-package-port-build.log`。这三份文件仍是默认关闭的候选分配器；尚未读入颈部链SSF侧车，也未绑定Kernel材料顶点顺序、World逐段气量目标或回滚状态。编译通过不等于P3-D2a真实网格验证，当前产品物理行为未因移植改变。

## 运行中设置进入2.x候选世界

产品设置的`applySettings`在2.x场景预检中增加了有限重力、数量上限，以及`WorldGasSettings`已能表示的单次充放气、过充恢复、漏气、自动充气和气嘴放气位置。预检仍用完整`PhysicsSettings`对照阻止其它未映射字段变化；所有气体值再经现有`makeGasSettings`验证，之后在候选World上更新气体参数，只有场景步进成功才提交。气压与环境介质仍不走这条即时更新路径，保持拒绝；当时全局柔软度和球皮外力也未映射。

真实round定向门`FixedSceneFrameTests.testRuntimeGravityAndGasSettingsReachTheCommittedWorld`把单次充气量加倍，核对下一次实际进气量加倍并确认柔软度更新抛错后状态不变，1/1通过；与固定场景全组、App候选全组合跑49/49通过。原始输出`math/world2-runtime-gas-settings-short.log`、`math/world2-runtime-settings-adjacent.log`。初版断言在默认过充恢复开启时把同时发生的扣减也算作进气，失败后把夹具的恢复滑块固定为0，仅隔离待测的进气参数，未修改产品实现。完整设置页与App真实运行仍未测。

### 2.x全局柔软度接入

在设置预检中映射`PhysicsSettings.softness`，并把运行中变化传给现有`World.setSoftness`输入；2.x场景初始球（包括恢复气体状态的球）和运行中新出生或存档恢复球也采用当前全局设置。`World2ProductProbe.makeGasSettings`只把柔软度限制为有限且在0至100内，其他已存在的校准乳胶与喷嘴限制保持原样。逐球Q71颈部覆盖仍按现有未映射策略拒绝，没有新增该功能，也没有改Q71倍率。

定向短门`FixedSceneFrameTests/testGlobalSoftnessAppliesToExistingAndNewWorld2Bodies`和运行设置原门合跑2/2通过，最终日志`math/world2-global-softness-short-final.log`。验证了运行中调至0、新出生球、带恢复气体状态的构造球均在后续充气中保持形态变化小于1.1mm，柔软度50对照仍可形变；短门测试区间0.5秒过渡加0.25秒充气。初次构建为40.92秒，最终构建2.48秒，最终两项测试11.58秒。首次短门日志`math/world2-global-softness-short.log`记录了对新接线通道所做的失败探针，显示零柔软度轨迹仍有约0.45至0.98mm逐点漂移；门限只用于确认接线生效及区别50对照，不是冻结形态的产品验收。第二次短门日志`math/world2-global-softness-short-retry.log`记录了修复气体设置转换仍固定要求柔软度50后出现的失败。没有实跑完整JSON存档读写、App画面、所有形状或产品手感；Q71逐球覆盖仍未接入。

主线集成审查发现，放宽共用设置转换后，较早的单球`World2ProductProbe`会接受非50柔软度但不向World下达该命令。现由该旧探针的构造器明确拒绝非50，2.x固定场景仍接受0至100。合并态真实round柔软度门及旧探针拒绝门2/2通过，原始日志`math/world2-global-softness-merged-short.log`。
