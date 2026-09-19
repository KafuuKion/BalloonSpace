# 物理参数设置范围盘点

盘点基线：当前main`edd1e91`，Core仍沿用旧物理基线。本次只读核对决策208、214、215、216、当前定义和调用，不运行测试或编译，不修改源码和主文档。

判断标准：只有用户能理解、能观察到结果、并且有明确需求需要调节的量，才进入`PhysicsSettings`和设置页。用于诊断、候选对照、求解器收敛或某一类内部几何的static保持内部。重构将退役的帽、兜底和候选不因已经存在static就变成产品功能。

## 现有用户设置

|参数|当前入口|持久化与IPC映射|结论|
|---|---|---|---|
|`PhysicsSettings.maxFrameDisplacement`|`Sources/BalloonCore/PhysicsSettings.swift`，由`PhysicsWorld.clampFrameDisplacement`消费|`AppSettings.maxFrameDisplacementMM`；`SettingsTabs.swift`「单帧位移上限」；`SettingsStore.physicsSettings`换算毫米到米；`PhysicsSettings`随`WorldCommand.applySettings`进入IPC|已经是产品设置，不新增重复项。它控制退避限速窗口内和刚回普通层后的单帧质心搬运上限，用户可理解为「一帧跳多远」。|
|现有退避、柔软程度和气量设置|`AppSettings`、`SettingsTabs.swift`、`SettingsStore.physicsSettings`|由`AppSettings`的`Codable`配置保存，再经`WorldCommand.applySettings`发送|保持现状。决策214到216的新增static不应复制成同义设置。|

## 建议提供产品设置

|参数|实际作用与用户可理解性|当前代码入口|最小实施建议|
|---|---|---|---|
|`PhysicsSettings.maxContactTransportPerFrame`，默认0.040m/帧|决策208的窗口接触搬运上限，处理窗口追踪采样间隔造成的一帧大搬运。用户可理解为「窗口推动气球的单帧位移上限」，与已有`maxFrameDisplacement`不同：前者只在窗口接触帧生效，后者只在退避相关窄窗口生效。取无穷可关闭，但产品页不必暴露「无穷」文字，可沿用现有上限输入的最大值语义。|定义于`Sources/BalloonCore/PhysicsSettings.swift`，消费点为`Sources/BalloonCore/PhysicsWorld.swift`的`clampContactTransport`路径。当前没有`AppSettings`字段、`SettingsStore`赋值或`SettingsTabs`控件；已有`WorldCommand.applySettings(PhysicsSettings)`可承载。|优先接入这一项，位置紧邻「单帧位移上限」，显示「窗口接触单帧位移上限」，单位mm/帧。增加`AppSettings`字段、现有Codable缺省读取、`SettingsStore.physicsSettings`毫米到米换算和`SettingsTabs`绑定即可。默认40mm保持不变。无需新IPC命令、flag或兼容包装。|

这项是否最终保留仍要看重构后窗口插值是否已经覆盖真实失败路径：如果插值完全消除该搬运入口，先不暴露设置，避免把退役兜底变成产品契约。若入口仍支持，按上表最小接线。

## 保持内部的决策214参数

这些参数来自放气态抓取、抓取衰减和球间缠绕的A/B，当前由static直接控制；没有明确用户需求要求逐项调节。它们的失败判据是具体场景的跟随率、交错、自交或异常移动，失败后应回到对应探针和代码入口定位，不把开关交给用户解决。

|参数组|当前定义和调用|范围判断|
|---|---|---|
|`SoftBalloon.deflatedGoalWidthEnabled`、`SoftBalloon.riskWidthSlackFade`|`SoftBalloon.deformationRisk`与目标形状宽度计算|已采用的实现口径，用户不应在「放气态目标形状」和旧错误宽度之间切换，保持内部。|
|`ContactSolver.grabFadeGapFloor`、`ContactSolver.grabFadeGate`、`ContactSolver.grabFadeDirectional`|`ContactSolver`抓取穿透预测衰减入口|`grabFadeGapFloor`是子步几何死区，`grabFadeGate`和`grabFadeDirectional`是候选口径；属于接触算法参数，保持内部。当前默认的方向化候选仍是A/B信息，不宣称已解决其他拖拽问题。|
|`ContactSolver.earWrapMinHostSlack`、`earWrapMinEnclosedFraction`、`earWrapMinVertices`、`earWrapMaxAgreement`|耳朵缠绕识别和统一侧推|只对特定拓扑和形状生效，用户无法从设置含义判断安全结果，保持内部。两只放气球异常移动若再失败，回到`earWrap`探针和接触路径。|
|`PhysicsWorld.grabBrakeSlewEnabled`、`grabBrakeSlewPerSecond`、`grabMaxForceWeightMultiple`|抓取合力上限候选，水球场景的备选|决策214明确有的候选无可用窗口或留需求方定夺，未形成产品需求。保持内部，不以隐藏static冒称水球跟手问题已解决。|
|`PhysicsWorld.grabPenetrationFade`及相关诊断static|抓取穿透A/B和诊断|用于调查和回归对照，保持内部；不在设置页暴露关闭自碰撞或关闭衰减。|

