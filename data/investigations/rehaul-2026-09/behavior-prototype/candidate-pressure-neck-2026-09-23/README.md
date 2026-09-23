# 固定normal参考的压力颈部因果原型

日期：2026-09-23。独立worktree`/private/tmp/balloon-v2-pressure-neck-2026-09-23`从main提交`1c616ab30dbdbaedc420af5e95cd3a044f791c99`建立；Kernel blob`866e7e159b627e2d26e878d3fb2f35b0e10cd9bd`对应e47f4354baefc6ebaefa3d531100c38eedb473b3。此任务只在data中对round/treble做固定normal材料参考的局部软区对照，不改Kernel、产品源码、资产或既有三态动态结论。

材料域由`build-domain.py`从原资产`keyframes.standard`、外环、nozzle轴和材料拓扑生成，同一算法找两侧连通弧在同一轴距处的横向宽度首次达到真实root点距2倍的肩截面。round肩距38.422479mm，root宽11.530938mm，肩宽23.061875mm；treble肩距14.885211mm，root宽7.994015mm，肩宽15.988031mm。`domain-round.json`和`domain-treble.json`保留root/肩及25%/50%/75%材料截点的边索引和插值权重、左右弧、多边形、逐材料点与逐三角q及受影响索引。`domains.png`是已实际查看的静态域图。肩部宽度翻倍仅为本次作者默认候选，不是资产真实颈边界识别；treble域尤其短，仅3个顶点q>0、3个三角和3条membrane边被软化。

基线和候选均由`makeLocalInflationReference()`建立，`inflationReferenceGeometry=nil`，所有三角Dm和参考面积固定为normal；`.sharedCavity`的目标面积仍由现有FillCurve随fill改变。候选只将域内非knot/lip三角μ改为原μ×(1-0.7q)，原membrane边EA改为20×(1-0.7平均端点q)，已有neckEA6、knotEA100及含knot/lip三角保持原样；质量、参考边长、几何拓扑和其余动力学参数不变。

Swift静态门`round-static.json`和`treble-static.json`检查了参考冻结、全部Dm/面积不变、全部边索引/原长不变、末端三角与neck/knot边参数不变、软化集合与连通域导出索引一致且非空。round软化11个三角和10条membrane边，treble为3个三角和3条边。重要耦合：Kernel的边界积分接触使用第0三角μ作全局接触尺度；本次round第0三角[0,1,2]因含knot/lip受保护，q0，baseline/candidate μ均73.7529714805；treble第0三角[3,4,91]在肩域外，q0，两者μ均73.9404900175。因此本轮接触尺度未意外改变；未来非均匀材料仍须显式考虑这一既有假设，不在本轮改Kernel。

运行命令为`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-pressure-neck-2026-09-23/run-pressure-neck.sh <static|prefix|full> <round|treble> <baseline|candidate（动态模式）>`。先四条prefix各到f12，无stop/cross/invert后才各从初态运行一条f0至f240全程；遇首失败保存入口并停止该条。不调整任何材料倍率或动力学参数。

12帧前门：四条从normal态各自独立运行到f12（fill0.6），均无失败停止、严格交叉或材料反向。round baseline/candidate在f12的压力16.102779/16.025564N/m，root宽12.225409/12.571769mm，肩宽29.102561/29.354504mm；treble为压力13.419073/13.400667N/m、root宽8.819419/9.135990mm、肩宽18.405934/18.737787mm。逐帧证据见各`*-prefix-*.json`及同名日志、time文件。此阶段仅说明早期响应存在，不能用f12替代max保持态或返回态判读。

结论：f120是fill1保持60帧后的读数，未保存速度，不能称为平衡态。固定normal参考下，候选使两形状颈部截面变宽，但treble的root到肩材料截点折线长从f0的14.895mm缩至f120的14.026mm；它只比同帧baseline的13.697mm长0.329mm，不能把这一对照差额说成相对normal已伸长。因此「仅按本次局部软区设置，即让round与treble在正压下的可见上颈都同时伸长、变宽」未成立。本次不扫参数，也不将固定body材料参考造成的主体偏差称为既有三态产品退化。

