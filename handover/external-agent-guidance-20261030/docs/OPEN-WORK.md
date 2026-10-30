# 未完成工作 — 外部接续清单

优先级是工程建议，按高难与用户收益安排；不是用户新增固定顺序或硬阈值。本方本阶段收口后不继续这些新开发。先确认 `CLEANUP-STATUS.md` 已有实际完成结论，再按用户交接安排接续。

## H1 持续交互稳定性与可见观感（高难 / 高收益）
- **目标**：连续重复抓取、改尺寸、新增/删除、连接替换和窗口运动后，世界保持可操作、几何合理、观感连贯。不要用静态截图代替动态过程。
- **复现**：保留真实第 539 checkpoint、同第 540 删除 Heart/新增 Heart 与 Round 尾段、基线失败和修复日志。原长流程计划 1800，实际只到 555；基线短尾 554 后失败，固定短尾到 600，差异明确保留。
- **源码**：`Sources/BalloonCore/PhysicsWorld.swift` 的 deleting-body lifecycle；`InputRouter.swift`、`R141OwnedAppRuntime.swift`、`ConnectionInteractionRequest.swift` 和 `RopeMidpointMechanics.swift`。
- **已试结论**：原代码删除后仍做膜/气体积分，加载过的 Heart 退场自交而全局停止；只对已删除体受检刚性退场，活动球验证不变，可解决该尾段。现有 checked between-frame transform 可复用，不需要关闭 lifecycle 检查。
- **未完成**：未运行长流程剩余；真实 App shaders/材料、连接带宽和圆角、操作延迟尚须用户视角检查。退出中轮廓的点击资格未证明完整：旧代码释放既有连接，但快照没有通用 isRemoving 命中过滤；这是待调查事实，不是已证 bug 或新用户要求。
- **建议下一步**：先接实际最终平台源码，沿已保留必要轨迹补后续用户场景；出现失败先判断实际影响及最短通用修复，不扩成无限随机矩阵。

## H2 R18 多显示器与系统状态 / 生命周期（高难 / 高收益）
- **用户范围**：主屏默认，可启用其它显示器与模式；Space/原生全屏/Mission Control/锁屏/屏保等行为，Stage Manager 不作当前专项。原v1与Q34已全文核：同批球跨桌面Space保持状态，原生全屏Space不显示，MissionControl/锁屏/屏保暂停；不能把旧编译 target 宣称支持验收。
- **源码导航**：`DisplayManager.swift`、`LayerManager.swift`、`WindowTracker.swift`、`AppDelegate.swift`、`R141OwnedAppRuntime.swift`。
- **现有证据**：普通启动/存档恢复/安全退出已通过限定链；R14 resize-save-freshrestore 与 R22 多源节能在离屏限定测试有证据。
- **源码现状**：已有AppSettings.mainDisplayOnly=true，经AppDelegate绑定DisplayManager.mainOnly；不能因DisplayManager内部初值false就误判产品默认不符。以下平台组合仍未证。
- **缺口**：真实屏幕 hide/restore、实际鼠标 resize 和系统组合未完全验证；真实硬件/系统状态属于平台验证，不可由云端 Core 或离屏 GPU 冒充。
- **建议**：基于用户实际配置选择代表性最小组合，不无意义重复全部旧矩阵；不得改系统安全设置或绕过会话限制。

## H3 长期输入：⌘整体固定 + 局部拉扯、触摸板压力（高难 / 高收益）
- **用户原文**：`requirements/LONG-TERM-INPUT-USER-QUOTES.md`。
- **源码导航**：`InputRouter.swift`、`AppKitPressureHost.swift`、`PressureGestureCoordinator.swift`、`PressureEventBridge.swift`、`PressureDepthMapping.swift`、`PressureCalibrationSettings.swift`、Core `PressureForceConsumer.swift` / `PressureDepthVolume.swift`。
- **已有而非从零**：压力消费、容量位移、旧采样时间持续 held lease、同帧渲染、OFF/release 清空有实际离屏证据；Command-depth 已有物料中心对应修复，不可按 10 月 14 旧报告一概称未实现。
- **未验**：真实 NSEvent 硬件、系统默认点击力度可读性和跨设备基准、实际用户力的安全上界、两种 ⌘模式整体固定体感、边缘衰减完整组合。没有物理标定不能给 pressure 冠以 Newton，应用不能保证阻止用户继续施力。
- **建议**：先核最终当前源已做内容；用受支持 API 与实际硬件验证剩余体验。不要恢复已完成/被替代的问题，不用新增参数矩阵代替手感判断。

