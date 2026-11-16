# BalloonSpace历史物理、接触与窗口尝试索引

整理日期：2026-11-16。范围是历史尝试的初步深入索引，供后续选定具体主题复核；它不代表重跑旧实验或全量原始资料审计。

## 工作范围与证据等级

- 复用主agent采集的`commits.jsonl`（3,201条提交元数据）和`refs.json`（202个branch heads；总计1,626个ref条目，混有tree/commit等类型）。没有重新全量拉取或哈希Git对象。逐条提交以原生Git提交OID识别；仅对当前1.5.17构建相关OID，按保全收据给出分开的映射；不将其推广成完整提交历史改写对照。
- 人工方案入口：[SCHEME-OVERVIEW.md](~/Documents/Dev/BalloonSpace/docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:1)、[DEEP-HISTORICAL-REVIEW.md](~/Documents/Dev/BalloonSpace/docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:1)、[local-experiment-lessons.md](~/Documents/Dev/BalloonSpace/data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:1)和[GOALS-AND-ACCEPTANCE.md](~/Documents/Dev/BalloonSpace/docs/reviews/external-audit-20261114/GOALS-AND-ACCEPTANCE.md:1)。这些是历史方案归纳，很多实验本轮没有复跑；按其明确输入和结论限定外推。
- JSON索引现分两层：17个主题概览和69条逐尝试leaf。leaf逐条写方法epoch、输入条件、观察、采用状态、来源、提交OID/变更路径和未知项。提交标题只作定位，不作为实验结论。
- 已抽查源文件和记录的重点范围：初代算法设计；2.x重构/接触分离原型；窗口N4/F1-F4与workflow5/6/7；Q82局部充盈；外部审计Solution A的分步骤checkpoint。没有运行测试、构建、App或产品验证。

## 路线分组与目前可下的结论

### 1. 1.x初代物理与局部修复

初代2D模型用材料压力曲线、气体平衡面积、腔内约束、局部膜跨度、三态形状目标和XPBD式投影。A-E和Python参考、早期单元测试、20/60/200球密排是当时的局部数值/容量证据。`docs/physics-algorithm-design.md:1-16`给出模型目标及明确近似；`:121-138`记录单轮投影及后来多尺度局部刚度；`:162-176`分列接触、自碰撞、密排和退避。

开发记录也明确列出被放弃的具体求解尝试：逐边非线性张力在单轮投影下残差按硬度而非力平衡分配，产生边拉伸不均/发散；腔级周长约束会激发面积几乎不变的锯齿模态，在少数子步内发散。失败原始数值数据部分没有保留，所以这些是文档限定的历史反例，不是本轮独立复现。参见`docs/physics-algorithm-design.md:138`。

9月15日多尺度跨度把2cm按压所需力由0.08N变为20N，是该刚度场景的明显改进；它没有闭合气嘴挤压、非凸自接触、球间接触等其他问题。`docs/development-guide.md`的决策79及决策122、123分别记其范围和后续反例。

### 2. 1.x接触、气嘴和退避因果修复

历史问题并非一个统一的“碰撞bug”。自体轮廓穿越后，单纯正距离近场排斥可能没有恢复侧别；外法向半空间判据又可能制造假接触。决策122改为检查相邻轮廓边的真实相交、累加候选修正，另用环距门槛避免把合法凹折当缠绕，见`docs/development-guide.md:512`。气嘴挤压、颈部拉伸和翻转恢复则在9月19日另行合并，原提交说明列出round颈根扩张、主腔面积约束向颈部挤出、翻转兜底形成极限环三种独立根因，不能合并成“自碰撞修好”。

窗口退避也有独立路径：球间接触曾未被记录到frameContacts；遮盖触发过早会让用户看不到变形；位置平移式drift-out可把窗口满屏时的球压回去，速度又不反映这次位移。决策133、134、147、216记录了具体修正和未解边界，见`docs/development-guide.md:533-563`与`LOCAL-SCHEME-SOURCE-CORPUS.md`决策216段。当前相关用户验收要求把普通窗口压挤形变与高风险最后退避区分，参见`GOALS-AND-ACCEPTANCE.md:12-17`。这些局部修复不等所有窗口/多球/恢复已通过。

### 3. 2.x统一能量和接触求解器重构

9月19日起研究目标是减少帧尾多个位置修正互相抵消，使材料、气压、接触、抓取在共同求解器里协同。早期文档是候选设计；9月21日明确“精确全局求解路线停止推广”，转为阶段原型。`solver-principles-2026-09-19.md:1-9`标明此状态；`:86-94`与`:120-138`明确接触互补、非线性残差与不收敛拒绝条件。`solver-strategy-review-2026-09-19.md:11-25`纠正了“面积约束和膜冲突”早期归因：决策97补回多尺度约束后，20N凹陷明显改善；已有implicitArea候选是收益中性，不能声称该方向从未做过。

之后出现多种独立材料族：local-shape/common-X、同步Gauss-Newton、sharedCavity、compression-resistant材料、边界积分/法向Hessian、真实材料惯性及内部耗散。`SCHEME-OVERVIEW.md:18-32`和`local-experiment-lessons.md:17-21`给出条件化汇总：有些round/treble短轨通过；Notes大外力失败、sharedCavity孔/凹口接触失败、耗散候选有正功反例或抓力上升。单个路线短门不能推导完整充放气、多球窗口或App行为通过；各路线也不能因未采用被标记为“物理错误”。

### 4. 数值病态、接触分离和离散积分

面积加权接触在真实冻结Notes帧中约1.68e18N/m主导系数造成直接矩阵分解失败。接触Schur分离保持原能量，在冻结帧成功得到有限方向与残差；但接入动态Notes后出现抓点只移动约54.9mm/200mm、抓力峰值约7.26kN，outer预算耗尽且释放仅恢复约0.003mm。证据见`v2-contact-separated-solve-2026-09-22.md:5-58`。结论严格限于：代数表示解决了该冻结矩阵的数值问题，动态用户行为没有过门。

后续边界积分候选试图降低内部三角离散导致的网格依赖；固定共线细分的一致性和部分局部门有改善，其他保持样本停滞，跨SVG分辨率的一般性仍未知。`local-experiment-lessons.md:18`、`SCHEME-OVERVIEW.md:24-25`列出了限制；相应原型/记录提交见JSON索引。

### 5. 单腔/局部充盈Q82与窗口世界恢复

Q82的目标是保统一单腔气量，同时让局部材料参考呈现充盈前沿和软颈时序。它不是“多腔压力复制”。短段曾形成Notes/Bunny局部顺序证据，但逐顶点目标反向、逐三角目标偏移，完整放气在特定网格和预算下以`seedTriangleInfeasible`拒绝；参见`DEEP-HISTORICAL-REVIEW.md:5-9`和`CLOUD-SCHEMES-AND-GOALS.md:39,65`。这只排除该实现版本/该输入的完整循环通过，不排除用户提出的局部充盈目标。

World2的N4和F1-F4机制处理多体窗口、冻结岛和恢复。部分低层夹具/离屏过程有恢复；真实双窗移动记录窗口自身交错35.48mm、回程接触为空，24次产品冻结没有真实触发F4。参见`DEEP-HISTORICAL-REVIEW.md:11-15`、`local-experiment-lessons.md:23`。这不同于10/30 workflow6的用户取舍：新窗深压可直接退避；workflow5 JSON整帧快照成本过高，workflow7的方案a未解决gate2。它们都不构成普通窗口挤压体验验收，见`SCHEME-OVERVIEW.md:35-37`。

### 6. 10月底液体候选与11月Solution A

10/28-29 Liquid路线存在大量性能/材料/接触候选分支；10/29 `Integrate liquid unified bulk candidate`改变了Package配置和所选源码宏，但提交行为不能概括为所有优化候选都合入或产品已验收。专题表记录了组件收益、释放拒绝、未净提速、局部App短门等各自条件，当前候选需追source pins和交付物。参见`CLOUD-SCHEMES-AND-GOALS.md:39-41`与JSON对应条目。

11/13用户负验收早于11/14 Solution A修复，不能用于判定后续候选失败。Solution A应按三类报告分开：未优化初始基线（1.5.16旧候选）dual treble+donut 44.66-44.81 Core-eq fps；Checkpoint2 Release verification（1.5.16 build42，180帧/四子步）treble+donut95.96、round+bunny188.75、cookie274.43，另有移动窗口变形比0.8074/51帧后退避；Checkpoint6 Release42的单独报告给出cookie215.99、round+bunny136.51、treble+donut70.87，三窗300帧无锁死且Core step19.09ms，另测live App 2秒120 ticks。不同checkpoint/source/harness数字并列保留，缺少同条件复算依据时不把差值称为性能回退。随后1.5.17 build43 continuation在180帧/四子步下测得cookie277.22、round+bunny184.23、treble+donut95.08 Core-eq fps；七族静态资产门0拒绝，Bunny充气120帧0自交；移动窗样本normal层先接触、挤压后51帧退至behind，变形比0.807。Core-eq不是屏幕FPS。1.5.17交付回执明确「实际拖拽手感待用户使用时确认」，所以源码基线已确认但整体手感未签收。来源见`solution-a/README.md:44-48,67-102,153-196,209-213`和build43 continuation收据；源映射和348输入关系见`solution-a/CURRENT.md:3`、项目`FINAL-REPORT.md:8-9`。

### 7. 有限预算XPBD与normal-rest局部形态候选

9/21的真实资产XPBD短原型有明确边界：Round/Treble、三态资产、有限子步与真实SI抓点，但未接内容物质量，静态压力和材料预张力不平衡，也缺独立最大伸展约束。本轮恢复/复核的是README和条件，不是历史运行结果。故不能把失败写成“XPBD路线已证伪”，也不能把当年1%颈增长等工程报警升级成当前用户验收条件，见`DEEP-HISTORICAL-REVIEW.md:63-66`。

Normal-rest/normal-slack和local-shape/common-X是随后独立的候选：normal-slack让normal静置成立，但Treble短充气使孔缩到初始6.17%并真实交叉；local-shape有限拖拽里有局部形变/衰减，扩展12场景仅4条完成，完整放气仍首步反向/交叉。报告明确尚未隔离完整循环根因。精确范围见`LOCAL-SCHEME-SOURCE-CORPUS.md:964-966`、`SCHEME-OVERVIEW.md:19-20`与`v2-behavior-prototype-2026-09-21.md`。

### 8. 颈部能量、形状/压力分离和作者三态

颈的局部软区、face-only均匀材料、压力与形态参考分离、作者SSF并非一个方法的前后版本。face-only在有限颈/短循环通过，但Notes固定支撑释放更快，未过产品手感；shape-pressure在Round/Treble 270帧周期无stop/cross/invert并放空恢复，Treble孔面积却normal至max增加70.59%，没有实现期望的缩孔。精确数字、适用范围见`HANDOFF-REGISTER.md:264,1541,1663-1665`及`SCHEME-OVERVIEW.md:26-27`。作者几何来源与物理通过也分属不同门。

### 9. 惯性和耗散

真实Notes质量/空气阻力和材料内部耗散针对删重膜边后的释放不足。质量分配改善该输入的首帧响应；有限Green应变差的离散正功反例使其被否；冻结起点应变率反例耗散符号正确，384帧Notes轨迹的末速度/残余形变改善但抓力峰增大，末态速度仍非零。参数未标定真实乳胶，跨形状、窗口和用户手感未知。参见`DEEP-HISTORICAL-REVIEW.md:68-76`和`SCHEME-OVERVIEW.md:28`。