全程协议：f0为normal且fill0.5，f1至f60线性到fill1，f61至f120保持fill1，f121至f180线性回fill0.5，f181至f240保持fill0.5。每帧dt=1/120秒、2个substep；0重力、无固定点、grab或地面，使用`.sharedCavity`、`.compressionResistant`、`.boundaryIntegratedBarrier`，其余预算和参数沿用原型默认值。四条full均从初态独立运行至f240，无失败停止、严格交叉或材料反向；各自完整逐帧JSON、日志和wall time见`{round,treble}-full-{baseline,candidate}.{json,log,time}`。四条机器wall time分别为14.88、14.12、14.26、14.50秒，包含该命令中的`swiftc -O`编译，不能当成App运行成本。

以下root到肩长沿normal上固定的root、25%、50%、75%、肩材料截点中点逐段累加；宽度也是同一组预定材料截点，运行中没有重新找轮廓截面。数值单位为mm，f120是max保持段末，f240是返回normal保持段末。

|形状与版本|f0 root到肩长|f120 root到肩长|f120 root宽|f120肩宽|f120压力N/m|f120目标/实际面积m²|f240 root到肩长|
|---|---:|---:|---:|---:|---:|---:|---:|
|round baseline|38.428|36.136|14.994|52.058|57.981|0.129514/0.126615|38.428|
|round candidate|38.428|38.564|17.800|54.540|57.592|0.129514/0.126635|38.428|
|treble baseline|14.895|13.697|12.366|28.795|49.294|0.126338/0.123873|14.895|
|treble candidate|14.895|14.026|13.950|30.454|49.204|0.126338/0.123877|14.895|

f120候选的中间截面q25/q50/q75宽度：round为24.540/32.544/41.392mm，treble为17.996/22.145/26.294mm，均宽于各自f0。f240四条的实际面积、固定截面与初态在数值精度内一致；去刚体形变RMS为round baseline/candidate约2.54e-13/3.36e-12mm，treble约9.63e-9/7.26e-8mm。全程最小材料J依次为round baseline/candidate 0.999516/0.999516、treble 0.942098/0.890941；最小非局部边界gap依次为2.594540/2.594539mm和1.083870/1.083871mm。

旧root到lip读数仅覆盖末端局部，不等于本次root到肩材料域长度。`analyze-keyframes.py`从已保存的f0/f120/f240位置离线计算固定截点中点欧氏距离，结果在`keyframe-analysis.json`：round候选root到knot、knot到lip、root到lip从f0的3.550/0.987/4.245mm变为f120的5.015/0.908/5.722mm；treble候选从5.203/2.748/7.207mm变为f120的6.202/2.858/8.507mm。这些短段不能替代root到肩折线长；长度定义分别报告。f240短段亦返回f0数值精度内。

`normal-max-return-contours.png`对比f0、f120、f240完整实际轮廓，`normal-max-return-neck-detail.png`在同一mm比例下放大上颈；蓝色虚线为baseline，橙色实线为candidate，品红圆点为root pair，绿色方点为肩pair。修正后的脚本逐条闭合资产的`mesh.loops`，treble外环与孔分开绘制；旧版误把所有边界顶点接成一个环，产生外环到孔的虚假斜线，旧脚本和两张旧图保留于`historical-plot-error/`。两张修正图已人工查看，无该虚假连线。图采用世界坐标，同一形状各帧和两个版本不单独缩放或刚体对齐，因此f240蓝橙轮廓及与f0在世界坐标下不一定重合；去刚体形变数值说明各自形状接近初态，不说明姿态重合。图只展示保存的关键帧，不能证明f120已静止。逐帧JSON没有保存速度或每帧位置，故不能离线报告hold末速度或最大单帧位移，也没有为补它们重跑物理。
