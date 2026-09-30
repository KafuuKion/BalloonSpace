# Legacy挤压退避测试夹具审阅：2026-09-30

范围：只读检查`SqueezeReleaseThresholdTests`、`RetreatStateMachine`、`PhysicsWorld`的当前退避路由、历史扫描README/raw数据及`resume-input-squeeze-tests.log`。未构建、未运行测试、未修改生产或测试源码。

## 当前失败说明

测试前半段先在空屏稳定round球，把球移到屏幕下方，再用顶边固定的全宽横带从上往下压。它预期普通窗口与底墙形成相反接触，接触方向上的宽度挤压量`q = 1 - projectedWidth / goalWidth`达到阈值并连续满足驻留时间，最后由`RetreatStateMachine.observe(contacts:...)`记录窗口ID并退到后层。

当前测试只把`settings.maxAreaDeficitSlider`设为100，确实将面积亏空路线设为无穷门槛；`settings.maxSqueezeSlider`仍为默认50，即`q >= 0.50`。运行记录`resume-input-squeeze-tests.log`最终`debugRetreatReason`为「无」、层级仍为normal，说明在本轮build的这组轨迹中没有成功进入被测挤压退避状态。该日志没有保留对侧接触对、最大`q`或累计`compressionDuration`，所以不能仅凭结果断言失败点究竟是接触对缺失、`q`不足0.50还是未连续驻留满时长。

帧首`PhysicsWorld.applyCrowdingRetreat`另有三条路线：crowded、covered、crushed。`maxAreaDeficitSlider=100`只关掉crushed；默认面积滑块45时，crushed可能抢在后续对侧接触路径之前退避。默认`maxSqueezeSlider=50`同时用于covered判定和状态机挤压判定。covered还要求`engulfingWindowID`覆盖包围盒达到默认0.9。若断言要求具体原因为「挤压」，夹具必须避免crowded/covered/crushed先触发，且在接触路线维持有效的对侧窗口/底墙接触。

## 历史数据能说明什么

`data/investigations/squeeze-release-threshold/README.md`第1、2、8节及`raw/truth-column.txt`记录的是2026-09-18的扫描：触发阈值为宽度挤压量0.50、面积亏空阈值0.45；横带上边缘固定、下边缘下压；历史真值下round球盖住40%包围盒时，重叠比0.411、挤压峰0.276，20%时挤压峰0.152。文档把这个几何称为当时唯一稳定进入「挤压」路线的构造。

这些数值来自历史隔离快照和单文件runner，README也注明多项后来决策落地后，旧命令不能复现部分旧轨迹。尤其0.276和0.152量的是退避后稳定姿态在缩窗档位的挤压峰，证明了「40%档不该返回、20%档应返回」在那条历史轨迹上的行为；它们不证明当前setup阶段曾产生足够长的相反接触，也不能直接推导当前触发阈值必须设为0.25。

## 建议的最小测试输入调整

下一次验证建议只在该测试的`PhysicsSettings`夹具中加入`settings.maxSqueezeSlider = 25`，保留`maxAreaDeficitSlider = 100`。这是已有支持设置，明确把当前宽度挤压触发门从0.50调为0.25；它不改legacy生产逻辑。不要改静态`RetreatStateMachine.retreatDelay`、release overlap 0.30或历史断言。保留测试要求的实际world步骤：setup必须观察到`debugRetreatReason == "挤压"`和`.behind`；40%档必须继续保持后层；20%档必须在5帧内回`.normal`；随后120帧不得再次退避或换层。

该调整是有依据的首个候选，不是已验证结论。历史40%稳定档挤压量约0.276，落在新0.25与旧0.50之间，但它不是setup峰值。若新阈值导致covered先触发、仍然没有挤压退避，或改变初始形态使40%/20%返回语义不同，应保留失败并读取setup期间的实际对侧接触、q与驻留累计读数，再基于可观察轨迹调整窗口行程/驻留区间；不得仅把原因断言改成任意退避，也不得移除40%、20%或无闪烁断言。

独立返回门限测试`testSqueezeReleaseUsesItsOwnThresholdNotTheCrushOne`已经直接覆盖0.28与0.33的状态机比较。独立压扁路线仍由`SpawnFitTests.testNotesCrushedIntoItselfMovesToTheBehindLayer`、`SpawnFitTests.testSquashedRoundStaysInTheNormalLayer`及`RetreatFlickerHysteresisTests.testCrushReleaseWaitsOutTheSameDwell`覆盖。测试输入仅隔离该世界级挤压场景，不应改这些门或生产默认值。

结论边界：在当前源码与Release log下，几何路线没有成功建立「挤压已退避」前态；40%和20%的释放真值是历史证据，不是当前运行的已测结果。`maxSqueezeSlider=25`建议尚未运行验证。
