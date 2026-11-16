# 2026-11-07 Mac安全收束、算法精确迁云

[源码/依赖/输入/失败交接](data/investigations/native-2d-continuation-20261105/same-layer-contact-r34/MAC-TO-CLOUD-HANDOFF.json)、[13个新自有组结束](data/investigations/native-2d-continuation-20261105/same-layer-contact-r34/MAC-SAFE-STOP.json)与[C46云包实收](data/investigations/native-2d-continuation-20261105/same-layer-contact-r34/C46-CLOUD-PACKET.json)为当前入口。R42–R44候选未合流，生产R33/R31保持。用户只留Mac专属工作，当前无此待执行步骤；先适当提交并核验全部云端实收，再完整空间清理，不自动push。

# 2026-11-07 唯一产品主线的当前接续入口

[R35–R42同层恢复实际反证、零步门对照和恢复](data/investigations/native-2d-continuation-20261105/same-layer-contact-r34/CONTINUATION-REVIEW.md)是最新入口；R42接受32步后拒绝且未清重叠，无产品合流。源码精确组合只证明C40上下文可恢复，未做组合构建。最新本机≤1，C46失败线已交接idle；[调度/低气量来源](data/investigations/native-2d-continuation-20261105/same-layer-contact-r34/SINGLE-OWNER-COORDINATION.json)与[本轮closeout](data/investigations/native-2d-continuation-20261105/same-layer-contact-r34/CONTINUATION-CLOSEOUT.json)给出进程、保全和剩余门。下方旧阶段保留溯源。

# 2026-11-06 R34真实同层恢复缺陷与C40当前交接

[R34原生反证、失败候选、冻结系统诊断及恢复](data/investigations/native-2d-continuation-20261105/same-layer-contact-r34/README.md)是当前同层接触入口；尚无产品修复，R33/R31保持。[C40准确源/只读CAS](data/investigations/native-2d-continuation-20261105/r33-c37-integration-review/current-c40/CAS.json)取代下面历史C38目标，仍待兼容性和App验收。

# 2026-11-06 R33与最新低气量合流审查

[R33/C37/C38依赖、回归保留与恢复](data/investigations/native-2d-continuation-20261105/r33-c37-integration-review/README.md)：当前目标为C38 owner九文件增量，R31 guard和R33 profile保留；产品未修改，自动不保全源码的结果已拒用。

# 2026-11-06 R33前窗输入保护

[R33源码、旧反例/新有限验证、App构建与精确恢复](data/investigations/native-2d-continuation-20261105/foreground-pointer-windows-r33/README.md)是当前普通前窗点击保护入口；R31 Core/签名基底保留，无UI或低气量合流。

# 2026-11-06 当前交接增量

[原PROBE A/B/C身份复用、C正常退出及两条已结束补充线接收](data/investigations/native-2d-continuation-20261105/approved-probe-reuse-20261106/README.md)包含当前≤2调度时序、来源原文、有限性能/归还结论、数据结算与恢复入口。产品候选仍R31，未增加App/Core构建或上屏验收。

## 2026-11-06 R28 Dock抢点击：用户真实复测单场景通过，测试App已退出

[R28表面输入归属](data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/README.md)修复普通/后层命中时误开启空前层透明窗口：新点击只交给对应表面，后层由普通表面代理；已开始手势续接与渲染层级不变。只改LayerManager和相关回归测试，R27回调接线保留；其他120App、175Core与C25/C26不变。9项源绑定控制、修改的XCTest文件类型检查（官方Swift overlay路径纠正后）、完整AppRelease77.132s和严格签名通过。新包a32b9ad4，仍标1.5.16/build42但须以dock-surface-r28文件名/哈希识别。

用户在精确R27上实测ChatGPT Dock图标仍被气球截获、可拖球，无球TextEdit对照可激活；该失败没有被纯测试覆盖。R28精确运行61d5d07e启动后，按同一ChatGPT目标、另一App前台、松键关菜单步骤，用户直接确认“本次已成功”。这是一次真实手动点击回执，不是独立Dock事件计数或全部Dock模式/FPS验收。[用户原文和版本绑定](data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/real-dock-manual-gate/RESULT.json)完整保留。R27、R28各自测试实例已正常Quit，端点消失、数据根lease空闲；没有退出后AX复启、没有重复被拒socket/Dock读取、没有关闭用户应用。

## 2026-11-06 R27 原生Dock点击区域接线修复；上屏Dock回执仍阻断

[Dock R27](data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md)修复已确认的原生入口缺口：原生启动提前return，未安装只在旧路径中的onDockRegionsUpdate；新增主队列、当前Runtime身份保护，并经原有暂停绘制守卫刷新命中。只改AppDelegate和Runtime，其他119App与175Core输入、物理Dock过滤、C25/C26均不变。7项源绑定控制通过，完整AppRelease248.881s/严格签名通过，新包可执行47de90be，尚未启动；当前源码Runtime40036443，旧R24d0c672包保留。不是用户Dock缺陷的整体验收。

[本轮真实R24上屏](data/investigations/native-2d-continuation-20261105/retreat-return-r24/app-validation-20261106/README.md)已完成精确1.5.16/build42启动、设置窗口暂停/恢复反馈及普通存档World前进观察；已退避Hearts见于存档，但无同步Dock点击回执。metrics socket连接errno1拒绝；自有data测试页被URL策略拒绝且未绕过；CUA读取Dock超时-10005，未取得图标、未发Dock点击，旧Finder全桌面截图未重试。按用户最新要求，两次本轮R24实例（含退出核对引发的复启）均已正常Quit，两端点消失、数据根独占lease空闲；CLI/构建进程组已结束，无PID枚举冒充退出。未关闭用户应用；新R27不运行。默认层真实归还、Dock点击落到系统目标和连续呈现仍是具体开放门。

## 2026-11-06 C23 实际进展与独立事务回归

[最新C23安全候选](data/investigations/native-2d-continuation-20261105/c10-review-r13/pressure-wall-c20-review/c22-design-review/c23-safe-continuation/README.md)完整Core单线程构建PASS（372.038s），实际捕获链旧/新对照两场景：原753d漏还全部9个新增字段，8876逐字节恢复全部；完整存档CP两臂均0差异，说明只比CP不足。准备了针对当前算术3b297的4728B三文件安全增量，正反字节核验通过，未改owner或生产。真实拒绝→同World回滚、压力模式zero-time与自然二次提交路径仍未触达，不能把对象控制当物理验收。

挤压owner已从额度中断恢复，算术3b297实际World接受至50，attempt51停于16prefix认证未决，非已证交叉；旧48态仅35逐位同，34起保留微差，保持/释放尚未到达。该线程负责实际物理接续，本线程取消重复47–359运行，保留独立事务成果。生产仍R24且175输入metadata与Git索引保持，未App/UI/上屏；按用户要求在自然节点收敛本机并行。新25.17MB字段/CP冷数据已验证xz9 carrier完整独立恢复后只退役自己的可恢复原件；其余活跃输入及原恢复依据保护。

## 2026-11-06 C23 事务缺口：已备最小补丁，Metal primitive 未进入GPU

[C23回滚/单次提交补丁](data/investigations/native-2d-continuation-20261105/c10-review-r13/pressure-wall-c20-review/c22-design-review/transaction-next/snapshot-and-once/README.md)已按精确活动三前像准备：8个Soft值字段和1个Region压力模式flag成对快照；第二次联合提交fail-closed以免覆盖首路径证书。实际逆R25→R24→活动前像→补丁的字节恢复全hash匹配，未写owner或生产，未编C23 Core/跑World，尚不算事务运行验证。活动C23仍有成功后模式/zero-time、真实恢复与target残差区分等门，需owner在首World前审定。

