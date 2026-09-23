# 边界积分接触候选：原型接入与数学门

本次仅修改2.x的`data`原型。候选定义、解析几何算例、完整局部矩阵和有限差分原始值见提交`43c10ade8a1973eeb1d5eac730a9552c8f086209`中的`data/investigations/rehaul-2026-09/behavior-prototype/contact-boundary-energy-analysis/README.md`及`concave-group-spectrum.json`。连续接触积分的参考来源是[Convergent Incremental Potential Contact第4节](https://arxiv.org/html/2307.15908v1#S4)。该原型采用自己的2D离散口径，不声称精确实现论文的全部收敛构造。

新增研究选择`boundaryIntegratedBarrier`，原`areaWeightedBarrier`仅保留历史A/B。接触能量为`Ec = μ/(2h) Σ_i w_i Ψ_i`，`h = 1e-5 m`，`w_i`为normal参考边界上查询点两侧边长的半和。`μ w_i h/2`可解释为宽`h`的参考边界数值接触带面积乘2D材料系数；`h`是接触启动距离，不是乳胶厚度。本模式不读取内部三角面积份额，也没有拟合倍率、形状特例或新材料帽。内部三角细分不改变边界接触输入。旧模型和本模型的能量定义及求解近似均不同，后续动态变化不能单独归因于节点权重。

每个查询点先删incident边，再从剩余目标图取活动点边项；仅对两条活动边共有的二价顶点减点点项。端点点边项与相同点点校正先精确抵消，剩余有共享校正的边只在一个局部组内计一次。每组从同一标量能量组装精确梯度和局部Hessian；先裁固定粒子自由度，再把对称Hessian的负特征值投影为0。此PSD近似与旧模式逐点边取`b''JJᵀ`及距离几何项正部分不同。正谱行的`qᵀg`进入原Schur接口，其余特征向量的投影直接累入`baseGradient`；全梯度继续用于线搜索，固定点仍参与能量。`32*ulp*n`仅用于浮点数值秩判定，不可分辨的小正特征也归`baseGradient`，不是材料限幅，不能称数学上所有正特征逐一保留。非接触点边对只计算距离，不分配二阶矩阵。CCD和既有8outer设定未变。

检查口径：内部点变化不影响边界接触；固定查询点的共线拆边比较能量、法向力，并将新中点的目标梯度按仿射映射拉回；两处相邻校正重叠时不能重复计边；原凹角组检验独立能量、有限差分梯度/Hessian与自由度裁剪；真实Schur位移对独立小型dense系统。未要求任意采样逐位相同。编译与全套数学回归在`behavior-prototype`目录执行：

```sh
swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-boundary-final-cache Kernel.swift KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-boundary-final-tests
/private/tmp/balloon-v2-boundary-final-tests > kernel/contact-boundary-integration/green.log
```

结果见[green.log](green.log)：53/53通过，包括原有50项。红控从同一最终`Kernel.swift`在`/private/tmp`复制两份，分别把`result.baseGradient[dof] += coefficient * vector[local]`的系数换成`0.0`，以及把`remainingCorrections.map { ($0.differential, -1.0) }`的系数换成`0.0`；每份仍与未改的`KernelTests.swift`编译运行。命令如下，预期运行退出码为1：

```sh
swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-boundary-red-perp-cache /private/tmp/balloon-boundary-omit-perp-Kernel.swift KernelTests.swift -framework Accelerate -o /private/tmp/balloon-boundary-red-perp-tests
/private/tmp/balloon-boundary-red-perp-tests > kernel/contact-boundary-integration/red-omit-perp.log
swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-boundary-red-correction-cache /private/tmp/balloon-boundary-omit-correction-Kernel.swift KernelTests.swift -framework Accelerate -o /private/tmp/balloon-boundary-red-correction-tests
/private/tmp/balloon-boundary-red-correction-tests > kernel/contact-boundary-integration/red-omit-correction.log
```

[漏掉非正谱力的红控](red-omit-perp.log)为51/53，凹角独立负空间力和Schur对dense解均失败；[漏掉校正项的红控](red-omit-correction.log)为52/53，凹角能量失败。两份坏实现只存在于`/private/tmp`，未进入提交。本次只过数学门，没有运行真实notes动态，也没有产品效果结论。
