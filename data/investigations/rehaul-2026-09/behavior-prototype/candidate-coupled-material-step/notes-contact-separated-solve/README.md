# notes接触分离求解动态门

日期：2026-09-22

状态：接触分离求解Kernel已完成12帧前门和384帧完整手势；数值与拓扑门通过，但notes跟随、抓力和释放形态恢复不满足行为要求。两条径向165帧及两形状充气首3帧回归完成。

任务标识：`notes-contact-separated-solve-2026-09-22`。输出目录：`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-separated-solve/`。红基线运行时间为2026-09-22T16:03:33+0800，定向重放时间为2026-09-22T16:07:09+0800。

本目录只验证真实notes固定支撑大外力协议。输入为normal/fill0.5，固定节点84和83，抓取节点41，方向`[-0.9533999322530075,0.3017094118186584]`，以1m/s移动200mm（24帧），保持240帧，松手120帧，总计384帧。材料为`compressionResistant`，面积为`sharedCavity`，接触为`areaWeightedBarrier`，`dt=1/120s`、2substeps、每子步8outer。没有ground、window或真实墙接触。驱动不改变能量、材料、参数或预算。

逐帧结果保留实际抓力、跟随误差、去刚体边界形变、边界残余速度、严格交叉边对、材料Jacobian、非相邻边界最小gap、面积和共享压力、完成状态、墙钟与outer CPU。首失败同时保存失败步入口的坐标、速度、`previousPositions`、inverse mass、grab目标和柔度、frame、末次可读substep及outer，以及上一接受帧和失败返回坐标。`replay-prefix`和`replay-full`是定向重放入口，不是通用恢复框架。

## 旧Kernel红基线

一行命令：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-contact-separated-solve.sh prefix
```

12帧前门实际在frame8以`factorizationFailed`停止，末次可读位置为substep1、outer4。失败前0严格交叉、0主体严格交叉、0材料反向，最小材料Jacobian为0.878057，最小gap为1.571421e-10m，峰值抓力595.142790N，峰值跟随误差11.902856mm，峰值去刚体形变17.673421mm。Kernel墙钟累计0.213287s。既有同协议证据在同一commit记录frame9分解失败，本次提前1帧，不能写成逐帧复现；两次均证明旧表示未越过原失败区间。

冻结入口的独立进程协议重放运行到frame8时返回`completed`，未重现该次分解失败。旧表示的失败帧与本次独立重放结果不一致，原因未继续审计；冻结文件仍完整保留了原失败步输入，但不能宣称单步或新进程确定性重现。按本阶段限制不继续做多轮离线审计；接入新Kernel后以前缀是否越过frame9且行为门同时成立作下一步判断。

原始文件：`prefix-results.json`是逐帧和汇总结果，`prefix-failure-replay.json`是失败入口冻结状态，`prefix-replay-results.json`是一次重放结果，`prefix-run.log`与`prefix-replay-run.log`是控制台输出。`prefix-trajectory.svg`以统一世界尺度显示初态、上一接受帧和失败返回帧。黑方块为固定点，洋红圆点为抓点，橙色叉为目标。

![旧Kernel前门轨迹](prefix-trajectory.svg)

## 接触分离求解实测

Kernel来源提交为`531d60de9e79738e82f60661dfbaece4a74c4dec`，本分支接入提交为`a5573c926f992aaeda59c8ae646789e6b409edb2`。本分支46/46数学回归通过。12帧前门于2026-09-22T16:21:09+0800完成到frame12，0严格交叉、0材料反向，最小材料Jacobian为0.877781，最小gap为6.044550e-12m，越过旧表示的第8至9帧失败区间。

384帧完整手势于2026-09-22T16:21:51+0800完成，0严格交叉、0主体严格交叉、0材料反向，最小材料Jacobian为0.877511，最小gap为9.261705e-13m，Kernel累计墙钟13.3990s。这证明分离表示完成了固定预算下的数值和拓扑门，但不代表notes行为通过。

移动末frame24的目标位移为200mm，抓点实际只移动54.852111mm，跟随误差145.147889mm，对应抓力7257.394438N，去刚体边界形变17.697029mm。保持末frame264仍有145.090215mm跟随误差、7254.510728N抓力和17.712450mm形变。松手后早30帧边界速度均值为8.062297e-7m/s，晚30帧为1.320423e-8m/s；速度衰减成立，但形变从保持末17.712450mm只降至末帧17.709761mm，减少0.002689mm，不能称形态恢复。最后抓点仍距初始位置54.899587mm。下一步需要判断这一大跟随误差、抓力和持久形变，不在本次通过数值门后自行改物理或预算。

`separated-gesture.svg`由现有逐帧指标绘制，标出initial、移动末、保持末、release早和release末。蓝线显示形变在松手后基本保持，橙线显示加载期间跟随误差，绿线显示松手速度衰减。现有完整输出只保存初态、移动末和松手末坐标，因此本图不伪造保持末或release早的形状坐标。

![接触分离完整手势指标](separated-gesture.svg)

## 后置回归

round径向165帧完成，0严格交叉、0材料反向，最小材料Jacobian0.882995，去刚体形变峰值4.21090mm，松手早晚速度均值从0.0336635降至2.77541e-5m/s，早晚形变峰值从1.74365降至0.0162300mm。treble径向165帧完成，0严格交叉、0材料反向，最小材料Jacobian0.886255，形变峰值9.31248mm，松手早晚速度均值从0.138148降至0.000533792m/s，早晚形变峰值从6.42000降至0.0891680mm。两条回归保住了既有柔软局部形变和松手衰减。

round与treble充气首3帧均完成且0严格交叉、0材料反向。第3帧面积增长分别为0.001426902m²和0.001418304m²。round全程最小材料Jacobian为0.998544；treble全程最小值为frame1的0.990971，末帧值为0.996705，二者不可混写。

新Kernel逐帧输出为`separated-prefix-results.json`与`separated-full-results.json`；后置回归位于`regressions/`。这些结果的`sourceCommit`记录运行时Kernel提交`a5573c9`，本README、驱动选择开关、输出和SVG由后续证据提交归档。

## 后续运行门

当前阶段门已按顺序完成，没有扩到ground、多球、窗口或七形状。程序退出0只表示证据成功写出；本次结论来自逐帧状态与行为指标。