[Metal最小CLI](data/investigations/native-2d-continuation-20261105/render-buffer-lifetime-review/metal-primitive/README.md)编译PASS、一次执行exit1，在device或queue联合guard返回不可用；0command buffer/0场景/0读值，stderr空，不能认定权限拒绝，未重试、无App/UI。生产仍R24，用户修改及索引保持。新source/evidence已归题，新增缓存停止并释放当前使用权；R25仅4源+delta作为新补丁精确恢复依赖，不保整个旧缓存。

## 2026-11-06 C23 联合材料接续：独立执行与共线叶组件

[C23 接线交接](data/investigations/native-2d-continuation-20261105/c10-review-r13/pressure-wall-c20-review/c22-design-review/C23-INTEGRATION-HANDOFF.md)：挤压owner在独立R24基底接线，本线程保持唯一产品写者，未另起竞争完整求解器。实际编译执行其纯片段，11项有理数算子对照通过；新共线最大交叠叶组件10项原生/独立Fraction一致；新增相邻/标量/c0面积组件另有8项有限检查。固定轴弱分离不能单独保证交叠不加深，叶代码只补这一项，仍须同一实际方向、边存活、接触身份和事务认证。全Core/首World由原owner待执行，0产品源码改动/0新World/0App，空气转移与跳动未闭合，生产仍R24。

## 2026-11-06 挤压候选反证与 C22 纯值接续

- [R25隔离墙端点与真实失败](data/investigations/native-2d-continuation-20261105/wall-representability-r25/README.md)：Core/宿主通过，Bunny107正帧后仍拒绝，保全raw/源/patch；未合流。
- [C22容量/材料/连续认证评审与Pmem′纯值](data/investigations/native-2d-continuation-20261105/c10-review-r13/pressure-wall-c20-review/c22-design-review/README.md)：四代表，无新Core/World/产品改动。
- [最小缓存owner释放](data/investigations/native-2d-continuation-20261105/cache-dependency-review-20261106/OWNER-RELEASE.json)：两对stderr恢复源/旧引用映射、必要R24依赖及停止缓存范围；没有以旧reservation保整根。

## 2026-11-06 新增后台有限验证

[R24真实同伴阻挡及移开归还](data/investigations/native-2d-continuation-20261105/retreat-return-r24/peer-validation/README.md)保存18步合法输入、完整CP/几何/加载身份；[C20 R2→R3真实单输入算术核查](data/investigations/native-2d-continuation-20261105/c10-review-r13/pressure-wall-c20-review/README.md)保存166点输入、独立夹区、实际R3 kernel切片与失败/推进身份。生产源码仍5cb4，不合C20；未操作用户UI。

## 2026-11-06 当前R23b与R24入口

[只读缓冲观察R23b](data/investigations/native-2d-continuation-20261105/render-buffer-lifetime-review/observability-r23/README.md)包含实际未启动签名包dbfd8627、显式客户端、失败与通过回执及未来协调计划。[R24返回/菜单去重](data/investigations/native-2d-continuation-20261105/retreat-return-r24/README.md)记录不同于原共享b310的收窄0fc761候选、旧Core值恢复与已通过的原生构建；真实验收尚开放。[C18保留决定](data/investigations/native-2d-continuation-20261105/c18-finite-material-review/OWNER-DECISION.md)及其retreat-return-review保存三帧新静窗/单窗实体交叠证据，不能称无穿窗。R21上传现已成功，准确远端回读见[回执](data/investigations/native-2d-continuation-20261105/archived-pending-r21/durable-v2/UPLOAD-SUCCESS-READBACK-20261106.json)。

R21当前产品Runtime2a4、签名未启动App f8e7及独立人工取证保全：[实际证据/恢复](data/investigations/native-2d-continuation-20261105/archived-pending-r21/durable-v2/README.md)。原档/UI未触碰；Drive上传被自动审批拒绝，本地包/哈希已保留。呈现目标关联、hardened broadphase和C14关闭能力仅隔离评审。

R21恢复队列安全调查与隔离候选：[当前证据/恢复入口](data/investigations/native-2d-continuation-20261105/archived-pending-r21/README.md)。生产仍R20；restore-only有限v3检查、撤回的内存组合方案及完整失败记录分开，未占用户UI。呈现修订仅[独审和Runtime文本组合](data/investigations/native-2d-continuation-20261105/app-frame-analysis/presentation-integration-review/publication-fix/REVIEW.md)。

## 2026-11-06 原生 2D 产品与隔离候选入口

[R20最新Runtime首次转水修复、当前Core核验与恢复](data/investigations/native-2d-continuation-20261105/pending-autoon-r20/README.md)对应Runtime1627d4ee、Core d3dd不变、未启动新包6d07fe0c。[呈现最小接入边界/版本审查](data/investigations/native-2d-continuation-20261105/app-frame-analysis/presentation-integration-review/INDEX.md)继续隔离；文本无冲突不代表运行或可见呈现通过。

[R18最新Core/Soft合流、完整Release和恢复](data/investigations/native-2d-continuation-20261105/geometry-selfpair-r18/README.md)对应Soft44e3142e、Core模块d3dd8610和未启动新包368c9243。RAW-PATHS与旧Core176成员小型恢复摘要在同目录，大型载荷在忽略的artifacts；父reservation ACTIVE。[呈现关联原型评审](data/investigations/native-2d-continuation-20261105/app-frame-analysis/TRACE-PROTOTYPE-README.md)仅审查/保存源码，未接入产品。

[R16 Runtime0b77 合流、完整类型检查/构建及恢复](data/investigations/native-2d-continuation-20261105/mixed-input-review-r16/README.md)对应未启动的旧候选90a9c1ec；用户仍使用R9。[R14 C2最小几何实际隔离验证](data/investigations/native-2d-continuation-20261105/c2-endpoint-r14/README.md)含原生值、输入、有限端点结果及RAW-PATHS迁移映射；[R13 C10](data/investigations/native-2d-continuation-20261105/c10-review-r13/README.md)继续隔离，[R15](data/investigations/native-2d-continuation-20261105/selfpair-review-r15/README.md)为原文本组合评审，后续实际合流以R18为准。源码/恢复与大型忽略载荷分开，父reservation ACTIVE，无真实输入/画面/FPS验收结论。

## 2026-10-25 两份隔离App候选构建与完整备份，均未运行

第一份a5eb0016：Softcbae/Contact6e/原样World1e612，1Core+1App，journal未接入；[恢复索引](<redacted-private-drive-link>)完成3片重组/69成员恢复/签名及原字节回读，载体SHAefcd1852…64cea2。第二份fe8f0a98：同Soft/Contact，实际Worlda7a43（仅观察差分机械剥离精确恢复base1e612），复用准确非额外SoftobserverONCore9a7bd/module4abcb，0Core+1App/88源，Runtimeb3d8/helper3efc已接线但默认OFF；[恢复索引](<redacted-private-drive-link>)完成3片重组/63成员恢复/签名和回读，SHA dfafa66a…dde5e4。

两份compileDomainON/runtimeDomainOFF，第二journal默认OFF。未安装、注册、启动、UI、IPC或旧进程/锁检查；旧PID85281人工确认pending原样保留，主线源码/Core/livebea6及全部回退不变。构建/链接不能当已记录输入、旧17250精确复现、视觉或60fps通过。650consume共同前缀只比candidateOFF/ON，原control15395无journal，281/1089均为限定headless证据，不外推普遍等价。

