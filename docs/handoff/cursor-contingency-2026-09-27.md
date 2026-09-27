# BalloonSpace 2.x今晚可能转交Cursor的启动提示词草稿

## 当前可接手状态（2026-09-28 04:46新加坡时间）

新长门终点：Q82热启动有界反馈真实notes充气前60段60/60提交、XCTest1/1、991.069秒，但末端累计账本比5.263020%超过5%，且只覆盖0.25秒；夹具断言仅是提交数，不是LF12或产品验收。旧黏性加已提交起点种子回退的24秒循环在放气第2359段仍以`seedTriangleInfeasible`失败，XCTest1项失败、8151.207秒，回退未修复真实尾段。四份原始日志在产品集成`math/`目录，详细数值见其README及`PROJECT_STATUS.md`顶部。N4不交错17.5mm长门仍在跑，未到终点。Q82三角面积求根的隔离加速首段1/1，材料斜率CPU14.275120→2.279560秒、事件功差约2.03e-14J；全形状和0/0.5/1夹点等价门由Luna做短测试中，结果未出前只保留显式开关。

首段计时门：Q82受限材料反馈的真实notes首段1/1通过，43.899秒。原分配`baselineCPU=0.269114s`，44区材料斜率`gradientCPU=14.216298s`，五级受限图求解`graphCPU=0.306255s`；同段完整物理CPU原方案4.339212秒、反馈方案17.884444秒，斜率占反馈段约79.5%。材料事件功及账本比仍是+0.001676910→+0.000195657J、17.896%→9.248%，没有因计时修改改变结果。原始`math/q82-world-feedback-timing-oneframe-short.log`。源代码仅新增`P3LF_Q82_TIMING=1`时的分项打印及首段测试打印，实验入口默认仍关闭。下一步高难点是把每区中心差分的重复材料评估改成共享中间量或解析导数，再在同一首段核对44区梯度及事件功等价；不能通过降低factor或放宽账本来掩盖性能问题。60段门已完成，终点与失败边界见本节上方。

斜率瓶颈已在真实notes首段拆项测量：在材料压力摘要至`Q82_FEEDBACK_TIMING`之间，三角目标求根87次共14.709138秒墙钟、均值0.169071秒；写入逐三角参考86次共0.322952秒、均值0.003755秒；能量求值85次共0.159554秒、均值0.001877秒。根搜索占三项累计墙钟的约96.8%，所以重复面积根搜索及其全三角面积计算是已观测主成本。材料斜率总量仍按`Kernel.cpuSeconds`为14.275120秒CPU；墙钟分项和CPU总量不能直接相加或互相等同。原始拆项日志`math/q82-world-feedback-timing-breakdown-short.log`，汇总由`scripts/summarize_q82_world_feedback_timing.py`生成。下一步可优化求根和面积函数，先复核总根调用次数与计时窗口，再比较44区斜率和物理事件功，不能改用户可见材料律或放宽账本门限来遮盖成本。该结果只来自首段一个形状，尚未证明连续轨迹、其它形状和夹点表现；Q82仍默认关闭。

可供实现时核对的导数结构（推导建议，尚无测试证书）：每个三角的未截断fill为`b_t=Σ_k w_tk f_k`，全局平移`δ`由`Σ_t A_t(clamp(b_t+δ))=targetArea`定义；在三角不处于0/1夹点、分段插值不跨0.5时，`dδ/df_k=-Σ_t A'_t w_tk/Σ_t A'_t`，材料势能对区域fill的导数是`Σ_t E'_t(w_tk+dδ/df_k)`。将区域fill导数按其面积律`dA_k/df_k`换算为面积斜率，再扣掉锚区以满足单腔总面积守恒。此式的分母在全夹住或面积曲线退化时可能为0，且0/0.5/1处有分段边界；这些点必须回退旧中心差分，不能直接套用平滑导数。先让Luna做分项计时，判断二分与三角参考重建各占多少，再选批量精确差分或解析实现。

本次离席期间尚无必须立即回答的新裁决。若60段或后续全循环最终仍超账本、偏移或性能限制，按下文「需求方返回后可能需要的最终裁决」提供同帧图、读数与修复工作量，再让需求方决定发行范围。不能把需求方已同意的0.025研发警戒值解释为正式门禁放宽。

当前主工作树分支`codex/v2-c2-g-integration-2026-09-27`。下表中Q82旋转不变黏性、旧黏性加种子回退及N4双窗20mm回程均有终点，17.5mm N4仍在写日志。有界反馈未热启动版本在第9段失败，带调试输出的9段复现已完成；热启动版本9/9及60/60提交，但60段累计账本比超过5%，不得记作LF12通过。最新提交号以`git log -1`复核。所有本轮检查点仅本地提交，未push。接手必须核对实际HEAD、工作树和每条日志终点，不以此时间点代替现场状态。

|长门|本次读到的最近已提交检查点|终点与判定|
|---|---|---|
|Q82旋转不变黏性notes24秒物理循环|已结束，放气第2358段三角种子不可行，XCTest1项失败|`math/q82-notes-objective-full-cycle-{progress,xctest}.log`、两份`q82-notes-objective-failed-prefix-*.txt`；已提交前缀事件功0.605505J、允许量0.094178J，末段未到，不能称LF12通过|
|Q82旧黏性加已提交起点种子回退|放气第2359段仍`seedTriangleInfeasible`、XCTest失败、8151.207秒；已提交整秒回退计数0|`math/q82-notes-seed-retry-full-cycle-{progress,xctest}.log`；候选没有修复真实尾段，旧二进制无新增种子约束数字段|
|N4真实round双窗20mm/帧压紧8帧再回程8帧终点|16/16提交，XCTest1/1、8117.179秒；第8帧Q79重试1、F2冻结岛1、F3暂缓2，回程第9至16帧均提交但接触列表始终为空|`math/n4-real-round-20mm-return-{progress,xctest}.log`；窗口自身交错35.477507mm，F4未到24段，旧二进制没有完整几何读数；不能称产品无穿透、F3重接触或F4通过|
|N4真实round双窗17.5mm/帧8帧不交错|向内第5帧提交|`math/n4-real-round-17p5mm-no-overlap-retry-{progress,xctest}.log`；第8帧两窗预计仍隔4.522493mm，逐帧核对8/8；旧二进制无新增球皮边进入深度字段|

候选与当前发布边界：Q82旋转不变黏性、种子回退、N4自动入口均为显式实验，产品默认仍关闭。Q82新材料映射的0.025仅研发警戒，原LF3逐顶点0.02门未放宽；已确认notes前缀超过警戒。五项可能需要需求方最终裁决的条件与候选见本文件下一节，现阶段均等待完整证据。主线继续处理高难物理与2.x产品循环，普通App实机故障可按`docs/handoff/cursor-world2-real-app-debug-2026-09-27.md`交独立工作树。

## 2026-09-28新增检查点与待裁决边界

Q82热启动方案的9段真实notes前缀已全部提交、XCTest1/1、149.132秒，越过原第9段Newton失败点；第9段累计事件功0.001361041J、累计账本比3.120147%、逐三角偏移0.001168860。完成证据`math/q82-world-feedback-homotopy-9-{progress,xctest}.log`。该测试只在第1与第9段写状态，不能误称9个段各自账本比均小于5%；耗时约16.6秒/物理段，离实时极远。60段扩展已完成并留`math/q82-world-feedback-homotopy-60-{progress,xctest}.log`，提交数通过但累计账本超5%。不把9段或60段提交扩展为完整24秒/notes+bunny/LF12合格。下一高难点为实现高效的区域材料斜率、在回退/放气和其它形状保持图解有限、真实网格局部顺序及完整账本。

60段测试源码`WorldLocalFillIntegrationTests.testQ82BoundedFeedbackWorldPrefixWhenRequested`只断言提交段数；每10段打印的`ledgerRatio`是从起点累计残差除以累计行幅，不断言5%正式账本门，也不保存每段读数。已读到第30段累计比4.752532%，接近5%；即使最终`XCTest1/1`，仍必须单独判账本、逐段异常及完整循环，不能把它记成LF12通过。下轮夹具应输出每段残差与行幅，同时保留总循环账本，以防正负抵消掩盖局部问题。

