# 同步稀疏材料步探针准备

日期：2026-09-21

本目录从共同充盈参考几何证据提交`39fbe9f`起建立，只准备无重力、无ground的round和treble真实资产充气第1至3帧。新实验保持共同`X(fill)`形态度量和局部面积目标、原质量、EA、`mu2D`、面积compliance、`dt=1/120s`、2个substep，以及与kernel约定的固定同步材料步预算。颈参考度量仍随fill改变，因此所有结果都必须把颈压力门写为「未满足」。本实验不扩ground、完整12场景或其他形状。

## 已冻结的逐行求解对照

`baseline-existing.json`由既有共同X充气CSV离线提取，没有重复运行稳定基线。可复算命令：

```bash
python3 data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/extract-existing-baseline.py
```

|形状|帧|fill|面积目标m²|实际面积m²|残差m²|真交叉|反向三角|边界去刚体形变mm|完成子步|CPU耗时ms|结果|
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
|round|1|0.008333|0.00443537|0.00438685|-4.85213e-5|0|0|1.745|2|34.167|完成|
|round|2|0.016667|0.00490577|0.00497163|6.58608e-5|0|0|4.405|2|33.991|完成|
|round|3|0.025000|0.00540032|0.00553157|1.31249e-4|0|0|6.949|2|33.767|完成|
|treble|1|0.008333|0.00438693|0.00426860|-1.18333e-4|0|0|1.056|2|39.519|完成|
|treble|2|0.016667|0.00485456|0.00466520|-1.89354e-4|0|0|2.406|2|38.471|完成|
|treble|3|0.025000|0.00534626|0.00500070|-3.45552e-4|3|0|3.441|1|19.219|`invalidTopology`|

逐行对照的round前三帧没有拓扑失败，但形状偏离持续增大。treble第3帧出现3组真实边界交叉，材料三角没有反向；失败步只完成1个substep，因此耗时不能按2个substep解释。既有对照没有同步材料步的外层目标函数或线性残差，不能用空值冒充收敛结果。

## 新结果表

新探针每帧保留初始与结束完整粒子位置，并记录下列帧级字段：`shape`、`frame`、`fill`、同一共同X曲线的`areaGoalSquareMeters`、`actualNetAreaSquareMeters`、`areaResidualSquareMeters`、`trueCrossings`、`invertedTriangles`、`minimumDeterminantFRelativeToCurrentX`、分别相对deflated输入与当前X的边界去刚体形变、`completedSubsteps`、`elapsedSeconds`、`failure`和`neckPressureGateStatus`。

每个外层材料迭代单独记录：`substepIndex`、`outerIteration`、`phiBefore`、`phiAfter`、`acceptedStepScale`、`linearResidualNorm`、`relativeLinearResidual`和`cpuSeconds`。该入口每个substep固定8个Gauss-Newton外层，用Accelerate稀疏Cholesky直接求解，所以没有线性迭代预算。`acceptedStepScale`是全体方向通过材料正向上限及总Phi下降回退后实际接受的比例。检查失败或`stalled`后停止当前形状，不继续使用失败末态。