### 10. 独立岛性能

bounded独立岛并行有产品接入提交，报告限定每接触岛联合串行；配对/状态一致性局部成立。2.1的World更新和presented drawable只有约27.5-29.7/29-31次每秒，是持续低速，不是整体性能通过。来源`DEEP-HISTORICAL-REVIEW.md:26-29`、`SCHEME-OVERVIEW.md:31`。该机制的采用与产品FPS目标是否通过是两个结论。

### 11. 水球/液体压力与水位

9/18的1.x修复针对明确的物理记账错误：液体按体积记、摩尔数为0，而旧`equilibriumPressure`在`n ≤ 0`直接回0，导致气嘴解结喷射分支不触发；同批记录多腔液面不流动。该提交记载12套件83项通过，证明对应软件回归，不等完整水球模型。10月底Hydrostatic路线另有App8交付和拓扑复用优化；方案总览仍记载水球拖动、像素水位、闭合停流局部成立，排空51.6秒/9次复位及重量外形/液体完整模型未闭。见`SCHEME-OVERVIEW.md:33`及09/18轨七提交`cbb8d6be...`、10/28 Hydrostatic提交。完整复核需再读各水球/hydrostatic原handoff，不能以局部App渲染或测试集代表物理通过。

## Git分支/主题覆盖概览

refs.json中202个branch heads并非202种物理方案。顶层namespace计数为85个`codex/`、50个`claude/`、20个`perf/`、9个`candidate/`、3个`verify/`、3个`release/`，另有3个`diag/`、3个`fix/`、2个`design/`、1个`main`、1个`wip/`、1个`external_audit_solutions`、1个SVG候选及20个`worktree-agent-*`。细分看41个`claude/v2*` heads、65个`codex/v2*` heads、3个`codex/q*` heads、9个`candidate/liquid*` heads、20个`perf/liquid*` heads、3个`verify/liquid*` heads；细分项有重叠，不能加总。头部间也可能有祖先/重复，不能当独立方案数。其他明显相关主题还有`wip/retreat-and-notes`、`codex/boundary-local-projection`、`codex/v1-*`、`release/*`和`worktree-agent-*`。JSON索引优先选有文本结论/场景的提交，不以每个head名逐一建方案。


### 12. 11/14 Solution A与1.5.17 build43

时间顺序需要按具体包拆开：11/13用户反馈发生在Solution A修复之前；11/14先有Solution A的1.5.16 Step2/Step6旧checkpoint，随后又有1.5.17 build43 continuation。1.5.16初始未优化baseline dual treble+donut为44.66-44.81 Core-eq fps；Checkpoint2优化后release harness treble+donut为95.96、round+bunny188.75、cookie274.43；Checkpoint6另测三窗300帧Core-eq52.4及重叠窗通过。不同checkpoint条件分列，不能混成一个指标；最终1.5.17 build43报告来自`continuation-verification.json`：同一harness 180帧/4子步，cookie快拖277.22 Core-eq fps、round+bunny184.23、treble+donut95.08；七族静态资产门0拒绝，Bunny动态充气120帧0自交；移动窗口样本正常层先接触、挤压后51帧退至behind，变形比0.807。交付说明标注Release build43、1.5.17，最终用户接受状态写明「实际拖拽手感待用户使用时确认」。来源映射分开记录：1.5.17候选`f175e8d15e709a3cd3a952e0e000af1b58335e35`映射到`external_audit_solutions`头`c853baa484b33e4fcf14dd9d6d9c0263889e424e`；清理前`c3df95ef744bf1d7206fb28b5f2c0d83893c0c4b`映射到活动主树`3a8b386afbd4023933ee13fd1de07ddda8268a10`。两份仓库快照不同，但348项构建输入相同。用户确认保留1.5.17源码基线，确认的是代码身份；整体手感和更广泛产品验收仍按receipt待确认。具体路径见`solution-a/continuation-summary.json`、`continuation-verification.json`、`continuation-delivery.json`、`continuation-source-changes.json`、`CURRENT.md`及项目`FINAL-REPORT.md:8-9`。

### 主要命名分支快照（ref映射）

下面OID取自`refs.json`中的branch head，只说明该命名引用指向哪里；不说明分支中所有历史提交均成功、已合入或采用。

|主题|branch head|head OID|
|---|---|---|
|早期v2整体行为核|`codex/v2-behavior-kernel`|`c7e9fba9bd81a211b047c3cd6c49ce2d19e36e44`|
|早期v2行为探针|`codex/v2-behavior-probe`|`55d419397d925d8111aa754c8057eef947081b34`|
|v2产品/World2接线|`codex/v2-world-product-bridge-2026-09-26`|`85a67301c700a5a4357ccd38750f2c908992548e`|
|v2世界接触合同|`claude/v2-world-contact-2026-09-23`|`7c7ea1de0c6b5d84dbf18a9476d617bb23bc958d`|
|v2接触边界积分|`codex/v2-contact-boundary-kernel-2026-09-23`|`383cb0c3a4d981363a4ee3919615b15fefa2ef62`|
|Q82局部充盈设计|`claude/v2-localfill-design-2026-09-24`|`5bdd2d2d69f2fa9ee83c8d79f89e30a68223e973`|
|Q82七形状适配|`codex/q82-adapter-seven-shapes-2026-09-27`|`98342a68a8fa0de0b4d6adc68feff03771d5982a`|
|旧退避与Notes调查|`wip/retreat-and-notes-2026-09-17`|`efc1216ebce86f8cc8382442ac13107e4f023cac`|
|边界局部投影|`codex/boundary-local-projection-20261002`|`5350c599dae697e6604ded76ad2d9d035c529ae0`|
|液体native下一候选|`release/liquid-next-native-20261028`|`ab39bbd587f4526b2b246f70f3bb83b8d21774c9`|
|Solution A分支|`external_audit_solutions`|`c853baa484b33e4fcf14dd9d6d9c0263889e424e`|
|当前main ref|`main`|`4f0bdf3722fc0d25f6453128ec930ef88c39d102`|

## 尚未逐条整理的主题与缺口

以下项目仍留作后续细化，不能在本索引中默认为失败或已被排除：

1. normal-rest、normal-slack、local-shape、common-X及sharedCavity已有逐尝试切片；原始每帧产物与每个branch的完整逐文件谱系未建立，个别OID由handoff提及或没有在核心commit索引中明列。
2. 液体压力、流动、部分排空、重力抓取与共享界面：现有总结说局部水位/闭合停流成功，但排水耗时、重量外形和完整液体模型未闭；需逐个原handoff区分版本。
3. 释放惯性、空气阻力、有限Green耗散、冻结应变率耗散：已引用小范围核心结果，尚未把每个源文件、边界条件及所有反例逐OID列完。
4. 9/23颈部方案中face-only、shape/pressure separation、SSF已有独立leaf；轴向功、逐材料分项和全部局部颈几何差分仍需拆成更多叶，不能从三态周期通过推导统一颈已验收。
5. 10/20-29短颈、加气与3D艺术/独立物理：用户艺术批准、数值候选、模型加载和实物材料标定是不同事实；需单独按源码/资产版本和用户消息逐项建链。
6. 11/14之后云端方案和11/15现行1.5.17源之间的逐文件来源对应未在本轮完成；Git提交祖先、branch名都不能代替source pins/合入收据。
7. 本轮没有逐读2247份调查Markdown；主报告明示其多为标题/哈希索引，个别链路缺失，详见`local-experiment-lessons.md:56-61`。若后续决策依赖某个被聚合压缩的数值或原始反例，应按所列主题路径回读该专题原件；不能把本索引当作全历史语义审阅。

## 逐尝试leaf记录

共69条。目标是中文检索摘要：原文明确的按原文概括；原文未单列的标「路线继承 + 本次具体问题」，不冒充独立用户目标。

### p1-reference-ae

- **主题与epoch：** `legacy-p1-physics`；P1 reference A-E / 2026-09-14
- **目标：** 建立BalloonCore软体内核的A-E数值基准，并核对Swift与Python参考结果。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:1-8,38-69
- **方法：** Compare calibrated latex pressure and ring XPBD trials A-E in Swift against Python reference outputs.
- **输入条件：** Named A-E numerical reference conditions, early P1 core; not current App behavior.
- **观察：** P1 records say A-E agreed with Python within documented precision and were rerun unchanged after later P2/P3 edits. This is a reference-path numerical check.
- **采用状态：** Historical reference suite; only the reference conditions are covered.
- **证据来源：** `docs/physics-algorithm-design.md:1-8,38-69`；`data/tests/p1-reference-comparison.md`；`docs/development-guide.md:235`
- **提交OID：** `04d035f4ba5595e3d178b27acf4179b25e79ab3c`, `84c312e8baeedefc98340c169e2c684f36f80433`, `15ff5fb2d460b3aace0822d5f7da08fb4d40792b`
- **变更路径：** `PROJECT_MAP.md`, `PROJECT_STATUS.md`, `Package.swift`, `Sources/BalloonCore/DefaultDerivation.swift`, `Sources/BalloonCore/GasEnvironment.swift`, `Sources/BalloonCore/GeometryExtras.swift`, `Sources/BalloonCore/LatexLaw.swift`, `Sources/BalloonCore/PhysicsConstants.swift`
- **未知/边界：** Not current App or user-feel acceptance.

### p1-edge-nonlinear-tension

- **主题与epoch：** `legacy-p1-physics`；early P1 alternative
- **目标：** 未单独记录；继承所属路线目标「形成独立可复核的2D软气球内核、参考A-E和世界物理；之后在实时约束中维护膜、面积、形状、接触及气体。」。本leaf具体检验：检查逐边非线性张力在单轮约束投影下能否分配正确的力平衡。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/physics-algorithm-design.md:138
- **方法：** Apply per-edge nonlinear tension constraints with edge-specific secant stiffness.
- **输入条件：** Single projection round in high-stiffness regime k*dt^2/m >> 1.
- **观察：** Residual distributed by stiffness instead of force balance; chamber edge lambda ranged from 1 to 2 times mean and pressure diverged at cap.
- **采用状态：** Explicitly excluded in the selected historical design; failure record is documentation only.
- **证据来源：** `docs/physics-algorithm-design.md:138`
- **未知/边界：** Original failure trace not retained.

### p1-perimeter-scalar

- **主题与epoch：** `legacy-p1-physics`；early P1 alternative
- **目标：** 未单独记录；继承所属路线目标「形成独立可复核的2D软气球内核、参考A-E和世界物理；之后在实时约束中维护膜、面积、形状、接触及气体。」。本leaf具体检验：检查腔级周长约束能否保持光滑扩张而不激发锯齿模态。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/physics-algorithm-design.md:138
- **方法：** Constrain scalar chamber perimeter, sequentially or with coupled 2x2 solve.
- **输入条件：** Smooth expansion mode and short-wave wrinkle mode, four substeps.
- **观察：** Smooth mode matched analytic pressure, but the area-preserving short-wave perimeter increase mode was excited and diverged within four substeps.
- **采用状态：** Explicitly excluded in the selected historical design.
- **证据来源：** `docs/physics-algorithm-design.md:138`
- **未知/边界：** Original failure data not retained.

