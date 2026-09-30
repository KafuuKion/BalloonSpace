# 2026-09-30重启后恢复

## 当前发布口径与用户授权

用户确认明早前无需即时操作，次日早晨返回评估与体验；主执行者可在此期间自行作技术决策并记录。测试期间允许Computer Use，机器保持解锁，不申请其他App权限。发布目标不要求每个场景都达到60fps：少数场景暂时低于60fps可以接受，但持续严重卡顿、冻结或巨大交互延迟仍不符合发布要求。若性能优化需要，可提前实现2.1多核方案，也可简化或重构整体算法。每次测试完成后应及时退出测试App，避免它继续占用资源。

## Build5原生快照与调度状态（历史快照）

2.0.0 build5（revision`1046f02`）只读采样共48条，前3条在控制套接字可用前失败，后45条均为World2=`published`、failure=null，4只球ID稳定。单步耗时中位45.816ms、均值46.817ms、P90 57.319ms、最大70.849ms。与build4旧包`de011ac`的48条成功读数相比，中位数37.443ms、均值39.779ms；这是两段非配对短快照，不能据此归因源码变化。`frameStatistics`是回调读数，不是球体运动FPS或GPU呈现FPS；采样接口没有simTime/tick字段，无法判断其推进。启动与quit命令均返回0，精确进程名检查无匹配，测试App已确认关闭。原始数据、复算脚本与统计边界见[build5原生采样复算](../../data/investigations/startup-2026-09-30/build5-native-startup/README.md)。

「BalloonSpace 2.x接手保活」自动调度已读回为ACTIVE并指向当前对话，目的是每28分钟检查授权工作是否仍需继续，中断后读取最新状态续做，避免重复运行，并在工作全部完成后停用。调度依赖本地Codex执行环境；需实机验证时还需测试机器可操作，仅在测试期间运行App，完成后关闭。调度状态不证明任务已执行。

## 长期工作范围与顺序（2026-10-01）

新确认的完整需求和优先级见[expanded backlog与决策](expanded-backlog-decisions-2026-10-01.md)。2.1产品接线与验证后处理Notes；EDR需修复变暗，要求高光超过paper white且非高光基色保持。旧模型探索暂缓。该范围已授权推进，不将这些任务标为待用户决定或未授权。

## 当前2.1 build1包状态（2026-10-01）

2.1.0 build1已从提交`cd3feda`打包，16项版本、资源与签名核验全部通过。启动后的32条只读IPC样本全数匹配revision，World2均为`published`、failure为空，配置上限4、full档、slowDownFactor=1；4只气球ID稳定且均处于普通层。physics step中位23.318ms、p95 45.936ms、最大47.382ms。retreat首尾快照tick为17和368，simTime为0.271s和6.117s，增量5.846s跨越9.287s墙钟。墙钟包含顺序IPC和采样间隔，比例仅描述该次快照。它不是运动FPS、GPU呈现FPS或交互性能验收。只读复算与原始来源见[build1原生采样](../../data/investigations/startup-2026-09-30/build-2.1.0-build1-native-startup/README.md)。

released-wake释放与恢复序列exit0：配置上限4保持，World2在release阶段短暂不发布，恢复后发布且failure为空；四球ID与有序形状保持，tick由10推进至26、simTime由0.150s推进至0.417s。所有settings前后完全相等，测试临时设置已恢复。release与wake存档连接均为空，不能据此验证非空连接的恢复。测试没有恢复预测试world文件，也不是用户拖拽或FPS验收。首轮脚本只因manual开关前置条件拒绝；低电量偏好保持原值、未写设置，该次不是App回归失败。准确过程及复算见[released-wake retry](../../data/investigations/startup-2026-09-30/build-2.1.0-build1-released-wake-retry/README.md)。App quit返回0且精确进程检查无匹配，已核实测试进程关闭。

## 2.0 build6回移与当前发布检查

用户已明确允许将已验证的2.1独立岛并行实现提前纳入2.0修复包。2.0.0 build6由提交`692e786`构建并通过16项Bundle核验，包含该并行接线；2.0 build5旧包保留为`build/BalloonSpace-2.0.0-build5.app`。2.1.0 build1包仍独立保存。随后主线Info版本配置恢复为2.1.0 build1，提交`714bf8d`生产代码与`cd3feda`相同。build6的32条只读原生运行态样本均匹配目标revision，World2全为published且failure为空；并行度配置上限4，4只气球ID稳定，首尾tick 29→367、simTime .479→6.112s。physics step p50 24.693ms、p95 44.194ms、max 45.241ms。它没有受控动作，不能证明运动FPS、用户交互延迟或真实并行worker占用。原始数据和复算见[build6原生采样](../../data/investigations/startup-2026-09-30/build-2.0.0-build6-native-startup/README.md)。

