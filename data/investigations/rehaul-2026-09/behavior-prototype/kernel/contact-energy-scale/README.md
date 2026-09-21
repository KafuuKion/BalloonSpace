# 面积加权接触能量测试证据

日期：2026-09-21

候选只新增`GlobalMaterialSelfContact.areaWeightedBarrier`。每个ring顶点的固定normal面积份额由去重材料三角的`abs(reference area)/3`求和，不读取当前面积或`inverseMass`。每项使用`kappa_v=mu2D*A_v/dHat²`，并把同一`kappa_v`传给精确能量、gradient和PSD二阶系数。

新增两项测试：第一项检查权重尺度、精确能量有限差分以及接触内力的合力和力矩；第二项通过同步材料入口检查材料尺度的实际向外响应。`hessian-only-negative-control.patch`是故意错误实现，只让PSD矩阵使用新权重，Phi和gradient退回旧`mu2D`。该版本实测44通过、1失败，失败项为`global area-weighted self-contact response`。完整实现实测45通过、0失败。原始输出见`red-green.log`。

完整实现的一行命令：

```bash
cd /private/tmp/balloon-v2-kernel/data/investigations/rehaul-2026-09/behavior-prototype && swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-contact-scale-green-cache2 Kernel.swift KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-contact-scale-green-tests2 && /private/tmp/balloon-v2-contact-scale-green-tests2
```

本测试只验证数学和短夹具接线。真实notes大力拖拽由probe单独A/B，未在本目录声称通过。
