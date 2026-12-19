## 2026-12-12用户实机观感

用户补充原则：「拉长气球可能是符合预期的，因为气体就是会redistribute。请用物理常识去评估过往agent设定的限制，不要反而让项目偏离目标」。当前没有禁止拉长或强制贴窗的用户要求。

用户原话：「报一个观感问题：现在颈部膨胀会有异常鼓起部分，没有带着肩部一起平滑鼓起，如截图。这个也是需要修复的。现在性能确实显著优化了，没有可感知的卡顿和掉帧。还有一个问题：窗口深挤压的时候，如果快速移开窗口，气球只会慢慢匀速展开，可见与窗口之间有空隙，不符合观感直觉。我接受气球突然弹起，不需要为了保持气球不弹起而违背物理常识」。

用户原始截图：[截图1](images/20261212-user-observation/observation-1.png)、[截图2](images/20261212-user-observation/observation-2.png)。原件及副本SHA-256分别为`75285bf5c632d1ed3d285def61a173b4f6f4f292bd5f7504457493de03738cda`和`f70009073c0437c88c8d148c45342e9e3de8e12cae6facf92b32b1ddb4fb4089`。

## 2026-12-05 至 12-07 用户裁决补记（2026-12-07 从进度日志与会话原话补录）

1. **可见尖刺**：「当前预览中的spikes在实际渲染中都是不可接受的」（用户在 2D 会话中的提醒，2026-12-06 前后；接手指引第 2 节照录）。尖刺普查「与基线相同」不等于没有尖刺。
2. **测试范围**：2026-12-05 约 22:40「请避免在不必要的时候运行full test suite，只跑必要的部分。」；2026-12-06 约 22:10「Mac资源非常紧张。对于测试，请只跑必要的」「对于已在跑的不必要测试，允许强行停止」「如果确实必要，则不用强行停止」（进度日志第 198、240 行）。
3. **上屏测试**：2026-12-05 约 22:55「允许上屏测试」（进度日志第 199 行）；2026-12-06「screen takeover也是允许的」（本页 2026-12-06 节）。
4. **推送**：2026-12-06 约 22:50「未完成工作也可以push」，当时适用于 `claude/2d-continuation` 及其旁支。〔注 2026-12-15：用户本轮明确授权本项目工作直接推送至远端 `main`；仅适用于本轮范围。后续推送按当次明确授权确认目标分支。合入主线的本轮授权不包含对外发布、签名或公证；个人资料边界继续有效。〕
5. **调度（最新，2026-12-07 约 00:05）**：「得到新通知：额度已被extend，因此在你完成这部分之后，仍然可以继续推进项目。请你（主线程）持续逐个推进先前留下的未完成的工作；简单任务仍然可以给低成本subagents（sonnet/haiku），数量无上限。如果你在等待构建或测试，可以发起Opus subagent先开始做另一项未完成工作，与你并行；它也可以自由发起低成本subagents。……在每一个有价值的节点都保持项目可交接给后续agent。」此前各条调度（本页 2026-12-06 第 2 条等）按时间被它取代。
6. **数据与本机**：2026-12-06 约 23:05「对于the only copies of some results，可以派一个低成本subagent去salvage结论。避免留下大体积文件。本机可能会重启或不再用来推进此项目。」
7. **文档清洗（2026-12-07）**：「Do not remove my requirements or decisions, unless I explicitly stated that they are no longer in effect, no longer needed, or already replaced.」被取代的旧条目一律原地加注〔注 2026-12-07：…〕，不删除。

## 2026-12-06 用户：里程碑版本、调度、退避返回缓出默认开、性能过载判据、并行项目（约 12:00–14:00）

1. **里程碑版本（约 13:50）**：用户原话「今天的22:00前（期望时间）/23:00前（hard deadline），期望做出一个里程碑版本。待办列表中未做的不需要全做完，但是已做的功能都要完整且可用（不强求实机测试）。未完成的可以保留在版本内，但边界要在进展文档中记录清楚。在里程碑版本发布后，后续工作以随时可中断、可由其他agent接手的方式进行。」做法：已做的功能要么修到完整可用，要么屏蔽并写明；未做的边界写进 HANDOFF-PROGRESS.md、PROJECT_STATUS.md 与发布说明；里程碑标签打在 claude/2d-continuation（签名/公证、合入 main 从未授权，须先问用户）。
2. **调度（约 13:50）**：「仍然可以用主线程 + 默认2个、最大3个Opus subagents + 不限的sonnet/haiku + 按需的Fable来进行」。约 14:10 补充：「由于5小时额度的限制仍然存在，请避免3个Opus长时间持续运行。第3个slot是给真正急、真正有价值的短任务留的」——长时间运行的 Opus 线程至多 2 个。约 16:55 再改：「额度消耗仍快于预期，可以将默认Opus subagent数量改为1，最大2；其他不变」；约 17:00 更正：「默认Opus subagent数量为1的时候，直接由你（主线程）工作并派出其他低成本subagent，应该额度效率更高一些」——默认那 1 个 Opus 就是主线程本身，由主线程做需要 Opus 的工作并派 Sonnet/Haiku 子代理；默认不开 Opus 子代理，至多 1 个（连主线程共 2 个），Fable 按需不变。〔注 2026-12-07：调度规则此后多次变更，最新一条见本页顶部「2026-12-05 至 12-07 用户裁决补记」第 5 条。〕
3. **退避返回缓出默认开**：用户对「Turn on the eased retreat exit by default?」答「Yes, turn it on」。即 `PhysicsWorld.retreatReturnExtrusion = true`（线程 U，45ca64b1；退避返回时推力限在退避最大速度、受限期间延长入场，只往有空间的一侧推、不往出口对侧推）；`retreatReturnMaxCut` 保持 0（关）。
4. **性能过载判据**：用户原话「CPU overload: 近5秒内平均帧率低于30fps就可以算overload」。取代需求 v1「应用占用大于100%的CPU或GPU」的按一个核计算（2026-12-06 11:50 上屏实测：20 球真实 60 Hz 跑得动，却因进程 CPU 超过一个核被连续减速）。开发方口径：只在满速档（非暂停、非冻结、非节能降频、非入睡低频）统计实际推进的世界帧，有意降频不算过载；缓冲时长设置与过载后的行为设置照旧。
5. **并行项目（约 13:55）**：「请确认当前项目是BalloonSpace；现在本机有另一个项目（BalloonBox）在并行，因此请避免互相干扰」，随后「CPU等资源消耗无需特别留意。当前本机资源充足。screen takeover也是允许的。二者冲突的概率很小」。做法：本项目不读写、不构建、不结束 BalloonBox 的任何文件或进程（~/Documents/Dev/BalloonBox、/private/tmp/claude-501/bbwork、进程名 BalloonBox），按精确进程名匹配；上屏测试可占用屏幕。

## 2026-12-06 用户对水体静止、读数、甩窗退步重算与按压的答复（约 09:45）

1. **`windowSweepCarryOnBackoff`（Donut/Treble 被高速窗穿过）**：用户原话「我倾向于右侧的on；但是当较大窗口直接贴到屏幕边缘时，气球能否正常退避？如果这会额外增加复杂度，可以还是沿用左侧的default」。即：倾向开；条件是较大窗口直接贴到屏幕边缘（把球夹在窗与屏边之间）时球仍能正常退避；若为此要额外增加复杂度，则保持默认关。开发方先测这一情形再定。约 10:45 开发方实测（探针 wsweep 新增 edge：1.2 m 宽窗口按每帧 0.1/0.4/0.9 m 或一跳移到与屏幕边齐平、盖住球；七族、球在屏中或贴近屏边、整高/半高、有无重力，共 224 例）：开与不开都无拒帧失败、无丢帧，212 例逐项相同，其余 12 例有好有坏、幅度小，不需要额外机制，故按用户倾向默认开。两种设置共有的问题：较慢（每帧 0.1 m）的大窗贴边时，球先退避、约 20 帧后在窗口仍盖着时回普通层并被弹过屏幕（单帧最大 100–190 mm），（12:00 更正：不是返回弹开，而是窗口先把球压在屏边压到面积 0.1–0.6 才触发退避，进前层回胀时被挤出；返回本身平稳；属进入退避过晚，待做。）
2. **水体/静止选项按开发方建议默认开**（「同意你的建议」）：`substepStaticFriction = 3` 配 `substepStaticFrictionPatch = true`（含水体与入睡逻辑认为静止的干体，按接触片整体）、`crushRetreatNeedsWindowHold = 2`（所有体：面积亏空只在窗按住时计入挤压）、`liquidSurfaceSleepsSettled = true`（显示液面时，液面平静后可入睡）。
3. **储存速度读数选项 `storedVelocityExcludesTransport`**：「这部分可以由你决定是否开启」——由开发方决定。开发方决定默认开（只改读数，运动逐位不变；静止与入睡体的速度读数如实）。
4. **按压时结口折叠**：用户问触发条件与实际观感，并指出「如果保持30N，则这个功能没有实际可见效果」（30 N 下按压凹陷几乎看不出）。开发方给出触发条件与视频后再定按压力度。约 10:00 已发视频（Round、Heart 各 30/100/270 N 按住按压，结口放大）：30 N 凹陷 1.3/2.2 mm、结口无可见变化；100 N 颈部可见扭折；270 N 凹陷 12/17 mm，Round 结口揉成团、Heart 颈部塌陷并在结口伸出细刺。加大力度须先修结口惯性折叠，待用户定。
5. **Rabbit-Cookie 空气按压颈壁沿地面滚出**：用户要视频。约 10:13 已发（窗口压到 80 % 面积，当前默认对 ring-0 折叠裁剪选项，颈部近地固定放大；物理轮廓非最终渲染）。
6. 并行：「接下来确实可以默认保持1个Opus subagent（或直接由你自己做）」。〔注 2026-12-07：调度规则此后多次变更，最新一条见本页顶部「2026-12-05 至 12-07 用户裁决补记」第 5 条。〕

