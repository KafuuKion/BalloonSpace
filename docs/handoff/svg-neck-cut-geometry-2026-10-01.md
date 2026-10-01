# SVG颈部横向切口几何与参考接入口交接

日期：2026-10-01。执行基线084f36bf6c528f1c9f71ec9dce808d293faf30bc，分支codex/v2-c2-g-integration-2026-09-27。本批次只接入纯几何组件，提交由Root核对明确路径后执行，具体新提交以Git为准。正式2.0/2.1发布仍等待外部性能候选及本机验收；完整SVG不加入2.1发布卡点。

## 已实现与真实验证

新增Sources/BalloonSpace/CustomShapeNeckCutGeometry.swift及Tests/BalloonSpaceTests/CustomShapeNeckCutGeometryTests.swift。采用候选revision-v2原bytes，策略single-transverse-cap-rigid-reference-frame-v2-2026-10-01。只接受既有米制坐标输入，并重新prepare原SVG bytes/options完整核对；源摘要和frame错误保留原错误，几何/选择/配方漂移拒绝。成功仅为cutPrepared，即切口几何已准备，不是颈生成、SSF、局部物理认证或动态注册。

caller显式给出切入深度与边界容差。切线须恰有两个严格穿越交点，产生一个连续外侧cap和一个保留主体；输出交点原边索引/比例、原顶点索引、原绕向、剩余轮廓、移除cap及原holes。向内/切向轴、内部/孔边/留白选择、自交/接触/嵌套孔、过顶点或多交点切线、受影响孔明确拒绝，不扰动切线、不删孔或原顶点来获得通过。自动模式只验证Reader建议，不搜索另一位置。保留原SVG颈区当前返回needsRecognition及原selection，尚未执行标准回退；长度倍率只记录，未应用。

边界内唯一投影完整记录requestedPoint/appliedPoint/distance及相邻原边，原请求不覆盖。首版资源上限4096个环顶点，在两两边检查前拒绝超限；容差<=depth/16且<=主体短边跨度/1024，浮点退化保护由Double精度与尺度计算。它们属于尚未接产品的显式实现策略，不是物理门或已确认尺寸规则。产品层投影容差与切入深度选择仍待定义，没有产品默认值。

Root发现v1横轴与朝主体轴组成det=-1，不能用于参考颈刚体旋转。保留v1，v2用right=(-outward.y,outward.x)，朝主体inward=-outward，组合det=+1。默认向下的气嘴对应right世界+x，斜向45°的单位轴、正交、det和left/right顺序由独立解析断言检查，不使用镜像。

实际执行为data/svg-import-preview-2026-10-01/integration-release-v12-neck-cut/：4路Release build-tests成功55.80486408399884秒，随后9路skip-build成功2.785257499999716秒。真实XCTest48项：21项新切口、12项既有坐标输入、15项共享Reader，0失败/错误/跳过/重复/遗漏/多项。矩形/三角解析交点、面积守恒、非方形方向和旋转组变换、孔逐点保留、拒绝路径、输入漂移和4097点资源拒绝均通过。执行前后所有Package/Sources/Tests/Resources SHA一致，v11所有既有输入不变，只增两个新文件。Root独立XML、当前SHA、候选复制SHA复核通过，证据见neck-cut-geometry-root-v1/root-validation-readback.json。未改旧生产/测试/资产，其他v11检查复用其未变输入证据，不重复全测。

## 参考接入口审计

Luna只读标准库审计位于data/svg-import-preview-2026-10-01/neck-attachment-reference-audit-v1/，Root独立复算位于neck-cut-geometry-root-v1/root-reference-readback.json。输入为冻结round-final mesh及sidecar，SHA与原件匹配，没有导入生成器或求解器。

166点round的成对行从唇向主体递增，row0是唇、row3结扎/收腰、收口末k_e=17、管顶row22、肩带顶row48。研究row-frame的v朝主体，outward与之相反。row48三态配对宽度为22.944/99.903/131.212mm，不能作为任意SVG固定接入口宽度。后续必须按目标轮廓真实边界重建/验证waist过渡，不能把整份round mesh刚体套到任意主体。

历史sidecar字段candidate.shoulderLength_mm=169.9936419495977和目标170.0mm与当前mesh量度不同。Root独立测得max唇中点到row48中点171.26855048930693mm，结扎两点中点到row48中点171.24328500377715mm。字段确切旧阶段和肩部定义本轮未追溯，不能混合原点，也不能把17cm解释成当前mesh纯管长。原字段、源码注释、JSON与测量脚本保留，不为对齐声明更改资产。

## 后续与边界

当前只是Reader选出轮廓上的保守单一横向cap切割，曲线沿用已离散多边形，不声称精确连续Bezier或完整SVG填充语义。复杂但合法的窄结构、凹角、顶点切线可拒绝，若扩展策略需独立revision与测试，不能静默降门。尚未接候选包、草稿界面或任何App入口，本轮不能体验自定义气球生成。

历史真实入口已补查：ssf_generator_rn3.generate从完整standard语义网格生成deflated/max，有source-flow、Neumann孔场、Q67 Delta和面积表规则，不依赖round固定行号；上游round标准轮廓构造则是专用实现。它仍要求有序外环、nozzle/root、interior MVC/三角、chambers/throats及现有索引，不直接接受当前裸SVG。原仅移植round API的审查不足以推出历史生成规则不存在，补查及SHA见next-stage-contract-audit-v1/historical-generator-followup.md。本轮没有执行该历史入口。下一项仍先实现任意主体标准颈接入和完整标准态语义网格，再受控迁移通用SSF规则。切口实际宽度不是round模板宽度，标准颈过渡和长度倍率需重建，保留原颈失败报告后再执行真实标准回退。三态对应、孔/材料映射、SSF语义及局部物理验证仍未通过；与外部Notes最终接口协调，不能改shape标签或Delta去伪造通过。

最新App仍build/BalloonSpace-2.1.0.app，2.1.0build22，来源7ed2f5ea48576882919da803c0829e79c6d17e42，包装16项已通过；本批次不重包或启动。全部测试进程已结束，无屏幕共享或新权限，用户App/设置/存档未操作。外部先性能后Notes，本地性能/FPS及物理算法继续暂停；EDR超paper white、菜单栏继续暂停。公开模糊目前没有满足保色/可调半径目标的新配置，不盲目穷举或恢复捕获方案。deflated、材质、完整图案和节能/绳端功能仍待真实App体验。28分钟保活继续，不重复建立自动化，液体水条件未满足。
