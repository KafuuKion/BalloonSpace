# 269形状参考与压力目标分离：round和treble完整充放气周期

结果：两形状各自从deflated初态运行到f270，均无停止、严格边界交叉或三角翻转。f90正常态到f180最大态，实际压力升至round 31.376N/m、treble 30.620N/m；固定材料截点的上颈root到shoulder折线长分别从38.428增至49.424mm、14.895增至19.189mm，root、25%、50%、75%及shoulder宽度均增长。但是treble实际孔面积从0.000705935增至0.00120428m²，约增长70.59%，未实现用户期望的「环带膨胀挤小孔」。此结果说明本次分离后的原型在指定周期中保持拓扑和上颈长宽增长，不等于形态或产品验收，也不消除268无膜边notes拖拽的回弹问题。

## 来源和唯一模型变更

Kernel.swift从`/private/tmp/balloon-v2-shape-pressure-kernel-2026-09-23`的`489916b0fb07c9f5e63dd1d0ff57d326f81656dc`显式复制，在本隔离分支的`b04abc537032c0d1414c8309693bf2dda0d6376f`提交；未引入来源分支的其他文件。新模式为`.normalAreaAboveNormal`。参考仍由`makeSharedInflationReference()`建立，三角μ均匀，过滤所有`.membrane`和`.neck`距离约束，仅保留原`.knot`跨边。实际调用明确为`.sharedCavity`、`.boundaryIntegratedBarrier`、`.compressionResistant`、`.normalAreaAboveNormal`。原始`X(fill)`的有向三角面积仍作共享面积目标；材料参考由`geometry.materialPositions(from:raw,at:fill,rings:reference.rings,mode:.normalAreaAboveNormal)`给出，用于Kernel形变能和本报告的相对材料Jacobian。不能把归一化后的材料参考面积代替面积目标。静态门记录在`round-static.json`、`treble-static.json`：两形状膜/颈距离数均为0、knot数均为1且约束值不变，三角拓扑、Dm、μ、面积约束、质量及第0三角接触尺度不变。

## 固定协议和重放

资产为当前`Resources/meshes/{round,treble}.balloonmesh`，材料截点复制自268已留档的固定边索引及插值权重`domain-round.json`、`domain-treble.json`。f0 fill0，f1..60线性到0.5，f61..90保持0.5，f91..150线性到1，f151..180保持1，f181..240线性回0，f241..270保持0。零重力、无地面、无固定点、无grab；dt=1/120秒、2substep、Kernel既有8outer预算、原质量及材料参数均未修改。先分别运行f0..3前门并提交`cd94c9813c787b1ec59054d8df7f79a1f1367d4a`，然后分别从初态各运行一次完整f0..270，原始逐帧JSON先提交`7a80bb4`。这些是独立从初态运行，未将3帧状态接续到270帧。任一形状首stop/cross/invert会保留入口状态并停该形状；本次没有触发。

从本隔离worktree根目录重放单条的命令为`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/run-shape-pressure-cycle.sh full round`或将末词改为`treble`。`static`及`prefix`模式同样可选。runner使用`swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate`编译data原型。`analyze-shape-pressure.py`仅从两个已保存的full JSON及同一资产生成`cycle-analysis.json`；`plot-shape-pressure.py`仅从同一JSON生成两张PNG，不调用物理求解。两图各包含f0、30、60、90、120、150、180、240、270九个轮廓，各mesh loop独立闭合，同一世界坐标和全图统一mm比例，无形变配准或逐帧缩放。已实际查看全部18个轮廓面板。`compare-raw-shapes.py`只读取资产normal/max边界和已保存的f90/f180边界，以同一边界顶点索引作最小二乘平移、旋转对齐，不作缩放或非刚体匹配，输出`raw-shape-comparison.json`和`actual-vs-raw-rigid-aligned.png`，图已实际查看。

## 数值和形态

| 形状 | f90实际面积 / 原始目标(m²) | f180实际面积 / 原始目标(m²) | f90→f180压力(N/m) | 上颈root→shoulder(mm) | f90→f180实际孔面积(m²) |
| --- | --- | --- | --- | --- | --- |
| round | 0.073536 / 0.073536 | 0.127946 / 0.129514 | 0.000→31.376 | 38.428→49.424 | 0→0 |
| treble | 0.073164 / 0.073164 | 0.124807 / 0.126338 | 0.000→30.620 | 14.895→19.189 | 0.000705935→0.00120428 |