Q82受限图第9段调试复现已完成：Newton在迭代2、方程残差0.000104740479、候选最大压力步0.477558时找不到下降步，`no decreasing Newton trial`；9段仍8段提交，XCTest失败、139.934秒。终止证据`math/q82-world-feedback-prefix-9-debug-{progress,xctest}.log`可提交。实验代码新增从原图流量解开始的热启动，并以factor0.005/0.01/0.015/0.02/0.025连续增加材料反馈，首个真实World段1/1、39.025秒且事件功、账本读数保持一致，原始`math/q82-world-feedback-homotopy-oneframe-short.log`；后续9段复测已通过，见本节上方。仍需逐段能量、形态、算时及24秒连续门。需求方目前无须裁决。

Q82首个连续World验证发现新阻断：有界材料反馈10段notes充气前缀只提交8/10，第9段`localFillFailed`，`bounded material graph solve body=0`，XCTest失败1项、141.777秒；终止的原始`math/q82-world-feedback-prefix-10-{progress,xctest}.log`可提交。短夹具仅在第1及第10段计划写状态，中间8段没有逐行能量读数，不能认定前8段已满足账本门。`P3LF_Q82_DEBUG=1`的9段复现在独立进度与XCTest日志`math/q82-world-feedback-prefix-9-debug-{progress,xctest}.log`运行中，勿中断；先从其失败原因判断Newton活动边界和初始化，避免把数值失败误判成物理不可行。现阶段最重要的高难工作仍是让有界图求解连续可用，并把材料事件功、单腔区域顺序、真实网格和性能一同验证。该失败不触发需求方提前决定放宽LF12或改变2.0.0范围。

Q82旋转不变材料黏性完整notes24秒门已失败：21个整秒检查点提交后，放气第2358段`seedTriangleInfeasible`，XCTest失败1项、7336.081秒；已提交前缀材料事件功0.605505J、LF12式允许量0.094178J，差0.511327J，充气最大逐三角偏移0.066035，若仅看账本整秒也有多项超5%。完成的原始`math/q82-notes-objective-full-cycle-{progress,xctest}.log`及`scripts/q82_cycle_summary.py --allow-failed`、`scripts/q82_event_headroom.py`派生摘要在同目录，当前可以提交这些终点证据。旧黏性加种子回退的独立24秒门仍运行，勿中断。新有界反馈首段改善并未弥补全循环缺证据，需求方第①项发行范围仍需先尝试合理修复，若连续段失败或视觉不接受再给需求方具体选项。

Q82首个真实World物理段现已接入**默认关闭**的`WorldConfiguration.q82BoundedMaterialFeedback`试验：原图流量分配后按段首球皮位置算材料斜率，factor0.025、区域fill对原解限±0.025再求图流量，然后重新求物理球皮；首段提交，事件功0.001676910→0.000195657J、球皮点位最大差0.846152mm、账本比17.896%→9.248%（仍超5%）。`Kernel.localFillReferenceDependentEnergy`与`World.localFillReferenceDependentPotential`避开完整能量系统组装，首帧44区斜率和原方法最大差4.33680e-11J/m²，替换后该首段读数一致。原始三份短日志在产品集成README；后续10段短前缀已经第9段失败，上条列调试复现。必须先修连续段数值路径再考虑更长循环；要同时量逐三角偏移、可见顺序、账本和计算速度。此路径不是默认产品，不能从首段结果推定LF12通过，也不要求需求方此刻作最终发行选择。

受限Q82图流量的实施入口已缩小到「先原分配、再用段首位置材料斜率重解、最后求物理位置」：首个真实notes充气段在段首`x0`和末目标气量、原基线fill处量材料面积斜率，以factor0.025、每区相对原fill±0.025重算图流量；把结果仅在原方案段末位置`x1`冻结评价，材料事件功从+0.001676910J降至+0.000153741J，约降90.8%，段末斜率对照为+0.000127191J。图残差6.94e-17、区域限制与三角参考通过，原始`math/q82-first-charge-prephysics-bounded-short.log`，短门1/1、43.534秒。Cursor继续时不要把此诊断当已接入World：需要隔离实验开关、段内物理重新求解、真实账本与notes/bunny完整循环、可见顺序和性能门；若重算后改善消失，则分析材料压力与物理位置的迭代耦合，不能靠改事件功行。此时仍不需要需求方提前裁决发行范围。

Q82新方向已留可重放的严格受限图流量试探：在真实notes首个充气段，以原已提交物理姿态的材料面积斜率作为factor0.025反馈，每个区域fill限在原World分配解±0.025/0.05/0.1，直接重新求解图流量，而非沿无界候选插值。三档冻结姿态材料事件功从原+0.001676910J降至+0.000127191/+0.000120764/+0.000108861J；±0.025已降低约92.4%，44区仅1区触边，图残差≤3.47e-18、总面积与逐三角参考可行。原始`math/q82-first-charge-bounded-feedback-validated-short.log`及未加断言的首次日志，定向1/1、26.721秒。诊断源码在`P3LFTransportAllocation.solveOneInflationStep`和`WorldLocalFillIntegrationTests.testQ82FirstChargeFrozenMaterialFeedbackWhenRequested`，仅设置`P3LF_Q82_CHARGE_FEEDBACK=1 P3LF_Q82_CHARGE_BOUNDED=1 P3LF_NECK_ASSETS=<颈部链assets绝对路径>`才跑，生产调用不传可选界限。Cursor接手时应先让两条完整旧循环跑完，然后用此方向研究段内材料压力、区域分配和球皮位置一致耦合，不要直接把冻结解替换进World。它没有真实物理轨迹、后续充放气、notes外形和LF12证书。需求方潜在第①项最终选择必须以完整证据为依据；这个新候选增加继续修复的可行性，不构成提前要求改变发行范围的理由。

最新短门已补N4真实round持续受载的输入日程：`P3_N4_HOLD_FRAMES=0...30`，向内压紧后在最深位置保持，再按原回程退出；默认0。日程数学门与17.5mm向内1帧、保持1帧真实门共4/4、9.879秒，真实2/2提交但F2/F4均未触发。它不是产品默认24个连续冻结段回正的验证，先等正在运行的17.5mm和20mm长门终点，再决定是否用持续保持日程开新的目标性长门。原始`math/n4-real-round-hold-short.log`，具体夹具和限制见产品集成README。Q82首个主动充气段的冻结姿态反馈解新增传输耗散读数：原1.42299248e-5J，factor0.001至0.025为1.36314838e-5至6.81395094e-6J；虽然该项没有升高，区域fill最大差0.096749至0.499203，不能认定整体能量或外形通过。原始`math/q82-first-charge-feedback-transport-cost-short.log`，定向1/1、26.205秒。需求方第①、③项仍须等完整证据，此处不请求新决定。

Q82首个主动充气段沿factor0.025反馈解做总面积守恒的有界插值：在原已接受物理姿态冻结时，最大区域fill改变0.024550/0.049143/0.098453/0.197586，算出的材料事件功从原+0.001676910J分别变为+0.001496504/+0.001343005/+0.001065176/+0.000612391J。原始`math/q82-first-charge-bounded-blend-short.log`，定向1/1、27.752秒。此插值只验证材料三角面积可行，不满足图流量最优性，也没有复算球皮位置或notes可见顺序；它不是能直接移植的修复。后续有界图求解在±0.025范围内已取得明显改善，本插值的约20%不能再用于推断整个受限设计的上限；完整循环所需改动与画面影响尚未量出，不能让Cursor独断放宽LF12。

N4几何诊断新增`containedWindowCorners`，检测此前`edgeInteriorDepthMM=0`仍可能整扇窗口被球皮环包住的情况。方形反例旧边进入深度0、新角落计数4，纯数学门1/1；17.5mm真实round首帧两窗计数均0，连续边进入深度均0，采样SDF为正，定向1/1、5.957秒。原始`math/n4-contained-window-math-short.log`、`math/n4-contained-window-real-oneframe-{progress,xctest}.log`，代码和限制见产品集成README。当前两条8帧长门用旧二进制没有新字段，继续跑，不打断。新诊断仅覆盖本夹具无圆角矩形的简单外环和已提交帧，不是App圆角窗口、整个移动路径或产品F1至F4证书；第③项需求方范围裁决仍须等完整真实工况。