## 2026-12-06 用户对高速窗口扫过气球的裁决

用户原话：「Fast window knock：先保持the merged default；Donut and Treble：可以给我视频审阅」。

1. **高速窗口推多猛（24–54 m/s，一个采样内扫过整只球）：先保持合入的默认**——`PhysicsWorld.windowSweepCarry = 1`（63b273ff）：原本被拒的扫掠帧从帧前状态重算一次，球随窗前沿整体移动、获得窗口沿扫掠方向的速度，即被一帧推到前沿外（实测 0.41–1.03 m，此后约 5.4 m/s 飞出）；其余帧逐位不变。依据：v1 总览「窗口的存在和运动会弹走气球」、决策 172/P1.3 采样间扫掠、R15「连续窗口路径」。「先」表示可再议；备选（每帧限幅其余退避；或 `windowSweepCarry = 0` 回到拒帧→强制退避、窗从球上越过）仍记录在 HANDOFF-PROGRESS 2026-12-06 08:10 条。
2. **Donut、Treble 被高速窗穿过（默认留在窗后）**：用户要视频审阅后再定是否开 `windowSweepCarryOnBackoff`（默认关）。已出对比视频（离屏物理轮廓，非最终渲染；0.9 m/帧全高窗 flick，Donut/Treble 空中与 Donut 地面，默认对选项开），待用户审阅。〔注 2026-12-07：已由本页上方「2026-12-06 用户对水体静止……的答复」第 1 条用户原话取代；按其测试后 `windowSweepCarryOnBackoff` 默认开（里程碑发布说明 docs/releases/2d-milestone-20261206.md）。〕

## 2026-12-06 用户对按压力度默认值与范围的裁决

用户原话：「pressing a balloon with the cursor barely dents it：需要调整默认设置，以及设置允许的范围到你推荐的值。现实中，round normal也需要较大的力度才有明显的dent。假设5N的情况下，确实感知不强。我们可以不为了这个功能而重做物理，因为270N仍然是人类可以轻松做到的按压力」；随后「请你继续推进，不需要等我审阅或决策」。

1. **已执行（开发方推荐值）**：`surfaceForceNewtons` 默认 5 N → **30 N**，设置允许范围 0–20 N → **0–50 N**（App `AppSettings`、设置页滑块、`clamped()`、Core `PhysicsSettings` 同步）；配置第 10 版迁移只把**恰好仍为旧出厂值 5 N** 的已存配置改为 30 N，用户调过的值不动（与决策 108、144、153 同口径）。加力键倍率默认 1.5 不变（30 N × 1.5 = 45 N）。
2. **依据**（App 世界 `ProductionWorld`、无重力、按住 4 s，七个形状，按压／拉扯／光标往里／往外）：按压点取**轮廓最宽的顶点**——App 网格颈部顶点密，顶点平均质心在 Round 最宽处下方约 115 mm，旧用例「质心＋半宽」的按压点其实在球外约 38 mm、靠颈。Round 最宽处：5 N 0.2 mm、20 N 0.9 mm、50 N 2.1 mm、100 N 4.4 mm、270 N 12.0 mm（2 cm 约需 450 N）；270 N 时 heart 17、donut 17、bunny 26、notes 53、rabbit-cookie 24、treble 29 mm；凹坑本身平滑。**50 N 以内七个形状四种动作结口都不起折；70 N 起拉扯时 heart／donut／bunny 结口出现 0.9–2.0 mm 的折，100 N 时多数形状 1.6–2.5 mm，270 N 时 Round／Heart 结口缠成 3.9–4.4 mm 的折并在整个按住期间保持（可见尖刺，违反「spikes 不可接受」）**。故推荐 30 N／0–50 N。
3. **与既有确认需求的冲突，待用户回来裁决**：Q44（2026-09-15 验收「2 cm 对应 20 N，不再是 2 到 3 N」、1 倍力度约 2 cm 的标定）在现有物理下要约 450 N，而 70 N 以上结口就起折。机理（读码，未证）：产品按压总带抓取，`applySurfaceForce` 在「整体按住」分支不做自平衡，净力让整只球加速、再由刚体按住平移拉回，轻的颈与结口因此受到约 F／(球＋手的质量) 的整体惯性（270 N 时约 80 g）。选项：(a) 维持 30 N／0–50 N（Round 只压进约 1.3 mm，notes 约 8 mm、treble 约 5 mm）；(b) 修「按住时结口受到的整体惯性」（属物理改动，先做默认关选项、按尖刺闸门量），修好后再把默认提到约 270 N、范围相应放宽。
4. 用例：`ProductionReproTests.prodPressIndentsAboutTwoCentimetres` 改为在最宽处按、仍包已知问题（2 cm 未达）；新增 `prodBoostedDefaultForceKeepsTheKnotClean`（Round、Heart 默认力加力后按压与拉扯，结口折高 < 0.5 mm）、`prodSurfaceForceSetSwitchesDirection`（App 世界中途换向，抓取与钉住两种）与 `BalloonSpaceAppTests.PressForceSettingsTests`（默认、夹限、迁移）。参考世界 `SurfaceForceTests` 的拉扯外凸与光标两向两项在 30 N 下通过、已去掉已知问题包装；其中途换向一项钉回 5 N（参考世界不抓取时 30 N 拉扯把一条边拉到 λ 7.55，超出 1.2 倍上限；App 不会出现不抓取的按压）。
5. **可见行为变化，供用户回来时看**：钉住的气球（右键菜单「钉住」）按压走自平衡分支，侧面 30 N 按压会让它绕钉点摆约 55°（中心移动约 243 mm、凹陷 10.5 mm；5 N 时约 1.7°），与真实挂着的气球被用力侧推一致（按压力矩约 4.5 N·m，重力回正约 0.06 N·m）；峰值边拉伸 1.21 倍 λ_max（在 1.25 倍的按住手势闸门内）。
6. 〔注 2026-12-09：Milestone 2 已在保持默认 30 N 与 0–50 N 范围不变的前提下，修复抓取态 `applySurfaceForce` 自平衡、结口权重排除（`0.048..0.082 m` C1 smoothstep）与 `.cursorPull` 向内片区锁定：`prodPressIndentsAboutTwoCentimetres`（`14.429 mm`）与 `SurfaceForceTests.testPressIndentsAboutTwoCentimetres`（`22.966 mm`）已去掉 `withKnownIssue` 通过，45 N 加力 Round/Heart 按压与拉扯均显示 `foldAway = 0.0 mm`；上屏视觉核对待 Milestone 3。〕

## 2026-12-05 用户对缝隙针孔选项、过时测试与文件编辑范围的裁决

本会话用户原话的整理（无 Sentinel 编号）：

1. **两个缝隙针孔选项默认开启**：「Turn the two cleft-notch options on by default」。即 `SoftBalloon.freeWallGapFloor` = 2.5 mm（自由空间里相对的缝壁不再合拢到该间隙以下）与 `SoftBalloon.gasAreaBridgeVertexOnce`（带孔区域每个顶点只受一次面积推力）。依据与取舍见 HANDOFF-PROGRESS.md 2026-12-05 线程 H 条：Heart 快放空时顶凹由针状缝变为带小肩的圆泡（1.9 px）；Donut 作者结角在 1.5 px 门槛附近帧数两向摆动。这两点已告知用户。
2. **过时测试、实现与限制可由开发方自行重写**：「重写过时测试不需要我的许可。只要你认为需要，则项目历史的过时实现/测试/限制都可以由你重写。」与 2026-11-27「凡测试把一种实现或诊断数值误当目标，修正判据」一致。改写时在提交与 HANDOFF-PROGRESS.md 记明理由与所依现行需求。
3. **可编辑项目内任何文件**：「允许你编辑项目内的任何文件，包括刚刚你提到的md」（指本文件等需求文档）。

## 2026-12-04 用户对放气平滑与渲染开销的裁决

本会话用户原话的整理（无 Sentinel 编号）：

1. **大幅单次放气的平滑由气嘴气体通量决定。** 如果当前实现在不加平滑时会出问题（例如单次放掉约 78% 标准气量时每帧 32–46 mm 的快速形变），可以考虑加平滑；但原则上最好由气嘴的气体通量来决定放气快慢，而不是额外套一个时间平滑。
2. **渲染可以接受极小的像素差异以换取更低开销**，前提是不违背项目原则，尤其不能出现锯齿、破损、跳变等问题；如果做不到，也可以接受多占 CPU（例如把各球几何准备并行化）。
3. **Notes 充气的真实观感（再次说明，用户称已向 GPT 提过不止一次）。** 现行 Notes 是整体膨胀，不合理。预期：LH 几乎完全膨胀之后，气压把 LS 撑开；撑开的部分像颈部那样逐渐向前推进，最终到达 RH；接近 RH 时，RH 也受气压且较容易撑开，会在某一时刻快速膨胀，此时其他部分收缩一些，然后随着继续充气再一起膨胀。这与 R09「窄处阻力与浴缸材料响应决定可见顺序」一致：要由材料的压力—拉伸响应（先升后降）与窄处阻力产生，而不是按延迟时间排序。AG 的三段对比视频（现行与 lfchan=2）用户看过，差异小、都不符合这一观感。用户补充：RH 在前沿到达之后才快速撑开也可以接受；RH 与 RS 的先后不是硬要求，不需要为这一处顺序硬改算法。
4. **局部充盈用新模型（压力模型 + 链式定位）。** 听过新旧模型（到达模型 vs 压力模型 + 链式定位）的区别与优劣后，用户原话：「理解了，倾向于用新模型尝试，如果直接导致性能无法达到目标，则还是回退到旧模型进行调整。」即：默认保留新模型（`localFillPressureModel`、`localFillChainPlacement` 均开）；若它直接导致性能达不到目标（现阶段 3 球 50 fps），回退到旧的到达模型再调整。

