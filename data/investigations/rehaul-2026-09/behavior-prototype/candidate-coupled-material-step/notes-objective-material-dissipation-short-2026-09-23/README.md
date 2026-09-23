# 冻结应变率材料耗散40子步候选

固定来源重放：`run-short.sh`从已归档数学提交`56a5d4c37f6f77fa58ae9efdde4a81e452d9bcc2`提取Kernel.swift到临时目录再编译，不会使用当前工作树中更新后的Kernel。其余探针适配器与mesh资源在该来源与归档时main版本一致。

2026-09-23。唯一新变量是统一`materialRelaxationTime=0.04s`。正式Kernel.swift来自数学通过并经root审查的`56a5d4c37f6f77fa58ae9efdde4a81e452d9bcc2`，仅显式导入该文件；质量、空气阻力、`dampingRate=0`、uniform-face三角/保留knot边、sharedCavity、boundaryIntegratedBarrier、compressionResistant、固定83/84、fill0.5、零重力/无地面、1/240秒子步及8outer均沿用270完整D轨。起点是该轨真实f264结果状态，位置、前一位置和速度从`input/f264-full-d.json`恢复，f264边界速度RMS为0.079204m/s；这不是从旧2.8g轨状态替换质量。旧`tau=0`对照直接提取270完整D轨f265..284逐帧观测为`input/no-tau-f265-f284.json`，不重跑。

Kernel在每子步起点冻结F0，用相同当前参考Dm计算候选F，增量耗散势为`mu*tau*A*||sym(F0ᵀ(F-F0))||²/(2h)`。本driver以同一物理定义从子步前后位置独立计算黏性离散功`-mu*tau*A*||sym(F0ᵀ(F-F0))||²/h`，势仅用于核对，绝不加入机械能。空气阻力离散功也单列。每三角、每子步保存`F_new*inverse(F_old)`的2D极分解转角，评估有限旋转近似，不加转角帽。每子步还保存动能、边/三角/共享面积/接触势、最大位移/速度、速度由位移回算误差、拓扑及首失败入口。f264/265/266/267/284保留轮廓位置；相对normal的去刚体形变与边界速度逐帧记录。若出现第一个stop、cross或invert，该轨立即停止。

输入来源：`prepare-input.py`仅从已归档的`../notes-release-full-d-2026-09-23/full-results.json`抽取f264完整状态及f265..284旧轨观测。`input/notes-normal-asset-values.json`同270质量审计数据。运行一行命令：在本worktree根执行`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-objective-material-dissipation-short-2026-09-23/run-short.sh`。这是data短段因果实验，不代表从初态完整手势，也不等于产品手感验收；40子步结果已交root判读；后续仅获准同一候选从normal初态做一次完整手势。

实测唯一40子步已完成，0 stop/cross/invert，f264初始位置与速度跳量均0，子步速度回算误差0。机械能从0.234563降至0.014291J；40子步黏性离散功总和-0.170224J，全部单步均负，空气阻力功总和-0.007101J。机械能分项原样保存在`tau-004-substeps.json`，黏性势的40步和为0.085112J，绝未计入机械能。每三角每步共10320个相对极分解转角，绝对中位数1.054°、p95为3.653°、最大7.584°。这说明有限转动近似确实参与，但单凭转角不能定量分离其虚假耗散份额。

相同f264入口的归档tau0轨直接读取对照：f265最大单帧位移37.926→17.672mm、边界速度RMS1.475→1.043m/s；f284相对normal的去刚体形变90.376→57.302mm、边界速度RMS0.895→0.188m/s。tau轨在f268达到自身最大单帧位移32.677mm，tau0同帧为49.584mm。tau轨f284仍有0.014291J机械能与57.302mm形变，短段不能判最终恢复。原始逐帧及逐子步见`tau-004-substeps.json`，可重算摘要的脚本为`analyze-short.py`，输出`analysis-summary.json`。本机`swiftc -O`编译加40子步总耗时实测15.71秒，属于探针成本，非App性能。
