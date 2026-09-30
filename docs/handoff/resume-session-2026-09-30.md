# 2026-09-30重启后恢复

用户已通知恢复，本机重启后不锁屏，可执行原生界面测试。暂停状态已解除。当前分支codex/v2-c2-g-integration-2026-09-27、HEAD e23b6e9，2.0.0 build3仍待打包；当前新代码尚未提交。用户确认无其他并行任务，本轮测试运行9路、高内存编译4路，分阶段执行，不与性能测量混跑。

## 本轮进展

暂停前的后层抓取修复保留。Dock审查新增修复：真实AX栏体不再被其整屏CG容器触发的普通全屏过滤跳过；AX timeout配置失败时停止该元素读取；同CGID存在不同栏体时拒绝含混绑定；CG/AX来源标记与实际选择一致。后台AX完成后只投递一次当前追踪runloop刷新，该次不能启动另一次AX请求；生命周期代数与runloop身份防止旧回调进入已停止或重建的追踪器，解决1Hz下缓存永远过期的问题。

App原生权限身份下的只读Dock诊断已接入balloonctl windows，包含AX状态、栏体矩形、来源、真实CGWindowID；实体行包含blocksAllBalloonLayers。该接口不改变系统权限或物理状态。

重启后的只读CLI原生采样确认AXIsProcessTrusted=true。隐藏Dock顶层AXList位置(38,1112)、尺寸1634×59，位于屏幕外；正层20的真实CG容器ID18仍为整屏1710×1112、onscreen=false。该隐藏栏体不能创建实体。原始资料位于data/investigations/startup-2026-09-30/resume-runtime/，脚本为scripts/dev/capture_dock_background.swift与capture_dock_windows.swift。此前沙盒执行因系统ModuleCache不可写而失败，原stderr保留；沙盒外只读采样成功，不把环境失败作为产品问题。

Release测试产物以4路构建成功，实际104.57秒，启用-enable-testing。当前完整Package回归以9路运行，BALLOON_SLOW_TESTS=1、VECLIB_MAXIMUM_THREADS=1，复用该产物；6个共享屏幕资源套件随后串行。日志与可重放脚本位于data/investigations/startup-2026-09-30/resume-regression/。本轮已完成：并行进度1045项，唯一失败为历史挤压返回测试的前置退避类型；串行37项、1项因当前单屏跳过、0失败。不能称全通过，原始失败保留。右键菜单微动与替换手势回归通过；后续因新增恢复逻辑及Dock边界修复需要重跑。

## 后续顺序与边界

完成本轮Release回归、本地提交、构建2.0.0 build3、核对实际BuildInfo与16项包检查，再进行实际抓取、Dock显示与隐藏、1Hz背景发布、点击穿透及跨层挤压。当前系统快捷键展开尝试未改变原生几何；Finder Desktop无法作为坐标点击目标，工具错误不是产品故障。不得以纯函数门替代Dock现场验证。

2.0交互与构建完成后，重新应用2.1默认最多4路独立岛并行接线，保留只读Dock诊断，验证独立与连接场景完整Frame精确一致、存档恢复及资源释放重建，再构建2.1.0 build1。Notes慢移仍等待2.1完成后用户确认。旧故障注入336/337合并证据及RA21已接受未命中保留；新产品层API未被standalone调用，不因whole-file哈希变化盲目重跑337项，不称当前源码哈希与旧整文件完全一致。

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