正式复跑命令只覆盖两个真实形状各最多3帧：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run.sh
```

## 同步材料步结果

两形状均完成3帧和每帧2个substep，最终`stopReason=converged`、`failure=nil`、0真实边界交叉、0材料三角反向。这里的`converged`表示每个substep在固定上限内达到该入口的数值收敛条件；它不等于完整行为通过。共同X曲线目标和Kernel的`areaGoal`逐帧完全相等。

|形状|帧|面积目标m²|实际面积m²|残差m²|相对当前X最小detF|相对当前X边界形变mm|外层记录数|最大相对线性残差|墙钟/外层CPUms|
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|round|1|0.00443537|0.00446218|2.68028e-5|0.999774|0.135|12|4.27e-14|23.299/28.631|
|round|2|0.00490577|0.00493097|2.51999e-5|0.999774|0.123|11|4.10e-14|17.039/21.041|
|round|3|0.00540032|0.00542477|2.44441e-5|0.999775|0.115|11|5.72e-14|15.114/18.911|
|treble|1|0.00438693|0.00440957|2.26392e-5|0.991683|0.397|13|1.19e-13|20.692/25.059|
|treble|2|0.00485456|0.00487931|2.47470e-5|1.00014|0.281|12|1.57e-13|18.667/22.435|
|treble|3|0.00534626|0.00537018|2.39190e-5|1.00043|0.285|12|1.74e-13|19.118/22.377|

每个substep最后各有1条`acceptedStepScale=0`的收敛记录；其余接受步的比例全部为1。所有接受步均满足`phiAfter<phiBefore`，未出现回退比例或`stalled`。外层CPU时间由`clock()`累计，Accelerate可使用多线程，因此它可以高于墙钟时间，不能与墙钟逐项相加。

相对逐行对照，同步步把treble第3帧从3组真交叉、`invalidTopology`和-0.000345552m²面积残差变为0交叉、无failure和2.39190e-5m²残差；round前三帧残差绝对值也均下降。treble旧失败帧只完成1个substep，新结果完成2个，因此不能直接用两者的帧3形变或耗时作等工作量比较。相对共同X的边界去刚体形变为round0.115至0.135mm、treble0.281至0.397mm；相对deflated输入的形变随目标充盈上升，不应当被误判为漂移。

`solverAreaPressureAvailable=false`，本目录不引用旧XPBD的`solverAreaPressure`。本短实验说明同步求解消除了已知前三帧反例并得到很小的线性残差，但尚未验证更长充放气、ground、接触、自碰撞、松手行为或长期成本，且颈压力门仍未满足，不能标为整体行为通过或产品可用。

## 有限扩展结果

前三帧转绿后，仅扩展既有无ground的两形状三态静置、充放气和两条隔离拖拽。未运行4条ground场景。单点支撑拖拽的去刚体形变仍低于2mm，按既有量具规则只把两条拖拽改为固定对侧同一外环上的两个相邻真实节点。原单点证据移到`__deprecated/one-anchor-drag/`，材料参数和其他场景均未改变。最终10场景有6条运行到末帧、4条因`stalled`停止，行为通过计数为0；所有轨迹均0真实边界交叉、0材料三角反向。

|形状|场景|执行状态|首个停止帧|停止原因|末面积残差m²|边界形变峰值mm|相对当前X最小detF|子步成本中位/p99ms|
|---|---|---|---:|---|---:|---:|---:|---:|
|round|static-deflated|运行到末帧|无|无|1.65e-7|0.042|0.999781|1.264/8.560|
|round|static-normal|运行到末帧|无|定义性静止|约0|约0|1.000000|1.336/2.338|
|round|static-max|运行到末帧|无|无|-0.00147903|13.921|0.762050|1.245/14.370|
|round|inflation-cycle|失败|63|`stalled`|1.50e-10|63.170|0.999774|6.289/12.997|
|round|双锚拖拽松手|失败|143|`stalled`|3.36e-9|0.274|0.993521|5.915/20.641|
|treble|static-deflated|运行到末帧|无|无|2.03e-7|0.051|0.999947|1.656/8.879|
|treble|static-normal|运行到末帧|无|定义性静止|约0|约0|1.000000|1.562/2.387|
|treble|static-max|失败|41|`stalled`|-0.00148516|21.735|0.757579|10.801/20.811|
|treble|inflation-cycle|失败|73|`stalled`|-3.72e-11|64.547|0.991683|7.709/18.628|
|treble|双锚拖拽松手|运行到末帧|无|无|-3.94e-8|0.300|0.994064|7.210/9.753|

充放气的边界形变峰值跨越targetState切换，不能直接解释为单一目标态的轮廓漂移。round和treble充气分别在第63帧和第73帧接近normal平衡时`stalled`；对应末面积残差已接近0、0交叉、0反向，但按停止原因仍判执行失败。treble static-max在第41帧`stalled`；round static-max虽运行到末帧，两者分别留下-0.00147903m²和-0.00148516m²残差。有限柔度面积模型允许由非零残差产生本构反力，所以残差本身不计失败；13.921mm和21.735mm轮廓偏离及对应SVG留给产品形态审查。treble static-max的孔面积从同一个max输入态0.00121837m²降到停止点0.000741041m²，下降39.18%。环本体膨胀时孔适度缩小符合预期，该数值只记录幅度，不作为defect、未过门依据或legacy孔面积硬门。

![round static-max末帧](expanded/round-static-max-f60.svg)

![treble static-max停止帧](expanded/treble-static-max-f41.svg)

以下4张PNG由已保存的SVG边界和拖拽输入离线合成，没有新增物理运行。每张图内各面板使用完全相同的世界坐标范围。拖拽图以黑方块标出两个固定节点，以洋红圆点标出抓取或松手后的同一真实边界节点，以橙色叉标出抓取目标。

![round static-max同尺度对照](expanded/comparisons/round-static-max-comparison.png)

![treble static-max同尺度对照](expanded/comparisons/treble-static-max-comparison.png)

![round双锚拖拽同尺度对照](expanded/comparisons/round-double-anchor-drag-comparison.png)

![treble双锚拖拽同尺度对照](expanded/comparisons/treble-double-anchor-drag-comparison.png)

双锚点只定义试验支撑条件，不是产品约束或材料调参。round完成拖拽并进入松手阶段，但在第143帧`stalled`，未完成120帧release，因此不报告完整衰减。treble运行到末帧，抓点峰值跟随误差2.89e-7m，边界非刚性形变峰值0.300mm；松手前0.25s到末0.25s边界速度从0.003228降至0.000905m/s，形变峰值从0.300降至0.0855mm。孔面积从0.000705935m²变为拖拽末0.000706291m²，松手末0.000705939m²。该形变量明显小于旧逐行求解下的1.731mm，只能说明同步入口在此支撑和材料下响应偏硬，不能称手感通过。

最终结果见`expanded/manifest.json`、`summaries.csv`、`frames.csv`和逐外层`outer-diagnostics.csv`。`completed`或`converged`均不自动构成行为通过；`stalled`即使`failure=nil`也按失败保留。局部面积应力不解释为共享气压，`solverAreaPressureAvailable`始终为false，颈压力门仍未满足。

4条正式`stalled`状态及scratch只读instrumentation见`expanded/stalled-diagnostics.md`。新增浮点读数改变了近舍入阈值路径：round充气、round双锚拖拽和treble static-max在正式停止帧改走`converged`，treble充气则提前在第63帧`stalled`。因此instrumentation只证明终止对舍入路径敏感，不能把新增内部量反套给正式4个停止点。唯一实际进入回退的instrumented行没有受几何可行步限制，回退53次到2.220446e-16后最小trial Phi差仍为0。

## 最终停止语义与共享全腔压力

后续依次接入稀疏结构缓存、共享全腔压力、0.1微米停止精度和「施加完整微小修正后停止」4个上游提交。最终localCells重跑见`precision-stop-local-cells/`：10/10场景运行到末帧，0`stalled`、0failure、0真交叉、0材料反向，行为通过仍为0。数值停止反例已解除，但static-max轮廓读数基本不变；treble孔从同一个max输入态到静置缩小39.18%，方向符合环本体膨胀时孔适度缩小的预期，只记录幅度，不作为defect或硬门。旧切向双锚拖拽现在完成松手衰减，但该支撑和目标方向允许转动，数值只证明跟手与衰减，不判软硬。

sharedCavity与localCells的充气前三帧A/B见`shared-cavity-first3/`。round sharedCavity完成3帧；treble sharedCavity第2帧在仅完成1个substep后出现2组真实边界交叉并返回`invalidTopology`，0材料反向。经授权补测确认两对都是outer主体凹口的proper crossings，4个有向叉积严格异号，不是阈值假阳性。该反例尚未区分未实现的边界接触响应与压力/材料定义异常，因此不判全腔压力定义错误；按门停止，没有运行径向拖拽A/B。

`shared-cavity-first3/ccd-fixture/`用既有第1帧、第2帧坐标验证纯几何移动边界CCD。它在线性插值中于`tau=0.8617417700455254`检出outer-body边`67-68×76-77`的首次接触；tau处独立线段距离为0m，稍早时刻为正，`0.9*tau`全边界严格扫描无交叉。停用CCD与错误使用`0.5*tau`两项负控制均真实变红。该夹具不还原非线性outer轨迹，也没有接入接触势能或响应。

`self-contact-first2/`用同一binary重放treble首2帧：disabled在第2帧复现2组严格真交叉；barrier第2帧保持0交叉、0反向且净面积继续增长。通过该门后，`self-contact-first3/`中的round和treble barrier均完成3帧。`radial-drag-ab/`随后运行2形状×2模式的径向双锚拖拽：localCells两条完成并观察到跟随、非刚体形变和松手衰减；sharedCavity+barrier两条都在松手第51帧停止，round出现支撑邻域body三角近退化，treble是0严格交叉但小于静态tolerance的近接触。本批不把完成写成整体行为通过，也不修改静态判据或模型参数。

`notes-large-force/`已按历史notes真实抓取部位准备单场景入口，并以`-warnings-as-errors -O`编译通过，但尚未运行物理。它用固定近侧音符头小段代替未实现的墙，沿历史1.0m/s×200mm方向推远侧音符头，记录实际抓取反力、严格交叉、间隙、材料有效性、形变和完整松手恢复。必须先通过局部压缩新材料的round、treble和充气前3帧门，再运行notes；不覆盖ground、window或真实墙接触。

## 压缩抗性形态能量真实资产门

同一binary仅将`scaleInvariantShear`替为`compressionResistant`。round径向拖拽的旧形态能在松手第51帧因局部body三角趋近秩1停止，最小detF为7.865807e-9；新形态能完整运行165帧，最小detF为0.882995，0严格交叉、0材料反向，峰值抓力1.211130N、峰值边界去刚体形变4.21090mm，松手速度0.0336635到2.77541e-5m/s。treble两种能量均运行165帧，新形态能最小detF为0.886255，峰值抓力0.386161N、峰值形变9.31248mm、松手速度0.138148到0.000533792m/s。旧手感数字不是硬门，这些只证明既有round局部压扁反例解除，且该支撑协议有跟手、局部形变与松手衰减。

新形态能下round与treble充气首3帧均`converged`，0严格交叉、0材料反向，净面积分别增长0.00142690189m²和0.00141830417m²。treble全程最小detF为0.990971，第3帧本身为0.996705，不能混用。新材料耗时更高，仍只是在本机`swiftc -O`短原型中的研究成本，不构成产品性能或整体行为验收。

`notes-large-force/`在新材料下实际运行但未通过：disabled第4帧有2组主体严格交叉；barrier第5帧0交叉、0材料反向却以`factorizationFailed`停止，最小gap为6.460986e-14m、已执行段峰值抓力416.877109N。轨迹没有进入保持或松手，恢复尚未验证；固定支撑不是产品墙，也未覆盖ground、window或真实墙接触。缓存和矩阵数值离线诊断尚未得出真因，不能把极小gap写成停止根因。

## 面积加权接触能量notes反例

`notes-contact-energy-scale/`在同一binary中比较原barrier与`areaWeightedBarrier`，其余真实notes协议和预算不变。原barrier同类f5`factorizationFailed`，面积加权候选延后到f9仍`factorizationFailed`。新候选到失败前0严格交叉、0材料反向，最小gap1.009295e-10m、峰值抓力1010.952136N、跟随误差20.219mm，且未完成移动、保持或松手。因此该候选未通过，按门没有重跑round/treble径向或充气首3帧。新目录保留frame8/frame9全粒子坐标及同尺度SVG。该结果不否定面积权重公式的数学测试，只说明当前固定预算和真实大外力协议仍数值停止；不据此调整接触距离、抓取柔度、材料、步长或迭代数。

## 判读边界

本实验只判断同步材料步能否在同一共同X能量下改善前三帧的面积跟随、局部形态和treble真交叉反例，同时保留材料三角正向。面积不增长、真实边界交叉、材料反向、非有限状态或Kernel failure均直接保留为失败。无交叉只表示本短段没有触发该失败，不能当作完整行为通过。CPU记录用于报告实际成本，不在本轮增加性能修补或第二条优化方案。