2.1.0 build1的原生采样与released-wake验收也已通过。released/wake检查证明cap4配置保持、恢复后发布且时钟推进，四球ID/shape顺序保持、设置最终逐字段一致；connections为空，非空连接恢复未覆盖。详见[build1原生采样](../../data/investigations/startup-2026-09-30/build-2.1.0-build1-native-startup/README.md)与[release/wake验收](../../data/investigations/startup-2026-09-30/build-2.1.0-build1-released-wake-retry/README.md)。这不是用户拖动或FPS验收。Kernel/World优化改变了生产代码，旧337项数学red结果的适用性仍需独立核实；当前不声明旧red已全部覆盖。

## 2.1提交前回归与合成测量（历史记录）

Release自动化回归以HEAD`1046f02`为基线，于2026-09-30T15:58:19Z至16:01:20Z整体exit0：4路enable-testing构建exit0；定向9路SwiftPM进度119/119；`BALLOON_SLOW_TESTS=1`、`VECLIB_MAXIMUM_THREADS=1`的slow全Package9路进度1100/1100；7个共享屏幕/Metal套件串行XCTest实际38项、1项跳过、0失败，37项通过。唯一skip是`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，单屏不能验证非(0,0)屏幕原点解释。定向和全量runner均列出产品默认建场景及存档恢复相对串行完整帧的两个等价方法；两项都被执行且所在阶段exit0，无skip。SwiftPM进度不是XCTest实际执行总数。精确命令、日志和源码快照见[2.1产品回归](../../data/investigations/startup-2026-09-30/solver-fix-regression/2.1-product/README.md)。

独占产品测量三条命令均exit0，`VECLIB_MAXIMUM_THREADS=1`。round独立4球的120帧nearest-rank p50为8.920ms(cap1)与4.705ms(cap4)，独立8球为16.368ms与8.196ms；4球连接同一联合岛为16.735ms与16.821ms，没有加速。全部配置轨迹等价。四球抓取链16帧使用同一探针和设置，cap1/cap4逐帧所有非计时字段、tick、世界时间、质心和轮廓逐位相同，总step墙钟758.856/712.174ms、最大80.970/78.219ms。并行配置上限不等于实际worker数，固定scene不等于完整App或60fps验收。分位数均由原CSV/NDJSON以nearest-rank复算，详见[2.1产品测量](../../data/investigations/island-parallel-2026-09-30/v2.1-product-measurement/README.md)。

## 最新用户验收与阻塞

用户已验收`build/BalloonSpace-2.0.0.app`：实际包版本2.0.0 build3，BuildInfo为revision`955608d`、Release、构建4路。普通拖拽、Command拖拽、右键菜单、Dock点击，以及Dock展开时的气球挤压正常。用户报告两项性能阻塞：单球运动帧率很低，多球碰撞会卡顿超过1秒。另一项接触差异是拖动窗口挤压气球时只有单点接触，拖动气球撞窗口时线接触正常。细节与截图见[data/investigations/window-contact-2026-09-30/README.md](../../data/investigations/window-contact-2026-09-30/README.md)。性能诊断由主执行者继续；当前不要把`frameStatistics`解释为GPU呈现FPS，也不要把`physicsStep`解释为FPS。

新增build3原生碰撞采样共32条，PID77333、source`955608d`。其中16条失败拒帧，错误均为`outerBudgetExhausted`；发布与拒帧交替出现，球数及ID稳定。tick曾停滞8.411秒，simTime曾停滞14.693秒。该结果将物理求解预算耗尽确认为实际阻塞证据，但采样与另一项单线程ground probe时间重叠，因此不能把绝对耗时视为独占测量，也不能排除资源竞争影响。`maxSubsteps=4`限制的是每次调用推进的固定步数，不是墙钟求解时长上限；目前没有修复结论。逐条原始指标、时间线和栈采样边界见[原生碰撞采样摘要](../../data/investigations/startup-2026-09-30/build3-collision-native/README.md)。用户要求下一次实机测试前提前通知。

物理求解器数值改动、World跨球接触行读取及窗口追踪相关改动已通过统一Release自动化回归：4路Release测试构建exit0；定向门exit0且包含Accelerated Schur求解器七个数学测试；慢门9路完整Package层exit0，SwiftPM进度1078/1078不作为XCTest执行总数；共享屏幕套件串行37项、1跳过、0失败。唯一跳过的测试要求非(0,0)原点的第二块屏幕。固定版本、过滤命令、日志、测试源快照边界及构建时间见[物理求解器回归记录](../../data/investigations/startup-2026-09-30/solver-fix-regression/README.md)。独立dense Cholesky探针以合成矩阵比较旧实现与Accelerate实现，结果见[dense Cholesky探针](../../data/investigations/startup-2026-09-30/dense-cholesky/README.md)。这些自动化结果没有证明build3原生拒帧、用户报告的运动卡顿或窗口接触差异已消失，也没有修复结论；当前发布卡点仍在。

第二轮full-gradient Schur与窗口接触渲染几何的Release回归于UTC13:39:42至13:42:41整体exit0：4路enable-testing构建、定向9路、slow全Package9路、串行屏幕层均exit0。SwiftPM定向进度96/96、完整并行进度1084/1084仅为runner进度。串行实际报告38项、1跳过、0失败；跳过仍是单屏上无法区分坐标解释的`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`。SchurForceBalance的3个力平衡数学方法通过。World2场景几何测试和1个Metal初始化的Renderer几何测试共4项覆盖新`windowGeometrySolved`标记由场景发布、MeshBuffers及Renderer消费；legacy红控按预期复现旧单点投影，新标记路径保持已解bunny/heart边界。日志、source范围和准确统计见[full-gradient/渲染几何回归](../../data/investigations/startup-2026-09-30/solver-fix-regression/full-gradient-render/README.md)。这些结果不代表native压力、运动性能或2.0正式发行卡点已清除。后续由主执行者安排独占pressure/cost测量；不并发启动本机编译或性能任务。该第二轮记录时2.1 cap4仍disabled；之后2.1产品并行接线patch已应用并通过独立Release自动化回归，当前状态见本文件最新入口。该阶段记录的Notes延期说法已由2026-10-01范围更新取代，现行完整优先级见「长期工作范围与顺序」。

第三轮Local-curvature稀疏接触修正Release回归随后于14:19:04Z至14:21:21Z整体exit0：4路构建exit0、定向门SwiftPM进度101/101、slow9路完整门进度1089/1089，7个共享屏幕/Metal套件串行报告38项、1跳过、0失败。跳过项仍是单屏无法验证非(0,0)原点坐标解释。精确日志、执行时间、baseline HEAD、源码快照和哈希见[第三轮回归记录](../../data/investigations/startup-2026-09-30/solver-fix-regression/local-curvature-sparse/README.md)。自动化回归不证明卡顿、`outerBudgetExhausted`或窗口接触差异已解决。第四轮精度保护回归于14:27:23Z至14:29:42Z整体exit0：4路Release构建、定向9路101/101 runner进度、slow全量9路1089/1089 runner进度、屏幕/Metal串行层XCTest报告38项、1跳过、0失败。源码边界为HEAD 740d572加tracked diff，快照哈希及日志见[第四轮精度回归](../../data/investigations/startup-2026-09-30/solver-fix-regression/local-curvature-precision/README.md)。随后精度保护版40帧压力探针exit0，逐帧墙钟总和3.114517秒，较同场景原Release和full-gradient候选低约72%，但仍平均77.9ms/帧、最慢帧0.504秒。它不等于原生App FPS或实机验收，性能及拒帧问题仍未宣告解决。原始数据和复算见[精度保护压力探针](../../data/investigations/window-contact-2026-09-30/current-local-curvature-precision/README.md)。build4随后完成4路Release构建（93.49秒）与16项包核验，并由用户实际验收窗口挤压接触几何：不再出现单点变形。用户反馈卡顿有所改善但仍有较大延迟，性能未验收。14:38:02.303Z至14:38:14.599Z的48条只读采样均为`de011ac`、World2 published且failure为空，4只球ID稳定；physicsStep中位37.443ms，不能解释为FPS。3秒sample仅提取原始top-of-stack计数，不作CPU百分比或独占成本推断。详见[build4原生运行态与栈采样](../../data/investigations/startup-2026-09-30/build4-native-startup/README.md)及[逐条分析](../../data/investigations/startup-2026-09-30/build4-native-review.json)。原生交互延迟仍是发布阻塞。第五轮allocation成本回归随后于14:57:39Z至15:01:10Z整体exit0：4路Release构建、定向9路105/105、slow完整Package9路1093/1093、屏幕/Metal串行均exit0；串行实际38项、1跳过、0失败。新增4项FeasibleAreaAllocation精确等价测试通过。工作树HEAD为de011ac并含Kernel.swift、World.swift未提交变更；build4实际包仍为de011ac旧源码，不能推定包含测试后改动。详见[第五轮回归](../../data/investigations/startup-2026-09-30/solver-fix-regression/allocation-cost/README.md)。allocation-cost两组独立压力探针随后完成并从NDJSON重算：单球40步step wall-sum 2.729800s（相对精度版3.114517s低12.35%），四球Facade 16步1.260417s降至0.763609s（39.42%），峰值176.977ms降至80.669ms；四球最大跨球接触8行、4体岛，状态轨迹一致，最大轮廓差2.08534e-10m。强压单球轮廓差6.96710e-10m。Date/DispatchTime都只计step，不含NDJSON写盘，且不是CPU时间或GUI FPS。细节与重算脚本见[allocation-cost pressure摘要](../../data/investigations/window-contact-2026-09-30/current-allocation-cost/README.md)。两组均为合成物理轨迹，不能代表Native用户延迟；build4安装包仍是旧de011ac源码，Native性能未验收。后续准备进入冻结材料Jacobian工作，不加persistent cache；之后仍需重新回归并打包验证。第六轮prepared frozen-damping首轮的夹具失败记录保留；更正轮于15:31:58Z至15:33:27Z整体exit0：4路Release build、定向9路runner进度109/109、slow full9路1097/1097、共享屏幕/Metal层XCTest实际38项、1项单屏skip、0失败。两个新增类PreparedFrozenDampingTests和FeasibleAreaAllocationTests均4项。完整工作树diff、源码快照、阶段日志及首轮失败边界见[frozen-damping更正回归](../../data/investigations/startup-2026-09-30/solver-fix-regression/frozen-damping-corrected-tests/README.md)和[首轮原始失败](../../data/investigations/startup-2026-09-30/solver-fix-regression/frozen-damping/README.md)。从原始NDJSON复算的单球40步求解墙钟总和由allocation版2.729800s降至冻结阻尼2.657957s；四球16个Facade steps由763.608834ms降至721.343125ms。状态和接触轨迹逐帧相同，轮廓最大差分别约1.05768e-9m和2.76575e-11m，但峰值仍449.952ms与74.986ms；合成场景计时不是CPU、Native FPS或原生交互延迟。相同47个Release对象和Core/World2模块集合有来源校核记录。证据及复算脚本见[冻结阻尼探针结果](../../data/investigations/window-contact-2026-09-30/current-frozen-damping/README.md)。已核实测试App当时不再运行：quit IPC请求无法连接控制套接字，随后`pgrep -x BalloonSpace`无匹配；未把进程不在场归因于quit请求成功。build4实际用户延迟仍未验收。

build3的45条既有只读Dock快照均未选中Dock背景，且`sampled=false`、`pending=false`、采样年龄为空；只说明这45次响应没有完成并报告选中结果，不能单独区分请求未触发、采样未完成或结果未被选中，不能认定根因。随后沙盒外授权采样成功读取build3运行态：ping正常、World2=`published`且failure=null、4只球、power=`idle/allQuiet`、slowDownFactor=1、physicsStep约25.26ms；frameStatistics显示idle下渲染2fps，不代表运动帧率或GPU呈现帧率，因此未复现用户反馈的运动低帧率和多球碰撞超过1秒卡顿。Dock AX权限为true，AXList样本成功且状态码为0，但sampleAge约80.36秒，超过0.25秒TTL，pending=false、selectedBackgrounds为空；陈旧样本的AXList CG矩形为(29,1101,1652×59)，没有选中为背景。该结果不能区分后续刷新未触发还是几何筛选未选中。所有数据和脚本见[data/investigations/startup-2026-09-30/build3-user-feedback/README.md](../../data/investigations/startup-2026-09-30/build3-user-feedback/README.md)。最早一轮balloonctl查询在沙盒内无法访问本机控制套接字而exit2，不代表应用退出；外部授权查询独立保存在`external-round-1/`。用户已手动通过Control Center关闭系统共享，本轮没有操作UI。

以下为本轮恢复与验证的历史记录；包验收结果以上述实际用户反馈为准。

## 本轮进展

暂停前的后层抓取修复保留。Dock审查新增修复：真实AX栏体不再被其整屏CG容器触发的普通全屏过滤跳过；AX timeout配置失败时停止该元素读取；同CGID存在不同栏体时拒绝含混绑定；CG/AX来源标记与实际选择一致。后台AX完成后只投递一次当前追踪runloop刷新，该次不能启动另一次AX请求；生命周期代数与runloop身份防止旧回调进入已停止或重建的追踪器，解决1Hz下缓存永远过期的问题。

App原生权限身份下的只读Dock诊断已接入balloonctl windows，包含AX状态、栏体矩形、来源、真实CGWindowID；实体行包含blocksAllBalloonLayers。该接口不改变系统权限或物理状态。

重启后的只读CLI原生采样确认AXIsProcessTrusted=true。隐藏Dock顶层AXList位置(38,1112)、尺寸1634×59，位于屏幕外；正层20的真实CG容器ID18仍为整屏1710×1112、onscreen=false。该隐藏栏体不能创建实体。原始资料位于data/investigations/startup-2026-09-30/resume-runtime/，脚本为scripts/dev/capture_dock_background.swift与capture_dock_windows.swift。此前沙盒执行因系统ModuleCache不可写而失败，原stderr保留；沙盒外只读采样成功，不把环境失败作为产品问题。

Release测试产物以4路构建成功，实际104.57秒，启用-enable-testing。当前完整Package回归以9路运行，BALLOON_SLOW_TESTS=1、VECLIB_MAXIMUM_THREADS=1，复用该产物；6个共享屏幕资源套件随后串行。日志与可重放脚本位于data/investigations/startup-2026-09-30/resume-regression/。本轮已完成：并行进度1045项，唯一失败为历史挤压返回测试的前置退避类型；串行37项、1项因当前单屏跳过、0失败。不能称全通过，原始失败保留。右键菜单微动与替换手势回归通过；后续因新增恢复逻辑及Dock边界修复需要重跑。

## 后续顺序与边界

完成本轮Release回归、本地提交、构建2.0.0 build3、核对实际BuildInfo与16项包检查，再进行实际抓取、Dock显示与隐藏、1Hz背景发布、点击穿透及跨层挤压。当前系统快捷键展开尝试未改变原生几何；Finder Desktop无法作为坐标点击目标，工具错误不是产品故障。不得以纯函数门替代Dock现场验证。

2.0交互与构建完成后，重新应用2.1默认最多4路独立岛并行接线，保留只读Dock诊断，验证独立与连接场景完整Frame精确一致、存档恢复及资源释放重建，再构建2.1.0 build1。该旧计划记录的Notes条件已由2026-10-01授权顺序取代，当前在2.1后处理Notes。旧故障注入336/337合并证据及RA21已接受未命中保留；新产品层API未被standalone调用，不因whole-file哈希变化盲目重跑337项，不称当前源码哈希与旧整文件完全一致。

## 展开Dock与交互事务的新证据

用户在19:23展开Dock，只读采样确认AX顶层背景栏为CG坐标(-17,1043)、1744×59，屏幕1710×1112；CG容器ID18为整屏且onscreen=true。这些数值仅为现场证据，禁止进入生产识别参数。完整AX栏体超出容器的横向边缘，原先contains完整候选的判定会漏掉大尺寸栏体；改为先裁剪真实栏体的屏内可见部分，再用该可见部分做PID/CGID唯一归属校验。跨屏、负坐标、左右和底边、不同尺寸共同验证，仍拒绝隐藏、整屏AX、无主或含混实体。原始资料为resume-runtime/ax-dock-expanded.json与cg-dock-expanded.json。App中的检测、跨层实体挤压和事件穿透尚待build3实机验收。

交互事务新增严格的结束命令恢复入口：仅处理grabEnd、dragEnd、inflateHoldEnd、surfaceForceEnd；不推进物理时间、不消费排队出生、不更改窗口/绳索。快照与存档必须一起通过验证，失败整体回滚；原先导致拒绝的诊断保留。App发布恢复快照后仅补试一次正常帧，以处理排队恢复的原层，不能无限重试。

Command按压/拉扯命令按已批准阶段设计映射到同一cursorPull抓取锚点；法向、boost及力度差异仍后置，不能冒称已实现。设置面板在2.x禁用对应手势类型和5项力度参数并说明现状，保留旧引擎的已存设置。普通移动的旋转配置维持既有可用性。

## 当前定向运行与旧测试适用性

新的交互与AX可见裁剪树Release构建94.45秒exit0。9路定向运行到125项压缩进度、exit1，唯一失败为新增Dock参数化测试的fixture：容器ID未随edge递增，预期key却递增；对CG/AppKit反变换的矩形直接要求精确相等引入约1e-13舍入差。仅修该测试的ID/分量精度，不调整生产几何来满足测试。原日志resume-final-regression/resume-recovery-targeted-tests.log保留。5项新增结束恢复/surface门、InputRouter实际命令、后层抓取等该轮未出现失败。

历史SqueezeReleaseThresholdTests前置本来依赖默认50%挤压触发与另一条压扁竞争，不能稳定进入被测的「挤压返回」状态。仅在该fixture设置支持的maxSqueezeSlider=25、maxAreaDeficitSlider=100，隔离被测路径；仍要求实际物理进入「挤压」、40%覆盖保持behind、20%覆盖及时返回及120帧不反复，不更改生产/返回常量或跳过断言。该轮两项Squeeze用例无失败；专门的压扁行为仍由SpawnFit与RetreatFlicker等门覆盖。先前50%/100%尝试失败的原日志保留。

只读启动调度审查发现：出生命令离开pending但首帧尚未出版期间，以及deferred转交的空隙，computeNoBalloons会误冻物理并同步阻塞主线程；内部出生队列也未计入。另先封顶elapsed再除slowDownFactor、外层周期又乘factor，造成半速约1/4速。正在做有界输入状态与计时修复，暂不称新的实机启动或60fps已经验证。失败帧诊断保持，禁止无限重试掩盖数学失败。

## 启动调度修复的定向运行

出生标记、内部排队getter、deferred原子转交与generation失效控制、先缩放再封顶的调度树实际Release编译108.31秒exit0。9路定向门135/135压缩进度，UTC11:48:37至11:48:43、exit0；没有从压缩进度推算跳过数。原始resume-final-regression/resume-startup-targeted-tests.log及targeted-run-metadata.txt。最新源与README精确列出实跑门。仍待因factor8至64原外层0.1秒上限导致正常周期截断的最后修正、完整回归与包验收，不把135项当全Package门。

## 最后计时边界与全量前门

移除外层elapsed的0.1秒截断后，所有真实elapsed先按性能factor缩放，再由4/240秒的世界预算限流；factor8、16、32、64正常周期不再被提前截短。实际Facade每种15次调用累计0.25模拟秒，并按对应2、4、8、16秒墙钟调度窗口校验比例。idle固定步策略不变。只读ping/metrics新增slowDownFactor与frameStatistics；后者复用界面回调计数，明确不能作为GPU实际呈现fps证据。采样脚本保留该区别。

最终测试产物实际Release构建42.95秒exit0；定向136/136压缩进度exit0，原始resume-final-regression/resume-final-targeted-tests.log。完整slow9路及GUI串行正在执行，尚未记录终点；代码保持冻结，不在该轮UI验证或打包。

## 完整Release回归终点

UTC11:54:39至11:55:40，完整slow脚本整体exit0；9路并行层54秒、SwiftPM进度1058/1058、exit0；串行6个共享屏幕套件实际XCTest37项、1跳过、0失败、约6秒。唯一可明确统计的跳过为当前单屏无法验证非(0,0)原点NSWindow坐标解释，不从并行进度推算跳过或真实执行数。源基线HEAD e23b6e9加tracked diff SHA fa25bcd7c8792713ba0f54785def4886f42132d274d2531f1e3e4c8d46545ebb，原始与重放脚本为resume-final-regression/。该轮后仅Localization.swift新增禁用力度说明的en/ja词典项，未改变行为；随包Release编译覆盖，不谎称full日志包含这两个词典新增。

代码/数据准备本地提交后打包2.0.0 build3；仍未上屏验收，不把构建配置版本当成实际包版本。
