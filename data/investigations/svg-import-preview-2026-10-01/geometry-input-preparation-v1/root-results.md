# 坐标输入组件接入结果

2026-10-01，Root审查后新增Sources/BalloonSpace/CustomShapeGeometryInput.swift及Tests/BalloonSpaceTests/CustomShapeGeometryInputTests.swift。原候选逐字节接入，现有生产文件、测试、资源及Package.swift均未改变。候选说明与source-hashes.json保留交回时的「仅语法解析」身份，本页记录随后实际编译和运行，不能把后续结果倒写成子代理已经运行。

实际4路Release编译145.38秒，exit0；随后复用产物9路检查3.28秒，62项通过，0失败、错误、跳过或遗漏。12项新增坐标检查及50项原有解析/草稿/静态几何检查全部覆盖，输入无漂移。与前一轮50项输入独立对比，只新增这两份文件，其余源码、测试和资源SHA一致。来源及差异证明见../integration-release-v10-geometry-input/root-evidence-bridge.json，原始命令、日志、XML、前后输入及总表均在该目录。

组件重新解析保存的原SVG并核对SHA与精确frame，反变换非方形预览下的气嘴方向及颈区，记录主体bounds中心、净面积归一的尺寸策略和颈长倍率。输入、比例、方向及区域面积的非有限值或溢出均拒绝。自动建议、自选请求及原颈区的身份保留，阶段仅为coordinatesPrepared，不声称识别成功、生成或认证。

本轮未接入生成器、草稿存储配方、完整附属文件包、动态目录或物理世界；没有生成mesh、认证或开放使用。原App界面、物理、Notes及渲染源码未改，性能与主App未运行。没有重新包装，最新可体验App仍为2.1.0build22，其生产来源仍7ed2f5e，不能说它包含本次新增组件。

下一项先定义同源资产包及真实摘要合同，再移植实际三态和定稿颈部生成/静态认证。任意轮廓的颈连接仍未实现；局部充盈物理认证与产品使用继续等外部候选协调。旧MeshPipeline不会作为替代。尺寸口径见本轮交接svg-generation-and-blur-review-2026-10-01.md的Root自主决定。
