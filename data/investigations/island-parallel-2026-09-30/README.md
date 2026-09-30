# 2.1独立接触岛有界并行

## 最新2.1产品测量结果（2026-09-30）

三条2.1测量命令均exit0，`VECLIB_MAXIMUM_THREADS=1`。round真实网格产品路径下，32帧预热后每组测120帧，共960行CSV；nearest-rank分位数由原始CSV重算，完整表格与状态门见[v2.1测量README](v2.1-product-measurement/README.md)及[重算JSON](v2.1-product-measurement/recomputed-summary.json)。独立4球p50为8.920ms(cap1)至4.705ms(cap4)，独立8球16.368ms至8.196ms；4球连接同一联合岛为16.735ms至16.821ms，没有并行收益。各配置轨迹等价，且worker上界只是预测，不证明实际线程占用。四球抓取链另以同一探针和设置比对16帧，cap1/cap4逐帧非计时状态、tick、世界时间、质心和轮廓完全相同；总step墙钟758.856/712.174ms、最大80.970/78.219ms。该小样本不是完整App或60fps验收。2.1源码已应用但尚未提交、打包，后续需完成正式包和实机性能核验。

## 核心回归与候选实现状态（2026-09-30历史记录）

当前轨迹版组合Release测试238项、1项跳过、0失败；静态边界框组合Release测试141项、1项跳过、0失败。独立600帧真实round接触trial参考A/B测试成功帧600、trial5906、lateAccept4、exhausted53为0，完整提交结果、diagnostics和particles逐位相同。[trial日志](trial-reference-600.log)。这条轨迹没有实际全拒绝53样本，53梯子仅由独立用例覆盖，不得写成轨迹中已实测该分支。

布局缓存加energy-only的600帧既有Release二进制profile显示portable比Accelerate慢，App默认后端保持不变，详见`data/investigations/startup-2026-09-30/README.md`。该历史记录写作时static-bounds 600 profile正在运行，尚无结果可报告。产品用户偏好接线与Q65逐球休眠不在本轮通过门内，不得据这些组合测试宣称正式发布或60Hz性能达标。

日期：2026-09-30。输入基线：4ca579b。实现文件：Sources/BalloonWorld2/World.swift与BoundedIslandExecutor.swift；回归：Tests/BalloonWorld2Tests/IslandParallelismTests.swift。本段为实现与验证启动前的历史记录；当前Release结果见本文开头和`v2.1-product-measurement/`。

## 接口与执行边界

WorldConfiguration.islandParallelism默认1，构造时要求1...8。实际并发数受待求解岛数量及ProcessInfo.processInfo.activeProcessorCount进一步限制。App的2.1参数由主执行者接线。单岛或实际worker只有1时保持原串行路径，包括首次失败后的提前返回。一个接触岛内的全体气球仍联合求解，密排同岛瓶颈保留。

每个worker有独占WorldPatternCache，固定步长分配任务。缓存持久保留于World派生状态，World试算副本共享该状态；只允许物理线程串行推进World，worker在同步join范围内读冻结的World值，只有自己使用的缓存可变。不能把同一个World实例放在不同宿主线程同时推进，此限制与原串行缓存所有权一致。cache容量沿用patternCacheCapacity，每lane容量相同，所以并行最大缓存内存约为串行缓存加worker数倍缓存。缓存命中只复用相同精确稀疏结构及其分解，固定输入的算术次序未改变。

worker只计算完整IslandResult。join后按原groups顺序回收结果，首次失败诊断、partial候选、islandSolves及outer顺序不依赖完成顺序。跨岛Newton路径包围盒相交后，继续沿用原代码合并并联合重算；静止失败岛复核、CCD、接受检验、分裂、能量账本、F1-F4和原子提交仍在调用线程。没有更改形状、阈值、速度限制或阻尼。

## 验证入口与待补证据

新增测试覆盖参数边界、结果顺序和lane上界、5个独立岛在缓存关闭/1条/16条容量下连续4步的位置及速度逐位对照、单岛与2球联合岛串行路径、普通提前失败与产品partial候选及诊断逐项对照，以及并行join后运动岛接近冻结失败岛的静态几何复核。CPU计时字段具有调度依赖，不用于逐位比较。原有N4/F1-F4与全套物理门仍须通过，新增回归不替代原门。