[第一交付（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)、[第二交付（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)含完整App/源manifest/真实字节hash/开关/恢复方案。第一整包传输MCP超时后改授权分片完成；第二长路径恢复用短登记缓存完成，载体不变无重压。仅新验证重复件可逆移动，物理回收0B，父reservation仍ACTIVE；只当前新增路径增量收口。

## 2026-10-25 Contact6e227原生：保持中首拒绝，预测阶段首次净面积变负

一次Core156.976秒/App45.048秒，同身份Appbea6aaf0，World1e612/Soft885/Runtime单步保持，53c59/87512/652572回退保留。唯一108接受步后尝试17250 Donut1 internal非正面积拒绝，释放未进入。六阶段齐全，完整轮廓begin+.021438602→prediction-out−.000391389m²，selected分域同阶段由正转负；仅夹定本轮预测阶段，未细分内部write或证明旧554完整因果。首段24保持扣平移旋转59.399mm，partial32步含1zero，恢复/视觉/旧跨体/60fps均OPEN。

[原始包已完整回读](<redacted-private-drive-link>)：5990268B/SHA256 9caa3a28ea8d7135b7d5f10ec5bd00dbeca8ea949259bd9b423cf8b58148a328，147成员恢复/元数据通过。[交接（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)与[阶段/图像/源/结算（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。输入释放/隐藏/13595复原；保存被产品拒绝，quit确认但exit0未知，PID只读探测EPERM未重试，项目IPC拒绝连接。下一实例或安装需先解决owned退出状态；null不是已退出。父ACTIVE，当前值保留，只移动新验证重复件，物理回收0B，无额外全盘扫描。

## 2026-10-25 World1e612早阶段捕获：单次213步未复现，首次写入仍未定位

一次Core159.534秒/App45.647秒，同身份App53c59c6f，Contact554/Soft885/Runtime单步保持，87512和652572回退保留。唯一17141→17354实际drag/hold/release/free共213步无拒绝，保存退出0、输入释放/13595复原。保持45步无zero，扣平移旋转63.888/48.497mm；诊断耗时非60fps，视觉/恢复仍OPEN。

World仅新增捕获，sourcecheck证明其他字节还原eabf；本次无首拒绝故没有World阶段环导出，不把accepted checkpoint冒充前阶段，不为凑失败重跑，旧Donut非正面积及10.7mm跨体仍OPEN。[原始包已完整回读](<redacted-private-drive-link>)：8975848B/SHA256 a367d1587a80e3cb6be373260ac4a38f8ca68c08fd582c58a63e74f6be9216eb，98成员恢复与元数据通过。[准确交接（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)与[图像/实际源/结算（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。父ACTIVE，物理回收0B；只新增路径结算，无非必要全扫描。

## 2026-10-25 Contact4370原生：保持局部响应恢复，多见证实际出现

App编译旧a2dc描述已通过[补充描述纠正回执](<redacted-private-drive-link>)追加纠正（完整回读），原receipt/原始包字节保持，实际源4370与App6525绑定明确。

一次Core155.581秒/App44.595秒，同身份签名App652572e6，Worldeabf/Soft885/Runtime单步保持，ca7d及全回退保留。唯一227步无拒绝、保存退出0，输入/13595复原、Firefox未重建。保持45步扣平移106.815/80.672mm，再扣整体旋转仍106.225/76.969mm，是真局部变化；当前Bunnyfields8/12/16，支持3→5→4→1→3，实际v47同时e207/e208。未观测v119双面于五暂停点，不外推未发出的帧。

保持零步0但有大量极小步长；整体29zero/最长4帧。细长本身预期，当前根部折转与短释放恢复/视觉仍OPEN，旧跨体10.718mm仍未解决。诊断World20.575/P9533.473/max37.253ms非60fps接受，无首拒绝故World阶段环未输出。

[原始包已优先完整回读](<redacted-private-drive-link>)：9481188B/SHA256 129fbbc12b9869f73ee9edc112b64abb67d07050ca8b385a333d65db65a41b8d，158成员独立恢复/元数据通过。[准确交接（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)，[系统/生命周期/图像与结算（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。父ACTIVE，无额外native/quiet矩阵，物理回收0B。

## 2026-10-25 Contact8780原生：局部fields接通，保持被新e119/e154零步锁住

一次Core155.804秒/App44.183秒，同身份Appca7d3e02，Worldeabf/Soft885/Runtime单步保持，8f255及全回退保留。唯一222步无拒绝，保存退出0，输入/13595复原，Firefox未重建。保持Bunny16fields/system38，prepared去平移82–88mm、真实prelimit22–29mm，字段系数重建误差约1e-17m；但保持53步全部late0，三份235点逐点相同，e119/e154实际材料层limiter。不能把field增加或proposal当提交展开。223late调用跨222步（17165双pass），56zero/最长56帧。

[原始包已优先完整回读](<redacted-private-drive-link>)：9147144B/SHA256 e167cbe6ee1324d37608cc924bf004f63eb2551946ce29c107e878acc6c84582，111成员恢复/元数据通过。当前保持/释放图仍拉长锐折，旧跨体失败/视觉/展开OPEN；诊断World22.648/P9529.068/max34.079ms不认证60fps，无首拒绝故World阶段环未导出。

[当前交接（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)，[原始系统与图像/结算（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。父ACTIVE，无新增native/quiet矩阵，重复件仅可逆移动，物理0B回收。

## 2026-10-25 Contact887c原生248步：旧pair/零步消退，保持仅平移仍未展开

本轮[Dot增量完整原字节回读](<redacted-private-drive-link>)闭合：9662136B，SHA256 ab88db84a7f98fe79af1d614f7ff4e063792951bd006adfdddbf294198e152f4，92成员独立恢复/元数据通过。新验证重复件仅可逆移动55402089逻辑B，物理回收0B；空闲约19.69GiB。

一次Core156.165秒/App44.316秒，同身份签名App8f25558f，Worldeabf/Soft885/Runtime单步保持，09a2及全回退保留。唯一248步无拒绝、保存退出0，输入释放/13595复原，Firefox未重建。late154full/79部分>=1e-3/13部分>=1e-6/2部分>=1e-9，zero0、e41/e208赢家0。保持57步中心107.506mm，但去中心最大点变化仅0.000786mm，近刚体平移，不能称持续形变展开。

新Donut3mm材料层的两个已保存根见证在1e-15m精度内吻合；其他segment-crossing日志保留而未逐个复演。释放后图仍拉长/根角可见，视觉与旧10.718mm跨体失败保持OPEN。捕获开启成本非60fps接受，无首拒绝故World失败环未输出。

[当前交接（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)，[图像/备份结算（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。父ACTIVE，未盲重跑或矩阵/quiet。

## 2026-10-25 v2最小编译修复后原生263步：释放恢复，持压平台仍开放

本轮[最终Dot增量原字节回读](<redacted-private-drive-link>)闭合：7840660B，SHA256 d81a9cf210fba01e9343513e02cced5d927f9a3ee67e927cf1916ffa5d10ad55；94成员恢复/元数据及首次30载荷别名全核。只可逆移动新重复件54904669逻辑B，物理回收0B，空闲约20.33GiB。

原a2dc首次Core19.332秒Swift闭包捕获错误已保全；父明确授权最小语义保持修复到Contact2d3e1023，不复制Solver/不改物理或跨体豁免。修复Core156.016秒/App45.157秒通过，同身份App09a2ab5e，Worldeabf仅阶段捕获/Soft885/Runtime单步保持。唯一真实263步17141→17404无拒绝，保存退出0，输入释放、13595精确复原，Firefox未重建。

拖动至保持净变化151.606mm、释放103.308mm、后续81.499mm；9个保持元数据样本中心不变，不能把净变化称持续展开。late263次132零/最长42帧、8个正值<1e-9；保持Bunny e41/e208实际limiter和支持/精确prelimit已保全。释放后图更圆润，受压根弯视觉仍OPEN，旧Notes/Bunny10.718mm穿入未复现但未解决。捕获是3个暂停点方向+6系统记录(含重复worst44)；World环仅首拒绝导出，本轮无拒绝故未导出，未冒充完整World阶段证据或60fps接受。

[当前准确交接（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)，[备份结算（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。父ACTIVE及所有回退/有用缓存保留，无重跑矩阵/quiet。

## 2026-10-25 最终v2因果包原生编译阻塞，未触发App或输入

Drive1AVvo8fiEVWLHzYaqIEJgx49UeprUGLvK完整460084B/SHA8a0aef57核验，15载荷及Contacta2dc/Worldeabf/Soft885pins匹配。一次Core19.332秒exit1：Contact3833 nearestBoundary eligible逃逸闭包调用isLateMaterialPair捕获mutating self。源码元数据未变，无App编译/安装/启动、UI或输入，无重试或私改指定哈希。实际仍Appbfb05719/World1394/Contact90d6/Soft885；原Notes/Bunny穿入及视觉/60fps门保持OPEN。捕获接线只读确认，但没有新运行或阶段捕获证据。

[准确阻塞与恢复（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)，[增量结算（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。父ACTIVE及全部既有回退/有用缓存保持。

## 2026-10-25 Soft885f/Contact90d6组合：真实目标进入算子，释放末步失败待修

本轮[Dot增量完整原字节回读](<redacted-private-drive-link>)已闭合：11738460 B，SHA256 d3cd37ae697a1101b8c5b799ee4ff7918d2f2b955d687139a36bcc526a7bbb39，123成员独立恢复、长度/哈希/元数据通过；只移动新验证重复件52033647逻辑字节，物理回收0 B。空闲约21.25GiB；既有storage三错三警另见本轮结算。

一次Core156.866秒/App44.799秒，同身份安装Appbfb05719，World1394/Renderer/Runtime单步保持，旧982及所有回退保留。236步真实持压/释放/自由运动，实际持续非零；236个Bunny算子可用、235匹配目标、1次旧缓存重用；耳根目标−34.58°/−38.34°，自由运动提交约−35.18°/−40.66°。受压/早释放仍见锐折，用户视觉门OPEN。

观测OFF干净短段保持56呈现/s，释放48/s并在17349失败：end_substep的Notes2顶点202对Bunny3边4–5穿入10.718mm。准确姿态/图/成本已保全，未重跑；不称60fps或稳定性通过。Firefox13877现场已缺席，未重建/操作，仅13595移动并精确复原，实际布局变化不用于纯源码性能归因。两App PID/窗口已消失、输入释放；观测版退出0，失败版save被产品拒绝且正常退出码未确认。InputRouter单文件按成功清单SHA105e4bc7保全。

[本轮交接（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)；[备份/结算入口（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。父整体ACTIVE，覆盖退避既有成功范围保持，不重复恢复矩阵。

## 2026-10-25 Contactef66边界锁解除，Soft目标已真实观测，形态仍未通过

本轮[Dot增量完整回读](<redacted-private-drive-link>)已闭合：18953676B/SHAda4eea6d…3a03f569，121成员恢复与元数据通过；[交付/结算入口（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。storage完整仍既有3错3警，空闲22.38GiB，0B物理回收。

World1394及Renderer/默认单步保持。Core160.320秒/App46.200秒各一次，通过并同身份安装App982afdd4。精确paused17141观测174步到17315，保持/首释放/后释放顶点变化约9.95/39.44/52.99mm，最长late零串2帧（旧79）。174个Bunny目标记录全部有operator，172匹配当前yield、2个旧缓存命中，v114释放yield约-64.6°/actual-63.3°，不再把未提交姿态当材料无效。

实际图仍有根折点、头部拉扁/口部拉细，视觉OPEN；带观测World中位20.062/max30.455ms。按同安装版短段关闭观测后读干净cadence，保持46/s、释放54/s，未达整体60fps。一次启动原held存档paused=false自动运行、无指针，已保留并排除压力结论；之后仅改调度paused字段、World字节和姿态未变。3实例全保存退出0，2真实短手势输入释放，两既有窗已精确复原，无内容/权限操作。准确恢复与边界：[HANDOFF（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)，原ccec/World1394覆盖成功及全部旧回退保留，父ACTIVE。

## 2026-10-25 保存16897接续：1394/592c退避与运动恢复，耳根仍待验收

本轮[Dot增量已完整回读](<redacted-private-drive-link>)：14560548B/SHA4a449184…08fce0，110成员独立恢复及元数据通过；[交付/结算入口（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。storage完整仍既有3错3警，空闲23.46GiB，0B物理回收。

Core160.626秒/App45.946秒各一次，同身份/min26安装Appccec9f63，Softd414/Renderer633d/默认单步保持。直接接16897：16900前三球behind、另两normal，继续69步到16966全体有运动，World中位11.958/max18.904ms，秒级762字段问题消退；保留初始11帧零事件，不外推一般全程性能。全实例364步到17261无运行拒绝，World中位15.302/P9529.792/max40.284ms。

移动并复原既有13877及13595窗口后，五球自然normal且无完整覆盖，唯一Bunny持压产生2–3接触、宽.218→.343m、释放回.289m；细长保留，内根折角仍可见，Bunny38/207材料层零事件片段仍开放，不自批视觉或整体60fps。两窗精确复原，无权限/内容变化，App保存退出0、输入释放。旧01ea无形变归于另两球被覆盖导致全局晚段锁，不判Soft曲率失败。当前交付：[HANDOFF（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)，原242a和所有早期成果/回退保留；父整体ACTIVE。

## 2026-10-25 Worlda200/Contact8b54组合已安装，真实覆盖严重卡顿未通过

本轮[增量备份与完整回读](<redacted-private-drive-link>)已闭合：8049352B/SHA3d70eafd…934220、97成员独立恢复及元数据通过；[交付/结算入口（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。storage完整仍既有3错3警，空闲24.06GiB，0B物理回收。

Core161.583秒/App47.419秒一次构建，同身份/min26签名App242aeea5；Softd414/Renderer633d/默认单子步保持。先前01ea上Bunny真实持压/释放已确认输入和2N抓力，但几何未变，硬折角验收仍开放。Firefox13735缺席，未关闭实际13877；临时移动后已独立核实复原，无内容操作。

组合唯一原16888真实覆盖运行接受9步至16897，先运动后精确停住；Notes/id2自材料层edge74/169为实际limiter，762字段。World中位1959.813/max7078.801ms，真实显示未达标，.15s模拟未到.6s退避门，不称恢复/退避/形态通过。两实例均保存退出0，UI/输入释放；旧60fps普通场景、原现场和所有回退保留。详情与准确恢复：[当前交接（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。父整体reservation ACTIVE，增量封存和完整storage检查另见该入口，未清理他人数据。

## 2026-10-24 当前dec4成套数值局部域12已安装，未运行

Contact8fa894df/Softb9839e6c/World45237fc8成套精确合入，原3份base/dry-run先全过后应用，输出SHA全匹配。共享四端点最短材料环距邻域12用于同环near/recovery/event及数值终端；这是明确视觉近似调整，不称旧实际World8已是12，legacy8保持。最近查询仍原资格后只过滤唯一候选，不另找更远边；跨孔/跨体/墙/嘴角色/气体材料与Rendererb2/AA保持。

Core152.169秒/App41.161秒成套编译过，无Swift修订；同身份/min26签名安装Appdec408fd4941ad2fa5f1be447ae33fa1bde6009f2c034b4af4895ead1e960f1e。本会话未启动/IPC/Worldstep或旧基准，没有半套运行；父后续安排一次Notes正常流程。真862方向12.5mm恢复/fullstep与约.19x.15px局部瓣不是原生通过或数学零交叉承诺，7a/77基线保留。入口：[contact-material-local-domain-20261024/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。两源码包本机原字节核验过，新安装回执留待实际Notes同包；ParentACTIVE/OSUI暂停，无storage审计/清理。

## 2026-10-24 当前f3d2直接目标分流已安装，未运行

Contact7a50a530对已收集static/recovery/legalnear一次求值，目标已合法满足现职责则跳mass/support/field/Gram/C/H/Newton，进入原同一event/write；不满足仍原QP，无试写回滚/重复event/新World轮。原event抽共享函数，精确29,070B patch/前后SHA匹配，Worldcdd/Softbb0f/认可Rendererb2保持。Core151.685秒/App41.139秒通过，同身份/min26签名安装Appf3d29ef81baf807921e65da42abd62a67a714420cae2995a009d4963e1dc7c75，a13回退保留。

未启动实例、访问IPC、推进World或跑旧基准，父分配后续Notes/核心场景。尚无direct命中率/原生收益，不由近接触行数推算16ms。后续日志必须保留r141-contact-direct-target及frozen-system两种事件，direct保存origin/desired/preparedDelta/appliedDelta与eventfraction，不伪造H/C；direct标量不是Newton收敛，direct命中与fullstep命中分开。入口：[contact-direct-prepared-target-20261024/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。源码包71544B/b31eca27本机新鲜原字节核验通过，新安装回执待实际场景同包，ParentACTIVE/OSUI暂停，无新storage审计/清理。

## 2026-10-24 a13候选已签名安装，尚未启动

父报告77Notes静置已保存退出释放，复用已完成99614候选，无新编译。同身份/min26最终signedApp SHA6d580cf52630308a7087ff302be24f98be0c067b16eae47b61cc5d55b93a0a74，Contacta13e26f7，Worldcdd/Softbb0f/认可Rendererb2保持。安装位置`data/investigations/native-drawable-normal5-drive-20261020/results/r141-optical-isolated-live-run-20261021/BalloonSpaceR141OpticalIsolated.app`，旧77/05ef单exe回退保留。

未启动/访问IPC/推进World或跑基准。后续父安排01a16cef-bd64-75a4-bbb7-ad54746a8032一次Notes同正常流程；原硬行8.6%冻例与当前构建不代表原生提速或行为通过。入口：[contact-exact-hard-row-reduction-20261024/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。原build-only记录作为历史保留，当前安装状态以此和install-outcome为准；新回执待实际Notes同包，ParentACTIVE/OSUI暂停，无存储审计/清理。

## 2026-10-24 a13硬行候选已构建，未安装或干预77Notes

精确Contacta13e26f7仅将原始C完全相等硬行保最紧target、恒成立零C不送Newton，全部原行仍做candidate可行性；当前iterate达既有精度就不再额外factor/advance，返回已保存best。Worldcdd/Softbb0f/认可Rendererb2/六段计时保持。Core150.992秒/App40.991秒编译过，无Swift改写。未签名候选App SHA1ec67f8c01289ca7c772bfedb68dc424a32ee7f8a223e376c3cbb5d63b0a1cc9，完整产物/消费绑定在阶段回执。

未prepare-install/安装/启动/IPC或基准；已安装77 signedApp05ef9b34…fc575b9保持。01a16cef-bd64-75a4-bbb7-ad54746a8032继续独占77Notes normal71静置，父安排下次真正需要的运行。冻结例约8.6%硬行减少不是原生提速或耗时减半；停止前移可能返回略不同数值iterate，不宣称逐位轨迹等价。入口：[contact-exact-hard-row-reduction-20261024/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)。精确源沿已回读1biCYW3Vz0y0q9M824YvKVl6bTy0xkuwD；本机构建回执/候选保留待实际场景同包。ParentACTIVE/OSUI暂停，无存储审计/清理/缓存释放。

## 2026-10-24 当前05ef已安装Notes资格修正，实跑待独立线程

精确Contact77e23329，仅合格incident边可用crossesHost删除当前legalnear行，防Notes不合格相邻边误删另一个合格contact；另将原x-AABB早筛置于只读eligible前，筛选/顺序不变。六段计时、Worldcdd/Softbb0f/认可Rendererb2保持，无事件豁免/阈值/迭代增加。Core152.799秒/App42.024秒通过，同身份/min26安装App05ef9b34a6e60e44638e0b8487820dc5ab355b6fa2f56d5a8887c7db0fc575b9。

本会话未启动新实例或IPC，0Worldstep/旧86/Notes/七族运行。父报告6ee全族实例已完成退出释放；后续由父安排01a16cef-bd64-75a4-bbb7-ad54746a8032一次Notes正常充放气/再充气。77只有编译/安装结果，不能把6ee实际冻结诊断或云方向称新Notes通过；6ee全部证据保留。入口：[contact-qualified-incident-recovery-20261024/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。精确源沿已回读17pdl6gOK2feTerZ1A_59Cx71QoiqVShU，本机回执留待实际Notes同包；无新大包/存储审计/清理，ParentACTIVE/OSUI暂停。

## 2026-10-24 当前b45d诊断计时已安装，尚未运行

Contact6ee84794仅在现stagecost开关下给prepared-desired既有scalar增加六段计时，约8次clock，无Newton内timer/物理变化。Core153.470秒/App41.902秒编译通过，同身份/min26 Appb45d5229f6402756637d0b66dcb11f0232632c68507f34330b15d23a516539ee已安装，Worldcdd/Softbb0f/认可Rendererb2保持。没有新实例、Worldstep或86基准；六段尚无原生采样数据。

保留IPC `/private/tmp/bs-r141-optical-isolated-993BD584-9765-43FA-8721-D7BA49CE69C0/control.sock`仍是旧App394fb388/Contactb4，暂停411/86samples，安装前后状态不变。安装后的6ee并未载入此进程。父统一分配后续全族实际运行实例；准备线程01a16cef-bd64-75a4-bbb7-ad54746a8032未由本会话获得控制权。原b4完整86/记录摘要一致与32.89ms证据不冒充6ee验收。

入口：[contact-stage-cost-20261024/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。六段不含World候选/staticSide、scalarresidual和JSON，positionSolve可含现capture内存记账，不把internal全归Contact。准确源码沿已云端回读的14T133t0kXyYcjHRprqWCKvD5Ul4R2vuW；本机必要编译/安装回执与增量按父指令留待后续实际场景同包，不新打大包。ParentACTIVE/OSUI暂停，无存储审计/清理/缓存释放。

## 2026-10-24 当前394f等价死工作删除完整86，无实测总耗时收益

Contactb4c43dfe仅使已准备目标路径不再构造最终必清空的旧local2D补充字段；624B精确patch/hash一致，Worldcdd/Softbb0f/认可Rendererb2/AA保持。Core/App81279通过，同身份App394fb388；原325唯一一次47按压/15保持/24释放完整86到411，无拒绝/冻结。与663基线86个记录frameDigest逐个一致，258late全收敛、2971Newton别名/max38fields相同。

本次World中位32.8879ms/runtimeP9538.3300ms，阶段30.7754/36.4258/35.1355ms，对比原32.4685/37.6123ms未观察总耗时收益；保留等价死工作删除，不重复筛数字。父侧已检查并发送663同轨迹图给用户，body2口根rawpair及小于1pixel连续细颈不再阻塞，不改物理/AA追计数；维持现行为/视觉，不外推用户全局视觉或OS输入批准。

[74项本版准确源/完整轨迹/实际QP与目标提案](<redacted-private-drive-link>)，3077348B/SHA44630a87…5668682，回读已闭合：云端完整取回3077348B、载体SHA和74成员SHA全过，本次本地归档SHA/长度比对一致；Mac此前两次TLS35记录原样保留，无再次下载/复跑/存储扫描。入口：[n1-contact-skip-unused-local2d-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。旧85基线和图仍已回读可恢复。ParentACTIVE/OSUI暂停；无新storage扫描/清理/缓存释放，沿用06:24既有3error3warning。

## 2026-10-24 当前785f局部静态响应完整86，body3口部旧交叉解除

精确Contact6637211b：已相交same-loop near pair撤错误legal硬行/平台，受静态墙阻挡的材料弧保有限C1外法向自由度；同C/Gram/event写入，不增加QP/World轮/事件豁免。Worldcddaa5/Softbb0f/认可Rendererb2/AA保持。Core151.096秒/App41.005秒通过，同身份App785fd97c；原325唯一一次47按压/15保持/24释放完整86步至411，无拒绝或零步冻结。258late均收敛，2971Newton别名/max38fields。

保存的body3在372/387/411三帧严格非邻边交叉均空，旧长颈/薄瓣/口顶交叉解除。body2仍有口根raw pair保持(3,165)/释放(1,165)，raw报告未套nozzle/minRing资格，保留原坐标/像素，不把其自动当新硬门或宣称全部口部视觉通过。原生图主体/孔完整，无大破损；完整恢复和整体性能仍限定。World中位32.4685ms/runtimeP9537.6123ms，分阶段30.4477/35.7992/35.0314ms，保留31–33ms旧86基线，不重复测数字。

[本版同轨迹原生三帧图](<redacted-private-drive-link>)只裁透明留白/最近邻2×。[85项准确源/真实QP/完整输入目标提案与原生帧包](<redacted-private-drive-link>)3323088B/SHA344b4cc5…eb1f1b；图与包均原字节回读一致。入口：[n1-contact-crossed-pair-static-response-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。ParentACTIVE/OSUI暂停，无新storage扫描/移动清理，沿用06:24完整检查既有3error/3warning；源/缓存/历史基线保留。

## 2026-10-24 当前4ec口部恢复完成86，残余细交叉仍开放

Contact2e3ef3f2按精确patch合入，Worldcddaa5fe/Softbb0f/认可Rendererb2与AA保持；Core154.659秒/App43.361秒通过，同身份App4ec79abd。原325唯一一次47按压/15保持/24释放完整86步至411，无拒绝或零步冻结。旧指定口部长颈交叉已消失，但其它薄瓣交叉、细亮点仍在，不能标完整物理/视觉通过；未改材质或采样掩盖。

World中位33.0488ms、runtime P9537.1074ms，分阶段31.1268/35.2373/33.9581ms；nested internal26.7002/draw2.2998/early1.8151ms不相加。保留原e782/31.389ms成功基线，不把本次形态变化后的时间差当纯代码成本。

[本版同轨迹三帧原生对照](<redacted-private-drive-link>)保留细线和亮点；原RGBA只裁透明留白并最近邻2×展示。[92项准确源/真实QP/目标提案/完整轨迹恢复包](<redacted-private-drive-link>)2997692B/SHA3dc07866…a07b4d，两者均原字节回读一致。PNG为独立上传、原始帧/脚本/provenance在包内；未重压冻结载体。当前恢复入口：[n1-contact-inverted-self-recovery-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)。ParentACTIVE/OSUI暂停；仅当前增量元数据结算，无新storage扫描/移动/清理，沿用06:24完整检查既有3error/3warning。

## 2026-10-24 R141 sparse-products当前恢复入口

Appd303c788/Contacte782771c，Worldcdd/Softbb0f/Rendererb2保持。[当前86运行与MSAA/口部开放项（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)；World中位31.389ms/P9535.390ms仍未整体性能通过；body3口部真实自交未修，不能称全视觉pass。[原91基线三帧审阅图](<redacted-private-drive-link>)不重绘。88项Drive1rBryirIvO_YC_kLVzk2_gBa-dRl1Ctip已原字节回读。ParentACTIVE/OSUI暂停。

## 2026-10-24 R141 platform/native2当前恢复入口

App2b5598f0/Contactdee94824/Worldcddaa5fe/Softbb0f，认可Rendererb2保持。[完整86按压保持释放及当前恢复（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)：47/15/24至411无拒绝或冻结，Round长颈未见、孔保持可见，World中位36.8518ms仍未性能接受。91项Drive1NA6wbmM82kWx8uYFr4rKOziDA1itr938已原字节回读。ParentACTIVE/OSUI暂停。

## 2026-10-24 R141 platform当前恢复入口

App44b1fc75/Contactdee94824，Worldf401/Softbb0f/Rendererb2保持。[首326实际墙坐标和恢复入口（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)：Round2v76右墙68ULP差约1.49e−11px，数值门槛停止，零接受帧，无新视觉/交互性能验收。66项Drive1atR8IBpLHdr7xNatEjfolZXfs9cJpZjh已原字节回读。ParentACTIVE/OSUI暂停。

## 2026-10-24 R141 material-frame当前恢复入口

Appb8b3c913/Contact64e422ca，Worldf401/Softbb0f/认可Rendererb2保持。[实际367暂停现场与完整恢复（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)：一次325接续接受42press后事件3轮零步，hold/release未到；Round长颈未判视觉通过，World中位553.846ms未达性能。75项Drive189mCb2EEOQy1lFpDKaTFINYBKadX7q_B已完整原字节回读。ParentACTIVE/OSUI暂停。

## 2026-10-24 R141 qualified accepted-origin当前恢复入口

当前实际Appd7098b1f，Contact0a2a1035/Worldf4012cc8/Softbb0f131a，Rendererb2不动。同325接受2press至327后事件3轮零步停止，非几何拒绝且hold/release未到。[完整结果与恢复入口（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)包含真实origin/desired/actual和4套QP；72项Drive1gh1-Nr8S2CQRcCvet2VJ651-08WhzA9L已完整原字节回读。ParentACTIVE/OSUI暂停。

## 2026-10-24 R141 accepted-origin待资格修订

源码b0/1df成套精确落盘未编译，当前运行188/d18/0e不变。[data/investigations/native-drawable-normal5-drive-20261020/candidate/successors/r141-optical-isolated/contact-run-correction-20261023/accepted-origin-tracking-20261024/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/sixth-large-deletion-receipt-20261029.json)给出ownedDonut origin资格漏口和未应用desired-capture观测patch；11项Drive1Mo9sWYs7BwE1pleUam9pljSoEG_smDE-已原字节回读。

## 2026-10-24 R141直接Newton当前恢复入口

当前Contactd18（原04的类型拆分）/Softc01/World0e26同325接受3press至328，329 Round2残窗首拒见[data/investigations/native-drawable-normal5-drive-20261020/results/r141-optical-isolated-live-run-20261021/mixed-body/n1-primal-dual-direction-mechanical1-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)；79项Drive1edjeBJJLXgPautAieffKLrEJcGWuBOe9，回读实际状态见当前receipt。前68已全核。旧full86与认可Renderer保留。

## 2026-10-24 R141成套材料响应当前恢复入口

当前Contact42e/Softc01/World0e26d4同325首请求326拒绝、零接受见[data/investigations/native-drawable-normal5-drive-20261020/results/r141-optical-isolated-live-run-20261021/mixed-body/n1-periodic-material-contact-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)；65项Drive1fbZwK_7Zf7BVtLJp8OsRXrbSnH5YGm0q，回读实际状态见当前receipt。前68已全核。旧full86与认可Renderer保留。

## 2026-10-24 R141当前self方向恢复入口

当前Contactbfbc/World0e26d4同325原生18press至343及344首拒见[data/investigations/native-drawable-normal5-drive-20261020/results/r141-optical-isolated-live-run-20261021/mixed-body/n1-self-contact-direction-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)；68项Drive1_GZn_pIrRMDwSKQiQu4UFDQi6aL4tQbk，回读实际状态见当前receipt。前68已全核。旧full86与认可Renderer保留。

## 2026-10-24 R141接触集合当前恢复入口

当前Contact3265/World0e26d4同325原生16press至341及342首拒见[data/investigations/native-drawable-normal5-drive-20261020/results/r141-optical-isolated-live-run-20261021/mixed-body/n1-contact-boundary-membership-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)；68项Drive1Pe4g8Id4CW-aHwygQwzlSUp6UkJtQSVG，回读实际状态见当前receipt。上一71云回读已闭合。旧full86与认可Renderer保留。

## 2026-10-24 R141材料退出当前入口

当前Contact0f33/World0e26d4的源码与同325原生首拒见[data/investigations/native-drawable-normal5-drive-20261020/results/r141-optical-isolated-live-run-20261021/mixed-body/n1-material-exit-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)；71项Drive包10JDtQ__-o2OTFLqQK-g7CyAJcE_Zq_l3已上传，Mac原字节回读两次TLS35待云闭合。9press至334、335窗残余停止；hold/release开放。旧完整86与已认可Renderer保留。

## 2026-10-24 R141恢复优先级当前入口

当前Contactb7d/World0e26d4的源码与同325原生首拒见[data/investigations/native-drawable-normal5-drive-20261020/results/r141-optical-isolated-live-run-20261021/mixed-body/n1-recovery-priority-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)；64项Drive包1fP1bb9kxQJ7f6mK-F8maAoYl3MA1hdV9已原字节回读。7press至332、333窗残余停止；hold/release开放。旧完整86与已认可Renderer保留。

## 2026-10-24 R141当前恢复入口

当前0b83/World0e26d4的源码、原中断构建追溯及同325原生首拒见[data/investigations/native-drawable-normal5-drive-20261020/results/r141-optical-isolated-live-run-20261021/mixed-body/n1-current-contact-event-migration-resume1-20261023/HANDOFF.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)；66项Drive包1dybsGYK5N3YOwzt7u9MIwqsYUKRazOBV已原字节回读。当前只4press至329，hold/release开放；不是发布接受。

# BalloonSpace项目地图

核对日期：2026-10-14。当前阶段看[PROJECT_STATUS](PROJECT_STATUS.md)，目录和外部/归档恢复看[PROJECT_LAYOUT](PROJECT_LAYOUT.md)。整理前的完整326行地图逐字节保全为[历史地图](data/archives/project-map-through-20261013.md)；其中旧source、build、分工和「当前液体」段只按记录日期阅读。产品/source整合基线60999dd（本轮开始时HEAD）、source ed2766的接受范围见[提交回执（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/second-third-deletion-receipt-20261029.json)，cloud恢复以r67为基线，较新父任务增量另见当前状态，不按文件名猜版本。

## 接手入口

| 路径 | 用途与边界 |
|---|---|
| [AGENTS.md](AGENTS.md)、[development-guide](docs/development-guide.md) | 共享工作规范；最新用户裁决和当前状态优先，旧时间点门/分工不自动恢复。旧 CLAUDE 适配入口已在 `a154f600` 删除。 |
| [confirmed-current](docs/requirements/confirmed-current.md)、[constraints](docs/requirements/constraints.md) | 已读来源中的现行需求、状态分类、优先级与执行约束；不冒称全部实现或穷尽历史。 |
| [原始需求v1](docs/requirements/BalloonBoard-requirements-v1.md)、[Q口径](docs/requirements-open-questions.md) | 保留Word机械转换全文和逐次确认/覆盖；Q84至87为2026-10-14新增需求/有条件发布范围记录。 |
| [长期输入原文](docs/requirements/input-interaction-long-term-2026-10-14.md) | ⌘整体固定+局部施力、可选触摸板按压/加力、物理压力纠正和SDK限定调查；精确bundle正文副本。 |
| [整合交接](docs/handoff/workspace-consolidation-2026-10-14.md) | 当前本机/cloud边界、来源版本、SHA、冲突与本轮检查范围。 |
| [r67 HANDOFF](data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-HANDOFF.md)、[r67 JSON](data/investigations/project-cleanup-audit-20261115/preservation/README.md) | 2026-10-14T05:55:51.817545Z cloud恢复/实验快照；历史字段与未集成candidate保持区分。 |
| [文档证据](data/investigations/storage-consolidation-20261014/docs/) | 来源hash/阅读范围、需求矩阵、冲突、整合前后校验。大型实验不从这里批量复制。 |
| [精确后继增量](data/investigations/storage-consolidation-20261014/docs/notes-parent-delta-20261014.json)、[alignment来源](data/investigations/storage-consolidation-20261014/cloud/alignment-patch-20261014/README.md) | d754fff3出生前启用的freecycle/严重回归、前驱frame1494认可范围、Q71用户纠正、后续hole反例及Donut完成时两者均无可用方案才可同时延后Notes/Treble的用户裁决；Notes约766ms/步是初步cloud Core计时，不是Mac FPS/最终性能通过。 |
| [Metal math macOS 14调查](data/investigations/metal-math-macos14-20261015/README.md) | 冻结normal renderer的SDK可用性、旧fast-math开关与safe/precise区别、macOS 14目标typecheck和编译配置等价与待验证macOS 14 FTZ行为；approved escalated M5/macOS 26.5.1 probe中12项逐位相同，default-sandbox首次无device。只读调查，未改产品最低版本。 |

## 源码模块与产品资源

当前目标以[Package.swift](Package.swift)实际声明为准，以下是目录职责，不是功能验收表。

| 路径 | 当前职责 |
|---|---|
| `Sources/BalloonCore/`、`Tests/BalloonCoreTests/` | 无GUI物理、气体/材料/几何、公开命令与快照；legacy与NC7不同profile并存，实际消费路径看defines/capability。 |
| `Sources/BalloonWorld2/`、`Tests/BalloonWorld2Tests/` | World2联合求解、产品桥与相关验证；目录存在不证明普通daily启用World2。 |
| `Sources/BalloonMeshKit/`、`Tests/BalloonMeshKitTests/` | SVG/网格/三态资产准备、候选与作者数据；静态准备/认证与动态准入分开。 |
| `Sources/BalloonSpace/`、`Tests/BalloonSpaceTests/` | macOS AppKit/Metal、窗口追踪/层级、输入、菜单、设置、持久化、IPC、profile entry。 |
| `Sources/balloonc/` | 资产管线CLI；共享SVG解析器由MeshKit提供。 |
| `Sources/balloonctl/` | 本机CLI与Unix域socket控制。 |
| `Sources/balloonbench/` | 基准/测量入口；harness时间不等于GUI FPS。 |
| `Resources/NC7/`、`packaging/NC7Ordinary1xStable-source-pins.json` | 冻结NC7几何/index及source/profile绑定；视觉geometry标签不是独立动态/产品激活许可。 |
| `Resources/meshes/`、`balloon-assets/`、`Resources/` | legacy七形状mesh、原SVG及正式图标/语言等运行资源；不同资产SHA的结果不混用。 |
| `scripts/`、`packaging/` | 构建、身份/验证、开发测量与打包元数据；精确使用选定profile，版本化App旧包保留。 |

更细文件职责与旧开发/测量工具索引见[历史地图§源代码及工具](data/archives/project-map-through-20261013.md)，旧工具/来源目录若已迁移再按当前layout/映射查找，不能据历史路径直接运行旧任务。

## 原生证据、候选与历史

- [C1组合native（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/second-third-deletion-receipt-20261029.json)及[Git提交回执（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/second-third-deletion-receipt-20261029.json)：60999dd/ed2766五family限定验收及恢复。
- [floor/cold native（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/second-third-deletion-receipt-20261029.json)、[gas native（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/combined44-deletion-receipt-20261029.json)：a19cb79/46404b5父链与原失败/修复范围；C1组合结果是其后继。
- `data/exports/quota-window-20261013/`、`data/source-candidates/`、`data/investigations/`：候选、源恢复和实验入口，按各自README/source/profile读取，不按目录新旧判接受。
- [data/archives](data/archives/)及其主题README：历史证据、已冻结资料与恢复限制；[完整旧状态](data/archives/project-status-through-20261013.md)保留全部原时间顺序。
- `build/`是版本化App对照；`data/exports/`是出站交付及原回执。当前搬迁/归并仅按[PROJECT_LAYOUT](PROJECT_LAYOUT.md)和本次协调者的精确路径manifest处理，`__deprecated`不得成为唯一有用副本。

本机继续工作用项目主checkout和`data/build-cache/swiftpm/main/`；实验App须选择明确分支/source/profile。[worktree精确映射](data/investigations/storage-consolidation-20261014/git/worktree-relocation-map.json)给出各自位置，不能把60999dd历史产品基线当所有新实验的编译源码。保全且可追溯的Git/GitAI历史整理已有条件授权，当前文档owner不写Git状态。

## r75 cloud与文档交接

- 当前文档source/version和本机链接解析见[document-sources](docs/requirements/document-sources.json)；云端r75摘要只通过其Verified source pins引用。
- 已验证durable r75 [HANDOFF](<redacted-private-drive-link>) 与 [catalog](<redacted-private-drive-link>) 保持远端身份；r67原件仍在本地 `data/investigations/storage-consolidation-20261014/cloud/`，明确为历史快照。r75文件本身未随小型文档包下载，故不写成可点击的本地相对路径。
- 原生13文档包的来源、manifest与导入回执在[当前文档handoff](data/investigations/current-document-handoff-20261014/README.md)；cloud r1验证包和原始传输包留在storage-consolidation topic的handoff子目录。
- Donut permitted-v2 owner报告为111 arithmetic、548 exact-sign、2,388 fixture queries、5 views / 688,030 samples通过；7个coverage discrepancies仍开、App Gate B未跑。Treble cloud run已结束，490 accepted frames后于World494 clean-entry domain refusal；target residual 15.36%，候选拒绝promotion。详细范围和owner来源见document-sources；不转成发布PASS。

- [Codex October03普通资料归并](data/investigations/storage-consolidation-20261014/report/codex-oct03-20261015/README.md)：四个bare库的[共享原生对象恢复](data/archives/codex-oct03-git-provenance-20261015/README.md)和11个实验目录的[既有交付恢复](data/archives/codex-oct03-performance-evidence-20261015/README.md)已逐对象/文件/metadata验证；精确弃用批次与源到目标manifest在报告中，未删除或释放受管树。

- [Native render overhead isolated overlay](data/investigations/native-render-overhead-20261016/README.md)：d38→d6f runtime upload pruning/direct normals copy；12对parity、8+2负控，性能/发布仍OPEN。

- [Candidate A 原生离屏验证](data/investigations/render-fidelity-policy-v2-native-20261017/README.md)：六态/36外观项真实源、二进制身份、原拒绝、原生图片、CPU控制及恢复/收口。仍为实验候选。

- [精确居中减法原生arm64证据与恢复](data/investigations/exact-centered-native-arm64-20261017/README.md)：a9 baseline/937b85f3 off/on，Core-only native correctness、actual emitted code、compact Drive恢复及自有cache收口。

- [Exact-centered完整chart paired performance（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)：四夹具全六序×五superblocks，原始UNREVIEWED交付、全部interval/drift、前后parity及active-input-safe恢复。

- 2026-10-17 exact-centered native World/coverage gate: [data/investigations/exact-centered-native-arm64-20261017/world-gate-r1/README.md（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json) — source-bound24-block correctness/timing evidence; practical>=5%与tails仍inconclusive，非adoption/release。

- [Common candidate native Stage A](data/investigations/common-candidate-native-20261017/README.md)：ecedc900精确source、shipping/test构建、reviewPending拒绝、World/App离屏探针和未执行的external adapter审查delta；恢复/terminal/存储边界见topic。

- [Exact1.2.2 native World comparator（原资料已清理）](data/investigations/storage-consolidation-20261014/git-maintenance/fourth-large-deletion-receipt-20261029.json)：unchanged d9075a6历史Core、harness-only适配、输入级1/3/5观察和恢复入口；不构成匹配算法/App FPS比较。


- [2026-10-28共享单腔显示修复与精确三叶恢复入口](data/investigations/donut-display-multisession-20261028/README.md)：原16969零步图像/坐标证据，Core不变，状态与局部seal语义绑定；非全族/FPS发布接受。


- 2026-10-28隔离Heart D/P fullsource lift：[模块/恢复/接受边界](data/investigations/heart-D-P-fullsource-lift-v1/README.md)，[当前路径](data/investigations/heart-D-P-fullsource-lift-v1/RECOVERY-PATHS.json)。


- [reference/owned真实draw诊断导出候选](data/investigations/donut-display-multisession-20261028/diagnostic-draw-export/README.md)：默认OFF的两App叶，编译通过未运行；下次为Heart16969湿颈单图/实际GPU输入，非新增shader或物理修改。


- [Heart16969实际湿颈原生验证](data/investigations/donut-display-multisession-20261028/diagnostic-draw-export/native-wet-neck-01/README.md)：1图0物理步，实际reference GPU输入/局部出口/同包Donut保孔；原图与精确世界/像素坐标，非全族/FPS发布接受。


- [C15普通气量反证、窗口初始覆盖V2接收与高优交互反馈协调](data/investigations/native-2d-continuation-20261105/interaction-feedback-20261106/README.md)：只读前像/既有轨迹审阅，无产品合流或UI；当前运行版本未确认。


- [R22空白覆盖8行合流、完整原生构建与恢复](data/investigations/native-2d-continuation-20261105/empty-window-coverage-r22/README.md)：新包daf55未启动，World7753；C16四基线及呈现缓冲隔离设计分开，真实交互仍开放。
