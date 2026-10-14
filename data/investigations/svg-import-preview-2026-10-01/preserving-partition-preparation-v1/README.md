# 保留原始边界点的自动分区候选v1

来源基准由父代理提供：HEAD67840e1。源文件内容摘要见SOURCE_SHA256.txt。此实现已按父代理授权集成并通过4路Release编译、9路94项测试，未接产品默认值，未改材料、SSF算法或物理。首次环形非法气嘴位置红例已保留，修正后的完整证据见integration-release-v16b-automatic-region。深入审查与修复记录见review.md。

## 交接文件

- candidates/PreservingPartitioner.swift：已加入Sources/BalloonMeshKit。独立公开入口，旧Partitioner.swift与Resampler.swift完全不改。
- candidates/CustomShapeAutomaticRegionPreparation.swift：已加入Sources/BalloonSpace。消费真实CustomShapeStandardNeckBoundary语义，恢复来源校验并要求44个冻结点唯一，最终调用真实CustomShapeStandardMeshBuilder。
- candidates/CustomShapeStandardMeshBuilder.diff：已应用到现有Builder。候选完整文件只用于审查，不覆盖父代理同期改动。
- tests/CustomShapeAutomaticRegionPreparationTests.swift：已加入现有BalloonSpaceTests。真实SVG导入、实际裁剪、标准颈边界、自动分区、Builder账本与真实约束三角化一起检验。实际执行记录保留94项完整通过及首次红例，失败不会计为通过。
- scripts/prepare_candidates.py与helpers.swift.txt：复制受控核心并生成候选与精确diff的过程记录。输入来源被修改后不要直接重新生成，以免覆盖父代理审查修正。

## 输入和ID

气嘴必须是实际角色leftRoot→leftKnot→leftLip→rightLip→rightKnot→rightRoot形成的连续6点路径；反向边界只反转路径次序。合法循环转位以路径第4点为临时0点，因此旧核心中的[n-3,n-2,n-1,0,1,2]是验证后的临时索引，不是对原始编号或round参考编号的猜测。主体、孔环、44个冻结参考点、生成腰段都只变索引和绕向，坐标不变。每个点有完整双向ID映射，App适配器把区域ID还原为boundary原ID后交给Builder，再由Builder既有BoundaryMap追溯真实原始来源。

喉道侧以显式路径ID数组传递，避免原ID的0点把一条连续侧割裂成错误ClosedRange。Builder新增字段默认为空字典；既有显式范围路径保留原逻辑。自动路径映射到Builder规范环后仍必须成为连续合法ClosedRange，否则拒绝。气嘴侧仍由Builder的真实角色生成。

## 自动分区行为

复用旧分区的内向弦、块与弧的并查集、腔及喉道构造。喉道检测另用米制邻域、边长度加权宽度诊断与显式每侧最少膜边数，避免沿用重采样点数窗口。宽度平滑只改诊断标量，不改边界坐标。44点标准附件、生成腰段及真实bodyJoin仅依据VertexSource与角色排除喉道判定；主体仍自动参与。未配对的真实窄段明确拒绝，不把它们静默合并成单腔。旧末端小腔合并分支未复制，保留实际腔和喉道，避免猜连续末端块。

团块的孔采用可见桥：线段中点在对应腔与材料内，且与所有膜边及已存在的区域边无非端点相交或重叠。一个孔完整按原孔绕向接入一个实际腔，桥正反走两遍。多个孔可按此方式逐孔接入，包括连接既有孔边界的合法桥。

环形度按非附件边界的局部弧长度加权统计内向弦是否命中孔，不按采样点数量投票。真实单孔环形按调用者指定扇区数分割，每个扇区必须是完整连续弧，保留全部孔点和主体点。多孔环形、扇区无点、一个扇区出现多段非连续弧均明确拒绝，不复制旧代码「只看第一孔」的静默缺口。最终正面积、每条膜边唯一归属、每条区域共享边方向相反、真实邻腔关系、孔桥/区域弦无相交、净面积闭合，以及三角化的全部约束、平面性、净面积与权重重建，都由现有Builder检验。只有这些真实检查通过才返回标准mesh准备结果。

## 显式参数与资源

所有分区参数都由调用者提供：区域与气嘴预拉伸比、窄段比例、侧膜边数、米制峰值窗口、米制诊断平滑半径、环形度阈值、扇区数、几何容差，以及顶点、平方比较、区域、区域边与孔桥可见性检查上限。分区预拉伸比必须与显式材料参数一致。没有产品默认。

点数与平方工作量在构造映射前检查；边数采用4倍总点数的保守预限流。喉道数量在创建块和腔前限流。孔桥边谓词使用确定性检查计数，耗尽时拒绝整次准备，不保留提前发现的桥作为部分成功。Builder继续执行既有三角化与稠密权重等资源限流。上限是工作代理和分配预算，不是墙钟时间或实机性能验收。

## 实际验证

8个新增测试方法与既有86项共94项通过。真实双绕向与3种腰段密度、实际小孔可见桥及限流、真实非对称双团块的自动多腔/喉道、真实单孔环形4扇区、错误连续性路径和低点数限流，以及public NaN/Infinity/极大有限坐标、超大扇区数量、嵌套/重复/越界孔、实际双孔团块均按原断言通过。多腔及环形没有使用人工区域覆盖。首轮v16a的环形fixture基点位于SVG190边界之外的200处，在真实GeometryInput阶段报baseOffOuterBoundary；v16b只把基点改为实际190/200=0.95，没有改几何门。

输入对照覆盖v15b的348个文件，唯一旧输入改动为CustomShapeStandardMeshBuilder.swift，新增严格为2个Sources与1个Tests；既有Partitioner.swift及Resampler.swift的SHA未变。新入口的单位切线与米制射线诊断不是旧算法位等价，旧调用未接入新入口。
