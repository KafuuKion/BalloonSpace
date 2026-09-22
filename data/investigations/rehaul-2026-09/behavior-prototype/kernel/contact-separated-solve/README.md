# 接触与共享面积分离求解接入

日期：2026-09-22

本次只改变同步材料原型线性系统的数值表示。`Sources`和1.2.2产品未改，接触能量、精确gradient、PSD二阶近似、共享面积、质量、材料、抓取柔度、`dHat`、子步及8次outer预算均未改。真实notes协议由独立probe运行，本目录不重复跑场景。

## 实现

组装现在同时保留精确总`gradient`和直接累加的`baseGradient`。`baseGradient`只含质量、材料、边、局部面积和抓取，不能从已含巨大接触项的总gradient减回。`K0`只组装这些base项并保持固定CSC结构；活动接触不再触发动态稀疏pattern重建。

每个活动接触保留原`f=kappa*b'(d)`、`w=kappa*b''(d)>0`及距离Jacobian。`.sharedCavity`用同一个低秩行表示，`f=(A-Agoal)/alphaA`、`w=1/alphaA`、`J=grad(A)`，不再另做一次rank-one修正。固定outer中的方向仍满足原方程：

```text
(K0+JᵀWJ)delta=-(baseGradient+Jᵀf)
```

实现分解`K0`一次，求`z=K0^-1*baseGradient`及`U=K0^-1*Jᵀ`，再解`S*lambda=W^-1*f-J*z`，其中`S=W^-1+J*U`，最后回代`delta=-z-U*lambda`。小系统仅做`Dii=1/sqrt(Sii)`的严格等价对角尺度变换。没有正则、特征值截断、二阶帽、参数扫描或失败兜底。精确总能量与总gradient仍用于零gradient终止和原线搜索。

旧`GlobalMaterialStepResult.dynamicPatternRebuildCount`与`dynamicPatternReuseCount`已移除，因为接触不再进入稀疏pattern，继续保留两个恒为0的字段会误导调用方。此前活动集合测试保留其真实行为断言，只移除已经失效的pattern计数断言。冻结诊断脚本改为直接读取`e72e02e`的旧Kernel，保证最新工作树仍能复现旧表示。

## 检查与结果

现有45项相关数学回归全部通过。新增1项最小集成回归使用2个自由DOF、1条接触行和1条共享面积行，让单次完整修正小于`1e-7m`并在第1个outer直接停止；它将Kernel结果与原矩阵直接组装的2x2解析解比较，误差门限为`1e-14m`。该测试会检出Schur右端符号错误、接触遗漏及共享面积重复计入。

完整实现为46/46。将`W^-1*f-J*z`故意反号为`W^-1*f+J*z`后为43/46，新增集成回归真实变红；保留接触能量与总gradient但故意漏掉低秩接触行后也为43/46，新增集成回归真实变红。逐项输出见`red-green.log`，错误补丁分别见`reversed-jz-negative-control.patch`和`omit-contact-negative-control.patch`。

原共享面积解析测试的首个显著右端仍要求尺度化残差小于`1e-12`；收敛后的极小右端改为要求绝对力残差小于`1e-12N`。原因是新表示在第二个outer的右端已接近机器舍入，直接用极小右端归一化会得到`0.024`，但绝对残差仍小于门限，解析位置也保持通过。没有给分母添加无单位下限。

本提交只证明数学回归和小规模直接组装一致。真实notes12帧与384帧协议、真交叉、材料正向、抓力、跟随误差和释放恢复仍由后续probe裁决。

## 复现

在`data/investigations/rehaul-2026-09/behavior-prototype/`执行：

```bash
swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-schur-green-cache Kernel.swift KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-schur-green-tests && /private/tmp/balloon-v2-schur-green-tests
```
