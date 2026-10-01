# 保留真实标准颈边界的语义网格准备候选

日期：2026-10-01。基线HEAD：5cd6526f3c6ebf2a5c3d6c4e4a028e88f60c6192。最高状态为standardMeshPrepared，表示已准备标准几何、显式区域合同、材料字段与内部网格；不是完整三态资产、SSF输入或认证结果。本目录由Sol准备，Root接手审查、编译及执行。所有Swift测试尚未执行。静态来源核对结果见static-audit.json。

## 文件与入口

candidate/CustomShapeStandardMeshBuilder.swift提供prepare(boundary:regions:material:triangulation:accuracy:limits:)。输入是真实CustomShapeStandardNeckBoundary、显式区域工程合同、全部材料/误差/资源参数。没有产品默认参数。候选须与现有边界模块同处BalloonSpace，以调用公开BalloonMeshKit并避免MeshKit反向依赖BalloonSpace。candidate/CustomShapeStandardMeshBuilderTests.swift准备12项实际Swift测试，Root可复制到隔离构建目录后统一编译执行，不应改已有生产源迎合测试。scripts/static_audit.py只读核对来源/候选SHA及禁止入口，未调用Swift、生成器、认证器或App。

该入口不是任意SVG自动分区。RegionSpecification仅是下一阶段本地分区器的工程合同，不是产品让用户手工配置区域的方案。空区域、缺材料、区域未覆盖环边、邻接不一致和空内部网格均拒绝。自动识别团块腔、扇区和喉道的保点分区器尚未实现，本项可本地独立完成，不依赖外部性能或Notes候选。

## 保点、方向和ID

先用输入cut与recipe重新prepare真实边界并要求完全相等。构造只反转/循环平移顶点顺序，不重采样、不平滑、不移动点，保护44个真实参考气嘴/收口/管点、主体和孔。outer规范为CCW、holes规范为CW；outer从实际leftBodyJoin开始，hole从其原localID0开始。输出oldToNew/newToOld为完整双向一对一映射，原ID空间是outer后连续拼接原holes；edges逐条记原起点ID、新起点ID和是否反向。结合Prepared.boundary.vertexSources/edgeSources/holeOriginalVertexIndices/holeOriginalEdgeIndices即可追溯源SVG边及插值比例。已移除cut cap不属于这个保点网格，不用编号映射假装重新保留。

roleIDs从全部12个真实mark生成；frozenStandardIDs把真实参考原ID映射到新网格ID并要求恰有44个唯一项。气嘴六点路径只由真实root/knot/lip角色得到，验证沿规范outer连续；若反向则整条反向，不按[n-1,0]猜唇。气嘴throat首末点是真实root，两段sideRanges是root→knot→lip的膜侧，唇间边不当作侧边。实际root不是主体cut endpoint。依据：Sources/BalloonSpace/CustomShapeStandardNeckBoundary.swift:181-206,219-227。旧Partitioner会重采样、定向后固定赋6点角色，不能作为无损入口：Sources/BalloonMeshKit/Partitioner.swift:84-107。

## 区域与内部网格校验

caller提供旧ID空间的真实chambers、非气嘴throats及nozzleNeighbor；候选映射并统一正面积，生成真实nozzle throat及材料字段。区域路径支持旧「钥匙孔」孔桥正反抵消，不能单纯把hole追加到腔尾。依据：Sources/BalloonMeshKit/Partitioner.swift:240-284。每条外/孔膜边必须恰好被一个区域按材料侧方向覆盖；区域内部弦必须由两个不同区域反向共享；同区域孔桥先消掉。所有区域正面积、区域总面积等于outer加负hole面积，共享弦生成的邻接必须匹配显式邻接。区域边不能交叉、非邻端不能接触，共端边不能继续重叠。非气嘴sideRanges跨规范起点时明确拒绝，避免扩大成覆盖无关顶点的区间。

调用公开Triangulator.build复用现有约束三角化、MVC、UV与边界距离。之后校验非空内部点/三角、全部有限、三角正面积及唯一性、所有实际outer/hole约束边、每条内部三角边恰好双向各一次、整网格平面边不能交叉/接触/重叠、边界与内部点不得近重合、净面积完整覆盖。材料内质心只是附加检查，不能单独证明没跨孔。所有hole边进入同一边账本及平面交叉检查。MVC允许真实带符号多环权重，但要求索引唯一合法、和接近1、重构位置接近真实standard内部点；不强制所有权重非负。依据：Sources/BalloonMeshKit/Triangulator.swift:154-182,186-257。测试含「质心位于材料内但三角跨孔」拒绝例、缺约束、重复/反向三角、坏MVC、空网格。

## 资源边界

所有上限由caller显式提供，均为正整数。真实cut重建前检查总boundary和boundary²预算，区域复制前检查region数/路径及邻接字段条目。Triangulator调用前用其真实h=平均边长×spacing、hy=h×0.866估算整个bounding box六角格扫描数，而不是仅统计最后保留点。每步加法考虑ulp舍入，h和hy必须大于坐标量级ulp的8倍，计数以h-ulp和hy-ulp作保守步进下界，拒绝浮点停滞、非有限、转换溢出、太小spacing、超限格点及四次谓词算术范围。