## 2026-12-03 用户对 2D 交接核对问题的裁决

用户在本次会话中逐条回答了 [交接核对](../BalloonSpace-2D-Handoff-2026-12-02/REQUIREMENTS-REVIEW-2026-12-03.md) 末尾及第三节的问题（本会话用户原话的整理，无 Sentinel 编号）：

1. **所有形状族用同一套算法。** 原意是不给 Donut 新增专用路径，所有族（不只 Round/Heart）都走同一套通用算法。交接包中把「Donut D9 共用数值端点／ee1a2c4f」当作需保护基线的说法据此作废。
2. **以 1.2.2 为基准不是回退代码。**
3. **物理不整体向 1.2.2 收敛。** 迭代之后，手感可以用 1.2.2 作对照检查（sanity check）。1.2.2 之后已确认的单腔、颈部、退避、视觉与 UI 裁决继续有效。
4. **50 fps 是临时目标。** 先 50 fps 是反复失望后为看到项目进展的临时做法，之后仍回到 60 fps。参考测试气球数量为 3 只；参考机（Q33，MacBook Air M5 16GB）正确，本机也可用于测量。
5. **「减速」按 Q65 实现**（模拟时间变慢），不按 v1 的渲染/采样/物理减半。
6. **仍优先做通用算法**；SVG/工作台新功能排在其后。
7. **过充恢复按 Q40**（以秒数输入，默认 60 s 从极限回到标准）。Q36/Q37 的其余默认值暂时沿用：原意是先跑通，再按实际使用体验调整默认值。
8. **最低系统版本以 macOS 26 为准**（覆盖 R02 的 macOS 14+ 写法）。
9. **默认与窗口同层；「始终在前」选项仍需保留。**
10. **Donut 缩孔按 Q55**（适度缩孔，跟随当前批准资产）。

另：Donut 与其他球深压互穿的修复，用户目前倾向于接受「偶发单帧上弹以换取明显更少互穿」的方案（见 HANDOFF-PROGRESS 中的接缝实验），待离屏视频确认后再定。〔注 2026-12-07：已定：2026-12-03 08:15 用户选定接缝变体 C（`8927ec7` 合入），09:45「用户确认接缝平滑效果好多了」（进度日志 docs/handoff/2d-progress-log-20261202-20261207.md 第 53、62 行）。〕

## 2026-11-28 用户保存文件的专属扩展名

用户要求 BalloonSpace 自己保存的文件用专属扩展名，便于识别，并按文件种类确认了以下命名（`Sentinel_e828f4384d608191b5742fe582a2e26d`、`Sentinel_3dc5972ff9c881918cbb3e4081b497f7`）。

| 文件种类 | 确认的扩展名 |
| --- | --- |
| 世界存档：「保存当前状态」保存的气球世界 | `.bssave` |
| 自定义材料曲线库 | `.bscurve` |
| 自定义气球形状草稿：SVG 与气嘴、颈部选择 | `.bsshape` |

命名已确认。材料曲线库 `.bscurve`（`7017134`）、世界存档 `.bssave`（`be6e3d3`）和形状草稿 `.bsshape`（`b558121`）各有隔离候选源码和部分文件读写证据，尚未进入签名产品，也未获验收。现有签名版本的内部世界检查点和形状草稿库保持原路径；候选通过独立保存和打开入口处理外部文件，不直接改名或搬动内部文件。实施时保留原本可读的旧文件，不要求用户手动改名；不代表历史存档已经迁移或所有旧格式都可读（R19）。

- **材料曲线库** · 在设置的「球皮拉伸性质」进入「材料曲线库…」。「导出已保存的库…」默认保存 `material-curves.bscurve`，「导入曲线库…」可选 `.bscurve` 或旧 `.json`，并在用户确认后替换当前库。两种扩展名共用现有 JSON 格式和版本兼容。
- **世界存档** · SVG 产品候选在 App 菜单和菜单栏「系统操作」增加「另存世界副本…」「打开世界存档…」。另存使用已接受世界的原检查点编码，打开支持 `.bssave` 和旧 R141 `.json`。确认后以现有恢复器在新的 World 中检查设置、资源、数值状态和自定义形状身份，成功才切换运行中的世界并应用存档的暂停状态。内部自动保存及启动恢复继续使用 `owned-session.json`，NC7 继续以原租约和完整性检查读写 `world.json`。
- **形状草稿** · 设置的「自定义形状草稿」可导入 SVG 或「打开形状草稿文件…」，编辑器的「另存为 .bsshape…」写出当前名称、原文件名、原 SVG 字节及气嘴或颈部选择和颈长。文件采用 `balloonspace-shape-draft/1`。打开时重新解析 SVG 并核验选点，显式保存后以新身份入库。库内 `source.svg`、`generated.balloonmesh`、版本指针和认证继续由原存储管理，外部文件只携带草稿。

曲线候选以 `a49eaf098affeba58c14d40e1f12cc96ddcdbec1` 为基准。离屏小范围验证编译了实际曲线视图、会话和文件读写相关源码，并用内存设置适配验证新扩展名往返、旧 schema 1 JSON 确认后可导入和无效文件保留现有曲线。两个打包模板通过 plist 检查。

世界文件候选在曲线提交 `7017134b4ee7c803d331fbd013e4ad96032e8b2b` 上继续。取现有应用支持目录的 R141 v3 世界快照，经实际新文件读写代码另存并重读，492,406 字节逐字节一致，SHA-256 为 `994fdb9fe64d76b0cb7ec394ef52844ef84b27301691c9adb044ee69f6e86ab8`。外层和内层匹配到 tick 837、3 只气球，原文件保持只读。轻量检查覆盖 AppKit 入口编译、Swift 源码解析和 plist；完整构建、面板交互、新候选的原生 World 恢复与暂停行为仍待验收。

形状草稿候选续接 `7017134b4`。macOS 离屏探测编译了实际向导、草稿库、存储、预览和 SVG 解析器，隔离了生成服务。真实文件验证覆盖原 SVG 导入及旧库重开、手选气嘴与保留原颈部的往返、新身份保存及回读、错误格式版本和无效 SVG 或坐标拒绝、未完成编辑保护，以及 9,787,086 字节的外部文件回读。两个打包模板的类型声明已核验。系统打开与保存面板、签包和发布验收待验证。

## 2026-11-27 挤压／退避 QA 判据与改动审查

用户实看签名 b95（`6edb036`）这次竖直上推，反馈退避行为与观感已基本合理（`Sentinel_d33a7bad61b48191b2eaefa7daecbf05`）。此前根据右侧是否滑出和宽高比判定未通过的结论撤回；不重测这个动作，不把此评价扩大至其他机型、宽窗、球间或其他版本。右侧开／挡是对照条件，不是行为要求。观察先自然受压、形状仍可辨、没有骤跳或长时间困住，撤开后有自然恢复。接触带来的横移可以发生，不强制横移、固定某层或采用自设宽高比阈值。采样、帧成功标记与透明截图的证据范围分开，不能靠单个代理量覆盖用户亲眼观察。

用户要求同时审查其他判据和它们驱动的改动（`Sentinel_93b528e7ec688191ade5d4e276d1b84b`、`Sentinel_1caf98b3e76c8191909696a63b237bc5`）。凡测试把一种实现或诊断数值误当目标，修正判据并追到依赖它的改动；只保留能独立支持用户效果的部分，不因错误判据全量回退。当前 b95 签包及其记录保留。用户明确要求移除非物理横向力（`Sentinel_ecd0eb26c45481919640467be9ee30b8`）：下一版移除 `f7abe902` 的人为横向力与注入水平接触面的横向速度，不保留仅为侧滑添的条件；保留真实接触、窗体运动及自然摩擦造成的分量，不限制自然横移。已有确证的独立卸压保护不连带删除；旧隔离侧滑候选不再使用。以真正出现的可见问题决定下一步，不叠防御和验证。用户进一步要求此检查覆盖实际行为，不只查测试（`Sentinel_5bbd5af233d4819185ce2cd1b18941ce`）：追查额外施力、强制移位、换层、速度覆盖等路径的实际触发和可见收益。没有正面贡献而引入异常的行为应移除；不能按代码名、参数或是否自然物理一概删除明确设计的交互或已证有效保护。旧 `driftOutOfCover` 在 b95 与当前本机源均默认为关，无产品打开调用，不是新活缺陷。用户确认保持关闭（`Sentinel_33efd8543494819192b312426ee10fc6`）：退到后层后继续按惯性和该层实际受力自然运动，不为重新露出自动挪向空处；条件解除且安全时返回普通层。广域双屏空白回吸属于原明确需求，留已验证正常屏内轨迹不变的版本。

## 2026-11-25 3D 与 BalloonBox 本机工作范围