round的实际root、25%、50%、75%、shoulder宽度(mm)依次为f90的11.531/10.454/14.214/17.974/23.062和f180的17.860/14.058/18.754/23.579/30.514；treble为7.994/9.816/11.873/13.931/15.988和12.216/14.239/16.475/18.712/20.964。结口应单列：round knot 18.188→18.215mm、lip 11.327→9.803mm；treble knot 13.824→13.872mm、lip 12.268→8.911mm。上颈变宽不代表lip也变宽。treble实际孔面积相对正常态增加约70.59%，不能用资产max孔面积百分比替代本轮实际趋势。

f90→f180原始X上颈长度round 38.428→49.790mm、treble 14.895→19.407mm；归一化材料参考上颈长度反而round 38.428→37.517mm、treble 14.895→14.768mm。材料参考宽度本身也变化，例如root round 11.531→14.071mm、treble 7.994→9.828mm，因此实际增宽并非全部可归因于压力；正压、材料参考归一化及仍变化的参考形态共同作用。本实验没有再将这些贡献分别关掉。图上round正常和最大态呈水滴形，treble可辨认外形且孔持续存在，但孔持续存在并非用户期望的缩孔验收；f240有回程过冲，f270轮廓接近初态。

刚体对齐核对显示：round f90实际边界与资产raw normal的顶点RMS差约0.000000000000103mm，说明正常态的水滴形已在raw资产参考中，而非本轮动力学将圆形变成水滴；round f180相对raw max的RMS差1.363mm、最大点差3.052mm。treble f90相对raw normal的RMS差0.000046mm，f180相对raw max的RMS差1.392mm、最大点差6.091mm。此处RMS只对同索引边界点做平移和旋转拟合，大小差保留。raw normal与raw max本身在不缩放刚体对齐下RMS差round 53.620mm、treble 50.281mm，表明尺寸显著变化。

解析对照仅用于分离机制：均匀各向同性面材料`U=μA0[0.5(||F||²-2)-logJ]`在`F=λI`时，面一阶Piola应力加共享面积压力为`P=[μ(λ-1/λ)-pλ]I`。忽略knot力的均匀缩放平衡给出`p=μ(1-1/λ²)`，其中`λ²=A_actual(f180)/A_actual(f90)`。round的`λ²=1.739901`，预测31.3638N/m、实测31.3760N/m，差0.01225N/m；treble的`λ²=1.705856`，预测30.5954N/m、实测30.6196N/m，差0.02421N/m。treble raw max孔面积为0.001218373m²，f180实际净面积与raw max净面积比0.987882，`H_actual/(H_raw×A_actual/A_raw)=1.000559`。孔增大与raw max孔的近比例缩放一致，说明当前均匀面材料与净面积压力不会自行让该孔缩小；这不是新门槛，也不能据此判定孔观感已验收。因保留knot及非均匀局部细节，预测与实测不要求完全一致。

整个周期round/treble的最小相对材料J分别0.9843/0.9243，最小非相邻边间隙0.2722/0.2447mm，严格交叉与翻转均为0，停止原因为初态、completed或converged。最大单帧顶点位移在两形状f211，分别6.072/6.304mm；最大边界速度分别round 0.145m/s(f240)、treble 0.535m/s(f212)。f180保持末端边界RMS速度分别约0.00000109/0.000367m/s；f270分别约0.000000550/0.000256m/s。f0到f270所有材料点的直接RMS位置差round 0.024mm、treble 0.113mm，未作刚体配准。保持时长下的末帧读数不等同静态平衡证明。

本机为macOS 26.5.1、arm64、Apple Swift 6.3.3。使用`/usr/bin/time -p`观察每条full命令含重新编译的墙钟约13.77秒(round)、14.19秒(treble)；逐帧Kernel elapsed求和分别1.428秒、2.456秒。并行系统负载未隔离或记录。这些只是`swiftc -O`数据原型的本机成本，不能冒称App帧耗时。

## main归档与来源固定

本目录及上一级原始driver从提交`221a969f8fa7f7a6c2977391ef78c1121017e4ff`按路径归档。归档runner现在从提交`489916b0fb07c9f5e63dd1d0ff57d326f81656dc`提取本次data Kernel到临时目录，避免误用后续269版本；未固定的来源runner保存在`historical-source/`。对照显示周期提交中Kernel、Probe、适配器和round/treble资产与所记录模型来源一致。原始JSON记录的运行提交仍是`cd94c9813c787b1ec59054d8df7f79a1f1367d4a`。归档只保存已完成结果，没有重跑动态。


## Raw normal/max资产来源

round/treble资产来源与几何比例核对见相邻`raw-keyframe-provenance-2026-09-23/README.md`。normal直接来自SVG轮廓与气嘴plan，max由旧SoftBalloon生成，旧单腔形状匹配参考簇随面积整体缩放。treble raw max孔面积与normal之比1.725900，净面积之比1.726782；孔环单独最佳等比缩放RMS差0.00319mm。该机制与数据相关，但没有消融，不称唯一因果或已修复。
