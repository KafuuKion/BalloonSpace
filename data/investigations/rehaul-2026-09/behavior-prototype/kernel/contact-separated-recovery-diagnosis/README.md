# notes接触分离求解释放停滞诊断

日期：2026-09-22

任务标识：`contact-separated-recovery-diagnosis-2026-09-22`

状态：唯一一次同协议插桩重放完成到frame384，没有提前失败。证据排除「达到局部平衡或小步阈值提前终止」。近零gap接触下CCD和line search共同把尺度压小；离线复算还发现Kernel的point-edge投影残差normal不再与edge正交，使接触gradient的`J·delta`与有向cross解析导数严重不一致。法向/梯度精度缺陷与省略距离几何曲率并存，本次没有把二者因果分离。这个目录只记录诊断，不修改正式`Kernel.swift`的能量、Hessian近似、终止条件、参数或预算。

## 本检查能检出什么

目标是区分三类原因：第一，若`stopReason=converged`且未缩步Newton最大位移不超过`1e-7m`，则支持现行小步条件停止；第二，若`materialScale<1`，则材料Jacobian可行性先限制方向；第三，若方向仍明显下降但CCD或line search把尺度压小并用满16个outer，则支持数值停滞。CCD阻塞对另存四端点、用于CCD的扫掠方向、四个point-edge当前距离、活动接触判定和`J·delta`，可检出CCD报告与实际几何接触不一致。

如果发现小步提前终止，下一步应审查终止判据；如果发现材料限制，下一步应查阻塞三角形；如果发现CCD或line search限制，下一步应检查接触距离几何和精确barrier曲率。本次实测属于第三类，因此没有改终止规则。

## 运行来源与范围

正式Kernel来源提交为`531d60de9e79738e82f60661dfbaece4a74c4dec`。notes协议、adapter与probe来源提交为`88e689eb4bb25f6341f634896f58e1d933fb3e6e`。`run.sh`在临时目录复制正式Kernel，再应用`instrumentation.patch`；正式文件本身不变。协议仍是normal/fill0.5，固定节点84和83，移动24帧、保持240帧、释放120帧，`dt=1/120s`、2个substep、每个substep8个outer，`sharedCavity`、`areaWeightedBarrier`、`compressionResistant`、零重力且无ground。程序墙钟13.698s，只在frame265与frame384保存完整入口状态及outer诊断，其余帧没有输出海量trace。

frame265入口和frame384入口均使用轨迹中的真实`positions`、`previousPositions`与`velocities`。frame265第1个substep首outer的最大入口速度为`4.592154e-10m/s`，惯性目标最大位移为`1.901460e-12m`；frame384对应值为`1.239027e-7m/s`和`5.130449e-10m`。没有把速度置零重建惯性目标。

这次独立运行不宣称与提交`88e689e`的历史384帧逐位相同。frame265去刚体形变为17.712785mm，历史值为17.710695mm；frame384为17.712203mm，历史值为17.709761mm。两次都完成384帧、0严格交叉、0材料反向，并呈现相同的极小接受尺度和持续形变结论。

## 终止与尺度链

frame265和frame384均返回`completed`，不是`converged`；每帧2个substep各用满8个outer。所有记录的`smallStepCandidate`和`smallStepTerminationTriggered`均为false。释放第1个substep和末帧第1个substep的范围如下：

|量|frame265 substep0|frame384 substep0|
|---|---:|---:|
|未缩步Newton最大位移|14.5435至14.5527mm|14.545474mm|
|`gradient·direction`|-0.0627376至-0.0627288J|-0.0627313J|
|`materialScale`|1|1|
|CCD fraction|1.94804e-4至6.89960e-4|2.06734e-4至2.06751e-4|
|CCD安全系数后的scale|1.75323e-4至6.20964e-4|1.86060e-4至1.86076e-4|
|line search折半次数|0至19|14至17|
|最终`acceptedScale`|3.34404e-10至6.20964e-4|1.41961e-9至1.13572e-8|
|实际Φ下降|1.53434e-11至5.03137e-2J|6.55068e-11至5.17967e-10J|