Q82冻结物理姿态的材料反馈首轮短试探已有反例，Cursor不要把「将材料势能斜率直接加入区域压力」当已验证修复。无进气原分配器重算与World真实fill最大差0；factor0.01可把冻结姿态事件功0.002669降到0.000524J，但区域fill最大改0.055670，factor0.025反而过调，factor0.25事件功升至0.114138J。首个主动充气段原图流量分配也与World fill最大差0；factor0.001只把事件功0.001677降到0.001487J，fill已最大改0.096749；factor0.025使事件功近零但fill差0.499203。候选都守总面积、三角参考有解，但没有重新求解物理位置，也没有检查局部可见顺序，不能算LF12、产品外形或性能通过。源码只给图流量试探加默认nil的`diagnosticMaterialAreaPressure`，生产行为不变，原时间缩放参考短门1/1。证据在Q82文档及`math/q82-initial-frozen-coupling-{short,small-steps-short,large-replay-short}.log`、`math/q82-first-charge-frozen-feedback-short.log`；可用`P3LF_Q82_COUPLING_FACTORS`重放无进气系数。若完整循环失败，第①项「继续修复或调整发行范围」应把上述过调风险和需要受限重设计的工作量告诉需求方；尚未到请求最终裁决的时点。

Q82材料势能的首段区域方向敏感度已在已接受姿态量出：总面积不变、以区域1为面积锚点，区域3、2在该段面积下降，相对锚点的势能斜率约-10.007/-9.706J/m²；端点线性总估计+0.006547723J，真实整条区域变化路径事件功+0.002668639J。两个数不同说明势能显著非线性，端点线性项不能当真实功分摊。扰动1e-8与1e-9m²两档定向各1/1、23.548/22.867秒，前12个绝对大项排序一致，线性估计差2.318e-10J。原始`math/q82-initial-material-sensitivity{-1e-9,}-short.log`，脚本`scripts/q82_compare_sensitivity_steps.py`和结果`math/q82-sensitivity-step-comparison-short.log`。区域序号未映射产品部位；不得直接凭此改流量分配或默认入口。若长循环真的超事件功门，再把材料势能反馈到区域求解器作隔离实验，查可见次序、三角面积及性能。需求方第①、⑤项仍按完整证据触发，无须当前回答。

Q82固定姿态材料能量路径已用真实notes、无进气首段核对：在同气量和同单腔总面积下，已接受姿态的区域分配从0%到25%使势能从0.000120497降至0.000038382J，再到实际100%分配时升至0.002789135J，端点正事件功0.002668639J与账本一致。初始姿态同一路径端点差更大，为0.003997867J。定向1/1、7.563秒，原始`math/q82-initial-material-event-path-short.log`，源码`WorldLocalFillIntegrationTests.testQ82InitialMaterialEventEnergyPathWhenRequested`。这是首个无进气物理段的能量耦合证据，不是让Cursor简单把局部充盈缩到25%的方案：面积插值保总面积，但区域可见次序、传输方程和重算后的物理姿态未验。结合下文第①、⑤项，若完整循环失败，优先检查材料势能怎样加入分配目标；需求方现在无须提前裁决。

旧黏性加种子回退和旧黏性失败复跑的前8个已提交充气秒只读对照：气量、44区fill、fill范围、三角偏移及面积残差原始文本完全相同，候选回退累计0次；账本比最大绝对漂移4.076e-10、累计输入最大绝对漂移1.000e-11J。`scripts/q82_compare_seed_retry_prefix.py`及`math/q82-seed-retry-prefix-equivalence-short.log`可复核。它只证明回退触发前区域路径未变且主要物理读数接近，不是逐位物理等价，也不证明放气第2359段能过。

Q82事件功的本源需从材料参考分配查：`World.localFillInputWork`在同一个已提交位置和同一气量下，比较固定区域偏差路径与实际区域路径的势能，差值精确记`localFillEventWork`；气室项在此差分中抵消。账本已有对应精确差分短门，不能靠翻转符号、删除事件行或挪进导管耗散来使LF12变绿。若全循环确有净超额，建议先用下一轮可选全网格逐秒JSON在固定姿态量各区域材料能量敏感度，再实验把材料能量反馈到区域分配成本或迭代耦合，逐项重验可见顺序、三角可行、账本及性能；这只是重设计假设，尚未实现或获验收。

Q82事件功前缀的0.403346J缺口不是把导管耗散漏进旧`allocationDissipation`栏造成：Q82专用进气路径另记10秒累计`transportDissipation=0.003435J`，即使反事实地加到LF12允许量，缺口仍0.399911J，正式门本身没有此加项。新黏性完整循环已到放气第1秒，累计事件功0.458629J、即时缺口0.403390J；终点未到，继续跑。证据`scripts/q82_event_headroom.py`及更新的`math/q82-event-headroom-progress-short.log`，下一步优先检查区域材料参考跳变是否以未耦合方式给物理体做功，而非直接改事件功账本或门限。

Q82下一轮若仍在物理种子阶段失败，新的`Q82_CYCLE_FAILED`会记录`seedRounds`和`seedConstraints`数，以区分「无约束材料三角坏种子，可尝试已提交位置起步」与「已有接触投影约束，当前保护条件不允许回退」。源码已编译，`math/q82-cycle-seed-failure-detail-compile-short.log`；进行中的两条长门用旧二进制，不会有这两个字段，不能把字段缺失解释成0。

N4的F4回正默认要求同一球连续24个已提交冻结段；20mm向内8帧旧日志直到第8帧只见1个冻结岛段，直接回程若不继续冻结，`f4Recoveries=0`属预期，不能写成F4失败。细条机制门曾用阈值1单独验证F4，真实round默认24段触发还缺专用持续受载工况。现有回程长门的可判目标是16帧原子提交、F3窗口暂缓后重新接触和球窗几何；第③项需求方开放范围裁决不可因单独没有F4计数而触发。

Q82下一轮可选逐秒JSON检查点现在除外环外还含全部网格位置、速度、逆质量，可在保持资产和区域fill不变时复算材料参考能量及角动量，帮助判断第②项旋转不变黏性和第⑤项材料映射。源码编译通过，原始`math/q82-cycle-mesh-checkpoint-compile-short.log`；尚未在真实循环写出，不能把现有两条旧二进制长门补成完整网格证据，也不能拿JSON直接恢复World。

Q82旋转不变黏性已提交充气10秒到标准气量，其前缀累计材料事件功0.458420J、账本行和1.101487J、分配耗散0；把完整循环LF12公式暂套此刻仅允许0.055074J，缺口0.403346J。旧黏性复跑到放气第9秒事件功反从充气末0.449214J增至0.597885J，但它没有行和且尾段失败，不能推出新黏性全程结果。处理脚本`scripts/q82_event_headroom.py`、派生`math/q82-event-headroom-progress-short.log`给每个已提交整秒的条件缺口；正式LF12必须等`Q82_CYCLE_END`及XCTest终点。若新循环仍有显著净事件功，先检查顺序分配材料参考是否在充放气两向注入能量，再考虑与力学状态耦合的材料参考重设计；这是待验证方向，不是已授权的门限放宽或发行裁决。

Q82下次完整物理循环可设置`P3LF_Q82_CYCLE_VERTEX_LOG`：夹具现会原子写初始及每个已提交整秒的外环顶点、气量、区域fill，供同帧绘制和中途失败定位；JSON不是可恢复的World存档。新增代码已编译，未实际跑写JSON；原始编译门`math/q82-cycle-vertex-checkpoint-compile-short.log`。当前旋转不变黏性及旧黏性加种子回退两条长门仍用旧二进制，只有标量进度，不可据此声称全程画面通过。下一轮有明确修复目标时再开启顶点输出并做真实画面对照，作为第①、②、⑤项最终裁决的前置证据。

N4未来复跑还可读`edgeInteriorDepthMM`：对本诊断的无圆角矩形窗口精确量每条球皮边的最大进入深度，纯数学穿窗反例门1/1；17.5mm首帧真实round1/1，两个窗口均0，原始`math/n4-edge-depth-math-short.log`及`math/n4-real-round-edge-oneframe-{progress,xctest}.log`。这比顶点/中点采样能发现细边穿窗，但窗口被球皮环完全包住而边不入窗、真实App圆角窗仍需另验。已运行的两条长门无此字段，不能凭这次首帧推断整段；它们结束后按逐帧失败、接触与F1至F4先判，若需要不穿透证据再定向复跑新二进制。第③项需求方范围裁决仍以完整工况证据为前提。

