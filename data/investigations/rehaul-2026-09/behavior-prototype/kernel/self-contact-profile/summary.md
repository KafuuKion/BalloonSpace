# 同步自接触前三帧单次性能归因

日期：2026-09-21

标识：`self-contact-profile-13a9f49`

算法源码：`13a9f4967327dbb721238a37a86a98b1e5be3682`

资产适配输入来源：`/private/tmp/balloon-v2-startup`的`b42b76618849aa83af8aad2e8a7c426a5ce6f378`工作树。只读复用该工作树的AssetAdapter、Metrics、ProbeOutput、ProbeMain、局部面积适配与共同参考几何适配；未写入该工作树。

范围：固定共同X、`.sharedCavity`、`.barrier`，round与treble各从deflated运行fill首3帧，每帧`dt=1/120s`、2个substep、每substep最多8个outer。只运行这一组，不扫描场景或参数。

实际一行运行命令：`/private/tmp/balloon-v2-self-contact-profile/profile-first3 --assets ~/Documents/Dev/BalloonSpace/Resources/meshes --output /private/tmp/balloon-v2-self-contact-profile/results.json --commit 13a9f4967327dbb721238a37a86a98b1e5be3682`

计时定义：process CPU由`clock()`得到。接触枚举分为outer装配中的`contactAssembly`与trial精确能量中的`contactTrial`；`trialEnergyInclusive`包含其中的`contactTrial`，所以二者不能再次相加。可相加分项为`contactAssembly + pattern/symbolic + numeric/factor/solve + CCD + trialEnergyInclusive + other`。wall记录当时端到端时间，但运行时有并行agent负载，不是安静机器benchmark。

## 分帧结果

|形状|帧|process CPU(ms)|wall(ms)|接触总枚举(ms)|pattern+symbolic(ms)|数值装配+factor/solve(ms)|CCD(ms)|trial精确能量含接触(ms)|其余独占(ms)|outer求解次数|
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|round|1|38.274|33.823|0.516|25.027|7.833|0.585|1.642|2.925|12|
|round|2|25.984|22.498|0.359|16.741|5.362|0.425|1.192|2.089|11|
|round|3|24.319|21.020|0.326|15.629|5.185|0.384|1.067|1.888|11|
|treble|1|26.857|24.078|0.643|17.523|5.025|0.785|1.249|1.952|10|
|treble|2|33.996|30.241|0.840|22.000|6.462|0.986|1.657|2.477|13|
|treble|3|25.806|22.967|0.642|16.504|5.033|0.780|1.242|1.937|10|

6帧合计process CPU为175.236ms。`pattern+symbolic`为113.424ms，占64.73%，是最大真因；该项同时包含CSC结构构造、排序和Accelerate符号分解，未进一步冒称其中某一子项单独占比。数值装配、数值分解与solve合计34.900ms，占19.92%。trial精确能量含接触为8.049ms，占4.59%；CCD为3.945ms，占2.25%；接触枚举总计3.326ms，占1.90%，其中trial内1.676ms已经包含在trial分项。其余独占13.268ms，占7.57%。

唯一建议优化点：在同一次`stepGlobalMaterialExperiment`内按当前激活接触row的DOF签名复用动态CSC结构和符号分解；激活签名变化时才重建。不要预建所有vertex-edge组合的稠密超集，也不改接触能量、CCD、材料、目标或停止判据。本次只定位，没有实施优化，也没有测量激活签名重复率，因此实际收益仍须一次定向红绿和同输入复测确认。

## 几何与充盈状态

6帧全部`converged`、`failure=nil`、0个真实边界交叉、0个反向材料三角。round净面积相对初始依次增长0.0004692123、0.0009391910、0.0014333632m²；treble依次增长0.0004535587、0.0009216009、0.0014154857m²。结果只证明这6个起步帧继续充盈且拓扑有效，不代表后续场景、颈部压力验收或产品帧成本通过。

## 文件

- `results.json`：完整原始位置、诊断与计时字段。
- `run.log`：本次程序标准输出。
- `timing.patch`：相对正式13a9f49 Kernel和probe的SelfContactFirst3Main的临时计时改动。正式`Kernel.swift`没有加入公开计时开关或监控字段。
