# 接触几何正曲率冻结候选

日期：2026-09-22

任务标识：`contact-geometric-curvature-freeze-2026-09-22`

状态：内投影接触的2x2正曲率行通过离线公式红绿，并在同一notes frame42真实冻结入口上完成唯一一次base/candidate A/B。base重放仍为`stalled`，candidate为`completed`且16个outer全部接受；candidate单帧最大位移达到84.2996mm，因此本结果只证明固定输入的求解推进显著改变，不代表完整动态行为通过。正式`Kernel.swift`未修改。

## 候选定义

对活动内投影接触，保留原`f*J`与`w*J*Jᵀ`。在移除固定粒子的自由DOF后构造：

```text
A=T·(delta_v-(1-s)*delta_a-s*delta_b)
B=N·(delta_b-delta_a)
d''=-2*A*B/L-d*B²/L²
u=(-f/L)*|aRow|*|bRow|
v=(-f*d/L²)*|bRow|²
lambdaPlus=(v+hypot(v,2*u))/2
```

用`(u,lambdaPlus)/hypot(u,lambdaPlus)`组合单位`aRow`与`bRow`得到`qRow`，新增`lambdaPlus*qRow*qRowᵀ`。新增行的一阶系数为0，不增加能量或力。若移除固定DOF后`bRow`为零则不加行。端点接触不加几何行。

`candidate.patch`只作用于临时Kernel副本。它不改变接触能量、gradient、CCD、材料、共享面积、抓取、参数、终止规则或2×8outer预算。

## 公式红绿

`verify.py`读取上一阶段保存的3个真实edge11-12/vertex34方向。A/B形式与`c0,c1,c2`解析式的`d''`绝对差均小于`3e-19m`：

|样本|A/B `d''`(m)|cross解析`d''`(m)|`lambdaPlus`(N/m)|候选实际方向PSD增量(J)|
|---|---:|---:|---:|---:|
|frame265 outer0|-7.176441505436738e-4|-7.176441505436739e-4|1.829291197141359e12|4.490700142721345e7|
|frame265 outer1|-7.166938710354513e-4|-7.166938710354515e-4|9.644891985264421e10|2.364568878790152e6|
|frame384 outer0|-7.168409965029385e-4|-7.168409965029384e-4|9.419495732093167e10|2.309939719653678e6|

三个2x2矩阵均为`lambdaPlus>0`且`lambdaMinus<0`。候选保留的方向增量均为正。整条边固定的DOF删除控制得到`aRowNorm=1`、`bRowNorm=0`、`geometryRowAdded=false`。

故意漏掉几何行的`omitted`模式为0/3通过，失败项均为「PSD增量必须为正」；candidate模式为3/3通过。固定边退化控制在两种模式都通过，避免把红误归因给固定DOF处理。原始输出为`omitted-results.json`、`formula-candidate-results.json`及对应run log。

复现命令：

```bash
python3 data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-geometric-curvature-freeze/verify.py --mode omitted --output /tmp/omitted.json
python3 data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-geometric-curvature-freeze/verify.py --mode candidate --output /tmp/candidate.json
```

第1条预期退出1，第2条预期退出0。

## frame42同输入A/B

输入`f42-input.json`原样复制自probe提交`a2e96d884c670481c855878f2b4d901724461b80`的`notes-contact-distance-precision/full-failure-replay.json`。它包含frame42入口的178组positions、previousPositions、velocities、inverse masses、grab目标和柔度。正式Kernel来源为`3ba1986ef423fdbcf88bbf08871168a003e6c067`。两个进程分别从这份输入直接构造状态，只各运行一次原固定预算frame。

|量|base|candidate|
|---|---:|---:|
|stopReason|stalled|completed|
|outer数|4|16|
|接受outer数|3|16|
|未缩步Newton最大位移范围|145.015385至145.015417mm|78.747953至144.996902mm|
|`gradient·direction`范围|-1052.367567至-1052.367098J|-1052.232362至-310.507309J|
|materialScale|全为1|全为1|
|CCD fraction范围|0至1.312728e-6|3.200874e-4至2.547957e-1|
|line search折半次数|0至4|全为0|
|acceptedScale范围|0至7.384093e-8|2.880787e-4至2.293162e-1|
|Φ总下降|6.053293e-5J|434.356404J|
|输出最大位移|3.206838e-8m|8.429958e-2m|
|末态最小gap|5.160430e-14m|2.247269e-6m|
|严格交叉/材料反向|0/0|0/0|

base的第4个outer重现`ccdFraction=0`、`acceptedScale=0`与`stalled`。它与原probe在停止类型、substep0 outer3和首outer接受尺度上相同；后续outer数值不声明逐位重现。

candidate每个outer增加3至8条正曲率行，沿各自实际Newton方向的PSD增量为`7.590003e-7J`至`1.311367e-3J`。所有16个outer的CCD安全尺度均由精确能量直接接受，没有line search再折半。末态保持0严格交叉、0材料反向，但单帧84.2996mm位移很大，必须由后续真实动态协议判断其行为含义，不能只用`completed`和Φ下降判定通过。

单位注：表中`lambdaPlus`是Hessian行系数，单位应为N/m；与`(q·delta)^2`相乘后才得到能量J。原数值不变。

## 结论与接续

候选在唯一f42冻结输入上避免了旧近似的零CCD尺度与stall，并显著增加可接受推进；数学上新增量严格PSD，A/B二阶公式与独立cross公式一致，整条固定边正确退化。该结果足以进入公式决策，不足以证明正式接入或notes行为通过。

本提交停止在scratch证据。未改正式Kernel，未跑完整轨迹，未加参数、正则、阈值、距离帽、模式旗子或额外预算。

## 文件

- `f42-input.json`：真实frame42冻结入口。
- `base-results.json`、`candidate-results.json`：同输入单帧逐outer原始结果。
- `comparison.json`、`compare.py`：A/B汇总及只读生成脚本。
- `verify.py`、`omitted-results.json`、`formula-candidate-results.json`：公式红绿与固定边控制。
- `instrumentation.patch`、`candidate.patch`：临时Kernel插桩与候选实现。
- `F42ReplayMain.swift`、`run.sh`：直接冻结状态重放driver与唯一A/B命令。
- `environment.txt`、各`*-run.log`：环境与控制台输出。
