# donut最终态单步压力与液体转移诊断

## 问题与口径

本次只复用一次donut重量基线场景：标准气态在零重力静置3秒，等体积换成纯水并结扎气嘴，恢复默认重力，自由落到2.4×1.6m画板底边，再推进10秒。保存final后，只独立调用一次现有`GasNetwork.transferLiquid(dt:1/240,env:)`，没有再推进膜、接触、气嘴或`world.step`。

要检测的具体失败是：腔间液体转移只按液面高度选方向时，是否会在这个真实支持场景中违反包含膜压和液柱压头的总驱动力方向。仅流向膜平衡压差更高的腔不足以判错，必须同时计入高度差。若存在逆总驱动力的实际转移，下一步液体通路模型需要把压力水头纳入单因果实验；若没有，则不能用这份final快照把s0积水归因于膜压缺项。

原始数据为[donut-pressure-transfer.json](donut-pressure-transfer.json)，原始stderr为[donut-pressure-transfer.stderr](donut-pressure-transfer.stderr)，内容为空。运行基于HEAD`2776d8a8f2534d8756e9f6c39d113193c5bb79cc`。旧基线与逐腔JSON均未覆盖。

字段直接来自以下产品路径：

- `liquidLevelM`、`surfaceMeanDepthM`与上下界调用`SoftBalloon.liquidSurface`，该函数按`V_liq/meanDepth`求当前多边形内的液面，见`Sources/BalloonCore/SoftBalloon.swift:1910-1932`。
- `cachedChamberPressurePa`读取`GasNetwork.chamberPressures`，`equilibriumPressurePa`用相同环境、LatexLaw与软度50现算。纯液体压力来自`Region.liquidMembranePressure`，见`Sources/BalloonCore/Region.swift:373-415`。
- 每条link的宽度、深度、截面、液面水头、25%库存限幅与下游`lambdaMax`容量限幅逐项记录现有`transferLiquid`口径，见`Sources/BalloonCore/GasNetwork.swift:768-819`。探针先按link顺序复算单步量，再调用一次真实函数；真实逐腔净变化与复算结果一致。

## 单步结果

总液量调用前后均为5930.576804582378mL，`transferLiquid`返回`true`。逐腔净变化如下，正数表示流入：

| 腔 | 液量（mL） | 液面（m） | 膜平衡压差（Pa） | 单步净变化（uL） |
|---|---:|---:|---:|---:|
| s0 | 3096.733799 | 0.166678 | 1265294.7 | 0.000 |
| s1 | 693.761553 | 0.213163 | 4454.2 | -117.617 |
| s2 | 2.063301 | 0.202486 | 4882.3 | -1.113 |
| s3 | 7.748392 | 0.191607 | 4906.9 | -0.815 |
| s4 | 11.727498 | 0.185052 | 4838.1 | -4.683 |
| s5 | 2118.542261 | 0.177973 | 7771.9 | 124.229 |

六条连接均为直接相邻连接，各共享2个顶点，没有独立喉道区。现行规则按液面从高到低得到以下方向与量：

| link | 方向 | 两端压差（Pa） | 液面水头（mm） | 共享弦长（mm） | 通道宽×深（mm） | 未限幅量（mL） | 容量限幅（mL） | 实际转移（uL） |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| s1-s0 | s1→s0 | 4454.2→1265294.7 | 46.485 | 142.651 | 111.079×69.118 | 14.394 | 0 | 0 |
| s5-s0 | s5→s0 | 7771.9→1265294.7 | 11.295 | 138.442 | 125.964×113.054 | 13.161 | 0 | 0 |
| s1-s2 | s1→s2 | 4454.2→4882.3 | 10.676 | 122.291 | 23.396×5.595 | 0.117617 | 3556.983 | 117.617 |
| s2-s3 | s2→s3 | 4882.3→4906.9 | 10.879 | 33.341 | 23.396×5.595 | 0.118730 | 2618.645 | 118.730 |
| s3-s4 | s3→s4 | 4906.9→4838.1 | 6.555 | 71.338 | 27.099×6.266 | 0.119546 | 2955.840 | 119.546 |
| s4-s5 | s4→s5 | 4838.1→7771.9 | 7.079 | 145.934 | 27.099×6.266 | 0.124229 | 1290.858 | 124.229 |

## 判断

- 这份final快照没有继续把水实际送入远高压的s0。现行液面规则在s1-s0和s5-s0两条link上都选中了流向s0的方向，单步未限幅量分别为14.394mL和13.161mL，但s0的`lambdaMax`容量余量已经是0，两条转移都被现有容量限幅截为0。因此不能用本次单步结果证明「膜压缺项导致s0继续积水」，也不能据此排除更早阶段的影响。
- 沿现有气嘴的「膜压加液柱压头」口径比较，s4→s5的膜压差为-2933.825Pa，液柱贡献仅+69.297Pa，合计-2864.529Pa，却实际转移124.229uL；s1→s2合计-323.667Pa，却实际转移117.617uL。这两条提供了真实产品场景的方向不一致证据。现有函数的方向判据只读取液面，没有读取`chamberPressures`或`equilibriumPressure`。
- s2→s3虽然流向略高膜压，但液柱贡献+106.499Pa超过膜压差-24.604Pa，合计+81.896Pa，现有方向正确，不能算缺陷。上述派生量由同一JSON按`p_up - p_down + 998.21 * gravityMPS2 * headM`计算，水密度取`PhysicsConstants.waterDensity`，单位Pa。
- 这一步把结论收窄为：s0的巨大压差交换在final时被容量限幅遮住，但液量分配仍受缺少压力水头的转移规则影响。donut最终容量残差不能预先只归因于接触，应由膜、面积、接触约束与液量分配共同待查。

最小下一步模型实验先在这一冻结final状态中，只改变link驱动力，使其计入两端液体压力差，检验s4-s5及s1-s2是否改向或停止、s2-s3能否继续正确流动，以及一次转移是否守恒。该单步保持现行截面口径，以隔离方向原因；现行截面仍是较小腔的水力宽度，不是共享弦长，不能误称已修复闭合漏水。共享弦候选及其闭合停流、夹窄减流回归在后续完整候选中合并验收。单步不推进几何，不能凭容量残差当场未变就排除流动原因；要判断完整分配和残差是否改善，须随后运行同一动态场景。这里仅确认既有压力口径不一致，尚未证明简单加压差即可稳定修好排空或重量形态。

## 复现

```bash
python3 scripts/dev/amalgamate.py \
  --harness data/investigations/liquid-weight-shape-baseline/liquid_weight_shape_main.swift \
  -o /private/tmp/balloon-water-shape/liquid_weight_shape_pressure.swift
CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-water-shape/module-cache \
SWIFT_MODULE_CACHE_PATH=/private/tmp/balloon-water-shape/module-cache \
swiftc -O /private/tmp/balloon-water-shape/liquid_weight_shape_pressure.swift \
  -o /private/tmp/balloon-water-shape/liquid_weight_shape_pressure
/private/tmp/balloon-water-shape/liquid_weight_shape_pressure \
  --pressure-transfer \
  --head 2776d8a8f2534d8756e9f6c39d113193c5bb79cc \
  > data/investigations/liquid-weight-shape-baseline/pressure-transfer/donut-pressure-transfer.json \
  2> data/investigations/liquid-weight-shape-baseline/pressure-transfer/donut-pressure-transfer.stderr
```

本次只编译并运行一次调查探针，没有运行测试套件，没有修改产品源码。
