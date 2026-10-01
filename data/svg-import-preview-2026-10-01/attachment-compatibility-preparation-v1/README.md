# 实际SVG静态SSF集成候选

本目录交付供Root复核并独立编译的窄长矩形SVG夹具。尚未执行本目录候选的真实Swift导出或完整SSF生成。这里的Python结果只证明原历史CylNeckMap对明确构造的轮廓几何接受，不证明真实Builder、材料初始化、种子API、完整静态SSF或Swift资产读回通过。Root需要执行这些后续步骤。

## 当前候选

`main.swift`直接复制既有`standard-seed-integration-root-v1/root-reviewed-v2/main.swift`，只更改矩形实际SVG尺寸、腰部过渡高度及独立来源标识。宽度为200SVG单位，高度为1013.4149581949955SVG单位，过渡高度为0.08m，仍用12段。无孔矩形按现有面积换算后半宽为0.06m；带孔矩形扣除200SVG平方单位后半宽为0.060029624804912196m。孔的原始四点不变。原有切深仍为10SVG单位，两个区域的原有明确分割策略不变。冻结44点、真实材料初始化、Builder、Exporter及历史数值内核均不改。

无孔和带孔的真实SVG分别保存在`narrow-rectangle.svg`及`narrow-rectangle-with-hole.svg`。夹具仍会导出无孔单区域、带孔单区域、无孔双区域三个种子。矩形足够长以满足原面积归一化，但它是独立工程集成输入，不能作为产品默认形状或普遍支持的证据。

## 原宽矩形失败及更正

既有实际200×50SVG矩形的切口半宽为0.2701219668780007m。过渡高度20mm时，历史内核以`neck_order`拒绝：uJ=21.33952367225559mm，而ramp_top=-23.185779585791945mm，原条件要求uJ<ramp_top。过渡高度200mm时顺序已通过，但原`arc_band_curve`所需最大状态弧长Sigma低于允许下界。根据本目录12段合成轮廓诊断，左侧Sigma约83.939788mm，SB×L约93.129809mm，J约-0.030203。真实种子上的历史拒绝原文为`band_infeasible`，其L=70.19834816699478mm、wJ=7.266958568159537mm、wB=48.119908807147766mm、末端角度52.34323916217047°。本目录focused诊断的L、wJ、wB及角度与这份真实种子错误一致至浮点舍入，但合成诊断仍不能替代实际种子执行。

此前消息里「超出上界」表述错误，已更正为「低于下界」。历史要求SB×L<Sigma<r0×L，等价于0<J<1；不放宽该条件。增长整段Hermite过渡高度不能保证这个局部弧长条件。既有从20mm到1000mm的实际输入派生诊断均拒绝，应完整保留。

## 窄矩形局部几何诊断

`synthetic-focused-diagnostic.json`在12段下记录两份失败和两份正例。无孔窄矩形两侧J约0.03948/0.04135，带孔候选比例两侧J约0.03960/0.04147，满足原历史条件。原相对位置顺序同样满足。所有这些轮廓都标记为合成诊断，没有当作真实种子输入或资产生成结果。

`synthetic-positive-resolution-check.json`记录12、24、36、48、60、96段的诊断。12至60段在本候选局部接受，96段以`level_not_found`拒绝。历史寻找宽度阈值的循环上限为outer.count/3，单侧离散点数增长可能先碰到这个限制。候选仍使用已有12段，不改变内核循环上限。接受范围不可仅用连续曲线形状判断，还依赖实际轮廓点分布。

## 真实后续验证步骤

1. 独立编译本目录`main.swift`及当前真实生产几何、Builder、材料导出源码，记录源码、链接对象和命令摘要。不要运行App、物理时间步、用户设置或存档访问。
2. 从三份实际SVG读取并经过GeometryInput、NeckCutGeometry、StandardNeckBoundary、StandardMeshBuilder及真实静态材料初始化，再经StandardMeshSeedExporter导出。保存SVG、种子字节及manifest，不改种子坐标或材料结果。
3. 对每份种子调用当前`generate_standard_seed`，提供其真实字节SHA、实际sourceID、冻结canonical recipe及显式ResourceLimits。不得添加伪造的D/M/Delta/面积表或放宽历史参数/判据。
4. 留档完整产物及sidecar，检查三状态和新计算值，并用真实BalloonMeshAsset.load读回。结果仅为GeneratedUncertified，不自动成为形状认证或App接入许可。
5. 如任何阶段失败，保存原始错误并维持原阶段边界。带孔或双区域通过不能从无孔单区域通过推导。

## 通用腰部后续方向

本轮按Root决定先验证上述真实输入，不修改生产腰部法则。宽矩形仍由现有法则拒绝，不能宣称已解决。另一个未实现方向是显式两段Hermite：先从固定管顶连接到半宽60mm、轴向高度80mm的中间肩部，保持该段两端竖直切线，再用独立桥段连接到实际切口及其真实切线。两段参数必须成为显式工程recipe，保留原body/cut/holes及冻结44点；该方向尚不是产品默认。

`synthetic-piecewise-shoulder-diagnostic.json`只记录这个未实现方向的局部轮廓实验。对于61mm至400mm切口半宽及总高度120mm至300mm，列出的24例局部CylNeckMap接受。该实验不验证真实Swift边界构造、简单多边形、孔保护、网格、三状态SSF或产品覆盖，也没有修改生产源码。若未来采用，需另建候选代码并完整执行上述真实验证。

## 来源与所有权

来源和本目录候选的字节摘要记录于`artifact-sha256.json`。本代理仅写本目录，不改生产源码、历史数值模块、recipe、Git、App、physics或性能实验。交回后由Root拥有后续复核与真实执行。