本段为并行实现早期的验证计划；该套件和统一Release验证现已完成，最新回归入口及结果见项目地图。真实release性能必须分别记录独立岛与同岛场景，原始每帧耗时留本目录，至少有commit、开始/结束时间、worker设置、body与island数量及完成/中断状态。比较同一release构建、同一输入、同一诊断配置；报告中位数、99分位和最大值。没有release实测之前只能报告实现已提供并行执行，不能报告性能提升。

剩余风险：Accelerate及portable后端的并发调用需由实际构建和逐位对照验证。单岛没有并行收益；整体分组、种子、合并复核与提交仍串行。既有clock()是进程CPU计时，并行情况下每岛cpuSeconds会包含其他worker的CPU时间，不能相加估计墙钟性能，release性能应使用外层单调墙钟计时。普通非partial路径可能提前失败，在parallel计算已完成的后序结果仅作为派生缓存活动，不进入任何诊断或状态提交。

## 产品release测量入口

任务标识：product-islands，实际运行按UTC开始时间及PID生成唯一CSV与summary.json。记录日期：2026-09-30。测试文件：Tests/BalloonWorld2Tests/IslandParallelReleaseBenchmarkTests.swift。默认跳过；必须BALLOON_ISLAND_BENCH=1且release构建才运行。World2FixedScene公开构造器增加末尾islandParallelism:Int=1，写入WorldConfiguration，产品2.0仍默认1；2.1宿主可显式传min(4,activeProcessorCount)。

一行命令：`BALLOON_ISLAND_BENCH=1 BALLOON_ISLAND_BENCH_REVISION="$(git rev-parse HEAD)-working-tree" swift test -c release --filter IslandParallelReleaseBenchmarkTests`。当前改动未提交，故working-tree后缀明确性能输入包含工作树；主执行者应另外保存git diff及构建revision以追溯。

输入是Resources/meshes/round.balloonmesh，走完整World2FixedScene产品创建、气体登记、fixed-substep、F1-F4及快照通路。1/4/8只分离岛以公开InitialBody.offset按0.5m间距放置；4只同岛同样以0.5m间距放置，通过公开connect命令形成3条橡皮筋链，连接参数与App默认相同(刚度1、阻尼比0.9、激活长度0.001m)。连接链是持续联合求解的实际可达场景，未合并拓扑，不代表密排接触场景。

每场景依次串行及有界并行(最多4worker)，分别预热32帧，再测120帧，每帧1/60s并使用4个1/240s子步。比较全部152帧的完整World2FixedScene.Frame，内含身体位置/速度、气体、层级、时钟和F1-F4计数，不含墙钟或cpuSeconds。CSV逐帧追加墙钟耗时、根据构造预测的岛数与worker上界、trajectory_equal、分裂/冻结/恢复计数；summary在每个配置结束增量保存p50/p95/p99和最大值，最终completed=true。中断时CSV已写帧保留，summary的completed=false。运行未到达完整结果或发生轨迹差异时，不可报告性能验收通过。

预计耗时取决于真实产品帧成本，8组配置共1216次场景帧(304个单球帧、608个4球帧、304个8球帧)。若场景平均帧耗时10至50ms，约12至61s，加首次release编译时间；该范围是估算，不是已测结果。同岛及单球对照应不报告并行加速承诺。以上为测量前的运行计划，实际执行结果见本文件开头的「最新2.1产品测量结果」及`v2.1-product-measurement/`。

场景修订：使用automaticSeedDeferralEnabled=false，与App默认的非实验产品路径相同。全部场景的第1只球通过公开grabBegin/grabMove持续驱动，目标点相对初始皮面点作1Hz、振幅0.005m的横向正弦运动(峰峰值1cm)，避免只测静置零力场。该负载刻意保持轻量，独立8球也只有1只持续受手输入，不能据此代表8只同时重度受挤的性能。4只连接球的0.5m初始间距避免standard几何重叠。CSV与summary的岛数及worker数明确命名为constructed_island_count_prediction和predicted_worker_count_bound，它们来自放置和连接图，不是求解器实际观测计数。性能结论必须保持这一证据边界。

