# Frozen round-final neck attachment reference audit

日期：2026-10-01。只读几何审计，基线HEAD `084f36bf6c528f1c9f71ec9dce808d293faf30bc`。本目录记录冻结round-final的可复算事实，给后续任意SVG切口研究提供边界。没有生成新颈、没有认证任何新形状，也没有运行求解器或性能探索。

## 输入与复算

唯一数值输入为`data/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/references/round-final/round.balloonmesh`（SHA-256 `719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3`）和同目录`round.ssf.json`（SHA-256 `7abfa2975eef268fd317e91580cb5c6f454977f1d0c63e2d4cddcb83d5f72255`）。精确复算程序是本目录`audit_reference.py`，只用Python标准库读取JSON和计算欧氏距离；完整逐点坐标、宽度、各行相对唇中点位置及三态局部框架在`measurements.json`。重跑方式：从仓库根目录执行`python3 data/svg-import-preview-2026-10-01/neck-attachment-reference-audit-v1/audit_reference.py`。程序不导入生成器、不改写输入，只覆盖本目录的测量JSON。

## 几何定义及实测

网格元数据定义166个轮廓点，单位米；`nozzle.lips=[165,0]`，`nozzle.knot=[164,1]`，nozzle顶点集是`[163,164,165,0,1,2]`，外向轴是`[0,-1]`。轮廓链以第k行的点对`(k,165-k)`定义，行0是气嘴口唇点对，行3是结扎块/收腰点对，行4..17是本round配置的重建收口段，`k_e=17`，行17..22为恒宽管段，tube top row 22，肩部带顶row 48（row 47/48之间为既有标记），行48之后才继续主体。这里的“行”是这份166点round轮廓的编码索引，不是通用SVG索引。

`neckchain.py:161-166`给出的frame在最后一行点对建立：原点是点对中点，`u`沿side B到side A，`v`为左法线并被定义成toward the body。由三个冻结状态逐点坐标重算，`u≈(+1,0)`且`v≈(0,+1)`，唇点相对row82主体侧中点的`v`投影为负，核实`v`朝主体；出口朝唇的外向向量因此与`v`相反。这个frame是最后一行82/83定义的局部颈链frame，不能误读为从唇朝主体的几何行进方向；轮廓行号实际从唇向主体增加。

下面是基于每行点对的欧氏宽度，以及该行中点到两唇中点的距离（mm）。原始全精度见JSON。

| 状态 | row 0唇宽 | row 3结扎/收腰宽 | row 17收口末宽 | row 22管顶宽 | row 48肩带顶宽 | row 48距唇中点 |
|---|---:|---:|---:|---:|---:|---:|
| deflated | 3.835 | 6.820 | 12.609 | 12.609 | 22.944 | 45.303 |
| standard | 3.914 | 7.523 | 14.500 | 14.501 | 99.903 | 84.006 |
| max | 5.140 | 9.881 | 72.144 | 72.145 | 131.212 | 171.269 |

round-final sidecar保留历史声明`candidate.shoulderLength_mm=169.9936419495977`、目标170.0mm。该字段不能直接等同于当前mesh的row48量度：Root独立测得max两唇中点到row48中点171.26855048930693mm、结扎两点中点到row48中点171.24328500377715mm，均与声明字段不同。字段对应的确切旧生成阶段和肩部位置本轮未追溯，不能混合这些原点或精确量度。源注释保留「结扎到shoulder的17cm在最终0.99缩放前保持」这一历史描述，但它不是本轮对当前mesh纯管长的证明。尤其max态中row17至22已经从50.687mm走到75.042mm，而肩带顶row48在171.269mm，剩余约96mm并非直管。标准态肩带顶位置只有84.006mm，三态纵向形状本身也不共享刚性一致的平移模板。

接入口径没有由这些数据给出。可观察的冻结口唇宽约3.8/3.9/5.1mm，row17的三态宽却为12.6/14.5/72.1mm，row3为6.8/7.5/9.9mm；这些是模型的配对点宽度，不构成任何新形状的指定接入口宽。未来切口必须在原SVG局部轮廓、孔与材料/索引方案约束下确定真实边界交线和对接条件。当前证据不足以要求所有形状强制采用round的固定normal宽度，也不足以支持把冻结waist直接刚体套到任意body；安全的实现边界是以目标body局部边界重建/验证接入过渡（包括waist宽度），并验证三态对应关系。此句是由几何和接口约束作出的工程结论，不是已实现或认证的功能。孔、材料映射和索引依赖仍待外部方案。

## 能泛化到哪里

可重用的是明确的几何变换定义和逐点求局部frame的方法。`CustomShapeGeometryInput.swift:8-19, 22-30, 49-76, 80-100`只准备坐标：净面积、主体bounds中心、SVG y-down到米制y-up、用户点/方向转换；注释明说suggestion不代表已识别颈或连通性/外向认证。`CustomShapeImportPreviewModel.swift:64-121`的session只保留automatic/nozzle/region三种选择及0.6..1.5 neckLengthMultiplier。`CustomShapeModel.swift:22-75, 131-144`将输入坐标、选项、生成状态和认证状态分开保存。这些接口没有规定颈口具体切割宽度、孔保护、局部材料映射或三态mesh构造。

冻结参考的轮廓顺序、166点、83对行、六个嘴部索引、row3 waist、k_e=17、row22 tube top、row48 band top、round v3.2的80°/q=1.2及其max重建，均是round资产特定前提。`neckchain.py:1-20, 30-39, 138-166`虽描述模块可接受不同ShapeSpec，但同时要求不同形状的landmarks、自由主体顶点和各状态关键帧；round复现声明仅对round spec成立。`closing_v32.py:5-16, 28-33, 54-72, 106-116`将重建限制于这套行号并围绕结扎点做0.99整体缩放。因此可以对一个已经匹配拓扑和接入边界的整体应用刚体变换；对任意body直接刚体旋转/平移整份round mesh并不能令主体边界、孔洞与颈肩接口自动吻合。后一判断是几何推论；本轮没有对任意body样例做数值测试。

## 可核实源码位置

- `scripts/ssf_reference/neckchain.py:1-20,30-39,138-166`：链、行索引约定、round参数与row-frame定义。
- `scripts/ssf_reference/closing_v32.py:5-19,28-33,54-72,106-116`：round闭合重建范围、17cm文字说明及0.99缩放。
- `scripts/ssf_reference/ncasset.py:1-8,35-53`：v3.2输出、sidecar/面积表处理。
- `Sources/BalloonSpace/CustomShapeGeometryInput.swift:8-19,22-30,49-76,80-100`：坐标准备和当前三态选择转换。
- `Sources/BalloonSpace/CustomShapeImportPreviewModel.swift:64-121`：真实preview session行为。
- `Sources/BalloonSpace/CustomShapeModel.swift:22-75,131-144`：schema模型、倍率口径和记录状态。
- `scripts/ssf_reference/README.md`及交接`docs/handoff/svg-static-round-reference-port-2026-10-01.md`：冻结包范围及禁止泛化的边界。

本轮是reference几何审计，不生成新颈，不生成或重命名SSF，不认证任何候选，不改现有代码/测试/状态/Git，不跑历史main、App、benchmark或求解器，不安装、不联网。孔、材料及索引依赖待外部方案。

Root补充：独立读回为../neck-cut-geometry-root-v1/root-reference-readback.json。上述措辞修正只区别距离方向、声明字段与当前mesh量度；原测量JSON、计算脚本、输入和源码未改。没有为了与历史字段对齐而修改资产。
