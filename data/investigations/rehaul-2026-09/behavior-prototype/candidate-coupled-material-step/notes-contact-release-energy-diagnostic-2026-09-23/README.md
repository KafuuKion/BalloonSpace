# notes释放能量诊断

日期：2026-09-23。任务标识：`notes-contact-release-energy-diagnostic-2026-09-23`。状态：一次从初态到frame284的有界重放完成，未修改正式Kernel或模型参数，后置回归继续暂停。

正式曲率Kernel来源提交为`847fcfe0c1f447c04a7efb842f3bd828a00181ae`，当前独立probe分支的384帧结果提交为`4f6eaf5f09d5642af50e698b46a81332943502e0`。原始384帧结果仍在相邻的`notes-contact-geometric-curvature/`，本目录不覆盖它。诊断从初态重放到frame284，不从384帧结果恢复速度或状态；固定输入为normal/fill0.5、固定84和83、抓41、24帧移动200mm、hold240、release120，0重力无地面、`sharedCavity`、`areaWeightedBarrier`、`compressionResistant`、`dt=1/120s`、2substeps和每子步8outer，质量、柔度及阻尼参数均不改。

一行命令：`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-release-energy-diagnostic-2026-09-23.sh`。

`make-instrumented-kernel.py`从正式`Kernel.swift`生成临时副本，仅在每次调用和substep边界插入读取日志，不更改能量、gradient、接触、CCD或求解流程。正式Kernel文件与API不改。`substeps-f263-284.jsonl`将记录frame263至284每个substep的入口和出口positions、velocities、质量加权动能、边拉伸势能、材料势能、共享面积势能、接触势能、grab势能、真实totalMechanicalEnergy、分项与Kernel精确总势能求值残差，以及出口速度由位置差回算的误差。release没有grab势能；固定点速度为零，不做功。`replay-through-f284.json`保存既有驱动逐帧结果，`replay-run.log`保存运行摘要。能量单位为J，几何单位为m，速度单位为m/s。

本次目的仅是区分释放前储能导致的强回弹与释放过程中数值注能或状态不连续。当前adapter质量只有总`latexMassKg=0.0028`，Kernel仅有统一`dampingRate=1.5/s`；1.x产品模型另计气体质量和环境附加质量，并有隐式气动阻力。这是代码范围差异，不预先证明本次回弹的唯一原因，也不把本data原型视为真实空气中的产品手感。诊断后不在本任务调阻尼、加速度帽或改模型。

## 实测结果

重放至frame284返回`ran-to-requested-end`，没有数值停止。`substeps-f263-284.jsonl`保存22帧、44个substep的88个边界状态，每条有178组positions和velocities及能量分项。`analyze-energy.py`处理该原始日志、`replay-through-f284.json`和原384帧结果，输出`energy-summary.json`，逐substep列出入口、出口及真实机械总能量变化。分项求和与Kernel原有精确势能求值的最大差为3.89e-16J。substep出口速度与位置差回算的最大误差为0m/s，固定点最大位移0m；相邻substep及跨frame边界的positions、velocities均完全连续。

hold末frame264的质量加权动能约2.91e-16J，总机械能0.412550936J。其中材料势能0.308518717J、边势能0.093955341J、共享面积势能0.009545176J、接触势能4.34e-7J、grab势能0.000531268J。释放前已有大量材料和边弹性能。frame265开始移除grab时，positions和velocities没有跳变，能量仅因grab势能撤去而从0.412550936J降至0.412019667J。

frame265第1个substep后动能0.037733249J、总机械能0.255755475J；第2个substep后动能0.083408270J、总机械能0.260607532J。整帧相对release入口净降0.151412136J，说明这次巨大位移主要伴随既有弹性能向动能的转换。必须同时保留局部异常：第2个substep总机械能回升0.004852057J，占hold末总能量约1.18%；frame265到284其余substep均未出现超过1e-9J的增加。这个局部回升不能写成机械能全程单调，也不支持把整段回弹全部归因为数值注能。现有证据不能彻底排除局部离散注能，但没有状态不连续或速度回算失配的证据。

释放段40个substep中，最大单步机械能增量就是frame265第2个substep的0.004852057J。把release入口算在内，最高机械总能量仍是入口的0.412019667J，即入口的100%；所有substep出口最高为0.260607532J，即入口的63.2512%，没有超出入口能量。这个结果与边界状态连续一起支持储能释放为主，并满足继续既定后置回归的诊断条件，但不把局部回升抹掉。

与原384帧运行相比，重放frame264的最大粒子位置差0.000130mm、最大速度差1.18e-6m/s；frame265分别为0.008299mm和0.001986m/s。两次运行在早期有小差异，hold末及release首帧高度接近，所以本次能量读数可用于解释同一阶段，但不宣称逐位复现。`release-contours-f264-270.svg`由本次substep1出口positions绘制七帧同尺度轮廓，可直接查看释放首几帧的连续回弹和振荡。XML可解析不等于完成视觉验收。

这组数据优先支持「释放前储存的弹性能驱动强回弹」，同时如实记录f265第2个substep的小幅能量增加。它不证明产品真实空气中的回弹速度合适，也没有为材料耗散或数值模型选择提供单独充分依据。未添加位移帽、速度帽、阻尼倍率实验或修法。