N4后续真实round诊断已增加球皮顶点与每边中点对窗口的带符号距离`sampledWindowSDFmm`。新二进制17.5mm/帧首帧真实短门1/1、5.879秒，窗口10/20最小采样距离+0.002703/+0.002480mm，原始`math/n4-real-round-sdf-oneframe-{progress,xctest}.log`；该离散采样不能作连续不穿透证书。正在跑的两条长门仍用旧二进制，无此字段，不中断。若它们显示接触消失或暂缓，后续有目标的复跑应同时报告此字段和窗口自身是否交错，再准备第③项范围裁决。

N4真实round诊断夹具现要求全部请求帧提交才通过XCTest。此前无回程模式只检查至少1帧，可能出现部分帧失败而测试仍绿；修正后的源码在`N4RealRoundStressDiagnosticTests.swift`。当前17.5mm不交错与20mm回程两条长门用旧二进制，读结果时必须将`N4_REAL_END committedFrames`与`requestedFrames`逐项比较，并检查逐帧`result=failed`，不以XCTest单独判成功。当前没有立即需要需求方答复的裁决，下面五项均以完整证据为前提。

Q82两条长门共同充气前6秒的只读对照现有结果：旧与旋转不变黏性的气量、44区fill、`triangleDelta`逐字相同，偏移峰值0.066035486仍超0.025暂用警戒；候选明显降低动能峰值，但第2、4、5秒账本比仍超过5%。脚本`scripts/q82_compare_cycle_prefix.py`，原始并列行`math/q82-objective-vs-old-prefix-6s.log`。这是已提交前缀而非完整循环，继续等24秒及同帧画面；不能据此放宽LF3/LF12或预选发行范围。

Q82种子回退已由真实notes网格单步短门触发并证明可提交：同一惯性预测使旧路径`seedTriangleInfeasible`，实验路径`converged`、提交1段、回退标记恰好1次，定向1/1、0.789秒；`math/q82-seed-retry-synthetic-final-short.log`。这比只编译默认路径多一项机制证据，但不是完整放气尾段、接触或LF12验收。旧黏性加回退的24秒物理循环继续读`math/q82-notes-seed-retry-full-cycle-{progress,xctest}.log`，勿中断。

N4另有17.5mm/帧×8帧真实round双窗不交错对照已后台启动：第8帧内缘仍隔4.522493mm，按`math/n4-gap-schedule-17p5mm.log`计算；原始`math/n4-real-round-17p5mm-no-overlap-retry-{progress,xctest}.log`在写，勿中断。首次复用scratch选错，旧路径中没有测试二进制，错误留`math/n4-real-round-17p5mm-no-overlap-xctest.log`，不算物理失败。此运行与20mm档交错夹具、20mm回程夹具分开判读；需要需求方裁决自动让位范围前优先用正常不交错输入的结果。

旋转不变黏性新增六个坐标的中心有限差分梯度核对，连同原整体旋转能量及零转矩断言，定向1/1、0.002秒；原始`math/q82-objective-gradient-finite-difference-short.log`。这是局部导数证据，不替代完整24秒或LF12。

Q82新增仅限实验的物理种子回退：`WorldConfiguration.q82TriangleSeedRetryFromCommittedStart`默认false。旧黏性完整notes循环的失败原因为放气第2359段的惯性预测路径压坏材料三角形；当局部充盈已登记、无分组种子、无接触种子约束且上一提交状态在段末外部几何下仍可行时，候选改用上一提交状态作为Newton起点，保留原惯性目标及目标函数。默认路径的`testQ82TimeScaledTransportMatchesExistingReferenceStep`1/1，源码编译成功，日志`math/q82-seed-retry-default-short.log`。已在独立scratch`/private/tmp/balloon-q82-seed-retry-20260928`启动旧黏性加回退的notes24秒循环，日志`math/q82-notes-seed-retry-full-cycle-{progress,xctest}.log`，环境`P3LF_Q82_CYCLE_TRIANGLE_SEED_RETRY=1`；该长门在写，勿中断。每秒新增`triangleSeedRetries`及累计值，只在`Q82_CYCLE_END`和XCTest终点都出现后判断成功。即使成功，仍需核对接触、账本和正式LF12；不得把实验回退或旋转不变黏性改为默认。

需求方返回时的裁决清单（按证据触发，当前均不需提前答复）：①Q82若完整物理循环及正式LF12仍未过，需在「继续修复单腔局部充盈后发布2.0.0」与「2.0.0明确改用均匀充盈，并列出notes等形状局部顺序未达标，后续版本补齐」之间裁决；第二项会改变Q63核心要求，Cursor不得自行选。提问时附失败段、三角形/能量/偏移读数、同帧图和预计修复工作量。②若旋转不变黏性通过完整循环及可见画面，但旧黏性仍失控，需决定是否把新黏性作为Q82默认；提问时附旧新同输入画面、角动量、动能、账本、性能与手感差异。③N4若真实round回程仍无法保持有限提交和接触恢复，需决定2.0.0自动让位入口的开放工况或维持默认关闭；提问时把正常窗口工况与第8帧两窗自身交错35.477507mm的压力夹具分开，并附逐帧物理读数。④G连接阻尼比0.9、激活长度1mm、贴住阻尼比0.9在真实App长轨迹及画面验完后，若要成为2.0.0默认，需需求方最终确认。上述事项无已获授权的放宽门禁；若实验已经通过，应先继续验证，不必机械地询问。

⑤Q82若完整充放气、账本与画面合格，但ω宽0.5的逐三角偏移仍超过0.025临时警戒值，需在「保留0.5并明确接受新材料映射的偏移读数」与「重设计区域到三角形的材料映射再验」之间裁决。0.025是决策305的研发警戒，不是发行验收门，决策307只授权保留0.5完成验证，并未接受超警戒结果。已有第1充气秒的固定区域状态证明：保持当前基准fill和单腔目标面积时，即使每个三角形独立取±0.025中的最大面积，仍短缺0.000740564m²，单改统一偏移算法无法达标。Cursor提问前须附完整可见画面、局部充盈顺序、全程偏移峰值与重设计的形态和工作量对照；不能自行把警戒值改成通过，亦不能把原逐顶点LF3的0.02门直接换算成逐三角门。

最新旧黏性物理失败已定位到种子几何：独立notes24秒循环复跑在放气第2359段再次失败，XCTest1项失败、6693.715秒；`Q82_CYCLE_FAILED`为`reason=seedTriangleInfeasible outer=0 startMoles=0.012845965168748748 inputMoles=0.01254010885520739`。原始`math/q82-notes-failure-replay-{progress,xctest}.log`现完整可提交。`World.feasibleSeed`在实际Newton开始前，发现从已提交位置到预测种子的线性路径会令至少一个材料三角低于最小有向面积；这次已通过局部区域分配和三角参考设置，不是`localFillFailed`，也未运行到材料功计算。独立纯分配器的24秒终点成功不能替代这个物理条件。先等旋转不变黏性候选完整循环是否避开同段；若也失败，下一步定位预测速度与最小有向面积具体三角、尝试在不改变隐式方程的前提下采用可行初始种子，并按接触、能量账本及旧红控验证。此为待试修复方向，不是已证明安全的处理，也无需需求方在缺少候选时立刻裁决。

N4真实round新增回程实验已经独立启动：测试在20mm/帧将两窗推入8帧，再按原路退出8帧，环境`P3_N4_RETURN_FRAMES=8`，源码`Tests/BalloonWorld2Tests/N4RealRoundStressDiagnosticTests.swift`。短编译通过、未设开关时测试SKIP；长门日志`math/n4-real-round-20mm-return-{progress,xctest}.log`仍在写，可能持续数小时，勿中断。回程模式要求16/16帧全提交；逐帧读`f4Recoveries`、`contacts`、`windowDeferrals`及终点，不能只看XCTest通过。第8帧窗窗交错的几何边界仍适用。若回程无法恢复或两窗交错阶段接触暂缓造成不可接受的穿透，提供逐帧物理图与正常窗口输入的对照后再请需求方决定2.0.0的自动让位范围；目前没有足够证据请求其裁决。

