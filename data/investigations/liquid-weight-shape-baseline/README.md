# 水球重量形变真实场景基线

## 结论

当前`b62325eb4f13b2bafc93f73dd2c61277cf8cbb3a`的真实`PhysicsWorld`路径在2.4×1.6m画板下边界会产生明显的水球重量扁化，C8（水球重量形变）的「水球像充气球一样圆」不能归因于这三个形状完全没有重量形变：

- round落地10秒后的主体高宽比为0.729，零重力同时间为1.415，下降48.5%；底边接触跨度113.8mm。
- donut为0.725对1.027，下降29.4%；底边接触跨度116.9mm。剪影面积相对零重力减少26.3%，最后1秒高宽比范围仍为0.62%，这是待解释的差异，不能据此判定为缺陷。
- bunny为0.973对1.580，下降38.4%；底边接触跨度173.0mm。
- 三只球从换水到结束的实际液量在浮点精度内守恒，没有触发`recoverCollapsedBalloon`。donut从5930.576804582370mL变为5930.576804582378mL，四个记录时点的最大绝对差为8.185452315956354e-12mL，不是bitwise不变。因此扁化不是可测的排水或不可恢复复位造成的。

这组结果只证明当前物理在「自由落下并接触画板底边」时会扁化，不证明应用里每一种摆放、渲染视角或运动过程都已有自然的水球观感。round与bunny最后1秒的面积和高宽比已经近似恒定，但仍有接触求解产生的去刚体残余速度。donut的投影面积减少与小幅持续变化尚未对照逐腔液量和逐腔面积；多腔室液量重新分配及`V(A)`非线性本身也可能改变总投影面积，所以这里只记录差异，不定性为面积缺陷。

## 场景与口径

三个形状都走同一套产品路径：加载实际`.balloonmesh`，发送`.addBalloon`，调用`world.step`，在标准气态下静置3秒，再发送`.setGas(.liquidWater)`与`.tieNozzle`。换水命令使用等体积替换，所以本调查不经过已知有误的持续充水入口。

为了让两组在换水前具有同一标准气态初始条件，两组先都在零重力下静置，随后只做一次初始摆位，将质心放到`(1.2,1.25)m`并清零速度：

- 实验组在换水同一帧通过`.applySettings`把目标重力改为默认`9.80665m/s²`。现有设置规则会用0.5秒从0过渡到默认重力。气球自由落到2.4×1.6m画板下边界，首次出现向上的边界接触法向后继续推进10秒。
- 对照组保持零重力，自由推进与该形状实验组相同的总时长。
- 换水后没有逐帧`translate`、`setVelocity`、拖拽、固定、关闭膜或修改接触。

量具定义：

- 实际液量读取`GasNetwork.totalLiquidVolume`。
- 主体高宽比不含气嘴：使用现有`nozzle.rootA/rootB`切开外环，剔除经过`lipA/lipB`的气嘴弧；bunny耳朵等其他附肢保留。
- 剪影面积包含气嘴，按实际全部轮廓的有向面积相加，donut孔洞自然扣除。
- 底边接触跨度取本帧`contactNormals`中`windowID=nil`且法向向上的顶点横坐标范围。红点就是这些顶点。
- 形变速度先扣除质量加权质心平移，再扣除最佳拟合刚体角速度，报告最后1秒60帧的质量加权RMS均值、RMS峰值和单顶点峰值。
- `recoverCollapsedBalloon`按每次运行的原始stderr中「进入不可恢复状态」记录计数。三份stderr均为0条。

## 实测数据