候选同时约束boundary+全部候选格点的总点上界、其平方、2×总点的平面三角上界、候选格点×boundary的dense MVC格数。recover有200轮，每轮遍历三角与3条边并在线性扫描中寻找对面三角：Sources/BalloonMeshKit/Triangulator.swift:117-149。使用boundary×201×12×(2×总点)²恢复扫描proxy，并在执行前拒绝超过预算。region边、输出三角边及所有实际点的两两检查，各自先检查平方预算再遍历。所有整数和/积用上限减法/除法检查，不先乘到溢出。

限制：现有Triangulator没有可注入的逐步硬计数/取消钩子。2×总点采用平面Delaunay三角上界，恢复扫描proxy是保守工程估算，不是精确指令数、内存峰值或墙钟保证；浮点谓词也不是精确几何谓词。后置检查会拒绝退化/不平面输出，但不能在旧算法内部直接中止异常中间状态。若Root要求连异常中间状态也有绝对硬上限，须后续本地移植一个有内部计数的受控Triangulator副本或增加独立安全入口；本候选不能宣称已完成该项。没有性能算法探索或benchmark。

## 后续真实StandardMeshSeed接口分拆

当前standardSSFInputBytes()始终抛incompleteDerivedFields。不写.balloonmesh，不复制三态模板、不填零Delta、不造65个面积常数，也不用成品重命名normal。

| 字段 | 实际来源与依赖 | 本地下一步 |
|---|---|---|
| standard、loops、nozzle与root、triangles、MVC、lambdaMax/chamber lambda | NormalInput读取scripts/ssf_standard/ssf_generator_rn3.py:217-242；Xn由standard与MVC实际重构。 | stage已构造这些字段；实际编译/运行及跨孔正例仍待Root检查。 |
| D、M、Delta | 同文件:1152-1172真实CylNeckMap、SourceFlow积分及颈位移得到，旧D/M/Delta不是计算输入。 | 本地可独立新增seed入口，保持原计算函数，不需要外部性能/Notes候选。当前未实现或执行。 |
| chambers/throats的name/vertexIDs | 同文件:1177-1183传给真实build_area_tables。 | stage显式合同已有；保点自动分区尚待本地实现。 |
| areaTables的regionName顺序 | 同文件:1190只读取旧表的regionName顺序，不读取旧65个数值；真实新65值来自:1183。 | seed应单独保存regionOrder，由真实生成结果序列化表。旧wrapper不能用伪值凑输入。 |
| compiled rest | 同文件:1119-1136保留真实六点nozzle内部5条边的旧compiled rest，其余边由真实D更新；并用全量compiled rest计算诊断ratio。 | 必须先得到真实材料标定后的全量compiled rest。不能把所有边改成D长度，不能按nozzleLambdaStd=1.15直接计算保留边。 |
| material一致性 | 同文件:144-149固定LSTD/LMAX，NormalInput:240-242仅报告；scripts/ssf_standard/api.py:140主动拒绝不匹配。 | Prepared可表达显式工程材料，后续SSF seed必须另拒绝不匹配固定LSTD/LMAX；不是自动接受所有材料。 |

compiled rest真实旧入口链：Sources/BalloonMeshKit/MeshPipeline.swift:20-23调用KeyframeGenerator.makeBalloon并取restEdgeLengths；Sources/BalloonMeshKit/KeyframeGenerator.swift:44-50先构造SoftBalloon，再构造GasNetwork。Sources/BalloonCore/MeshAsset.swift:253-299设置真实Region的材料/气嘴逐边增厚；Sources/BalloonCore/SoftBalloon.swift:253-289先按区域lambda生成膜边rest；Sources/BalloonCore/GasNetwork.swift:269-332按邻腔压差/厚度/膜长进行材料标定，其中:323-331重算nozzle.lambdaStd并调用Sources/BalloonCore/SoftBalloon.swift:407-414更新真实nozzle rest。团块腔多腔标定在GasNetwork.swift:274-286，管状/非气嘴厚度在:288-321。候选显式给lambdaStdExplicit，不代表气嘴标定被取消。

这段标定是本地可独立提取的静态材料计算，但依赖真实Region.geometry、LatexLaw和lambdaAtStandardPressure，不能仅凭边长或metadata.lambda猜测。准确二级入口：Sources/BalloonCore/Region.swift中的membranePressure(atLambda:law:)与lambdaAtStandardPressure(_:membraneLengthStd:law:)。本轮未调用SoftBalloon/GasNetwork或重写其算法。KeyframeGenerator.generateMax会进行旧物理积分：Sources/BalloonMeshKit/KeyframeGenerator.swift:65-92；不能作为静态seed构造桥。历史完整normal临时文件依然缺失，本轮不声称golden复现。

上述自动保点分区、静态材料标定提取、seed→真实SSF接口均是本地未完成事项，未发现它们确实依赖外部性能/Notes合并。动态目录、存档、App接线及局部物理认证属于后续集成边界，最高状态与本轮范围不能替代那些验收。

## 待实际检查

Root需在隔离构建中检验Swift语法/目标可见性及12项测试，特别是现有Triangulator是否能恢复保留44点颈部的所有约束边、多个/小孔情况和近共线输出拒绝行为。测试中的材料/spacing/transition/limits是明确工程输入，不是产品默认或物理认证。静态检查通过只证明当前冻结源码/候选摘要及可审查结构，不能标成测试通过。source-manifest.json记录基线、全部实际读取来源SHA、候选SHA/大小与权限范围。
