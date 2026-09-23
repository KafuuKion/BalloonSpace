# balloonc运行报告

- 日期：2026-09-23T10:58:49Z
- 尺寸口径：默认把主体材料面积（外环减孔）缩放到12英寸圆的面积0.0730 m²，覆盖文件可给`metersPerPixel`。

| 形状 | 顶点 | 环 | 腔 | 喉道 | 气嘴顶点 | 合成颈 | 标准面积 m² | 极限/标准面积比 | 未充气/标准面积比 | 内部顶点 | 三角形 | 警告 | 结果 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| new-cloud-nodecal | 96 | 1 | 1 | 0 | [93, 94, 95, 0, 1, 2] | 根21.5 唇19.3 长32.2 mm（无装饰，最低点标准颈） | 0.0733 | 1.73 | 0.053 | 225 | 544 | no knot decal found; standard neck synthesized at lowest point | 生成 |

审阅要点：regions图看腔与喉道划分是否符合形状直觉（喉道应在细颈处、每侧≥3条膜边），deflated图看未充气形态是否像平铺气球（细长部位应收成窄条），max图看极限形态是否均匀鼓起且孔不闭合。需要调整时在`balloon-assets/overrides/<shape>.json`写覆盖（字段见`Sources/balloonc/main.swift`的`OverridesFile`）后重跑。
