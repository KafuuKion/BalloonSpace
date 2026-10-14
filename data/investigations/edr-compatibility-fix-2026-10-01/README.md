# EDR编码色彩链的元数据修正

2026-10-01用户反馈：启用EDR后气球不再变暗，高光似乎仍未超过paper white。仅确认基色变暗的观察已消失，不认定完整EDR验收通过，也不把目测「似乎」写成光度测量。按用户要求暂停后续EDR排查和改动；本轮邀请对应build19，但用户未另报实际测试版本。原始反馈见user-observation-2026-10-01.json。

日期：2026-10-01。此候选只移除透明Metal层上不匹配的HDR10色调映射元数据，保留现有extendedSRGB、rgba16Float、shader高光、alpha、增益和SDR默认工厂。没有按本机亮度做参数校准。最终屏幕亮度和高光是否超过paper white尚待实机验收，不能把合同修正写成已解决所有变暗原因。

Apple官方`edrMetadata`文档要求非空元数据输入支持大于1的像素格式及线性传递函数。原层使用extendedSRGB编码色空间，却提供HDR10元数据，不满足该合同。nil表示在显示前不执行此元数据色调映射，超过当前显示器范围的数值可能裁切。来源：[CAMetalLayer.edrMetadata](https://developer.apple.com/documentation/quartzcore/cametallayer/edrmetadata)，原页面Markdown留档在`edrmetadata.md`。原始资料和完整链路审查另见`data/edr-product-fix-preparation-2026-10-01/diagnosis.md`，其中假设仍按假设处理。

实际改动为`LayerManager.makeMetalLayer`，以及三语设置说明。去除按MacBook Air机型推定没有扩展亮度的旧文案，改为取决于显示器和当前亮度条件。EDR开关仍默认关闭。Renderer、物理求解、调度、资产和光照增益均未改动。

新增两项EDR层合同测试，检查编码输入不附加线性母版元数据、SDR工厂未改变。既有非线性色空间、原始像素和七形状MSAA覆盖门继续适用。这些是机制和回归检查，不是屏幕光度或用户体验证明。

当前状态：4路Release编译与统一功能回归已完成，466通过、1单屏跳过、0失败；164个必需方法全部覆盖，302份Source/Test/Resources/packaging输入无漂移，原始结果见data/nonperformance-product-regression-2026-10-01/。原生显示验收尚未完成。正式发布仍受性能候选和最终验证限制。背景模糊不在此候选内。