## H4 R23 自定义曲线的生产应用（高难 / 中高收益，按用户后置顺序）
- **事实**：曲线库编辑 T(λ)、压力预览、保存/重开/跨进程持久化及退出草稿保护已经实测。不是生产动态材质 apply 已完成。
- **源码导航**：`MaterialCurveLibraryView.swift`、curve library/store 和 Core 材料律/`FrozenMaterialResponse.swift`；以最终源树定位实际消费者。
- **现状**：主数值路径已有 C1 切线外延和气量 demand 外延，不能说全局仍被旧 λMax 硬帽锁死；条件 C2/旧 fallback 不等于主路径。自定义任意曲线的生产动力学/存档兼容另查。
- **用户顺序**：所有当前 2D 目标完成后才统一延伸曲线；不为提前统一无收益改当前物理。Windows 冻结不是该前提中的待做任务。
- **建议**：接手可先只读明确能力与依赖，真正实现遵守上述用户顺序；旧“压力曲线”“张力曲线”分清，不把编辑器预览通过扩大成动力学通过。

## H5 R21 光照、HDR/EDR、背景模糊（高难 / 体验收益，需核原始要求）
- **源码导航**：`WindowLighting.swift`、`LayerManager.swift`、renderer/shader、设置与显示器能力路由。
- **范围**：窗口参与采色/光照、HDR/EDR 开关与 sparkle、背景模糊可开关/调量/保色。旧原型未达用户目标；现有资料不支持“已获采屏后自行模糊路线授权”。
- **源码现状**：已有EDR开关消费、rgba16Float / wantsExtendedDynamicRangeContent / extendedSRGB路由；WindowLightSampler已有ScreenCaptureKit均色、背压与节能退避。不是从零待实现；已有采色功能不等于获准新增采屏模糊路线。上述关键属性也已在用户亲自提供的实际native stage源树核实（非只看cloud快照）。
- **未验**：实际 EDR 屏幕效果、成本和菜单栏/背景组合。平台能力结论必须限定 SDK/环境，不说所有系统永远不支持。
- **建议**：优先复核已明确用户目标和现有公开 API；不能将历史探索方案/阈值冒作约束，也不能因“后续”丢失需求。

## M1 R19 设置、持久化和全部产品入口（中难 / 高收益）
- R19 最近仅验证受保护 C1 非模态拒绝/恢复显示、合法 diffuse 修改；并未覆盖全部设置。union 新材料参数与旧/新球混合恢复在云端有证据，平台收口结果待最终更新。
- 保留中英日/随系统、Dock/菜单栏/login、全角/非法输入、范围、颜色/材质/alpha、形状池、气体/环境/时间/摩擦、快捷键冲突/选中对象、世界存档/CLI等用户范围；原始表已关联 ORIGINAL-REQUIREMENTS-INDEX.md；逐项实际状态仍不能冒称全面验收。
- 源码：`AppSettings.swift`、`SettingsStore.swift`、`SettingsView.swift`、`SettingsTabs.swift`、`Localization.swift`、真实设置 admission 消费者。
- 不把“新 namespace拒旧envelope”的旧结论当已实施迁移；需按当前消费者确认。安全退出/原状态保护继续保持。

## M2 液体/混合与自定义 SVG 的完整行为（中高难 / 中高收益）
- 已有独立 1.4.0 与 SVG 本地发布基线、单腔有效实现和相当多限定测试，不重做全史。当前 union 有 wet-pressure 一条路径通过；并不证明任意 gas/liquid/shape/自定义输入。
- 关注实际内容物流转、压力手势/释放/恢复、极端空量与首水/放空、SVG 有效/无效输入、编辑/修订/保存恢复、失败清楚回退。以当前源和最短受影响流程为准。
- 用户不要求破裂/断裂；单腔规则保留，不恢复旧多分区网络。

## M3 后续整 App 可见 60 fps
- 当前临时 50 fps基本满足不等后续60或全部目标完成；云端 Core ms、离屏GPU cadence、20fps采样录像不是可见FPS。
- 建议在最终平台源码与真实代表场景复用既有测量方式，分离模拟、GPU完成、实际呈现；先改善真实瓶颈和体验，不以60.000精度无限调参。

## 冻结项
Windows 2D 移植：用户明确冻结到再次通知，不当作需要外部优先攻克的高难任务，不拿来阻塞其他目标。
