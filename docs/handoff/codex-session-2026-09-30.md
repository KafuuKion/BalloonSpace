# 2026-09-30修复与2.1推进

最新状态以[17:44暂停记录](pause-checkpoint-2026-09-30.md)为准：build3尚未打包，Dock原生全屏容器问题正在补AXList采样，尚未编译或验证；2.1暂缓。

## 17:10最新现场与优先事项

2.0.0 build2已实际构建，BuildInfo为e23b6e9、Release、build_jobs=2，16项包验证通过，日志与JSON在data/investigations/startup-2026-09-30/build2-build.log及build2-verification.json。5次初始IPC采样authority为published、failure为空、4只气球ID稳定，tick127至391、simTime2.05至6.45秒，不等于GUI或交互验收。

用户实机反馈当前画面静止、鼠标拖动无响应，右键菜单正常。只读现场3样本tick5521至5541、simTime91.75至92.083秒，powerLevel为idle/allQuiet，authority仍published且failure为空；进一步list显示4只气球均为behind、未固定、世界未暂停。World2FixedScene的grabBegin预检仅接受normal层，而InputRouter左键直接发grabBegin、右键菜单不发该命令，符合此现象。当前优先补齐已定案的临时前移、松手归还及显式层级选择优先行为，保留事务性与原物理接受门。2.1补丁曾应用到源码，现暂缓并保存为待用差异，2.1包未构建。

原始现场在data/investigations/startup-2026-09-30/build2-freeze-runtime/，包含3次完整IPC及before-drag-list/displays/retreat。Computer Use菜单实际读到「v2.0.0 (2) · e23b6e9 · 4只 · 渲染54 fps · 物理中位18.01 ms」；计数为渲染请求率，不是GPU呈现FPS。通过工具执行实际drag时返回noWindowsAvailable，未产生可验的拖拽，因此不能把工具报错当作物理失败证据。用户人工拖拽反馈保留为实机行为证据。用户改为约40分钟后再通知暂停，当前继续工作，收到暂停通知后停止执行并留档。

以下为本日此前阶段记录；其中「尚未构建」及「尚未运行」仅描述各阶段当时状态，以本节和文末完整门结果为准。

当前基线为`4ca579b`，工作分支为`codex/v2-c2-g-integration-2026-09-27`。目标是先修复2.0.0，再推进2.1。当前实机运行包IPC显示构建`7385653`，它不是当前源码的新构建，不能将其实测性能归因于`4ca579b`。

## 范围与决定

2.0.0优先处理启动低帧率、位置重置、2.x失败后调用1.x、锁屏标记被普通命令清除，以及自动隐藏Dock点击与展开挤压。Notes交错后自行移动排到2.1之后，需用户确认再处理。2.1包含已有规划中的独立分岛并行。液体水内容物和自定义形状目前没有证据表明已批准纳入2.1，不据此扩大版本范围。局部充气实验默认关闭、盖板持续冻结阈值24及已接受的披露保持。

用户复核提醒：修改产品源码前先核对历史测试数字、原始日志、适用配置和workaround是否实际有效；本提醒不授权放宽或删除任何门。

发布检查由主执行者连续运行并增量留档，预计长耗时不转交手动执行。屏幕交互验收仍单列，数学门和回放不能代替实机行为验收。旧2.0.0build1已完整复制为`build/BalloonSpace-2.0.0-build1.app`，二进制SHA与原包一致，证据在`data/investigations/startup-2026-09-30/preserved-build1.json`。

2026-09-30冻结前补修：出生位置遵守Dock跨层障碍；启动前合法全局设置/气体/电源命令校验后按序暂存，单次非法命令不再永久损坏恢复状态；空存档通过完整Persistence恢复保留nextGas，真实损坏存档仍拒绝。沙盒外Release全产品及World2共815项、39skip、1failure，唯一是旧测试要求早期setNextGas被拒绝的合同断言；其余814项没有失败，之前21项图形/目录权限失败全部消失。仅更新该旧测试，随后49项启动、Candidate、Dock出生与休眠定向门1skip、0failure。记录：`release-final-outside-sandbox.log`、`release-final-startup-tests.log`。八份产品/原型数学源码逐字节一致，337份现存活动故障补丁全部可应用，RZ1至RZ4仍无diff且不选入，详见`active-red-static-history-preflight.tsv`。2.0.0保留单路产品默认，2.1将启用最多4路独立分岛求解。

## 当前进展与证据