2026-11-25 用户明确授权本机推进 3D 模型、资产和物理，并新增独立的 Apple Silicon macOS 项目 BalloonBox（`Sentinel_c734b4b47af48191b6041d1dc502a342`）。BalloonBox 现阶段开发主要在本机完成，与 3D 资产和物理工作并行，按实际进展合流。下文各条仍按它们的项目和日期适用。BalloonSpace 2D 当前状态以[项目状态](../../PROJECT_STATUS.md)为准。

## 2026-11-16 暂停期目录与历史入口整理

用户已批准[全项目目录、入口与历史检索整理方案](../../data/investigations/project-cleanup-audit-20261115/followup-review/PROPOSAL.md)。该次整理期间暂停 BalloonSpace 2D 开发；11月15日整理已保留1.5.17 build43生产源码及单一主工作树。当前整理进度与收口见[执行记录](../../data/investigations/project-cleanup-audit-20261115/followup-review/implementation-20261116/README.md)和[项目状态](../../PROJECT_STATUS.md)。下文旧owner预留、阶段调度及工作树条款保留形成时语境，本轮按已批准的暂停整理范围执行；产品需求保持原确认范围。〔注 2026-12-07：该暂停已结束：2026-11-23 用户确认本机 2D 可按独立职责并行推进（PROJECT_STATUS.md），2026-12-02 起 2D 接续线，2026-12-06 里程碑。〕

## 2026-11-15 项目暂停与清理执行

用户批准本轮A-G完整清理，最终仅保留主工作树。最新活动生产源码必须对应1.5.17交付App；历史实验保留实际代码、输入条件、结论和可排除范围，完整大型原始数据可退役。348项生产构建输入已经核对一致，源基准经历史整理映射为`3a8b386af`（原`c3df95ef7`）。退役载荷移入`__deprecated`，待全部完成并核验后由用户清空。此次批准覆盖暂停范围内旧工作树与已列载荷的先前保留安排。

用户明确避免恢复外部agent移除的不必要验证；需要产品回退时先判断必要性，已批准按该依据执行并在对话说明。该次整理仅涵盖存储与历史。[执行与保留证据](../../data/investigations/project-cleanup-audit-20261115/README.md)。

## 2026-11-07 2D 算法交接与存储清理前置

当日 R44 拒绝后结束了自有编译和 World，云端 /root/continue_cloud_2d 接收 R42–R44 及 C46 的精确源码、输入与反证（`Sentinel_d267abee1af081919e20c034e1d447d2`）。用户 Sentinel_846e36c485948191a5e4e7ba5098448d要求：“在本机任务收束、提交、同步到云端后，请做一次完整空间清理”。先保护其他未提交改动，只提交本任务应入库内容，不自动push，云端源/补丁/反证ID/SHA核验后再清理；唯一内容/历史不可逆删除仍逐批审批。

## 2026-11-06 当日 2D 单主线交接（历史）

用户消息`Sentinel_998e62a53dc48191b926a1da61cda16f`：“接下来请在合适节点减少本机任务到最大1项”。父任务01a1a7bc-325f-746f-b012-7b79fed0f0fe通过本轮codex_delegation/input/transcript_evidence交付原文，晚于下方13:12最多2条要求。低气量原线已在安全可恢复点交接C40稳定基线、C41–C46实际失败与C46准确恢复入口后结束并idle；仅保留唯一产品主线，未强停已有必要计算。后续同层恢复、挤压保持/释放及必要合流顺序接续，不开第二主线/并行求解或新App/会话，不绕共享锁、不重试TextEdit中止操作，不动用户进程。实际状态及[本地交接索引](../../data/investigations/native-2d-continuation-20261105/same-layer-contact-r34/SINGLE-OWNER-COORDINATION.json)保持来源身份；源码可组合/编译通过不等于连续行为或产品验收。

## 2026-11-06 当日 2D 并行与审批复用（历史）

用户2026-11-06 13:12:05.886548UTC（Sentinel_59ef9206d3dc8191b5837d74728a21f2）明确：19.7GB下降由用户操作造成；在合适节点逐渐把本机2D并行会话减至2个或以下，不急；若无高优事项，可按既有原则/目标开展本地项目文件夹清理。11月5日23:42的“继续增加本机sessions”是更早历史，不能覆盖此要求。此前据旧历史恢复四线的协调已被撤回；task-2性能与task窗口归还线均已在安全节点保存交接并结束，由协调者确认idle，没有强停或待续执行节点。产品owner直接接收两份有限Core结论，不唤醒、不重跑、不另开构建/矩阵，继续唯一共享生产writer/桌面输入owner，不新建session，不终止其他人的进程。

已审批Computer Use及“已经允许了PROBE A B C”的授权继续按原目标复用，先核实路径、bundle ID、签名和版本；不得伪造身份、把旧Probe当新候选或改权限配置。若工具另要求授权，保留具体动作待处理，不换应用绕过。不新开应用，TextEdit已中止操作不在重试范围；自有测试进程结束后核验。C33/C34低气量支线本轮已由owner收口且不合流、不重跑。来源：本轮顶层可信codex_delegation/input（source_thread_id=01a1ae1a-1209-746a-bbf2-2231a8371000）直接人类原文及协调纠正。[时序与复用回执](../../data/investigations/native-2d-continuation-20261105/approved-probe-reuse-20261106/COORDINATION-CHRONOLOGY.json)。

## 2026-11-06 Dock点击R28有限实测结果

用户在R27精确运行上反馈：无遮挡TextEdit可激活；ChatGPT Dock图标处的气球仍截获点击且可拖动，无明显前置。R28把新按下的输入归属限制到命中表面（后层代理到普通表面，保留已开始手势续接）；用户同意复测后，精确R28启动，用户直接确认“本次已成功”。这一结果关闭本轮报告的单个真实手动Dock点击门，不扩大为所有自动隐藏/放大/多屏/真正前层球或FPS通过。版本与原文见[R28真实门禁](../../data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/real-dock-manual-gate/RESULT.json)。

## 2026-11-06 Dock 后方气球截获点击：用户再次确认未修复

用户再次反馈“现在仍然存在dock后方的气球抢占dock点击事件的问题。我过往反馈过，目前仍未修复”。此项仍是高优真实输入缺陷，必须核对实际运行版本并证明系统Dock目标真正收到点击，不能用Core模拟、纯判据通过或新包构建代替。继续复用已审批Computer Use和原产品，保护用户并行使用的窗口与未保存工作，2D本机会话在自然节点保持不超过2。来源：父协调线程01a1a7bc本轮可信delegation/input，用户Sentinel原文；本机实际操作及限制在[本轮R24上屏记录](../../data/investigations/native-2d-continuation-20261105/retreat-return-r24/app-validation-20261106/README.md)，源码接线修复在[Dock R27](../../data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md)。

## 2026-11-06 退避返回默认层与挤压反馈

用户新增要求核对退避后何时恢复默认层，以及是否存在难以返回的情况；继续以快速、自然恢复和实际手感为目标，不能用无条件超时强放或关闭退避代替。当前源码按原因几何、模拟时间及normal-peer守卫决定，暂停/零倍率不累计模拟时间；这些是现行机制说明，不把所有旧阈值追加为用户硬门。重叠窗口重复累计面积已列为具体缺陷候选，新增静窗入口变化和部分覆盖的实体重叠须分开记录。来源：父协调线程01a1a7bc-325f-746f-b012-7b79fed0f0fe本轮明确新增要求及退避审计交接。

用户今早还反馈屏幕边挤压未见自由部位/颈部膨胀、大压缩保持时约半数高速反复跳动；有限离屏未复现不关闭原问题。C15/C17普通气量反证、C18抓点误差增加及C19兔耳顶墙真实几何拒绝均保留，不能以更细分步/路径统一当手感通过。用户正并行使用Mac，测试继续不抢输入或覆盖草稿。

## 2026-11-06 用户并行使用 Mac

用户确认此前非本线程窗口操作来自本人，并明确将并行使用Mac。当前本机任务优先隔离开发及不占界面的验证；避免抢占窗口、鼠标与键盘，保留非本线程的设置草稿，不强退、不覆盖或重置。确需上屏时先协调合适时机；既有Computer Use权限继续复用，不新建探针应用。此调整不撤销必要构建、离线测试或项目传输授权。来源：父线程01a1a7bc-325f-746f-b012-7b79fed0f0fe可信delegation/input用户原文：“窗口操作来源于我。我将并行使用Mac”。[实际状态补录](../../data/investigations/native-2d-continuation-20261105/product-ui-r10/USER-CLARIFICATION.json)。

## 2026-11-05 本机调度与已审批 Computer Use 复用

用户将大部分2D工作转回Mac，允许必要构建、测试和上屏，以及较积极的本机会话/子代理并行；继续保持唯一产品源码写入者、用户改动和存储/清理约束。用户随后明确“已审批computer use权限。后续请复用此权限，避免重复审批阻塞”，并要求避免为测试新开应用触发审批，确认“已经允许了PROBE A B C”。应先核不确定操作是否已执行，复用已批准环境和应用；实际权限拒绝仍停止受影响动作，不绕过，也不把探针输入外推成产品或硬件验收。来源：父线程01a1a7bc-325f-746f-b012-7b79fed0f0fe的可信delegation/input用户原文；当前实际复用结果见[原生R5](../../data/investigations/native-2d-continuation-20261105/app-restart-loop-r5/README.md)。

## 2026-10-27 首版50fps与项目Drive传输授权补录

用户 `Sentinel_e58e16a498108191861cc273a4f51a82` 已明确：2D首版可暂降到50fps尽快交付，后续版本仍回到60fps。离屏整App pipeline闭合窗口与屏幕presented fps分开记录；当前修正版已有56.245919的限定离屏窗口，不因此认证屏幕可见50/60或全部发布门。

