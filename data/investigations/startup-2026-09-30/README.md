# 启动恢复与持续帧耗时调查

记录原始运行包快照、可重复的存档启动fixture、xctest采样以及600帧耗时对照。所有性能数据来自既有Release测试二进制，不能视为新构建或发布验证。

## 当前验证状态（2026-09-30）

轨迹Release组合238项、1skip、0失败；静态边界框组合141项、1skip、0失败，覆盖Q71与maxFrame metadata兼容。Q65实现及11项sleep短门通过；211项旧组合中的nozzleFlow误判修正后由短门覆盖，DockLayerObstacle3与插值门在该组合通过。Kernel双后端各59/59，337份活动red补丁静态预检通过，尚未实际red重跑。

correct static-history 1200帧profile中4球均入睡，首球9.7333s、全睡10.6667s；全睡稳定帧p50为1/4 workers 3.28/3.96ms，稳定后island solve为0，入睡过渡帧仍可能有3次solve。启动前3模拟秒p50为52.16/38.84ms且长尾明显。计时wall包括solver和archive，不是GUI FPS，不能声称60fps。旧1800帧gas-fixed、static-bounds、layout-energy profile都是每帧窗口appearance工况，不能判断静止窗口性能或并行收益；原始数据保留。产品island benchmark逐帧trajectory bit-exact，4独立球p50 13.54/8.53ms，4球连接岛21.57/20.62ms；CSV记录实际solve counts与awake分组，不虚构worker占用。

全产品缓存修正Release本轮601项、72项跳过、21项失败；失败均为图标/Metal renderer nil或PatternCanvas写入用户Application Support被sandbox拒绝，不是物理断言。BalloonSleep12/12通过，StartupPlacement旧门通过；Dock新门是否包含在本轮编译产物尚待核实。static-history定向门旧日志20项、1skip、1failure，唯一quietSeconds断言已改为h=0.0041667s，待主执行者重跑。Q65用户命令仍全局唤醒，2.1局部唤醒尚未实现。修正后的新构建/profile、实际startup FPS、全量slow、实际red、新正式包及实机验收尚未完成。

证据：[1200帧profile](profile-static-history-1200-summary.json)、[sleep phase](profile-static-history-1200-sleep-phase.json)、[20项定向测试](release-static-history-tests.log)、[全产品Release日志](release-product-and-sleep-cache-fixed.log)、[island汇总](../island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711-summary.json)、[island逐帧CSV](../island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711.csv)。

## Release app只读结构核验

[核验脚本](../../../scripts/dev/verify_release_app.py)读取`.app`的Info.plist和BuildInfo，核对版本、build、revision、Release配置，验证签名并记录签名信息，检查两个可执行文件及七个mesh资源的SHA-256与仓库资源一致。脚本不启动App、不访问用户偏好。build1 archive核验命令为`python3 scripts/dev/verify_release_app.py 'build/BalloonSpace-2.0.0-build1.app' --version 2.0.0 --build 1 --revision 7385653 --output data/investigations/startup-2026-09-30/build1-verification.json`；该次所有检查通过，报告为[build1-verification.json](build1-verification.json)。这只验证保留旧包的静态结构、签名及资源一致性，不代表当前源码构建或新包实机验收。

## 原始快照与回放fixture

原始IPC快照来自构建`7385653`：`baseline-ping.json`记录`world2Authority=not-published`、`world2Failure=2.x frame rejected: fixed scene step failed: outerBudgetExhausted`；`baseline-metrics.json`记录4只球及物理步2.4705ms；`baseline-displays.txt`却报告「没有发现异常」。其余原始快照为`baseline-settings.json`、`baseline-world.json`和`baseline-settings.json`中的设置结果。[ping](baseline-ping.json)、[metrics](baseline-metrics.json)、[displays](baseline-displays.txt)、[settings](baseline-settings.json)、[world存档](baseline-world.json)。

回放fixture由[StartupRecoveryTests.testArchivedStartupProfileWhenRequested](../../../Tests/BalloonSpaceTests/StartupRecoveryTests.swift)读取上述settings和world存档。存档包含4只气球：bunny、donut、heart、bunny；显示器区域为3.3203×2.1592，测试将一个窗口障碍设为覆盖整个区域。测试只在`BALLOON_STARTUP_PROFILE=1`时执行；默认测试运行会跳过该用例。回放期间首帧恢复存档，之后逐帧调用`World2BackendCandidate.step`并写入wall、solver、模拟时间和气球数，不启动完整App窗口。