严格独立编译补修：4f2b3e5全red任务在基线编译阶段因关闭Q82的恒false分支被Swift6 warnings-as-errors拒绝，没有任何红控完成结果。保语义改为条件编译分别构造可选seed，R4保留原故障语义并重新定位。337补丁全预检与八份镜像检查通过；启用分支59项Release短门21skip、0失败。后续全red从新检查点重启，旧任务不能算通过。多核约定已写入开发指引2.8及CLAUDE，test_fast先2路构建后8路skip-build测试，red_runner独立4路构建池/8路运行池/9子进程槽，4个调度模拟门通过。

修正前实机IPC报告`world2Authority=not-published`及`world2Failure=2.x frame rejected: fixed scene step failed: outerBudgetExhausted`，但`displays`仍显示「没有发现异常」。这是构建`7385653`的历史基线，不能代表当前源码或当前产品包诊断状态。[ping快照](../../data/investigations/startup-2026-09-30/baseline-ping.json)、[display输出](../../data/investigations/startup-2026-09-30/baseline-displays.txt)、[metrics快照](../../data/investigations/startup-2026-09-30/baseline-metrics.json)。

最新Release验证：轨迹版组合238项、1项跳过、0失败；静态边界框组合141项、1项跳过、0失败，包含6项静态框差分及maxFrame metadata兼容覆盖。两轮已覆盖Q71存档/metadata兼容测试。[轨迹组合日志](../../data/investigations/startup-2026-09-30/release-trajectory-combined-tests.log)、[静态边界组合日志](../../data/investigations/startup-2026-09-30/release-static-bounds-tests.log)、[静态框误差界与范围](../../data/investigations/startup-2026-09-30/static-boundary-bounds-review.md)。Q65逐球休眠及用户偏好映射已实现，11项Release sleep短门通过。之前211项sleep/Dock组合中的唯一失败为产品sleep eligibility把潜在nozzleFlow误判成活跃流动，现已修复并由11项短门覆盖；DockLayerObstacle3与新增插值门在211项组合中通过。[211项历史日志](../../data/investigations/startup-2026-09-30/release-sleep-dock-combined-tests.log)、[11项sleep日志](../../data/investigations/startup-2026-09-30/release-sleep-gas-eligibility-tests.log)、[Q65实现合同](Q65.md)。Kernel数学独立门Accelerate与portable分别59/59通过。[运行记录](../../data/investigations/island-parallel-2026-09-30/kernel59-run-info.txt)。337份活动红控补丁的重锚后静态预检通过：[预检表](../../data/investigations/island-parallel-2026-09-30/red-preflight-after-sleep-dock-reanchor-final.tsv)。trial参考A/B记录600成功帧、5906个trial、4次lateAccept、0次exhausted53；提交结果、diagnostics和particles逐位一致。实际全拒绝53未在该轨迹出现，仅由独立梯子测试覆盖。[trial日志](../../data/investigations/island-parallel-2026-09-30/trial-reference-600.log)。211项旧组合的整体失败状态保留为历史，不覆盖后来修复及定向通过证据。

旧启动profile工况现已查明：eligibility 600帧中全粒子速度约7.33e-5m/s、blocked mask全0、converged=true、quiet计时恒为0.016667s，但有3个awake岛、最大求解岛2体。fixture每帧将WindowObstacle.previousFrame置nil，FixedScene.updateWindows按合同每帧remove+insert并清空计时；这不是生产休眠阈值或速度判据问题。此前1800帧gas-fixed及static-bounds/layout-energy启动profile都处于每帧appearance工况，不能用于否决静止窗口实机性能或判定并行收益，原始数据仍保留；静态物理count/noreset只说明该工况。StartupRecovery已修为首帧appearance nil、后续静态previousFrame=frame，待新构建和profile；生产nil仍保留新appearance语义，Sol补产品窗口历史回归。实际startup FPS、新包实机验收尚未完成，不能声称性能已好或达标。全量slow、实际red、新正式包和实机验收仍未完成。既有profile数据保留供追溯：[static-bounds摘要](../../data/investigations/startup-2026-09-30/profile-static-bounds-600-summary.json)、[profile后系统负载](../../data/investigations/startup-2026-09-30/process-load-after-static-profile.json)、[Accelerate 600帧汇总](../../data/investigations/startup-2026-09-30/profile-layout-energy-600-summary.json)、[portable 600帧汇总](../../data/investigations/startup-2026-09-30/profile-portable-layout-energy-600-summary.json)、[历史120帧汇总](../../data/investigations/startup-2026-09-30/profile-single-thread-existing-binary-summary.json)。