首帧账本边界现可明确交给Cursor：notes相同1/240秒主动充气按1/2/4/8/16子步，旋转不变黏性各1/1，账本残差比17.321%/6.578%/2.699%/1.182%/0.538%，旧黏性同口径17.896%/6.669%/2.717%/1.186%/0.539%。候选显著改善角动量但账本收敛几乎相同，不能用新黏性宣称LF12过门。原始`math/q82-objective-first-gas-{1,2,4,8,16}-{progress,xctest}.log`，`scripts/q82_first_gas_refinement.py`及`math/q82-objective-first-gas-refinement-summary.log`。完整24秒仍需算逐段账本行和、事件功界和停止输入动能。当前在跑的两个完整物理长门不打断。

新增可供需求方目检的Q82同帧诊断：旋转不变黏性notes真实World前120段1/1、157.525秒，顶点原始`data/q82-objective-damping-local-gas-boundary.json`；旧版`data/q82-product-scale-boundary.json`。旧新最佳拟合刚体角在0.25秒为-112.058°/+1.448°，0.5秒为+94.335°/+1.931°；去掉刚体运动后0.5秒同顶点差均方根3.904mm，数据`math/q82-objective-damping-vs-old-motion-short.log`，处理脚本`scripts/q82_motion_metrics.py`及`scripts/q82_compare_boundaries.py`。同一产品Metal离屏绘制器两版各1/1，0.5秒PNG为`screenshots/q82-notes-metal-old-damping-120.png`和`q82-notes-metal-objective-damping-120.png`；同坐标去掉刚体运动的叠图为`screenshots/q82-notes-old-vs-objective-damping-aligned-first-half-second.png`。离屏渲染根据真实边界计算逐顶点伸长、区域形状和气嘴，但压力、气量及交互字段仍是占位，图片分别独立取景，不能按像素尺寸比较，也不是App现场画面。候选明显减少整体转动，仍必须等完整LF12、真实App及其他形状，再让需求方裁决是否采用；当前不要默改默认。

当前HEAD至少`dcdbc98`，仍须接手时复核。旋转不变黏性的notes主动充气前60个物理段1/1、74.005秒，末气量及44区fill与旧黏性相同，逐三角面积残差0；末角动量从旧黏性`-1.897162e-4`降至`1.461988e-8kg·m²/s`，动能从`0.001536039`降至`0.000002161374J`。旧路径参考短门1/1、0.688秒。原始`math/q82-objective-damping-local-gas-60-{progress,xctest}.log`及`math/q82-objective-damping-default-reference-short.log`。首次同名气体测试因把资产目录错指到主工作树，0.246秒报缺`notes.balloonmesh`；重跑复用了同名XCTest日志，首次失败原始文件已被覆盖，仅保留本记录，不能算物理失败。已用实际颈部链工作树资产路径重跑并通过。

已从当前源码启动notes候选完整24秒真实充放气长门，独立scratch`/private/tmp/balloon-q82-objective-cycle-20260928`，环境`P3LF_Q82_CYCLE_OBJECTIVE_DAMPING=1`，原始`math/q82-notes-objective-full-cycle-{progress,xctest}.log`。不打断。待`Q82_CYCLE_END`及XCTest终点后按Q82证据中的LF12行和、材料事件功、停止输入动能、逐三角偏移核算。旧黏性失败复跑`math/q82-notes-failure-replay-{progress,xctest}.log`也仍独立进行；它的旧二进制不含新的`localFillDetail`分阶段原因。上述长门未完前，不能让Cursor凭60段读数启用候选，更不能把Q82或N4自动入口改成产品默认。若新候选完成且仍超过正式门或画面异常，请按下方裁决列表准备同帧截图、失败行、预计重设计工作量，再向需求方询问是否调整2.0.0发行范围。

接手先读本文件此行及当前`git log -1`、`git status`，下文「仍在跑」是历史时间点。已完成：N4真实round双窗20mm/帧×8帧长门1/1、6817.281秒，8帧均提交；第8帧Q79重试1、F2冻结岛1、F3窗口暂缓2、F4恢复0、有界提交0、接触列表空。第8帧两扇窗口自身交错35.477507mm，因此不可宣称正常桌面或球皮不穿透验收；原始`math/n4-real-round-20mm-{progress,xctest}.log`。Q82精确日程加修正释放预测器的纯分配24秒长门1/1、1011.143秒，终点气量`1.529282e-5mol`、累计释放`0.009553108J`、分配耗散`0.018812199J`、传输耗散`0.003434731J`，均有限；它不含真实网格与材料功，日志`math/q82-allocator-cycle-exact-projection-{progress,xctest}.log`。这两组完整日志现可提交留档。

Q82旋转不变材料黏性候选新增证据：直接三角数学门1/1、0.001秒；notes瘪态无进气60段1/1、47.447秒，末角动量`1.282680e-9kg·m²/s`、动能`1.234055e-10J`，旧黏性分别为`3.547736e-6`、`1.279690e-6J`，约降低2766和10370倍。首段结果见下文，60段原始`math/q82-objective-damping-local-no-input-60-short.log`，数学门`math/q82-objective-damping-rotation-invariance-short.log`。主动充气60段正在跑，完整充放气、LF12、真实画面仍待验。此候选只由显式参数启用，不能自行改成产品默认。若后续完整证据仍显示候选可用，请向需求方提供旧新同条件真实画面、性能和账本对照，再请其裁决是否替换Q82实验黏性；若仍未通过LF12，发行范围的最终裁决见本文件「需求方返回后可能需要的最终裁决」。

Q82材料黏性的新实验候选已实现但仍只供显式比较：notes人工瘪态无进气首步，旧黏性角动量`2.600165e-7kg·m²/s`，直接关闭黏性降至`3.980e-13`却把动能提高约22倍；改用精确Green应变变化的旋转不变黏性后角动量`-3.598e-14`，动能`5.679e-6J`且耗散与旧值同量级。新候选通过首步1/1，默认Q82和普通World未改。60段无进气与三角行旋转不变性短门仍在跑或待验，完整充放气、账本、逐三角面积与产品画面均未验。源码在`Kernel.swift`、`WorldLocalFill.swift`，测试开关`P3LF_Q82_TORQUE_OBJECTIVE_DAMPING=1`仅用于`testQ82NotesAtProductPhysicalScaleWhenRequested`，原始日志和推导见`Q82-TRANSPORT-TIME-SCALING.md`。如果后续候选各门明显更好，仍须把「是否替换默认Q82实验黏性」作为需求方最终裁决项，给出真实画面、旧新读数及其对1.x手感的影响；不能现在凭首步自行启用。

LF12真实物理长门的下一次运行已补逐段账本行和：每段用已提交前后动能、储能、耗散与输入的绝对值累加`cumulativeRowMagnitude`，并记录`cumulativeLedgerResidual`、分配耗散与释放、`eventAllowance=ΣallocationDissipation+0.05·ΣrowMagnitude`和`eventExcess=|ΣlocalFillEventWork|-eventAllowance`。每段释放/耗散若不有限或小于-1e-12会立即记失败。该改动在`WorldLocalFillIntegrationTests.swift`，独立短编译仍在跑，当前真实World失败复跑由旧测试二进制执行，读不到新行和。正式LF12还要求notes/bunny的1、2、4、8、16子步以及停止输入动能对照；即使新行和数值合格，也不可单靠一次测试宣布LF12通过。

已启动当前源码的精确气体日程纯分配24秒复验，独立日志`math/q82-allocator-cycle-exact-projection-{progress,xctest}.log`，执行会持续约17分钟；只用于核对完整循环的分配释放是否有限且非负，不含真实物理网格。勿提交尚在写的两份日志，等`Q82_ALLOC_CYCLE_END`及XCTest退出码再读。World局部充盈失败阶段诊断源码已通过定向编译及原有等价门1/1、0.896秒，原始`math/q82-failure-stage-diagnostic-escalated-short.log`。前两次沙盒构建只因SwiftPM缓存与`sandbox-exec`权限失败，留`math/q82-failure-stage-diagnostic-{short,retry-short}.log`，不是源码失败。已运行的World物理失败复跑使用旧二进制，不会包含新字段；若仍只给`localFillFailed`，下一轮复现才可得到具体阶段。当前本地源码修改待本地提交。