### p1-hard-area-equilibrium

- **主题与epoch：** `legacy-p1-physics`；P1 selected area route
- **目标：** 以腔面积平衡约束承载气体可压缩性，避免重复施加气体柔度。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:113-115,128
- **方法：** Use gas/material equilibrium A_eq as a zero-compliance hard chamber-area target; do not add separate gas compliance.
- **输入条件：** Low ambient pressure and shared-vertex throat areas are noted edge cases.
- **观察：** A_eq already contains compressibility; extra compliance double-counts and can weaken at low pressure. Multiple throat area constraints can introduce order residuals and false pressure.
- **采用状态：** Integrated into the historical 1.x design, not a verdict on later shared-cavity models.
- **证据来源：** `docs/physics-algorithm-design.md:113-115,128`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### p1-contact-area-order

- **主题与epoch：** `legacy-p1-physics`；P1 experiment C
- **目标：** 确定接触投影与腔面积约束的次序，减少接触导致的腔面积损失。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:125-134
- **方法：** Compare contact-before-area with contact-after-area projection ordering.
- **输入条件：** P1 collision scenario using hard area constraints under repeated substeps.
- **观察：** Area retained about 20% when contact ran last versus 94-98% when contact ran first; remainder was attributed to gas compression. Residual penetration remained visible, so render projection was a separate correction.
- **采用状态：** Contact-before-area documented in selected legacy order; does not prove no penetration.
- **证据来源：** `docs/physics-algorithm-design.md:125-134`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### p1-multiscale-spans

- **主题与epoch：** `legacy-material-contact-and-shape`；decision 79 / 2026-09-15
- **目标：** 提升膜的局部凹陷刚度，同时保留气球整体形态恢复。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:126,140
- **方法：** Add coarse-to-fine membrane spans and bending constraints to supply local indentation stiffness.
- **输入条件：** 2cm press response plus legacy regression contexts.
- **观察：** Recorded press force changed from 0.08N to 20N; later decision records use this as local stiffness repair evidence.
- **采用状态：** Integrated as a targeted 1.x change; not all contact or subjective feel passed.
- **证据来源：** `docs/physics-algorithm-design.md:126,140`；`docs/development-guide.md: decision 79`
- **提交OID：** `11a4af47418fbb8bdd48df6268185eef5f92b54f`
- **变更路径：** `PROJECT_MAP.md`, `PROJECT_STATUS.md`, `Sources/BalloonCore/GasEnvironment.swift`, `Sources/BalloonCore/PhysicsSettings.swift`, `Sources/BalloonCore/PhysicsWorld.swift`, `Sources/BalloonCore/SoftBalloon.swift`, `Tests/BalloonCoreTests/CollapseResistanceTests.swift`, `Tests/BalloonCoreTests/SurfaceForceTests.swift`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v1-self-contact-distance

- **主题与epoch：** `legacy-material-contact-and-shape`；legacy contact rule before decision 122
- **目标：** 未单独记录；继承所属路线目标「修复过软局部形变、气嘴/结口/颈的挤压病态及膜穿越。」。本leaf具体检验：判断正距离自接触规则能否纠正已经穿越的轮廓。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/development-guide.md:512
- **方法：** Use positive distance/current separation normal for self-contact response.
- **输入条件：** Contour vertex-edge pair after crossing by more than capsule radius.
- **观察：** Decision 122 record says penetration becomes nonnegative after crossing and skips; inside band current normal can push further through.
- **采用状态：** Superseded for the described crossing failure by topological test.
- **证据来源：** `docs/development-guide.md:512`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v1-self-contact-topological

- **主题与epoch：** `legacy-material-contact-and-shape`；decision 122 / 2026-09-16
- **目标：** 用真实轮廓边相交判断并纠正自穿越，避免对合法凹折造假接触。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/development-guide.md:512
- **方法：** Detect actual adjacent contour-edge crossing with target edge; accumulate all candidate corrections and apply at frame end; add ring-distance gate.
- **输入条件：** Folded contours and multi-edge candidate sets; adjacent folds vs actual winding.
- **观察：** Record says outside half-plane tests create false contacts; nearest-edge-only misses crossings; ring-distance 8 avoids treating pressed adjacent folds as winding.
- **采用状态：** Integrated targeted repair, not broad product contact acceptance.
- **证据来源：** `docs/development-guide.md:512`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v1-window-trigger

- **主题与epoch：** `legacy-window-retreat`；decision 133-134 / 2026-09-16
- **目标：** 让窗口/球间挤压触发器先观察到真实球间压力和持续形变。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/development-guide.md:533-536
- **方法：** Feed balloon-ball normals into observations; require sustained squeeze and use one squeeze-width ratio threshold across squeeze/cover/crowding retreat.
- **输入条件：** Six balloons and 90%-cover window; 30Hz window snapshot still part of the path.
- **观察：** Recorded retreat cause changed from cover/crowding to squeeze; body reached area ratio 0.58 before retreat. One-frame snapshot still made first crush abrupt.
- **采用状态：** Targeted 1.x trigger correction; not multiwindow/recovery acceptance.
- **证据来源：** `docs/development-guide.md:533-536`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v1-window-drift

- **主题与epoch：** `legacy-window-retreat`；decision 147 / 2026-09-16
- **目标：** 修正窗口遮挡退避时的逃逸方向和刚体运动，避免球被位置校正推回。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/development-guide.md:562-563
- **方法：** Choose only in-bounds escape directions; if none exist, do not push against inertia; clamp deformation speed separately from rigid-body speed.
- **输入条件：** Actual screen bounds, window covering 96%, 1.2m/s throw, with no-window path as control.
- **观察：** Reported full-screen case advanced about 628mm after correction versus 635mm no-window; earlier position correction caused drift despite matched velocity.
- **采用状态：** Specific retreat path repair; ordinary window compression still separate.
- **证据来源：** `docs/development-guide.md:562-563`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-legacy-area-target

- **主题与epoch：** `v2-energy-solver`；behavior-prototype candidate 1 / 2026-09-21
- **目标：** 评估保留legacy静息边长的2.x候选能否通过真实资产短场景。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:7
- **方法：** Retain legacy unstretched edge lengths and asset-area target.
- **输入条件：** 12 short scenes.
- **观察：** 8/12 failed; cannot be the 2.x behavior candidate.
- **采用状态：** Rejected for that candidate epoch only.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:7`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-normal-rest-counterfactual

- **主题与epoch：** `v2-energy-solver`；normal rest-length counterfactual / 2026-09-21
- **目标：** 隔离normal真实静息长度对首候选漂移和交叉的影响。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:9
- **方法：** Change only membrane and neck rest lengths to actual normal geometry, holding other conditions and budget fixed.
- **输入条件：** Round/Treble, 60 normal frames without gravity.
- **观察：** 0 new true crossings; rigid-motion-removed RMS peaks 0.170/0.298mm. Supports limited diagnosis of legacy prestress contribution, not static equilibrium or full behavior.
- **采用状态：** Diagnostic only.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:9`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-normal-slack

- **主题与epoch：** `v2-energy-solver`；normal-slack candidate / 2026-09-21
- **目标：** 验证单向抗拉膜和随充气激活弯曲刚度能否保住normal形态并支持颈部充盈。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:11
- **方法：** Make membrane and neck tension-only, knot bidirectional elastic, fill smoothly activates bending stiffness.
- **输入条件：** Round normal-to-fill .6; Treble at t=.133s/fill=.553333.
- **观察：** Round neck length/root width change observed; Treble 2 true hole crossings and hole area fell to 6.17% of initial, stopping invalidTopology.
- **采用状态：** Rejected for that candidate; report explicitly rejects hiding with hole-radius cap.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:11`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:19`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-local-shape-short

- **主题与epoch：** `v2-energy-solver`；candidate-local-shape short precheck / 2026-09-21
- **目标：** 验证真实三角网格局部剪切形态能能否产生正常颈变化且保持拓扑。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:13-19
- **方法：** Replace angle row with per-triangle local 2D shear-shape energy; normal unstressed reference, tension-only membrane; rendered nodes become particles.
- **输入条件：** Round/Treble real assets; four initial prechecks, fill 0-.6 for 30 steps, no contact.
- **观察：** Four prechecks had no crossing/inversion; neck dimensions grew and Treble hole area +3.96%; math 17/17. Particle/mass/row counts changed, so not a single-factor comparison.
- **采用状态：** Bounded diagnostic only, no material calibration or full cycle.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:13-19`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-local-shape-expanded

- **主题与epoch：** `v2-energy-solver`；candidate-local-shape expanded / 2026-09-21
- **目标：** 检验local-shape在完整放气启动和扩展行为场景中的拓扑与恢复。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:31-37
- **方法：** Run same per-triangle local-shape model on expanded trajectories.
- **输入条件：** 12 expanded scenes; complete deflated-start cycle; separately 20mm fixed-opposite-end drag for 165 steps.
- **观察：** Expanded set 4/12 completed and 8 stopped invalidTopology; complete no-contact cycle crossed/inverted at first deflated step. Separate Round/Treble drag cases completed with local deformation/decay.
- **采用状态：** Not overall behavior pass; failure cause not isolated.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:31-37`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-common-x-fill

- **主题与epoch：** `v2-energy-solver`；common X(fill) body experiment / 2026-09-21
- **目标：** 验证共同参考几何X是否能减少首步失败并支持局部填充/拖动形变。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:21-37
- **方法：** Derive each triangle Dm and target area from same reference X; cancel fill scaling in shape coefficient; do not move physical vertices.
- **输入条件：** First fill steps and 12 trajectories, roughly 49 seconds; separate fixed-opposite drag controls.
- **观察：** Common X eliminated some first-step failures; normal-Dm same-area Treble still crossed. Expanded set 7 reached last frame, 5 failed; Treble frame3 crossed; all 4 ground scenes failed; isolated drag controls showed local deformation/decay.
- **采用状态：** Research-only; distinct from local-shape and later synchronous material step.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:21-37`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-sync-gauss-newton

- **主题与epoch：** `v2-energy-solver`；decision 257 synchronized material step
- **目标：** 验证同一步Gauss-Newton能否改善局部材料候选的收敛与计算耗时。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:46-48
- **方法：** Use same-step Gauss-Newton and Accelerate sparse Cholesky; reuse structural/symbolic analysis only inside a step.
- **输入条件：** Treble f3 crossing counterexample and 10 localCells trajectories.
- **观察：** Treble f3 counterexample disappeared; localCells 10/10 reached last frame with zero stalled/failure/cross/invert. Outer CPU roughly halved but wall fell only 4.64%, not frame cost half.
- **采用状态：** Independent data prototype; not product acceptance.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:46-48`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-shared-cavity-rank-one

- **主题与epoch：** `v2-gas-shared-cavity`；decision 257 sharedCavity
- **目标：** 用单份净面积压力替代逐cell面积能，检验单腔结构和真实形态。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:50
- **方法：** Replace per-cell area energy with one net-area energy, sparse K plus rank-one solve.
- **输入条件：** Round first three frames; Treble f2 concave body; radial drag not run in that checkpoint.
- **观察：** Round initial frames normal; Treble two outer-body notch crossings, zero material reversal; self-contact cause not isolated.
- **采用状态：** Default-off research method; does not refute single-cavity requirement.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:50`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:22`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-shared-cavity-selfcontact

