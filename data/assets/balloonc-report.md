# balloonc运行报告

- 日期：2026-09-15T03:34:03Z
- 尺寸口径：默认把主体材料面积（外环减孔）缩放到12英寸圆的面积0.0730 m²，覆盖文件可给`metersPerPixel`。

| 形状 | 顶点 | 环 | 腔 | 喉道 | 气嘴顶点 | 标准面积 m² | 极限/标准面积比 | 未充气/标准面积比 | 内部顶点 | 三角形 | 警告 | 结果 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| round | 96 | 1 | 1 | 0 | [93, 94, 95, 0, 1, 2] | 0.0733 | 1.73 | 0.053 | 245 | 584 | 无 | 生成 |
| heart | 96 | 1 | 1 | 0 | [93, 94, 95, 0, 1, 2] | 0.0733 | 1.73 | 0.053 | 206 | 506 | 无 | 生成 |
| bunny | 96 | 1 | 1 | 2 | [93, 94, 95, 0, 1, 2] | 0.0541 | 1.72 | 0.053 | 117 | 328 | throat t0: tip chamber c0 merged into it as an end throat (appendage)；throat t1: tip chamber c2 merged into it as an end throat (appendage) | 生成 |
| donut | 144 | 2 | 6 | 0 | [93, 94, 95, 0, 1, 2] | 0.0731 | 1.56 | 0.057 | 365 | 874 | 无 | 生成 |
| treble | | | | | | | | | | | areaTableNotMonotonic(region: "s0", index: 33) | **失败** |
| notes | 96 | 1 | 1 | 0 | [93, 94, 95, 0, 1, 2] | 0.0729 | 1.73 | 0.053 | 82 | 258 | some narrow runs were not paired into throats (tips or single-sided necks) | 生成 |
| rabbit-cookie | 96 | 1 | 1 | 1 | [93, 94, 95, 0, 1, 2] | 0.0587 | 1.72 | 0.053 | 145 | 384 | some narrow runs were not paired into throats (tips or single-sided necks)；throat t0: tip chamber c0 merged into it as an end throat (appendage) | 生成 |

审阅要点：regions图看腔与喉道划分是否符合形状直觉（喉道应在细颈处、每侧≥3条膜边），deflated图看未充气形态是否像平铺气球（细长部位应收成窄条），max图看极限形态是否均匀鼓起且孔不闭合。需要调整时在`balloon-assets/overrides/<shape>.json`写覆盖（字段见`Sources/balloonc/main.swift`的`OverridesFile`）后重跑。
