# donut腔间液体总压头候选验证

## 结论

在当前donut直接相邻link场景中，把腔间液体驱动从单独液面高度改为`H_i=liquidSurface.level+equilibriumPressure/(rho*g)`，纠正了已经实测的逆总驱动力流向。全程使用候选的唯一一次落地运行没有复位或可见形态振荡，最终液量分配、面积容量残差、最大膜压和末秒稳定性均明显改善，因此这是有用的后续实现候选。

该候选不能直接作为发布实现。冻结legacy末态只调用一次候选时，s0在1/240秒内净流出1.342L。这个末态已经由旧模型积累到1.27MPa，切换压力驱动会出现大单步重分配；现有25%库存约束按link顺序正常生效，没有负库存。全程从正常初态使用候选的这次运行没有失稳，也没有积累到该高压状态，因此本轮不能把冻结切换量定性为有害突跳，只能记录动态切换过渡尚未验收。本次按约束没有添加阻尼、新限幅、倍率或参数扫描。

本调查只验证默认重力、默认柔软度50、纯水donut的直接相邻link。喉道分支在派生候选中保持产品现行液面和堰高算法，未验证压力水头，不宣称零重力、混相、排空时长、其他形状、喉道通路或C8整体已经解决。产品源码没有修改，测试数为0。

## 候选改动与失败判据

候选只改变直接相邻link的驱动方向和水头大小：每腔用当前几何现算`liquidSurface.level`与`equilibriumPressure`，以总压头较高的一端为上游。通道截面、流量系数、时间步、25%上游库存限制和`lambdaMax`下游容量限制均沿用现有实现。没有混入尚未合入的共享弦通道修正。

派生入口在[liquid_pressure_drive_main.swift](liquid_pressure_drive_main.swift)。[build_amalgams.py](scripts/build_amalgams.py)先生成冻结版amalgam，再只把动态版世界更新点的唯一一次`transferLiquid`调用替换为调查候选方法。它不会改写`Sources/`，也没有给产品增加flag。

两项检查分别回答不同失败：

1. 冻结legacy末态单步检查方向、库存和守恒。若总驱动力方向仍错误、出现负库存或不守恒，则候选立即否决。旧模型高压末态切换时的大单步量只记录为动态过渡尚未验收，不能据此判断正常初态全程运行会有同样问题。
2. 全程候选落地检查直接替换后是否出现复位、爆形、面积容量错误或末秒形态振荡。出现任一项则否决，不加补救参数。若数值与形态改善，只把它列为donut直接link的有用候选。

## 冻结legacy末态单步

场景与已提交的[pressure-transfer基线](../liquid-weight-shape-baseline/pressure-transfer/README.md)相同。世界先全程使用legacy算法到触地后10秒，再独立调用一次候选`transferLiquid(dt:1/240)`，不再推进膜、接触或气嘴。调用前后总液量均为5930.576804582378mL，逐link复算与真实逐腔delta最大差为3.25e-19m³，没有负库存，stderr为空。

`drive A→B`为`rho*g*(H_A-H_B)`。正数选择A→B，负数选择B→A。

| link | `drive A→B`（Pa） | 候选方向 | 单步实际量 |
|---|---:|---|---:|
| s0-s1 | 1260385.501 | s0→s1 | 757.552mL |
| s0-s5 | 1257412.239 | s0→s5 | 584.795mL |
| s1-s2 | -323.667 | s2→s1 | 206.984uL |
| s2-s3 | 81.896 | s2→s3 | 104.116uL |
| s3-s4 | 133.039 | s3→s4 | 172.130uL |
| s4-s5 | -2864.529 | s5→s4 | 798.719uL |

这一步纠正了已知逆总驱动力的s4→s5：候选按-2864.529Pa改为s5→s4。s2→s3的总驱动力为+81.896Pa，仍保持正确方向。s0最终净流出1.342L，没有库存错误。由于这是旧模型已经积累1.27MPa后的算法切换，冻结单步只证明方向和「切换时会大幅重分配」，不能说明正常初态运行的动态形态，也不能在没有位移时序的情况下把它定性为有害突跳。

原始结果：[frozen-final-single-step.json](raw/frozen-final-single-step.json)和[frozen-final-single-step.stderr](raw/frozen-final-single-step.stderr)。

## 全程候选唯一一次落地运行

场景保持原基线不变：donut标准气态在零重力静置3秒，等体积换成纯水并结扎气嘴，同帧按0.5秒过渡恢复默认重力，自由落到2.4×1.6m画板底边，首次触地后继续10秒。没有改目标水量、接触、通道截面、容量限制或时间尺度。零重力分支只用于第四栏既有对照口径，`g=0`时不会进入候选转移。

