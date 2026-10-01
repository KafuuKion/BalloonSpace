# SVG颈框架与切口首版实施约定

日期：2026-10-01，基线084f36bf6c528f1c9f71ec9dce808d293faf30bc。Root自主选择下列保守几何策略，属于尚未接产品的实现约定，不是用户新物理决策或认证阈值。当前只准备候选，尚未编译或执行。

接受既有CustomShapeGeometryInput后重新prepare原bytes/options，逐字段核对完整输入，不接受修改后loops/selection或过期frame。沿气嘴向外轴退入cutDepthMeters作横向截线；只接受2个严格穿越交点和唯一连续外侧cap，顶点相切/重合边、多交点或复杂自交保守拒绝，不删除轮廓点来获得有效结果。完整输出剩余环、removed cap、原边/顶点索引及原holes。

深度与边界容差均显式传入，不能由隐藏默认代替。候选拟限制容差不超过depth/16及主体短边跨度/1024，depth小于轴向body跨度。容差内允许唯一边界投影，但保存request、applied anchor和投影距离，不覆盖原选择或静默换位。向内/切向、孔边、深内部或留白点拒绝。只是Reader建议验证，建议无效时不暗改手选请求；未来自动候选搜索另做。

所有环需简单闭合且孔严格在主体内、互不相碰；孔不得触及截线或落入cap，输出孔逐点不变。旧PolygonMath.segmentsIntersect把共端点/共线当不相交，不能用这个物理合同冒充几何有效性。Vector2.normalized的小向量fallback不得暗改方向。

为避免Reader最多200,000点进入O(n²)几何检查，先限制外环加holes总点数<=4096；超限明确拒绝，不简化、丢孔或放宽其他门。上限为Root首版资源约定，不证明性能或物理行为。

preserveSVGNeck尚需原颈识别，本轮明确needsRecognition并保留原selection，不伪造标准回退。neckLengthMultiplier仅记录，不拉伸。成功只cutPrepared，不生成颈部mesh/SSF、不改变Bundle pending、不注册、不改Physics/Notes/性能，最新App仍build22。

Root统一4路Release构建后9路运行新增切口测试及既有坐标/Reader相关检查；既有其他86项输入无变则复用，不反复全测。代理不自行目标构建或App测试，Luna只读参考模板接口。原版与候选SHA、实际command/开始结束/退出/日志/全部测试清单及输入前后摘要必须留档。测试结果不替代人工产品或真实局部物理验收。

Root在候选审查中发现v1横轴(axis.y,-axis.x)与inward=-axis组成det=-1，不能作为标准参考颈的刚体旋转坐标。v1保留，修订v2采用right=(-axis.y,axis.x)，与inward组成det=+1；default outward向下时right沿+x。将独立验证方向及行列式，不靠镜像缩放接入。

参考读回另列唇、结扎两种原点到row48的实际距离；sidecar声明、旧源注释与当前mesh量度分开，不把「唇/结扎」写成同一精确原点。原始字段、原件和测量脚本保留，当前实际数据见root-reference-readback.json。

2026-10-01执行完成：revision-v2两个新文件已接入源码，4路Release编译/9路48项真实XCTest全部通过，所有既有输入与执行前后SHA无漂移。原始候选准备阶段描述保留，当前结果以results.md和root-validation-readback.json为准。尚未接产品caller或生成颈/SSF，不改变pending状态。
