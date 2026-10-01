# 绳交互非性能后续实现

2026-10-01Root集成终点：原子重连后端、AppDelegate回调和真实场景身份队列均已应用；4路Release编译及统一功能回归完成，466通过、1单屏跳过、0失败，164个必需方法全部覆盖。新增后端/UI16项与重连队列方法全部通过。原始编译及夹具失败继续保留，下方未编译/未接线段落为历史过程。已随2.1.0build19构建，新的真实鼠标体验仍待验收；中段输入接口仍未注入生产，没有宣称完整绳力学完成。证据见data/nonperformance-product-regression-2026-10-01/runs/edr-native-default-correction-v2/execution.json。

2026-10-01。基于HEAD5621d86和2.1.0build17开展。既有单条绳右键断开、同锁快照与场景身份队列继续有效。当前新增输入和菜单候选未编译、未运行测试、未启动App，不作为产品功能验收。Root负责后端原子重连及统一编译/测试，候选未提交。

## 需求与已有能力

权威需求：`docs/handoff/release-priorities-2026-09-19.md`第23及27行。窗口端右键提供「重新连接到最上层窗口」，普通绳段右键断开。中段拖动可拉出弧线、牵动两端、松手弹回；同层其他窗口推弯、沿边和圆角滑动、绕行长度张力仍须完成。两气球绳和气球窗口绳采用同一方案。此前用户通过的是连接数量菜单与固定窗口边比例锚点，不是完整绳行为。

已有物理命令没有中段牵引入口，绘制折线不能证明实体珠链或窗口接触已存在。普通气球grab命令不能代替绳材料位置受力。此次没有修改Kernel、World2、PhysicsWorld、mesh、休眠/调度或性能算法，未运行性能基准。

## 输入与菜单候选

`ConnectionInteractionRequest.swift`保留真实连接快照、场景对象和目标窗口边比例。窗口端按绘制endpointB判定，距离由App注入屏幕点到米的比例。只有窗口绳的窗口端显示重连菜单，绳中段与气球绳继续仅显示断开。重连动作按点击时最新窗口顺序寻找已提交、非Dock、合法矩形的最前窗口，锚点取源气嘴到该窗口最近边。点击时复核原场景身份、真实连接ID、连接种类及两端身份。源气球删除、旧绳删除、场景恢复/重建、无可用窗口均不发重连请求。

`ContextMenuController.reconnectConnection`必须由真正原子后端注入后才启用重连。未注入时入口置灰，这是候选接线前状态，不是功能完成。禁止把两条独立disconnect/connect命令作为该回调实现，否则目标消失或验证失败可能只删除旧绳。

`InputRouter`新增可注入的中段输入接口，完整begin/move/end接口存在且begin接受时才启动。开始时记录显示折线上的segmentIndex和segmentFraction及按下点，后续不重新选择折线位置。这是显示折线位置，不是已经成立的物理材料身份；未来后端须完成显示位置到真实材料位置的映射，逐段遮挡投影须由可见命中路径提供。移动/松开时复核场景身份及连接存在；新按下或场景改变取消旧手势。右拖超过原5点阈值仍转框选；气球优先命中、新按下Dock保护、已有可见绳命中与遮挡流程沿用。中段接口尚无物理后端接线，不能声称拉弧、带动两端、张力或手感完成。后端须在begin原子核对请求所属场景与真实ID，move/end同样按捕获scope排队并在执行前过滤，禁止混入普通未带身份命令队列。

## 原子重连的后端交接

请求参数：`ConnectionReconnectRequest.connection`是旧真实绳快照，含真实id、balloonA、kind、windowID；`scope`是当前场景对象；`windowID`和`anchor`是点击时选择的新窗口及WindowEdgeAnchor。建议Core命令`reconnectConnectionToWindowEdge(connectionID: Int, windowID: Int, anchor: WindowEdgeAnchor)`，由Root按最终接口命名。

World2FixedScene的已有连接验证和处理落点约1006、1305行。World.swift的WorldRubberBand约887行，id/source/restLength/stiffness/dampingRatio/activationLength不可变，endpoint/isActive/stableWindowID/lastVisibleEndpoint/windowEdgeAnchor可变。建议以旧id查找当前active窗口绳，先完整验证新窗口和anchor，再构造同ID的新band替换原band。保留源结口与材料参数，restLength按当前结口到新端点长度重新初始化，沿现有connectToWindowEdge约10276行的势能差值记账和唤醒逻辑处理。不改求解公式。真实连接缓存失效须遵守现行prepareConnectionPiece合同，保存格式继续现有窗口边比例语义。目标失效、旧ID未知或已变为气球绳时保持原绳，不影响其他绳或共享气嘴。

AppDelegate未应用patch只增加窗口端位置参数，见`data/rope-nonperformance-followup-2026-10-01/appdelegate-endpoint-menu-unapplied.patch`。原子后端完成后，Root还需注入回调及扩展scoped命令队列白名单，保留同锁enqueue/drain/clear、执行前按实际scene过滤。没有修改Root独占文件。