[回放脚本](../../../scripts/dev/profile_world2_startup.py)通过`xcrun xctest -XCTest BalloonSpaceTests.StartupRecoveryTests/testArchivedStartupProfileWhenRequested`只启动上述单个xctest用例，并为不同worker数顺序运行。`sample`采样对象是该任务启动的xctest进程，不是App进程，也不是完整测试套件；对应调用栈样本见[初始采样](startup-sample.txt)和[持续采样](startup-sample-sustained.txt)。初始采样的主线程2160个栈样本中，`makeLayout`出现249次，内层`makeGlobalRowDOFs`出现117次，后者是前者子集，不能相加；解析口径和缓存审查见[row DOF缓存审查](row-dof-cache-review.md)。

## 600帧、10秒耗时与回放

以下layout-energy数值属于旧回放fixture每帧窗口appearance工况：每帧previousFrame=nil会按产品语义触发remove+insert并重置sleep计时。数据与原始日志保留，但不能据此判断真实静止窗口性能或并行收益；对应静态物理count/noreset只适用于该工况。详见上方「当前验证状态」。

历史布局缓存加energy-only版本在同一既有Release测试二进制（SHA-256`43e7bf84804dfafdb50b203a5b1c55a4dfec58714329d224f9834b468b0743c8`）上运行600帧，模拟时长约10秒。Accelerate单worker墙钟p50为53.098ms、p95为71.732ms、p99为139.790ms、最大522.971ms；4worker墙钟p50为44.704ms、p95为55.200ms、p99为63.557ms、最大93.428ms。portable单workerp50为56.358ms、p95为73.581ms、p99为111.588ms、最大258.643ms；4workerp50为49.562ms、p95为67.182ms、p99为133.126ms、最大288.287ms。四组各600帧、world time约10秒、`exit_code=0`；portable两配置都比Accelerate慢，默认后端保持不变。回放没有reset或frame failure记录；这些p50描述每帧窗口appearance工况，不构成真实静止窗口startup帧率或并行收益结论。实际startup FPS仍待新构建与实机验收。[Accelerate汇总](profile-layout-energy-600-summary.json)、[portable汇总](profile-portable-layout-energy-600-summary.json)、[Accelerate单worker CSV](profile-layout-energy-600-workers-1.csv)、[Accelerate 4worker CSV](profile-layout-energy-600-workers-4.csv)、[portable单worker CSV](profile-portable-layout-energy-600-workers-1.csv)、[portable 4worker CSV](profile-portable-layout-energy-600-workers-4.csv)、[Accelerate回放日志](profile-layout-energy-600-replay.log)、[portable回放日志](profile-portable-layout-energy-600-replay.log)。

先前row DOF缓存版本的600帧结果仍作为历史记录保留，不与本轮合并；同属每帧窗口appearance工况：

同一既有Release测试二进制以`VECLIB_MAXIMUM_THREADS=1`运行600帧，模拟时长约10秒；单lane墙钟p50为58.714ms、p95为106.285ms、p99为132.995ms、最大210.093ms。4lane墙钟p50为49.218ms、p95为104.395ms、p99为175.341ms、最大233.346ms。两组记录均为600帧且`exit_code=0`，这些p50来自每帧窗口appearance的旧fixture，只描述该工况，不可用于静止窗口性能结论，也不能据此称为60fps通过或性能问题解决。[汇总](profile-row-cache-600-summary.json)、[单lane逐帧记录](profile-row-cache-600-workers-1.csv)、[单lane日志](profile-row-cache-600-workers-1.log)、[4lane逐帧记录](profile-row-cache-600-workers-4.csv)、[4lane日志](profile-row-cache-600-workers-4.log)。

600帧记录由[回放脚本](../../../scripts/dev/profile_world2_startup.py)产生；脚本默认`--frames 600 --workers 1 4`，分别向唯一的`testArchivedStartupProfileWhenRequested`用例传入帧数、worker数和输出文件名。新一轮数值取自[profile-layout-energy-600-summary.json](profile-layout-energy-600-summary.json)，前一轮数值取自[profile-row-cache-600-summary.json](profile-row-cache-600-summary.json)，逐帧数据保存在各自CSV。该脚本不执行Swift构建。