| 指标 | legacy | 总压头候选 | 变化 |
|---|---:|---:|---:|
| 首次触地时间（s） | 0.750 | 0.750 | 相同 |
| 最终主体高宽比 | 0.72489 | 0.91481 | 更接近零重力1.02703，同时仍有10.93%重量扁化 |
| 最终剪影面积（cm²） | 541.282 | 721.738 | 相对零重力差从-26.29%缩到-1.71% |
| 最终实际/目标面积 | 97.752% | 99.881% | 容量目标残差缩小 |
| 最终`volume(area)`/液量 | 89.179% | 99.176% | 容量差从-641.743mL缩到-48.872mL |
| 最大主体膜平衡压差（Pa） | 1265294.7 | 5812.5 | 极端高压消失 |
| s0+s5液量占比 | 87.939% | 49.289% | 液量不再集中于两腔 |
| 最大单腔液量（mL） | 3096.734 | 1520.139 | 降低 |
| 末1秒去刚体RMS均值（m/s） | 0.19116 | 0.07390 | 降低61.34% |
| 末1秒面积范围 | 0.36621% | 1.30e-8% | 未见面积振荡 |
| 末1秒高宽比范围 | 0.61680% | 9.23e-8% | 未见轮廓比例振荡 |
| `recoverCollapsedBalloon` | 0 | 0 | 未触发复位 |

最终逐腔液量和膜平衡压差如下：

| 腔 | legacy液量（mL） | 候选液量（mL） | legacy压力（Pa） | 候选压力（Pa） |
|---|---:|---:|---:|---:|
| s0 | 3096.733799 | 1402.966607 | 1265294.7 | 5812.5 |
| s1 | 693.761553 | 1033.954795 | 4454.2 | 4730.7 |
| s2 | 2.063301 | 559.972175 | 4882.3 | 4412.9 |
| s3 | 7.748392 | 446.046521 | 4906.9 | 4445.4 |
| s4 | 11.727498 | 967.497412 | 4838.1 | 5024.6 |
| s5 | 2118.542261 | 1520.139295 | 7771.9 | 5757.0 |

候选末1秒轮廓量已经稳定，stderr为空，实际液量在浮点精度内守恒。探针没有记录逐帧最大位移或逐子步液量变化，因此不能据此验收旧高压状态切换时是否产生有害突跳，也不能排除更短时间尺度上的液量往返；这项留给下一阶段。本次结果支持「膜压缺项是legacy液量聚集和容量残差的重要原因」，但没有单独证明它是全部原因。

原始结果：[dynamic-donut.json](raw/dynamic-donut.json)和[dynamic-donut.stderr](raw/dynamic-donut.stderr)。四栏PNG已目检完整，依次为「实验初始」「首次触地」「候选触地后10秒」「零重力同时间」：

![donut总压头候选四栏轮廓](images/donut-pressure-drive-outlines.png)

[SVG原图](images/donut-pressure-drive-outlines.svg)

## 构建与复现

基线提交为`28c7afe3e4d393e153afc4b778fcc11409b6b029`。构建机器为MacBook Air（Mac17,3，Apple M5，10核，16GB），macOS26.5.1（25F80），Apple Swift6.3.3，arm64，编译参数`-O`。完整记录见[environment.txt](raw/environment.txt)。

```bash
python3 data/investigations/liquid-pressure-drive-candidate/scripts/build_amalgams.py \
  /private/tmp/balloon-liquid-pressure

CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-liquid-pressure/module-cache \
SWIFT_MODULE_CACHE_PATH=/private/tmp/balloon-liquid-pressure/module-cache \
swiftc -O /private/tmp/balloon-liquid-pressure/liquid_pressure_drive_frozen.swift \
  -o /private/tmp/balloon-liquid-pressure/liquid_pressure_drive_frozen

CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-liquid-pressure/module-cache \
SWIFT_MODULE_CACHE_PATH=/private/tmp/balloon-liquid-pressure/module-cache \
swiftc -O /private/tmp/balloon-liquid-pressure/liquid_pressure_drive_dynamic.swift \
  -o /private/tmp/balloon-liquid-pressure/liquid_pressure_drive_dynamic

/private/tmp/balloon-liquid-pressure/liquid_pressure_drive_frozen \
  --frozen-candidate \
  --head 28c7afe3e4d393e153afc4b778fcc11409b6b029 \
  > data/investigations/liquid-pressure-drive-candidate/raw/frozen-final-single-step.json \
  2> data/investigations/liquid-pressure-drive-candidate/raw/frozen-final-single-step.stderr

/private/tmp/balloon-liquid-pressure/liquid_pressure_drive_dynamic \
  --dynamic-candidate \
  --output-dir data/investigations/liquid-pressure-drive-candidate/images \
  --head 28c7afe3e4d393e153afc4b778fcc11409b6b029 \
  > data/investigations/liquid-pressure-drive-candidate/raw/dynamic-donut.json \
  2> data/investigations/liquid-pressure-drive-candidate/raw/dynamic-donut.stderr

python3 data/investigations/liquid-pressure-drive-candidate/scripts/render_svg_png.py \
  data/investigations/liquid-pressure-drive-candidate/images/donut-pressure-drive-outlines.svg \
  data/investigations/liquid-pressure-drive-candidate/images/donut-pressure-drive-outlines.png
```

本批次没有运行产品测试、参考试验、全量测试、排空实验或其他形状，也没有修改`Sources/`、`Tests/`或共享文档。