分岛原型中的初始`World.swift`和`Kernel.swift`漂移已与当前产品实现同步；R14和R89按原语义重锚后，337份现存活动补丁的dry-run预检均可应用。这只是源码同步及补丁应用预检，不代表编译或红控通过。[漂移差异记录](../../data/investigations/island-parallel-2026-09-30/pre-sync-prototype-vs-current-product-World.swift.diff)、[Kernel差异记录](../../data/investigations/island-parallel-2026-09-30/pre-sync-prototype-vs-current-product-Kernel.swift.diff)、[R14重锚前记录](../../data/investigations/island-parallel-2026-09-30/red-R14-before-reanchor.diff)、[R89重锚前记录](../../data/investigations/island-parallel-2026-09-30/red-R89-before-reanchor.diff)、[重锚后337项预检](../../data/investigations/island-parallel-2026-09-30/active-red-patch-preflight.tsv)。

原两条GPT-6 Sol执行线已停止并转由GPT-6.1 Sol继续，未据此宣告相关任务完成。当前工作还包括启动恢复、2.x失败诊断与回退处理、锁屏节能、Dock交互及分岛性能优化。测试和构建由主执行者统一调度。

轨迹Release组合238项、1skip、0失败；静态边界框组合141项、1skip、0失败，覆盖Q71与maxFrame metadata兼容。Q65实现及11项sleep短门通过；211项旧组合里的nozzleFlow资格误判已修正，DockLayerObstacle3与插值门在该组合通过。Kernel双后端各59/59，337份活动red补丁静态预检通过，实际red尚未运行。

correct static-history 1200帧Release profile中4球均入睡，首球9.7333s、全睡10.6667s；全睡稳定帧p50为1/4 workers 3.28/3.96ms，稳定后0次island solve，过渡帧仍可能有3次solve。启动前3模拟秒p50为52.16/38.84ms且长尾明显。wall计时包含solver与archive，不是GUI FPS，不能声称60fps。此前1800帧gas-fixed、static-bounds、layout-energy启动profile均为每帧窗口appearance工况，不适用于静止窗口性能判断或并行收益结论；原始记录保留。产品island benchmark逐帧trajectory bit-exact；4独立球p50 13.54/8.53ms，4球连接岛21.57/20.62ms。实际solve counts见CSV，不据预测worker上界推断worker占用。

全产品缓存修正Release本轮601项、72项跳过、21项失败；失败均为图标/Metal renderer nil或PatternCanvas写入用户Application Support被sandbox拒绝，不是物理断言。BalloonSleep12/12通过，StartupPlacement旧门通过；Dock新门是否包含在本轮编译产物尚待核实。static-history定向门旧日志20项、1skip、1failure，唯一失败的quietSeconds=0断言已改为h=0.0041667s，待主执行者重跑。Q65用户命令仍全局唤醒，2.1局部唤醒尚未实现。全量slow、实际red、修正后新构建/profile、实际startup FPS、新正式包及实机验收未完成；未正式发布。

证据：[1200帧profile](../../data/investigations/startup-2026-09-30/profile-static-history-1200-summary.json)、[sleep phase](../../data/investigations/startup-2026-09-30/profile-static-history-1200-sleep-phase.json)、[20项定向测试](../../data/investigations/startup-2026-09-30/release-static-history-tests.log)、[全产品Release日志](../../data/investigations/startup-2026-09-30/release-product-and-sleep-cache-fixed.log)、[island汇总](../../data/investigations/island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711-summary.json)、[island逐帧CSV](../../data/investigations/island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711.csv)。

Notes爬移按用户决定延期到2.1之后再确认。

## 2.0出包前全量门完成

冻结生产源码检查点29b328d的活动故障注入已覆盖337项，原全量335项命中，RA21/HD2保持已知失配，RC24因新增Sleep引用与旧变异声明顺序冲突而编译失败。RC24仅改等价变异补丁，生产源码不变；单项55.405秒实际命中C2，核验source13项和registry哈希相同，合并336/337。原335/337全量、RC24原补丁/错误、修正单项和合并结果均分别留档于data/investigations/island-parallel-2026-09-30/，不称单次337/337通过。8路续跑前199项停点及4路原阶段日志保留；1064.938秒只代表8路续跑阶段。

完整慢测试使用VECLIB_MAXIMUM_THREADS=1、test_fast.sh --slow --workers 8 --build-workers 2，实际在沙盒外运行。构建10秒；第一层1035项0失败，1256秒；第二层37项0失败，8秒；总1274秒，exit0。第一层SwiftPM压缩输出不包含skip的总数，不把1035改写为含skip计数。原始日志data/tests/test-fast-2026-09-30-163003.log及同时间戳build/layer1/layer2日志。8个数学镜像源检查通过。packaging/Info.plist已更新2.0.0 build2，下一步在新本地提交后执行正式Release构建与16项包验证，再进行运行态只读采样；随后应用已准备的2.1补丁。