- **主题与epoch：** `v2-gas-shared-cavity`；decision 258 self-contact augmentation
- **目标：** 在sharedCavity候选中加入自接触/CCD，观察接触和释放路径是否可继续。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:52-55
- **方法：** Add self-contact/CCD and separately repair static-gap tolerance/cache.
- **输入条件：** Treble first 2-3 frames; Round/Treble radial drag; sharedCavity+barrier release.
- **观察：** CCD eliminated Treble crossing in first two frames and both shapes completed three frames; sharedCavity radial drags stopped at release f51 (round rank-1 flattening, Treble positive-gap false stop). Cache reuse sped a three-frame local test, not App performance.
- **采用状态：** Local diagnostic only; full shared-cavity gesture remains incomplete.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:52-55`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-compression-resistant

- **主题与epoch：** `v2-contact-conditioning`；decision 259 compression-resistant material
- **目标：** 替换材料形态能，检查圆形/treble局部响应能否改善而不使Notes失效。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:56-61
- **方法：** Replace old shape energy with compression-resistant energy and detF gate.
- **输入条件：** Round/Treble radial drag 165 frames and inflation first three; Notes fixed-support 200mm force gesture.
- **观察：** Round/Treble drags and early inflation completed without crossing/reversal; Notes disabled branch crossed at f4, barrier stopped factorizationFailed f5, without hold/release.
- **采用状态：** Did not solve Notes behavior; not product default.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:56-61`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:23`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-area-weighted-contact

- **主题与epoch：** `v2-contact-conditioning`；decision 260 areaWeightedBarrier
- **目标：** 改变接触势能面积权重，检验Notes受压拖动的分解问题和轨迹。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:62-66
- **方法：** Change contact barrier weighting to material-area weighted form, holding compression-resistant/sharedCavity/Notes protocol.
- **输入条件：** Notes fixed-support 200mm drag, same f5 baseline and later f9; postchecks not run after stop.
- **观察：** Old barrier stopped f5; areaWeightedBarrier stopped f9. Before stop no crossing, but 1010.95N peak grip and 20.219mm follow error; did not finish move/hold/release. Frozen active-contact coefficient about 1.68e18N/m.
- **采用状态：** Not anti-crossing or release pass; unique root cause unknown.
- **证据来源：** `docs/handoff/v2-behavior-prototype-2026-09-21.md:62-66`；`docs/handoff/v2-contact-separated-solve-2026-09-22.md:5-9`
- **提交OID：** `1bd13c6b43855fb1282d354fde93923eb4a43c1f`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-energy-scale/NotesContactEnergyScaleMain.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-energy-scale/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-energy-scale/environment.txt`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-energy-scale/failure-comparison.svg`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-energy-scale/make-failure-svg.py`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-energy-scale/protocol.json`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-energy-scale/results.json`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-contact-schur-freeze

- **主题与epoch：** `v2-contact-conditioning`；decision 261 Schur representation / frozen frame
- **目标：** 在固定Notes接触状态下把接触项从大稀疏矩阵分离，验证数值分解。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-separated-solve-2026-09-22.md:5-48
- **方法：** Keep energy/gradient/PSD approximation but factor sparse K0 separately from active contact and shared-area rows using small Schur system.
- **输入条件：** Notes frame9 frozen positions, velocity zero, 3 contact rows plus area row.
- **观察：** Original matrix cached/fresh numeric factorization failed; separated K0 and 4x4 system factored, 15/15 checks and finite direction. Numerical representation demonstrated on frozen state only.
- **采用状态：** Bounded numerical result, not dynamic behavior.
- **证据来源：** `docs/handoff/v2-contact-separated-solve-2026-09-22.md:5-48`
- **提交OID：** `726099643e66b5f155c5c958515c5601410502b1`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/KernelTests.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve/omit-contact-negative-control.patch`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve/red-green.log`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve/reversed-jz-negative-control.patch`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-contact-schur-dynamic

- **主题与epoch：** `v2-contact-conditioning`；decision 261 Schur representation / dynamic
- **目标：** 验证冻结帧Schur分离在真实Notes移动、保持、释放路径中是否可用。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-separated-solve-2026-09-22.md:50-58
- **方法：** Apply same representation in independent prototype without extra iterations, regularization or skipped frames.
- **输入条件：** Notes 12-frame prefix and 384-frame 200mm move/hold/release; Round/Treble postchecks.
- **观察：** Topology/numerical gates passed; Notes behavior failed: grip moved 54.85mm of 200, peak grip 7257N, hold/release deformation nearly unchanged, 16 outer iterations exhausted.
- **采用状态：** Not a Notes behavior pass; no product adoption.
- **证据来源：** `docs/handoff/v2-contact-separated-solve-2026-09-22.md:50-58`
- **提交OID：** `726099643e66b5f155c5c958515c5601410502b1`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/KernelTests.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve/omit-contact-negative-control.patch`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve/red-green.log`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve/reversed-jz-negative-control.patch`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-contact-distance-precision

- **主题与epoch：** `v2-contact-conditioning`；decision 262 geometric distance correction
- **目标：** 确保接触距离梯度与CCD使用同一个几何法向/距离定义。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-separated-solve-2026-09-22.md:82-86
- **方法：** Use cross-product interior point-edge distance and perpendicular unit normal; retain direct point-point endpoint distance, leave other model parameters unchanged.
- **输入条件：** Frozen Notes frame384 Decimal control then dynamic Notes gesture.
- **观察：** Old formula mismatch with CCD geometry was caught; Decimal old 3/3 red, new 3/3 green, math regression 47/47. Dynamic Notes then stalled at hold f42 before release; no new radial/inflation checks.
- **采用状态：** Corrects distance/gradient consistency only, not overall behavior.
- **证据来源：** `docs/handoff/v2-contact-separated-solve-2026-09-22.md:82-86`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-contact-curvature-a-b

- **主题与epoch：** `v2-contact-conditioning`；decision 263 offline curvature candidate
- **目标：** 未单独记录；继承所属路线目标「处理极近接触行与材料/面积项尺度差距造成的分解失败，同时保持原力学模型。」。本leaf具体检验：离线判断补入距离几何曲率是否能改善Notes保持阶段的卡滞。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/handoff/v2-contact-separated-solve-2026-09-22.md:86
- **方法：** At frozen f42 state, add analytic 2x2 positive curvature low-rank row with zero first derivative.
- **输入条件：** One frozen stalled Notes state; proposal not yet dynamically tested in the source excerpt.
- **观察：** Handoff marks approved offline A/B design and explicitly says no new dynamic result at that point.
- **采用状态：** Outcome unknown beyond that dated evidence; do not label pass/fail.
- **证据来源：** `docs/handoff/v2-contact-separated-solve-2026-09-22.md:86`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-contact-boundary-integral

- **主题与epoch：** `v2-contact-conditioning`；decision 266 boundary-integrated contact prototype
- **目标：** 构造对边界网格细分更稳健的接触积分，并检查复杂轮廓的有限动态响应。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-discretization-review-2026-09-23.md:1-39
- **方法：** Replace triangle-area weight and repeated point-edge sum with normal-reference boundary quadrature, shared-vertex correction and full force/Hessian projection.
- **输入条件：** Fixed h=1e-5m; independent data kernel; Notes 12/384-frame gesture; Round/Treble 165-frame radial + first-three-frame inflation; also free-hang control.
- **观察：** Math 53/53 with two red controls. Bounded trajectories had no stop/cross/invert; Notes follow/hold succeeded in fixed support, but release first frame moved 80.09mm, peak force 7.67N; product feel unaccepted. Product Kernel unchanged.
- **采用状态：** Selected for data prototype only; no product adoption.
- **证据来源：** `docs/handoff/v2-contact-discretization-review-2026-09-23.md:1-39`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:24-25`
- **提交OID：** `41ee6be9b008a785a5a1a6c96466380fd07f1e25`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-contact-discretization-counterexample

- **主题与epoch：** `v2-contact-conditioning`；decision 265 discretization analysis
- **目标：** 识别三角网格和边界细分是否改变接触势能的离散权重。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-discretization-review-2026-09-23.md:5-19
- **方法：** Compare contact barrier weights and point-edge sums under interior-triangle and boundary-edge subdivision; do not swap area weights for edge weights alone.
- **输入条件：** Same outer geometry with an inserted triangle centroid; separate collinear boundary split and query point within dHat.
- **观察：** Triangle centroid reduced boundary vertex area share to 2/3; midpoint edge split doubled barrier energy/normal force. Formula counterexamples, not dynamic measurements; edge weights alone fix only first dependence.
- **采用状态：** Design constraint, not proven cause of current Notes failure.
- **证据来源：** `docs/handoff/v2-contact-discretization-review-2026-09-23.md:5-19`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-local-fill-linear-transport

- **主题与epoch：** `v2-gas-shared-cavity`；Q82 independent local fill transport / 2026-09-27
- **目标：** 未单独记录；继承所属路线目标「气球保单腔气体量，同时呈现局部充盈时序和软颈/形态；避免分区重复气压。」。本leaf具体检验：探索单腔气球中局部填充前沿与守恒气体输运的联合求解。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9
- **方法：** Prototype local-fill gas transport jointly with a linearized local-fill material response.
- **输入条件：** Notes region graph and specific Q82 trajectories; separate diagnostic allocation and physical World paths.
- **观察：** Records show early transport variants and bounded feedback tests; later source summaries mark local fill sequence evidence but note full cycle failures, so no universal improvement is inferred.
- **采用状态：** Research path; local fill remains default-off in summary.
- **证据来源：** `docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:29`
- **提交OID：** `60ff0150bbf6c7fcd0de498e0628b178edcb8baf`, `8b60ccb6d15da0f0a0f9eea5cda8d2ea2160e1ec`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/P3LFTransportNetwork.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/P3LFTransportProbe.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/results/q82-transport-conservation-short.log`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-2026-09-25/LFChainDiagnosis.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/results/gates-diag-q82-transport-graph.json`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/results/gates-diag-q82-transport-graph.txt`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/results/q82-notes-topology-short.log`
- **未知/边界：** Per-commit pair-specific metrics require reading the linked original handoff; not represented here.

### v2-q82-nonlinear-flow

- **主题与epoch：** `v2-gas-shared-cavity`；Q82 nonlinear local fill and conservative gas / 2026-09-27
- **目标：** 未单独记录；继承所属路线目标「气球保单腔气体量，同时呈现局部充盈时序和软颈/形态；避免分区重复气压。」。本leaf具体检验：检验非线性局部填充参考与守恒气流能否产生可接受的充气顺序。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9
- **方法：** Use nonlinear local-fill material response with conservative gas flow, then probe bounded material feedback.
- **输入条件：** Notes/Bunny allocation sequences; physical vs allocation replay, different trajectories/rates.
- **观察：** Sequence and allocation evidence exists; a full cycle later failed at seedTriangleInfeasible. These records do not establish complete gas/material closure.
- **采用状态：** Prototype/default-off; not user rejection of the local-fill goal.
- **证据来源：** `docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9`；`docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:39,65`
- **提交OID：** `a05b21b53ea9e444e4120560fafaffd8c973182f`, `a4c5f2545c25cf878bb2a7432d3ba08757180e15`, `92b4d9374ca5ff4a568fd1e6acd5074a5d55d62b`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-2026-09-25/LFChainDiagnosis.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-2026-09-25/run-gates.sh`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/P3LFTransportAllocation.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/results/gates-diag-q82-transport-graph.json`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/results/gates-diag-q82-transport-graph.txt`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/results/q82-notes-topology-short.log`, `PROJECT_STATUS.md`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-q82-world2-adapter

- **主题与epoch：** `v2-gas-shared-cavity`；Q82 allocator World2 adapter / 2026-09-27
- **目标：** 未单独记录；继承所属路线目标「气球保单腔气体量，同时呈现局部充盈时序和软颈/形态；避免分区重复气压。」。本leaf具体检验：把Q82分配器适配World2并检查七种资产的输入兼容性。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9
- **方法：** Port opt-in allocator into World2 and check adapter over seven Q67 assets.
- **输入条件：** Seven assets/shape adapter checks and a separate full deflation/inflation loop.
- **观察：** Adapter validation and allocator integration do not imply full cycle acceptance; subsequent vent-tail record lists 12 self-contact constraints and continuing red-control run 301/337.
- **采用状态：** Opt-in experimental World2 path; not default product fill.
- **证据来源：** `docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9`；`data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:20`
- **提交OID：** `ec0cd539005d28df9a5cb641264721339457e199`, `98342a68a8fa0de0b4d6adc68feff03771d5982a`, `b2b377e82d6df76d2b4f46cc4baa6812099865df`
- **变更路径：** `PROJECT_STATUS.md`, `Sources/BalloonWorld2/P3LFTransportAllocation.swift`, `Sources/BalloonWorld2/P3LFTransportNetwork.swift`, `Sources/BalloonWorld2/P3LocalFill.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/math/q82-package-port-build.log`, `docs/handoff/claude-v2-progress-2026-09-23.md`, `Tests/BalloonWorld2Tests/LocalFillAssetAdapterTests.swift`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-global-shape-pressure

- **主题与epoch：** `shape-pressure-neck-ssf`；decision 269 explicit shape-pressure separation / 2026-09-23
- **目标：** 分离艺术形态参考和气压面积目标，避免压力路径独自决定孔形与轮廓。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:987
- **方法：** Separate normal-above shape-material reference from raw shape-area target through an explicit global mode.
- **输入条件：** Round and Treble full 270-frame inflate/deflate cycles; static and three-frame gates separate.
- **观察：** Math 55/55; both cycles zero stop/cross/invert and deflation recovery. Treble hole area increased 70.59% normal-to-max, not the target shrink. User-facing art/feel not accepted.
- **采用状态：** Independent data Kernel; no 1.x/public product API or asset-format change in recorded decision.
- **证据来源：** `data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:987`；`docs/handoff/v2-shape-pressure-separation-2026-09-23.md`；`docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:1663-1665`
- **提交OID：** `9bacaf583f8dbbba2d260d72229ae109a73737ec`, `60ce6375c0a09a6bc78c7601fdda35d5ffa0fec9`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/actual-vs-raw-rigid-aligned.png`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/analyze-shape-pressure.py`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/compare-raw-shapes.py`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/cycle-analysis.json`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/plot-shape-pressure.py`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/raw-shape-comparison.json`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/round-key-contours.png`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-face-only-neck

