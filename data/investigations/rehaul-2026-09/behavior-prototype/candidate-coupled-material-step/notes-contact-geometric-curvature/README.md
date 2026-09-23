# notes接触几何曲率动态probe

日期：2026-09-23。任务标识：`notes-contact-geometric-curvature-2026-09-23`。

状态：正式Kernel已接入，12帧前门和一次从初态开始的384帧完整手势均完成。数值与拓扑门通过，释放初期存在明显单帧突跳，行为门暂不判通过；后置回归等待主代理审阅轮廓和指标。旧接触距离精度版本在frame42的hold阶段`stalled`；旧Schur分离版本完成384帧、0严格交叉，但形变在松手后几乎没有恢复。

Kernel来源提交：`847fcfe0c1f447c04a7efb842f3bd828a00181ae`。本隔离分支接入提交：`07047bbf8ae84b4d64a23c6f54fd87ad151415ad`。只引入正式`Kernel.swift`和`KernelTests.swift`，逐文件Git对象哈希与来源提交一致，没有合并来源分支其他文件。

## 12帧前门

按下文`prefix`命令从初态运行到frame12。运行结果：`ran-to-requested-end`，0严格交叉、0材料反向、无停止，最小非相邻边界gap为9.033812e-6m，最小材料Jacobian为0.707532。峰值抓力1.617031N，峰值跟随误差0.032341mm，峰值去刚体形变31.980300mm。最大单帧粒子位移8.760781mm发生在frame1顶点38。`prefix-results.json`、`prefix-run.log`保留逐帧及逐outer原始数据，结果内`sourceCommit`是接入后的真实提交。

## 384帧完整手势

按下文`full`命令从初态运行一次，未使用前门末态或旧版冻结状态。运行结果：`ran-to-requested-end`，0严格交叉、0主体严格交叉、0材料反向、无停止；最小gap5.600561e-6m、最小材料Jacobian0.376319，均发生在拉动末附近。峰值抓力18.943386N、峰值跟随误差0.378868mm，均在frame24。frame24目标移动200mm，抓点实际移动199.621155mm，去刚体形变59.405335mm。hold末frame264抓力7.288814N、跟随误差0.145776mm，去刚体形变62.428118mm。

release首帧frame265最大粒子位移106.629666mm，frame266升至全程峰值135.806890mm（顶点39），frame267仍为103.342648mm。相较拉动阶段每帧约8.33mm的目标移动，这三帧是明显突跳，不能因0交叉或最终恢复而称行为通过。去刚体形变从hold末62.428118mm降至release末frame384的0.360317mm，降幅99.422829%；松手早30帧与晚30帧边界残余速度均值分别为1.014291m/s和0.003814m/s。抓点末帧仍距初始位置13.712616mm。释放初期还出现形变回弹：frame266为16.349460mm，frame267回升到49.303741mm。最终形态恢复的证据成立，但释放过程不平顺，后置回归尚未运行。

原始结果为`full-results.json`和`full-run.log`，其中`sourceCommit`为`1399719696f949a02a326d1361e2dbb9892aa965`；没有数值停止，所以没有失败入口文件。`full-contours.svg`从真实positions绘出初态、frame24拉动末、frame264 hold末、frame265 release首帧和frame384 release末帧，五个面板使用相同世界尺度。它没有frame266轮廓，因为当前驱动未保存该帧positions；该帧最大位移由当帧入口与出口positions直接计算并保存在JSON中。SVG文件需要人工查看轮廓，XML可解析本身不是视觉验收。

## 固定协议

驱动复用`notes-contact-separated-solve/NotesContactSeparatedSolveMain.swift`的真实notes设置。初态normal、fill0.5，固定顶点84和83，抓顶点41，方向`[-0.9533999322530075,0.3017094118186584]`，以1m/s移动200mm共24帧，hold240帧，release120帧，总计384帧。0重力、无地面；`sharedCavity`、`areaWeightedBarrier`、`compressionResistant`；`dt=1/120s`、2substeps、每子步8outer。质量、柔度、能量、gradient、CCD和预算沿旧驱动。固定支撑可能阻碍200mm目标，因此跟随误差单独不能判失败，也不因误差削弱接触。

## 执行顺序

正式Kernel提交到达后，只按显式路径接入该提交的`data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift`及相应KernelTests，不带入来源分支的其他文件。记录接入后的真实`git rev-parse HEAD`。先运行`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-contact-geometric-curvature.sh prefix`，检查12帧前门，然后从初态运行同一命令的`full`模式一次。停止时保留首次失败入口、前一接受帧、失败返回帧和逐outer诊断，不补修或追加扫描。

完整384帧若有推进、松手后的形态恢复且无明显单帧突跳，才运行`round-radial`、`treble-radial`和`first3`后置回归。两条径向各165帧，充气首3帧覆盖round和treble。若行为判读不明确，先交主代理审阅，不自行扩实验。此目录仅为data原型，不进行产品回归、全量运行或出包。

## 数据与判读

`prefix-results.json`及`full-results.json`记录逐帧stop、严格交叉、材料反向、minGap、minJ、抓力、跟随误差、去刚体形变、释放速度、粒子相对帧入口的最大位移、部分关键帧positions和outer诊断。报告级字段给出最大单帧位移及对应帧、顶点。若有失败，`*-failure-replay.json`记录失败步入口的positions、previousPositions、velocities、inverse masses、抓取目标或release空目标，以及末次substep和outer。`*-run.log`保存控制台输出。初态、拉动末、hold末、release首帧、release末帧轮廓由`make-contours-svg.py`从实际positions绘制；提前失败则只绘制已产生的帧和首次停止帧，不补画未发生的阶段。SVG需要实际查看形状，XML有效性仅证明文件可解析。

判断时区分数学门和行为门。数学门查看cross/invert/stop/minGap/minJ；行为门结合抓力、跟随、去刚体形变、释放前后恢复和最大单帧位移。完整手势必须实际推进并恢复，0交叉本身不足以认定通过。

## 主代理审阅与当前裁决（2026-09-23）

主代理查看了真实关键帧轮廓：拉动和保持阶段连续折弯，release末态接近初态。该视觉观察支持形变与最终恢复存在，但不等于手感通过。完整384帧拓扑门与最终恢复均成立：0cross、0invert，minGap为5.600561e-6m，minJ为0.376319；frame24抓点实际移动199.621mm/目标200mm，峰值抓力18.943N；hold末形变62.428mm，release末0.360mm，减少99.423%。

release首3帧最大位移分别为106.630、135.807、103.343mm，出现明显突跳。当前尚未区分这是已储存弹性能导致的过猛回弹，还是数值注能或状态异常，不先将快速回弹定性为数值bug。后置round/treble径向及first3共4条回归仍暂停；另一Sol只进行一次短释放能量诊断，不实施修法。上述动态结果只支持拓扑与最终恢复成立，不称手感通过。数据原型不改变`Sources`、产品`Tests`或1.x发布状态。
