# 产品、输入、渲染、性能与资产历史尝试候选索引

共98条导航记录，含尝试、诊断及主题汇总，不作为实验数。98条均已按所示范围核对历史报告或提交摘要；保留报告转述、原文缺口和未验收状态。

## svg-preview｜SVG导入现有基础与缺口盘点

- 做法：盘点balloonc离线轮廓解析和气嘴推测；共享Reader及预览是后续单独接入。
- 条件：开发资产流程；原生App导入需另行接线。
- 观察：具备有限SVG解析与气嘴推测；自定义资产动态目录、存档和认证当时欠缺。
- 状态：2026-10-01盘点；独立预览与共享Reader见后继。
- 身份：a6f74063a21f。
- 后继：svg-round。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-custom-shape-import-foundation-2026-10-01.md:1`，10-01基础盘点只证明balloonc有限解析与气嘴建议；共享Reader及独立预览需另参后继条目。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-custom-shape-import-foundation-2026-10-01.md:34`，已有基础：「因此，最小导入流程可以先完成SVG解析、用户选气嘴/颈区、颈长倍率、三态生成、认证、标准气嘴回退、保存与菜单显示；但若把「按用户注入位置改变自定义形状的鼓起顺序」作为可交付行为，还必须与Notes局部充盈完整实现使用同一套资产映射和认证门。Notes既有未完成的验收包含完整物理充气、静置、放气、能量账本、可见顺序与产品画面，不能用导入静态三态或只跑成功的生成器替代。[requirements-open-questions.md第406至420行](../requirements-open-questions.md#L406)、[expanded-back」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`docs/handoff/svg-custom-shape-import-foundation-2026-10-01.md:12`，已有基础：「`balloonc`从给定目录按`<shape>-<color>-front.svg`读取，支持覆盖JSON和预览报告。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-custom-shape-import-foundation-2026-10-01.md:42`，最小可用产品流程：「5. 验证预览通过后保存原SVG、用户选择、生成资产和认证元数据到用户数据目录，以稳定自定义ID注册到形状目录；」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-custom-shape-import-foundation-2026-10-01.md:3`，自定义SVG形状导入的现有基础与缺口：「日期：2026-10-01。」[自动定位候选，需人工核对]。

## svg-round｜round静态三态生成器移植

- 做法：冻结真实round生成与静态认证并改为显式bytes输入。
- 条件：166点无孔round；不含动态物理。
- 观察：正例输出与冻结数据字节一致；v3 C8/C11/C12失败，v3.2适用门及C2通过。
- 状态：受控移植，静态证据。
- 身份：f25ba659c0a4e0cf6376684e04e6355ddb62880b; 27e858461545。
- 后继：svg-boundary。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-static-round-reference-port-2026-10-01.md:3`，10-01冻结round静态参考移植；mesh字节对等，sidecar复制，v3与v3.2认证按原报告区分。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-static-round-reference-port-2026-10-01.md:1`，round静态参考受控移植与验证交接：「# round静态参考受控移植与验证交接」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-static-round-reference-port-2026-10-01.md:7`，当前完成：「新增scripts/ssf_reference/，受控移植真实round生成7模块和静态认证2模块，另有bytesAPI、安全CLI和README。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-static-round-reference-port-2026-10-01.md:9`，当前完成：「正例生成与冻结round-final完整bytes相等，SHA719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3、差异0。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-static-round-reference-port-2026-10-01.md:1`，round静态参考受控移植与验证交接：「# round静态参考受控移植与验证交接」[自动定位候选，需人工核对]。

## svg-boundary｜统一标准颈接合

- 做法：沿主体真实切口及局部坐标接合标准边界。
- 条件：全形状共通气嘴；颈长倍率仅作用颈管。
- 观察：准备阶段记录基线07b68f、切口提交262577；后续说明已完成候选与统一验证，详情须读后继报告。
- 状态：历史候选；完整SVG不列2.1卡点。
- 身份：07b68f7365a21155ff9acc07d1cc747baffa8bd6; 262577eaf0e7a3e762e20d182bc61cf3488749ba; 8df28712d386。
- 后继：svg-single。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-standard-boundary-next-stage-2026-10-01.md:1`，此文件是10-01准备及后继提示；实际完成和62项验证见svg-standard-boundary条目。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-standard-boundary-next-stage-2026-10-01.md:3`，标准颈接合的独立几何准备：「# 标准颈接合的独立几何准备」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-standard-boundary-next-stage-2026-10-01.md:9`，标准颈接合的独立几何准备：「本批次的几何接口只消费cutPrepared，保留真实left/right、保留主体顶点与原来源索引、未受影响孔及det=+1局部框架。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-standard-boundary-next-stage-2026-10-01.md:5`，标准颈接合的独立几何准备：「当前基线07b68f7365a21155ff9acc07d1cc747baffa8bd6，标准态语义网格三态生成移植已提交，156个提交路径逐文件摘要读回通过，429项最终验证输入未变。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-standard-boundary-next-stage-2026-10-01.md:7`，标准颈接合的独立几何准备：「保留原SVG颈部的认证与真实回退仍待后续，完整SVG不作为2.1发布卡点。」[自动定位候选，需人工核对]。

## svg-single｜单腔与有孔SVG准备出口

- 做法：复用外边界和反向孔闭环形成单body及nozzle。
- 条件：Liquid116独立副本，1孔静态准备及一个无孔provider实例。
- 观察：App library构建及provider存取通过；孔样例静态准备通过，孔完整动态生成矩阵未跑。
- 状态：独立副本的生成准备接线完成；产品合流及认证待后继。
- 身份：generator SHA 9066ea3f21fb53b27628249a19c9521b51f8494fd3a5c1f05d571f22f2387d4b; source SHA c38621fe6451cc6baaf8bab4f6b7d46119a469904048e2d7632d613e9c985698。
- 后继：svg-authoring。
- 类型及来源：组件或准备工作；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/svg-single-cavity-export-20261028/README.md:3`，10-28单腔出口两源候选；一次无孔provider和一次孔静态准备，孔完整动态矩阵未跑。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/svg-single-cavity-export-20261028/README.md:23`，实际验证：「一次同进程既有孔 SVG 的静态准备通过：1孔、1body、1nozzle，孔面积−7.207111708437057e−5m²，域残差−2.78e−17m²。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/svg-single-cavity-export-20261028/README.md:9`，实际修改：「复用 `data/investigations/svg-import-preview-2026-10-01/standard-seed-integration-root-v1/root-reviewed-v4/main.swift` 的 `oneRegionSpecification`：外边界补集构成 body，每个孔走反向闭环，桥正反各走一次，面积抵消。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/svg-single-cavity-export-20261028/README.md:29`，整合与恢复：「`recovery/integration-overlay` 已按 Liquid116精确base hash准备两叶+provider资源manifest。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/svg-single-cavity-export-20261028/README.md:37`，整合与恢复：「完整产品重新合流/构建由整合 owner接续。」[自动定位候选，需人工核对]。

## svg-authoring｜自定义资产运行时与作者流程

- 做法：集成原生作者流程和可重定位Python/NumPy。
- 条件：历史提交描述及版本记录，实际合流边界待回查。
- 观察：提交标题记载作者流程、资源恢复与Liquid Core集成；具体实现及验收未知。
- 状态：提交线索；具体用户验收未知；提交标题与路径为线索，原报告及diff待核。
- 身份：81801e951fc7; 311228499379; 856cc5a55002; b592f48106be。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；提交元数据摘要。
- 人工复核范围：`/tmp/balloon-history-review/commits.jsonl`，只读提交subject与变更路径，尚未核源码diff或原始报告；用户接受与结果按待核。（线索，非实现验收）。
- 提交线索：`81801e951fc71485be2a9187b2ec74c5d41a2436`，Integrate native SVG authoring and asset recovery with current liquid caches；路径样本：Sources/BalloonCore/BodyGasReference.swift, Sources/BalloonCore/DryBodyReferenceBinding.swift, Sources/BalloonCore/LocalNeckMaterialRecipe.swift, Sources/BalloonCore/OrdinaryMaterialArchive.swift, Sources/BalloonCore/PhysicsWorld.swift, Sources/BalloonCore/SoftBalloon.swift, Sources/BalloonCore/VariableCapacityHydrostatic.swift, Sources/BalloonSpace/AppDelegate.swift, Sources/BalloonSpace/CustomShapeAuthoringProvider.swift, Sources/BalloonSpace/CustomShapeGenerationPreparation.swift, Sources/BalloonSpace/LiquidReleaseBootstrap.swift, Sources/BalloonSpace/NC7Ordinary1xDailyEntry.swift；读取提交标题和现有路径清单；未读取源码diff，采样最多12条。
- 提交线索：`31122849937964685df362b80a8ea0d3a5c389ba`，Bundle relocatable Python and NumPy for native SVG authoring；路径样本：Sources/BalloonSpace/CustomShapeAuthoringProvider.swift, Sources/BalloonSpace/CustomShapeNativeGenerationTool.swift, scripts/build_native_svg_candidate.py, scripts/package_svg_python_runtime.py, scripts/verify_native_svg_candidate.py；读取提交标题和现有路径清单；未读取源码diff，采样最多12条。
- 提交线索：`856cc5a55002a9ca0b36eea23301f54996d829fa`，Integrate self-contained SVG authoring with liquid core；路径样本：Sources/BalloonCore/BodyGasReference.swift, Sources/BalloonCore/DryBodyReferenceBinding.swift, Sources/BalloonCore/LocalNeckMaterialRecipe.swift, Sources/BalloonCore/OrdinaryMaterialArchive.swift, Sources/BalloonCore/PhysicsWorld.swift, Sources/BalloonCore/SoftBalloon.swift, Sources/BalloonCore/VariableCapacityHydrostatic.swift, Sources/BalloonSpace/AppDelegate.swift, Sources/BalloonSpace/CustomShapeAuthoringProvider.swift, Sources/BalloonSpace/CustomShapeGenerationPreparation.swift, Sources/BalloonSpace/CustomShapeNativeGenerationTool.swift, Sources/BalloonSpace/LiquidReleaseBootstrap.swift；读取提交标题和现有路径清单；未读取源码diff，采样最多12条。
- 提交线索：`b592f48106be6227eab6467a522f5c485bc9f35b`，Record local SVG 1.5 release identity；路径样本：docs/releases/svg-1.5.0-local-20261029.json；读取提交标题和现有路径清单；未读取源码diff，采样最多12条。
- 待核：仅提交标题和路径清单；源码diff及原始验收记录待核。

## art-loader｜四态艺术资产共享加载

- 做法：七族D/P/N/MAX可编辑切换并修正资产映射。
- 条件：Blender离散load/bind/close。
- 观察：导航回执记载离散切换可用，连续物理与Unity未验。
- 状态：云端回执称旧入口被更准确映射替代；原始验收未独立读取。
- 身份：Drive 1wfUbRpildfeSnJnlKpjrzFbJIOJXLlnk。
- 后继：material-v13。
- 类型及来源：尝试或候选，采用状态以status为准；云端研究者回执的报告转述。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:3`，云端人工回执的四态离散加载与替代关系；Unity及连续物理未验。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:7`，10/20–29 云端材料与资产方案谱系增补：「|四独立艺术态→共享loader|七族D/P/N/MAX可编辑切换；v5→v10校Donut D20、Notes P/N精确源和共享材质|Blender离散load/bind/close；1wfUbRpildfeSnJnlKpjrzFbJIOJXLlnk|连续物理/Unity未验，切换不是充气；旧入口被准确映射替代不是失败|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:7`，10/20–29 云端材料与资产方案谱系增补：「|四独立艺术态→共享loader|七族D/P/N/MAX可编辑切换；v5→v10校Donut D20、Notes P/N精确源和共享材质|Blender离散load/bind/close；1wfUbRpildfeSnJnlKpjrzFbJIOJXLlnk|连续物理/Unity未验，切换不是充气；旧入口被准确映射替代不是失败|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:7`，10/20–29 云端材料与资产方案谱系增补：「1wfUbRpildfeSnJnlKpjrzFbJIOJXLlnk|连续物理/Unity未验，切换不是充气；」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:7`，10/20–29 云端材料与资产方案谱系增补：「|四独立艺术态→共享loader|七族D/P/N/MAX可编辑切换；v5→v10校Donut D20、Notes P/N精确源和共享材质|Blender离散load/bind/close；1wfUbRpildfeSnJnlKpjrzFbJIOJXLlnk|连续物理/Unity未验，切换不是充气；旧入口被准确映射替代不是失败|」[自动单行原文定位，字段支撑待人工核对]。

## material-v13｜乳胶材质D/P工厂

- 做法：透明、彩色透射和轻哑光逐版调整。
- 条件：v13 D/P专属视觉回执，N/MAX未动。
- 观察：回执记载D/P视觉通过；全族和连续物理尚待验证。
- 状态：D/P视觉回执通过。
- 身份：Drive 1I99FBlxBe8Y_UWWPV31sv1Zo1a5yTRwO。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；云端研究者回执的报告转述。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:3`，云端回执记载v13仅D/P视觉回执通过，N/MAX未动。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:8`，10/20–29 云端材料与资产方案谱系增补：「|开发不透明→透明→clear D/P v7→彩色透射v8→轻哑光v13|乳胶未拉伸观感，全族工厂避免重复审批|v13 D/P专属视觉回执通过，N/MAX未动；透明1un9gq6ePUvQdeWsGdyy3oIw7n-Lvne4m、v8 1u0HVIdCNgYHoP6RO16F2i5uaJohcpAx0、v13 1I99FBlxBe8Y_UWWPV31sv1Zo1a5yTRwO|工厂通过不等全资产批准；旧不透明仅开发参考|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:8`，10/20–29 云端材料与资产方案谱系增补：「|开发不透明→透明→clear D/P v7→彩色透射v8→轻哑光v13|乳胶未拉伸观感，全族工厂避免重复审批|v13 D/P专属视觉回执通过，N/MAX未动；透明1un9gq6ePUvQdeWsGdyy3oIw7n-Lvne4m、v8 1u0HVIdCNgYHoP6RO16F2i5uaJohcpAx0、v13 1I99FBlxBe8Y_UWWPV31sv1Zo1a5yTRwO|工厂通过不等全资产批准；旧不透明仅开发参考|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:8`，10/20–29 云端材料与资产方案谱系增补：「|开发不透明→透明→clear D/P v7→彩色透射v8→轻哑光v13|乳胶未拉伸观感，全族工厂避免重复审批|v13 D/P专属视觉回执通过，N/MAX未动；透明1un9gq6ePUvQdeWsGdyy3oIw7n-Lvne4m、v8 1u0HVIdCNgYHoP6RO16F2i5uaJohcpAx0、v13 1I99FBlxBe8Y_UWWPV31sv1Zo1a5yTRwO|工厂通过不等全资产批准；旧不透明仅开发参考|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:8`，10/20–29 云端材料与资产方案谱系增补：「|开发不透明→透明→clear D/P v7→彩色透射v8→轻哑光v13|乳胶未拉伸观感，全族工厂避免重复审批|v13 D/P专属视觉回执通过，N/MAX未动；透明1un9gq6ePUvQdeWsGdyy3oIw7n-Lvne4m、v8 1u0HVIdCNgYHoP6RO16F2i5uaJohcpAx0、v13 1I99FBlxBe8Y_UWWPV31sv1Zo1a5yTRwO|工厂通过不等全资产批准；旧不透明仅开发参考|」[自动单行原文定位，字段支撑待人工核对]。

## nozzle-3d｜全族共享气嘴与结口

- 做法：直等宽统一连接；v16局部真结接触。
- 条件：10-21用户统一口径、10-29纠正短粗回退。
- 观察：云端回执称v9过渡沟未消，v16为12次静态IPC、最小腔0.430mm的候选。
- 状态：v16候选；用户原话反馈Bunny/Cookie气嘴短粗且偏离已批准通用方案。
- 身份：Drive 1ukl0C_Oxno17ePH7L3yHTQbhqdup1V94; 19l5KdnGaWzCIjN33R9hZmt6UK8Bonqwr。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；实验结果为云端人工报告；用户决策已从保全载体恢复原始消息。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:20`，云端人工回执记录v9和v16结果；10/29用户消息另从保全载体按SHA恢复。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:24`，后续路线及用户决策纠正：「13. **共享嘴/结口**：旧v2/v4长锥扁被否；」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:24`，后续路线及用户决策纠正：「v16局部真结接触修内壁，12staticIPC、最小腔0.430mm仅候选，DPN聚拢颈/P局部鼓修正独立。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:24`，后续路线及用户决策纠正：「v16局部真结接触修内壁，12staticIPC、最小腔0.430mm仅候选，DPN聚拢颈/P局部鼓修正独立。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:24`，后续路线及用户决策纠正：「10/29短粗Bunny/Cookie明确被否为偏离原通用方案，属迁移回退，不是用户新改设计。」[自动定位候选，需人工核对]。
- 检索线索（user_decision）：`data/investigations/project-cleanup-audit-20261115/preservation/remaining-inputs/members.jsonl:15129`，保全成员索引与原文恢复：「需要和其他种类的气球的气嘴也纳入对比。现在bunny和cookie的气嘴过于短粗，与已批准的通用方案观感差异很大」[已从pool.tar.xz恢复并核对SHA的用户消息摘录]。

## 3d-bunny｜兔耳先充及软化

- 做法：统一历史软化及分段材料，比较耳先释放。
- 条件：不同材料/加载历史分别比较；用户撤销普通嘴双耳顺畅要求。
- 观察：人工回执记录一致P/H0全OR耳94.8%/95%；耳厚0.4方案全释放37.48%/37.34%，艺术目标56.35%。
- 状态：后继需特殊流程及软化，具体采用未知。
- 身份：Drive 1MEcMwj6-kFkn6pzexku-ZLqtRs4shWvi; 1jXQywBsZ6ZuJNV3SSbVIDWAPMiUenHU3。
- 后继：3d-recovery。
- 类型及来源：尝试或候选，采用状态以status为准；实验结果为云端人工报告；用户决策已从保全载体恢复原始消息。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:19`，云端回执报告的有限结果；特殊充气用户原文从保全载体实际读回；各轮不可混为同一实验。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:22`，后续路线及用户决策纠正：「11. **Bunny普通嘴→耳先→OR软化→减薄**：普通128尺寸239.79×236.60×315.92mm对艺术272.39×138.99×429.14不合；」[文本相似候选，待人工确认]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:22`，后续路线及用户决策纠正：「11. **Bunny普通嘴→耳先→OR软化→减薄**：普通128尺寸239.79×236.60×315.92mm对艺术272.39×138.99×429.14不合；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:22`，后续路线及用户决策纠正：「耳厚0.4从H0八段单腔全释放37.48/37.34%，优于旧而非艺术56.35%或用户批准。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:22`，后续路线及用户决策纠正：「用户10/27要求耳先全过程，10/28撤销“普通嘴也必须顺畅充双耳”，优先特殊流程＋软化避免过薄不匀透明。」[自动定位候选，需人工核对]。
- 检索线索（user_decision）：`data/investigations/project-cleanup-audit-20261115/preservation/remaining-inputs/members.jsonl:15129`，保全成员索引与原文恢复：「无需以「从气嘴充气即可顺畅让双耳全部鼓起」的目标探索。可以按照现实bunny的特殊充气流程配合预拉伸/软化来实现」[已从pool.tar.xz恢复并核对SHA的用户消息摘录]。

## 3d-recovery｜未来3D软化恢复policy

- 做法：独立伸长状态、可配置阈值及时间恢复纯函数。
- 条件：不改真实H，不接3D solver；默认可开启。
- 观察：提供Python状态/序列化与恢复决策。
- 状态：未来非阻塞模块，未做3D轨迹。
- 身份：源码 source/softening_recovery.py。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/3d-softening-recovery-policy-20261028/README.md:1`，未来3D独立Python状态和序列化policy；未接求解或运行轨迹。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/3d-softening-recovery-policy-20261028/README.md:1`，未来3D预拉伸/软化恢复独立policy：「# 未来3D预拉伸/软化恢复独立policy」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/3d-softening-recovery-policy-20261028/README.md:21`，API与单位：「reference保留独立软化伸长上界，effective才是可恢复字段。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/3d-softening-recovery-policy-20261028/README.md:3`，未来3D预拉伸/软化恢复独立policy：「本轮交付是可运行的纯Python状态、设置、JSON序列化与恢复policy。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/3d-softening-recovery-policy-20261028/README.md:3`，未来3D预拉伸/软化恢复独立policy：「它是未来非阻塞模块，不成为当前D/P/N/MAX或2D发布门槛。」[自动定位候选，需人工核对]。

## render-upload｜Metal上传准备优化

- 做法：移除无消费者filters副本，法线直复制Metal。
- 条件：同二进制对照，256×256离屏两种采样和六对场景。
- 观察：12对像素、packet、法线和边界一致；advanced省10944B上传和3次分配。
- 状态：独立overlay；产品最小patch未作独立完整组合验证。
- 身份：base d38c2fe27aeec5a7a72b0c12c96fa4a805e799f8081eb159f4f0344b1af0f7fc; overlay d6f983703aac1847c81d6de739f82e2e21c775e62537ce667e83c86cf6af1222。
- 后继：unknown。
- 类型及来源：组件或准备工作；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/native-render-overhead-20261016/README.md:3`，10-16同二进制12对离屏像素/packet检查，具体上传节省和产品patch状态分开。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/native-render-overhead-20261016/README.md:16`，原生结果：「| 真实输入（每次一个owner/一个surface） | 采样 | 省去非空Metal上传 | 省去Metal分配 | 省去法线Data暂存复制 |」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`data/investigations/native-render-overhead-20261016/README.md:3`，Native render overhead：已验证的小型上传准备改进：「本轮有可审查的实际改进：跳过没有shader消费者的filters Metal副本，法线数组直接复制至Metal，省去中间Data。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/native-render-overhead-20261016/README.md:14`，原生结果：「两种采样1/4，各birth、invalidate、raw optical policy、camera、advanced、provider replacement六对，共12对/24次成功256×256 BGRA8离屏draw，逐字节图像与CPU packet/法线/边界/loops parity全部通过。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/native-render-overhead-20261016/README.md:7`，交付与源身份：「最小patch是从已测source机械剥除诊断开关/计数的集成材料，**未作为另一完整composition独立构建**，不能直接继承本source接受。」[自动定位候选，需人工核对]。

## render-retry｜发布绘制重试及生命周期门

- 做法：限定publication调度门及重试。
- 条件：2026-11-04；13项probe使用真实锁/主队列及stub渲染。
- 观察：13项probe通过、Release构建通过；GPU及AppKit生命周期待验。
- 状态：候选集成构建；组合生命周期候选隔离。
- 身份：base SHA 8aaac50254440544316f81c124d6604878c663873321ae5df68be57fe2d7ca06; new SHA 4e2ff27ff21f35288d1158129b6f39acf91d482100e2dbbe59b4611c4c84ac01。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/2d-render-retry-native-integration-20261104/README.md:1`，11-04独立接入；13项probe使用stub，Release成功与实际GPU待验分别记录。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`data/investigations/2d-render-retry-native-integration-20261104/README.md:1`，Publication render retry native integration, 2026-11-04：「# Publication render retry native integration, 2026-11-04」[文本相似候选，待人工确认]。
- 检索线索（method）：`data/investigations/2d-render-retry-native-integration-20261104/README.md:1`，Publication render retry native integration, 2026-11-04：「# Publication render retry native integration, 2026-11-04」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/2d-render-retry-native-integration-20261104/README.md:3`，Publication render retry native integration, 2026-11-04：「direct preview, presentation and diagnostic render calls are separate and are not globally gated. Existing 13-case probe uses actual scheduling with stub rendering, not real GPU or AppKit. Lifecycle combined candidate remains isolated, its prior Runtime base must be rebased. Buil」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/2d-render-retry-native-integration-20261104/README.md:1`，Publication render retry native integration, 2026-11-04：「# Publication render retry native integration, 2026-11-04」[文本相似候选，待人工确认]。

## dock-r27｜Dock点击区域回调接线

- 做法：原生启动绑定WindowTracker并发布给Runtime。
- 条件：实际R27全App；手动Dock点击。
- 观察：7项source-bound控制通过，真实点击仍被气球截获。
- 状态：R27失败，R28真实点击用户确认通过。
- 身份：AppDelegate db584e89→4f3074e8; Runtime 71d9d024→40036443。
- 后继：dock-r28。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md:7`，R27真实点击失败与source-bound控制分开；后继R28另有用户回执。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md:3`，Subsequent R28 actual gate passed：「[Surface ownership R28](../dock-surface-ownership-r28/README.md) supersedes R27 for the reported Dock case: full App built, exact R28 launched, user confirmed the requested real Dock click succeeded, and the test App was normally quit. R27 manual failure and callback fix remain p」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md:7`，Latest real manual result: R27 failed, now exited：「at the ChatGPT Dock icon the balloon remained draggable and the icon did not activate, without apparent balloon-front promotion. The control/target apps differed, so this is not a matched same-icon comparison, but the user directly observed interception. Agent did not activate ei」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md:17`，R27 native Dock click-region binding — integrated and built, actual Dock click blocked：「[Seven source-bound controls](control/RESULT.json) passed in one native CLI execution. They compile exact callback, runtime setter/refresh and clickThroughFlags fragments with fixture dependencies;」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md:3`，Subsequent R28 actual gate passed：「[Surface ownership R28](../dock-surface-ownership-r28/README.md) supersedes R27 for the reported Dock case: full App built, exact R28 launched, user confirmed the requested real Dock click succeeded, and the test App was normally quit. R27 manual failure and callback fix remain p」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md:7`，R27 native Dock click-region binding：「[Manual gate](real-dock-manual-gate/RESULT.json) pinned the new R27 native run, then the user clicked physically: TextEdit activated in an unobstructed control; at the ChatGPT Dock icon the balloon remained draggable and the icon did not activate, without apparent balloon-front p」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（user_confirmation）：`data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/real-dock-manual-gate/RESULT.json:11`，R27真实手动门回执：「"userVerbatim": "点击仍被气球截获或无响应",」[人工读原始回执；用户原文摘录]。

## dock-r28｜Dock表面归属修正

- 做法：新按下捕获限制在命中表面。
- 条件：2026-11-06 R28指定ChatGPT Dock图标的单次用户手动检查。
- 观察：用户确认Dock点击成功，测试App正常退出。
- 状态：该次Dock实测通过。
- 身份：R28源码身份见主题README。
- 后继：window-r33。
- 类型及来源：尝试或候选，采用状态以status为准；现场执行回执，包含用户原文摘录与精确App身份。
- 人工复核范围：`data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/README.md:3`，R28改变surface归属，用户一次确认；回执保留原话和artifact SHA。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/README.md:1`，R28 Dock input surface ownership — integrated, built and one real manual gate passed：「# R28 Dock input surface ownership — integrated, built and one real manual gate passed」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/README.md:1`，R28 Dock input surface ownership — integrated, built and one real manual gate passed：「# R28 Dock input surface ownership — integrated, built and one real manual gate passed」[文本相似候选，待人工确认]。
- 检索线索（observation）：`data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/README.md:3`，R28 Dock input surface ownership — integrated, built and one real manual gate passed：「R27's actual failure and its unobstructed TextEdit control are retained in [prior gate](../dock-pointer-binding-r27/real-dock-manual-gate/RESULT.json). The R27 control and obstructed target were different applications;」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/README.md:1`，R28 Dock input surface ownership — integrated, built and one real manual gate passed：「# R28 Dock input surface ownership — integrated, built and one real manual gate passed」[自动定位候选，需人工核对]。
- 检索线索（user_confirmation）：`data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/real-dock-manual-gate/RESULT.json:5`，受控现场回执：「"userVerbatim": "本次已成功"」[已读取回执中原文摘录；非原聊天全文]。

## window-r33｜普通前窗点击保护

- 做法：从同次CG查询发布独立raw窗口表及过期状态。
- 条件：过滤、内缩、小窗和全屏四类旧漏点；fixture/源码绑定。
- 观察：4类旧漏点复现，12项新检查通过；Release构建成功。
- 状态：R33候选构建；真实前窗事件待验。
- 身份：World e8353fff; App executable SHA 5cb21e851683805de3f7ee206f864b74c598a4fb4f72a6aa311154e92f2508d3。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/native-2d-continuation-20261105/foreground-pointer-windows-r33/README.md:1`，11-06 raw前窗输入表、四项旧缺口、12项新检查和Release构建；无活体事件验收。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/native-2d-continuation-20261105/foreground-pointer-windows-r33/README.md:1`，R33：普通前窗的点击保护独立于物理窗口表：「# R33：普通前窗的点击保护独立于物理窗口表」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/native-2d-continuation-20261105/foreground-pointer-windows-r33/README.md:7`，最小接入及生命周期：「- 从同一次现有CG onscreen查询提取完整AppKit点矩形，不做物理过滤、48pt门或内缩，不新增窗口查询/截图/AX能力。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/native-2d-continuation-20261105/foreground-pointer-windows-r33/README.md:19`，新证据及边界：「最终12项新检查通过：项目新增`PointerWindowOcclusionTests.swift`的10项执行了完整现行WindowTracker/MinimizedWindowSampler/DockGeometry、完整快照/过期状态、真实Foundation Timer及源绑定的LayerManager/DisplayDiagnostics纯方法。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/native-2d-continuation-20261105/foreground-pointer-windows-r33/README.md:25`，新证据及边界：「有限源码/Tracker/Timer/方法证据不能替代真实前窗事件、单鼠标拖动、呈现FPS或用户手感验收。」[自动定位候选，需人工核对]。

## svg-draft-ui｜SVG草稿资料与用户界面

- 做法：设置页打开独立窗口，保存SVG、有效气嘴选项与修订。
- 条件：10-01，模型/store/reader/preview，隔离原生界面。
- 观察：50项检查及5次有界界面执行通过；完整主App体验待核。
- 状态：包含于当时2.1.0 build22，不注册物理世界。
- 身份：7ed2f5e; 5a10a7962413。
- 后继：svg-bundle。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-product-draft-ui-2026-10-01.md:1`，10-01草稿窗口和50检查、5次受控界面执行；build22与真实主App范围分别记录。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-product-draft-ui-2026-10-01.md:1`，SVG产品草稿界面：「# SVG产品草稿界面」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-product-draft-ui-2026-10-01.md:3`，SVG产品草稿界面：「基于已通过40项组件检查及真实预览手选检查的模型、Store、Reader和Preview，产品入口放在设置的气球配置页，打开独立普通窗口。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-product-draft-ui-2026-10-01.md:15`，SVG产品草稿界面：「隔离真实界面5次有界执行均exit0。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-product-draft-ui-2026-10-01.md:17`，SVG产品草稿界面：「2.1.0build22已由7ed2f5e包装，16项检查通过，包含此入口，原build21完整保留。」[自动定位候选，需人工核对]。

## svg-bundle｜SVG候选包完整性和修订存储

- 做法：bundle摘要绑定文件角色、来源、请求和依赖，原子更新current。
- 条件：人工小网格和opaque数据；固定格式及显式root。
- 观察：86项检查通过；生成、附属语义及认证待完成。
- 状态：生产组件已实施，未重包。
- 身份：9da6f28; e4ac21eb3be4。
- 后继：svg-seed。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-candidate-bundle-and-storage-2026-10-01.md:3`，10-01候选包完整性与存储已实施、86项测试；生成和认证不继承。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`docs/handoff/svg-candidate-bundle-and-storage-2026-10-01.md:1`，自定义SVG候选文件包与存储：「# 自定义SVG候选文件包与存储」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-candidate-bundle-and-storage-2026-10-01.md:7`，已实施的完整性与存储合同：「另设bundleSHA256绑定全部候选文件的角色、固定文件名、版本、大小及SHA、真实来源、导入请求、坐标配方、实际颈部声明与排序后的依赖摘要。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-candidate-bundle-and-storage-2026-10-01.md:9`，已实施的完整性与存储合同：「候选状态固定为「完整性已准备、认证待完成、附属语义未验证」，不接受passed报告、不提供注册资格。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-candidate-bundle-and-storage-2026-10-01.md:3`，自定义SVG候选文件包与存储：「此次只新增候选文件包与存储的两个生产文件、两个测试文件，没有修改既有生产/测试/资源或物理算法；」[文本相似候选，待人工确认]。

## svg-coordinate｜SVG输入坐标与面积准备

- 做法：原始外环减孔净面积归一12英寸圆，bounds中心为原点。
- 条件：尺度与轴转换为Root工程选择；非用户新增口径。
- 观察：62项检查通过；尚未连生成器、存储或附属包。
- 状态：组件接入，未重包。
- 身份：a87b911824e4。
- 后继：svg-seed。
- 类型及来源：组件或准备工作；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:3`，10-01坐标组件工程口径，62项测试；未连接生成器与候选存储。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:7`，SVG生成准备与背景模糊复核：「Root决定新自定义生成预备输入沿用12英寸圆的净材料面积π×0.1524²m²，在替换或新增颈之前按主体外环减孔计算，严格正值，不沿用旧CLI的面积下限截断。」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:7`，SVG生成准备与背景模糊复核：「主体外环bounds中心作为原点，单球尺寸倍率留运行时。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:7`，SVG生成准备与背景模糊复核：「没有接入生成器、存储配方或附属文件包，没有重新包装；」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:7`，SVG生成准备与背景模糊复核：「坐标转换组件已独立接入，不改物理或Notes。」[文本相似候选，待人工确认]。

## svg-seed｜真实Builder标准种子与静态材料标定

- 做法：makeBalloon初始化并导出材料、rest与5条气嘴边。
- 条件：真实Swift三种种子；未积分。
- 观察：86项及Python20项通过；真实种子由neck_order/band_infeasible拒绝。
- 状态：standardMeshPrepared，未完整生成。
- 身份：源码身份详见原文；当时App 7ed2f5e。
- 后继：svg-preserving。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-standard-seed-2026-10-02.md:1`，10-02种子静态初始化与86/20项测试；三种真实种子由历史内核拒绝。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-standard-seed-2026-10-02.md:3`，SVG标准种子与静态材料标定：「新增CustomShapeStandardMeshSeedExporter，以真实Builder输出、来源SHA和完整绑定指纹为输入，唯一调用makeBalloon静态初始化，保存实际GasNetwork/SoftBalloon材料标定、完整rest及5条真实气嘴保留边。」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-standard-seed-2026-10-02.md:3`，SVG标准种子与静态材料标定：「新增CustomShapeStandardMeshSeedExporter，以真实Builder输出、来源SHA和完整绑定指纹为输入，唯一调用makeBalloon静态初始化，保存实际GasNetwork/SoftBalloon材料标定、完整rest及5条真实气嘴保留边。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-standard-seed-2026-10-02.md:9`，SVG标准种子与静态材料标定：「更长200mm过渡仍出现band_infeasible或neck_order。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-standard-seed-2026-10-02.md:13`，SVG标准种子与静态材料标定：「最高标准种子状态为standardMeshPrepared，Python生成成功也只允许generatedUncertified；」[自动定位候选，需人工核对]。

## svg-preserving｜保点自动分区与静态管线

- 做法：固定原点/孔点/44个颈点，约束网格及材料标定后接三态内核。
- 条件：5个真实SVG工程案例；不进行动态积分。
- 观察：94项检查通过；五案例导出并Swift结构读回；宽矩形有明确拒绝。
- 状态：内部静态生成入口，未认证未注册。
- 身份：1a9aa8e80407；具体输入身份见报告。
- 后继：svg-single。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-independent-static-chain-2026-10-02.md:1`，10-02保点自动分区；94检查、5工程案例和宽矩形拒绝分开。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-independent-static-chain-2026-10-02.md:1`，SVG保留边界自动分区与静态生成接线：「# SVG保留边界自动分区与静态生成接线」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-independent-static-chain-2026-10-02.md:3`，SVG保留边界自动分区与静态生成接线：「本地独立静态准备现已形成可复现接线：真实SVG读取、方向/尺寸换算、横向切口、定稿44点标准颈、保留边界自动分区、约束内部网格、真实静态材料标定、standardmeshseed种子、历史三态生成及Swift schema读回。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-independent-static-chain-2026-10-02.md:11`，SVG保留边界自动分区与静态生成接线：「5个Swift读回exit0，仅证明BalloonMeshAsset.load结构解码。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-independent-static-chain-2026-10-02.md:3`，SVG保留边界自动分区与静态生成接线：「此接线提供生成未认证资产的内部入口，不绕过认证或动态注册。」[自动定位候选，需人工核对]。

## blur-public｜公开背景模糊配置复核

- 做法：检查背窗材质、mask、滤镜子层及Core Image层。
- 条件：用户排除屏幕捕获路线。
- 观察：既有公开配置未同时解决系统tint和跨窗可调模糊。
- 状态：未接入；等待新公开能力或可复现实证。
- 身份：未知。
- 后继：unknown。
- 类型及来源：诊断或来源审查；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:3`，10-01公开配置复核，无同时满足去tint和可调跨窗模糊的已知方案。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:9`，SVG生成准备与背景模糊复核：「背景模糊公开配置复核结束，见data/investigations/live-balloon-background-blur-2026-10-01/public-options-review-v2/。」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:9`，SVG生成准备与背景模糊复核：「已用配置包含背窗材质、轮廓mask、显式滤镜子layer与Core Image layer开关。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:9`，SVG生成准备与背景模糊复核：「现有资料没有给出同时解决系统tint和跨窗可调模糊的新增配置。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-generation-and-blur-review-2026-10-01.md:9`，SVG生成准备与背景模糊复核：「保留以后出现新公开能力或可复现实证时继续的边界，不恢复用户排除的屏幕捕获路线。」[自动定位候选，需人工核对]。

## native-abba｜2.1四球原生启动性能基线

- 做法：两轮ABBA短启动及按表面presented drawable记录。
- 条件：build2；bunny/donut/heart/bunny；每arm约11秒。
- 观察：诊断开启呈现均值约29至31次每秒、世界发布约27.5至29.7次每秒。
- 状态：历史诊断；真实拖动及长稳态未知。
- 身份：runner f5873adc8a817def262009d99fa46ea31a1a35ac5fb64ad61c292c1b23a69f66; runner 103b8ae1f3ddc7fbbb9cd80f033c63b7a0b4a14f1c1e959f5bc7c455230f423c。
- 后继：perf-862d。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/native-paired-performance-results-2026-10-01.md:3`，10-01 build2两轮四球短启动，显示计数与World发布率、真实长时体验区分。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/native-paired-performance-results-2026-10-01.md:1`，原生启动性能配对测量结果：「# 原生启动性能配对测量结果」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/native-paired-performance-results-2026-10-01.md:5`，原生启动性能配对测量结果：「启用诊断时，每个enabled arm的normal层presented drawable速率均值约29至31次/秒，World2成功发布均值约27.5至29.7次/秒，模拟时钟约0.46至0.52模拟秒/墙钟秒。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/native-paired-performance-results-2026-10-01.md:5`，原生启动性能配对测量结果：「启用诊断时，每个enabled arm的normal层presented drawable速率均值约29至31次/秒，World2成功发布均值约27.5至29.7次/秒，模拟时钟约0.46至0.52模拟秒/墙钟秒。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/native-paired-performance-results-2026-10-01.md:7`，原生启动性能配对测量结果：「每arm约11秒，不能代表长期稳态或真实鼠标拖动体验。」[自动定位候选，需人工核对]。

## perf-862d｜小规模项合并优化

- 做法：最多五项的tuple数组替代Dictionary，保持累加和排序。
- 条件：云端874步ABBA，接触段Core；本地验证源SHA及语法。
- 观察：Core中位数14.813→13.833ms；尾延迟未一致改善。
- 状态：本机源与补丁验证，App FPS待验。
- 身份：base commit 7ba654ab62c1381ecbecaf1546fd544020fc9d74; source SHA 44dbcf764460f3ece266ebac5e9658cabf2995cee0e5f7d950e289dacbe1b04e→99e75427d69c065d55ce56b9cb854426c3789484b803b01dc444c828aa00aae5。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/2d-performance-862d-2026-11-01.md:3`，11-01源hunk和云端874步结果；Core配对中位数非App FPS。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`docs/handoff/2d-performance-862d-2026-11-01.md:3`，2D性能里程碑862d：「唯一源码变更为`Sources/BalloonCore/SoftBalloon.swift`的单一hunk：以最多五个输入项的tuple数组替代Dictionary合并，保持原累加顺序、顶点排序及零系数过滤。」[文本相似候选，待人工确认]。
- 检索线索（method）：`docs/handoff/2d-performance-862d-2026-11-01.md:3`，2D性能里程碑862d：「唯一源码变更为`Sources/BalloonCore/SoftBalloon.swift`的单一hunk：以最多五个输入项的tuple数组替代Dictionary合并，保持原累加顺序、顶点排序及零系数过滤。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/2d-performance-862d-2026-11-01.md:5`，2D性能里程碑862d：「两个接触段Core中位数14.812953→13.832821ms（约6.62%）。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/2d-performance-862d-2026-11-01.md:5`，2D性能里程碑862d：「100ms级主线程尾延迟仍未归因，不能据此认定App FPS或平台验收通过。」[自动定位候选，需人工核对]。

## window-input-1103｜窗口输入表与物理运动接线

- 做法：Runtime发布raw窗口表并复用窗口插值，Dock AX pending时继续发布普通窗口。
- 条件：两源消息补丁，基底47e0d4cc；云端方法与时序检查。
- 观察：本机零fuzz匹配补丁并应用；实际macOS输入和手感待验。
- 状态：当时工作树未提交；当前启用状态未知。
- 身份：Runtime SHA 67880434913ea290423d35e803d362030fdc71dca660fb9be7be1a8b66229665→7ba58d2019abcc83ca142446a72c43dce6ae02fca3da3e9278afbba39135a9d8。
- 后继：window-hold-1103。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/window-input-fix-2026-11-03.md:3`，11-03未提交工作树接线；源哈希和云端检查支持阶段结论。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`docs/handoff/window-input-fix-2026-11-03.md:1`，Window input and motion source milestone — 2026-11-03：「# Window input and motion source milestone — 2026-11-03」[文本相似候选，待人工确认]。
- 检索线索（method）：`docs/handoff/window-input-fix-2026-11-03.md:3`，Window input and motion source milestone — 2026-11-03：「The local working tree incorporates the two-source cloud patch supplied in the task message. It updates the owned runtime's raw window table for pointer capture and uses the existing window interpolator for physical frames and refusal recovery. WindowTracker publishes ordinary wi」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/window-input-fix-2026-11-03.md:5`，Window input and motion source milestone — 2026-11-03：「WindowTracker base `a9cd34199b4404596865a953176db83a2072bd1df3e3ecba6c328d47951e3791`, final `cfeed76a7810626bc10e7fa61638ae00737709799d93a4597a84c613d3c5d69c`. The supplied patch was applied with zero fuzz to a temporary copy and final hashes matched before working-tree applicat」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/window-input-fix-2026-11-03.md:1`，Window input and motion source milestone — 2026-11-03：「# Window input and motion source milestone — 2026-11-03」[文本相似候选，待人工确认]。

## window-hold-1103｜窗口退避保持与指针合并

- 做法：安全区内保持直接退避，普通鼠标移动用有界邮箱合并。
- 条件：三源消息补丁；云端420帧及15项队列方法。
- 观察：源重建哈希匹配；实际macOS输入和FPS待验。
- 状态：当时工作树未提交；当前启用状态未知。
- 身份：Runtime SHA 71a92183c84021c0688f35b71cafbc7fce58f70f6c1bdf9be9930d2e3e4ed5ac; World SHA 98ab24c02dc2f21402935e57d9e72fbf5521c8cb7e2b96829d7ba9b76d6b0856。
- 后继：window-r33。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/window-hold-pointer-2026-11-03.md:3`，11-03三源补丁及云端检查，真实Mac输入手感仍未验。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`docs/handoff/window-hold-pointer-2026-11-03.md:1`，Window retreat hold and pointer input milestone：「# Window retreat hold and pointer input milestone」[文本相似候选，待人工确认]。
- 检索线索（method）：`docs/handoff/window-hold-pointer-2026-11-03.md:1`，Window retreat hold and pointer input milestone：「# Window retreat hold and pointer input milestone」[文本相似候选，待人工确认]。
- 检索线索（observation）：`docs/handoff/window-hold-pointer-2026-11-03.md:7`，Window retreat hold and pointer input milestone：「Cloud reported 420-frame Core scenarios and 15 queue-method cases. Actual macOS input, moving-window feel and visible FPS remain unaccepted. See the task build log for the native compilation result.」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/window-hold-pointer-2026-11-03.md:1`，Window retreat hold and pointer input milestone：「# Window retreat hold and pointer input milestone」[文本相似候选，待人工确认]。

## window-light-sampling｜窗口采色显示器坐标与归属

- 做法：同域AppKit显示器frame，显示器变更和销毁使旧请求失效。
- 条件：云端编译夹具；本机语法解析。
- 观察：云端9项生产类及7项坐标夹具，本机真实副屏/GPU待验。
- 状态：候选源码；可选采色非首版硬门。
- 身份：base bfcb5cbd6a24d9da27ea6fbc19251a1ba8a9e986; patch SHA 97b351a42eee6deb92544692740bf61ec4d56881823f9ad9811d354a828157e9。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/window-sampling-2026-11-02.md:1`，11-02本机语法与云端便携测试；真实副屏、GPU及App待验。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/window-sampling-2026-11-02.md:1`，窗口采色坐标与请求归属：「# 窗口采色坐标与请求归属」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/window-sampling-2026-11-02.md:3`，窗口采色坐标与请求归属：「WindowLighting使用调用方AppKit显示器frame与窗口同域；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/window-sampling-2026-11-02.md:5`，窗口采色坐标与请求归属：「云端生产类便携夹具9项、坐标夹具7项实编实跑；」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/window-sampling-2026-11-02.md:5`，窗口采色坐标与请求归属：「可选采色不提升为首版硬门。」[自动定位候选，需人工核对]。

## present-diagnostics｜每表面presentedTime诊断

- 做法：owned metrics可选计数，独立native allowlist。
- 条件：默认关闭，不累加多个表面fps；云端便携夹具。
- 观察：本机语法解析；真实present样本待验。
- 状态：诊断候选；默认关闭。
- 身份：Runtime SHA 69117fa8f418fbd9cbb5abe2454a4ab4c764945a43fd625c01ea7e2646e6b665。
- 后继：unknown。
- 类型及来源：诊断或来源审查；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/window-sampling-2026-11-02.md:9`，11-02每表面presentedTime候选默认关闭，本机仅语法及SHA。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/window-sampling-2026-11-02.md:9`，窗口采色坐标与请求归属：「同批R141OwnedAppRuntime将既有每表面drawable presentedTime统计接入owned metrics：默认关闭，不新增计时器，不求和各表面fps，preview分支不变，owned physics为null。」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/window-sampling-2026-11-02.md:11`，窗口采色坐标与请求归属：「现有native allowlist精确接纳该参数，默认关闭；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/window-sampling-2026-11-02.md:11`，窗口采色坐标与请求归属：「云端准入正反fixture通过，本机尚未构建或取得真实present样本，不能称50fps通过。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/window-sampling-2026-11-02.md:11`，窗口采色坐标与请求归属：「现有native allowlist精确接纳该参数，默认关闭；」[自动定位候选，需人工核对]。

## render-tv｜显示保真TV策略候选A

- 做法：CPU affine total variation预算2^-20调整至2^-19并追踪。
- 条件：10-17原生离屏限定状态/外观矩阵。
- 观察：advance2旧预算拒绝而候选接受；共同接受态像素一致。
- 状态：候选未合入，完整动态和用户视觉验收开放。
- 身份：具体source identity见主题报告。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/render-fidelity-policy-v2-native-20261017/README.md:1`，10-17候选A有限离屏矩阵；无用户反馈声称，视觉验收开放。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`data/investigations/render-fidelity-policy-v2-native-20261017/README.md:3`，Candidate A 原生离屏限定验证，2026-10-17：「它只把明确版本化的 CPU affine TV 策略从 2^-20 改为 2^-19，并增加追踪。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/render-fidelity-policy-v2-native-20261017/README.md:16`，结果：「baseline 的 advance2 保留原 totalVariationBudget 拒绝，目标哨兵未改变；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/render-fidelity-policy-v2-native-20261017/README.md:16`，结果：「baseline 的 advance2 保留原 totalVariationBudget 拒绝，目标哨兵未改变；advance3–5 是拒绝后的诊断续进。所有六态的 normalized 物理绑定、packed geometry/fields/attributes、实际 Uniforms、resolved staged 相同；共同接受的五态 delivered 相同。已逐字复现旧 b350 观测的 birth/advance1 像素及 packet，原 primitive210 的字词完全匹配；primitive2032 仍接受。每个真实 owner、i」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/render-fidelity-policy-v2-native-20261017/README.md:3`，Candidate A 原生离屏限定验证，2026-10-17：「生产整合、全外观、完整动态循环、GUI、性能和用户视觉接受仍 OPEN。」[自动定位候选，需人工核对]。

## deflated-smooth｜放空运行时轮廓平滑诊断

- 做法：从真实世界稳定后放空，比较渲染前后轮廓角度及面积。
- 条件：每形状240帧稳定＋480帧放空，种子7。
- 观察：treble转角符号交替0.6806→0.5694；预平滑面积减少4.51%。
- 状态：诊断及后续约束建议；采用未知。
- 身份：HEAD d58af7c51e7cc68ca6209c7d4f779d29d22da561。
- 后继：unknown。
- 类型及来源：诊断或来源审查；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/deflated-render-smoothing/README.md:3`，放空运行时折角与面积诊断，报告提出约束；未声明产品合入。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`data/investigations/deflated-render-smoothing/README.md:1`，A7放气态运行时轮廓平滑调查：「# A7放气态运行时轮廓平滑调查」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/deflated-render-smoothing/README.md:5`，结论：「旧`DeflatedSilhouetteAliasingTests`只量`asset.keyframes.deflated`，因此没有覆盖「标准态气球经`PhysicsWorld`放空并稳定后」的运行时形变。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/deflated-render-smoothing/README.md:5`，结论：「本次在HEAD`d58af7c51e7cc68ca6209c7d4f779d29d22da561`复现后，`treble`运行时物理轮廓的转角符号交替率为0.6806，当前生产预平滑后仍为0.5694；」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/deflated-render-smoothing/README.md:7`，结论：「后续候选必须逐环恢复面积，并固定气嘴与接触点，否则即使交替率降低，也会同时缩小复杂形状或移动物理接触位置。」[文本相似候选，待人工确认]。

## donut-kink-test｜donut平滑回归归因

- 做法：追查半径断言采样点与资产颈部改动。
- 条件：9-18历史回归；donut放气轮廓。
- 观察：最远点在气嘴结口，资产颈长14.3→34.0mm；指定范围平滑算法无改动。
- 状态：测试归因；后续处理需回查。
- 身份：26a0db3。
- 后继：deflated-smooth。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/rendermesh-kinks-regression/README.md:3`，09-18测出断言受气嘴资产改变影响，限定所列历史提交区间。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`data/investigations/rendermesh-kinks-regression/README.md:6`，结论（先说结果）：「量的是「预平滑前后、donut 放气态轮廓上离质心最远的那个点，半径缩小了多少」。这个最远点**在改动前后都」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`data/investigations/rendermesh-kinks-regression/README.md:6`，给编排者的建议（不改测试判据、不改产品代码，仅供决策）：「量的是「预平滑前后、donut 放气态轮廓上离质心最远的那个点，半径缩小了多少」。这个最远点**在改动前后都」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/rendermesh-kinks-regression/README.md:86`，结论（先说结果）：「（原值：颈宽17.2mm/主体宽325.7mm=5.3%，颈长14.3mm/主体高309.0mm=4.6%；改后颈长34.0mm=11.0%，颈宽21.0mm=6.4%。）」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/rendermesh-kinks-regression/README.md:16`，给编排者的建议（不改测试判据、不改产品代码，仅供决策）：「这道预平滑测试用例本身**没有**传 `skipping` 参数（对比生产路径决策154之后会跳过气嘴顶点），所以气嘴/结口那」[自动单行原文定位，字段支撑待人工核对]。

## light-occlusion｜窗口边光连续及前窗遮挡

- 做法：按前后顺序裁剪边段，并按距离分配光强；遮挡段限制深度。
- 条件：重叠与内含窗口红绿场景。
- 观察：修复角落换边突变、前窗遮挡及每窗亮度；报告保留红绿数据。
- 状态：历史报告记载修复及红绿；当前启用状态未知。
- 身份：具体提交未知。
- 后继：window-light-sampling。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/window-lighting-continuity/README.md:3`，窗光几何修复与红绿对照；报告未确定今天生产状态。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`data/investigations/window-lighting-continuity/README.md:1`，C4窗口光照连续换边与遮挡：「# C4窗口光照连续换边与遮挡」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/window-lighting-continuity/README.md:7`，真因与修复：「现改为保留`CGWindowListCopyWindowInfo`的前到后顺序：先从后窗各边剪掉前窗覆盖区，再计算所有剩余可见边到气球的距离。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/window-lighting-continuity/README.md:7`，真因与修复：「因此单一最近边保持原亮度，角落不突变也不增亮。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/window-lighting-continuity/README.md:3`，真因与修复：「## 真因与修复」[文本相似候选，待人工确认]。

## edr-offscreen｜EDR高光渲染侧与光照单位

- 做法：离屏MTLTexture预览与readback。
- 条件：锁屏与显示器休眠；无nextDrawable及屏幕EDR能力读数。
- 观察：离屏preview可运行；真实显示器高亮范围未验证。
- 状态：渲染侧历史尝试；用户视觉验收未知。
- 身份：起点 e6749c7；实施HEAD 953f0c0。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/edr-render-side/README.md:1`，09-17锁屏离屏渲染通过，真实显示器EDR未验证。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`data/investigations/edr-render-side/README.md:1`，EDR高光渲染侧 + 决策184 globalLight单位修复：原始数据：「# EDR高光渲染侧 + 决策184 globalLight单位修复：原始数据」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/edr-render-side/README.md:7`，四、测试与构建：「机器锁屏、显示器休眠。全部验证走离屏路径（渲染到`MTLTexture`再`getBytes`），」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/edr-render-side/README.md:154`，环境：「### 2.3 对`--lighting-preview`离屏输出的影响」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/edr-render-side/README.md:1`，EDR高光渲染侧 + 决策184 globalLight单位修复：原始数据：「# EDR高光渲染侧 + 决策184 globalLight单位修复：原始数据」[文本相似候选，待人工确认]。

## donut-1aa8｜Donut dyadic组合r4

- 做法：Release构建后强制串行离屏观察、memo和UV检查。
- 条件：36样本；16次推进World×四子步。
- 观察：已验证观察、memo及UV检查通过；无呈现FPS验收。
- 状态：性能验收开放。
- 身份：source SHA 1aa8e0cb216b7968b839ad1e88130667754a03aed6193e1542391813b9aea6ed。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-performance-1aa8-native/README.md:1`，10-15本机一次Release和离屏观察，性能门明确开放。（报告支持所记阶段结论；当前状态按条目限制）。
- 检索线索（goal）：`data/investigations/donut-performance-1aa8-native/README.md:1`，Donut dyadic composition r4 — native performance observation：「# Donut dyadic composition r4 — native performance observation」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/donut-performance-1aa8-native/README.md:5`，Result：「memo and UV checkers both passed. This remains an observation with performance acceptance OPEN, not an FPS result.」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/donut-performance-1aa8-native/README.md:5`，Result：「memo and UV checkers both passed. This remains an observation with performance acceptance OPEN, not an FPS result.」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/donut-performance-1aa8-native/README.md:1`，Donut dyadic composition r4 — native performance observation：「# Donut dyadic composition r4 — native performance observation」[文本相似候选，待人工确认]。

## donut-afe9｜Donut afe99发布消费验证

- 做法：继承memo、UV、publication检查并离屏观测。
- 条件：512×512 BGRA8 四采样；36行；0 drawable。
- 观察：四项继承检查通过；性能验收开放。
- 状态：独立候选观察；是否采用未知。
- 身份：predecessor SHA 4ac83ede284defaa591bf7fbd94967772cf44cd4aa668ac58dcddc2314045147; source SHA afe99bbbca6a94183d9057a2051f22cb47d7311f952f9030d1d5e929bfa17315。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-performance-afe9-native/README.md:1`，独立来源与前驱，36行、0 drawable及四项检查；验收开放。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/donut-performance-afe9-native/README.md:1`，Donut afe99 native performance validation：「# Donut afe99 native performance validation」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/donut-performance-afe9-native/README.md:10`，Outcome：「- Memo: `PASS_EXACT_PUBLICATION_MEMO_PATTERN`」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/donut-performance-afe9-native/README.md:1`，Donut afe99 native performance validation：「# Donut afe99 native performance validation」[文本相似候选，待人工确认]。
- 检索线索（status）：`data/investigations/donut-performance-afe9-native/README.md:1`，Donut afe99 native performance validation：「# Donut afe99 native performance validation」[文本相似候选，待人工确认]。

## normal-capture-r3｜法线一致性及颈部高光离屏捕获

- 做法：double-accumulation chart-normal策略与原始四视图对照。
- 条件：13个认证组件；256×256离屏；未上屏。
- 观察：1418组法线和7779顶点非normal位一致；人工观察颈部亮白条消失。
- 状态：bounded capture；release HOLD、用户视觉验收开放。
- 身份：source SHA 8fe123a0055ba21fe262797cb9b028a7773f4c1d7ae1a05e8968e027fcdf750c。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/owned-renderer-visual-capture-native-r3/README.md:1`，四个离屏视图及法线位比较；人工观察亮条消失，用户视觉验收开放。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/owned-renderer-visual-capture-native-r3/README.md:1`，Coherent-normal native r3: bounded capture completed, release HOLD：「# Coherent-normal native r3: bounded capture completed, release HOLD」[文本相似候选，待人工确认]。
- 检索线索（method）：`data/investigations/owned-renderer-visual-capture-native-r3/README.md:7`，Coherent-normal native r3: bounded capture completed, release HOLD：「NORMAL-COMPARISON-AUDIT.json independently joins the new source policy chart-normal-appearance/2-draw-gradient-coherence-double-accumulation, helper SHA d9842226b90d7e00c68bf87b4546a6f63eb59d1bb574d8a3c09e85e22e3b445d, new App receipt and ABI/profile. All1418native normal pairs e」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/owned-renderer-visual-capture-native-r3/README.md:7`，Coherent-normal native r3: bounded capture completed, release HOLD：「NORMAL-COMPARISON-AUDIT.json independently joins the new source policy chart-normal-appearance/2-draw-gradient-coherence-double-accumulation, helper SHA d9842226b90d7e00c68bf87b4546a6f63eb59d1bb574d8a3c09e85e22e3b445d, new App receipt and ABI/profile. All1418native normal pairs e」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/owned-renderer-visual-capture-native-r3/README.md:1`，Coherent-normal native r3: bounded capture completed, release HOLD：「# Coherent-normal native r3: bounded capture completed, release HOLD」[自动定位候选，需人工核对]。

## neck-squeeze｜颈结口挤压下膨胀

- 做法：限制标准帧颈根宽、结口后三边及各站横向宽度。
- 条件：七形状三档挤压；离屏。
- 观察：结口宽增幅由321%至707%降至1.7%至9.2%。
- 状态：历史实现报告；当前启用状态未知。
- 身份：具体提交未知。
- 后继：nozzle-3d。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/nozzle-knot-under-squeeze/README.md:1`，七形状三档的结口宽度离屏测量；当前生产启用情况未知。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/nozzle-knot-under-squeeze/README.md:1`，气嘴、颈、结口：挤压下的膨胀、各形状不统一、边界姿态下的自激扭动：「# 气嘴、颈、结口：挤压下的膨胀、各形状不统一、边界姿态下的自激扭动」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/nozzle-knot-under-squeeze/README.md:12`，0. 一句话结论：「| 第2条 结口之后也膨胀 | 结口宽是按**当前**颈根宽乘比例算的，而挤压把颈根撑成喇叭口（round 从上压 0.90 档 +815%），结口宽就跟着涨到 87 mm | 结口宽基准封顶在资产标准帧的颈根宽；结口之后三条边按关键形态封顶；颈逐站横向封顶 | 结口宽增幅 +321 到 +707% → **+1.7 到 +9.2%**（七形状三档） |」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/nozzle-knot-under-squeeze/README.md:12`，0. 一句话结论：「| 第2条 结口之后也膨胀 | 结口宽是按**当前**颈根宽乘比例算的，而挤压把颈根撑成喇叭口（round 从上压 0.90 档 +815%），结口宽就跟着涨到 87 mm | 结口宽基准封顶在资产标准帧的颈根宽；结口之后三条边按关键形态封顶；颈逐站横向封顶 | 结口宽增幅 +321 到 +707% → **+1.7 到 +9.2%**（七形状三档） |」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/nozzle-knot-under-squeeze/README.md:12`，0. 一句话结论：「| 第2条 结口之后也膨胀 | 结口宽是按**当前**颈根宽乘比例算的，而挤压把颈根撑成喇叭口（round 从上压 0.90 档 +815%），结口宽就跟着涨到 87 mm | 结口宽基准封顶在资产标准帧的颈根宽；结口之后三条边按关键形态封顶；颈逐站横向封顶 | 结口宽增幅 +321 到 +707% → **+1.7 到 +9.2%**（七形状三档） |」[自动单行原文定位，字段支撑待人工核对]。

## shape-response-1103｜形态响应与性能证据

- 做法：形态响应采用1.2.2子步速率，在保存退出点加入有界计时。
- 条件：两源消息补丁；云端8个方法case。
- 观察：临时源输出哈希符合，实际交互及呈现FPS待验。
- 状态：当时工作树未提交；当前启用未知。
- 身份：Runtime SHA 65566f4f9d409fe7a7d375a793144acecd13c9ddd109859f2d7a7136dbbb86cd; SoftBalloon SHA 8d90be5d55a096359760217de0c6ef5740d5757e3fa556b7ba8f1f8b918b6251。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/shape-performance-2026-11-03.md:1`，消息补丁当时未提交，云端方法检查，本机实际操作和帧率待验。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`docs/handoff/shape-performance-2026-11-03.md:1`，Shape response and performance evidence milestone：「# Shape response and performance evidence milestone」[文本相似候选，待人工确认]。
- 检索线索（method）：`docs/handoff/shape-performance-2026-11-03.md:5`，Shape response and performance evidence milestone：「SoftBalloon interprets shape response using the 1.2.2 substep rate. Cloud reported eight method cases. The task build log records native build results. Actual macOS interaction, perceived shape response and presented FPS remain unaccepted.」[文本相似候选，待人工确认]。
- 检索线索（observation）：`docs/handoff/shape-performance-2026-11-03.md:5`，Shape response and performance evidence milestone：「SoftBalloon interprets shape response using the 1.2.2 substep rate. Cloud reported eight method cases. The task build log records native build results. Actual macOS interaction, perceived shape response and presented FPS remain unaccepted.」[文本相似候选，待人工确认]。
- 检索线索（status）：`docs/handoff/shape-performance-2026-11-03.md:1`，Shape response and performance evidence milestone：「# Shape response and performance evidence milestone」[文本相似候选，待人工确认]。

## donut-4d15｜Donut编码性能4d15

- 做法：UInt64.bigEndian单次append替换8次标量append。
- 条件：512×512四采样，36请求与16次推进。
- 观察：观察/memo/UV/publication检查通过，0 drawable。
- 状态：性能与发布验收开放。
- 身份：base 56f7ed460528f03d467cfbb6a4fe17acf4c42370283fb351d8d7ba3ca0336ab3; source 4d15fefe39d81af58ac047bb0af68af06f4dc757e3335cad408b0c66e72bd71e。
- 后继：donut-4ac8。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-performance-4d15-native/README.md:1`，UInt64编码变化、36请求离屏和四检查；性能及release门开放。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/donut-performance-4d15-native/README.md:1`，Donut 4d15 native performance observation：「# Donut 4d15 native performance observation」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/donut-performance-4d15-native/README.md:5`，Donut 4d15 native performance observation：「The candidate changes active `SelectedHoleMappedMeshV5.Encoding.u` from eight scalar byte appends to one synchronous append of `UInt64.bigEndian` memory through `withUnsafeBytes`;」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/donut-performance-4d15-native/README.md:7`，Donut 4d15 native performance observation：「the full App UI and daily route were not run. Observation, memo, UV, and publication-pattern checkers all passed. Performance and release acceptance remain open.」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/donut-performance-4d15-native/README.md:1`，Donut 4d15 native performance observation：「# Donut 4d15 native performance observation」[文本相似候选，待人工确认]。

## donut-4ac8｜Donut组合r6

- 做法：两处实现叶及身份生成组成候选。
- 条件：Release重建，36次离屏绘制与16次World推进。
- 观察：四项检查通过，0 drawable。
- 状态：性能验收开放。
- 身份：parent 4d15fefe39d81af58ac047bb0af68af06f4dc757e3335cad408b0c66e72bd71e; source 4ac83ede284defaa591bf7fbd94967772cf44cd4aa668ac58dcddc2314045147。
- 后继：donut-afe9。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-performance-4ac8-native/README.md:1`，r6两个实现叶，36离屏draw和四检查；0 drawable。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/donut-performance-4ac8-native/README.md:1`，Donut r6 native Release offscreen observation：「# Donut r6 native Release offscreen observation」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/donut-performance-4ac8-native/README.md:1`，Donut r6 native Release offscreen observation：「# Donut r6 native Release offscreen observation」[文本相似候选，待人工确认]。
- 检索线索（observation）：`data/investigations/donut-performance-4ac8-native/README.md:7`，Run and checkers：「One mandatory Release rebuild and one supplied offscreen controller run completed: 36 draws, 16 advancing World calls, four substeps each, zero presented drawables. The controller asserted the executed capture source identity. All four supplied checkers pass: observation, memo, U」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/donut-performance-4ac8-native/README.md:1`，Donut r6 native Release offscreen observation：「# Donut r6 native Release offscreen observation」[文本相似候选，待人工确认]。

## donut-a9d3｜Donut性能观察r1

- 做法：Round与Donut静止和推进离屏观察。
- 条件：每种条件启动1次、稳定8次，共36行。
- 观察：Release构建及一次观察完成，0 drawable。
- 状态：性能验收开放。
- 身份：base 78e1aaf3e8df95d47716ac07eae0d408b6f7246f1a89ff906ddd70677ec1849f; source a9d33f30d8f396e91866bfcd32a9dee226f6baddfb14825fee367d75c50bef20。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-performance-a9d3-native/README.md:1`，r1独立来源一次Release及36行离屏；性能门开放。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/donut-performance-a9d3-native/README.md:1`，Donut performance observation r1 — a9d33：「# Donut performance observation r1 — a9d33」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/donut-performance-a9d3-native/README.md:5`，Result：「The only native run used source identity `a9d33f30d8f396e91866bfcd32a9dee226f6baddfb14825fee367d75c50bef20` (baseline `78e1aaf3e8df95d47716ac07eae0d408b6f7246f1a89ff906ddd70677ec1849f`). Packet `BalloonSpace-Donut-performance-observation-r1-sourceonly-20261015.tar.xz` from Drive 」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/donut-performance-a9d3-native/README.md:7`，Result：「one `--performance-observation-offscreen-v1` call completed in 37.047 s with status `OBSERVATIONS_COMPLETE_ACCEPTANCE_OPEN`. It produced 36 rows (nine per Round/Donut × unchanged/advancing case) and 16 advancing World calls. Binary: 25,638,624 bytes, SHA-256 `7a7d63e246e88bf7d0cc」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/donut-performance-a9d3-native/README.md:1`，Donut performance observation r1 — a9d33：「# Donut performance observation r1 — a9d33」[文本相似候选，待人工确认]。

## donut-da76｜Donut da76性能对照

- 做法：独立cache重建后运行离屏控制器。
- 条件：36样本、16次World和64子步。
- 观察：Release构建及观察exit0；0 drawable。
- 状态：一次离屏观察完成，性能验收未知，需核报告后续检查结果。
- 身份：source da76fa135ab84e2c9bb1c8200083eac619afad6ee575868607fe0ae1027043d7。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-performance-da76-native/README.md:1`，run03独立来源，Release及36样本/64子步；未呈现。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/donut-performance-da76-native/README.md:1`，Preserved previous failures：「# Donut performance comparison: da76」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`data/investigations/donut-performance-da76-native/README.md:5`，Current result — run 03：「Target source identity is `da76fa135ab84e2c9bb1c8200083eac619afad6ee575868607fe0ae1027043d7`. The sealed archive is Drive file `1421RTA7nmZZYbMnrhn_ZJvbG_iBPERyj`, 5,770,580 bytes, SHA-256 `54b5081fd4906b9adc4f0ed0f11ee9170c916b75ffac45734f9adff75bd42b88`;」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/donut-performance-da76-native/README.md:7`，Current result — run 03：「A fresh task cache was used (no reuse receipt, no prior binary). The normal reviewed Release build passed in 319.608 s. Its da76 binary is 25,673,008 bytes, SHA-256 `b78b88b346f75d15db3988bb3f6368850abec0ef112b40cf5925f686f7840585`. The sole `--performance-observation-offscreen-v」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/donut-performance-da76-native/README.md:1`，Donut performance comparison: da76：「# Donut performance comparison: da76」[文本相似候选，待人工确认]。

## donut-f381｜Donut CPU组合证明复用

- 做法：校验封装组合闭包并Release构建离屏运行。
- 条件：精确509文件、272规范化源文件及7个变化叶。
- 观察：闭包、构建和一次观察完成；指定检查器留开放门。
- 状态：性能验收开放。
- 身份：source f3811370a03db52dd0cb5585b55e6cf38dc08852e2d6f19ab016aef66e30b09d。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-performance-f381-native/README.md:1`，CPU组合闭包比较与一次本机离屏；性能验收开放。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/donut-performance-f381-native/README.md:1`，Donut CPU composition proof reuse — f381 native run：「# Donut CPU composition proof reuse — f381 native run」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/donut-performance-f381-native/README.md:5`，Result：「Source identity `f3811370a03db52dd0cb5585b55e6cf38dc08852e2d6f19ab016aef66e30b09d` passed the sealed package's `verify_composition.py` closure comparison and one local Release build. The one `--performance-observation-offscreen-v1` run completed successfully. This is a native pro」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/donut-performance-f381-native/README.md:1`，Donut CPU composition proof reuse — f381 native run：「# Donut CPU composition proof reuse — f381 native run」[文本相似候选，待人工确认]。
- 检索线索（status）：`data/investigations/donut-performance-f381-native/README.md:1`，Donut CPU composition proof reuse — f381 native run：「# Donut CPU composition proof reuse — f381 native run」[文本相似候选，待人工确认]。

## renderer-component-r1｜owned renderer组件原生构建及运行

- 做法：五个编译阶段和一个runtime尝试。
- 条件：413个载体成员，独立监督与结束核验。
- 观察：编译五阶段通过；runtime SIGTRAP且无完成事务，原因未知。
- 状态：运行状态未知，未重试。
- 身份：Drive 1O3Ei1y5Xx9thE-Yy-bsQkDLdvxK。
- 后继：visual-r1。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/owned-renderer-component-native-r1/README.md:1`，五个编译阶段通过，唯一runtime SIGTRAP，原因及GPU最终状态未知。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/owned-renderer-component-native-r1/README.md:1`，Fresh owned renderer component native campaign r1：「# Fresh owned renderer component native campaign r1」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/owned-renderer-component-native-r1/README.md:5`，Fresh owned renderer component native campaign r1：「The single runtime attempt stopped at UNKNOWN_RUNTIME_TERMINAL: child signal 5 (-5/SIGTRAP), 1.104721125 s, reaped;」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/owned-renderer-component-native-r1/README.md:5`，Fresh owned renderer component native campaign r1：「The single runtime attempt stopped at UNKNOWN_RUNTIME_TERMINAL: child signal 5 (-5/SIGTRAP), 1.104721125 s, reaped;」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/owned-renderer-component-native-r1/README.md:1`，Fresh owned renderer component native campaign r1：「# Fresh owned renderer component native campaign r1」[文本相似候选，待人工确认]。

## visual-r1｜组件视觉捕获r1

- 做法：使用13个固定库产品重链接App。
- 条件：643文件固定目标。
- 观察：编译器三元表达式解析失败；未进入runtime。
- 状态：历史失败；r2后继。
- 身份：source identity见报告。
- 后继：visual-r2。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/owned-renderer-visual-capture-native-r1/README.md:1`，组件载体就绪后App编译失败，未进入运行或GPU。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/owned-renderer-visual-capture-native-r1/README.md:1`，Owned renderer visual capture native r1: App compile failure：「# Owned renderer visual capture native r1: App compile failure」[文本相似候选，待人工确认]。
- 检索线索（method）：`data/investigations/owned-renderer-visual-capture-native-r1/README.md:3`，Owned renderer visual capture native r1: App compile failure：「The authorized inline connector transport verified the original carrier and all three one-shot materialization stages. The target is exactly 643 files / 17,209,007 bytes. The single App relink imported exactly the original 13 receipt-pinned library products and failed with compil」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/owned-renderer-visual-capture-native-r1/README.md:3`，Owned renderer visual capture native r1: App compile failure：「The authorized inline connector transport verified the original carrier and all three one-shot materialization stages. The target is exactly 643 files / 17,209,007 bytes. The single App relink imported exactly the original 13 receipt-pinned library products and failed with compil」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/owned-renderer-visual-capture-native-r1/README.md:1`，Owned renderer visual capture native r1: App compile failure：「# Owned renderer visual capture native r1: App compile failure」[文本相似候选，待人工确认]。

## visual-r2｜组件视觉捕获r2

- 做法：验证700文件与源/工具链/资源门后调用App。
- 条件：自动审批在创建进程前拒绝启动。
- 观察：无App进程与捕获；拒绝原因是当时构建禁令未撤销。
- 状态：该阶段阻断；r3后继已取得捕获。
- 身份：source identity见报告。
- 后继：normal-capture-r3。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/owned-renderer-visual-capture-native-r2/README.md:1`，自动审核在创建App进程前拒绝，无GPU及图像；是历史状态。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/owned-renderer-visual-capture-native-r2/README.md:1`，Visual capture native r2: App launch blocked before process creation：「# Visual capture native r2: App launch blocked before process creation」[文本相似候选，待人工确认]。
- 检索线索（method）：`data/investigations/owned-renderer-visual-capture-native-r2/README.md:3`，Visual capture native r2: App launch blocked before process creation：「The exact331,812-byte carrier and all bootstrap/extractor/delta gates passed. Full target700files/17,833,532bytes verified. Fresh source/toolchain/driver/original13product/process/resource guards passed. The single App launcher tool call was rejected by automatic approval review 」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/owned-renderer-visual-capture-native-r2/README.md:1`，Visual capture native r2: App launch blocked before process creation：「# Visual capture native r2: App launch blocked before process creation」[文本相似候选，待人工确认]。
- 检索线索（status）：`data/investigations/owned-renderer-visual-capture-native-r2/README.md:1`，Visual capture native r2: App launch blocked before process creation：「# Visual capture native r2: App launch blocked before process creation」[文本相似候选，待人工确认]。

## mtoon｜MToon10兼容资产

- 做法：保留可编辑折射源，VRoid/VRM以半透明色和轮廓高光兼容。
- 条件：用户10-27同意折射非高优先。
- 观察：host测试；token exchange超时。
- 状态：兼容路线，Unity执行未知。
- 身份：Drive 1tPimeSF96lD44z8M9ZIDU5j9MJh31lL1。
- 后继：unknown。
- 类型及来源：组件或准备工作；云端研究者回执的报告转述。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:3`，云端人工回执记载MToon兼容、用户同意及host测试；原消息未独立读取。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:9`，10/20–29 云端材料与资产方案谱系增补：「|MToon10兼容|保可编辑折射源，VRoid/VRM用半透明颜色/轮廓高光兼容|用户10/27明确同意，折射非高优先；1tPimeSF96lD44z8M9ZIDU5j9MJh31lL1，无登录准备1NK6QaZJoiuVFm0zFjU7C0yQfvhfjOmhu|不承诺折射/厚吸收等价；host测试非Unity执行，token exchange超时为技术阻断非用户拒绝|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:9`，10/20–29 云端材料与资产方案谱系增补：「|MToon10兼容|保可编辑折射源，VRoid/VRM用半透明颜色/轮廓高光兼容|用户10/27明确同意，折射非高优先；1tPimeSF96lD44z8M9ZIDU5j9MJh31lL1，无登录准备1NK6QaZJoiuVFm0zFjU7C0yQfvhfjOmhu|不承诺折射/厚吸收等价；host测试非Unity执行，token exchange超时为技术阻断非用户拒绝|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:9`，10/20–29 云端材料与资产方案谱系增补：「|MToon10兼容|保可编辑折射源，VRoid/VRM用半透明颜色/轮廓高光兼容|用户10/27明确同意，折射非高优先；1tPimeSF96lD44z8M9ZIDU5j9MJh31lL1，无登录准备1NK6QaZJoiuVFm0zFjU7C0yQfvhfjOmhu|不承诺折射/厚吸收等价；host测试非Unity执行，token exchange超时为技术阻断非用户拒绝|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:9`，10/20–29 云端材料与资产方案谱系增补：「|MToon10兼容|保可编辑折射源，VRoid/VRM用半透明颜色/轮廓高光兼容|用户10/27明确同意，折射非高优先；1tPimeSF96lD44z8M9ZIDU5j9MJh31lL1，无登录准备1NK6QaZJoiuVFm0zFjU7C0yQfvhfjOmhu|不承诺折射/厚吸收等价；host测试非Unity执行，token exchange超时为技术阻断非用户拒绝|」[自动单行原文定位，字段支撑待人工核对]。
- 待核：用户同意由云端回执转述，原始消息未独立读取。

## round-direct-pressure｜Round直接压力与固定气量

- 做法：20Pa薄壳加载至283Pa，再试固定气量卸载。
- 条件：按历史回执的Round三维wall。
- 观察：197.734Pa最后记录无自交；283Pa厚壁自交。
- 状态：该厚壁加载失败；固定气量非开口放气。
- 身份：Drive 16i_r7meRc_E6nj_8HYfuGlfeKbFP5rPY; 1NOnFvEOuFF4Cla2qeWwtNjBI5PMxsZ_6。
- 后继：round-quality。
- 类型及来源：尝试或候选，采用状态以status为准；云端研究者回执的报告转述。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:3`，云端回执记录直接压力和固定气量实验；283Pa厚壁自交。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:10`，10/20–29 云端材料与资产方案谱系增补：「|Round直接压力/固定气量D|20Pa薄壳平衡至283Pa；固定气量试卸载|最后wall不自交197.734Pa；16i_r7meRc_E6nj_8HYfuGlfeKbFP5rPY、1NOnFvEOuFF4Cla2qeWwtNjBI5PMxsZ_6、18JSqNCUt6asjrAZGL9cOlj7mBxM0OvjM|283Pa厚壁自交真实失败；中面平衡非厚壁合法；90%/70%固定气量非开口放气，45%非平衡|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:10`，10/20–29 云端材料与资产方案谱系增补：「|Round直接压力/固定气量D|20Pa薄壳平衡至283Pa；固定气量试卸载|最后wall不自交197.734Pa；16i_r7meRc_E6nj_8HYfuGlfeKbFP5rPY、1NOnFvEOuFF4Cla2qeWwtNjBI5PMxsZ_6、18JSqNCUt6asjrAZGL9cOlj7mBxM0OvjM|283Pa厚壁自交真实失败；中面平衡非厚壁合法；90%/70%固定气量非开口放气，45%非平衡|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:10`，10/20–29 云端材料与资产方案谱系增补：「固定气量试卸载|最后wall不自交197.734Pa；」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:10`，10/20–29 云端材料与资产方案谱系增补：「|Round直接压力/固定气量D|20Pa薄壳平衡至283Pa；固定气量试卸载|最后wall不自交197.734Pa；16i_r7meRc_E6nj_8HYfuGlfeKbFP5rPY、1NOnFvEOuFF4Cla2qeWwtNjBI5PMxsZ_6、18JSqNCUt6asjrAZGL9cOlj7mBxM0OvjM|283Pa厚壁自交真实失败；中面平衡非厚壁合法；90%/70%固定气量非开口放气，45%非平衡|」[自动单行原文定位，字段支撑待人工核对]。

## round-quality｜P参考与quality-shell

- 做法：P参考开口放气，trilinear/C1粗载体映射高分辨显示。
- 条件：1696点载体映射139558显示点。
- 观察：五步2.623秒、115.75MiB；粗载体与fine能量等价未知。
- 状态：用户选择由云端人工回执转述，原始消息待核；用户选P参考；真实完整放气仍需后续证据。
- 身份：Drive 1mn2x35izeWr5E2FmMiYZq_ynpDFXmUjA; 1hSfplf4aORx6cQU2BO1tGqGCFwvzuH16。
- 后继：round-gent。
- 类型及来源：尝试或候选，采用状态以status为准；云端研究者回执的报告转述。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:5`，P参考和质量壳结果来自云端人工回执；用户选择原话未回源。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:11`，10/20–29 云端材料与资产方案谱系增补：「|P参考→open-vent→trilinear/C1→quality-shell|真实放气及降计算，1696点载体映射139558显示点|五步2.623s/115.75MiB；1mn2x35izeWr5E2FmMiYZq_ynpDFXmUjA、12Dk_GqNkJx3_LUiIKWw8uYlyPMu3Pvy_、1hSfplf4aORx6cQU2BO1tGqGCFwvzuH16|早两细残差.04646/.0152856N仅投影收敛；粗载体非fine能量等价，仍近P非扁D。用户10/27已选P参考且D/P可调，不再等待选择|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:11`，10/20–29 云端材料与资产方案谱系增补：「|P参考→open-vent→trilinear/C1→quality-shell|真实放气及降计算，1696点载体映射139558显示点|五步2.623s/115.75MiB；1mn2x35izeWr5E2FmMiYZq_ynpDFXmUjA、12Dk_GqNkJx3_LUiIKWw8uYlyPMu3Pvy_、1hSfplf4aORx6cQU2BO1tGqGCFwvzuH16|早两细残差.04646/.0152856N仅投影收敛；粗载体非fine能量等价，仍近P非扁D。用户10/27已选P参考且D/P可调，不再等待选择|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:11`，10/20–29 云端材料与资产方案谱系增补：「|P参考→open-vent→trilinear/C1→quality-shell|真实放气及降计算，1696点载体映射139558显示点|五步2.623s/115.75MiB；1mn2x35izeWr5E2FmMiYZq_ynpDFXmUjA、12Dk_GqNkJx3_LUiIKWw8uYlyPMu3Pvy_、1hSfplf4aORx6cQU2BO1tGqGCFwvzuH16|早两细残差.04646/.0152856N仅投影收敛；粗载体非fine能量等价，仍近P非扁D。用户10/27已选P参考且D/P可调，不再等待选择|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:11`，10/20–29 云端材料与资产方案谱系增补：「|P参考→open-vent→trilinear/C1→quality-shell|真实放气及降计算，1696点载体映射139558显示点|五步2.623s/115.75MiB；1mn2x35izeWr5E2FmMiYZq_ynpDFXmUjA、12Dk_GqNkJx3_LUiIKWw8uYlyPMu3Pvy_、1hSfplf4aORx6cQU2BO1tGqGCFwvzuH16|早两细残差.04646/.0152856N仅投影收敛；粗载体非fine能量等价，仍近P非扁D。用户10/27已选P参考且D/P可调，不再等待选择|」[自动单行原文定位，字段支撑待人工核对]。
- 待核：用户决定在云端人工回执转述；原话需按回执来源核实。

## round-gent｜Round Gent材料与参考后继

- 做法：改变材料与制造参考继续N/MAX及卸载。
- 条件：历史回执有限加载。
- 观察：N15.2744L、MAX43.0048L及425×516mm；与艺术424×649有差异。
- 状态：卸载14 accepted后颈肩接触缺口停止该实验。
- 身份：Drive 1uJ6j8y0Tpd92G2HTYrfhCUhjcXS94uQJ；1zyPZTuUf53ROAgBdIHdh3KNff1peYDuu；1VNnzwZNj7Wh8ne3x1z5t17XC3O3B2wds。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；云端研究者回执的报告转述。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:13`，N/MAX体积及三项Drive ID逐字核对；结论由人工回执转述。（报告转述）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:13`，10/20–29 云端材料与资产方案谱系增补：「|Gent Round后继|改变材料/参考继续N/MAX与D卸载|N15.2744L/MAX43.0048L、425×516mm；1uJ6j8y0Tpd92G2HTYrfhCUhjcXS94uQJ、1zyPZTuUf53ROAgBdIHdh3KNff1peYDuu、1VNnzwZNj7Wh8ne3x1z5t17XC3O3B2wds|艺术424×649未符合，卸载14accepted颈/肩表示接触缺口停止此实验；全wall barrier保留，局部tetra只是充分捷径非免检|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:13`，10/20–29 云端材料与资产方案谱系增补：「|Gent Round后继|改变材料/参考继续N/MAX与D卸载|N15.2744L/MAX43.0048L、425×516mm；1uJ6j8y0Tpd92G2HTYrfhCUhjcXS94uQJ、1zyPZTuUf53ROAgBdIHdh3KNff1peYDuu、1VNnzwZNj7Wh8ne3x1z5t17XC3O3B2wds|艺术424×649未符合，卸载14accepted颈/肩表示接触缺口停止此实验；全wall barrier保留，局部tetra只是充分捷径非免检|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:13`，10/20–29 云端材料与资产方案谱系增补：「|Gent Round后继|改变材料/参考继续N/MAX与D卸载|N15.2744L/MAX43.0048L、425×516mm；1uJ6j8y0Tpd92G2HTYrfhCUhjcXS94uQJ、1zyPZTuUf53ROAgBdIHdh3KNff1peYDuu、1VNnzwZNj7Wh8ne3x1z5t17XC3O3B2wds|艺术424×649未符合，卸载14accepted颈/肩表示接触缺口停止此实验；全wall barrier保留，局部tetra只是充分捷径非免检|」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:13`，10/20–29 云端材料与资产方案谱系增补：「1uJ6j8y0Tpd92G2HTYrfhCUhjcXS94uQJ、1zyPZTuUf53ROAgBdIHdh3KNff1peYDuu、1VNnzwZNj7Wh8ne3x1z5t17XC3O3B2wds|艺术424×649未符合，卸载14accepted颈/肩表示接触缺口停止此实验；」[自动定位候选，需人工核对]。

## 3d-thickness｜法线厚度和shader桥

- 做法：h0/J法线厚度与物理伸长场绑定显示。
- 条件：N态数据和端点检查。
- 观察：物理wall漂移+0.043%，display -0.328%；嘴部与z≤7mm失效区保留。
- 状态：端点有限证据；全路径和标定待核。
- 身份：Drive 13pCnIDkWKlD-TXoP4ZzyjuU1n4w7dALw。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；云端研究者回执的报告转述。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:17`，云端回执记录h0/J端点漂移与失效区；不是全路径。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:19`，后续路线及用户决策纠正：「8. **h0/J法线厚度＋shader桥**：替代wall-volume proxy，N物理wall漂移+0.043%/display−0.328%，原嘴固定；」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:19`，后续路线及用户决策纠正：「8. **h0/J法线厚度＋shader桥**：替代wall-volume proxy，N物理wall漂移+0.043%/display−0.328%，原嘴固定；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:19`，后续路线及用户决策纠正：「8. **h0/J法线厚度＋shader桥**：替代wall-volume proxy，N物理wall漂移+0.043%/display−0.328%，原嘴固定；」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:19`，后续路线及用户决策纠正：「实际绑定J/主伸长/厚度场，端点clear不等标定/全路径。」[自动定位候选，需人工核对]。

## donut-midwall｜Donut中面细分显示

- 做法：由高精度逐点搬运改为中面细分显示。
- 条件：630526点双wall amount2，8静态slab。
- 观察：旧肩颈映射真实自交；新静态显示比较获批。
- 状态：云端回执称该静态显示比较获批；原始用户消息及全路径待核。
- 身份：Drive 11r5iUTEV309xy9Qw1uXS65Sj_DgVU6UQ; 1-qwualz-ymccuYTNd9h51XPdp4yG3ClN。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；云端研究者回执的报告转述。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:18`，云端回执记录逐点旧映射自交、630526点新显示8静态slab；获批为回执转述。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:20`，后续路线及用户决策纠正：「9. **高精度逐点搬运→中面细分显示**：Donut初9步45.215→84.824mL，旧肩颈映射真自交；」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:20`，后续路线及用户决策纠正：「9. **高精度逐点搬运→中面细分显示**：Donut初9步45.215→84.824mL，旧肩颈映射真自交；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:20`，后续路线及用户决策纠正：「9. **高精度逐点搬运→中面细分显示**：Donut初9步45.215→84.824mL，旧肩颈映射真自交；」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:20`，后续路线及用户决策纠正：「改630526点双wall amount2，8静态slab clear且该显示比较获批，不外推全部状态。」[自动定位候选，需人工核对]。
- 待核：用户获批记录目前为人工回执转述。

## donut-gent64｜Donut Gent大态与实际64 Normal

- 做法：以finite Gent探索至256，后选actual64 Normal。
- 条件：历史256及用户后续选择。
- 观察：256为6.9539L、355.83×284.44mm，艺术355.31×320.35mm。
- 状态：用户选择由云端人工回执转述，原始消息待核；用户选actual64；256转历史大态。
- 身份：Drive 1wEFSQY9R_U1MuZMC4dOiWnldbfvrRYlj; 1WheYhKsMxnlKElBO5tBDbMQJjqQyVTH-。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；云端研究者回执的报告转述。
- 人工复核范围：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:19`，finite Gent256及用户选actual64为云端人工回执转述，原话待核。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:21`，后续路线及用户决策纠正：「10. **Donut finite Gent至256→用户选actual64 Normal**：256有6.9539L/355.83×284.44mm，未达艺术355.31×320.35；」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:21`，后续路线及用户决策纠正：「10. **Donut finite Gent至256→用户选actual64 Normal**：256有6.9539L/355.83×284.44mm，未达艺术355.31×320.35；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:21`，后续路线及用户决策纠正：「10. **Donut finite Gent至256→用户选actual64 Normal**：256有6.9539L/355.83×284.44mm，未达艺术355.31×320.35；」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:21`，后续路线及用户决策纠正：「10. **Donut finite Gent至256→用户选actual64 Normal**：256有6.9539L/355.83×284.44mm，未达艺术355.31×320.35；」[自动定位候选，需人工核对]。
- 待核：用户决定在云端人工回执转述；原话需按回执来源核实。

## hidden-metal｜隐藏Metal性能尝试

- 做法：启动已签名候选并拟采9秒离屏。
- 条件：2026-11-04三次直接启动。
- 观察：均未到native-ready；前两次目录合同拒绝，第三次信号6原因未知。
- 状态：无性能结果。
- 身份：App SHA 59c3f2984606a6ffb26e9a615bb17f4fa279f50d02bd848675d9cf0c087cda2a。
- 后继：render-retry。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/2d-offscreen-metal-20261104/README.md:1`，三次启动均未ready；目录拒绝两次和第三次信号原因未知。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/2d-offscreen-metal-20261104/README.md:1`，2D hidden Metal attempt, 2026-11-04：「# 2D hidden Metal attempt, 2026-11-04」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/2d-offscreen-metal-20261104/README.md:1`，2D hidden Metal attempt, 2026-11-04：「# 2D hidden Metal attempt, 2026-11-04」[文本相似候选，待人工确认]。
- 检索线索（observation）：`data/investigations/2d-offscreen-metal-20261104/README.md:3`，2D hidden Metal attempt, 2026-11-04：「Outcome: no performance result. All three direct launches exited before `native-ready`;」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/2d-offscreen-metal-20261104/README.md:1`，2D hidden Metal attempt, 2026-11-04：「# 2D hidden Metal attempt, 2026-11-04」[文本相似候选，待人工确认]。

## window-edge-anchor｜窗口固定边和比例锚点

- 做法：固定edge及t并贯穿命令、求解、持久化；旧档保留旧偏移。
- 条件：2026-10-01实现阶段，15项专属测试已写。
- 观察：提供四边及输入校验；当时未编译运行。
- 状态：历史实现阶段，后续需核验。
- 身份：source identity未知。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/d1-window-edge-product-2026-10-01/README.md:1`，10-01生产实现与测试已写，当时未编译或运行；后续不可由此推知。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/d1-window-edge-product-2026-10-01/README.md:1`，窗口固定边与比例锚点产品实现：「# 窗口固定边与比例锚点产品实现」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/d1-window-edge-product-2026-10-01/README.md:13`，已实现的接口与贯通：「`ConnectionSnapshot.windowEdgeAnchor`保留原始Double比例，不从Float端点反算。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/d1-window-edge-product-2026-10-01/README.md:3`，窗口固定边与比例锚点产品实现：「未编译、未运行Swift测试、未启动App、未提交Git。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/d1-window-edge-product-2026-10-01/README.md:1`，窗口固定边与比例锚点产品实现：「# 窗口固定边与比例锚点产品实现」[文本相似候选，待人工确认]。

## frame-cap｜退避状态的单帧位移限制

- 做法：帧末限定质心位移。
- 条件：2026-09-17；退避限速窗口及回普通层0.35秒。
- 观察：默认0.040米/帧；范围为特定退避阶段。
- 状态：历史实现，当前启用未知。
- 身份：baseline 147b7a1。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/decision-181-frame-displacement-cap/README.md:1`，09-17限速适用退避及返回普通层0.35秒，非全局；当前状态未知。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/decision-181-frame-displacement-cap/README.md:25`，1. 复现与测量工具：「参考试验 A 到 E 的单帧位移**无法从仓库内探针量到**（`ReferenceExperiments` 直接调 `SoftBalloon.substep`，」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`data/investigations/decision-181-frame-displacement-cap/README.md:8`，0. 一句话：「单帧质心位移上限落在 `PhysicsWorld.clampFrameDisplacement()`（`Sources/BalloonCore/PhysicsWorld.swift:737`），」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/decision-181-frame-displacement-cap/README.md:10`，0. 一句话：「（`Sources/BalloonCore/PhysicsSettings.swift:176`，默认 0.040 m/帧）。」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/decision-181-frame-displacement-cap/README.md:1`，决策181「单帧位移上限」：实施与原始数据（2026-09-17 夜间）：「# 决策181「单帧位移上限」：实施与原始数据（2026-09-17 夜间）」[文本相似候选，待人工确认]。

## dock-0930｜自动隐藏Dock保护原型

- 做法：CG窗口矩形加后台AXList候选，输入保护独立物理开关。
- 条件：2026-09-30；锁屏probe无法取得屏幕。
- 观察：旧CG策略部分门通过；新AX sampler当时未编译且实机待验。
- 状态：历史候选；后续R27/R28。
- 身份：source identity未知。
- 后继：dock-r27。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/dock-2026-09-30/README.md:1`，AX采样候选和旧CG路径；旧文中真实Dock验证尚待。（历史阶段报告支持；当前状态未外推）。
- 检索线索（goal）：`data/investigations/dock-2026-09-30/README.md:30`，待验收：「解锁且用户方便时，使用原生窗口元数据核对自动隐藏Dock在左、下、右方向和各屏幕展开/隐藏时的背景栏矩形，特别检查只剩窄边的隐藏状态以及长度较短的Dock；」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/dock-2026-09-30/README.md:7`，约定与实现：「实机build2展开时Dock的CGWindowID40仍为整屏容器，因此新增后台原生AXList容器自身Position/Size候选，不读取或合并hover图标几何。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/dock-2026-09-30/README.md:46`，暂停前新增状态：「新后台AXSampler、currentDockDiagnostics及3条纯绑定测试未编译、未运行；」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/dock-2026-09-30/README.md:1`，自动隐藏Dock修复审查：「# 自动隐藏Dock修复审查」[文本相似候选，待人工确认]。

## donut-e5af｜Donut纹理绘制及普通光栅后继

- 做法：先按原生绘制seam再修recipe执行普通光栅。
- 条件：run-02及run-06同主题独立尝试。
- 观察：run-02在纹理draw seam拒绝；run-06离屏Metal draw通过，云端复核待。
- 状态：run-02拒绝；run-06在不同源码组合下native PASS，报告时独立云端postcheck待完成。
- 身份：run-02 source e5af649e27b9c8002e37e50d45ca1383c277075f62684f68881014d817cc368c；run-06 base 69a632411496ea9dbf245d3925af4045819b6c65b85da22da3fcc683d1c55406 + five-leaf overlay，source 8d9fbf7bd310b47f5f54383291390e05846b20a653ee52e449da24056ee240be，binary b296fe13d5cba7fea09293f891911bcce2d08312274e32c3c87818d56ccb5c61。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-app-metal-offscreen-e5af649e/README.md:1`，run-02与run-06不是相同源码：run-06为69a632基底加五叶overlay，8d9f候选；各自结果及时点状态分别记录。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/donut-app-metal-offscreen-e5af649e/README.md:1`，Donut App/offscreen native smoke：「# Donut App/offscreen native smoke」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/donut-app-metal-offscreen-e5af649e/README.md:18`，Run 06: ordinary-raster native smoke：「A recipe-only scope correction preserved the run-05 failure and allowed the strict verifier to check only the four BalloonSpace product roots while separately reporting the same seven outside files. Run-06 applied the reviewed five-leaf overlay in run-02/product, passed the 223-p」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/donut-app-metal-offscreen-e5af649e/README.md:18`，Run 06: ordinary-raster native smoke：「A recipe-only scope correction preserved the run-05 failure and allowed the strict verifier to check only the four BalloonSpace product roots while separately reporting the same seven outside files. Run-06 applied the reviewed five-leaf overlay in run-02/product, passed the 223-p」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/donut-app-metal-offscreen-e5af649e/README.md:1`，Donut App/offscreen native smoke：「# Donut App/offscreen native smoke」[文本相似候选，待人工确认]。
- 检索线索（run06_identity）：`data/investigations/donut-app-metal-offscreen-e5af649e/run-06-raster-boundary/FINAL-RESULT.json:3`，run-06来源身份：「  "source_identity": "8d9fbf7bd310b47f5f54383291390e05846b20a653ee52e449da24056ee240be",」[人工读取精确结果回执]。
- 检索线索（run06_outcome）：`data/investigations/donut-app-metal-offscreen-e5af649e/run-06-raster-boundary/README.md:9`，run-06 native smoke：「The one offscreen invocation exited 0 in 68 seconds: 512×512, one submission, two fresh zero-time owner births, 104,369 covered samples, and one native-reported ordinary raster correction.」[人工读取报告；云端后检状态见同一行]。

## donut-1f1｜Donut provider图遍历优化

- 做法：精确邻居过滤取代减去增长visited集。
- 条件：Release和36次512×512离屏绘制。
- 观察：四检查通过；推进case 8/8超16.67ms诊断间隔，0 drawable。
- 状态：性能验收开放。
- 身份：source 1f1fec8c3d85596a33bb94b5e01c325d9f51177ec618b03bc2a78d4bd7e13e6c。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-performance-1f1-native/README.md:1`，provider图遍历变化、36离屏与四检查；性能门开放。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/donut-performance-1f1-native/README.md:1`，Donut provider graph walk r1 — native performance observation：「# Donut provider graph walk r1 — native performance observation」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/donut-performance-1f1-native/README.md:7`，Result：「Source archive: Drive file `11RbYyaEUiHO9vyYK4q8t9VenpJMfeRSD` in Dot folder `1GaEFgUAmCHPVAspTwaa_6Kg4rfQKR1Wx`, 7,022,368 bytes, SHA-256 `5b40c860182a0ef1bd5645825cca629df762d2967884b4741273bbf853465cb6`. The independent local receipt verifies 835/835 archive members, 834/834 p」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/donut-performance-1f1-native/README.md:14`，Observation：「- The Round and Donut advancing World calls each exceeded the 16.67 ms diagnostic interval in 8/8 steady samples; advancing Donut batches also exceeded it in 8/8. Unchanged Donut batches exceeded it in 0/8. The interval check is service-time evidence, not guaranteed minimum FPS.」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/donut-performance-1f1-native/README.md:1`，Donut provider graph walk r1 — native performance observation：「# Donut provider graph walk r1 — native performance observation」[文本相似候选，待人工确认]。

## donut-56f7｜Donut 56f7组合候选

- 做法：固定来源组合及有限离屏观察。
- 条件：36 draw、16 World、每次四子步。
- 观察：三检查通过；无呈现drawable。
- 状态：性能验收开放。
- 身份：1aa8e0cb216b7968b839ad1e88130667754a03aed6193e1542391813b9aea6ed→56f7ed460528f03d467cfbb6a4fe17acf4c42370283fb351d8d7ba3ca0336ab3。
- 后继：donut-4d15。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/donut-performance-56f7-native/README.md:1`，独立源码身份、36次绘制及三检查，性能门开放。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/donut-performance-56f7-native/README.md:1`，Donut performance native observation — 56f7：「# Donut performance native observation — 56f7」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/donut-performance-56f7-native/README.md:1`，Donut performance native observation — 56f7：「# Donut performance native observation — 56f7」[文本相似候选，待人工确认]。
- 检索线索（observation）：`data/investigations/donut-performance-56f7-native/README.md:13`，Source and execution：「- Observation: 36 draws (9 per case), 8 steady samples per case, 16 advancing World calls, exactly four substeps per call, zero presented drawables. Full App UI, daily route and gate contention were not run.」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/donut-performance-56f7-native/README.md:1`，Donut performance native observation — 56f7：「# Donut performance native observation — 56f7」[文本相似候选，待人工确认]。

## edr-feedback｜EDR默认亮度与高光反馈

- 做法：先核用户反馈与生产色彩空间及元数据。
- 条件：2026-10-01，两台不同屏幕Mac。
- 观察：用户反馈整体变暗且高光未超paper white；因素未分别实测。
- 状态：低优先待研究。
- 身份：Swift baseline cd3feda；主线714bf8d。
- 后继：unknown。
- 类型及来源：诊断或来源审查；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/edr-highlights-2026-10-01/README.md:1`，10-01用户现场反馈由报告转述，根因占比未实测。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/edr-highlights-2026-10-01/README.md:5`，扩展动态范围高光的新反馈与待查路径：「用户已在MacBook Air内置屏与搭载XDR屏的MacBook Pro测试：开启EDR后整个气球变暗，高光也没有超过paper white。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/edr-highlights-2026-10-01/README.md:11`，扩展动态范围高光的新反馈与待查路径：「具体色彩空间及传递函数方案以官方资料和实际测量为准，不在本文预设已通过。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/edr-highlights-2026-10-01/README.md:5`，扩展动态范围高光的新反馈与待查路径：「用户已在MacBook Air内置屏与搭载XDR屏的MacBook Pro测试：开启EDR后整个气球变暗，高光也没有超过paper white。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/edr-highlights-2026-10-01/README.md:3`，扩展动态范围高光的新反馈与待查路径：「优先级低于全部明确后续事项和1.x遗留组，当前只记录用户反馈与已读源码，不提前实施。」[文本相似候选，待人工确认]。
- 待核：用户实屏反馈由历史报告转述，原始用户记录待核；亮度变化原因未实测。

## liquid-colour-fix｜1.2.1水色遮盖与闪烁

- 做法：驻波陡度限制抑制波长退化闪烁，按水深透射保留球皮色；第二轮按视觉厚度吸收。
- 条件：build15用户反馈，生产离屏入口与冻结round快照。
- 观察：真实快照中低波长振幅逐帧反号；两轮着色器红绿对照完成，二轮用户观感待确认。
- 状态：1.2.2 build16合入；二轮用户观感当时待确认。
- 身份：baseline e58e28d；31e11ab→d1fadfa→49fcdc7。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/liquid-surface-render-fix/README.md:13`，驻波闪烁及色彩第一轮；第二轮与用户观感见同报告102-125行。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/liquid-surface-render-fix/README.md:5`，范围与基线：「对象是1.2.1 build15用户验收登记的两项渲染问题（`data/investigations/1.2.1-field-test/README.md`）：水的深蓝颜色遮盖原球皮颜色，以及混合气液旋转或形变时的随机高速闪烁。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/liquid-surface-render-fix/README.md:124`，第二轮未覆盖的边界：「本轮修掉的闪烁来自驻波陡度，不是来自这个过渡带的宽度。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/liquid-surface-render-fix/README.md:20`，闪烁的定位：「4. 片元着色器直接用这两个数：`d = dot(p - o, n) - A·cos(2π·s/λ)`。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/liquid-surface-render-fix/README.md:5`，范围与基线：「对象是1.2.1 build15用户验收登记的两项渲染问题（`data/investigations/1.2.1-field-test/README.md`）：水的深蓝颜色遮盖原球皮颜色，以及混合气液旋转或形变时的随机高速闪烁。」[自动定位候选，需人工核对]。
- 待核：原始用户观感反馈仍需查阅报告指向的现场资料；第二轮最终视觉确认当时未完成。

## liquid-chamber-mask｜IF-10多腔液面渲染

- 做法：在UV上生成512×512离散腔掩码并最近采样。
- 条件：旧七形状donut六腔，其余单腔。
- 观察：生产离屏入口绿测，孔及兔喉干区未染色。
- 状态：静态受控绘制证据，动态体验待验。
- 身份：source identity未知。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/liquid-surface-rendering/README.md:1`，IF-10多腔R8掩码与生产离屏检查；仅静帧。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/liquid-surface-rendering/README.md:3`，A4水位渲染：「目的：把IF-10的每腔液面画在球皮内，并保持孔洞与喉道不归属任何腔。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/liquid-surface-rendering/README.md:3`，A4水位渲染：「实现只改`BalloonRenderer`：资产注册时把`chambers[].vertexIDs`在既有材料UV上栅格化为512×512 R8离散腔掩码，片元最近采样该掩码后读取同下标的液面uniform。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/liquid-surface-rendering/README.md:7`，A4水位渲染：「绿测：同一产品离屏入口在改后通过。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/liquid-surface-rendering/README.md:11`，A4水位渲染：「它们是同一生产渲染入口的受控IF-10输入，用于审阅水线是否可读、球皮高光和半透明是否仍在。」[文本相似候选，待人工确认]。

## blur-prototype｜背景模糊真实视觉原型

- 做法：NSVisualEffectView背窗与CALayer backgroundFilters对比。
- 条件：2026-10-01用户实屏；排除屏幕捕获。
- 观察：系统材质模糊带tint；CALayer配置透明无可见模糊。
- 状态：当前原型未接入；后续公开方案见复核。
- 身份：v3已运行；radius-control-v4独立编译。
- 后继：blur-public。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/live-balloon-background-blur-2026-10-01/README.md:1`，10-01用户实屏反馈由本地报告转述；系统材质有tint，CALayer原型无可见模糊。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/live-balloon-background-blur-2026-10-01/README.md:9`，macOS实时气球背景模糊技术调研：「工具截图连无模糊对照也缺少已知背景，不能判定跨窗口效果。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/live-balloon-background-blur-2026-10-01/README.md:43`，建议的后续决策门：「若后续尝试原型，先评估`NSVisualEffectView`背窗mask/alpha与`CALayer.backgroundFilters`的最小原生验证路径，再按证据决定是否探索ScreenCaptureKit。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/live-balloon-background-blur-2026-10-01/README.md:3`，macOS实时气球背景模糊技术调研：「半径选项只接CALayer，系统材质/无模糊模式现已禁用该选项，radius-control-v4源码独立编译通过，未重新启动；」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/live-balloon-background-blur-2026-10-01/README.md:3`，macOS实时气球背景模糊技术调研：「当前原型不满足透明气球与可调模糊量的目标，暂不接入产品；」[自动定位候选，需人工核对]。
- 待核：实屏反馈为报告转述；原始用户记录尚未读取。

## metal-macos14｜Metal安全浮点API兼容

- 做法：核对fastMathEnabled及macOS15新mathMode映射。
- 条件：2026-10-15 SDK文档与类型检查。
- 观察：旧开关文档对应safe和precise；真实macOS14 FTZ运行未知。
- 状态：研究，renderer运行门未解除。
- 身份：NC7NormalChartRuntime / Shader；源码身份见报告。
- 后继：unknown。
- 类型及来源：组件或准备工作；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/metal-math-macos14-20261015/README.md:1`，10-15公开API和SDK兼容研究；macOS14实际FTZ运行未知。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/metal-math-macos14-20261015/README.md:7`，Finding：「The installed SDK does not expose the new `MTLCompileOptions.mathMode` or `mathFloatingPointFunctions` properties to macOS 14: `MTLLibrary.h` marks both `API_AVAILABLE(macos(15.0), ios(18.0))`. It marks the legacy `fastMathEnabled` property available from macOS 10.11 and deprecat」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/metal-math-macos14-20261015/README.md:7`，Finding：「The installed SDK does not expose the new `MTLCompileOptions.mathMode` or `mathFloatingPointFunctions` properties to macOS 14: `MTLLibrary.h` marks both `API_AVAILABLE(macos(15.0), ios(18.0))`. It marks the legacy `fastMathEnabled` property available from macOS 10.11 and deprecat」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/metal-math-macos14-20261015/README.md:11`，Finding：「There is a narrower limit: Apple’s API descriptions document the setting equivalence, but do not specify an exact cross-OS subnormal input/result flush-to-zero contract for this shader and GPU. The shader explicitly handles zero/subnormal neighbors and guards denormal-sensitive p」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/metal-math-macos14-20261015/README.md:7`，Finding：「The installed SDK does not expose the new `MTLCompileOptions.mathMode` or `mathFloatingPointFunctions` properties to macOS 14: `MTLLibrary.h` marks both `API_AVAILABLE(macos(15.0), ios(18.0))`. It marks the legacy `fastMathEnabled` property available from macOS 10.11 and deprecat」[自动定位候选，需人工核对]。

## render-122｜1.2.2渲染来源与固定网格

- 做法：按BuildInfo核对Git源与历史快照、阅读渲染路径。
- 条件：2026-10-18，App build16。
- 观察：80跟踪文件与提交匹配；固定索引和UV、Metal普通光栅路径。
- 状态：作为声明源码基线；二进制逐位重建未知。
- 身份：commit d9075a688d43ab5ba6e7992a0513fe8756ee8e26。
- 后继：unknown。
- 类型及来源：诊断或来源审查；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/native-122-render-provenance-20261018/README.md:3`，10-18 BuildInfo与d9075a6快照核对；版本来源可信，二进制重建未证明。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/native-122-render-provenance-20261018/README.md:1`，本机 1.2.2 渲染来源核对：「# 本机 1.2.2 渲染来源核对」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/native-122-render-provenance-20261018/README.md:9`，结论：找到了可靠的本机 1.2.2 源基线：「另有先前任务保全的 81 文件源快照及 `SOURCE-RECEIPT.json`：72 个 Swift 文件，80 个 Git 追踪文件与该完整 commit 字节匹配，唯一非 commit 文件为生成的 `BuildInfo.txt`；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/native-122-render-provenance-20261018/README.md:19`，d9075a6 的渲染路径：「Metal 入口读取普通 `VertexIn`，输出标准 `stage_in` 字段；」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/native-122-render-provenance-20261018/README.md:11`，结论：找到了可靠的本机 1.2.2 源基线：「**可信边界：**这足以把本机 1.2.2/build16 包的声明来源可靠对应到 d9075a6，作为源码基线使用；」[自动定位候选，需人工核对]。

## neck-contact-measure｜窗口与球间颈根测量

- 做法：沿接触路径测颈根，区分鼠标手势。
- 条件：2026-09-17，纯PhysicsWorld离屏。
- 观察：接触路径主扫描颈部运动由力学带动，气压通道所需变化0.09%至3.74%，实测38%至86%。
- 状态：诊断；具体结果待查报告。
- 身份：source identity未知。
- 后继：neck-contact-fix。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/neck-contact-path/README.md:1`，09-17接触路径测量，报告284-295行记录力学带动。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/neck-contact-path/README.md:63`，1. 场景与口径：「「窗口」与「墙＋球间」两列。**这是推算量**，与 `surfaceForceNewtons` 那种直接施加的力不是同一种测量。」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`data/investigations/neck-contact-path/README.md:4`，`ContactSolver` 路径上的颈部测量（窗口推挤、气球互碰）：「- 缘起：`PROJECT_STATUS.md` 第零节第2条与第六节末尾。第六节量完的是**鼠标手势**那条路径（抓取＋按压），」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/neck-contact-path/README.md:5`，`ContactSolver` 路径上的颈部测量（窗口推挤、气球互碰）：「结论是产品手势下主腔面积只压掉 0.08%，离气压通道需要的 4.83% 差 60 倍；需求方 2026-09-17 更正口径后」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/neck-contact-path/README.md:629`，11. 没做完的、从哪接：「- **没量渲染结果**。」[文本相似候选，待人工确认]。

## neck-contact-fix｜接触颈根过伸修复

- 做法：修改SoftBalloon与ContactSolver并加专项测试。
- 条件：2026-09-17，从干净HEAD归档加专属源码编译。
- 观察：报告记载七形状窗口/接触候选及测试；Notes撤走后λ仍5.81，高于4.5目标。
- 状态：离屏修复，当前启用未知。
- 身份：source identity未知。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/neck-root-contact-fix/README.md:64`，候选对照及采用修法；报告136、254行保留Notes残余超门。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/neck-root-contact-fix/README.md:1`，修颈根：窗口挤压与气球互碰把颈根撑成喇叭口、λ 一接触就越过 λ_max：「# 修颈根：窗口挤压与气球互碰把颈根撑成喇叭口、λ 一接触就越过 λ_max」[文本相似候选，待人工确认]。
- 检索线索（method）：`data/investigations/neck-root-contact-fix/README.md:4`，3. 采用的修法：「- 改动文件：`Sources/BalloonCore/SoftBalloon.swift`、`Sources/BalloonCore/ContactSolver.swift`、」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/neck-root-contact-fix/README.md:237`，8.1 若要把参数搬进 `PhysicsSettings`（本轨不改那个文件，hunk 留给编排者）：「+    /// 颈根／气嘴区的边在接触下是否硬夹到材料上限 λ_max（2026-09-17，修颈根喇叭口）。」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/neck-root-contact-fix/README.md:8`，修颈根：窗口挤压与气球互碰把颈根撑成喇叭口、λ 一接触就越过 λ_max：「- 全程离屏。」[文本相似候选，待人工确认]。

## notes-neck-assets｜Notes定稿颈链和SSF资产

- 做法：当前轮廓重新生成边界、网格、Delta与sidecar。
- 条件：2026-10-01；静态认证，无生产修改。
- 观察：三套资产认证，最小静态通过候选601粒子933三角。
- 状态：静态候选；物理及采用未知。
- 身份：baseline资产178粒子258三角，SHA见manifest。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/notes-current-asset-neck-ssf-plan-2026-10-01/README.md:1`，三套Notes资产静态认证，最小601粒子候选，无物理验证。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/notes-current-asset-neck-ssf-plan-2026-10-01/README.md:3`，Notes当前资产的颈部、材料分区与SSF认证：「已从当前生产Notes标准轮廓生成三套独立资产与各自sidecar，并执行Python静态全认证。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/notes-current-asset-neck-ssf-plan-2026-10-01/README.md:20`，有限静态试验：「三套新资产的keyframes、Δ、areaTables、nozzle、loops、chambers及neck sidecar已经逐值断言相等。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/notes-current-asset-neck-ssf-plan-2026-10-01/README.md:3`，Notes当前资产的颈部、材料分区与SSF认证：「新的最小静态通过候选为601粒子、933三角。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/notes-current-asset-neck-ssf-plan-2026-10-01/README.md:3`，Notes当前资产的颈部、材料分区与SSF认证：「已从当前生产Notes标准轮廓生成三套独立资产与各自sidecar，并执行Python静态全认证。」[文本相似候选，待人工确认]。

## pattern-config｜图案配置及持久化

- 做法：OverlaySlot、选择、出生命令和快照存档传播。
- 条件：批次4；多任务重负载。
- 观察：Core部分22项及存档恢复测试通过；会话结束时完整套件仍在运行。
- 状态：历史实现阶段，当前启用未知。
- 身份：source identity未知。
- 后继：pattern-ui。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/pattern-batch-4/README.md:1`，模型、命令、存档；报告43、47和101行区分实际通过与后台尚未完成。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/pattern-batch-4/README.md:1`，图案批次4：配置数据结构与生成时选择——原始输出与md5清单：「# 图案批次4：配置数据结构与生成时选择——原始输出与md5清单」[文本相似候选，待人工确认]。
- 检索线索（method）：`data/investigations/pattern-batch-4/README.md:3`，图案批次4：配置数据结构与生成时选择——原始输出与md5清单：「任务：`OverlaySlot`、`ShapeOverlayConfig`、`OverlaySelection`、`OverlayTintSource`、`BalloonDecor`（IF-7）、」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/pattern-batch-4/README.md:46`，图案批次4：配置数据结构与生成时选择——原始输出与md5清单：「**未等到完成**：不加filter的全量`swift test`（含`CoveredScreenTests`等历史上单套件就要20分钟的慢用例，」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/pattern-batch-4/README.md:1`，图案批次4：配置数据结构与生成时选择——原始输出与md5清单：「# 图案批次4：配置数据结构与生成时选择——原始输出与md5清单」[文本相似候选，待人工确认]。

## pattern-ui｜图案设置与运行时接线

- 做法：接设置界面及批次1至4运行时。
- 条件：批次5；机器锁屏，无窗口。
- 观察：相关代码编译通过；版式未截屏确认。
- 状态：历史接线；验收待后继。
- 身份：baseline 9ea0bd51904d64a96c277055487912514754740d。
- 后继：pattern-menu。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/pattern-batch-5/README.md:1`，锁屏仅编译及模型测试，未确认设置界面外观。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/pattern-batch-5/README.md:1`，图案批次5：设置界面 + 批次1到4运行时接线，原始数据：「# 图案批次5：设置界面 + 批次1到4运行时接线，原始数据」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/pattern-batch-5/README.md:1`，图案批次5：设置界面 + 批次1到4运行时接线，原始数据：「# 图案批次5：设置界面 + 批次1到4运行时接线，原始数据」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/pattern-batch-5/README.md:11`，1. 环境限制（如实记录）：「1. 全部相关代码路径编译通过（`swift build`，见下）。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/pattern-batch-5/README.md:1`，图案批次5：设置界面 + 批次1到4运行时接线，原始数据：「# 图案批次5：设置界面 + 批次1到4运行时接线，原始数据」[文本相似候选，待人工确认]。

## pattern-menu｜图案菜单及动态decor

- 做法：新增setDecor命令以传播已出生气球配置。
- 条件：批次6；锁屏，仅编译与菜单行为检查。
- 观察：菜单和收尾按行为测试验证，完整用户视觉未知。
- 状态：历史阶段。
- 身份：baseline 222db87。
- 后继：pattern-ui2。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/pattern-batch-6/README.md:1`，IF-8和菜单；报告66-87行为实测套件。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/pattern-batch-6/README.md:45`，1. IF-8 登记（新增接口变更请求）：「5. **已有气球「更换图案」解析入口**：`AppDelegate.resolveOverlayDecor(shape:selection:)`——把这一」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`data/investigations/pattern-batch-6/README.md:11`，1. IF-8 登记（新增接口变更请求）：「- 动机：批次5把叠加位上移/下移/置顶/置底做成了纯配置编辑，不会修正已出生气球`decor.slots`里的」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/pattern-batch-6/README.md:1`，图案批次6：菜单与收尾（原始记录）：「# 图案批次6：菜单与收尾（原始记录）」[文本相似候选，待人工确认]。
- 检索线索（status）：`data/investigations/pattern-batch-6/README.md:1`，图案批次6：菜单与收尾（原始记录）：「# 图案批次6：菜单与收尾（原始记录）」[文本相似候选，待人工确认]。
- 待核：用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。

## pattern-drag-withdrawn｜图案画布拖动候选

- 做法：尝试恢复定位拖动。
- 条件：2026-10-01；决策218已撤销画布拖动。
- 观察：需求复核后撤回候选，未编译。
- 状态：明确不采用；保留原决策。
- 身份：baseline 5621d86ab84daa4de6357b1df440e40b59c2c19a。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/pattern-canvas-drag-2026-10-01/README.md:1`，决策218替代旧设计，候选撤回且未编译。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/pattern-canvas-drag-2026-10-01/README.md:1`，图案画布位置拖动：「# 图案画布位置拖动」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/pattern-canvas-drag-2026-10-01/README.md:7`，撤回说明：「复核`PROJECT_STATUS.md`第880行后可确认，需求方2026-09-18第16条原始反馈要点是「右侧定位点（十字手柄）遮挡图案且没有实际作用，只保留图案本身」，没有明确要求继续或取消画布拖动。」[文本相似候选，待人工确认]。
- 检索线索（observation）：`data/investigations/pattern-canvas-drag-2026-10-01/README.md:7`，撤回说明：「复核`PROJECT_STATUS.md`第880行后可确认，需求方2026-09-18第16条原始反馈要点是「右侧定位点（十字手柄）遮挡图案且没有实际作用，只保留图案本身」，没有明确要求继续或取消画布拖动。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/pattern-canvas-drag-2026-10-01/README.md:7`，撤回说明：「复核`PROJECT_STATUS.md`第880行后可确认，需求方2026-09-18第16条原始反馈要点是「右侧定位点（十字手柄）遮挡图案且没有实际作用，只保留图案本身」，没有明确要求继续或取消画布拖动。」[自动定位候选，需人工核对]。

## pattern-opacity-test｜画布透明度测试判据修复

- 做法：改用适当像素判定区分透明度。
- 条件：2026-09-18深色画布离屏。
- 观察：alpha0.35红通道0.485高于旧0.45阈值，导致两种像素计数相同。
- 状态：测试判据问题；当前采用状态未知。
- 身份：source identity未知。
- 后继：unknown。
- 类型及来源：诊断或来源审查；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/pattern-canvas-opacity-red/README.md:1`，深色背景下固定阈值解释计数不变；测试判断错误。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/pattern-canvas-opacity-red/README.md:52`，修法：改判据，并且两种外观各验一遍：「新判据 `inkDelta(_:against:)`：与「同一个叠加位、不透明度 0」那一张逐像素求三通道差的」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`data/investigations/pattern-canvas-opacity-red/README.md:4`，`PatternCanvasPreviewTests` 不透明度那一条的红线：根因与修法：「第 149 行「不透明度降下来，纯红像素应当变少」的 7884 对 7884。」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/pattern-canvas-opacity-red/README.md:13`，一句话根因：「alpha 本身是生效的（同一批像素红通道 1.0 → 0.485，`Sources/BalloonSpace/OverlayCanvasView.swift:494`」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/pattern-canvas-opacity-red/README.md:49`，一句话根因：「按派工的规矩「若判据本身对该参数不成立，写清理由再改测试」——理由如上，写在」[自动单行原文定位，字段支撑待人工核对]。

## pattern-preview｜自定义颜色和真实图案预览

- 做法：后台60ms节流并接真实BalloonRenderer预览。
- 条件：2026-10-01调查与接线。
- 观察：自定义预览色接线后像素红绿及11项画布测试通过；RGB监听未做真实宿主窗口验证。
- 状态：历史修复，具体验收详见报告。
- 身份：source identity未知。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/pattern-preview-integration/README.md:37`，实际添加自定义预览色及像素红绿；监听未做真实宿主验证。（报告支持所述历史阶段；用户原话另按证据缺口标注）。
- 检索线索（goal）：`data/investigations/pattern-preview-integration/README.md:11`，现有入口与连接链：「图案预览本身使用Picker「预览颜色」，只从model.settings.colors选择预设，没有接自定义取色器回写预览色。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/pattern-preview-integration/README.md:10`，现有入口与连接链：「- 实际渲染链：PatternSettingsTab.requestPreviewRender() → PatternRenderPreview.shared.requestRender() → 60ms节流的后台队列 → renderSync() → settled()、BalloonRenderer.register/setPatternImages/setShapeOverlays/render → realPreviewImage → OverlayCanvasNSView。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/pattern-preview-integration/README.md:11`，现有入口与连接链：「图案预览本身使用Picker「预览颜色」，只从model.settings.colors选择预设，没有接自定义取色器回写预览色。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/pattern-preview-integration/README.md:1`，B9图案预览接线调查：「# B9图案预览接线调查」[文本相似候选，待人工确认]。

## pattern-layout｜图案页签六项布局

- 做法：修复预览轮廓、库行溢出及属性栏等。
- 条件：2026-09-18；NSView位图和SwiftUI fittingSize离屏。
- 观察：以离屏方式验证修复；真实窗口验收未知。
- 状态：历史候选，后续第二轮。
- 身份：worktree-agent-a0edadd2142083ef5。
- 后继：pattern-ui2。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/pattern-settings-ui-fixes/README.md:1`，09-18离屏布局修复，真实App视觉状态未知。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`data/investigations/pattern-settings-ui-fixes/README.md:1`，「图案配置」页签六条缺陷的定位与修复（2026-09-18）：「# 「图案配置」页签六条缺陷的定位与修复（2026-09-18）」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/pattern-settings-ui-fixes/README.md:3`，「图案配置」页签六条缺陷的定位与修复（2026-09-18）：「- 来源：需求方 2026-09-18 实测「图案配置」设置页签，报六条缺陷（三张截图：预览轮廓拉伸；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/pattern-settings-ui-fixes/README.md:4`，「图案配置」页签六条缺陷的定位与修复（2026-09-18）：「界面只用离屏方式验：自绘 `NSView` 走 `bitmapImageRepForCachingDisplay` + `cacheDisplay`（不需要窗口），SwiftUI 只量 `NSHostingView.fittingSize`（不需要窗口）。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/pattern-settings-ui-fixes/README.md:1`，「图案配置」页签六条缺陷的定位与修复（2026-09-18）：「# 「图案配置」页签六条缺陷的定位与修复（2026-09-18）」[文本相似候选，待人工确认]。

## pattern-ui2｜图案页签第二轮与原生菜单

- 做法：调整图案页签与菜单栏和原生菜单。
- 条件：2026-09-18夜，允许真实屏幕及截图。
- 观察：七项图案页问题单列，详见报告。
- 状态：历史阶段；逐项结果待查。
- 身份：worktree-agent-a7ec9ee6ef12c4e84。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/pattern-ui-round-2/README.md:17`，09-18七项症状及修复表，逐项报告包含截图与判据。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`data/investigations/pattern-ui-round-2/README.md:1`，轨五：菜单回原生、菜单栏图标、图案页签第二轮（第三十批第12、15、16条）：「# 轨五：菜单回原生、菜单栏图标、图案页签第二轮（第三十批第12、15、16条）」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/pattern-ui-round-2/README.md:1`，轨五：菜单回原生、菜单栏图标、图案页签第二轮（第三十批第12、15、16条）：「# 轨五：菜单回原生、菜单栏图标、图案页签第二轮（第三十批第12、15、16条）」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/pattern-ui-round-2/README.md:1`，轨五：菜单回原生、菜单栏图标、图案页签第二轮（第三十批第12、15、16条）：「# 轨五：菜单回原生、菜单栏图标、图案页签第二轮（第三十批第12、15、16条）」[文本相似候选，待人工确认]。
- 检索线索（status）：`data/investigations/pattern-ui-round-2/README.md:24`，0. 第16条七小条一览：「| 4 | 图案预览没有弧面映射效果 | 画布背景是线稿+`OverlayPatternPreview`的2D近似，从来没有走过Metal管线 | 新增`PatternRenderPreview.swift`：离屏静置一次标准态快照（按形状缓存），调用`BalloonRenderer`已公开的`register`/`setPatternImages`/`setShapeOverlays`/`render(texture:...)`，结果转`CGImage`喂给`OverlayCanvasNSView.realPreviewImage`；」[文本相似候选，待人工确认]。

## present-handler｜drawable呈现节奏诊断

- 做法：addPresentedHandler读取presentedTime，区分渲染回调与呈现。
- 条件：2026-10-01默认诊断候选，2.1 build2。
- 观察：Release回归通过；其后ABBA原生观察。
- 状态：历史接入，输出每表面呈现节奏。
- 身份：build2，源码身份见报告。
- 后继：native-abba。
- 类型及来源：诊断或来源审查；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/presentation-cadence-2026-10-01/README.md:1`，先前候选后经Root应用与Release回归；实际呈现率后续ABBA。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`data/investigations/presentation-cadence-2026-10-01/README.md:9`，API与适用范围：「Apple公开[addPresentedHandler文档](https://developer.apple.com/documentation/metal/mtldrawable/addpresentedhandler(_:))明确可以在drawable呈现后回调中读presentedTime并计算帧间隔。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/presentation-cadence-2026-10-01/README.md:9`，API与适用范围：「Apple公开[addPresentedHandler文档](https://developer.apple.com/documentation/metal/mtldrawable/addpresentedhandler(_:))明确可以在drawable呈现后回调中读presentedTime并计算帧间隔。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/presentation-cadence-2026-10-01/README.md:3`，实际呈现与物理发布节奏诊断候选：「最新执行：root已将候选应用于App，版本配置2.1.0build2，完整Release回归通过；」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/presentation-cadence-2026-10-01/README.md:1`，实际呈现与物理发布节奏诊断候选：「# 实际呈现与物理发布节奏诊断候选」[文本相似候选，待人工确认]。

## svg-store｜自定义形状资料与版本存储

- 做法：新增模型/Store和修订冲突检查。
- 条件：2026-10-01 Release验证。
- 观察：13项存储测试通过；不调用生成和物理。
- 状态：生产存储基础，动态注册另待后续。
- 身份：59df691dd523。
- 后继：svg-preview。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/svg-import-foundation-2026-10-01/README.md:1`，自定义资料与Store Release构建及13测试，未运行生成或物理。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`data/investigations/svg-import-foundation-2026-10-01/README.md:5`，SVG导入基础首阶段验证记录：「Root统一验证已完成：`release-validation-v2`的Release构建exit0（4路，约135秒），13个存储测试全部通过（9路，约3秒），0失败、0错误、0跳过，306份源码/测试/资源及Package输入在本次运行中不变。」[文本相似候选，待人工确认]。
- 检索线索（method）：`data/investigations/svg-import-foundation-2026-10-01/README.md:13`，SVG导入基础首阶段验证记录：「Root已按全局调度完成4路构建，再由9路功能测试复用产物，对`CustomShapeStoreTests`定向运行。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/svg-import-foundation-2026-10-01/README.md:5`，SVG导入基础首阶段验证记录：「没有启动App、调用生成器或物理测试，没有读取写入用户存档；」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/svg-import-foundation-2026-10-01/README.md:15`，SVG导入基础首阶段验证记录：「测试使用既有round资产作为解析和存储结构夹具，明确改写为合成来源并只保存在隔离目录，不以它代表从SVG生成成功，不在App中注册。」[自动定位候选，需人工核对]。

## svg-direction｜SVG预览手选方向延伸

- 做法：方向终点允许超frame，基点和区域仍拒绝留白。
- 条件：2026-10-01 v4集成。
- 观察：40项回归及两轮独立原生输入检查通过。
- 状态：预览输入通过；生成认证另算。
- 身份：e5567a692fd2。
- 后继：svg-draft-ui。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/svg-import-preview-2026-10-01/README.md:1`，10-01 v4方向终点可越frame；40项回归与两轮原生输入检查。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/svg-import-preview-2026-10-01/README.md:1`，SVG导入预览集成验证：「# SVG导入预览集成验证」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/svg-import-preview-2026-10-01/README.md:3`，SVG导入预览集成验证：「2026-10-01最新覆盖：方向终点允许超出SVG frame，基点与区域继续拒绝留白。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/svg-import-preview-2026-10-01/README.md:3`，SVG导入预览集成验证：「两轮独立baseline原生真实输入检查通过，4份测试草稿和2个child exit0可回溯，见[原生复核](gesture-review-2026-10-01/native-review.json)。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/svg-import-preview-2026-10-01/README.md:5`，SVG导入预览集成验证：「此轮未启动App、未做GUI/Metal或性能测试、未运行物理求解器或真实资产生成认证。」[自动定位候选，需人工核对]。

## svg-shared-reader｜SVG轮廓解析器共享

- 做法：将原balloonc解析逻辑复用于预览。
- 条件：2026-10-01 Release及Reader测试。
- 观察：15项通过，9份冻结轮廓Double逐位一致。
- 状态：共享Reader实现，支持子集按原文。
- 身份：a6f74063a21f。
- 后继：svg-direction。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/svg-parser-sharing-2026-10-01/README.md:1`，10-01 15项Reader与九个轮廓逐位一致；集成38项。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/svg-parser-sharing-2026-10-01/README.md:1`，SVG解析共享的执行证据：「# SVG解析共享的执行证据」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/svg-parser-sharing-2026-10-01/README.md:21`，移动和最终轻量检查：「语法检查命令：`swiftc -frontend -parse Sources/BalloonMeshKit/SVGOutline.swift Sources/balloonc/main.swift Tests/BalloonMeshKitTests/SVGOutlineReaderTests.swift > data/svg-parser-sharing-2026-10-01/swift-parse-final.log 2>&1`。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/svg-parser-sharing-2026-10-01/README.md:5`，SVG解析共享的执行证据：「Root统一Release构建及Reader测试已完成，15项全部通过，9份冻结轮廓逐点Double位模式一致；」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/svg-parser-sharing-2026-10-01/README.md:3`，SVG解析共享的执行证据：「实现说明见[共享文档](../../docs/svg-parser-sharing-2026-10-01/README.md)。」[自动定位候选，需人工核对]。

## thermal-input｜节能温度阈值输入

- 做法：温度值替代热压力档位，使用私有传感器接口。
- 条件：2026-09-18锁屏，仅模型与编译。
- 观察：设置界面排版和手感未实测。
- 状态：历史实现；当前启用状态待核。
- 身份：source identity未知。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/thermal-temperature-input/README.md:1`，温度数值阈值依赖私有接口；锁屏未观察布局。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`data/investigations/thermal-temperature-input/README.md:9`，节能热压力：判据从「档位」改成「用户输入的温度数值」：「（温度阈值输入框）与 `CurrentTemperatureRow`（当前温度一行）同样成立。」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`data/investigations/thermal-temperature-input/README.md:1`，七、没做完、明说的：「# 节能热压力：判据从「档位」改成「用户输入的温度数值」」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/thermal-temperature-input/README.md:151`，节能热压力：判据从「档位」改成「用户输入的温度数值」：「- **设置界面没有目检**（锁屏拿不到窗口服务器）：温度阈值输入框的排版、「当前温度」那一行的」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/thermal-temperature-input/README.md:9`，节能热压力：判据从「档位」改成「用户输入的温度数值」：「（温度阈值输入框）与 `CurrentTemperatureRow`（当前温度一行）同样成立。」[自动单行原文定位，字段支撑待人工核对]。

## moving-window-contact｜移动窗口挤压尖点调查

- 做法：区分真实目标y与可行seed z并追踪窗口流。
- 条件：2026-09-30 2.0 build3用户反馈。
- 观察：生产路径双方均使用边界积分接触；局部seed疑点尚未证因。
- 状态：只读调查。
- 身份：baseline 955608d6356656a406f73a9c2e8a39c7d924ce54。
- 后继：window-restore。
- 类型及来源：诊断或来源审查；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/window-contact-2026-09-30/README.md:1`，用户反馈来自报告；seed初始形态只是假设，不能认定根因。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`data/investigations/window-contact-2026-09-30/README.md:27`，已确认的基线与回归缺口：「推进时气球能够整体移开，不能用其通过来排除地板与窗口挤压情况下的问题。」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/window-contact-2026-09-30/README.md:7`，合同与实际路径：「决策272要求由真实无约束目标y构造严格可行seed z，Newton继续使用y作为惯性目标，最后原子提交全部状态。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/window-contact-2026-09-30/README.md:9`，合同与实际路径：「拖球和窗口推动都使用`externalContact`的双向边界积分能量，没有读到窗口运动被替换为单点弹簧的生产路径。」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/window-contact-2026-09-30/README.md:1`，窗口推动接触调查：「# 窗口推动接触调查」[文本相似候选，待人工确认]。

## window-restore｜恢复及有限窗口约束

- 做法：清临时抓取并保共同平移，对相对形变做CCD和有限axis cell。
- 条件：2026-11-02云端有限轨迹，本机四源fuzz0及语法。
- 观察：云端静窗支撑约23秒移除后落地；本机App未构建。
- 状态：有限候选，本机输入及FPS待验。
- 身份：base 47e0d4cc8db32ddbe6e64242a861f3bc0ae1cd68; patch SHA 40952917224276ec0cb030d6474bb63ba56b624e791244fe833685f0f5a33d24。
- 后继：window-input-1103。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/2d-restore-window-v3-2026-11-02.md:1`，11-02四源补丁与云端有限场景，本机仅源与语法确认。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/2d-restore-window-v3-2026-11-02.md:1`，2D恢复、共同平移与窗口约束里程碑：「# 2D恢复、共同平移与窗口约束里程碑」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/2d-restore-window-v3-2026-11-02.md:3`，2D恢复、共同平移与窗口约束里程碑：「保持合法共同平移并对相对形变执行自接触CCD；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/2d-restore-window-v3-2026-11-02.md:7`，2D恢复、共同平移与窗口约束里程碑：「实际GUI中目标保持并在静态窗口支撑约23秒，移除窗口后落地。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/2d-restore-window-v3-2026-11-02.md:7`，2D恢复、共同平移与窗口约束里程碑：「Mac原生输入、触摸板手感和整App可见FPS仍未验收；」[自动定位候选，需人工核对]。

## water-round2｜水色与水线视觉二轮

- 做法：水下按球皮厚度吸收，移除水线亮带。
- 条件：2026-09-19用户补充，后2026-09-20过渡带定为2mm。
- 观察：五个提交合main并出1.2.2 build16；二轮观感待用户最终确认。
- 状态：历史合入，用户视觉待确认。
- 身份：e58e28d→31e11ab→d1fadfa→49fcdc7。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/claude-opus-water-rendering-progress-2026-09-19.md:3`，用户反馈与修改报告，1.2.2 build16合入，第二轮观感待确认。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`docs/handoff/claude-opus-water-rendering-progress-2026-09-19.md:10`，状态：已合入main并出包1.2.2 build16，观感待需求方最终确认：「- `d1fadfa` 第二轮：按需求方2026-09-19补充指引，水下按球的厚度吸收、去掉水线亮带」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`docs/handoff/claude-opus-water-rendering-progress-2026-09-19.md:10`，状态：已合入main并出包1.2.2 build16，观感待需求方最终确认：「- `d1fadfa` 第二轮：按需求方2026-09-19补充指引，水下按球的厚度吸收、去掉水线亮带」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`docs/handoff/claude-opus-water-rendering-progress-2026-09-19.md:3`，状态：已合入main并出包1.2.2 build16，观感待需求方最终确认：「## 状态：已合入main并出包1.2.2 build16，观感待需求方最终确认」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/claude-opus-water-rendering-progress-2026-09-19.md:3`，状态：已合入main并出包1.2.2 build16，观感待需求方最终确认：「## 状态：已合入main并出包1.2.2 build16，观感待需求方最终确认」[文本相似候选，待人工确认]。
- 待核：用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。

## rope-reconnect｜窗口绳端原子重连

- 做法：连接后端、AppDelegate回调和真实场景身份队列。
- 条件：2026-10-01 2.1 build19。
- 观察：466通过、1单屏跳过；新增后端UI及队列通过。
- 状态：历史已集成，真实鼠标体验待验。
- 身份：baseline 5621d86；提交 ad36f0151e。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/rope-nonperformance-followup-2026-10-01.md:1`，10-01 build19原子重连已集成与466项回归，鼠标及中段物理未完成。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/rope-nonperformance-followup-2026-10-01.md:5`，绳交互非性能后续实现：「Root负责后端原子重连及统一编译/测试，候选未提交。」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/rope-nonperformance-followup-2026-10-01.md:3`，绳交互非性能后续实现：「2026-10-01Root集成终点：原子重连后端、AppDelegate回调和真实场景身份队列均已应用；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/rope-nonperformance-followup-2026-10-01.md:3`，绳交互非性能后续实现：「4路Release编译及统一功能回归完成，466通过、1单屏跳过、0失败，164个必需方法全部覆盖。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/rope-nonperformance-followup-2026-10-01.md:3`，绳交互非性能后续实现：「已随2.1.0build19构建，新的真实鼠标体验仍待验收；」[自动定位候选，需人工核对]。

## pattern-gui｜图案选择器原生GUI修正

- 做法：横排选择器替换原生菜单避免裁切。
- 条件：2026-10-01有界GUI组件。
- 观察：指定、随机及保存重开等观察通过。
- 状态：build20已构建；整App材质体验待验。
- 身份：build20 source 59f7b8f。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/pattern-and-background-blur-followup-2026-10-01.md:1`，10-01受控组件GUI核对及build20，完整产品体验未验。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/pattern-and-background-blur-followup-2026-10-01.md:1`，：「2026-10-01当前检查点：图案组件真实GUI检查已完成。」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/pattern-and-background-blur-followup-2026-10-01.md:1`，：「原横排「生成时」选项裁切「指定」，仅将SettingsTabs.swift的selectionPicker改为原生菜单，四项完整显示；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/pattern-and-background-blur-followup-2026-10-01.md:1`，：「指定图层、随机若干数量范围、随机一个保存重开均通过。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/pattern-and-background-blur-followup-2026-10-01.md:1`，：「2.1.0build20已由59f7b8f构建完成，16项包装检查通过，旧build19完整保留，未启动主App；」[自动定位候选，需人工核对]。

## stretch-opacity｜拉伸与球皮透明度

- 做法：Metal按局部λ推厚度1/λ²并映射alpha。
- 条件：2026-10-01代码盘点。
- 观察：实现存在；round、treble和notes实际观感待用户核对。
- 状态：生产实现记录，视觉验收开放。
- 身份：source identity见来源清单。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md:1`，10-01代码盘点有1/λ²实现，真实视觉验收记录未找到。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md:9`，已实现，待实际外观验收：「- 气球球皮透明度随局部拉伸变化：当前Metal着色器对每个顶点读取λ，按`1/λ²`计算球皮厚度，再经既有不透明度曲线、材质系数与颜色透明度生成像素alpha。」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md:9`，已实现，待实际外观验收：「- 气球球皮透明度随局部拉伸变化：当前Metal着色器对每个顶点读取λ，按`1/λ²`计算球皮厚度，再经既有不透明度曲线、材质系数与颜色透明度生成像素alpha。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md:9`，已实现，待实际外观验收：「实现已存在，剩余工作是用round、treble和notes的真实形变检查透明度与材质观感，并由用户判断是否符合原意。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md:10`，已实现，待实际外观验收：「既有实现批次1至6已记录完成，后续记录明确剩余排版、画布手感、菜单、预览和保存结果的真实App目检。」[自动定位候选，需人工核对]。
- 待核：用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。

## svg-cut｜SVG颈横切口

- 做法：严格两交点切cap并保原主体、孔与来源索引；v2改为det+1框架。
- 条件：2026-10-01 米制输入，范围4096顶点。
- 观察：cutPrepared；明确拒绝复杂不合法几何，颈生成尚未执行。
- 状态：几何组件；非动态注册。
- 身份：base 084f36bf6c528f1c9f71ec9dce808d293faf30bc; commit 262577eaf0e7a3e762e20d182bc61cf3488749ba。
- 后继：svg-boundary。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-neck-cut-geometry-2026-10-01.md:1`，10-01 cutPrepared几何与det+1局部坐标；未生成或注册。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-neck-cut-geometry-2026-10-01.md:1`，SVG颈部横向切口几何与参考接入口交接：「# SVG颈部横向切口几何与参考接入口交接」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-neck-cut-geometry-2026-10-01.md:9`，已实现与真实验证：「切线须恰有两个严格穿越交点，产生一个连续外侧cap和一个保留主体；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-neck-cut-geometry-2026-10-01.md:7`，已实现与真实验证：「成功仅为cutPrepared，即切口几何已准备，不是颈生成、SSF、局部物理认证或动态注册。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-neck-cut-geometry-2026-10-01.md:7`，已实现与真实验证：「成功仅为cutPrepared，即切口几何已准备，不是颈生成、SSF、局部物理认证或动态注册。」[自动定位候选，需人工核对]。

## svg-standard-boundary｜标准颈接合已验证

- 做法：44点定稿轮廓与真实切口连接，单调Hermite腰。
- 条件：2026-10-01 14新测试；2.1历史参考口径。
- 观察：62项真实XCTest通过；输出离散边界。
- 状态：standardBoundaryPrepared；未接产品物理。
- 身份：base 07b68f7365a21155ff9acc07d1cc747baffa8bd6; ref SHA 719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3。
- 后继：svg-standard-mesh。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-standard-neck-boundary-2026-10-01.md:1`，10-01 44点参考、62项检查及工程Hermite腰；未接产品物理。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-standard-neck-boundary-2026-10-01.md:1`，标准颈接合边界接续：「# 标准颈接合边界接续」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-standard-neck-boundary-2026-10-01.md:13`，标准颈接合边界接续：「新腰使用显式高度与采样数的单调三次Hermite策略，匹配管端轴向切线及主体端真实原边切向。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-standard-neck-boundary-2026-10-01.md:5`，标准颈接合边界接续：「4路Release build-tests实际成功61.991759秒，随后9路skip-build3.196446秒，真实XCTest62项全部通过，0失败/错误/跳过/重复/遗漏。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-standard-neck-boundary-2026-10-01.md:17`，标准颈接合边界接续：「最高状态仅standardBoundaryPrepared，不是完整standard mesh或生成认证。」[自动定位候选，需人工核对]。

## svg-standard-mesh｜标准内部网格构造

- 做法：保留44个颈点及原始对应，约束网格与MVC重构。
- 条件：2026-10-01显式区域合同。
- 观察：74项测试通过，状态standardMeshPrepared。
- 状态：组件未重包；完整认证待后续。
- 身份：base 5cd6526f3c6ebf2a5c3d6c4e4a028e88f60c6192。
- 后继：svg-seed。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-standard-mesh-preparation-2026-10-01.md:1`，10-01受限网格构建、74项检查，standardMeshPrepared。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-standard-mesh-preparation-2026-10-01.md:1`，标准内部网格独立准备：「# 标准内部网格独立准备」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-standard-mesh-preparation-2026-10-01.md:5`，标准内部网格独立准备：「真实内部三角约束、所有边平面性、面积、MVC重构和有限性已核对；」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-standard-mesh-preparation-2026-10-01.md:9`，标准内部网格独立准备：「最高状态仅standardMeshPrepared。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-standard-mesh-preparation-2026-10-01.md:9`，标准内部网格独立准备：「标准SSF出口仍明确拒绝缺失派生字段，不能把本组件当完整三态资产。」[自动定位候选，需人工核对]。

## svg-ssf-port｜标准网格三态生成移植

- 做法：纯bytes接标准语义网格输出D/MAX/Delta及sidecar。
- 条件：2026-10-01，同输入旧函数对照。
- 观察：输出逐字节相同，35进程案例通过；无孔回归。
- 状态：generatedUncertified。
- 身份：base 262577eaf0e7a3e762e20d182bc61cf3488749ba; commit 1a9aa8e80407。
- 后继：svg-preserving。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/svg-standard-ssf-port-2026-10-01.md:1`，10-01同输入逐字节及35进程案例，generatedUncertified且无孔回归。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/svg-standard-ssf-port-2026-10-01.md:1`，标准态网格三态生成规则接续：「# 标准态网格三态生成规则接续」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/svg-standard-ssf-port-2026-10-01.md:3`，标准态网格三态生成规则接续：「新增scripts/ssf_standard，提供纯bytes标准态语义网格到deflated/max/真实Delta/面积表/sidecar的历史canonical规则，状态只generatedUncertified，即已生成但尚未认证。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/svg-standard-ssf-port-2026-10-01.md:5`，标准态网格三态生成规则接续：「实际同输入旧函数与候选输出mesh/sidecar逐字节相同，9512+213数值leaf全等。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/svg-standard-ssf-port-2026-10-01.md:3`，标准态网格三态生成规则接续：「新增scripts/ssf_standard，提供纯bytes标准态语义网格到deflated/max/真实Delta/面积表/sidecar的历史canonical规则，状态只generatedUncertified，即已生成但尚未认证。」[自动定位候选，需人工核对]。

## pressure-neck-causal｜颈部压力因果原型

- 做法：冻结normal材料参考，只改共享腔目标面积。
- 条件：2026-09-23 独立data实验。
- 观察：本文为实验设计及背景；本条未核具体实验结果。
- 状态：设计及实验阶段，非产品验收。
- 身份：source identity未知。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`docs/handoff/v2-pressure-neck-causal-prototype-2026-09-23.md:1`，09-23设计和独立实验计划；此摘要未给结果，观察明确待查。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`docs/handoff/v2-pressure-neck-causal-prototype-2026-09-23.md:1`，2.x可见颈材料与压力因果原型：「# 2.x可见颈材料与压力因果原型」[自动定位候选，需人工核对]。
- 检索线索（method）：`docs/handoff/v2-pressure-neck-causal-prototype-2026-09-23.md:11`，已有事实与问题：「此次先冻结所有材料参考为normal，只改变共享腔目标面积，隔离一次压力作用。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`docs/handoff/v2-pressure-neck-causal-prototype-2026-09-23.md:11`，已有事实与问题：「此次先冻结所有材料参考为normal，只改变共享腔目标面积，隔离一次压力作用。」[自动定位候选，需人工核对]。
- 检索线索（status）：`docs/handoff/v2-pressure-neck-causal-prototype-2026-09-23.md:3`，2.x可见颈材料与压力因果原型：「状态：设计已定，独立data实验进行中；」[自动定位候选，需人工核对]。

## round-neck-v1｜Round九个颈部候选

- 做法：肩过渡带和乘性横向律构造三种球身乘三档颈长。
- 条件：2026-09-25静态作者几何。
- 观察：九个三态资产C1-C12及五条红控；用户选型另查。
- 状态：提交说明记载九资产静态门；原实验报告待核。
- 身份：commit 1c2b3dc5ef25。
- 后继：round-neck-v2。
- 类型及来源：尝试或候选，采用状态以status为准；提交元数据摘要。
- 人工复核范围：`/tmp/balloon-history-review/commits.jsonl`，只读提交subject与变更路径，尚未核源码diff或原始报告；用户接受与结果按待核。（线索，非实现验收）。
- 提交线索：`1c2b3dc5ef25f15aef2124c451ecb1d521c04eb6`，新增round颈部与球身候选批（Q69）：复制SSF生成器与认证器实现结口前整段颈部的fullneck颈框（肩部过渡带与乘性横向律），用balloonc编出三种球身乘三档极限颈长共九个round三态资产并全部通过C1到C12（C12新增均匀鼓起、无凸起、无细锥等门，五条红控全红），出三态叠放图与总览，并用P3-D1真实气量与产品渲染器离屏出B1-L17与当前SSF-Q67 round的充放气对照视频（均completed）；推荐B1-L17，未改共享脚本、Kernel、World、Sources、Tests与Resources。；路径样本：data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/README.md, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B0-L15/round.balloonmesh, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B0-L15/round.pycert.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B0-L15/round.ssf.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B0-L17/round.balloonmesh, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B0-L17/round.pycert.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B0-L17/round.ssf.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B0-L19/round.balloonmesh, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B0-L19/round.pycert.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B0-L19/round.ssf.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B1-L15/round.balloonmesh, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-2026-09-25/assets/B1-L15/round.pycert.json；读取提交标题和现有路径清单；未读取源码diff，采样最多12条。
- 待核：提交标题支持阶段线索；原始实验报告及源码diff尚待逐项核对。
- 待核：用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。

## round-neck-v2｜Round圆柱颈与圆滑收口v2

- 做法：沿弧长映射flare、逐顶点运动和严格伸长检查。
- 条件：2026-09-25九条红控及C1-C12。
- 观察：静态门通过，用户后续目检未通过。
- 状态：提交说明记载静态门及后续用户反馈；原报告和用户消息待核。
- 身份：5c2a834c051b→d1245f5f2615；用户反馈cd44a7de3091。
- 后继：round-neck-v3。
- 类型及来源：尝试或候选，采用状态以status为准；提交元数据摘要。
- 人工复核范围：`/tmp/balloon-history-review/commits.jsonl`，只读提交subject与变更路径，尚未核源码diff或原始报告；用户接受与结果按待核。（线索，非实现验收）。
- 提交线索：`5c2a834c051be2825416e087385138a7f4194711`，新增round颈部v2（Q72）：B0球身、从球身平滑flare接近圆柱颈再圆滑收口到结口；颈部以放气态为静止参考（轴向0.98、横向1/1.15，标准只变圆），极限整段到λ_ref，极限颈长17.0cm。复制生成器新增颈框cylneck（极限轮廓反解设计、按边长限定拉伸的圆滑收口），复制认证器C1到C12全过且C2为正（C12改为各向异性设计鼓起，新增折角门与超λ_max门，五条红控全红）；上一轮结口上方3.4cm的26.5°折角与超λ_max边（+8.5%）消除，逐边最大为λ_ref。balloonc补丁副本（在TMPDIR编译，不改Sources）；路径样本：data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/README.md, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/assets/round-v2/round.balloonmesh, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/assets/round-v2/round.pycert.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/assets/round-v2/round.ssf.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/dynamics/KinRenderMain.swift, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/dynamics/kin-manifest.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/dynamics/logs/render-kin.log, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/dynamics/render_kin.sh, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/figures/v2-overlay.png, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/figures/v2-vs-B0-L17.png, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/inputs/round-v2/overrides/round.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/inputs/round-v2/round-ice-front.svg；读取提交标题和现有路径清单；未读取源码diff，采样最多12条。
- 提交线索：`d1245f5f26150d859c55181073c5d3d7febe4c40`，修正round颈部v2的独立核查问题RN2-V1到RN2-V5：过渡带改为沿弧长映射（极限horn形flare、边比r在S_B到λ_ref·0.98之间、放气=极限/λ_ref），标准态flare改为单调凹圆角接B0尾部40°锥，内部点改为行权重，收口锥改圆弧、圆滑收口间距下限0.8mm且c_H=6；标准与极限逐边逐三角都不超λ_max（严格），放气到标准到极限逐边逐三角只拉伸（颈管三角按Q72允许0.98，实测0.992），渲染残余翻转只剩结口耳三角6个。认证器新增lambdaMaxOK严格判据、onlyStretchOK与renderFlipOK（B；路径样本：data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/README.md, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/assets/round-v2/round.balloonmesh, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/assets/round-v2/round.pycert.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/assets/round-v2/round.ssf.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/dynamics/kin-manifest.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/dynamics/logs/render-kin.log, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/dynamics/render_kin.sh, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/figures/v2-overlay.png, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/figures/v2-vs-B0-L17.png, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/inputs/round-v2/overrides/round.json, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/inputs/round-v2/round-ice-front.svg, data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v2-2026-09-25/results/measurements.json；读取提交标题和现有路径清单；未读取源码diff，采样最多12条。
- 提交线索：`cd44a7de3091ab4020c0b701a286e8da09b5505b`，登记需求方Q73（默认尺寸通过、另设尺寸滑块）与Q74（round颈部v2目检未通过的意见要点）。；路径样本：docs/requirements-open-questions.md；读取提交标题和现有路径清单；未读取源码diff，采样最多12条。
- 待核：提交标题支持阶段线索；原始实验报告及源码diff尚待逐项核对。
- 待核：用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。

## round-neck-v3｜Round颈部动态前沿v3至v3.2

- 做法：v3前沿、v3.1逐行剖面、v3.2平滑过渡和c-ii软档。
- 条件：2026-09-25证据与用户目检。
- 观察：v3作者几何和运动学证据保全；v3.2及用户目检结果来自提交说明，原始v3.2资料待核。
- 状态：v3.2用户目检通过为提交说明记录，原始用户记录待核。
- 身份：7e55b649bb66→ef8b1d9413b2→a7003f46e457；用户决定395859ffc291。
- 后继：svg-standard-boundary。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/README.md:1`，保全原文为v3，不可作为v3.2红控与用户接受的直接证据。（v3正文已读；v3.2及原用户反馈待核）。
- 检索线索（goal）：`data/investigations/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/README.md:1`，round颈部v3：颈部链与鼓起前沿（Q74）：「# round颈部v3：颈部链与鼓起前沿（Q74）」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/README.md:186`，7 给P3-D2a与P3-D2b的实现含义：「- 过渡段（2.8到5.3）：2个。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/README.md:203`，5 认证与红控：「1. **极限收口形状**：v3收口的narrowing从管宽97%处算起只有2.2cm高（v2为3.5cm），是圆润凸肩加35°到62°的短凹脚。按二维模型的只拉伸约束，结口附近坡角不能超过约40°，做不到长条气球吹口端那样的半球端（`figures/closing-variants.png`）。可选方向有两个：」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/README.md:3`，round颈部v3：颈部链与鼓起前沿（Q74）：「只写本目录：生成器、认证器、轮廓、测量、图、红控、运动学脚本都是v2的复制改动版（`scripts/*_rn3.py`、`*_v3.py`），balloonc仍是把worktree的`Sources`复制到`$TMPDIR`打补丁编出的副本（补丁同v2）；」[自动定位候选，需人工核对]。
- 待核：当前保全文件为v3，v3.2和用户目检须回读对应原始文件。

## window-light-scheduling｜窗口采色CPU调度优化

- 做法：避免慢异步采样重叠，缓存内容并对失败指数退避。
- 条件：2026-09-18替身睡眠113ms；前次截图往返测量113/119/403ms。
- 观察：调度测试实测；WindowServer CPU改善为推算。
- 状态：历史候选，实际机器CPU复测待核。
- 身份：source identity未知。
- 后继：window-light-sampling。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/lighting-cpu-hang/README.md:12`，替身调度测试实测，WindowServer CPU为推算；先前截图耗时未重测。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`data/investigations/lighting-cpu-hang/README.md:1`，五、没做完、以及实测与推测的分界：「# 光照三条：CPU 卡死、窗口光矩形块、窗口参与光照无效果」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（method）：`data/investigations/lighting-cpu-hang/README.md:39`，改法与改前/改后数字：「| c | **指数退避到 30 s**，权限缺失直接到上限且**只记一次日志** | `WindowLightSampler.backoff(streak:interval:maximum:)` / `reportFailure` | 失败与成功同一个 0.2 s 周期，日志只记一次但重试不停 | 0.6 → 1.2 → 2.4 → 4.8 → 9.6 → 19.2 → 30（封顶）；缺权限第一次就 30 s |」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（observation）：`data/investigations/lighting-cpu-hang/README.md:57`，五、没做完、以及实测与推测的分界：「**WindowServer CPU（推算，不是本轮实测）**：前一位实测抓屏期间 WindowServer 从 30%–52% 抬到 40%–70%，」[自动单行原文定位，字段支撑待人工核对]。
- 检索线索（status）：`data/investigations/lighting-cpu-hang/README.md:1`，光照三条：CPU 卡死、窗口光矩形块、窗口参与光照无效果：「# 光照三条：CPU 卡死、窗口光矩形块、窗口参与光照无效果」[文本相似候选，待人工确认]。

## world-comparator-122｜1.2.2与7956 World性能比较

- 做法：恢复未改d9075a6 Core及发布Donut资产，按1/3/5球AB/BA。
- 条件：2026-10-17；1/3/5球AB/BA输入级比较，几何、气量、求解及chart输出不同。
- 观察：World调用中位0.695/1.929/3.334ms对46.360/139.757/233.249ms。
- 状态：同场景有限对照，App FPS和算法单因子未知。
- 身份：d9075a688d43ab5ba6e7992a0513fe8756ee8e26；candidate SHA 795601efdc8114daef90bcaef1a23c8ba69ef90c59e664f05dacbc33e4bea51d。
- 后继：unknown。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/native-performance-baseline-20261017/README.md:82`，10-17异输入as-shipped World对照，1/3/5球中位数；非算法单因素及App帧率。（报告记录及其限定范围；用户原话与产品验收不自动继承）。
- 检索线索（goal）：`data/investigations/native-performance-baseline-20261017/README.md:92`，Shared-coordinate native R2 Stage 1 and timing (2026-10-18)：「The isolated two-leaf c0 candidate passed one optimized Core compile, all focused coordinate/environment/drawable/owner/World controls and a symbol-level optimized Apple ARM64 review. Prepared packet `1V-AoNGszKPXOSgosvy74nzxTC2cIhksn` SHA-256 `e4613ab8e726f62bdae9126292b69f55679」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/native-performance-baseline-20261017/README.md:88`，Exact1.2.2 World comparator (2026-10-17)：「The [isolated comparator](v1.2.2-comparator/RESULTS.md) compiles unchanged recovered d9075a6 Core and the original shipped Donut asset, then records one-body controls and two bounded AB/BA1/3/5 blocks against the existing795601ef binary. Median early full-count World-call wall ti」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/native-performance-baseline-20261017/README.md:88`，Exact1.2.2 World comparator (2026-10-17)：「The [isolated comparator](v1.2.2-comparator/RESULTS.md) compiles unchanged recovered d9075a6 Core and the original shipped Donut asset, then records one-body controls and two bounded AB/BA1/3/5 blocks against the existing795601ef binary. Median early full-count World-call wall ti」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/native-performance-baseline-20261017/README.md:88`，Exact1.2.2 World comparator (2026-10-17)：「The [isolated comparator](v1.2.2-comparator/RESULTS.md) compiles unchanged recovered d9075a6 Core and the original shipped Donut asset, then records one-body controls and two bounded AB/BA1/3/5 blocks against the existing795601ef binary. Median early full-count World-call wall ti」[自动定位候选，需人工核对]。

## round-deflated-ellipse｜round放气轮廓椭圆化

- 做法：按round单形状调整放气关键帧及资产生成。
- 条件：2026-09-17/18逐形状资产审查。
- 观察：原报告有几何对照及一个静默失效问题；具体观感为代理判断。
- 状态：历史资产候选，用户观感采用需回查。
- 身份：baseline ba19a18。
- 后继：round-neck-v1。
- 类型及来源：尝试或候选，采用状态以status为准；项目历史报告或交接摘要。
- 人工复核范围：`data/investigations/shape-assets-neck-nozzle/README.md:85`，round未充气椭圆化过程含静默失效修复；观感为代理判断。（报告支持历史阶段；用户原话按缺口保留）。
- 检索线索（goal）：`data/investigations/shape-assets-neck-nozzle/README.md:85`，4. round 放气态椭圆化：「## 4. round 放气态椭圆化」[自动定位候选，需人工核对]。
- 检索线索（method）：`data/investigations/shape-assets-neck-nozzle/README.md:3`，逐形状颈部与气嘴形态：工作记录与原始数据（2026-09-17／18）：「对应队列第 1 项剩下的三条（逐形状颈宽颈长、round 放气态接近椭圆、四个形状的具体抱怨）。」[自动定位候选，需人工核对]。
- 检索线索（observation）：`data/investigations/shape-assets-neck-nozzle/README.md:103`，4.2 一个**静默失效**的 bug（值得留档）：「### 4.2 一个**静默失效**的 bug（值得留档）」[自动定位候选，需人工核对]。
- 检索线索（status）：`data/investigations/shape-assets-neck-nozzle/README.md:16`，渲染（离屏）：cwd 下的 Resources/meshes 就是被渲染的资产：「# 渲染（离屏）：cwd 下的 Resources/meshes 就是被渲染的资产」[自动单行原文定位，字段支撑待人工核对]。
- 待核：用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。
