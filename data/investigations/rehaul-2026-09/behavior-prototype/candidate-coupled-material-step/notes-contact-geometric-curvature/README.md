# notes接触几何曲率动态probe

日期：2026-09-23。任务标识：`notes-contact-geometric-curvature-2026-09-23`。

状态：正式Kernel已接入，12帧前门、一次从初态开始的384帧完整手势和既定四条后置回归均完成。数值与拓扑门通过，释放初期存在快速回弹和振荡；有界能量诊断表明主要由释放前储存的材料和边势能驱动，产品手感尚未验收。旧接触距离精度版本在frame42的hold阶段`stalled`；旧Schur分离版本完成384帧、0严格交叉，但形变在松手后几乎没有恢复。

Kernel来源提交：`847fcfe0c1f447c04a7efb842f3bd828a00181ae`。本隔离分支接入提交：`07047bbf8ae84b4d64a23c6f54fd87ad151415ad`。只引入正式`Kernel.swift`和`KernelTests.swift`，逐文件Git对象哈希与来源提交一致，没有合并来源分支其他文件。

## 12帧前门

按下文`prefix`命令从初态运行到frame12。运行结果：`ran-to-requested-end`，0严格交叉、0材料反向、无停止，最小非相邻边界gap为9.033812e-6m，最小材料Jacobian为0.707532。峰值抓力1.617031N，峰值跟随误差0.032341mm，峰值去刚体形变31.980300mm。最大单帧粒子位移8.760781mm发生在frame1顶点38。`prefix-results.json`、`prefix-run.log`保留逐帧及逐outer原始数据，结果内`sourceCommit`是接入后的真实提交。

## 384帧完整手势

按下文`full`命令从初态运行一次，未使用前门末态或旧版冻结状态。运行结果：`ran-to-requested-end`，0严格交叉、0主体严格交叉、0材料反向、无停止；最小gap5.600561e-6m、最小材料Jacobian0.376319，均发生在拉动末附近。峰值抓力18.943386N、峰值跟随误差0.378868mm，均在frame24。frame24目标移动200mm，抓点实际移动199.621155mm，去刚体形变59.405335mm。hold末frame264抓力7.288814N、跟随误差0.145776mm，去刚体形变62.428118mm。

release首帧frame265最大粒子位移106.629666mm，frame266升至全程峰值135.806890mm（顶点39），frame267仍为103.342648mm。相较拉动阶段每帧约8.33mm的目标移动，释放明显更快，但位移大小本身不能判为数值错误。去刚体形变从hold末62.428118mm降至release末frame384的0.360317mm，降幅99.422829%；松手早30帧与晚30帧边界残余速度均值分别为1.014291m/s和0.003814m/s。抓点末帧仍距初始位置13.712616mm。释放初期伴随形变振荡：frame266为16.349460mm，frame267回升到49.303741mm。最终形态恢复的证据成立，快速回弹的产品手感仍待完整模型评估。

原始结果为`full-results.json`和`full-run.log`，其中`sourceCommit`为`1399719696f949a02a326d1361e2dbb9892aa965`；没有数值停止，所以没有失败入口文件。`full-contours.svg`从真实positions绘出初态、frame24拉动末、frame264 hold末、frame265 release首帧和frame384 release末帧，五个面板使用相同世界尺度。它没有frame266轮廓，因为当前驱动未保存该帧positions；该帧最大位移由当帧入口与出口positions直接计算并保存在JSON中。SVG文件需要人工查看轮廓，XML可解析本身不是视觉验收。

## 释放能量诊断与后置回归

相邻`notes-contact-release-energy-diagnostic-2026-09-23/`目录保存一次从初态到frame284的有界重放、f263至284每substep能量与状态、f264至270轮廓和处理脚本。释放入口机械总能量0.412019667J；40个release子步最高能量仍是入口值，最高子步出口仅为入口的63.2512%。f265第2子步局部增加0.004852057J，应保留这个数值边界；释放命令处positions和velocities完全连续，不能称释放命令瞬间搬点。释放前主要储能为材料0.308518717J、边0.093955341J。这个诊断支持储能释放驱动快速回弹，不等于真实空气中的产品手感。

