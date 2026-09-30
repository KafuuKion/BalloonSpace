# BalloonSpace长期需求盘点

盘点日期：2026-10-01。范围按用户补充扩展至9月27日以前，重点检查1.x后期待办、旧交接、`PROJECT_STATUS.md`历史段、`docs/development-guide.md`决策及后续实现记录。排除液体水内容物本体，也排除当前会话正在处理的2.0发布任务和已应用并完成回归的2.1分岛并行。此文用于需求方评估移除或调整，不代表替需求方取消、接受或排定版本。

判断口径：较新的项目状态、实现记录和明确裁决优先于旧待办；仍有未完成证据且未查到后续关闭记录的列为「仍待做」；缺少近期交叉核对或旧决策可能已被2.x替代的列为「需核实」。行号指本次盘点读取的当前文件行。

## 延后或仍有效的长期待办

| 需求 | 未完成证据与当前有效性 | 用户既有决策 | 依据 |
|---|---|---|---|
| Notes交错后的自行慢移 | 明确延期项，未开始。 | 2.1完成后再由用户确认是否处理。 | [docs/handoff/codex-session-2026-09-30.md:19,49](codex-session-2026-09-30.md:19) |
| notes局部充盈产品化（Q82） | 隔离分配层有若干notes/bunny短验证，但没有进入生产路径；真实物理网格完整循环、完整充气与放气的事件功和耗散账本（LF12）及产品画面仍未验收，且历史notes完整放气在第2359段因`seedTriangleInfeasible`失败。 | 局部充盈实验默认关闭；notes充气次序按9月27日裁决更新，不能将分配层通过外推为真实物理或其他形状通过。 | [docs/requirements-open-questions.md:406-414](../requirements-open-questions.md:406)、[PROJECT_STATUS.md:155,183](../../PROJECT_STATUS.md:155)、[docs/handoff/release-contract-audit-2026-09-30.md:38](release-contract-audit-2026-09-30.md:38) |
| 窗口自动让位与冻结后重建（N4、F4） | 产品自动入口继续关闭；历史真实round窗口长门出现35.48mm窗口交错、回程未重接触、F4未触发；盖板标准工况连续24段冻结门未触发，后续披露已接受。 | Q79已确定同一球窗对多行证书权重相加、并列按稳定ID排序；Q83允许冻结球与移动窗口穿入时提前将该球窗对暂缓并重算。 | [docs/handoff/cursor-startup-2026-09-28.md:35-37,42](cursor-startup-2026-09-28.md:35)、[docs/requirements-open-questions.md:391-394,416-420](../requirements-open-questions.md:391)、[docs/handoff/release-contract-audit-2026-09-30.md:22](release-contract-audit-2026-09-30.md:22) |

## 旧清单仍登记，但版本或现行性需用户评估

| 需求 | 未完成证据 | 当前有效性判断 | 用户既有决策与依据 |
|---|---|---|---|
| D1连接入口按选择数量变化 | 1只球连接最上层窗口、2只球彼此连接、3只以上置灰的交互要求仍见1.x追加需求清单；代码已有连接命令和窗口连接基础，但本次未找到该完整菜单行为已实现的确认。 | 需核实是否仍希望纳入后续版本，以及当前2.x菜单是否已部分覆盖。 | 明确为初版非刚需；窗口端连接规则已接受。见[release-priorities:15-27](release-priorities-2026-09-19.md:15)。 |
| D2按指定应用触发独立节能 | 旧清单要求按bundle identifier监控目标应用并配置独立节能来源，目标应用退出后可自动停用；当前本轮Q65睡眠与性能减速不能证明此功能已实现。 | 需核实是否仍保留。 | 初版非刚需；用户接受目标应用退出后默认自动停用，且不使用高频轮询。见[release-priorities:15-31](release-priorities-2026-09-19.md:15)。 |
| D3透明度随拉伸变化 | 旧清单把它列为超低优先级探索；开发指引提到着色器已消费lambda，不能直接说完全没有映射，但未见该映射经过产品观感评估。 | 需核实现有lambda映射是否满足原意；用户已接受低优先级。 | 先核对现有实现再决定是否改。见[release-priorities:19-21,31](release-priorities-2026-09-19.md:19)。 |
| 图案编辑体验和菜单目检 | 旧项目状态称图案批次1至6已实现，但排版、画布手感和菜单尚待需求方目检；未找到后续关闭证据。 | 实现状态已完成，用户体验验收状态需核实。 | 用户曾决定材质与图案默认全做，优先做不可砍项。见[PROJECT_STATUS.md:672-676](../../PROJECT_STATUS.md:672)、[release-priorities:31](release-priorities-2026-09-19.md:31)。 |
| EDR高光在HDR显示器上的验证 | 渲染侧已完成，显示侧需在HDR屏实测；未找到后续验收记录。 | 该功能默认关闭，显示侧验证状态需核实。 | 见[PROJECT_STATUS.md:674](../../PROJECT_STATUS.md:674)、[development-guide:785](../development-guide.md:785)。 |
| SVG自定义形状导入 | 2.0.0后续能力，当前App仍用封闭`BalloonShape`标识，未映射资产会降级；App内导入界面和开放标识未完成。 | 明确延期，但没有指定具体版本。不要列为2.1必做项。 | SVG导入延后到2.0.0之后，须支持气嘴定位或颈部区域指定。见[requirements Q76:358-362](../requirements-open-questions.md:358)、[release-scope-audit:25,32](release-scope-audit-2026-09-30.md:25)。 |
| Q65局部唤醒 | 当前普通用户命令仍会全局唤醒，2.1范围明确排除局部唤醒。 | 未完成且已明确不纳入2.1；后续版本未定。 | 见[codex-session:45](codex-session-2026-09-30.md:45)、[v2.1范围:9](v2.1-release-scope-2026-09-30.md:9)。 |
| 过载时可选削减Newton迭代的长期能量与观感验证（Q65） | 设置持久化、设置页控件代码和World2产品接线已存在，且有设置与过载告警组合的产品桥门。仍需真实长时序与代表场景的能量变化、回弹效果测量；设置说明也明确当前容差方案的效果尚未测量。 | 用户接受该项为可选设置，默认关闭；需要保留副作用说明。此处只列长期效果验证，不列实现接线。 | [SettingsStore.swift:192](../../Sources/BalloonSpace/SettingsStore.swift:192)、[SettingsView.swift:339-342](../../Sources/BalloonSpace/SettingsView.swift:339)、[World2FixedScene.swift:385,1072](../../Sources/BalloonWorld2/World2FixedScene.swift:385)、[World2ProductSmokeTests.swift:19-23](../../Tests/BalloonSpaceTests/World2ProductSmokeTests.swift:19)、[ProductAssetBridgeTests.swift:130-151](../../Tests/BalloonWorld2Tests/ProductAssetBridgeTests.swift:130) |
| 橡皮筋绳珠碰撞及绳重反作用 | 1.x记录明确留作后续开关；当前`RopeChain`不参与碰撞，也不反作用到气球。 | 旧文档明确推迟，没有当前版本承诺。需评估是否还需要。 | 见[development-guide:554](../development-guide.md:554)。 |
| Q47形状参数稳定性系统排查 | 需求记录建议先换混沌状态度量，再查目标可达性，最后评估求解器条件数；明确不阻塞当时队列。 | 探索项；需核实2.x重构后的问题是否仍成立。 | 见[requirements Q47:143-169](../requirements-open-questions.md:143)。 |
| Q48旧模型持续接触残余运动问题 | 旧审计曾定位接触位置搬运造成的速度偏置，并提出按新增穿透量修正；这是旧`SoftBalloon`路径记录。 | 现行性未核实，不据此声称当前2.x存在该问题；先确认2.x是否有对应现象，再决定是否保留。 | 见[requirements Q48:171-195](../requirements-open-questions.md:171)。 |

