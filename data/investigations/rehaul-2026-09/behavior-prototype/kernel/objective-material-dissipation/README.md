# 冻结应变率材料耗散：data原型数学门

基点为main提交`8d2965935e15eae39b22d7c2e6db20c16d3f0d62`，遵循`docs/handoff/v2-objective-material-dissipation-2026-09-23.md`的修正设计。本提交只改data原型`Kernel.swift`、`KernelTests.swift`和本目录；未改Sources、资产质量、空气阻力、静态材料能量或充盈规则，未跑资产动态。

`KernelParameters.materialRelaxationTime`是全形状材料松弛时间tau，单位s，默认0。每个材料三角借用当前`activeShapeMetrics`的同一逆Dm、参考面积A和原有`shearModulusMu2D`。子步起点F0与候选F均由该逆Dm计算，令`dF=F-F0`，`r=[F0_col0·dF_col0,F0_col1·dF_col1,(F0_col0·dF_col1+F0_col1·dF_col0)/sqrt(2)]`。加入子步增量耗散势`D=mu*tau*A*|r|²/(2h)`，不是机械储能。F0和Dm在子步中固定，所以三行Jacobian B0不随候选位置变化；梯度`(mu*tau*A/h)B0ᵀr`及Hessian`(mu*tau*A/h)B0ᵀB0`均精确，后者半正定，并非Gauss-Newton近似。黏性力沿实际子步位移的功为`-(mu*tau*A/h)|r|²≤0`。

三行只在tau>0时加入既有材料稀疏基础系统及线搜索的同一能量：compressionResistant三角由原3行变6行，scaleInvariantShear三角由原2行变5行。固定自由度仍按现有映射裁掉。没有增加contact或area Schur行，也没有子步结束后的速度修改。tau=0时不增加这些行，原有57项入口保持默认口径。

旧的有限Green应变差候选在编码期间被否决：F0=I、F=0.8R(60°)的整条线性路径最小det为4/7>0，但取k=1时其端点力沿位移做功+0.0864；本冻结算子为-0.72。数学测试直接保存该反例，正式Kernel中未保留旧模式。冻结算子使平移、静止、瞬时刚体转速无耗散；有限转角仍有四阶离散代价，例如F0=I、F=R(θ)时`|r|²=2(cosθ-1)²`。这不是有限旋转精确不变性的声明。

绿色命令：`swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-material-dissipation-cache data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift data/investigations/rehaul-2026-09/behavior-prototype/KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-material-dissipation-tests && /private/tmp/balloon-v2-material-dissipation-tests`。[原始日志](green.log)为59/59，含旧57项。新增检查独立标量能量的梯度和精确Hessian有限差分、对称与PSD、参考改变而实际位置不变、平移/瞬时转动零空间、有限旋转代价、旧候选正功与本候选负功。单三角真实coupled-step以两点固定、第三点y=q，独立标量根含惯性、compressionResistant、面积和黏性四项；h=0.05s时预期q=1.1422309588609352、实际1.142230958860935；h=0.12s时预期1.1180651567268827、实际1.1180651567268824。

红控只在`/private/tmp/balloon-v2-material-dissipation-wrong-h-Kernel.swift`删去黏性权重的`/h`，单行改动见[red-wrong-h.diff](red-wrong-h.diff)。编译命令：`swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-material-dissipation-red-cache /private/tmp/balloon-v2-material-dissipation-wrong-h-Kernel.swift data/investigations/rehaul-2026-09/behavior-prototype/KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-material-dissipation-red-tests && /private/tmp/balloon-v2-material-dissipation-red-tests`。[红色日志](red-wrong-h.log)为58/59，h=0.05s真实耦合结果q=1.142688042088177，与独立根差0.0004570832272418；故障代码未进入正式Kernel。这证明新数学门能检出真实装配中的时间步幂次错误。
