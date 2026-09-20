# Astra单球模型复核

2026-09-20。本目录保存只读代码与资产审查结果，不是动态模拟结果。实施决定见`docs/handoff/astra-single-ball-response-2026-09-20.md`。复核时main产品提交为`d84fe84`，模型集成分支为`claude/unified-integration`的`7b824f7`。未检查Claude应用或会话进度。

## 能量与求解器

`UnifiedHoopEnergy.swift`中的拟合随x变化，原`appendRows`冻结拟合且补合力与转矩；`UnifiedMaterialEnergy.swift`和`UnifiedGasEnergy.swift`同样如此。精确链式导数、各项必须区分的中轴偏导与直接偏导见上述决定。旧测试对三个项只打印误差而不判梯度相等，不能把其通过当作精确梯度已验证。

`UnifiedLinearSolve.swift`的算子只累加`k*J^T*J`，没有距离势能的`U'/q`横向几何刚度。材料拉伸边、旧横档环向与当前中轴环向均如此。形态能量是独立物理项，不能据其存在声称已经补齐该二阶项。该缺项是源码与公式可核对的事实；它能否显著减少外层次数仍是待验证假设，本次未跑成本实验。

既有成本为`swiftc -O`优化探针，不是debug：来源是集成worktree的`single-ball/u4-solver/README.md`第223到239行。S5/S6受并行测试干扰，S1到S4没有该标记。当前预条件仅选最多4条带外行做Woodbury，其余做对角集总；它不是整个H的精确带状分解。每新增活动约束仍通过PCG求一列`H^-1 J^T`。未测顶点重排或对偶CG，不写推测加速数字。

## 颈部资产

`extract_neck_material.py`读取七份实际`.balloonmesh`，结果在`neck_material.json`。量法沿用`MeshAsset.swift`的根、结、唇成对索引距离，没有新定义视觉宽度。可复算：

```bash
python3 data/investigations/rehaul-2026-09/single-ball/astra-model-review/extract_neck_material.py
```

七资产均无气嘴厚度和结口增厚覆盖，实际默认`thicknessScale=1.0`、`tipThickening=[2.0,4.0]`。脚本中有效默认值是此次源码读取的快照，不自动从Swift解析。全部气嘴顶点顺序为`[93,94,95,0,1,2]`；增厚边起点94和0的因子为2，95为4。数据只是三态资产尺寸，不代表放开物理后能维持该尺寸。

减薄区域会连带降低结口绝对厚度，保留相对增厚倍率不能避免这一点。`GasNetwork.syncRegions`还会按厚度重推气嘴`lambdaStd`，应在unified材料标定中明确参考尺寸。`MeshAsset.swift`旧注释中的2.5与实际1.0不一致，本轮取代码值，未顺手修改产品。

升级包所写44N/m未给出可复算的压力与半径，当前未找到原始计算记录。不能把该数当成实测颈部平衡张力，更不能用其直接确定减薄系数。没有运行构建、动态探针或参数扫描。