精确气体日程纯分配24秒长门现已完成，`math/q82-allocator-cycle-exact-{progress,xctest}.log`的XCTest1/1、1049.701秒。它与首次真实World长门已提交的充气10秒、静置2秒、放气9秒共21行气量及44区fill逐位一致，对照输出`math/q82-allocator-exact-vs-world-21s.log`。终点气量1.5292815636e-5mol、累计分配耗散0.018812199J、传输耗散0.003434731J。`allocationRelease=NaN`来自修正前编译的二进制，不能算当前源码LF12失败；纯分配也没有真实物理网格、材料事件功或最后World物理段。真实World第2359段失败原因复跑未结束。已给未来World失败记录加`localFillDetail`具体阶段（区域分配、三角面积、材料参考或材料功），短门待编译结束；当前复跑二进制早于此修改，只会给总失败原因。当前本地HEAD须重新读，源码诊断修改仍可能未提交。

新精确气体日程纯分配回放已核对到放气第3秒：充气10秒、静置2秒、放气3秒共15个整秒行，气量和44个区域fill与首次真实World运行逐位一致（最大差均0）。这确认旧线性版静置首秒的分叉来自诊断输入日程。对照命令见`scripts/q82_compare_allocator_world.py`，新长门日志`math/q82-allocator-cycle-exact-progress.log`仍在写；该长门使用释放预测器修正前的二进制，放气释放栏已有`NaN`，不得拿它宣布LF12释放门失败或通过。真实World失败原因复跑和N4真实round第7至8帧仍在跑。当前本地HEAD至少为`67ed152`，接手时重新读`git log -1`。

旧线性近似纯分配24秒测试已完成，`math/q82-allocator-cycle-{progress,xctest}.log`的XCTest1/1、1034.367秒，但它从静置首秒与World分叉，且累计`allocationRelease=NaN`；累计耗散0.018812468J与传输耗散0.003434671J只能描述旧近似输入，不能当LF12正式读数。为修这个独立的诊断缺口，`P3LocalFill.swift`已把只读释放预测器改成保总面积的盒投影；原放气尾段240/240分配步骤上释放和耗散逐段有限且≥-1e-12，短门1/1、86.413秒，原始`math/q82-vent-tail-release-projection-short.log`。物理分配不变。精确气体日程纯分配长门仍在跑，且编译于这次释放预测器修正之前；它的释放栏可能仍为`NaN`，先核对区域轨迹和耗散，后续如需完整释放累计再用新源码重跑，不要把旧二进制结果当修复后结果。

Q82纯分配完整循环诊断已独立后台运行，日志`phase3-product-integration-2026-09-27/math/q82-allocator-cycle-{progress,xctest}.log`，显式测试`WorldLocalFillIntegrationTests/testQ82AllocatorCycleLedgerWhenRequested`。它逐秒累计LF12所需的分配耗散、释放及传输耗散，并用同notes资产和95%单段移除上限；完成后先与原World长门各秒区域fill及气量对照。它没有真实物理顶点与材料参考事件功，不可单独当LF12证书。若额度耗尽，勿中断，等`Q82_ALLOC_CYCLE_END`及XCTest退出码后再汇总；详情见`Q82-TRANSPORT-TIME-SCALING.md`。

对照脚本`scripts/q82_compare_allocator_world.py`及首份输出`math/q82-allocator-vs-world-prefix.log`现核对到充气第2秒，区域fill最大差3.319567e-14、气量差1.720846e-15mol。随着纯分配长门推进，可用同脚本重算全部共有整秒行；若某阶段开始分叉，先查该阶段气量命令和源模式，不要直接拿纯分配耗散替代World诊断。

现已发现首轮线性气量诊断在充气10秒内吻合，但首个静置秒区域fill差1.464217e-5，容差1e-8的脚本退出1；该诊断的静置和放气耗散不得用于LF12。可能因World浮点时间积分在10秒边界留极小输入，尚待新轨迹验证。测试源码已改用`GasRateChannel`及`WorldGasPieceInput.make`，但旧已编译测试仍在写`math/q82-allocator-cycle-{progress,xctest}.log`，不要中断；它结束后保留原始日志并标成线性近似，再用当前源码另跑新日志并核对。失败对照输出`math/q82-allocator-vs-world-latest.log`，详情见Q82证据文档。

新气体日程版已编译并在独立scratch启动，正在写`math/q82-allocator-cycle-exact-{progress,xctest}.log`；旧线性近似版同时继续原日志。`math/q82-allocator-cycle-exact-compile-short.log`只证明编译成功，测试因没有显式环境变量而跳过，不能当长门通过。两版都要等各自结束行及XCTest退出码，不要互相覆盖日志；优先比较新版本与World静置首秒是否消除了1.464217e-5差异。

N4真实round双窗20mm档第5帧已经提交，首次触发F1额外拆段2次，6个段提交、5次总拆分、两窗接触；同帧Q79/F2/F3/F4与有界提交仍0。完整8帧结果继续写`math/n4-real-round-20mm-{progress,xctest}.log`，勿中断；第7至8帧两窗将从仅4.522493mm内缘间距走到自身交错35.477507mm，不能把这个压力夹具自动等同普通窗口工况。若后续帧失败，先读失败帧和场景快照原子性断言；若提交，仍要核对是否走F2/F3/F4以及有无球皮穿透，不能只看XCTest通过。

Q82材料功对精确0mol终点原有严格正气量守卫，现改非负，直接函数短门1/1且气体功/事件功有限。普通`toEmpty`每段95%移除上限不会从正气量有限步恰好到0，这只是函数边界覆盖，不能解释原放气第2359段提前失败，也没有证明完整World或空腔后重新充气。`Q82-TRANSPORT-TIME-SCALING.md`记录成功短门与两次失败夹具的原始日志。N4双窗20mm/帧×8帧的输入几何已用`scripts/n4_gap_schedule.py`逐帧复算：第7帧窗口内缘间距4.522493mm，第8帧两窗自身交错35.477507mm。后者是极端压力夹具，不可直接当作正常桌面验收，正在运行的`math/n4-real-round-20mm-{progress,xctest}.log`才是物理提交证据。

需求方离席时尚无证据支持新增最终裁决。若Q82完整循环修复后仍因事件功界、逐三角偏移或可见形态不合格，应按下方「需求方返回后可能需要的最终裁决」提供失败项、图和工作量，询问是否延后2.0.0或明确改变发布范围；不可替需求方放宽Q63/LF12。若N4在第8帧窗口互相交错时失败，应先区分「两扇外部窗口本身相交」与「球皮不穿透」的产品合同，再给需求方可复现帧与候选处理方式，不能把极端夹具失败直接当作普通窗口失败，也不能静默忽略。接手前复核当前HEAD和两项长测试终点，旧提示词中的基点已过时。

## 2026-09-28凌晨实时补充

Q82分配账本已补只读World诊断：局部实验且账本开启时记录分配耗散、释放、传输耗散；不把它们重复加到物理耗散。无进气首段与直接分配器相同，主动充气前60段累计材料事件功0.034393935J、传输耗散0.000364305J，旧分配耗散及释放0。不能据该短段判断LF12完整循环净事件界，完整长门需先解决尾段失败。源码`Sources/BalloonWorld2/World.swift`及短日志、边界见`Q82-TRANSPORT-TIME-SCALING.md`。

Q82另有已定位的末点数值边界：纯分配回放从放气第9秒状态走到精确0mol时，材料三角最小面积仅比气体目标大1.283695e-16m²，旧严格括号误判。`WorldLocalFill.swift`已加每侧1e-12相对浮点容差，回放末点通过且三角相对面积残差2.82607e-14，远低于下界的目标仍需拒绝。这个修复只针对末点，原完整World在更早第2359段失败仍在独立后台重跑查原因。重跑构建于末点修复之前，其失败原因仍能复现首轮。相关日志及假设见`Q82-TRANSPORT-TIME-SCALING.md`。