- **主题与epoch：** `shape-pressure-neck-ssf`；decision 268 face-only uniform-neck material / 2026-09-23
- **目标：** 移除重复膜边约束后，检查统一面材料是否能让颈部合理伸长/变宽。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:264
- **方法：** Remove duplicated membrane distance-edge force and use uniform face-triangle material; retain knot cross-edge behavior.
- **输入条件：** Fixed normal reference, neck/static gate and 12-frame candidate; separate Notes fixed-support release comparison.
- **观察：** Limited neck gate passed and face-only neck dimensions grew; fixed-support Notes release was faster than target comparison and did not pass product feel.
- **采用状态：** Study candidate; not accepted as unified art/physics neck solution.
- **证据来源：** `docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:264`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:26`；`docs/handoff/v2-membrane-energy-and-pressure-2026-09-23.md`
- **提交OID：** `0e175ea79bc781232cb67e822874e66507982d33`, `bca90535e86135eb711f5c2e2a21c2147fdd2cc7`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/FaceOnlyNeckMain.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/domain-round.json`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/domain-treble.json`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/round-prefix-soft-neck-face.json`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/round-prefix-soft-neck-face.log`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/round-prefix-soft-neck-face.time`, `data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/round-prefix-uniform-face.json`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-n4-f1-f4-recovery

- **主题与epoch：** `v2-world-window-contact`；N4/F1-F4 automatic recovery / 2026-09-27..10-01
- **目标：** 让移动窗口下的World2接触失败可局部拆分、延后接触并恢复。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:11-15
- **方法：** Join contact islands and recover infeasible moving-window interactions via local splitting, frozen-island dissipation, deferred contact re-admission and aligned reference rebuild.
- **输入条件：** Actual two-window movement, 20mm/frame path, retreat and return; separate low-level fixtures and product freeze events.
- **观察：** Mechanisms and some cover-away/reapproach recovery exist; in recorded real path windows intersected by 35.477507mm and return contact stayed empty. Product had 24 continuous freezes without real F4 trigger.
- **采用状态：** Mechanism completion/low-level tests are not whole recovery acceptance; project summary records experiment/default-off scope.
- **证据来源：** `docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:11-15`；`data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:23`
- **提交OID：** `1cec703bcfc5b797caf7ff01d43f4a72b3be0d5f`, `0e4e08393296e2c2feb3d605cd0b24cc9a9dcc6d`, `61c14c2ed4b44473697117abd319010704066c5e`
- **变更路径：** `PROJECT_STATUS.md`, `Sources/BalloonCore/Obstacles.swift`, `Sources/BalloonCore/PhysicsWorld.swift`, `Sources/BalloonCore/WindowFrameInterpolation.swift`, `Sources/BalloonSpace/AppDelegate.swift`, `Sources/BalloonSpace/WindowTracker.swift`, `Sources/BalloonWorld2/World2FixedScene.swift`, `Tests/BalloonCoreTests/WindowFrameInterpolationTests.swift`
- **未知/边界：** Exact N4/F1-F4 handoff closes no broad current product behavior; retained acceptance limitations govern interpretation.

### workflow5-rollback

- **主题与epoch：** `workflow-56-7`；workflow5 / 2026-10-30
- **目标：** 为失败物理帧提供状态完整的最后回滚机制，避免整世界卡死。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:35-36
- **方法：** Snapshot Core frame in memory and rollback on failed step as last containment.
- **输入条件：** Frame-state rollback; JSON snapshot measured ~7.2ms; state coverage and retreat interactions separately considered.
- **观察：** Goal was preventing a failed island from pausing whole world. JSON form was too costly, and omitted-state/early-refusal/layer cases were separate.
- **采用状态：** JSON snapshot route not adopted; rollback must not replace normal contact response.
- **证据来源：** `docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:35-36`；`data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:23`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### workflow6-new-window-direct-retreat

- **主题与epoch：** `workflow-56-7`；workflow6 / 2026-10-30 user decision
- **目标：** 对新窗口深压执行预先退避，同时保留普通浅压的变形时间。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:10-12,35
- **方法：** Use direct retreat before solving for high-risk new-window/deep squeeze, with defined no-retreat exception; retire previous appearance ramp.
- **输入条件：** Explicit user decision about entering window; ordinary shallow squeeze/shape motion remains a distinct requirement.
- **观察：** Authorized risk tradeoff. This does not establish that joint solving is impossible, nor that ordinary squeeze should immediately retreat. User 11/13 complaint predates later build43 and is not a verdict on that later candidate.
- **采用状态：** Scope is the approved high-risk retreat path; normal squeeze behavior still requires evidence.
- **证据来源：** `docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:10-12,35`；`data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:35`
- **提交OID：** `8f3183ed227c3fc1c941054a064f89f1c2f4e83b`
- **变更路径：** `handover/external-agent-progress-20261030/PROGRESS.md`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### workflow7-zero-distance-gate

- **主题与epoch：** `workflow-56-7`；workflow7 / 2026-10-30
- **目标：** 定位零距离自接触和Newton冻结的失败类别。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:37
- **方法：** Pin/diagnose zero-distance self-contact and frozen Newton gate categories.
- **输入条件：** Flattened balloon, zero-distance self-contact and gate2 freeze diagnostics.
- **观察：** Recorded proposal A did not resolve gate2 and was not merged as a fix; it localized failure categories only.
- **采用状态：** No contact repair or product pass established.
- **证据来源：** `docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:37`；`data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:37`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v1-water-pressure-accounting

- **主题与epoch：** `liquid-water-multiphase`；1.x water track / 2026-09-18
- **目标：** 让按体积计量的水体能正确响应压力、解结排出和多腔流动。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:decision 199-era liquid track
- **方法：** Correct water bookkeeping where liquid volume inventory was paired with gas-mole pressure logic.
- **输入条件：** Water stored by volume with n=0; nozzle-open discharge and multiple fluid-region surfaces.
- **观察：** Recorded root: equilibriumPressure returned 0 for n<=0, so discharge branch dp>0 never triggered; water did not drain and multiple-region surface did not flow. A targeted suite passed after fix, limited to code regression.
- **采用状态：** Targeted liquid functionality repair; not complete water physics acceptance.
- **证据来源：** `data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:decision 199-era liquid track`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:33`
- **提交OID：** `cbb8d6be08973efc02c1b3c64d2ba9528f595265`
- **未知/边界：** Full exact scenario and later accepted scope need the corresponding liquid handoff.

### v2-air-drag

- **主题与epoch：** `inertia-air-dissipation`；decision 270 implicit quadratic drag
- **目标：** 比较隐式二次空气阻力对Notes释放运动的影响。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:68-71
- **方法：** Add implicit quadratic air drag to the v2 data kernel.
- **输入条件：** Notes release scenarios, including short comparisons and 384-frame path; drag coefficient not calibrated by shape.
- **观察：** Later evidence distinguishes mass contribution from drag-only response; drag was not the sole explanation for release support.
- **采用状态：** Research kernel, not proof of user feel or production adoption.
- **证据来源：** `docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:68-71`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:28`
- **提交OID：** `b8f97de72dc249f5d2e7cab55db76f6b5dcbb573`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/KernelTests.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/quadratic-air-drag/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/quadratic-air-drag/green.log`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/quadratic-air-drag/red-wrong-h.diff`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/quadratic-air-drag/red-wrong-h.log`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-material-mass-inertia

- **主题与epoch：** `inertia-air-dissipation`；decision 270 material inertia
- **目标：** 按材料区域分配内容物/空气附加质量，检验释放支撑与惯性响应。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:68-72
- **方法：** Distribute latex, contents and air-added mass using normal material area; remove uniform velocity decay in candidate comparison.
- **输入条件：** Notes initial state with 30.8432322g recorded normal inertia; four 40-substep comparisons plus 384-frame trajectory; air Cd .47 was a candidate assumption.
- **观察：** First-frame deformation improvement was mainly attributed to mass; long trajectory remained with nonzero endpoint velocity.
- **采用状态：** Prototype comparison only, not real-world parameter calibration.
- **证据来源：** `docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:68-72`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-green-strain-dissipation

- **主题与epoch：** `inertia-air-dissipation`；decision 271 finite Green-strain difference
- **目标：** 构造对有限形变耗散且对纯旋转无耗散的材料内阻。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:73-76
- **方法：** Use a finite Green-strain-difference dissipation potential intended to be nonnegative and zero for pure rotation.
- **输入条件：** Counterexample F0=I and F=.8R60 degrees plus Notes trajectory.
- **观察：** Discrete work was positive (+.0864) on the counterexample, so that discretization was rejected.
- **采用状态：** Rejected for this discretization.
- **证据来源：** `docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:73-76`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-frozen-strain-rate

- **主题与epoch：** `inertia-air-dissipation`；decision 271 frozen-start strain rate
- **目标：** 用冻结起点应变率构造稳定耗散并检验Notes释放恢复。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:73-76
- **方法：** Use frozen-start linear strain-rate dissipation with PSD Hessian.
- **输入条件：** Same counterexample and Notes 40-step/384-frame trajectory; tau0=.04s not calibrated.
- **观察：** Counterexample work negative (-.72); Notes residual speed/deformation improved, but residual velocity remained and peak grip force rose.
- **采用状态：** Bounded research candidate, not 1.x adopted product route.
- **证据来源：** `docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:73-76`
- **提交OID：** `18601d80a2775d029cb95001d39c5e438816f457`
- **变更路径：** `data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/KernelTests.swift`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/objective-material-dissipation/README.md`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/objective-material-dissipation/green.log`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/objective-material-dissipation/red-wrong-h.diff`, `data/investigations/rehaul-2026-09/behavior-prototype/kernel/objective-material-dissipation/red-wrong-h.log`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-independent-island-parallelism