## 产品与红控原型来源同步

同步前核对发现，data原型World.swift不但缺本次并行，还与4ca579b的产品World.swift存在既有漂移；Kernel.swift同样已漂移。其余5份原snapshot源相同。World既有差异含Q82三角种子诊断、可选committed-start重试、可选bounded material feedback及local-fill账本；旧Kernel缺产品World已调用的limitingFeasiblePrediction。此次以当前Sources/BalloonWorld2的实际产品版本同步World与Kernel，并复制新BoundedIslandExecutor。没有改变产品Kernel代码。同步差异原文分别保存为baseline-product-vs-prototype-World.diff、pre-sync-prototype-vs-current-product-World.swift.diff与pre-sync-prototype-vs-current-product-Kernel.swift.diff，避免把既有漂移修复归因于分岛并行。

check-world2-snapshot.sh新增helper后共8份源逐位相同，实际执行该非编译检查通过。red_runner.py的sources()仅在选定prototype存在BoundedIslandExecutor.swift时将其纳入，编译和既有source_sha256记录自动使用该同一清单；没有改变红控故障或登记门。测试过缺helper的旧prototype清单，不要求历史树补入新文件。

纯patch预检发现登记active共341条，其中RZ1-RZ4原本无diff(现有runner已明确跳过)。可执行的337份活动补丁中335份可应用；R14的World.swift唯一hunk失配，R89的World.swift两hunk中一个失配。没有重锚或改变这些补丁，交主执行者决定。每份dry-run返回与原文输出见active-red-patch-preflight.tsv。没有执行Swift编译或红控运行，335份可应用不等于335份红控已通过。

## 首次真实产品确定性反例

主执行者运行的release首diff日志：data/investigations/startup-2026-09-30/release-diff-diagnostic-tests.log。独立1球两配置实际都走串行，frame1仍出现39个位置顶点变化(最大7.850462293418876e-17m)及16个速度变化(最大1.3322676295501878e-14m/s)。4球连接联合岛也在frame1只有被抓球出现同量级差异。两Frame自反比较均true，不是NaN比较。此证据说明真实物理状态有ULP级差异，并且串行重复运行已存在该差异；不能把本轮基准写成逐位确定性通过，也不能只归因于并发竞争。

静态检查：公开contactNormals已有顶点排序，gasComposition是有序组件数组，bench只含air；massCentroid按顶点序累加。Schur小系统Cholesky是有序Swift循环，不调用LAPACK。Accelerate稀疏分解/求解受内存布局或内部并行影响目前仅是推测，尚需同输入portable及Accelerate单线程对照锁定。首diff测试只新增诊断，完整Frame精确断言没有放宽。

## 两份红控补丁重锚

按主执行者授权，R14仅把当前seed无外部事件分支内部的limit.scale<1.0改成<0.0，仍对应三角可行性检查失效与W22门。R89仅在WorldPatternCache加入capacity16的进程静态shared，并令World构造capacity16时复用该shared，仍对应World之间共享缓存故障与W47门。没有改worker-cache逻辑，没有改注册门或阈值。原补丁保存为red-R14-before-reanchor.diff和red-R89-before-reanchor.diff。

重锚后337份存在的活动diff全数dry-run可应用，原始逐项结果更新active-red-patch-preflight.tsv；重锚前结果另保留active-red-patch-preflight-before-reanchor.tsv。RZ1-RZ4仍是原本无diff的4条登记。应用预检不代表编译或红控通过，实际运行由主执行者统一执行。

## 数值后端对照实测