优先处理的新事实：Q82完整notes循环首跑失败。10秒充气和2秒静置全提交，10秒放气到第2359段未提交，末2秒静置未开始；XCTest1项失败、6693.227秒。前缀逐三角偏移最高0.066035，超过0.025临时警戒；多个整秒窗口账本比超过5%，但不是LF12完整循环正式判定。原测试没有记录失败原因，现已补原因、已提交气量、区域范围并用独立scratch后台重跑，日志`phase3-product-integration-2026-09-27/math/q82-notes-failure-replay-{progress,xctest}.log`。不得中断；如最后也失败，直接读`Q82_CYCLE_FAILED ... reason=...`，按原因缩小修复范围。若要复现，夹具是`WorldLocalFillIntegrationTests/testQ82ExternalFullCycleWhenRequested`，环境`P3LF_Q82_FULL_CYCLE=1 P3LF_Q82_CYCLE_SHAPE=notes P3LF_Q82_CYCLE_SUBSTEPS=1 P3LF_NECK_ASSETS=.../neck-chain-7shapes-2026-09-26/assets`，每次可能超过1.5小时，避免无目标重跑。原始首跑、前缀汇总、纯分配尾段排查在`Q82-TRANSPORT-TIME-SCALING.md`，Q82仍默认关闭。若Cursor接手时重跑正在进行，先让它跑完再读结果；无需为模型等待而占用会话。

主动充气首帧也已做相同物理时长的1/2/4/8/16子步对照，局部和普通各五组、全部短门通过且末气量相同。局部角动量从-1.171065e-6降至-2.400505e-8kg·m²/s，普通从-2.115346e-8降至-7.415291e-10；两路单步账本残差比均超过5%，局部17.896%、普通18.902%，细分后均下降。材料参考事件功只在局部路径，首帧区域fill迅速变得非均匀。原始`math/q82-first-gas-*.log`、`scripts/q82_first_gas_refinement.py`、汇总及边界已写入`Q82-TRANSPORT-TIME-SCALING.md`。这个共同数值误差不能直接归罪于Q82，亦不意味着LF12完整循环通过。

补充边界：Q22产品默认出生在标准fill0.5。直接按该状态构造notes后，局部与普通材料无进气第一段一致，局部`.rest`分配命中KKT快速检查、事件功0，短门各1/1。因此人工全域fill0.05瘪态的首段自发重分配不可直接称为产品出生缺陷。仍需等真实充放气循环回到瘪态后的区域历史；若那时无进气自发大幅变化，才讨论出生或放气后的模型处理。原始`math/q82-standard-no-input-{local,ordinary}-{progress,xctest}.log`。

最新无进气首帧细分证据：同一1/240秒按1、2、4、8、16子步计算，区域终点最大fill约0.5006持续存在，角动量从2.600165e-7降至5.114926e-9kg·m²/s，账本残差比从18.347%逐档降至0.586%。这是材料参考重分配与离散误差的区分证据，不是LF12完整循环合格。五组各1/1，原始`math/q82-no-input-ledger-{1,2,4,8,16}-{progress,xctest}.log`、处理脚本和汇总均在产品集成证据目录。Q82是否改变出生时初始区域状态仍待完整循环与可见形态对照，不能凭本短帧裁决。

当前本地高难分支在继续，接手须先核对HEAD与未提交状态。Q82新发现：notes瘪态、无进气无重力的第一物理步，局部区域fill从全域0.05重新分到0.025895至0.500081，材料参考事件功及账本输入0.002668639J，储能从2.385147e-6J升至0.002789135J，产生动能和角动量；普通均匀材料路径无此输入。直接`.rest`分配的区域fill与World提交一致，原始`math/q82-initial-{local-no-input,ordinary-no-input,rest-alloc}-{progress,xctest}.log`及`Q82-TRANSPORT-TIME-SCALING.md`。因此先前「无进气」不能解释成没有输入功；需要核查初始区域状态、第一段材料参考突变和事件功账本，不要直接放宽LF12或默认启用Q82。完整充放气循环仍在写`math/q82-notes-full-cycle-{progress,xctest}.log`；用`scripts/q82_cycle_summary.py`待`Q82_CYCLE_END`后汇总，绝不能把XCTest成功当作正式LF12证书。进行中测试的日志未全部提交，不要清理工作树。

N4真实round双窗12mm/帧×8帧现已全部提交，1/1、1996.354秒，但仅普通拆段，额外F1、Q79重试、F2冻结、F3暂缓、F4恢复及有界提交均为0。20mm/帧×8帧正在后台，日志`math/n4-real-round-20mm-{progress,xctest}.log`；当前第2帧已提交，继续按`N4_REAL`逐帧结果判断。不要中断测试。12mm日志与文档尚待本地提交。

## 2026-09-27 23:50新加坡时间实时补充

本文件下文20:17的`c9f8910`是历史基点。当前高难集成分支为`codex/v2-c2-g-integration-2026-09-27`，已包含`37d322a`及后续检查点；接手前必须重新读`git log -1`及`git status`，不得从旧基点重做。`docs/handoff/cursor-contingency-2026-09-27.md`原有未提交修改只把全量红控耗时补为「每次8+小时」，本次补充保留该修改。项目状态以`PROJECT_STATUS.md`文首和`phase3-product-integration-2026-09-27/Q82-TRANSPORT-TIME-SCALING.md`为准。此处是进行中的移交快照，不表示需求方现在已交给Cursor。

Q82最新事实：需求方决策307保留材料平滑ω宽0.5继续物理与画面验证，0.2只作诊断，不放宽临时偏移警戒值或LF3/LF12门。notes局部与普通均匀材料充气前半秒均各120段提交；普通路径也有大幅整体运动，局部与普通各自去掉最佳拟合刚体运动后的外环均方根差为19.301/18.314mm。离屏Metal首版在本机1/1通过并产生3张轮廓诊断PNG；Luna在`37d322a`按产品几何读回方式补逐顶点伸长与区域形状后，本机短门也1/1通过，输出新三帧，但气体与交互字段仍为占位值，不能称完整产品快照。无进气同起点半秒对照已完成：普通路径外环基本静止（第120段拟合角0.000437°、平均位置变化0.000184mm），局部参考路径仍有拟合角-20.419°、外环平均位置变化8.453mm；前60段局部角动量3.547736e-6kg·m²/s、普通-9.131087e-11kg·m²/s。两条充气路径前60段气量相同，局部角动量-1.897162e-4kg·m²/s、普通-1.616809e-4kg·m²/s，说明大幅转动也在共有的充气路径中，不能只归因Q82。四路质量质心与线动量均保持；具体产生角动量的数值项尚未定位，不能把外环拟合角直接当物理角动量。数据、脚本、日志、图和未验边界都在`phase3-product-integration-2026-09-27/Q82-TRANSPORT-TIME-SCALING.md`。完整循环继续后台运行；Q82默认关闭。

Q82完整notes循环仍在后台跑，增量日志`phase3-product-integration-2026-09-27/math/q82-notes-full-cycle-progress.log`，XCTest日志同目录`q82-notes-full-cycle-xctest.log`。截至本补充，10秒充气和2秒静置已提交，10秒放气已到第5秒；不得中断，先等`Q82_CYCLE_END`及XCTest退出码，再按`Q82-TRANSPORT-TIME-SCALING.md`核算每秒偏移、完整事件功、5%账本和停止输入动能，随后补bunny与子步细分。Q82默认入口继续关闭。

N4真实round移动双窗每窗6mm/帧×16帧已全部提交，但只发生普通拆段，未触发Q79/F2/F3/F4。12mm/帧×8帧后台运行中，增量及XCTest日志为`phase3-product-integration-2026-09-27/math/n4-real-round-12mm-{progress,xctest}.log`，截至本补充第7帧提交，特殊分支计数仍全0；不得中断。读到`N4_REAL_END`后若仍无特殊分支，下一档可用测试`Tests/BalloonWorld2Tests/N4RealRoundStressDiagnosticTests.swift`的显式环境参数`P3_N4_STEP_MM=20 P3_N4_FRAMES=8`试探几何不可行区；该测试可能耗时很长，应后台独立scratch运行并逐帧留日志，不把XCTest通过等同于失败链触发。

当前尚有长测试写入的未追踪日志和本地主线测试改动。接手时不应删除或重置。短门、README、项目状态和本文件每出现稳定结论即显式路径本地提交，不push；任何仍在跑的测试按增量日志和XCTest结尾判断，测试自身不用耗费模型上下文等待。