## 已完成、撤销或被后续决策取代，不列为当前待办

| 旧条目 | 核对结果 | 依据 |
|---|---|---|
| 自定义气体种类 | 已在v1.3将封闭枚举改为可注册定义；旧Q46「待后续实现」已经过时。 | [development-guide:1144](../development-guide.md:1144)、[Sources/BalloonCore/PhysicsWorld.swift:246](../../Sources/BalloonCore/PhysicsWorld.swift:246) |
| 图案叠加批次1至6、图案种子持久化 | 1.x队列历史标记批次1至6完成；Q54种子持久化原计划放在批次4，不应仅凭旧Q54状态再次列待做。本次未核对当前UI目检是否已正式关闭。 | [PROJECT_STATUS.md:672-678](../../PROJECT_STATUS.md:672)、[requirements Q54:207-215](../requirements-open-questions.md:207) |
| Q42甜甜圈极限时孔洞缩小 | 需求方后续明确不再要求，旧清单仍有相反记录。 | [PROJECT_STATUS.md:1890-1892](../../PROJECT_STATUS.md:1890) |
| Q43按压力一致推导区域标准拉伸比 | 后续记录称已作为多腔形状默认行为落地，单腔形状不受影响。 | [requirements Q43:123](../requirements-open-questions.md:123) |
| Q44隐式膜直接解 | 旧实验已证实按压锯齿且表现差，需求方决定不作为卡点并回到迭代方案；与2.x柔性约束求解器方向不同。 | [requirements Q44附近:131-135](../requirements-open-questions.md:131) |
| Q49至Q53图案设计裁决 | 旧待确认清单被后续需求方逐条定案，历史项目状态记图案批次1至6完成；不能把旧的「待需求方定案」重新列为未实现。 | [requirements-open-questions.md](../requirements-open-questions.md:197)、[PROJECT_STATUS.md:672](../../PROJECT_STATUS.md:672) |
| Q71颈部柔软度覆盖及旧存档兼容 | 已实现逐球出生默认值和覆盖值的保存、恢复、修改、清除及尺寸变更保留；合法旧覆盖不再阻止恢复或写回。颈部充气时序本身仍未接入默认物理模型，归入局部充盈专项，不是存档兼容缺口。 | [compatibility-metadata:15,19-24,39](compatibility-metadata-2026-09-30.md:15)、[WorldPersistence.swift:201-225,277-313](../../Sources/BalloonSpace/WorldPersistence.swift:201) |
| Cursor充放气位置兼容 | 旧审计中的强制改成nozzle描述已被兼容修正取代：默认2.x接受nil或有限cursor命令，但按统一气体模型执行；设置页保留原持久值并禁用位置选择器。该修正不提供局部充放气，局部物理能力仍归入Q82专项。 | [compatibility-metadata:25-27](compatibility-metadata-2026-09-30.md:25)、[World2FixedScene.swift:1231-1234](../../Sources/BalloonWorld2/World2FixedScene.swift:1231) |

盘点限制：本次通过当前文档、代码引用和后续决策进行静态交叉核对，没有启动App、测试或编译。标为「需核实」的条目保留证据与疑点，等待需求方评估移除或调整。