经主代理审阅该诊断后，执行既定四条后置回归。round径向165帧完成，0严格交叉、0材料反向，最小材料Jacobian0.882995，去刚体形变峰值4.210896mm，松手早晚边界速度均值从0.0336635降至2.77541e-5m/s，早晚形变峰值从1.743653降至0.016230mm。treble径向165帧完成，0严格交叉、0材料反向，最小材料Jacobian0.886255，形变峰值9.312478mm，松手早晚边界速度均值从0.138148降至0.000533792m/s，早晚形变峰值从6.419996降至0.089168mm。两条径向维持局部柔软形变和松手衰减。

round和treble充气首3帧均完成，0严格交叉、0材料反向。frame3面积增长分别为0.001426902m²和0.001418304m²。round全程最小材料Jacobian0.998544；treble全程最小值为frame1的0.990971，frame3值为0.996705，不能将末帧值当作全程最小值。原始结果为`round-radial-results.json`、`treble-radial-results.json`、`first3-results.json`及同名运行日志，三次命令分别为runner的`round-radial`、`treble-radial`、`first3`模式，结果内`sourceCommit`为`694191505e289572f31fa6b9d593b7694c4c5e2c`。后置回归保存既有正向行为，不代表产品手感或产品回归验收。

## 固定协议

驱动复用`notes-contact-separated-solve/NotesContactSeparatedSolveMain.swift`的真实notes设置。初态normal、fill0.5，固定顶点84和83，抓顶点41，方向`[-0.9533999322530075,0.3017094118186584]`，以1m/s移动200mm共24帧，hold240帧，release120帧，总计384帧。0重力、无地面；`sharedCavity`、`areaWeightedBarrier`、`compressionResistant`；`dt=1/120s`、2substeps、每子步8outer。质量、柔度、能量、gradient、CCD和预算沿旧驱动。固定支撑可能阻碍200mm目标，因此跟随误差单独不能判失败，也不因误差削弱接触。

## 执行记录与范围

按显式路径接入正式提交的`data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift`及相应KernelTests，没有带入来源分支其他文件。先运行`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-contact-geometric-curvature.sh prefix`，检查12帧前门，然后从初态运行同一命令的`full`模式一次。两次均无数值停止，所以没有失败入口文件；驱动在出现首次停止时会保留入口、前一接受帧、失败返回帧和逐outer诊断。

完整384帧后的快速回弹先经主代理审阅轮廓，再按其要求用有界能量诊断确认释放前储能、释放边界连续和40个release子步没有超过入口能量，随后才运行`round-radial`、`treble-radial`和`first3`。两条径向各165帧，充气首3帧覆盖round和treble。此目录仅为data原型，没有进行产品回归、全量运行或出包。

## 数据与判读

`prefix-results.json`及`full-results.json`记录逐帧stop、严格交叉、材料反向、minGap、minJ、抓力、跟随误差、去刚体形变、释放速度、粒子相对帧入口的最大位移、部分关键帧positions和outer诊断。报告级字段给出最大单帧位移及对应帧、顶点。若有失败，`*-failure-replay.json`记录失败步入口的positions、previousPositions、velocities、inverse masses、抓取目标或release空目标，以及末次substep和outer。`*-run.log`保存控制台输出。初态、拉动末、hold末、release首帧、release末帧轮廓由`make-contours-svg.py`从实际positions绘制；提前失败则只绘制已产生的帧和首次停止帧，不补画未发生的阶段。SVG需要实际查看形状，XML有效性仅证明文件可解析。

判断时区分数学门和行为门。数学门查看cross/invert/stop/minGap/minJ；行为门结合抓力、跟随、去刚体形变、释放前后恢复和最大单帧位移。完整手势必须实际推进并恢复，0交叉本身不足以认定通过。