- **主题与epoch：** `independent-island-performance`；v2.1 bounded island parallelism / 2026-10-01
- **目标：** 并行独立接触岛以提升多球吞吐，同时保留接触岛内部联合求解。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:26-29
- **方法：** Parallelize independent contact islands up to cap 4 while keeping each connected contact island jointly solved.
- **输入条件：** Four-ball paired condition; present/drawable count, World publication and simulation clock are distinct metrics.
- **观察：** Mechanism was integrated/backported; later recorded app stage had presented drawable about29-31/s and World publication about27.5-29.7/s, persistent low speed.
- **采用状态：** Mechanism adopted in that v2.1/b6 candidate; overall performance target remained unmet.
- **证据来源：** `docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:26-29`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:31`
- **提交OID：** `50bf21cc480b3ae62c4bcfbe080d0997d85e9d9e`, `07487b0c1aee75603b72ea6744d8ef00692e0b0d`
- **变更路径：** `Sources/BalloonSpace/AppDelegate.swift`, `Sources/BalloonSpace/IPCCommands.swift`, `Sources/BalloonSpace/World2BackendCandidate.swift`, `Sources/BalloonSpace/World2ProductSmoke.swift`, `Tests/BalloonSpaceTests/IslandParallelProductConfigurationTests.swift`, `packaging/Info.plist`
- **未知/边界：** Current 1.5.17 source relation requires source pins.

### perf-cholesky-structure-reuse

- **主题与epoch：** `v2-energy-solver`；C28 same-matrix Cholesky reuse
- **目标：** 未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：通过同矩阵结构复用降低重复Cholesky求解成本。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:36
- **方法：** Reuse symbolic/structural factorization for repeated solves.
- **输入条件：** Fixed-order repeated solve; recorded median cost and field equality.
- **观察：** Fields stayed equal, but fixed-order one-solve median increased 274.55 to 293.61ms; not stable speedup.
- **采用状态：** Not selected as a demonstrated overall improvement.
- **证据来源：** `docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:36`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### perf-paired-pcg-preconditioner

- **主题与epoch：** `v2-energy-solver`；paired PCG and curvature preconditioner
- **目标：** 未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：比较PCG、曲率预条件及相关展开对端到端性能的影响。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:40
- **方法：** Use PCG with curvature preconditioning, plus related batch/unroll/flatRHS variants.
- **输入条件：** Local cost and paired end-to-end checks are separate measurement levels.
- **观察：** Local PCG decreased a local measure by 31.6%, but paired result had no stable gain; batch/unroll had no stable gain and flatRHS regressed.
- **采用状态：** Variants not adopted based on overall evidence.
- **证据来源：** `docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:40`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### perf-disable-multiscale-curvature

- **主题与epoch：** `v2-energy-solver`；global multiscale-curvature simplification
- **目标：** 未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：通过简化多尺度曲率降低求解时间，并确认姿态/接触形态代价。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:41
- **方法：** Disable multi-scale curvature terms to reduce core solve cost.
- **输入条件：** Core timing on two measured shape cases; compare resulting contact pose/shape.
- **观察：** Core about 40/38 to 29/31ms, while pose/contact shape changed noticeably; not equivalent and no art/feel acceptance.
- **采用状态：** Not adopted as an equivalent optimization; no permanent technical impossibility claim.
- **证据来源：** `docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:41`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### perf-grip-2n-cap

- **主题与epoch：** `v2-energy-solver`；2N grip-force cap candidate
- **目标：** 未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：检查限制抓力是否能缓解极端拖拽滞后而不扩大形变。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:42
- **方法：** Cap grip force to reduce extreme drag stalls.
- **输入条件：** One-factor kernel candidate and sharp-corner frame measurement.
- **观察：** Extreme following slightly worse and stretch larger; sharp-corner recorded force was already below 2N, so this does not support excessive force as sole cause.
- **采用状态：** Does not explain or solve the broader issue.
- **证据来源：** `docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:42`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### perf-one-vs-four-substeps

- **主题与epoch：** `v2-energy-solver`；matched initial 1 vs 4 substeps
- **目标：** 未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：在匹配初态下比较单子步和四子步对极端拖拽、接触和耗时的影响。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:43
- **方法：** Compare fewer vs more substeps on matched initial conditions.
- **输入条件：** Extreme ear drag, shape/contact and core cost on paired setup.
- **观察：** One step made ear rounder and contact/stretch metrics better, but extreme lag persisted; Core cost about 3x higher.
- **采用状态：** No unified performance/feel solution established.
- **证据来源：** `docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:43`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### perf-stable-factor-feasible-incumbent

- **主题与epoch：** `v2-energy-solver`；stable factorization + feasible incumbent
- **目标：** 未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：避免不可行原点污染能量上限，并保留最近可行状态推进接触轨迹。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:39
- **方法：** Correct infeasible-origin energy upper-bound handling and retain feasible incumbent while solving.
- **输入条件：** 397-frame scenario: 300 pre-contact, 20 hold, 30 return, 45 moving-window frames; old 260 prefix control.
- **观察：** Combined repair passed 397 frames and preserved old prefix; default-off and not App squeeze acceptance.
- **采用状态：** Candidate only; default-off.
- **证据来源：** `docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:39`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### perf-window-pulses

- **主题与epoch：** `v2-energy-solver`；window single-pulse / dual-phase / blind repayment
- **目标：** 未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：改善窗口退避响应，同时避免单脉冲/分相偿还引入位置漂移。
- **目标来源类型：** route_inherited_with_leaf_question
- **目标依据：** 原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:37
- **方法：** Try pulse/repayment schedules to make retreat response visible.
- **输入条件：** Single pulse, interrupted grab dual-phase, blind repayment, fixed input.
- **观察：** Recorded new drift: single-pulse endpoint 440.94mm; dual-phase grab interruption 291.28mm; blind repayment reversed 177mm. None adopted.
- **采用状态：** Rejected for those exact response schedules; not a rejection of all window response models.
- **证据来源：** `docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:37`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### current-1_5_17-fast-physics-defaults

- **主题与epoch：** `v2-energy-solver`；1.5.17 ordinary daily SVG profile
- **目标：** 记录1.5.17 build43默认物理开关和对应的固定Core验证范围。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.json:36-40
- **方法：** Use 1.5.17 release source inputs with numerical material response toggles disabled by default, retaining fast reference path.
- **输入条件：** Build43 Release; fixed-harness cookie/dual-pair/window tests described in continuation-verification receipt.
- **观察：** Receipts state materialRunResponseDefault=false and numericalConstraintResponseDefault=false; fixed harness measured cookie 277.22, round+bunny184.23, treble+donut95.08 Core-eq fps. These do not imply all physical features or full feel acceptance.
- **采用状态：** User-selected active source baseline; whole handfeel awaits user use per delivery receipt.
- **证据来源：** `data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.json:36-40`；`data/investigations/external-audit-20261114/solution-a/continuation-verification.json`；`data/investigations/external-audit-20261114/solution-a/continuation-delivery.json`
- **未知/边界：** Not stated in the cited excerpt; do not infer broader product acceptance.

### v2-ssf-authored-tristate-generator

- **主题与epoch：** `shape-pressure-neck-ssf`；decision 274 source-item divergence flow generator / 2026-09-23
- **目标：** 从单一SVG作者轮廓生成deflated/normal/max三态，并认证孔、颈和网格约束。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:994
- **方法：** Use divergence-flow field integrated over geometry for max area ratio; keep hole shape similar, construct deflated body/neck scales; add standard neck at fallback nozzle point; independently certify triangle orientation, gaps, hole ratio and endpoint constraints.
- **输入条件：** Seven existing assets plus 11 edited samples; 40 default-stage inputs with a designed U-arm rejection; 18 dynamic 270-frame cycles across seven shapes and two added samples. Actual product runtime did not adopt full generator.
- **观察：** Default static stage 39/40 certified, with syn-uarm intentionally rejected; manual mode passed seven legacy states plus 11 edits; 18 dynamic cycles 0 stop/cross/invert. Two-hole syn-twohole hit areaTableNotMonotonic in legacy keyframe path. Product feel, product-core integration and arbitrary SVG appearance remained unaccepted.
- **采用状态：** Independent data generator/authoring experiment; some normal-neck logic was its only stated 1.x code change, but generator itself was not runtime-integrated.
- **证据来源：** `data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:994`；`docs/handoff/v2-tri-state-reference-ssf-design-2026-09-23.md`；`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:27`
- **未知/边界：** Exact remaining scope of the one 1.x code hunk relative to the current active 1.5.17 source requires source pin comparison.

### q82-p3-d2a-accepted-rate-order

- **主题与epoch：** `v2-gas-shared-cavity`；P3-D2a Q82 accepted rates / 2026-09-27
- **目标：** 让单腔气球局部充气顺序跟随明确接受的壳形前沿和气嘴速度。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:287
- **方法：** Use fixed narrow-gap conductance and visible shell-fill front cost 0.08; compare four nozzle speeds and ensure local fill/recompression behavior.
- **输入条件：** Four inlet speed groups, accepted sequence criterion and standard-rest after 2s.
- **观察：** Sequence, locality, and re-compression gates each 4/4; after reaching standard gas and resting 2s, each speed returned to all-region fill around 0.499-0.505. Historical LF4b second sentence remained failed; new user-accepted sequence superseded that clause, but LF5/LF6/Q72/seven shapes/real mesh remained open.
- **采用状态：** User accepted this specific local sequence direction; isolated prototype, production default unchanged.
- **证据来源：** `docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:287`；`data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:Q82/P3-D2a entry`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### q82-feedback-first-segment

- **主题与epoch：** `v2-gas-shared-cavity`；Q82 constrained material feedback first segment / 2026-09-28
- **目标：** 用受限材料反馈调整真实Notes首段局部填充，降低材料事件功。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:281
- **方法：** Feed constrained material-response gradient back into regional fill allocation.
- **输入条件：** Real Notes first active inflation segment, 44 regions, five-level constrained graph solve.
- **观察：** One segment passed 1/1 but took 43.899s; feedback physical CPU 17.884444s versus original 4.339212s; material event work 0.001676910 to 0.000195657J and ledger ratio 17.896% to 9.248%, still above 5% and not full LF12.
- **采用状态：** Explicitly default-off, not performance or complete-cycle pass.
- **证据来源：** `docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:281`；`data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:Q82 section around 3464-3472`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### q82-fast-triangle-root

- **主题与epoch：** `v2-gas-shared-cavity`；Q82 explicit fast triangle root / 2026-09-28
- **目标：** 减少Q82材料斜率中的三角面积求根成本，同时保持填充分配与事件功。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:283
- **方法：** Precompute each triangle three-state signed-area quadratic per half-step while preserving target-area bisection count and region mapping.
- **输入条件：** Only explicit P3LF_Q82_FAST_TRIANGLE_ROOT=1; real Notes first charge segment; whole seven-shape / clamp equivalence pending.
- **观察：** One-frame segment 1/1; 44-region gradient CPU 14.275120 to 2.279560s; 87-root wall 14.709138 to 2.108624s; event work differed about 2.03e-14J; ledger remained 9.248%, above 5%.
- **采用状态：** Not default; local performance improvement with outstanding equivalence and full-cycle gates.
- **证据来源：** `docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:283`；`data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3462-3468`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### q82-feedback-60-segment-hotstart

- **主题与epoch：** `v2-gas-shared-cavity`；Q82 hot-start bounded feedback / 2026-09-28
- **目标：** 检验热启动反馈能否通过较长初始充气段及材料事件功门。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:285
- **方法：** Run constrained material feedback with warm-start through an initial inflation prefix.
- **输入条件：** Real Notes first 60 segments only, about 0.25s of cycle.
- **观察：** All 60 submitted and test 1/1, but cumulative event work ratio 5.263020% exceeded 5%; fixture asserts submissions, not ledger. Cannot call LF12 or product pass.
- **采用状态：** Default-off research; ledger threshold not relaxed.
- **证据来源：** `docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:285`；`data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3464-3466`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### q82-seed-retry-full-cycle

- **主题与epoch：** `v2-gas-shared-cavity`；Q82 committed-start seed retry / 2026-09-28
- **目标：** 检验从已提交状态重试能否恢复放气尾段的不可行三角种子。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3450,3478-3479
- **方法：** Retry infeasible material triangles from last committed physical state when seed constraints permit.
- **输入条件：** Old viscosity Notes 24s inflate/deflate cycle; vent-tail around segment2359; 12 seed constraints were present, so guard disallowed rollback.
- **观察：** Full cycle stopped at seedTriangleInfeasible on vent segment2359; rollback count0. Another 60-segment hot-start fill prefix did not cover the vent-tail.
- **采用状态：** Retry method did not fix this recorded full-cycle failure; not a rejection of all seed recovery.
- **证据来源：** `data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3450,3478-3479`；`docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:285`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### n4-real-20mm-return

- **主题与epoch：** `v2-world-window-contact`；N4 real Round two-window 20mm/frame / 2026-09-28
- **目标：** 检验双窗20mm/帧深压、回程及F1-F4处理的真实Round轨迹。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3480
- **方法：** Apply F1-F4 moving-window recovery to real Round with two windows; forward squeeze then return.
- **输入条件：** 20mm per frame, 8 approach + 8 return frames, real Round; old diagnostic binary lacked continuous edge-depth readings.
- **观察：** 16/16 frames committed. F2/F3 appeared during squeeze but return frames committed with contact list empty; windows intersected each other by 35.477507mm; F4 not reached in that short span.
- **采用状态：** Local path has a return-contact gap; not product no-penetration or recovery acceptance.
- **证据来源：** `data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3480`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### n4-real-17p5mm-no-overlap

- **主题与epoch：** `v2-world-window-contact`；N4 real Round two-window 17.5mm/frame / 2026-09-28
- **目标：** 检验双窗不相交的17.5mm/帧真实Round压挤轨迹。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3481
- **方法：** Run a lower-speed two-window squeeze where windows do not intersect, with F1-F4 system active.
- **输入条件：** 17.5mm/frame for 8 frames, real Round; forward path, no return segment.
- **观察：** 8/8 committed; F1 split occurred 36 times at final frame; Q79/F2/F3/F4 did not trigger. Window gap at final frame 4.522493mm; older binary lacked full continuous geometry diagnostics.
- **采用状态：** Bounded no-overlap forward check only; not a return/recovery result.
- **证据来源：** `data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3481`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### n4-f3-readmission

- **主题与epoch：** `v2-world-window-contact`；F3 defer/re-admit after cover retreat / 2026-09-28
- **目标：** 验证窗口短暂离开后F3延后接触能否重新准入并恢复接触。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3446-3454
- **方法：** Temporarily defer contact while infeasible, then readmit after window/body geometry becomes legal.
- **输入条件：** Window lifted and held, then moved closer by 30mm; contact IDs 10/20 tracked.
- **观察：** After lift and one stationary frame contact was readmitted; re-approach sampled gap about +0.0017mm and contact list returned to 10/20 without refreezing. Separate later case had re-admission but contact list empty.
- **采用状态：** Demonstrates a specific F3 lifecycle transition, not full-window recovery or contact-force sufficiency.
- **证据来源：** `data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3446-3454`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### n4-f4-threshold

- **主题与epoch：** `v2-world-window-contact`；F4 continuous freeze threshold / 2026-09-28
- **目标：** 验证默认连续冻结阈值是否能在真实窗口路径中触发F4恢复。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3480-3483
- **方法：** Trigger reference-aligned rebuild only after same balloon accumulates 24 committed frozen segments.
- **输入条件：** Real two-window squeeze short paths lasted 8-16 frames; separate low-threshold mechanism tests are not same condition.
- **观察：** 20mm run had one freeze segment by frame8 and F4=0; 17.5mm run had none. Low-threshold mechanism gate does not show default-24 real path.
- **采用状态：** Threshold preserved; no F4 real-product pass from those short runs.
- **证据来源：** `data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3480-3483`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### v1-retreat-handover-dwell

- **主题与epoch：** `legacy-window-retreat`；decision 216 layer handover and dwell / 2026-09-18
- **目标：** 减少换层闪动并限制退避期间反复换层，同时确认普通接触压缩未被误归因。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:898
- **方法：** Make front/back surface switch atomic and impose .35s minimum dwell for squeeze/crush/cover retreat to stop flicker.
- **输入条件：** 21 offline cases: 3 scenarios x 7 shapes x 30s; separate ordinary-layer squeeze/overlap gap cases.
- **观察：** 21-case core values stayed bit-identical; layer switching bound improved in adversarial retest. Deep gap compression to area 0.7%-5.8% occurred in ordinary layer before retreat, so not fixed by handover/dwell. Seventeen-window layout and real device were not tested.
- **采用状态：** Targeted 1.x presentation/retreat correction; ordinary contact compression remains separate.
- **证据来源：** `data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:898`
- **未知/边界：** Not stated in cited excerpt; do not infer broader acceptance.

### p1-edge-stretch-equilibrium

- **主题与epoch：** `legacy-p1-physics`；P1 selected membrane edge stretch / experiment E
- **目标：** 通过平衡拉伸比目标让膜边在放气、受挤压时呈现均匀材料响应。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:129
- **方法：** Target each edge length at L0_e * lambda_eq, with stiffness from latex tangent derivative and chamber/throat-specific equilibrium lambda.
- **输入条件：** Deflation to uninflated shape over 0.5s under v1.2 and v1.3 parameter sets; P1 edge distribution solver.
- **观察：** Recorded max-edge lambda fell from 7.5 to 3.45 with v1.2; v1.3 gave 4.71, still below lambda_max. This is specific to experiment E and not a generic max-edge guarantee.
- **采用状态：** Part of documented selected P1 route.
- **证据来源：** `docs/physics-algorithm-design.md:129`
- **未知/边界：** No full current 1.5.17 paired reproduction for this exact edge/stretch input.

### p1-per-edge-hard-lambda-cap

- **主题与epoch：** `legacy-p1-physics`；P1 per-edge lambda maximum / experiment C
- **目标：** 阻止接触固定区域把过量伸长集中到自由膜边。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:136
- **方法：** Apply per-edge lambda hard projection before/after shape matching, contrasted with chamber-mean area bound and render-time clamp.
- **输入条件：** Contact band pinned by friction while free membrane segments absorb extension; try moving cap projection after shape matching.
- **观察：** Final edge lambda ranged 3.09-8.55; max exceeded lambda_max by 47%; moving cap projection after shape matching did not help. Design retained chamber-mean cap and render clamp; a final tangent-only projection was left for further evaluation.
- **采用状态：** Per-edge hard cap not adopted in that solver path; chamber-level cap and render clamp documented instead.
- **证据来源：** `docs/physics-algorithm-design.md:136`
- **未知/边界：** The proposed tangent-only end-of-substep test has no result in cited text.

### v1-retreat-trigger-combined-paths

- **主题与epoch：** `legacy-window-retreat`；decision 134 unified retreat threshold
- **目标：** 统一挤压、遮盖和拥挤退避路径的阈值含义。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/development-guide.md:533-536
- **方法：** Measure squeezeFraction from free width; use configured squeezeThreshold for retreat severity, while cover/crowding remain structural conditions.
- **输入条件：** Six-balloon 90%-cover window scenario; compare previous area-cover ratio and hard-coded 6% area deficit with width squeeze.
- **观察：** Recorded cause changed from cover to squeeze; squeeze reached area ratio .58 before retreat in the documented run. This does not address delayed window-snapshot impact at first contact.
- **采用状态：** Integrated 1.x retreat trigger correction in the documented history.
- **证据来源：** `docs/development-guide.md:533-536`
- **未知/边界：** No complete current multiwindow App test bound to this exact metric in the cited record.

### solution-a-1_5_16-step2-suite

- **主题与epoch：** `solution-a-versioned`；Checkpoint2 1.5.16-candidate Release harness; subsequent Checkpoint3 package identified as build42
- **目标：** 验证1.5.16 build42固定版本上的七族输入、快拖、双球接触和移动窗口Core场景。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/solution-a/README.md:67-102
- **方法：** Run release verification harness with four physics substeps per frame on static seven-family gate, Bunny inflation, cookie fast drag, two dual-contact pairs, and moving-window scenario.
- **输入条件：** README Step2 suite states four physics substeps/frame, harness compiled -O against BalloonCore and OrientationEnvironment; dual treble+donut is 285-vertex Treble and six-chamber Donut; the pair test ran 180 frames. Other deliverables: seven-family static refusal check, Bunny 120-frame inflation, 180-frame cookie drag and round+bunny, moving-window test. README does not attach the Step2 meanFPS field to a separate raw JSON.
- **观察：** README Checkpoint2 release verification summary says VERIFICATION_PASSED, all deliverables passed, zero refusals. For dual treble+donut the displayed field is meanFPS=95.96 (>=50 target); meanFrameMs=10.42ms, p95FrameMs=11.67ms, maxFrameMs=26.18ms, forcedRetreats=0. Round+bunny meanFPS=188.75; cookie fast drag=274.43. The same README identifies packaged Release build42 at later Checkpoint3, but does not explicitly bind this Step2 harness result to a bundle hash.
- **采用状态：** Positive scoped release-harness evidence for this candidate; not full live-user feel or 1.5.17 verification.
- **证据来源：** `data/investigations/external-audit-20261114/solution-a/README.md:67-102,105-115`；`refs.json / commit metadata for Checkpoint2 identifier`
- **提交OID：** `7972fcaf1711c1f06c729f20a9a2e2d1b87417de`
- **未知/边界：** The exact executable/source-tree identity for the Checkpoint2 harness is not separately recorded alongside the displayed 95.96 field in the cited README. The sibling verification-report.json contains Checkpoint6 values (70.87 for Treble+Donut) and must not be substituted for this Checkpoint2 number.

### solution-a-1_5_16-three-window-crevice

- **主题与epoch：** `solution-a-versioned`；1.5.16 build42 Checkpoint 6 overlap-crevice regression
- **目标：** 检验1.5.16 build42三个重叠窗口夹持三球时是否发生锁死或几何爆炸。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/solution-a/README.md:178-186
- **方法：** Run three overlapping windows with Treble/Bunny/Donut bodies wedged between them and inspect crashes, explosions, lockup and Core time.
- **输入条件：** 300 frames, four substeps/frame, three balloons and three overlapping windows.
- **观察：** No crashes/explosions/lockups; max dimensions .4700 x .4323m; mean Core step 19.09ms (52.4 Core-eq fps), p95 26.48ms. This is a narrowly bounded inter-window crevice test.
- **采用状态：** Passed for this candidate/scenario; not generic moving-window/full recovery or user feel acceptance.
- **证据来源：** `data/investigations/external-audit-20261114/solution-a/README.md:178-186`
- **提交OID：** `44bdb7a47846944f4a1ace8e158ba1b4caa37305`
- **未知/边界：** Not stated in cited source; no broader acceptance inferred.

### solution-a-1_5_16-live-cadence

- **主题与epoch：** `solution-a-versioned`；1.5.16 build42 Checkpoint 6 live app cadence
- **目标：** 确认1.5.16 build42实时App能初始化、渲染并持续推进物理tick。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/solution-a/README.md:188-196
- **方法：** Verify packaged App initializes, remains visible and advances physics ticks in a live process.
- **输入条件：** Release build42, three live balloons, four substeps/frame; two IPC tick samples two seconds apart.
- **观察：** 120 ticks advanced in 2s, reported 60Hz live steady-state cadence; `worldCallsOver300MS=0`, visible and render succeeded. This does not establish long-duration FPS or cover the earlier user feel issues.
- **采用状态：** Live App/cadence check in build42; separate from build43 user acceptance.
- **证据来源：** `data/investigations/external-audit-20261114/solution-a/README.md:188-196`
- **提交OID：** `44bdb7a47846944f4a1ace8e158ba1b4caa37305`
- **未知/边界：** Not stated in cited source; no broader acceptance inferred.

### solution-a-1_5_17-build43-continuation

- **主题与epoch：** `solution-a-versioned`；1.5.17 build43 continuation
- **目标：** 验证1.5.17 build43在固定Core harness中的七族、抓取、双球和移动窗候选范围。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/solution-a/continuation-summary.json
- **方法：** Run unchanged verification harness after the final narrow reference-backoff previousPositions synchronization change.
- **输入条件：** 1.5.17 release build43; 180-frame drag/dual scenarios, four substeps; fixed 7-family static gate and Bunny inflation; moving-window squeeze path.
- **观察：** Core-eq rates cookie277.22, round+bunny184.23, treble+donut95.08; seven-family static gate had zero refusals, Bunny120-frame inflation zero self-crossings; moving-window scenario retained normal-layer initial contact and retreated after delay with deformation ratio .807. Receipt acceptance: actual drag feel still awaits user use.
- **采用状态：** User-confirmed active source baseline, not whole-handfeel acceptance.
- **证据来源：** `data/investigations/external-audit-20261114/solution-a/continuation-summary.json`；`data/investigations/external-audit-20261114/solution-a/continuation-verification.json`；`data/investigations/external-audit-20261114/solution-a/continuation-delivery.json`
- **未知/边界：** Do not equate Core-equivalent harness rate with rendered FPS or with long-duration/App user feel.

### solution-a-1_5_16-step6-release-suite

- **主题与epoch：** `solution-a-versioned`；1.5.16 build42 Checkpoint 6 release verification
- **目标：** 复核Checkpoint 6修复后的cookie快拖、双球接触、移动窗和explicit-layer交互。
- **目标来源类型：** source_supported_paraphrase
- **目标依据：** 直接依据README Checkpoint 6 release verification条目。
- **方法：** Run verify_solution_a release deliverables after lockup, main-thread contention, material-cache, self-contact and overlap-crevice corrections.
- **输入条件：** Build BalloonSpace-SVGNextCandidate-1.5.16 Release 42; 180-frame cookie drag and dual-pair harnesses; separate moving-window and R31 layer scenarios.
- **观察：** Cookie drag 215.99 Core-eq fps with 0 lost-grab/0 crossings; round+bunny 136.51, treble+donut 70.87 Core-eq fps, both 0 forced retreats; moving-window and R31 layer cases had 0 forced retreats. This differs from Checkpoint 2 results and the receipts do not establish why rates differ; do not present as direct regression without matching source/input.
- **采用状态：** Positive scoped 1.5.16 Release42 evidence; overall Solution A feel remained open, and later 1.5.17 build43 verification is separate.
- **证据来源：** `data/investigations/external-audit-20261114/solution-a/README.md:153-176`；`data/investigations/external-audit-20261114/solution-a/verification-report.json`
- **提交OID：** `44bdb7a47846944f4a1ace8e158ba1b4caa37305`
- **未知/边界：** Exact reason that Step2 reported 95.96 while Checkpoint6 reported 70.87 for treble+donut is not resolved here; harness/source/input equivalence is not established.

## 方法谱系关系

- **p1-membrane-restoring-route：** These are complementary selected P1 constraints/limits, not one interchangeable parameter. Leaf：`p1-hard-area-equilibrium`, `p1-edge-stretch-equilibrium`, `p1-per-edge-hard-lambda-cap`, `p1-multiscale-spans`。依据：`docs/physics-algorithm-design.md:125-140`。
- **p1-rejected-edge-and-circumference：** Separate rejected solver formulations, each with a different documented failure mode. Leaf：`p1-edge-nonlinear-tension`, `p1-perimeter-scalar`。依据：`docs/physics-algorithm-design.md:138`。
- **legacy-self-contact：** Topology check followed a failure analysis of positive-distance self-contact; applies to contour crossing class. Leaf：`v1-self-contact-distance`, `v1-self-contact-topological`。依据：`docs/development-guide.md:512`。
- **legacy-window-retreat：** Sequential but distinct trigger definition, drift correction and layer-presentation/dwell fixes. Leaf：`v1-window-trigger`, `v1-window-drift`, `v1-retreat-handover-dwell`。依据：`docs/development-guide.md:533-563; LOCAL-SCHEME-SOURCE-CORPUS.md decision 216`。
- **v2-shape-material-candidates：** Candidate epochs/diagnostics; common-X and synchronized solve share a research family but each changes distinct model/solver elements. Leaf：`v2-legacy-area-target`, `v2-normal-rest-counterfactual`, `v2-normal-slack`, `v2-local-shape-short`, `v2-local-shape-expanded`, `v2-common-x-fill`, `v2-sync-gauss-newton`。依据：`docs/handoff/v2-behavior-prototype-2026-09-21.md:5-50`。
- **v2-shared-cavity：** Same single-cavity/local-fill research area; these are separate allocator, transport, material-feedback, optimization and cycle-retry experiments, not one continuous passed candidate. Leaf：`v2-shared-cavity-rank-one`, `v2-shared-cavity-selfcontact`, `v2-local-fill-linear-transport`, `v2-q82-nonlinear-flow`, `v2-q82-world2-adapter`, `q82-p3-d2a-accepted-rate-order`, `q82-feedback-first-segment`, `q82-fast-triangle-root`, `q82-feedback-60-segment-hotstart`, `q82-seed-retry-full-cycle`。依据：`docs/handoff/v2-behavior-prototype-2026-09-21.md:50; data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3450-3530`。
- **v2-contact-conditioning：** Compression material and area barrier were existing model; Schur and distance precision attempted as successive corrections; curvature had only offline A/B evidence at cited point. Boundary-integrated barrier is a separate energy discretization candidate that changes the model definition. Leaf：`v2-compression-resistant`, `v2-area-weighted-contact`, `v2-contact-schur-freeze`, `v2-contact-schur-dynamic`, `v2-contact-distance-precision`, `v2-contact-curvature-a-b`, `v2-contact-boundary-integral`, `v2-contact-discretization-counterexample`。依据：`docs/handoff/v2-contact-separated-solve-2026-09-22.md:5-58,82-86; docs/handoff/v2-contact-discretization-review-2026-09-23.md:1-39`。
- **neck-and-shape-reference：** Face-only neck material and shape-pressure global mode test different mechanisms; SSF authoring uses the shape/pressure separation design but remains its own generator/asset-path experiment. Leaf：`v2-face-only-neck`, `v2-global-shape-pressure`, `v2-ssf-authored-tristate-generator`。依据：`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:26-27; data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:987,994`。
- **dissipation-variants：** Mass/air drag compare inertia sources; finite Green candidate was rejected for positive discrete work; frozen-start strain rate is a separate replacement candidate. Leaf：`v2-material-mass-inertia`, `v2-air-drag`, `v2-green-strain-dissipation`, `v2-frozen-strain-rate`。依据：`docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:68-76`。
- **n4-window-recovery：** Different speeds/geometry and lifecycle stages; do not combine into a single pass/fail. Leaf：`n4-real-20mm-return`, `n4-real-17p5mm-no-overlap`, `n4-f3-readmission`, `n4-f4-threshold`。依据：`data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3446-3483`。
- **workflow-safety-siblings：** Sibling proposals with different responsibilities; no one is a successor that proves the other. Leaf：`workflow5-rollback`, `workflow6-new-window-direct-retreat`, `workflow7-zero-distance-gate`。依据：`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:35-37`。
- **solution-a-versioned：** 1.5.16 older checkpoints and 1.5.17 build43 continuation have distinct package/source receipts and metrics. Leaf：`solution-a-1_5_16-step2-suite`, `solution-a-1_5_16-step6-release-suite`, `solution-a-1_5_16-three-window-crevice`, `solution-a-1_5_16-live-cadence`, `solution-a-1_5_17-build43-continuation`。依据：`data/investigations/external-audit-20261114/solution-a/README.md; continuation-delivery.json`。

## 交付文件

- 可机读记录：[physics-attempts.json](/tmp/balloon-history-review/physics-attempts.json)
- 本报告：[physics-attempts.md](/tmp/balloon-history-review/physics-attempts.md)
