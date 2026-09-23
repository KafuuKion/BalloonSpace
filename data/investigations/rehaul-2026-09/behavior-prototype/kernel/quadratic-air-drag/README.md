# 隐式二次空气阻力：data原型数学门

基点为main提交`1388695891a97598015d9e20c62e1b8fcc47c2cc`，按`docs/handoff/v2-release-inertia-and-air-drag-2026-09-23.md`的拟决策270公式实现。本提交只改data原型`Kernel.swift`、`KernelTests.swift`及本目录；未改Sources、1.x、资产质量、统一阻尼或材料参数，未跑notes动态。

`KernelParameters.airDragCoefficient`是整球物理系数C，单位kg/m，默认0。现有normal材料三角面积份额`a_i`由每三角参考面积各分1/3到顶点，令`c_i=C*a_i/Σa_i`。这保持份额总和为C；固定点保有份额但位移为零。静止空气中，给global材料实验的每个隐式子步增加`D_i=c_i*|d_i|³/(3h²)`，`d_i=x_i-x_i0`。精确梯度为`c_i*|d_i|d_i/h²`，Hessian为`c_i*(|d_i|I+d_i d_iᵀ/|d_i|)/h²`，d=0时E/g/H均为0。物理阻力为负梯度，`-c_i*|v_i|v_i`；增量目标D不是机械能，不能把它加进释放机械能表。

`stepGlobalMaterialExperiment`把子步起点传给每次系统组装及线搜索能量求值；阻力梯度进入总梯度和基础梯度，Hessian的xx/yy放进基础对角槽，xy放进同粒子稀疏基础耦合槽。它不占用contact或area Schur行，不在CCD之后另搬位置。默认C=0时不增加稀疏耦合槽，常规`step`及旧55项入口保持原行为。本候选只接global材料实验，无风接口，也没有从`rho_air`、`Cd`、资产面积自动猜系数；后续实际值须由独立资产来源审查给出。

新增两项数学门。第一项用非零二维位移对D的gradient与完整2×2 Hessian做独立中心差分，检查PSD，另在d=0精确验证E/g/H为零。第二项把同一三角面内增加中心顶点，从1三角细分为3三角；所有顶点同速时，节点力求和都等于`-C|v|v`。已有面积份额只由材料三角生成，孤立单粒子没有可用份额；因此真实coupled-step夹具使用3个同质量自由点组成的小三角，全部同速刚体平移，三角应变与面积压力为零，每点满足同一个独立单粒子隐式速度方程`|v|=2|v0|/(1+sqrt(1+4c_i h|v0|/m))`。两种h的数值在[绿色日志](green.log)中：h=0.02s期望及实际`(1.9177616720965105,-0.9588808360482552)m/s`；h=0.08s期望`(1.7317614800619983,-0.8658807400309991)m/s`，实际仅末位舍入。与C=0同夹具比较还确认静止态不额外移动。

绿色命令：`swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-air-drag-final-cache data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift data/investigations/rehaul-2026-09/behavior-prototype/KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-air-drag-final-tests && /private/tmp/balloon-v2-air-drag-final-tests`。结果57/57，含旧55项。

红控只在`/private/tmp/balloon-air-drag-wrong-h-Kernel.swift`把`coefficient/(h*h)`临时改为`coefficient/h`，单行差异见[red-wrong-h.diff](red-wrong-h.diff)。命令：`swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-air-drag-red-cache /private/tmp/balloon-air-drag-wrong-h-Kernel.swift data/investigations/rehaul-2026-09/behavior-prototype/KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-air-drag-red-tests && /private/tmp/balloon-v2-air-drag-red-tests`。[红色日志](red-wrong-h.log)为56/57，真实隐式速度与独立解析值差0.0899488m/s；坏代码未进入正式Kernel。这检出了时间步幂次错误，而单纯的E/g/H内部自洽差分不会检出它。
