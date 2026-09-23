# 接触几何正曲率正式数据原型接入

日期：2026-09-23。基线提交：`dfd2acd28d3be860b67fe1b6d8617c16afe2b242`。本目录只记录正式`behavior-prototype/Kernel.swift`接入后的数学回归，不是动态行为验收。

## 改动

沿用`contact-geometric-curvature-freeze/`的已验证公式。对边内投影的活动接触，先从顶点和两边端点中裁掉固定粒子的两个DOF，形成正交的A、B行，再计算`f*Hessian(distance)`在其二维子空间的唯一正特征值`lambdaPlus`和单位特征向量`q`。新增`lambdaPlus*q*qᵀ`作为既有Schur小系统的一条低秩行，行的`firstDerivative=0`。整条边固定或端点投影时不新增行。原接触精确能量、梯度、一阶行、CCD、材料、共享压力、参数及每子步8个outer预算均未改动。

二阶辅助结构只有权重与Jacobian。正式组装没有为几何行增加能量或力。冻结候选的同输入A/B数值证据见`../contact-geometric-curvature-freeze/README.md`及`comparison.json`；本次没有重跑该帧，也不把其84.2996mm单帧位移解释为动态通过。

## 数学回归与故意漏行控制

在`data/investigations/rehaul-2026-09/behavior-prototype/`运行：

```bash
swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-curvature-green-module-cache Kernel.swift KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-curvature-green-tests
/private/tmp/balloon-v2-curvature-green-tests
```

绿灯：`50/50`通过，原有47项与新增3项均通过。新增测试使用`../contact-distance-precision/fixtures.json`的3个真实方向，A/B形式的距离二阶值与独立cross解析式一致；正特征值和方向PSD增量与冻结输出`../contact-geometric-curvature-freeze/formula-candidate-results.json`一致。固定边、单个固定端点、端点投影和自由DOF单位特征向量也通过。直接组装测试在同一小型接触与共享面积系统中，将实际Schur求解方向与独立4x4矩阵解比较。

故意坏实现：只从`Kernel.swift`的正式组装删去新增几何低秩行，保留二阶计算辅助函数与全部测试，按同样的编译参数生成`/private/tmp/balloon-v2-curvature-red-tests`并运行。结果为`49/50`通过，唯一失败项是「contact curvature and shared-area direct match」：DOF0实际位移`-4.999999999998766e-08m`，含曲率的独立矩阵期望`-5.109988042145896e-08m`，差约`1.10e-9m`，超过`1e-12m`容差。随后恢复组装行再跑上述绿命令，结果`50/50`。原始控制台记录为`omitted-run.log`和`green-run.log`。

本阶段只确认接入的数学及分离求解连接正确。真实notes前缀、完整手势和观感检查留待后续动态门，不以本次数学绿灯代替。