在同一已有release xctest上顺序执行，没有Swift重编译，也没有同时启动两条物理基准。portable窗口为2026-09-30 04:15:21至04:15:50 UTC，27.796s，8组配置完整Frame精确比较全部通过。Accelerate加VECLIB_MAXIMUM_THREADS=1窗口为04:17:35至04:18:03 UTC，26.975s，8组配置完整Frame精确比较也全部通过。两次均预热32帧后测120帧，没有放宽精确断言。日志为portable-determinism.log和accelerate-one-thread-determinism.log；原始数据分别为product-islands-2026-09-30T04-15-22Z-70963.csv及product-islands-2026-09-30T04-17-36Z-78102.csv，同名-summary.json均completed=true、trajectory_equal=true。

输入是主执行者已构建的.build/arm64-apple-macosx/release/BalloonSpacePackageTests.xctest，经Xcode原生xctest启动，CSV revision明确标为existing-release-diagnostic-binary，不能把它误写成只由干净4ca579b构建。首次默认Accelerate反例也使用此release诊断二进制。调用的实际方法是BalloonWorld2Tests.IslandParallelReleaseBenchmarkTests/testProductIslandReleaseBenchmarkWhenRequested。portable过程设置BALLOON_SPARSE_BACKEND=portable，单线程Accelerate过程设置BALLOON_SPARSE_BACKEND=accelerate及VECLIB_MAXIMUM_THREADS=1。

这组A/B证据把ULP差异定位到Accelerate默认内部数值执行路径：同串行输入原本也有差，切portable或限制Accelerate内部1线程均消失。具体由SparseFactor还是SparseSolve内部哪项运算产生差仍未得到库内证据，解释为内部并行累加次序差属于推测。建议进程启动且首次Accelerate调用之前固定VECLIB_MAXIMUM_THREADS=1，保留同一稀疏算法，以外层独立岛有界并行提供并发；原red_runner本来就设置该环境。产品World/Kernel没有因本调查改动。

单线程Accelerate的此次真实产品release结果如下。数据是轻负载场景的单次测量，不代表密排性能或普遍尾延迟改善。独立4球p50由17.292125ms降为13.059875ms，但p99由54.3715ms升为62.188041ms；独立8球p50由38.700458ms降为28.585167ms，p99由51.8445ms降为30.451833ms。1球及4球连接联合岛没有加速承诺，4球连接联合岛p50由25.97575ms升为28.3355ms，p99由33.039208ms升为108.494459ms。完整p50/p95/p99与每帧原值以对应summary和CSV为准，不能只选改善值。

## 已有release二进制的真实存档启动对照

第三组是主执行者指定的120帧4球真实存档StartupRecoveryTests.testArchivedStartupProfileWhenRequested，以同一旧release xctest、BALLOON_STARTUP_PROFILE=1及VECLIB_MAXIMUM_THREADS=1执行，时间窗口2026-09-30 04:20:36至04:20:42 UTC，5.774s，0失败，没有重编译。旧startup-profile.csv预先留档为startup-2026-09-30/profile-before-single-thread.csv，新CSV留为profile-single-thread-existing-binary.csv，日志profile-single-thread-existing-binary.log。处理脚本是本目录summarize_startup_profiles.py，p50/p95采用与分岛基准一致的nearest-rank口径，即排序后第ceil(p*N)条。

旧/新墙钟p50为37.565958/37.965958ms，p95为60.789750/84.210583ms，最大为440.058917/142.118333ms；solver p50为35.536333/35.433709ms，p95为58.777125/77.456666ms。原始CSV与处理脚本可重现，summary留于startup-2026-09-30/profile-single-thread-existing-binary-summary.json。这次单线程对照没有证明启动典型耗时或p95改善，不能把确定性修复描述为启动性能修复，60Hz物理预算仍未满足。

拟由主执行者在进程入口、任何Accelerate调用之前固定VECLIB_MAXIMUM_THREADS=1，不在物理worker中改变进程环境。测试和命令行基准也须使用同一线程条件。该方案不改World/Kernel物理语义、不改变停止阈值或精确轨迹断言。基准后续输出metadata已经新增实际SparseBackend.selected.rawValue与VECLIB_MAXIMUM_THREADS环境值(未设置时明确unset)，包括CSV及summary；这次三组已有二进制数据的metadata版本仍是旧版本，env证据按对应执行日志和本记录追溯。