| 形状 | 状态 | 实际液量（mL） | 主体宽（mm） | 主体高（mm） | 主体高宽比 | 剪影面积（cm²） | 底边接触跨度（mm） | 接触顶点数 |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| round | 实验初始 | 14982.039 | 280.512 | 396.879 | 1.41484 | 735.429 | 0.0 | 0 |
| round | 首次触地，0.733s | 14982.039 | 279.053 | 371.038 | 1.32963 | 734.568 | 29.4 | 11 |
| round | 触地后10s | 14982.039 | 377.068 | 274.728 | 0.72859 | 734.352 | 113.8 | 10 |
| round | 零重力同时间 | 14982.039 | 280.518 | 396.889 | 1.41485 | 735.384 | 0.0 | 0 |
| donut | 实验初始 | 5930.577 | 325.843 | 334.615 | 1.02692 | 734.327 | 0.0 | 0 |
| donut | 首次触地，0.750s | 5930.577 | 322.877 | 252.138 | 0.78091 | 591.502 | 106.5 | 17 |
| donut | 触地后10s | 5930.577 | 325.886 | 236.231 | 0.72489 | 541.282 | 116.9 | 10 |
| donut | 零重力同时间 | 5930.577 | 325.840 | 334.647 | 1.02703 | 734.309 | 0.0 | 0 |
| bunny | 实验初始 | 9380.034 | 269.739 | 426.475 | 1.58107 | 730.362 | 0.0 | 0 |
| bunny | 首次触地，0.733s | 9380.034 | 293.850 | 383.256 | 1.30426 | 722.881 | 136.9 | 18 |
| bunny | 触地后10s | 9380.034 | 371.049 | 361.084 | 0.97315 | 732.615 | 173.0 | 9 |
| bunny | 零重力同时间 | 9380.034 | 269.827 | 426.212 | 1.57957 | 730.324 | 0.0 | 0 |

| 形状 | 实验最后1s去刚体RMS均值（m/s） | RMS峰值（m/s） | 单顶点峰值（m/s） | 面积范围（%） | 高宽比范围（%） | 零重力RMS均值（m/s） | 不可恢复复位 |
|---|---:|---:|---:|---:|---:|---:|---:|
| round | 0.14422 | 0.14422 | 0.92640 | 0.000001 | 0.00048 | 0.000038 | 0 |
| donut | 0.19116 | 0.19364 | 1.03309 | 0.36621 | 0.61680 | 0.000081 | 0 |
| bunny | 0.02540 | 0.02540 | 0.10047 | 0.000000 | 0.00001 | 0.000007 | 0 |

round与bunny最后1秒的轮廓量几乎不变，视觉上已经静置，但残余速度不是0，所以不能写成力学完全静止。donut的逐腔补充诊断见[chamber-accounting](chamber-accounting/README.md)：大部分面积差来自液量重新分配与`V(A)`非线性改变目标面积，剩余容量差异由膜、面积、接触约束与液量分配共同待查。final后的单步诊断见[pressure-transfer](pressure-transfer/README.md)，本文仍不把总投影面积减少直接定性为缺陷。

## 轮廓图

每张图四栏从左到右为「实验初始」「首次触地」「触地后10秒」「零重力同时间」。同一张图内四栏使用同一比例，蓝色轮廓直接来自实际`SoftBalloon.loopRanges`，红点是该帧底边接触顶点。

- [round轮廓PNG](images/round-outlines.png)（[SVG原图](images/round-outlines.svg)）
- [donut轮廓PNG](images/donut-outlines.png)（[SVG原图](images/donut-outlines.svg)）
- [bunny轮廓PNG](images/bunny-outlines.png)（[SVG原图](images/bunny-outlines.svg)）

PNG由[render_svg_png.py](render_svg_png.py)按原SVG的1280×400画布等比例渲染为2560×800。三张图均经`view_image`确认四栏完整，没有裁切或额外空白。

## 复现

探针：[liquid_weight_shape_main.swift](liquid_weight_shape_main.swift)。编译产物和amalgam只放在`/private/tmp/balloon-water-shape`。

```bash
python3 scripts/dev/amalgamate.py \
  --harness data/investigations/liquid-weight-shape-baseline/liquid_weight_shape_main.swift \
  -o /private/tmp/balloon-water-shape/liquid_weight_shape.swift
swiftc -O /private/tmp/balloon-water-shape/liquid_weight_shape.swift \
  -o /private/tmp/balloon-water-shape/liquid_weight_shape

for shape in round donut bunny; do
  /private/tmp/balloon-water-shape/liquid_weight_shape \
    --shape "$shape" \
    --output-dir data/investigations/liquid-weight-shape-baseline/images \
    --head b62325eb4f13b2bafc93f73dd2c61277cf8cbb3a \
    > "data/investigations/liquid-weight-shape-baseline/raw/$shape.json" \
    2> "data/investigations/liquid-weight-shape-baseline/raw/$shape.stderr"
done
```

构建机器为MacBook Air（Mac17,3，Apple M5，10核，16GB），macOS26.5.1（25F80），Apple Swift6.3.3，arm64。完整机器记录见[environment.txt](raw/environment.txt)。数值原始输出为[round.json](raw/round.json)、[donut.json](raw/donut.json)、[bunny.json](raw/bunny.json)；对应stderr保留在同目录。未运行测试套件，也未修改产品源码。