## 验证与待完成边界

已做轻量语法解析：四份候选Swift文件parse成功，exit0。仅证明语法成立，不是类型检查或测试通过。新增`ConnectionFollowupInteractionTests`8项：窗口端范围、折线材料位置、能力启用及最新目标、目标/源缺失不发命令、中段菜单范围、scene切换取消、松开与替换结束一次、无后端/Dock/气球优先。既有生产实现未迎合任何旧测试。

Root必要验证：4路独占Release测试构建；新8项及原SingleConnectionInteractionTests、ScopedConnectionCommandQueueTests、ConnectionHitTests、InputRouterTests、ContextMenuTests、ConnectionBandTests、ConnectionRestorationTests、WindowEdgeConnectionTests和Root新增原子重连测试。菜单/真实NSWindow/Metal套件保持串行，其他适用套件9路复用同一构建产物。原子重连必须测未知ID、目标窗口消失、同ID保留、多个绳不互相删除、旧scene命令失效、存档窗口边比例恢复。后端完成前不启动本候选App或宣称界面验收。

未完成：中段力学入口及两端运动、松手弹回、同层窗口绳接触/绕角、绕行长度张力、快慢拖动手感、完整真实鼠标操作。菜单栏问题挂起，未调查。

## 原子后端实现追加

Root随后授权本任务独占必要连接命令接线。已直接新增`WorldCommand.reconnectConnectionToWindowEdge(connectionID:windowID:anchor:)`；World2FixedScene只增加该case的验证分类与命令映射；World.swift只在既有连接API旁新增`reconnectConnectionToWindowEdge`方法；PhysicsWorld只增加该case与对应legacy方法。Root继续独占AppDelegate及scoped命令队列集成。本次没有更改求解器、数学公式、调度或睡眠判据。

World2按当前真实id、active窗口绳、有效原窗口索引、源结口和新窗口/anchor核对。Scene层另外核对源未被移除、最新incoming/deferred窗口快照里的新旧窗口仍存在、目标非Dock。旧窗口刚关闭时不得通过重连把本应被解除的绳转移到新窗口而复活。无效或过期重连请求不抛物理帧错误，不修改绳或其他命令的执行语义。非法ObstacleSnapshot仍沿项目原规则拒绝整帧，不由重连入口吞掉该错误。

成功时构造同ID替换band，不增nextBandID，保留原source、stiffness、dampingRatio、activationLength，按当前结口到新端点距离初始化restLength，写stableWindowID/lastVisibleEndpoint/windowEdgeAnchor。沿现有连接创建合同记`pendingSwitchEnergy += connectionPotential_after - connectionPotential_before`。仅清该ID的bandPieces，让下一piece从新元数据重建；其他绳cache与值拷贝保持隔离，调用原requestSleepWake。legacy保留同ID与stiffness，并重建该绳的视觉RopeChain，没有给legacy新增不存在的World2能量账本。

新增后端相关8项方法：Core命令JSON往返1项、legacy同ID与无效请求兼容1项、World2真实scene同ID/其他连接保持、失效请求、目标缺席/旧绳inactive、旧窗口同帧关闭不复活、能量账本/缓存和值拷贝5项、Space真实存档恢复1项。与输入/UI8项合计16项新测试，均尚未运行。全部7份后端Source/Test语法parse成功；diff检查通过。Root还须完成统一类型检查/编译和实际测试，接UI回调、场景队列后方可称重连功能完成。

为避免外部World.swift性能装配竞争，新增`data/rope-nonperformance-followup-2026-10-01/backend-baseline/`保留四份接手时源文件及HEAD清单，`backend-only-independent.diff`是仅本轮后端连接case与方法的独立差异。外部源码接回时按该差异合并，不使用本任务World.swift整文件覆盖外部性能实现。source目录同时保存候选Source/Test，`backend-verification-status.json`明确未运行项。

Root首次统一Release构建在ConnectionReconnectTests的私有connections setter测试夹具处失败，尚未运行测试。原输入与错误保留在`data/nonperformance-product-regression-2026-10-01/runs/integrated-initial/`。现已仅修正该测试：合法创建两根窗口绳，用既有KinematicWindow两关键帧和真实World.step形成伸长，明确断言目标绳自身的伸长大于0，再验证重连释放储能、事件账本及缓存。没有开放生产setter或修改生产实现；修正后编译/测试仍待Root统一运行。

第二轮Root统一Release构建通过，失败方法随后因窗口external数组错误触发SIGTRAP，尚不计该方法通过。修正前Source/Test保留在`data/rope-nonperformance-followup-2026-10-01/integrated-fixture-correction-before/`。旧SingleConnectionDisconnectTests只有气球绳且无窗口，external=[]合法；本次两个窗口需完整目标帧，已把两处prepareConnectionPiece参数改为现行world.committedExternal。生产求解器未变，失败目标及未执行serial套件由Root统一重建后补跑。