frame265首outer是唯一明显推进：CCD安全尺度`6.209637e-4`直接被接受，Φ下降`0.0503137J`。从下一个outer起，line search继续将已经受CCD限制的尺度折半16至20次。frame384全部outer均需再折半。未缩步方向有限，材料可行性不限制它。表中的负`gradient·direction`只说明Kernel组装出的gradient把它判作下降方向；后述接触gradient一致性失败后，不能把该值称为真实几何能量的精确方向导数。

## Φ分量与组装gradient

下表取两个目标帧的substep0、outer0。能量是同一`makeGlobalEnergySystem`组装时逐项记录的分量。`gradient L2`包含所有自由DOF。`自由DOF合力`定义为各自由DOF的`-gradient`按x和y求和；固定节点反力不在这个和中，因此它用于核对分项相消，不单独代表整体平衡。表中contact gradient忠实记录现行Kernel组装结果，但后续几何复算证明其point-edge法向在近零gap下不准确，不能称为精确gradient。

|frame|分量|Φ(J)|gradient L2(N)|自由DOF合力(N)|
|---:|---|---:|---:|---:|
|265|inertia|2.76426e-23|7.84550e-12|[-3.69961e-11,4.35055e-12]|
|265|edge|1.861974e-3|5.755814e-1|[-2.34188e-17,3.16045e-17]|
|265|material|6.337856e-3|7.424137e-1|[5.217624e-1,-1.543999e-1]|
|265|sharedArea|1.450690e-4|4.068913e-1|[7.590357e-2,-1.342971e-2]|
|265|contact|3.684639e-1|2.638999e10|[3.71583e-6,5.15517e-7]|
|265|total|3.768088e-1|2.638999e10|[5.976771e-1,-1.678296e-1]|
|384|inertia|1.90906e-18|2.06109e-9|[1.06828e-8,-4.52701e-9]|
|384|edge|1.860492e-3|5.752925e-1|[1.56125e-17,1.57751e-17]|
|384|material|6.333068e-3|7.421132e-1|[5.215628e-1,-1.543745e-1]|
|384|sharedArea|1.449615e-4|4.067405e-1|[7.587531e-2,-1.342490e-2]|
|384|contact|3.177453e-1|1.358936e9|[-1.99782e-8,3.74607e-8]|
|384|total|3.260838e-1|1.358936e9|[5.974381e-1,-1.677994e-1]|

`localArea`和`grab`在这两个释放状态均为0。各分量能量和与total的误差分别为`-5.551115e-17J`和`5.551115e-17J`。接触gradient的自由DOF合力接近0，但其L2达到`2.64e10N`和`1.36e9N`，说明这是很大的局部相消量，不是局部平衡。

## CCD阻塞几何

全部目标outer报告同一边对`[11,12]×[33,34]`。两帧首outer中，真正到达CCD接触的是vertex34对edge11-12。它在当前edge内部投影，frame265的`edgeParameter=0.2967968445`，frame384为`0.2964936856`。当前距离分别为`8.147641e-13m`和`1.582457e-11m`，均小于barrier活动距离`1e-5m`。按CCD报告的fraction推进四端点后，这个point-edge距离分别为0和`2.775558e-17m`，因此CCD报告的是实际几何接触，不是求交假阳性。

四个point-edge查询、四端点坐标、未缩步方向和接触fraction均在`analysis.json`。对vertex34×edge11-12，现行Kernel先算`closest=a+t*(b-a)`，再用`v-closest`归一化得到normal。在gap约`1e-12m`至`1e-11m`而世界坐标约`0.3m`时，这个相减结果包含切向舍入分量。frame265 outer0、frame265 outer1和frame384 outer0的`normal·unitEdge`分别为`3.079503e-5`、`-1.193038e-6`和`-3.065117e-7`，而有向垂直单位法向的对应值为0。