## 保持内部的决策215参数

`SoftBalloon.neckStretchClamp`、`neckStretchRing`、`clampSweeps`、`neckEdgeExtraSweeps`、`knotWidthBasisClamped`、`neckWidthClampEnabled`、`neckWidthAllowance`、`neckWidthStations`、`neckWidthSpanGuard`、`neckWidthSweeps`、`neckWidthRelax`、`knotBeyondClampEnabled`、`knotBeyondAllowance`、`knotStemAllowance`、`nozzleTargetSqueezeCapEnabled`、`unfoldSkipsFlatNozzle`和`unfoldSkipsContactedVertices`均是颈根、结口、气嘴区的几何约束或翻转兜底参数。

它们的实际调用集中在`SoftBalloon.projectEdges`、`projectGasArea`、`unfoldInvertedRegions`和结口几何路径。用户能看到「气嘴顶墙自扭」或「结口挤压」，但不能把站数、扫掠轮数、允许倍数和跳过条件理解为稳定的产品控制；这些量还与资产、腔面积和接触顺序耦合。保持内部。若未来要提供用户可见控制，应先形成明确需求，例如「气嘴是否允许顶墙翻转」，再单独定义语义和验收，不把当前static逐项搬到设置页。

`knotBeyondFollowsShapeParameter`、`knotWidthRatio`、`knotTipRatio`等候选或资产合成参数也保持内部。它们改变几何生成和资产表，不能作为运行时用户调节项。

## 保持内部的决策216参数

|参数|当前入口|判断|
|---|---|---|
|`LayerManager.atomicSurfaceHandover`|`LayerManager.handoverKeys`和提交顺序|这是交接正确性规则。用户不需要选择「同一帧画一张还是两张表面」，保持内部并固定为采用值。|
|`RetreatStateMachine.minRetreatDwellSeconds`|退避状态机的最短停留判据，默认取`PhysicsWorld.retreatSpeedLimitSeconds`的0.35s|是滞回时间常数，用户不可直接感知其物理含义，保持内部。若需求方要调「退避多久回来」，应先提出用户语义，再重新设计一个明确设置。|
|`RetreatStateMachine.restShapeReleaseEnabled`|退避返回时的静息形状覆盖判据|决策216已证明当前为无收益空操作，保持关闭和内部，不提供设置。|
|`RetreatStateMachine.freeSpanReleaseFactor`、`freeSpanMinVerticalOverlap`|退避返回的自由缝宽和竖向重叠候选|当前安全档关闭，激进档会碰撞既有253格标定；属于未验收候选，保持内部，不因存在钻缝症状就暴露。|

## 最小实施顺序

1.先不动决策214到216的static。它们没有明确用户设置需求，暴露后会把调参责任转给用户，也会固定未来重构要退役的内部路径。
2.若决策208的窗口接触搬运上限在插值后仍是实际支持路径，只新增一个`AppSettings`字段和一个设置页控件，并沿现有`SettingsStore.physicsSettings`与`WorldCommand.applySettings`映射。默认值保持40mm/帧，先不新增独立IPC消息、flag或迁移框架。
3.接线后只验证一个具体失败：把设置改为较小值时，窗口接触帧的质心搬运是否按该字段变化，而退避换层的已有`maxFrameDisplacement`路径是否不变。若两者无法分离，停止接线，回到`PhysicsWorld`两道闸的作用域定义，不新增第三个帽。
4.未来重构若移除窗口搬运兜底，应同时移除该设置建议，不保留无调用的产品字段。

## 当前结论

当前明确已有用户设置是`maxFrameDisplacement`及既有退避、柔软程度、气量设置。当前唯一有明确理由考虑新增的是`maxContactTransportPerFrame`，但应先确认窗口插值之后该路径仍存在。决策214到216新增的其他static全部属于已采用实现、诊断、候选或内部几何参数，暂不进入`PhysicsSettings`或设置页。
