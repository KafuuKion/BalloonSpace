# notes删边候选释放机械能诊断

来源固定为`42de9101e3c3342e743277f77d28eeb85dd48b14`。新face-only全手势原始结果在相邻`notes-face-only-contact-2026-09-23/full-results.json`，其报告内`sourceCommit=faa8a1906c13b2eb561391abe9c2a719ab330fc3`；旧留边对照来自`notes-boundary-integrated-contact-2026-09-23/full-results.json`，其报告内`sourceCommit=63cf421fa19cedd8c040dcd7d65d5ddf8faf06c0`。两条都为真实notes、固定84/83、抓41、0重力、fill0.5、`sharedCavity`、`boundaryIntegratedBarrier`、`compressionResistant`、dt=1/120s、2substep、每子步8outer。新候选只移除91条membrane边和5条neck边，保留knot及统一三角μ；本诊断不改Kernel、质量、阻尼或材料。

两份全手势JSON在f264保存了完整positions、previousPositions和velocities，故`ReleaseEnergyMain.swift`直接从各自f264的`resultState`恢复，并从资产重建相同质量及固定支撑。松手后按原子步长1/240s连续运行40次单子步，不重跑384帧。逐子步结果为`release-substeps.json`，同一编译二次短运行留于`release-substeps-repeat.json`；`analyze.py`生成`energy-summary.json`。恢复后的新候选f265至f267与原轨最大位置差4.94e-12m、速度差6.99e-10m/s，旧留边可保存的f265差分别为3.23e-12m与6.83e-10m/s。两条f264出口与f265入口的位置、速度差均为0，因此短恢复用于释放段能量判读成立。二次运行的末段浮点轨迹有差异，旧留边f284机械能分别为0.000748和0.000759J，但两个短运行的40个子步均没有正增能；不宣称逐位重现晚段。

能量单位为J。质量加权动能为自由点`Σ(1/2)m|v|²`，自由质量0.002779705kg；边势能按tension-only膜边/颈边与双向knot原规则，三角势能调用同一`compressionResistantEvaluation`，面积能为`(A_actual-A_goal)²/(2α_A)`，接触能直接取同一`BoundaryIntegratedContact.evaluate`。这些势能加动能构成松手后机械能；f264松手前另计grab弹簧能。这个和不含求解目标的惯性项`phi`。松手后grab不存在，重力为0；固定84/83每子步位移0，故固定支撑功及外力功均为0。每个自由点的出口速度与位置差除以子步时长完全一致。

|读数|face-only|旧留边|
|---|---:|---:|
|f264松手前含grab机械能|0.234604775|0.410521545|
|移除grab势能|0.000173430|0.000570408|
|f264松手后机械能|0.234431345|0.409951137|
|其中三角势能|0.234047920|0.316468935|
|其中膜/颈边势能|0|0.084345449|
|其中面积能|0.000376179|0.009122754|
|其中接触能|0.000007243|0.000013797|
|f265第1子步机械能变化|-0.103207991|-0.161693901|
|f265第2子步机械能变化|-0.044392639|-0.103640776|
|f265末机械能/动能|0.086830715/0.066911000|0.144616460/0.049522554|
|f265末质量加权速度RMS|6.938481m/s|5.969214m/s|
|f265最大单帧粒子位移|123.696mm（点41）|80.086mm（点41）|
|f265峰值单点速度|15.280m/s（点41，质量12.755mg）|11.389m/s（点44，质量17.793mg）|
|40子步末机械能|0.001076076|0.000747967|
|40子步正增能次数，主运行/二次运行|0/0|0/0|

face-only保持末虽只有0.234431J的松手后机械能，低于旧留边的0.409951J，却在f265末有更高动能和质量加权速度。face-only的f265两子步三角势能从0.234048J降至0.019882J，动能从近零升至0.066911J，机械能净降0.147601J。首子步最大点位移63.667mm、峰速15.280m/s，次子步最大点位移60.472mm；与整帧最大123.696mm同量级，且恢复状态连续，因此124mm读数有实际速度和储能释放支撑，不是位置瞬跳。单点峰速须结合约12.755mg的该点质量看，不能用峰速代替整体动能或产品手感。

face-only的40个释放子步机械能从0.234431J持续降至约0.001076J，最大单步能量变化也为负（-3.41e-5J）；没有明显持续数值注能。f265第一子步从几乎零动能开始就损失约0.103208J机械能，因此不能把该净损失简单归给当前1.5/s的速度阻尼；本次没有进一步拆分隐式积分和求解过程各自的耗散。旧留边同样有较大的首帧离散耗散。这里的总能量下降只排查注能，不是「回弹手感通过」：删边候选的能量释放更快、f265位移更大，f267抓点已沿拖拽轴回到-130.228mm，晚期速度仍高于旧版。当前2.8g仅为乳胶，尚无内容物/附加空气质量及产品空气阻力；这些是未接入项，不能未经对照直接指定为本次幅度的根因。本目录不提出参数修法。

复核命令在本目录所在worktree根运行。编译：`swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-notes-release-final-cache data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift data/investigations/rehaul-2026-09/behavior-prototype/probe/AssetAdapter.swift data/investigations/rehaul-2026-09/behavior-prototype/probe/Metrics.swift data/investigations/rehaul-2026-09/behavior-prototype/probe/ProbeOutput.swift data/investigations/rehaul-2026-09/behavior-prototype/candidate-local-inflation/CandidateLocalInflationAdapter.swift data/investigations/rehaul-2026-09/behavior-prototype/candidate-shared-inflation-reference/SharedInflationAdapter.swift data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-face-release-energy-2026-09-23/ReleaseEnergyMain.swift -framework Accelerate -o /private/tmp/balloon-v2-notes-release-energy`。短运行：`/private/tmp/balloon-v2-notes-release-energy Resources/meshes data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-face-only-contact-2026-09-23/full-results.json data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-boundary-integrated-contact-2026-09-23/full-results.json data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-face-release-energy-2026-09-23/release-substeps.json`。汇总：`python3 data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-face-release-energy-2026-09-23/analyze.py`。原始短运行stdout见`run.log`与`repeat.log`。

## main归档与来源固定

本目录从提交`8c547017f1275bfea1385afae86a669a42b4770a`按路径归档。新增`run-release-energy.sh`将结果所用Kernel固定为`e47f4354baefc6ebaefa3d531100c38eedb473b3`，从已归档f264状态恢复并计算40个单子步；相关适配器与notes资产和运行来源一致。此脚本仅用于重放已保存状态，不会运行384帧手势。本次只归档已有日志与JSON，没有重算。