## 需求方返回后可能需要的最终裁决

目前没有应跳过证据直接请需求方裁定的参数。Q82完整循环及真实材质画面出齐后，若ω宽0.5仍超出0.025研发警戒值或LF12正式门，给需求方同帧图、逐秒最大偏移、账本失败项与修复工作量，再问是继续重设计以过原门，还是在2.0.0采用已目检形态并明确列未达标项；不能从决策307推定「超限已接受」。若N4真实round强压缩连续试验仍未触发失败链，或触发后无法有限提交，先给可复现窗口速度、最终夹缝、失败原因和未穿透/能量证据，再请需求方决定2.0.0是否以默认关闭或限制工况交付。G连接参数0.9、1mm、0.9只是暂用试验值，真实App画面与受载轨迹出来后如要定产品默认，再给需求方对照帧及读数作最终裁决。notes与treble肩部重设计按已决定的延后顺序处理，无须现在重问已接受的两张图。所有新裁决应写入`docs/requirements-open-questions.md`或`docs/development-guide.md`并同步项目状态。

Q82新增可能需需求方裁决的产品边界：如果确认第一无进气段的`.rest`区域重分配虽按账本记功，但造成不可接受的出生自发转动，可比较「出生时先形成平衡区域状态并相应初始化材料参考」与「延后无进气时的区域重分配到首次主动充气」两路。前者可能改变瘪态初始外形，后者可能把突变推迟到充气首段。先用同条件物理轨迹、账本和可见帧查明，再向需求方给可选结果；现在不要要求其在缺证据时选择。

若第2359段原因查明并合理修复后，notes/bunny完整LF12仍无法在2.0.0窗口内通过，则必须把发行范围交需求方最终裁决。候选一是继续修复后再发2.0.0，保持Q63「单腔局部充盈」的既定要求；候选二是明确以Q82默认关闭的均匀充盈发布2.0.0，并在发行状态写出notes等形状局部鼓起顺序不达标、后续版本修复。候选二改变核心需求，不能由Cursor或编排者默选。提问前应先提供失败原因、可复现帧、仍通过的门、预计修复工作量和可见对照；若尚有可行修复路线，先继续推进。

本文件是2026-09-27 20:17新加坡时间的预备快照。需求方尚未决定启动整体转交。真正启动前，先核对项目根目录当前分支、HEAD、工作树状态、`PROJECT_STATUS.md`顶部及仍在运行的agent，再更新下面的基点与任务边界。不能把草稿中任何「待验」当成已验收。

## 可复制的启动提示词

你接手`~/Documents/Dev/BalloonSpace`的BalloonSpace 2.x（Swift Package，macOS14+）高难物理行为、产品循环及余项编排。先读`CLAUDE.md`、`PROJECT_STATUS.md`顶部、`docs/handoff/claude-v2-progress-2026-09-23.md`顶部、`docs/handoff/claude-v2-next-stage-2026-09-23.md`、`docs/development-guide.md`§2和§3及末尾决策、`docs/requirements-open-questions.md`的Q78至Q83、`docs/v2-vs-v1-differences.md`，再读对应证据README。需求方新指令与文件内历史计划冲突时，以新指令为准。

开始时的参考基点为`codex/v2-c2-g-integration-2026-09-27`的`c9f8910`，`main`为`25db25b`，两者不同。不要把旧`main`当作最新集成状态；用`git status`、`git log`、`git worktree list`复核，创建自己的独立工作树和`codex/`分支。只本地提交，暂存时用显式路径，不push，不覆盖其他agent的工作树和未提交修改。删除文件须移动到项目内`__deprecated`。全部决定与最新状态登记到Markdown，原始数据、命令和脚本留在`data`。不检查其他进程。

优先完成高难任务。第一项是Q82局部充盈：当前显式World路径已有真实notes从瘪态到标准气量的2400段提交、颈部链七形状首段登记及有限账本、局部材料参考和输入功账本，但产品默认关闭。决策305允许以平滑逐三角参考继续验证，最大偏移0.025仅是研发警戒值，原LF3逐顶点0.02正式门仍保留。账本修正后，同一静置起点、同一1/240秒斜坡帧的1/2/4/8/16子步残差比例为31.58%/7.78%/1.35%/0.62%/0.94%；8到16子步残差未严格下降，LF12尚未通过。完整notes和bunny充放气、2秒静置、事件功、停止输入动能、真实物理网格局部次序及产品画面仍待验。证据从`data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/Q82-GATE-PREP.md`和`Q82-LOCAL-LEDGER.md`开始。若需重新设计和反复试错，纳入本次整体Cursor工作，不单独拆任务；长测试应后台运行或把一行可复现bash交需求方按既有规则执行。

第二项是N4自动让位的真实动态闭环：Q79选对、F1有界拆段、F2逐岛冻结、Q83 F3提前一段暂缓、F4重建、局部账本和显式`automaticSeedDeferralEnabled`入口已有短门，默认关闭。App另有`--world2-authoritative-backend --world2-experimental-seed-deferral`双参数实验入口，初建与混气存档恢复短门通过，真实画面未验。真实round移动窗口12帧单窗、16帧双窗均提交，但未触发所需的F1/F2/F3/F4完整链；2.5mm强压缩16帧耗时77.226秒，远非实时。找出真实球持续受载时的触发条件、能量与不穿透证据，不可用薄条夹具代替真实round产品验收。证据在上述产品集成README的「N4真实round动态窗口短门」及其F1至F4段落。

第三项是C2/G连接与性能：帽区定义已由需求方定为气嘴结口三角不能进入球身或颈部；G连接力学、稳定窗口ID、存档、珠子快照和显式App实验入口已有实现。决策306允许真实App画面验证暂用橡皮筋阻尼比0.9、激活长度1mm、贴住阻尼比0.9，仍非2.0.0正式默认。真实round参数对照在产品集成README的「G参数首轮/第二轮真实round对照」；真实App画面、氦球贴住转动、屏幕重映射和释放重建未验。交互启动参数白名单已修，但本机沙盒直接带参数执行dev包仍退出1；默认界面实例不带参数，不能当成2.x画面证据。多球多窗性能仍高于实时预算；不要把离屏短门视作产品手感。`--world2-authoritative-backend --world2-experimental-connections`只作实验。

第四项是2.x产品权威循环：App已有显式权威开关，可在候选成功时使用同一提交的完整`WorldSnapshot`和2.x存档；首次发布后失败会停住以免混用1.x状态。当前正常入口仍是1.x。把缺失的产品命令、设置、启动存档、Q71逐球颈部柔软度、真实显示器与窗口、保存/恢复、渲染和性能逐项闭环。2.0.0必须保留一球混合多种气体，气体与液体共存属于后续版本；2.0.0不提供液体水内容物。2.x全局柔软度设置接线已合入当前分支`c9f8910`，仅通过短门；旧单球探针仍明确拒绝非50设置，真实App和全形状手感未验，不要重复实施这段接线。

肩部重设计延后：需求方已目检接受notes与treble方案E当前两张产品失败帧，但原很软档凸性门仍失败，不能把目检接受写成门通过。原门再尝试一轮排在高难物理及2.x产品循环之后；若再次无法通过，2.0.0可采用已接受形态并明确标注未达标，后续版本再修。证据在`data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/README.md`和外部文档工作树提交`a688866`。不要混用treble加高25mm候选与已接受的产品图。

每完成一项先跑受影响的短门、保留失败原始日志与修复对照，做本地显式路径检查点提交，更新`PROJECT_STATUS.md`顶部、进展记录及必要决策号。几个批次集成后再安排一次全量红控（每次8+小时，成本极高），不为每个小批次重跑长套件；同一提交上的判定、墙钟及来源要分开写。现有外部红控加速分支只证明固定`488bad3`上316项判定与旧日志一致，尚未证明耗时减半或当前342项等价。遇到真实要求矛盾或参数裁决，给需求方具体候选、读数和影响后提问；需求方允许在合理情况下接受未完全达标方案，但不得默改正式门禁。

汇报时给出分支、commit、改动文件、短门与原始日志、未覆盖范围、下一步一行命令。无论额度如何，不丢弃进行中状态，不push。完成高难事项后本地提交并核对项目文件夹最新状态，写下一份可复制的接手提示词；按需求方届时安排继续或暂停。