现行normal算得的`J·delta`分别为`+8.147669e-13m`、`+1.545510e-11m`和`+1.582514e-11m`。同一组原Double输入用有向cross解析式`sign(c0)*(c1/L-c0*E/L³)`计算，结果为`+2.463893e-7m`、`-9.524259e-9m`和`-2.435483e-9m`；直接用有向垂直单位法向点乘得到相同结果。把原Double精确转成50位Decimal后，解析结果分别为`+2.4638925625402325e-7m`、`-9.524258749923041e-9m`和`-2.435482718508909e-9m`，与双精度cross解析值一致。后两处现行gradient连开合符号都反了。

用同一`c0+c1*tau+c2*tau²=0`求最早正根，三个结果分别为`0.000689959720091706`、`0.000194807116281871`和`0.000206751358697351`，与CCD报告的`0.000689959720092051`、`0.000194807116281925`和`0.000206751358697465`一致。50位Decimal根也在记录的Double输入精度范围内一致。因此CCD确有接触，错误在point-edge距离normal/gradient的数值表示，不在CCD求根。

按`e=b-a`、`r=v-a`、`ed=delta_b-delta_a`、`rd=delta_v-delta_a`以及本任务给定公式计算，frame265 outer0、frame265 outer1和frame384 outer0的`d''(0)`分别为`-7.176442e-4m`、`-7.166939e-4m`和`-7.168410e-4m`。vertex34的normal材料面积份额为`2.311313909900206e-4m²`，剪切模量为`73.94816028131501N/m`，所以面积加权`kappa=1.709174114697333e8`。结果如下：

|frame|现行normal的`w*(J·delta)²`(J)|cross解析`d'`的`w*(d')²`(J)|省略项`f*d''`(J)|省略项/cross近似|实测`acceptedScale`|
|---:|---:|---:|---:|---:|---:|
|265 substep0 outer0|1.709186e-2|1.563026e9|1.505444e7|9.631602e-3|6.209637e-4|
|265 substep0 outer1|1.709299e-2|6.491378e3|7.926474e5|1.221077e2|2.675269e-9|
|384 substep0 outer0|1.709303e-2|4.048499e2|7.742733e5|1.912495e3|1.135719e-8|

若沿用现行错误normal，省略项相对`w*(J·delta)²`显得大`4.53e7`至`8.81e8`倍，并会给出`1e-9`至`1e-7`量级的全方向二次α极小值；这个口径不能继续用于单因果归因，因为同一行的`J·delta`已经不可信。改用cross解析`d'`后，frame265 outer0的省略项只占现有Gauss-Newton曲率约0.96%，而frame265 outer1和frame384 outer0仍分别大122倍和1912倍。结论是两项真实问题并存：近零gap下point-edge normal/gradient丢失精度；Gauss-Newton形式还省略了距离几何曲率。现有数据不能把line search缩步分别归因给哪一项，也不能证明只补曲率就足够。

## 结论与接续点

真实释放没有按局部平衡停止，也没有触发`maxDelta<=1e-7m`终止。`materialScale=1`。近零gap的vertex34×edge11-12使CCD先压步，且该阻塞具有真实接触；随后现行Φ的line search通常再压14至20次。这是固定预算下的数值停滞，不是已经证实的实际局部平衡。

下一步应先恢复同一point-edge距离、gradient与CCD几何的一致性，再单独判断距离几何曲率对Hessian近似的影响。本次按约束停在诊断，不实现新距离公式或Hessian、不改line search、不加帽、不调参数、不增加迭代预算。

## 文件

- `results.json`：唯一一次384帧运行的frame265与frame384完整入口状态、两帧全部outer、精确分项能量与gradient、尺度链和阻塞边几何。
- `analysis.json`：从已保存端点与方向离线计算的四个point-edge距离、活动判定、`J·delta`、CCD时刻距离和vertex34×edge11-12曲率项。
- `ContactSeparatedRecoveryDiagnosticMain.swift`：只在两个目标帧启用详细记录的driver。
- `instrumentation.patch`：应用于临时Kernel副本的插桩，不修改正式Kernel。
- `analyze.py`：只读`results.json`生成`analysis.json`。
- `run.sh`、`run.log`、`environment.txt`：可复现命令、原始控制台输出与构建环境。
