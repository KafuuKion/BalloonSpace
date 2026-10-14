# 自定义SVG坐标输入准备候选

日期：2026-10-01。本目录仅准备一份生产组件候选和一份测试候选，没有接入Sources/Tests/Package.swift，没有生成mesh、认证、注册或开放使用，没有运行App、物理或性能。Root在本轮明确允许继续，并定下以下尺寸口径；这是Root实施定案，不改写为用户已明确确认的新尺寸口径。

Root定案：净材料面积为同一SVG Reader解析的主体外环面积减孔面积，在颈部替换或新增前量取，严格正值。目标为12英寸圆面积π×0.1524²m²。原点为同一解析主体外环的bounds中心，单球倍率留运行时。sizePolicyRevision为custom-svg-net-area-12in-body-bounds-center-v1-root-2026-10-01。

## 交付内容

- CustomShapeGeometryInput.swift：唯一新增生产候选。prepare接收CustomShapeID、原SVG bytes、expectedSourceSHA256及CustomShapeImportOptions，返回不可注册的坐标准备值。
- CustomShapeGeometryInputTests.swift：12个必要测试方法，使用@testable import BalloonSpace及BalloonCore。只在Root审查并放入正式目标后编译运行，本目录不是新Package。
- source-hashes.json：输入依赖、候选源码与测试的逐文件SHA-256、尺寸决定来源、语法检查状态及完整方法清单。


## 转换合同

先验证真正SHA-256，再重新调用SVGOutlineReader.read(data:)。保存frame或basis与本次解析结果不一致时拒绝，自动模式没有保存frame时只采用本次解析frame，requestedOptions保持原样。options重新validate，避免解码绕过初始化校验。

源outer/holes来自Reader preview，已应用SVG组及元素变换，x向右、y向下。每点转米为((x-originX)×scale,-(y-originY)×scale)。scale为sqrt(π×0.1524²/bodyAreaPx)，不截断正面积，不使用max(area,1e-9)。真实比例、源净面积、目标面积、原点、body bounds、精确frame与尺寸版本都写入conversionRecipe。

手选点先还原为(minX+width×px,minY+height×py)，再转米。手选方向先变为(width×dx,-height×dy)，再用hypot严格单位化；不使用Vector2.normalized的微小长度回退，不把非方形frame里的向量直接翻y。方向端点可在frame外，只保存base的范围约束，不新增方向端点边界限制。

自动标准模式仅返回同一Reader的真实位置及方向建议，字段名为suggestion；没有切口、向外认证或气嘴连接判断。用户气嘴模式返回request，不贴到边界。保留原颈区逐点转换并保留原requested选择，仅验证有限点及正的有限区域面积，不判断简单区域、颈部类别、侧翼、腰或是否能生成。

几何、frame、origin、比例、方向、变换中间结果、最终点、outer/holes及region面积都要求有限且适用值严格为正。有限输入的乘法溢出也拒绝。netArea和regionArea检查是坐标输入的数值有效性检查，不是三态或颈部认证。neckLengthMultiplier0.6/1/1.5仅进入请求与配方，不改outer、holes或选择几何。输出stage只有coordinatesPrepared，没有generated/passed/eligible状态，类型不提供Store注册或物理入口。

## 有意义测试及可识别错误

|方法|独立期望和能识别的错误|
|---|---|
|testNonSquareFrameDirectionUsesActualSVGAngle|200×50frame内相同归一化位移应得(4,-1)/sqrt(17)，可识别只翻y的45°错误|
|testNonzeroViewBoxUsesBodyBoundsCenterRatherThanViewportCenter|非零viewBox原点及明显不同的主体bounds中心，独立给出源点/原点/米制位置|
|testResolvedDrawingBoundsFrameIncludesDecorationButBodyOriginDoesNot|无viewBox时预览包含远端小装饰，但主体原点和净面积不能含装饰|
|testGroupScaleRotateIsAppliedOnceBeforeMeterConversion|独立仿射式(40-3y,70+2x)，可识别未应用、重复应用或错误顺序|
|testPreviewRefitsAndJSONRestorationDoNotChangePreparedInput|宽窄布局及编码恢复不影响真实请求、id、source或最终坐标|
|testSourceSHARejectsChangedBytesEvenWithIdenticalParsedGeometry|仅添加换行也必须拒绝旧来源摘要，不靠几何相同放行|
|testSavedFrameOrBasisDriftIsRejectedForManualAndAutomaticRequests|frame位置、精确尺寸、basis分别变动，自动已有frame也不得静默换用新frame|
|testHoleIsPreservedAndScaleUsesNetMaterialBeforeAnyNeckInsertion|8000外面积减400孔面积，目标净面积及孔面积有独立解析数学期望|
|testAutomaticWithoutSavedFrameUsesReaderSuggestionOnly|三角形唯一最低点与独立bounds中心，验证默认建议且仍只有coordinatesPrepared|
|testNeckMultiplierIsRecordedWithoutChangingAnyPreparedGeometry|0.6/1/1.5的outer、holes、selection、scale相同，倍率仅记录|
|testPreservedRegionIsConvertedAndRetainsItsRequestedSelection|用户三点区的独立米制坐标、原选择及准备状态，不冒充有效颈区|
|testNonFiniteDecodedOptionsAndFiniteIntermediateOverflowAreRejected|解码NaN/Infinity、有限方向乘frame溢出、有限region点的面积溢出、严格正但极小面积比例溢出、零面积均拒绝|

测试的数值期望来自简单矩形、三角和复合路径面积或仿射式，不复制候选私有方法。坐标assert采用1e-12量级浮点容差；无改变任何物理门。变换、来源和region失败测试保留失败身份，不能用于宣布认证通过。合成fixture仅为坐标测试输入，不保存shape或生成资产。

## 当前验证与Root接入计划

最终源码与测试已执行xcrun swiftc -frontend -parse，exit0、stdout/stderr为空。只确认Swift语法可解析，没有类型检查、编译链接或测试结果；不能称可编译验证已通过。命令、时间、源SHA及状态记入source-hashes.json。Root按统一4路编译、9路运行调度接入后的12方法及既有50项独立检查，不运行物理或性能。

审查重点：类型可见性、当前target依赖、同源Reader/CustomShapeModel/CustomShapeDigest版本、方向反变换、body原点及面积策略、finite错误路径，以及通过新增文件即可接入现有Package目录。候选没有修改App UI或草稿Store，未将配方持久化接线，也不修改后续generation/certification recipe。上述后续工作继续等待独立任务。

全部文件完成后归还Root所有权；无Git提交，无压缩，无删除或对既有文件修改。