## 定向Release验证

[release-after-cache-fixed-tests.log](release-after-cache-fixed-tests.log)记录111项定向用例中1项失败，失败发生在`World2BackendCandidateTests.testCandidateStopsAtomicallyWhenSnapshotReadbackFails`对错误文本措辞的断言。该日志不能写成全通过，也不能据这次失败推断底层快照保留行为失败；错误文本断言失败仍是该次执行的测试失败。

后续[release-archive-fix-tests.log](release-archive-fix-tests.log)记录22项用例、1项因未请求profiling而跳过、0失败。结果由日志中的`StartupRecoveryTests`6项（含1项跳过）及`World2BackendCandidateTests`16项明细和汇总行支持。这里的「22项1跳过0失败」仅描述这份定向Release日志，不代表完整回归或发布完成。

此前组合Release日志[release-combined-fixed-tests.log](release-combined-fixed-tests.log)记录202项、1项跳过、1项失败。兼容性、Dock与尺寸、布局缓存、energy-only、分岛测试均在该轮通过；唯一失败为`FixedSceneFrameTests.testQ22HalfBoxGridFindsNarrowClearCornerAfterRandomAttempts`随机数期望基线未计入每轮选择display所消耗的随机数。该期望已由后续轨迹版组合门覆盖并通过。此处保留为失败轮次历史，不代表当前结果。[失败行](release-combined-fixed-tests.log)。

随后轨迹版组合Release[release-trajectory-combined-tests.log](release-trajectory-combined-tests.log)记录238项、1项跳过、0失败，Q22修正门在该轮通过。静态边界框过滤组合[release-static-bounds-tests.log](release-static-bounds-tests.log)记录141项、1项跳过、0失败，包含6项静态框差分及maxFrame metadata兼容覆盖。两份日志各自代表一轮定向组合验证，不代表发布或实机验收完成。

真实round接触的600帧trial参考A/B比较[trial-reference-600.log](../island-parallel-2026-09-30/trial-reference-600.log)记录600个成功帧、5906个trial、4次late accept、0次exhausted53；提交结果、diagnostics及particles逐位相同。该轨迹没有实际全拒绝53样本，53梯子由单独测试覆盖，不能将梯子测试表述为真实轨迹覆盖。

## 已保存的profile历史

较早的120帧profile逐帧记录和汇总仍保留：[启动profile](startup-profile.csv)、[持续样本profile](profile-sustained-sample.csv)、[单线程前对照](profile-before-single-thread.csv)、[既有二进制单线程120帧记录](profile-single-thread-existing-binary.csv)及[汇总](profile-single-thread-existing-binary-summary.json)。相关`sample`输出保留为[startup-sample.txt](startup-sample.txt)和[startup-sample-sustained.txt](startup-sample-sustained.txt)。新旧数据来自对应日志标记的运行，不应拼成同一轮或归因于未记录的构建。

## 当前未验证事项

轨迹版组合Release与静态边界组合Release均通过；600帧真实round trial参考A/B比较完整提交结果、diagnostics和particles逐位相同，但实际全拒绝53样本仍未出现在该轨迹中。以下static-bounds数值同属旧fixture每帧窗口appearance工况，仅保留为该工况记录，不用于判断静止窗口下的性能改善、性能否决或并行收益。其Accelerate单线程稀疏后端1/4 workers墙钟p50为54.633/46.964ms、p95为71.294/86.232ms、p99为147.791/205.128ms，最大463.132/323.633ms。两组均600帧、模拟10秒、`exit_code=0`。[汇总](profile-static-bounds-600-summary.json)、[1 worker逐帧CSV](profile-static-bounds-600-workers-1.csv)、[4 workers逐帧CSV](profile-static-bounds-600-workers-4.csv)、[回放日志](profile-static-bounds-600-replay.log)。profile结束后的系统负载采样为总CPU406.6%，WindowServer47.1%，这是profile结束后的单一时点，不代表期间平均负载。[负载快照](process-load-after-static-profile.json)。修正StartupRecovery窗口历史后的新构建/profile尚未运行；实际startup FPS、全量slow、实际red、新正式包及实机验收未完成。Q65已实现并通过11项Release sleep短门。完整布局方案及差分门要求见[row-dof-cache-review.md](row-dof-cache-review.md)。
