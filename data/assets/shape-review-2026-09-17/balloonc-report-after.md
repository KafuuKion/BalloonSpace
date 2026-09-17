# balloonc运行报告

- 日期：2026-09-17T17:39:35Z
- 尺寸口径：默认把主体材料面积（外环减孔）缩放到12英寸圆的面积0.0730 m²，覆盖文件可给`metersPerPixel`。

| 形状 | 顶点 | 环 | 腔 | 喉道 | 气嘴顶点 | 合成颈 | 标准面积 m² | 极限/标准面积比 | 未充气/标准面积比 | 内部顶点 | 三角形 | 警告 | 结果 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| round | 96 | 1 | 1 | 0 | [93, 94, 95, 0, 1, 2] | 根28.0 唇25.2 长42.0 mm（覆盖） | 0.0739 | 1.76 | 0.055 | 230 | 554 | 无 | 生成 |
| heart | 96 | 1 | 1 | 0 | [93, 94, 95, 0, 1, 2] | 根21.3 唇19.2 长35.5 mm | 0.0735 | 1.73 | 0.054 | 205 | 504 | 无 | 生成 |
| bunny | 96 | 1 | 1 | 2 | [93, 94, 95, 0, 1, 2] | 根21.5 唇19.3 长43.0 mm（覆盖） | 0.0542 | 1.73 | 0.063 | 108 | 310 | throat t0: tip chamber c0 merged into it as an end throat (appendage)；throat t1: tip chamber c2 merged into it as an end throat (appendage) | 生成 |
| donut | 144 | 2 | 6 | 0 | [93, 94, 95, 0, 1, 2] | 根21.0 唇18.9 长34.0 mm（覆盖） | 0.0735 | 1.72 | 0.059 | 343 | 830 | 无 | 生成 |
| treble | 144 | 2 | 1 | 0 | [93, 94, 95, 0, 1, 2] | 根19.2 唇17.3 长32.0 mm | 0.0729 | 1.73 | 0.053 | 238 | 620 | ringness 0.260 < 0.600: 按团块划分，孔顶点归入最近的腔；some narrow runs were not paired into throats (tips or single-sided necks) | 生成 |
| notes | 96 | 1 | 1 | 0 | [93, 94, 95, 0, 1, 2] | 根18.6 唇16.8 长26.0 mm（覆盖） | 0.0730 | 1.73 | 0.053 | 82 | 258 | some narrow runs were not paired into throats (tips or single-sided necks) | 生成 |
| rabbit-cookie | 96 | 1 | 1 | 1 | [93, 94, 95, 0, 1, 2] | 根20.0 唇18.0 长16.0 mm（覆盖） | 0.0594 | 1.73 | 0.058 | 147 | 388 | some narrow runs were not paired into throats (tips or single-sided necks)；throat t0: tip chamber c0 merged into it as an end throat (appendage) | 生成 |

审阅要点：regions图看腔与喉道划分是否符合形状直觉（喉道应在细颈处、每侧≥3条膜边），deflated图看未充气形态是否像平铺气球（细长部位应收成窄条），max图看极限形态是否均匀鼓起且孔不闭合。需要调整时在`balloon-assets/overrides/<shape>.json`写覆盖（字段见`Sources/balloonc/main.swift`的`OverridesFile`）后重跑。
