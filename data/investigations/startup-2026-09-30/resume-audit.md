# 恢复审计：2026-09-30

范围：只读检查`CLAUDE.md`、`docs/development-guide.md`第2、3节、暂停检查点、当前diff、测试runner、2.1保存补丁及`balloonctl`命令面。没有编译、运行测试、改生产文件或操作App界面。

## 恢复顺序与2.0回归

先解决Dock AXList诊断接线和Release回归，然后构建/验证2.0.0 build3并完成真实交互验收；通过后再启用2.1。build2仍是交互失败的旧包，build3当前只有版本配置，没有实际构建与运行证据。

完整Release回归先以jobs2运行`swift build -c release --build-tests --jobs 2 -Xswiftc -enable-testing`，再以同一scratch目录和`--skip-build`复用产物，先8路并行跑除共享屏幕套件外的全部测试，再把6个套件逐个串行执行：`DisplayRebuildTests`、`ClickFlickerTests`、`SameFrameSkipTests`、`VerticalDualDisplayTests`、`RenderSurfaceTests`、`FrameLoopProbeTests`。`BALLOON_SLOW_TESTS=1`用于打开慢探针门，避免“全量”实际跳过慢探针。范围是Package.swift全部测试目标，因此包含`BalloonSpaceTests`和`BalloonWorld2Tests`，也覆盖Core与MeshKit测试。现有`scripts/dev/test_fast.sh --slow --workers 8`可参考其两层筛选与并发分组，但它内部构建默认Debug且没有`-Xswiftc -enable-testing`，不能原样承担上述Release门；执行时需显式用Release配置和`--skip-build`。

本轮意义是验证Dock采样、IPC和抓取修复与当前Release集成后的回归。无需重跑337项故障注入：它是独立变异构建工作，既有全slow不因新增未被standalone调用的API自动失效；旧结果保留为历史适用证据，不能称为当前工作树全337通过。不要把独立性能基准、N4/Q82长跑或变异任务夹入全量回归；它们分别回答性能、实验轨迹或故障注入问题，不影响本次2.0发布门。不要stage两份旧n4未完成日志。

## 2.1补丁适用性

保存补丁为`data/investigations/island-parallel-2026-09-30/v2.1-applied-before-pause.diff`，目标是在build2版本上把五处生产文件改为2.1.0 build1并加入岛并行配置。只读`git apply --check`结果：整份补丁在当前工作树失败于`packaging/Info.plist:17`，因为当前已是2.0.0 build3；排除Info.plist后其余补丁可应用。应用前仍应以build3当前源码为基线，重新生成2.1变更并把plist直接设为2.1.0 build1，不得沿用build2前像哈希。

暂停前的ownership记录证明5个2.1目标文件已恢复到e23b6e9对应内容，产品并行仍关闭；新增配置测试保存在`__deprecated/v2.1-pending-2026-09-30/`并由补丁携带。当前AppDelegate.swift和IPCCommands.swift已包含未提交的Dock诊断工作，补丁检查可通过不代表语义已合并：保留现有只读Dock诊断入口，同时接入2.1运行配置查询/设置。World2BackendCandidate.swift、World2ProductSmoke.swift及测试目标在当前工作树未显示2.1相关未提交改动。补丁清单要求的快照镜像在暂停前记录中一致；正式启用时仍须重新核对当前源与prototype镜像，再做配置测试及Release门。

## balloonctl与运行态验证入口

`Sources/balloonctl/main.swift`提供`windows`、`retreat`、`settings.get`、`settings.set`、`add`、`remove`、`list`、`pause/resume`等运行态命令。设置经`settings.set --key ... --value ...`调整；`add --shape ... --color ... --count ...`用于出生/生成气球。命令列表没有专用抓取命令，抓取需要用户在真实App窗口里用鼠标完成，并用`ping`、`list`、`windows`与`retreat`辅助判读。恢复后Dock诊断IPC应在`windows`响应中提供AX采样状态、AXList矩形、匹配CG窗口ID和是否阻挡所有气球层；AX未授权或采样缺失时不能以夹具通过代替原生验收。

## 需要保留的证据边界

本记录只给恢复调度与补丁适用性建议，不表示任何尚未执行的Release回归或用户界面验收已经通过。依据为暂停检查点、项目状态、`scripts/dev/test_fast.sh`、`Package.swift`、`Sources/balloonctl/main.swift`及岛并行补丁审计文件。

## 2026-09-30恢复后的Release回归

当前Package Release测试构建已由主agent以jobs4完成，104.57秒，exit0，记录在`resume-release-build.log`。随后在HEAD `e23b6e9e192cff345c75095b85f8264e9b0ba6c7`上复用产物执行：`BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1`，`--skip-build --disable-sandbox`，普通层9路，排除6个共享屏幕套件；随后以一个OR过滤表达式串行执行6套件。第一层进度到1045/1045，但`SqueezeReleaseThresholdTests.testRetreatedBalloonReturnsOnlyAfterTheWindowStopsPressingIt`失败3项断言：预期挤压退避，实际走到压扁分支。第二层37项，1项因当前仅单屏而跳过，0失败。该skip来自`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，它要求存在原点不为(0,0)的显示器。完整命令、UTC时间、目标范围、日志及启动/结束工作树diff见`resume-regression/`。

失败用例专测挤压退避的驻留与释放门，测试名`testSqueezeReleaseUsesItsOwnThresholdNotTheCrushOne`也表明它要隔离验证两套门限；当前默认面积亏空设置先触发压扁退避，导致进入挤压分支的前置条件不成立。主agent决定在该测试输入将`settings.maxAreaDeficitSlider`设为100以关闭竞争的压扁路线，同时保留真实窗口挤压、归还和不闪烁判据。独立压扁覆盖仍在`SpawnFitTests.testNotesCrushedIntoItselfMovesToTheBehindLayer`、`SpawnFitTests.testSquashedRoundStaysInTheNormalLayer`及`RetreatFlickerHysteresisTests.testCrushReleaseWaitsOutTheSameDwell`；这一测试夹具修正不要求改生产逻辑。故本轮并行层记录为回归失败，待隔离测试输入后复验，不把本轮标为全绿。

回归期间工作树跟踪diff哈希出现变化；对比快照发现只有主agent更新`PROJECT_MAP.md`与`PROJECT_STATUS.md`，未观察到生产源码改动。未重编，未跑337变异门，也未stage两份未完成N4日志。