本轮可信原始用户授权覆盖 Google Drive Dot目录 `1GaEFgUAmCHPVAspTwaa_6Kg4rfQKR1Wx` **及其子文件夹**内本机/云端全部后续版本的项目文件上传、更新、下载，含私有源码、补丁、构建配置、输入、日志、模型、渲染图、证据、缓存和完整/增量恢复包；包括分片、失败重试、断点恢复、回读和完整性核验，须保持现有共享权限及接收者范围不变，无须重复询问同范围用户许可。此项不改变工具审核约束；若审核仍拒绝，停止相应动作并报告，不能换渠道或把原始文件塞入聊天绕过。

用户 `Sentinel_9e6075e74bdc819188d6e46f954d7170` 要求：被自动审核错误连续阻断后直接开始新任务，不等待其回应。接续任务仍须携带相关现行授权、先检查不确定动作是否执行；已拒绝操作只在有实质新证据且已知未执行时重试一次，仍拒绝就停止该操作，继续独立允许部分。

来源为父任务01a1793e-d752-7640-b281-48cd46b70033本轮codex_delegation/input中的完整transcript_evidence。此次trace上传至已确认Dot子目录仍遭自动审核拒绝，未执行、无云端ID；本地候选打包独立继续。[准确状态与证据（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。此补录保留历史材料，不覆盖新的云端CURRENT内容。

# BalloonSpace现行需求与验收边界

## 2026-10-25 隔离构建及纯输入观察派生边界

已授权仅构建两份独立App：第一World保持1e612，第二明确允许a7a43纯consumed-input观察派生并机械剥离精确恢复1e612。第二Runtime journal编译接线不等于已记录输入，Domain/journal均运行默认OFF；未授权本轮安装、注册、启动或UI，旧PID人工确认pending不得绕过。头less650记录OFF/ON与281/1089证据只覆盖其fixture，不当原control有journal或普遍等价、视觉/60fps。[两候选交付（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。

## 2026-10-25 恢复候选首拒绝的证据边界

6e227持压中Donut面积首拒绝使计划释放未进入，不能把补余离线方向当实际恢复通过。六阶段仅把本轮首次负面积夹在begin与prediction-out，尚未细分内部写入或独立证明旧554同因果；不得abs/clamp/绕过检查。细长认可、硬折角/释放/跨体/性能开放范围保持。[原始交接（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。

## 2026-10-25 诊断未复现不关闭原失败

World1e612仅新增早阶段捕获；唯一213步无首拒绝，World环未导出，旧554首次非法写入仍未定位。不可拿本次非复现当物理修复、用accepted保存姿态冒充中间阶段或循环输入凑失败。薄细耳根认可与硬折角/释放恢复/跨体/60fps开放范围保持。[原始范围（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。

## 2026-10-25 554e首拒绝的验收边界

554e单次原生在Donut内部selected_dry_target_pose非正面积保护处停止，计划释放尚未进入；不能据此判断Contact或材料目标因果，也不能绕过面积检查。保持/释放视觉、旧跨体和60fps门继续开放，已验证4370局部保持范围仍作为原证据保留。失败完整目标未暴露，现有早期系统与failure-entry须区分。[准确原始交接（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)；用户认可细长和继续2D的要求不变。

## 2026-10-25 实际保持响应与外观接受仍分开

4370一次原生227步中保持扣除平移及旋转后106.225/76.969mm，真实多见证v47→207/208出现，保持45步无零步；整体仍29zero/最长4帧和极小步长。该短程局部响应成立不等于视觉、充分释放恢复、跨体或60fps接受；细长本身符合预期，不设任意胖圆门槛，继续关注硬折角与动态。[本轮原始证据（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。

## 2026-10-25 fields数量与实际提交必须分开

Contact8780实际Bunny16局部字段、prelimit去平移22–29mm已证实，但保持53步被e119/e154限为0，三份235点相同。字段/目标/proposal有效不等于提交展开或视觉通过；旧跨体失败仍开放。精确原始包先交回读ID再完成存储收口，不为额外解读或扫描拖延交接。[本轮证据（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。

## 2026-10-25 887c短程边界：非零平移不是保持展开

新候选248步中旧e41/e208赢家与late零步为0，但保持去中心残差仅0.000786mm而中心移动107.506mm，不能把非零整体位移称实际形变展开。长形/根角视觉和旧跨体失败仍OPEN，不扩大短程无拒绝为发布接受；诊断耗时非60fps。[准确交接（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。

## 2026-10-25 因果捕获限定与实际保持平台

原v2编译错误经父授权最小纯谓词捕获修复后，Contact2d/Worldeabf捕获版/Soft885唯一真实263步无拒绝、释放形态恢复；9个保持元数据样本中心不变且132个late零步/最长42帧，不能称持续展开或零步解除。旧Notes/Bunny穿入未复现但未解决。World阶段环只在首拒绝导出，本轮没有该环输出，不拿保存的阶段姿态冒充；捕获耗时不当60fps接受。既有耳根细长认可/硬折角视觉OPEN、今日cutoff取消和原覆盖退避限定范围保持。[准确交接（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。

## 2026-10-25 耳根材料实际目标与本轮验收边界

Soft885f四次有界相邻凹参考准备已在真实Bunny进入算子，含未受压凹参考的有意平顺；这不是增加物理子步，也不改变细长认可要求。支持域外精确保持，域内凸点不保证不动。twiceChordFractionTargetShift为几何比，不当材料权重。真实持压/释放非零、自由后近目标，但受压锐折视觉仍开放；关闭观测的短释放又出现Notes2/Bunny3末步10.718mm穿入，已保全不重跑，未称稳定或60fps接受。头部/气嘴变化按实际图报告，不新增用户未要求的独立硬门。详细[本轮交接（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。既有World1394覆盖退避成功和今日cutoff取消保持。

## 2026-10-25 继续2D及证据先后边界

用户已明确取消今日结束作为2D cutoff，因为目标仍有希望；继续既有2D路线，其他范围和验收不变。Bunny耳根细长认可、硬折角未通过仍保留。先确认真实已提交持压与释放响应，再比较prepared/yielded/cached operator目标和实际图，不能由被Contact锁住的旧姿态判材料修订无效。当前ef66/Soft观察版解除保存场景的79帧late锁、目标/实际记录成立，但新原生图仍有根部折点及受压形态问题，用户视觉接受仍OPEN；诊断扩展不认证生产性能。[本机交接（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。


## 2026-10-25 覆盖恢复与Bunny证据更新

保存状态已完整被普通合并窗口覆盖且现有预算内无局部出口时，当前候选直接走既有covered retreat，普通渐进挤压仍保留原计时与全局/逐球禁用、pin、概率和滞回。World1394/Contact592c一次本机接续已证实前三完全覆盖球进入behind、另两未额外强制退避并继续运动。旧01ea Bunny未形变因另外两只仍被窗口覆盖而锁住全局late，不能判Soft曲率失败。本轮已取得有效接触/形变/释放图，细长保护要求不变，内根折角仍可见、用户视觉接受仍开放。证据：[当前交接（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。


## 2026-10-25 覆盖障碍与耳根当前确认

当前直接用户确认：重叠普通窗口合并为一个大障碍；既有退避应避免跨屏搬运或持续零位移。保持全局/逐球开关、固定球例外、概率及返回滞回。恢复目标在共享求解前受既有每帧预算约束，不加接触后夹回，不以无异常/编译通过代替真实恢复。用户认可Bunny耳根细长，但硬折角观感尚未通过。当前本机一次实际输入因无形变仍无新视觉接受；组合一次覆盖运行严重卡顿，未到退避计时门，不改变上述正向需求。证据：[组合本机交接（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。


## 2026-10-23 连续明暗与透明度对照限定通过

用户Sentinel_bf9efa6b8ab88191bd1b082c8806ff87回复14:41深浅棋盘对照Sentinel_46410f8423e88191bdfbf1ef02e4fcce：“这部分视觉已经合理”。对应Renderer b2eacc3e连续光照与光学标量表达予以保留，不继续反复调整已认可的同图明暗/透明度。对照图Drive1g0ibaaJF4IYeL9vsodwfEawMKWvDa4LZ仅改变展示背景/像素缩放，原材质图保留。

此确认覆盖该对照图的视觉部分，更新下方此前Donut横纹未通过记录的当前状态；不扩大为物理轮廓/孔接触/动态恢复、整体性能或真实OS输入批准。实际来源回执见[限定接受记录（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。

## 2026-10-23 Donut横纹明确未通过

用户Sentinel_ddfc1607601c81919262207fcdb03fcd对6165ad59/Soft2f released325凹口修复图（Drive1RE1pWJ7c2C1QPz_N9eOybSxqm1zUXFxv）明确要求继续解决Donut横纹。凹口轮廓改善不等于材料视觉合格；保留孔、原生高光和已修轮廓，依据同帧GPU字段定位实际剖面/法线/行层，不以弱化高光或模糊遮盖。当前后继6702仍记录此缺陷未通过，绘制支线隔离处理；不因此重复长物理或重开全族矩阵。


## 2026-10-22 工作调度确认

当前Mac资源允许独立重构建/运行并行，不要求统一排队或净负载性能环境。遵守单一文件/状态写入所有权及现有明确资源上限；并行不替代实际视觉/行为判断，也不把一次成功或时间改善升级为发布接受。具体工作边界见[当前约束](constraints.md)。

核对日期：2026-10-15。本页保留并核对完整R01–R25共25组矩阵；已逐组对照cloud-docs-r3a的来源包，保留本机更完整的来源与较新证据，不表示全部功能已实现或发布。原始Word机械转换稿保持在[需求v1](BalloonBoard-requirements-v1.md)，后续确认保留在[Q口径清单](../requirements-open-questions.md)。cloud-docs-r3a源包、MANIFEST和逐成员恢复回执保存在[当前文档交接](../../data/investigations/current-document-handoff-20261014/README.md)。本轮读过的来源、内容SHA、逐项依据与未解决冲突见[整理交接](../handoff/workspace-consolidation-2026-10-14.md)和[证据矩阵](../../data/investigations/storage-consolidation-20261014/docs/evidence-matrix.json)。未逐字审阅全部历史会话、全部实验或554个cloud归档成员记录，不宣称需求穷尽。

## 2026-10-20 已批准的整体原则补充

视觉与行为作为所有事项的核心验收原则，所有family的批准轮廓、比例、孔洞、肩颈关系、材质、动态和局部充盈响应跨deflated、normal、MAX及返回状态保留，具体差异见[整体原则](project-principles-2026-10-20.md)和[逐family视觉保护基线](visual-asset-baseline-2026-10-17.md)。用户于2026-10-20批准的16项工作改进承诺见[工作承诺](working-commitments-2026-10-20.md)。本补充不改变现有R01–R25原始需求分组，也不把源码、normal5或局部测试通过升级为完整循环或发布验收。

## 2026-10-20 产品支持与暂定默认值

产品最低支持macOS版本为26.0，已由用户Sentinel_14dcd7d81f388191a70c91e5d7e3231c确认。旧Core构建receipt继续对应原始部署target；产品集成在配置边界改用最低版本并产生新构建身份，当前固定身份实验不静默改flags。尚未定案的输入/设置默认值可由agent依项目原则作暂定选择并明确标注，用户明确设置保持有效；无实测标定的压力值不得作为物理数据。详情见[整体原则P08](project-principles-2026-10-20.md#p08-最低产品系统版本与暂定输入默认值)。

## 2026-10-22 自然平顺离场的产品语义

用户Sentinel_9cbc20ea41c881919eac2deb6016607d确认：气球应graceful自然平顺离场，不能在屏幕内直接消失或被直接删掉。功能说明使用「自然离场」；内部对象生命周期如需记录，明确为气球完全离场之后释放资源，与可见行为目标分开。本轮不改变现有离场算法；源码/状态检查不自动等于该视觉过程已获用户审阅。

## 当前优先级和状态口径

当前以气体完整循环与可交付交互为发布主线，Donut仍是阻塞项。用户`Sentinel_fee91c69f3b081919e82781b30b102af`确认：在Donut完成时，若Notes与Treble两者均仍找不到可用方案，当前版本可以同时不包含两者并将其延后。保留这个时间条件、双项条件和可选许可；当前修复继续，不立即移除源码、资产或UI。

Notes d754fff3限定freecycle和完整严重交互组合回归已通过；Treble后续edge-projection交叉、Donut ring38在489拒绝仍开。较新的本机无GUI Core计时用精确baseline `13730934` 与candidate `fcfccd11` 各跑1000步，完整记录、无拒绝/退出0；同机逐字轨迹1000/1000步完全一致、零不匹配。candidate settle/compress/held均值为17.214/30.872/97.150ms/1⁄240子步，对比baseline 22.337/67.753/542.160ms；candidate仍为约4.167ms单步预算的4.13/7.41/23.32倍。它不是渲染/App FPS或发布性能通过。Native与cloud各自比较仍从step400出现差异（每次2322字段不匹配），原因未定位，不能推导硬件速度倍数或相同跨平台物理行为。先前约766ms/步是cloud初报；精确本机结果已补齐独立的native证据，并不替代cloud/native一致性、交互性能或整体发布门。来源及限定见[本机结果](../../data/investigations/notes-core-native-20261014/RESULTS.md)、[完成与释放回执](../../data/investigations/notes-core-native-20261014/COMPLETED.json)。

液体内容物及气液共存仍为后续需求，不进入当前气体发布卡点；水环境与水内容物是两项不同能力。独立后续工作可利用空闲容量，不由Notes限定回归通过宣称整体发布完成。Donut小尺寸有效性仍未解决；78e1右侧对照通过不代表该尺寸门已接受。

| 状态 | 本页含义 |
|---|---|
| 已确认需求 | 来源中有明确需求或裁决；不等于实现。 |
| 已集成源码/限定验收 | 精确commit、source、profile、资产和夹具范围有证据；不自动扩大到其他版本、形状、场景或可见App。 |
| 活动实验/测试专用 | 有候选、诊断或限定测试；默认开关、实际产品消费和完整循环另查。 |
| 后续/非阻塞 | 需求仍有效，但当前未定版本或明确延后。 |
| 提案/待验证 | 工作解释、平台能力、阈值或实现路线没有被需求方定案。 |
| 历史/被取代 | 原记录保留，恢复任务时须使用其后明确裁决。 |

产品/source整合基线commit为`60999dd899895ab5674b3ca09ff5ef4f73304ab4`（本轮开始时HEAD），source为`ed2766cfe64843d11a85f8fa9a7b0f0d56d2a733ab9390a5d7bc1120fee40b18`。C1组合气体五family限定原生验收包括35个gas case、11个floor/cold mode、52个XCTest及两条1920步World/GPU/video循环。[原生结果（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/second-third-deletion-receipt-20261029.json)是提交前报告，其「尚未应用」已由[提交回执（原资料已清理）](../../data/investigations/storage-consolidation-20261014/git-maintenance/second-third-deletion-receipt-20261029.json)覆盖。无生产激活或用户存储迁移；五family通过不等于目标七family发布通过。后续文档/存储提交可推进Git HEAD，但不改变这个限定产品/source验收身份。

cloud恢复基线是快照r67，时间为`2026-10-14T05:55:51.817545+00:00`：[HANDOFF原件](../../data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-HANDOFF.md)、[RECOVERY原件身份与定位](../../data/investigations/current-document-handoff-20261014/r67-recovery-locator.md)。它是此时间点的实验/恢复记录，内部`current_state`与明确supersession优先于旧提示；r67不代表此刻进程或所有候选已进入本机Git。较新[精确增量](../../data/investigations/storage-consolidation-20261014/docs/notes-parent-delta-20261014.json)及[小型alignment来源](../../data/investigations/storage-consolidation-20261014/cloud/alignment-patch-20261014/README.md)给出Notes source `d754fff3e477a14adf2faa6b41cee3e706e0b574c11e28d782cc8e2f271c65f6`：发布开关默认关闭，测试从出生前持续开启，真实1920 freecycle和1920严重组合回归通过并获独立审计，678 contact安装、480/480 held、零pair/component构造；late-held非刚性max0.126208mm、释放前40步max0.639115mm。仍有步内循环，交互性能、最终App策略/整合、通用family和本机合入未验。前驱视频1494颈邻单点由`Sentinel_6a1060a900408191959878f68d80e90e`认可，`Sentinel_1d672c0eebc48191be1c53441a67e24b`确认右侧改善；新候选1494约1.85472mm近似前驱但非逐位相同、未另获目检。本轮只读取小型alignment包和父任务结果，不重跑或下载大型物理证据。

## 已确认的产品要求

| 编号/主题 | 现行要求与具体边界 | 依据和完成边界 |
|---|---|---|
| R01 产品与维度 | 桌面气球有柔软、弹性、可辨识形状、自然交互及窗口/屏幕挤压响应；BalloonSpace 桌面产品继续沿 2D 路线，轻量化优先。 | v1§1、§4.2；[原CLAUDE保全副本](../../data/investigations/storage-consolidation-20261014/root/CLAUDE.md.before)；决策235。历史物理数字不自动成为新模型硬门，正向要求仍有效。 |
| R02 平台与工程 | 现有SwiftPM/Swift6产品目标为macOS14+；原文首版macOS26和Q33 M1/macOS26/3显示器是历史目标口径。Core须无GUI可测，公开命令/快照边界、SI单位和确定性仍保留；Windows属于后续可移植目标。 | v1§2、§4.3.1；Q33；开发指引§3.1；实际当前native目标。最低产品支持策略与测试覆盖仍需最终明确，不能把编译target当全平台支持验收。 |〔注 2026-12-07：最低系统版本已改为 macOS 26（本页「2026-12-03 用户对 2D 交接核对问题的裁决」第 8 条，覆盖本行的 macOS 14+）。〕
| R03 输入生命周期 | 普通左键抓取/拖移，常规空白输入按点击穿透合同；右拖矩形多选，决策84包含空白起点框选而非恢复v1全部空白右拖穿透。后续决策84至86、104把充/放气放在Option/Shift+Option按住重复，覆盖v1普通左点击充气；决策182移除右键菜单开启时的grab，覆盖v1右点击固定。 | v1§4.1.1；开发指引决策84至86、104、182。实际当前profile的行为仍须按精确输入验收。 |
| R04 ⌘拉扯 | 两种模式均先整体抓取固定并保留局部形变；原模式保留首次点击局部施力点，默认模式局部力随鼠标；对齐屏幕边缘衰减并保持普通拖拽。整体平移/转动固定范围要核对原设计，不冻结所有顶点。 | Q84；[完整长期输入原文](input-interaction-long-term-2026-10-14.md)§一；决策152。长期非阻塞，尚未完成行为修复。 |
| R05 触摸板力度 | 可关闭，或选按压/加力；按压是默认模式，首次启用是否默认开启未明确。只有超过点击基准才添加效果，回落后解除额外力，原鼠标生命周期保留。系统基准读取/变化观察与可校准替代方案须调查。 | Q85；完整长期输入§二。SDK限定调查完成，真实硬件/实现未验。〔注 2026-12-09：Milestone 2 已实现跨启动校准持久化 PersistedPressureCalibration，默认仍需先校准后启用；真实硬件与上屏验收待 Milestone 3。〕 |
| R06 触摸板两模式 | 按压表达朝屏幕的凹陷、符合光照的高光、整体变扁和与displacement对应的均匀扩张；Shift反向且平滑，⌘动作保留。加力增强普通抓力，⌘时同时增强抓力及局部拉扯力。 | 完整长期输入§按压/加力/验收矩阵。快速Shift切换是对原文「告诉按下/释放」的工作解释，未冒称逐字确认；不要求把引擎改为3D。 |
| R07 压力范围 | 安全默认上限首先指用户施加于触摸板的实际物理力；输入范围、应用倍率和应用输出上限分开，实际数值待标定。不得把无标定pressure直接称Newton，也不能宣称应用能阻止用户继续用力。 | Sentinel_b32ae1abaf008191a4cd80d1858df9d2覆盖上一压力上限歧义；完整长期输入补充。无物理安全默认值定案。 |
| R08 气体与混合 | 气体质量、膜压缩、环境浮力/阻力、充/放气、漏气、过充、自动充气、气嘴方向与喷流交互仍有效。单球混合气体必须保留；`setNextGas`用于既有球后续充气及新球默认，`setGas`等体积替换语义与legacy核对。 | v1§4.1.3、§4.1.4.3、§4.2.1/4/8；Q2、Q20、Q80。gas-only/cold修复与C1组合有限定native证据，不表示所有气体场景均验收。 |
| R09 局部充盈 | 每球一个共享腔/气量/压强，保留随注入点和历史变化的局部充盈；窄处阻力与浴缸材料响应决定可见顺序，不恢复旧多气室网络作为2.x要求。 | Q63取代Q58早期多气室条目；Q82后续裁决。默认统一产品路径、保存位置偏好和真实局部物理能力分开。 |
| R10 Notes顺序 | 气嘴侧按`LH→LS→BL→BR→RH→RS`细序方向；右侧光标允许`RH/RS→BR→BL→LH→LS`末段左头先于左杆；允许材料导致非严格对称。旧LF4b第二句/LF5镜像细序不能单独否决已接受方向。 | Q77第23条、Q82三次补充。历史四速隔离分配证据不外推到Treble、真实World或任意速率；完整循环、能量账、受载及产品画面另验。 |
| R11 材料/恢复 | 乳胶非线性伸长、局部外力形变、停止外力后的恢复、内容物重量与弹跳保留；不会加入破裂/断裂。材料尾部探索可容许适度手感变化，基本交互不能大幅改变；成熟后对仍开阻塞做同夹具A/B。 | v1§4.2.2.1至4；Q86；r67 `material_tail_user_direction`。未批准特定live law、去掉几何拒绝或改MAX参考。 |
| R12 极端柔软度 | 全局0冻结形态、气量仅变质量/压力；100为零张力、形状随气量到极限体积，并非任意非零气量直接满。大幅气量/环境改变平滑，单次充气平滑可设置。 | Q3/Q4覆盖v1§4.1.4.3矛盾；Q20/Q21。旧参数和参考数值按模型适用性判断。 |
| R13 资产和孔洞 | 标准SVG及放气/标准/MAX共享拓扑，孔不闭合，三态保持形状辨识。颈部是结口前全段，随真实压力鼓起伸长变宽，结口保持小；统一球皮拉伸能力，不能为颈部另造已否决压力律。 | v1§3.3、§4.2.2.5至8；Q17、Q67至75。Q78仅接受指定肩部图；单一asset批准不覆盖新几何/材料/动态。 |
| R14 颈柔软度/尺寸 | 颈部柔软度数值越大，越容易被气体压强和水重量等实际负载撑开并发生物理形变，不得仅改鼓起时序；旧Q71时序口径已由用户明确作废。七形状默认尺寸无需改；单球尺寸0.25至4倍叠乘全局/形状倍率，调整保留质心、相对标准气量比及逐顶点速度，同比缩放并重建网格/气量基准，纯视觉缩放难以可靠实现时可略过。 | October11建议`Sentinel_35c30b3ce2248191af9b0e7ba1659cd6`及用户确认`Sentinel_dca71d7623648191b514b23c0df28245`；Q70/Q73尺寸范围保留。旧出生默认/单球覆盖及存档属于实现历史，不能当新口径已重新确认；实际映射/UI/保存结构另验。17cm旧量法含flare。 |
| R15 窗口与退避 | 窗口/屏幕真实外力、层级过滤、遮盖退避、合法接触恢复、连续窗口路径和原子提交；退避恢复不把球突然弹开。〔注 2026-12-12：窗口深挤压后快速移开时，用户接受气球突然弹起，要求符合物理观感，见本页最新条目。〕 | v1§1/4.1.4.3；Q12/Q32/Q64/Q77/Q78/Q83。Notes d754fff3限定严重组合已过，不外推全部moving-window/family/最终App；N4/F4旧关闭入口不等于验收。 |
| R16 连接 | 贴住不锁转动；拖移允许旋转、抓取允许自转为两个独立可选设置，默认建议开但待目检。1球创建时连最上层合格窗口、2球互连、3+普通连接禁用提示；「永远在一起」可多球共享气嘴，解除仅作用所选。窗口锚固定创建时的边及比例，随移动/缩放，不随前台切换自动改连；气球保留惯性落后而非直接平移。中段拖弯带动两端、松手回弹，同层窗口推弯/圆角滑动按绕行长度产生张力，异层只遮挡；不永久缠绕/自动打结。窗口关闭/最小化解除，切Space保留不施力。 | v1§4.1.3；Q10/Q11/Q23/Q28/Q62；release-priorities D1及nonperformance-priority。菜单/锚已有历史验收，完整绳中段R6是默认关闭组合候选，仍有moving/rigid拒绝和terminal预算限制，不冒称完整力学激活。 |
| R17 共享气嘴 | 帽区排除按边路径加弦线定义；结口三角不能进入其它成员球身或颈部。 | Q81；拓扑/材料准入不得由连接关系身份豁免。 |
| R18 显示器/系统 | 默认只在主屏渲染，用户可启用其它显示器后使用五模式、显示比例和选定显示器；不同层级不互碰、超容量允许互压；Space/原生全屏/Mission Control/锁屏/屏保行为需实测，Stage Manager不作当前专项适配。 | v1§4.1.4.1/3；Q7/Q19/Q22/Q32至34；后续决策99主屏默认覆盖早期所有显示器默认。数量、上限、频率的原文数值是设置合同，不等于当前实际性能。 |
| R19 设置/恢复/CLI | 中英日/随系统、Dock/菜单栏/login、数值范围及全角/非法输入回退、颜色/材质/alpha、形状启用池、气体/环境/时间/摩擦、快捷键冲突与选择对象、世界存档及CLI保留。 | v1§4.1.3至4、§4.3.1；技术架构/公开接口。当前source/profile新namespace拒绝旧envelope，迁移方案未实施，不能承诺旧存档已迁移。 |
| R20 渲染 | 拉伸越高越透、未充气中心遮盖较高、边缘较不透明，用户alpha主要调中心；水晶/珠光/金属/哑光着色、气球间反射/透射及光源数量设置。 | v1§4.1.4.2、§4.2.3；D3。2026-10-01透明度回归及组件目检是限定证据，真实产品材料验收分开。 |
| R21 光照/HDR/模糊 | 可选窗口参与采色/光照；HDR/EDR开关与sparkle后续目标；背景模糊需可开关、可调量和保色，以公开API和成本研究决定实现〔注 2026-12-07：「公开API」按用户 2026-10-17 的[私有 API 政策](private-api-policy-2026-10-17.md)理解：显著提升性能或让实现方便、稳定很多时可以接受，但需确认兼容性〕。 | v1§3.4、§4.2.3.3、§4.3.2；Q35；expanded-backlog。EDR实屏目标仍按历史暂停边界；用户确认五个已启动包此前均在气球可见时缺菜单栏图标。后续用户报告删除ControlCenter偏好plist并重启ControlCenter后，启动1.2.2可见图标；当前问题据此以用户确认解决关闭，仅验收1.2.2，其他包未复测。旧plist副本中同一bundle ID存在`isAllowed`真/假记录，组合复位强烈支持ControlCenter保存状态相关原因，但精确记录/键未确定，也未修改应用代码。见[当前状态](../../PROJECT_STATUS.md)、[本次调查结论](../../data/investigations/menu-bar-icon-missing-2026-10-01/current-capture-2026-10-15.md)和[plist限域复核](../../data/investigations/menu-bar-icon-missing-2026-10-01/offscreen-diagnostic-2026-10-15/CONTROL-CENTER-PLIST-REVIEW-2026-10-15.md)。模糊原型未达用户目标，无采屏自行模糊路线授权。〔注 2026-12-09：Milestone 2 已完成 Sparkle 高光开关 sparkleHighlightsEnabled（默认关），尚待 Milestone 3 上屏核对；背景模糊仍保留不自行采屏模糊边界。〕 |
| R22 性能/节能 | 成本受控、以同场景Release实测；休眠默认开启且可调；过载减速为模拟慢动作，迭代削减默认关并说明代价。指定应用按bundle ID、启动快照和公开生命周期通知形成独立节能源，不高频轮询；最后目标退出默认解除，可选保持至手动；不得解除仍有效的其它来源。暂停/中止等状态保留。 | C5/Q19/Q33/Q65；release-priorities D2与power-saving-design。旧CPU比例、工具wall time、并行上限不等于FPS或worker实际占用。同机精确Core baseline/candidate各1000步逐字parity通过；candidate held均值97.150ms/1⁄240子步，仍约为4.167ms预算的23.32倍，且不含render/UI。native与cloud对照从step400起差异未定位；既非Mac FPS也非最终性能接受。78e1用户视觉复核仅覆盖右侧20图/10组同状态，不是性能通过。a9d33独立云端SHA/payload/checker通过：8个稳态样本、每推进调用4 substep，Donut World median 1491.351ms、physical-frame 1485.166ms；Round World 25.284ms；Donut non-advancing forced offscreen draw 795.956ms（GPU count 399.412ms、color 331.702ms），零correction记录。Mac load/swap偏高，该offscreen测量不是干净基准、FPS或发布接受；CPU物理与GPU绘制均是待分开修复的性能阻塞，需后续重测。Donut小尺寸仍未解决。当前来源和精确边界见[PROJECT_STATUS](../../PROJECT_STATUS.md)。 |〔注 2026-12-07：过载判据见本页 2026-12-06 第 4 条用户原话「CPU overload: 近5秒内平均帧率低于30fps就可以算overload」。〕
| R23 图案/曲线 | 图案规则、种子持久化、数值编辑/预览/保存/菜单体验；旧画布拖动已由决策218取代，不恢复已撤回候选。自定义球皮曲线工具编辑T(λ)并预览压力。 | Q5/Q49至54；v1§4.1.4.4；pattern-overlay及stretch-opacity-pattern-ux。曲线新库仅编辑/apply-disabled、实际SettingsSheet与原生面板未验，不能称dynamic材质完成。〔注 2026-12-09：Milestone 1 已补齐曲线编辑器 ΔP 列、环境气压按钮与文本撤销；Milestone 2 已接通自定义张力曲线实时物理评估及 UI 选用/应用于后续新增气球（CustomMaterialCurvePhysicsTests 4/4、MaterialCurveGapTests 14/14），尚待 Milestone 3 实机 SettingsSheet 核对。〕 |
| R24 SVG导入 | 后续有效/无效SVG完整流程，手选气嘴或颈区域、颈长、来源/候选修订/保存恢复、认证失败清楚提示与回退；未知轮廓须实际静态/物理认证。 | Q75/Q76；SVG handoff链。r67 R3固定路径native authoring是待组合限定候选，非daily、非live balloon、非任意portable作者工具。 |
| R25 液体及共存 | 保留水内容物、混气/液体共存扩展；液体水按等体积替换，水环境有强浮力强阻力；具体后续版本/完整验收未定。 | Q8/Q9/Q77/Q80。当前气体发布延后液体，不恢复旧「全授权工作完且用户未回」自动开水条件来转移当前优先级。静态neck力矩研究不等于wet World准入或产品接入。 |

## 明确覆盖、历史与未定项

- 2026-09-30/10-01的「2.1之后先Notes」是当时队列；r67已把当前气体、Notes连续受载和孔洞修复记录为活动进度。仍保留2.1独立岛并行4路的旧版本合同，不把它升级为当前所有NC7 profile的并行验收。
- Q42旧Donut缩孔需求曾撤销；后续Q55与2.x参考生成又记录「适度缩孔」和全局默认方案。孔不闭合/拓扑合法持续有效，不能用Q42撤销推导当前Donut表示和动态准入通过；具体采用几何必须跟随当前批准asset与profile。
- Q46首版只读自定义气体已被后续v1.3可注册实现取代；Q49至54图案已定案不恢复旧待确认。Q71旧时序解释已被明确作废，原正文保留历史；出生默认/覆盖存档是既有实现，不代表新物理含义/UI/持久化重新确认。用户`Sentinel_ff1502b36f8c8191948188878431bebb`允许提出历史冲突并指出有些未确认，不等于其它历史要求一并作废。
- Q36/Q37仍保留历史「按建议默认实现、待确认」字样，本轮没有找到需求方逐项确认原文；不把它们重新排为当前阻塞，也不擅自改成用户定案。〔注 2026-12-07：过充恢复默认已按 Q40 定为 60 s（本页 2026-12-03 第 7 条）；Q36/Q37 其余默认值按该条「暂时沿用」。〕
- Treble121至123 transient的非阻塞裁决仍保留原范围；后续edge-projection重新出现交叉，完整准入仍未接受。Donut actual omitted-slot case119虽通过，ring38在489拒绝仍开；单点/单门通过不能代替完整孔洞cycle。
- Notes C1自由视频视觉批准、r67旧27ad76释放负面和3944 inner抵消均保留原scope。较新d754fff3出生前启用的freecycle/完整严重组合1920回归已通过并独立审计；default-off是发布设置而非测试模式。本机baseline `13730934` 与candidate `fcfccd11` 的1000步精确逐字parity已通过，替代“native parity pending”；candidate held均值仍约为240Hz单步预算23.32倍，且native/cloud从step400起仍有未定位差异。前驱1494单点不列其原范围视觉阻塞，新候选近似但不另获目检；不把限定结果扩张为最终App、性能或整体发布接受。
- Q87的有条件发布范围不等于现在移除Notes/Treble：必须在Donut完成时判断两者均仍缺可用方案，才可选择同时延后；Donut持续阻塞，可用性仍须包含性能和最终产品接入核验。
- r67部分导航/状态文本仍保留较早「routing/C1 pending」「3944 improved」描述。明确当前字段、用户纠正和精确本机提交回执覆盖这些历史陈述，原件不回写。

## r75历史云端状态与最新owner更新

现行需求表仍保留 R01–R25 共25组；完整长期输入补充未改，字节身份见[document-sources](document-sources.json)。r75（695 records）是后于本机r67快照的历史cloud文档基线，其精确Drive ID和选定来源pin见来源地图；当前cloud固定恢复索引为r85（按本次云端确认）。Cloud候选分别保留身份，不构成本机源码集成。

Notes cloud候选 `78edabc13aaa374ebd560f5b3d998d13c72eac5794919485bf0426affe8b08bd` 的1920 parity和source closure不替代本机 `fcfccd11` 计时或 `d754fff3` 严重交互结果；held约52.39ms/子步仍超过约4.167ms预算。Treble area-domain source `a212cd255fa4000042031ec49e4955889d08cdbfd2e8a3745c22695b2ed8ae7b` 的compile/control与单比例feasibility不是完整质量接受；genuine Treble trajectory据最新报告以490个accepted frames后在World494 clean-entry domain refusal结束；commits 484–490的proof/ledger虽接受，但目标area residual升至15.36%，scalar-fraction候选拒绝promotion，不能再为该候选启动native验证。Donut permitted-v2 owner报告111 arithmetic、548 exact-sign、2,388 fixture queries、五视图688,030 samples通过；7个coverage discrepancies仍开。App Gate B的一次本机隔离e5af649e candidate尝试通过205 canonical与222 overlay pin preflight，reviewed task-cache escalation build成功（二进制SHA `ea7e8af261fc0ad957ee36adc2a0b8c9afd382b955b28d34159193029863e6ad`），但offscreen renderer在`actual-render-texture-draw-seam`返回REFUSED，未生成完整capture，cloud postcheck未运行。后续单次root批准的report-only身份`15e78e1729e949f49f8ac90ca9acc6bf9f550a7a84ce86f8e0b4f07ca9a4b888`只改Harness错误回执与生成身份；build通过，actual positive draw仍REFUSED，报告`positiveDrawDiagnosticFailure=status`且size guard true，无完整capture或cloud checker。 随后root批准的failure-only telemetry身份`69a632411496ea9dbf245d3925af4045819b6c65b85da22da3fcc683d1c55406`同样build通过；唯一实际draw记录`invalid-covered-status`，pixel `(318,264)` / index `135486`，status attachment words `[1510,20,0,0]`，60,813 covered samples和1次completed submission。guard与caller-copy门仍在，无完整capture；结果见[第二轮失败证据原始目录删除回执](../../data/investigations/storage-consolidation-20261014/git-maintenance/completed-campaigns-ten-deletion-20261029.json)。 后续ordinary-raster候选`8d9fbf7bd310b47f5f54383291390e05846b20a653ee52e449da24056ee240be`未执行native：严格base Sources库存检查发现7个unlisted paths（1个`.DS_Store`和6个CLI Swift files），因此遵从stop gate，不应用overlay、不build、不draw；222个pin文件本身、Package.swift及三个native输入pin均通过。记录见[run-05 preflight](../../data/investigations/donut-app-metal-offscreen-e5af649e/run-05-raster-boundary/README.md)。Gate仍开，Donut未获产品发布接受。记录见[原生调查](../../data/investigations/donut-app-metal-offscreen-e5af649e/README.md)和[observability重试原始目录删除回执](../../data/investigations/storage-consolidation-20261014/git-maintenance/completed-campaigns-ten-deletion-20261029.json)。

## 2026-10-23 本轮用户上传授权补充

用户本轮直接明确：允许将55项R141恢复包（含私有源码、补丁、输入、日志和恢复状态，SHA256 `5c8a992d…52d06`）上传到既有Google Drive Dot文件夹`1GaEFgUAmCHPVAspTwaa_6Kg4rfQKR1Wx`、保持现有共享范围不变；“后续也允许一切项目相关上传”。后续项目备份沿该授权推进，不重复询问同范围许可；工具安全审查如实际拒绝仍按拒绝原因处理，不换路线绕过，也不扩展共享接收者。该授权是数据传递范围，不改变产品验收或物理/视觉要求。
