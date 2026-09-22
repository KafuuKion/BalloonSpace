# 七形状normal静置烟雾

日期：2026-09-22

任务标识：`seven-shape-normal-smoke-2026-09-22`

状态：七个真实`.balloonmesh`资产均完成12帧normal静置烟雾，初始化和短跑均为0严格交叉、0材料反向，未见明显静态形态漂移。本结果只覆盖基础初始化与短静置，不代表完整观感、自定义导入泛化、强外力、充放气、释放恢复或产品验收。

## 固定协议

Kernel固定在接触距离精度动态证据提交`a2e96d884c670481c855878f2b4d901724461b80`，其中接触距离精度Kernel来自`3ba1986ef423fdbcf88bbf08871168a003e6c067`。每个形状从normal/fill0.5开始，零重力、无抓取、无固定点、无ground，使用`sharedCavity`、`areaWeightedBarrier`、`compressionResistant`、`dt=1/120s`、2substeps和每子步8outer，共运行12帧。形状彼此独立；若单个形状失败，驱动只停止该形状并继续其余资产，不修资产、不改参数。

一行命令：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-seven-shape-normal-smoke.sh
```

运行时间：2026-09-22T17:49:25+0800。输出目录：`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/seven-shape-normal-smoke/`。

## 结果

|形状|边界节点|材料节点|三角形|环/孔环|执行|初始化/峰值严格交叉|初始化/峰值反向|面积变化m²|末帧边界最大位移m|末帧去刚体形变m|Kernel墙钟s|
|---|---:|---:|---:|---:|---|---:|---:|---:|---:|---:|---:|
|round|96|324|550|1/0|12帧converged|0/0|0/0|-8.326673e-17|6.938894e-17|4.965622e-17|0.058388|
|heart|96|300|502|1/0|12帧converged|0/0|0/0|5.551115e-17|4.910463e-16|7.293250e-17|0.047088|
|bunny|96|204|310|1/0|12帧converged|0/0|0/0|4.163336e-17|1.163171e-16|3.790510e-17|0.030697|
|rabbit-cookie|96|237|376|1/0|12帧converged|0/0|0/0|1.387779e-17|5.034884e-16|1.266921e-16|0.037635|
|donut|144|485|826|2/1|12帧converged|0/0|0/0|8.326673e-17|1.144392e-16|1.050968e-16|0.075457|
|treble|144|382|620|2/1|12帧converged|0/0|0/0|1.526557e-16|3.167664e-16|1.467963e-16|0.062012|
|notes|96|178|258|1/0|12帧converged|0/0|0/0|-1.387779e-16|1.366804e-16|9.372695e-17|0.026431|

面积变化在约1e-16m²，末帧最大边界位移在约1e-16m，属于本次Double计算的舍入量级。该结果说明这七份已随项目提供的资产可由同一adapter和同一Kernel路径加载，并保持normal静置；它不证明其他自定义资产能够通过adapter约束，也不验证超过12帧后的行为。

`AssetAdapter`、共享参考adapter和Kernel中未发现按七个形状名称分支。旧场景driver常把形状列表写死为round/treble；本驱动只把本次七个已知文件名列为固定输入，没有引入通用导入框架。现有`ProbeOutput.writeSVG`按资产loops和nozzle映射输出轮廓，不含形状名称分支；本次生成14张初末SVG并全部通过XML解析。donut和treble的真实孔环均按evenodd轮廓输出。

原始逐帧与汇总数据在`results.json`，控制台输出在`run.log`。每个`<shape>-f0.svg`和`<shape>-f12.svg`分别是统一使用项目SVG输出器生成的初态和末态轮廓。
