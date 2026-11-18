# 保留分支发现目录

覆盖现有202个head引用。按Git图和路径元数据发现，代码在分支中存在、分支是否合并与产品采用状态分别解释。分支可包含多次尝试。
> 注（2026-11-18）：200 个非当前本地 `refs/heads/<branch>` 引用已原样迁至 `refs/conservation/branches-20261118/<branch>` 保全；随后历史 `main` 指针（`4f0bdf3722fc0d25f6453128ec930ef88c39d102`）亦保全至 `refs/conservation/branches-20261118/main`（共 201 条保全引用），再将 `main` 快进至 `codex/paused-1.5.17`（`bad3623c8`）并提交本轮整理改动（`codex/paused-1.5.17` 保持未归档）。

|引用|头提交|标题|主线图外提交数|
|---|---|---|---:|
|refs/heads/candidate/liquid-bending-demand-20261029|`deb20264c42c`|记录按需弯曲准备的实际产品循环结果|66|
|refs/heads/candidate/liquid-composed-goal-reuse-20261029|`3bd9ba3d642a`|Require target storage identity for same-call reuse|67|
|refs/heads/candidate/liquid-connected-response-review-20261029|`51f2c8d74b18`|核对当前连通平台并停止重复裁列方案|66|
|refs/heads/candidate/liquid-contact-cell-skip-20261029|`72fb658999c7`|记录接触跳段云端回读与后续最近边工作边界|65|
|refs/heads/candidate/liquid-contact-gram-20261029|`f3e37af646a5`|复用接触响应的环内边差|66|
|refs/heads/candidate/liquid-exterior-nearest-20261029|`6a2ba1c5f37f`|记录外点局部最近边的真实循环结果|68|
|refs/heads/candidate/liquid-internal-split-20261029|`5a59178820e2`|Measure internal material and shared closure stages|66|
|refs/heads/candidate/liquid-unified-material-bulk-response-20261029|`998463ff03ee`|记录最小云端续接上传拒绝与未执行边界|63|
|refs/heads/candidate/liquid-unified-material-response-20261029|`dfce0977878b`|实现同姿态一次材料响应候选并记录面积恢复风险|60|
|refs/heads/claude/b17-performance|`5a32dcb33229`|B17性能留档补记提交号与机器构建|2|
|refs/heads/claude/c2-release-fix|`068a5af0ec1e`|放气态静置颤动修复第二三轮：接触间距与防跨越恢复半径分离、份额取1，补放气再充气回归用例与全套留档|2|
|refs/heads/claude/eager-hamilton-a9fa90|`ba19a18d8d38`|决策192：节能第二批，静止降频/Space/相同帧跳过/DisplayLink 与捕获自适应/断屏/热压力|0|
|refs/heads/claude/happy-burnell-cc1ea5|`912826baac91`|收尾：用系统 /bin/bash 3.2 重打 1.0.0 release 与 dev 包的日志|0|
|refs/heads/claude/liquid-command-fix|`11b10ad8cb9a`|液体命令留档补记合入前修正的提交号|4|
|refs/heads/claude/liquid-transport|`378e304931b2`|液体输送调查：驱动力停在压力来源不自洽，共享边几何候选被完整排水否决|1|
|refs/heads/claude/unified-integration|`8ff391f91f66`|轨U6b收尾：按额度指示停掉仍在跑的treble全长严格口径两条进程并在README按跑数逐条标明完成、中断于哪一段、未起，写明被中断的两条因探针只在场景组结束时写盘而无部分产出、以及如何用现有脚本单条重跑。|27|
|refs/heads/claude/unified-neck|`116acb96a729`|轨U6c：在unified材料初始化处固定气嘴的四个静息参考量（边长、环向半径、弧长份额与自相似标定的lambda_std，一律按资产标准几何除以常量nozzleLambdaStd=1.15，不再读legacy按邻腔压力反推的值）、把可充气颈与结口的材料系数分开（颈的轴向、环向与形态派生刚度共乘厚度系数s，tipThickening覆盖的边与唇口站点保持绝对系数），并按Astra第四节做了虚功标定；实测**没有正的稳定解**：max关键帧上颈材料的全部虚功只有4.17N（round）与3.68N（treble），而要它平衡的是-3219N与-319N，其中85%到102%是主体形态能量压在颈根上，解出的s是-774与-86.9，按纪律不硬凑；准静态松弛给出成因，treble在s=1下normal到max颈长6.440→8.265mm（+28.3%）、颈根宽8.875→11.895mm（+34.0%）两条都升且max最大，但唇宽鼓了26.2%（资产5.0%、legacy 0.56%）不受控，round则判红——颈长3.261→18.600mm、颈根宽7.993→**塌到**1.598mm，成因实测是气嘴簇的相似拟合让环向半径量的是「顶点到中轴点的距离」而不是颈宽（max帧上拟合尺度0.509、颈根站点半径13.10mm、lambda_h 4.555，而颈根宽只有1.598mm），s乘的正是这一项；两个参考候选（1.15与1.0）的失败方式相同，故按Astra升级为模型问题；充气轨迹用产品driver跑了legacy基线70帧与unified，实测放空静置段提交率0.88与1.00、每子步29到132ms，一发充气命令就掉到0.01与0.02、每子步3.5到7.6s，成因是放空态体积只有标准态的1/92、斜坡第一帧表压就到2.16e5Pa，因此形态结论改取准静态松弛并留了12张对照PNG；验证了19项测试18绿1红（红的是UnifiedEnergyTests里round/gas/translateY那条有限差分噪声断言，解析值5.687e-14、差分-2.274e-06、eps=1e-7下噪声下界约1.1e-05，梯度本身无误，按纪律不改门）与legacy三件门禁对494ba77原样源树逐字节相同。|20|
|refs/heads/claude/v2-bfd-impl-2026-09-24|`26449e628cb8`|按独立审查M1至M5、M7、M8与E1至E8修复边界阻力正式实现：Kernel与World改三处（无外环的球回退到270、非法阻力参数改为抛出invalidParameters、自接触行数按实际追加的D_ω行扣除），BM2、BM12、BM14、BM18、BM19、BM22、BM23补门与收紧（BM12的donut放气态1.128倍查明为原始关键帧几何本身所致），设计A.2.4表与6.2按实现修订，新增红控R148至R159；验证了WorldTests 82/82与KernelTests 59/59两后端、原60门与KernelTests输出不变、R148至R159及改动门上的18条既有红控单门变红、R1至R159的diff全部能打上、两条动态复跑逐记录相同。|0|
|refs/heads/claude/v2-diffdoc-2026-09-24|`33806e18ed21`|按完整性审查修订docs/v2-vs-v1-differences.md：补P3-M退避控制器、内容气体种类、层级来源、快照与渲染输入、分支待合入功能等遗漏，改正阻力-3的1.x现状、回弹出处、BEHAVIOR行引用、旋转窗口与共同限制归类等错误与状态标记，未达项改为第20节并加审查处理；已逐条对照Sources行号、决策111/112/275、Q62、P3-M与P3-D1及第二阶段README核实；仅文档改动。|0|
|refs/heads/claude/v2-drag-b1-2026-09-24|`d8120c9b74eb`|边界迎风阻力批1：在$TMPDIR副本中按设计第2节实现BFD（diff入库可重放），跑BD1至BD4、BD7短场景与BM9及φ_f=0对照、φ_iso探针，验证了BD1三条凹陷落在窗口内、BD3与BD4成立、CPU与Newton不超1.2倍、BD2短场景阻力凹陷未达下限，读出风向标摆动与短移动后持续旋转并写成G2请示材料，归档附录C脚本；worktree源码未改。|0|
|refs/heads/claude/v2-drag-design-2026-09-24|`51dd0a87ed71`|边界迎风阻力设计按独立审查W1至W17完成修订（续WIP 8900aee）：BM4拆为解析恒等式与数值平均，BD1至BD3改判阻力归因凹陷窗口与按θ(t)积分的二次律，风向标欠阻尼摆动定量并把G2改为批2前必须请示，BD5分组与BD6模态激发夹具重写，新增BM11迎风与外法向语义门、BM12放气与折叠门及BR12，BR8、BR11与三处保守装配、airflowInputWork行名、κ_t=0.02下落数值更新，文末新增审查处理；仅文档改动。|0|
|refs/heads/claude/v2-integ-bfd-2026-09-24|`e4719df790f4`|按审查修复边界阻力集成的I1至I3：W69(b)新增Newton目标的力矩平衡（World无阻力装配加用更新后质量独立求出的阻力梯度，相对1e-3），新增红控RY10（只有求解侧的D_ω用构造时质量）并登记，W68注释改为1s与80%判据，补跑两条归因运行（只有三次项、k_ω=0）并把动态一节改为不指明成分的读数与逐项差分，README增「审查与修复」一节并同步数字与全量命令；验证了绿门W68、W69两后端通过（力矩残差9.9e-6），RY10在修复前的W69上通过、修复后变红（0.47），RY1至RY4仍变红，WorldTests四份128/128，确定性哈希下ACD的101门与BFD的82门仍逐行相同，原有270个红控diff重生后不变。|0|
|refs/heads/claude/v2-integ-bfd-fix-2026-09-25|`f93afa17968d`|边界阻力集成的全量红控记录：9e3bfd4全量P3-INTEG-BFD-RED（KernelTests 59/59、WorldTests 128/128四份、271个红控269个按登记变红）与补做分支53cd666上受影响36个红控P3-INTEG-BFD-FIX-RED全部按登记变红，红控日志与记录FULL-RUN.md；仅证据。|0|
|refs/heads/claude/v2-integ-design-2026-09-24|`dbb825cf0c15`|按第二轮审查逐条修订2.x产品接入设计（反映Q63单腔局部充盈分配与1.x冻结定向、定步长容差取整与顿挫分析、N7不可行证书输出、冻结岛改作静态几何复核、不连续触发源与idle保险、achievedTimeScale另起名、拆分不区分原因、测试与MeshPipeline遗留引用、-package-name在用脚本范围）并新增11.2节；用Python模拟了累加器步数分布，grep复核了源码行号与data脚本数；仅文档改动。|0|
|refs/heads/claude/v2-integ-p3acd-2026-09-24|`4c0cf7554b2d`|集成全量红控P3-INTEG-ACD-RED的日志与结果：两种后端KernelTests 59/59，四份WorldTests 101/101，P3-M接触12/12，212个红控中210个按登记的门变红，RX7由W62检出（登记门待改），RX16未检出（W67(e)测试缺口，补法写入README）；仅证据与README。|0|
|refs/heads/claude/v2-integ-ssf-2026-09-25|`cf603707e806`|SSF-Q67合入集成分支后受影响18个红控的全量模式重跑P3-INTEG-SSF-RED（7ba0d24，RD12至RD14、RD18至RD22、RD24、RD28至RD30、RD35、RD37至RD40、RF6）全部按登记的门变红；仅证据。|0|
|refs/heads/claude/v2-localfill-design-2026-09-24|`5bdd2d2d69f2`|单腔局部充盈分配设计按独立审查L1至L10修订并处理需求方max态颈部目检意见：迁移率改为逐区域μ_k并加h≤h_ref前置与内部子步，uniform与球皮漏气改为等Δf规则、状态改存f_k，距离改为逐顶点Dijkstra场加重心插值，截留改为连续溢价，fill口径统一按区域拉伸λ_k，账本改沿(n0,d0)→(n1,d0)→(n1,d1)路径，导管并入颈部区域，新增2.13颈部区域（加厚浴缸律高压吹开、鼓起参考、269归一对颈部例外）与2.14饱和阈值对照候选；门补多速率、μ缩放、uniform穿峰、跨边界光标、凸性前置、注入中挤压与LF17 max态颈部动态门（1.x neck_main口径，round与notes），4.2.1充分拉伸登记为未满足；文末新增审查处理一节；归档审查复算脚本与重跑输出；仅文档与核对脚本。|0|
|refs/heads/claude/v2-neck-chain-2026-09-26|`80223c5a6117`|Record coupled round-end throat candidates and failure stills|29|
|refs/heads/claude/v2-neck-max-2026-09-24|`e60b3397995e`|编排者更正Q67颈部修订中的误读：「再伸长、加宽各20%」是需求方引用编排者已否决的旧提案，不是需求；+20%读法改为只作对照，推荐改为Q57默认读法（放气态关键帧即球皮静止参考，颈身max约+108.7%），三种读法仍交需求方看叠放图定；仅文档改动。|0|
|refs/heads/claude/v2-newton-budget-2026-09-24|`54f170a79813`|按独立审查B1至B8修订Newton outer预算策略设计与证据：NB5改为累计残差不大于0且逐帧跳升不超过1e-4J，产品池改为按世界时间补充的每球延长额度（容量64、每子步补16）并写全每步工作量上界与额度耗尽的风险，NB4加P-STRUCT 3只夹具以抓RN5，改写工作量上界式、C=32与64的完整用尽清单与取舍、FD5第74帧与seed三角的事实、只有五个臂跑了WorldTests的表述，4.1节加commitAtCap与调用者迁移、新增4.4节产品接入设计的同步条目；在$TMPDIR原型上补跑FD5 100/100的h/2、h/4参照，验证了逐帧正增量与容差无关且随h约减半、新NB5分开正确实现与未收敛提交，并以普查重放验证了额度规则在32条动态上不超出、RN5在新夹具上变红。|0|
|refs/heads/claude/v2-newton-impl-2026-09-25|`ad38e9775c9a`|Newton预算全量红控P3-NEWTON-RED的日志与记录：KernelTests 59/59、WorldTests 134/134四份、283个红控279个按登记变红，R83、R85、RN3由其它门检出后崩溃，RA21未检出（上限64下只增加工作量），待后续批次处理。|0|
|refs/heads/claude/v2-p3-0-2026-09-24|`991b92166f6d`|P3-0证据与README：以c1701f1重跑斜坡与零阶保持短动态四条、差分规则对照R60四条、round充气拆分2到32子步与第二阶段五条零阶保持抽查，填齐README并加入限制、审查与修复及编排者裁决；验证了短动态0交叉0反向0拆分、斜坡下段间抓力与面积残差尖峰消失、零阶保持抽查五条逐帧记录与第二阶段相同。|0|
|refs/heads/claude/v2-p3a-2026-09-24|`d36a63a81c39`|P3-A审查修复后的全量run-math日志：编排者以ed6ca5f（World同50f6ec1）跑完（79分钟），验证了两种后端KernelTests 59/59、WorldTests四份61/61、R1至R91与本批20个摩擦红控共111个全部变红。|0|
|refs/heads/claude/v2-p3b-2026-09-24|`16d2a76be891`|P3-B审查修复后的全量红控日志与README：编排者以4871c8b重跑R1至R110，更新R106至R110实测列与全量结论；验证了110个红控全部变红且各自命中预定的门。|0|
|refs/heads/claude/v2-p3c1-2026-09-24|`968cc277448b`|第三阶段P3-C1审查修复的日志、叠放动态与README：在db24309工作区重跑绿门（两种后端KernelTests 59/59与此前逐字相同、四份WorldTests 69/69、P3-M接触单元门12/12），R127与R131至R135全量WorldTests各自命中预定的门，R115至R130只跑C门全部命中；叠放CD1三档在2.26至2.77s才分开，README把CD1结论限于并排放置并新增「审查与修复」一节逐条记录。|0|
|refs/heads/claude/v2-p3d1-2026-09-24|`4d3bc7fb8783`|P3-D1审查修复的证据与README：在与976b181相同的工作区上重跑绿门（两后端KernelTests 59/59与ac1ea04逐字相同，四份WorldTests 76/76且非GS行与ac1ea04相同），命名门逐个核对R141至R150、重锚的R127与R136及GS7、GS10、GS11、GS14上的旧红控共25个全部变红，并按976b181重跑六种气体动态与已提交结果逐条相同，README补「审查与修复」一节与新门、新红控；全量红控R1至R150待编排者重跑。|0|
|refs/heads/claude/v2-p3d2a-2026-09-25|`42935dc7bcb8`|P3-D2a审查处理第三块：README按审查A1至A9改写（摘要、实施、门与红控表、与设计的出入第3与11到14条、三种设置对比与Q72五档表、κ本身与挂接方式的分开归因、LF4b第二句原因、事件表、复现命令、限制与未决），新增第10节逐条列出结论、处理与验证读数。|0|
|refs/heads/claude/v2-p3e1-2026-09-26|`e6a1df8908fa`|P3-E1审查修复：水环境登记阻力与变质量账本门|0|
|refs/heads/claude/v2-p3h-2026-09-25|`1e844525f744`|P3-H README加「独立审查H1至H4」（四条都成立：H1撤回未提交帧的层级命令与H2(f)、H2的HD6(c)、H3改为储能跳变恒等式并如实写残差为前渐近的数值耗散、H4的HF1；各附红控RH18至RH22），同步结论、控制器接线、门表（12门）、红控表与重生统计（304个）、单独验证、P3-H-RED的预期（146/146、304行ok）、与设计的出入第4条、限制、复现与文件；绿门：四份WorldTests 146/146，确定性哈希两份134个旧门与math-rv逐行相同，非确定性两份只有W2的哈希种子字段，P3-H新门中只有H2、HD1、HD6的读数行变了、HF1新增；math/review-h3-probe.log为H3探针读数（临时门已删）。|0|
|refs/heads/claude/v2-p3h-hold-2026-09-25|`fa3655beafb4`|Archive complete P3-H hold red and green evidence|0|
|refs/heads/claude/v2-p3m-contact-2026-09-23|`3f8f51b10d25`|按独立审查的K01至K11补齐接触侧数学门：摩擦冻结量的切向与λ净力、耗散账本值、手阻尼c/h单位、移动项m_i/M均匀场、抓力读数符号、弧长高斯权重形状、分离势较小者规则与单物体净力对弦长及F_sep·D/ℓ_ref的界，F4逐档记录后判门，run-math.sh在红控无FAIL行时不再中途退出；新增12个红控，重放绿门12/12且22个红控全部让点名的门变红，实现未改。|0|
|refs/heads/claude/v2-p3m-gas-2026-09-23|`bf7ec8111848`|按审查确认的9条问题修复P3-M气体、介质与退避侧：退避控制器「仅单次移动」到普通层改为只复位（与1.x setLayer相同，垫片同改），测试新增GS6f（G在N(f_L)与各格点连续及对μ的独立求积）、GS6g（g即2.x气室A_goal）、H1n至H1p（各原因返回读的窗口与门限、自由缝宽参考、接触力读法），扩展H1c、H1g、H1h、H1l与E6带孔整环，GS6c斜率门收紧到设计的1e-9，README修正GS7陈述并加「审查与修复」；验证了绿门37/37，32个红控（新增14个对应审查变异）全部至少让一项门变红，重放改为增量编译。|0|
|refs/heads/claude/v2-perf-opt-2026-09-24|`a623e645040e`|P-OPT审查修复的证据与README：以6aaced5重跑全量run-math（R1至R91）与逐场景轮换三臂顺序的性能对照（portable三轮、Accelerate两轮），README加「审查与修复」逐条记录P1至P6并同步门、红控、性能与限制；验证了两种后端KernelTests 59/59、WorldTests 51/51且W1至W46、W49、W50输出与5bdb33c逐行相同（W2默认哈希行除外），GOLDEN_BASE编译的W50哈希与常数相同，R1至R91全部变红且R1至R85没有丢失任何门，7个场景逐帧recordHash（opt）与stateHash（diagoff）与1098087相同，指令比opt 0.38至0.42、diagoff 0.25至0.35。|0|
|refs/heads/claude/v2-perf-profile-2026-09-24|`8253fe67195f`|新增data原型World step分阶段性能剖析（P-PROF）：插桩不改数值地对决策275成本场景、round与treble落地、两球相撞按阶段分解每帧CPU（portable为主、Accelerate单线程对照），并在TMPDIR副本上实测pattern缓存、装配复用、材料去临时数组、CCD宽相与诊断量关闭五项原型；验证了插桩臂与各不改数值的优化臂在7个场景逐帧记录哈希与未改源码相同、诊断关闭臂状态哈希相同、未改源码Accelerate臂与决策275归档逐行一致，计时标注并发负载与性能核筛选。|0|
|refs/heads/claude/v2-perf-struct-2026-09-24|`c3dd11848591`|P-STRUCT审查修复：run-struct.sh改为用git archive从SOURCE_COMMIT（默认32e8405）取源码并按全部编译输入的哈希重编与记录，par臂只在待解island不超过缓存容量时提前查找（补容量1与2的Accelerate门与崩溃红控），逐位门要求帧数与末帧stopReason相同，补clipstat检验（投影不是线性尾部的唯一原因）、热启动加1e-9m补跑（碰撞差异是判据内提前停止）与单球倾倒时机分析，并统一占比数字、裁决归属与并发说明；验证了新脚本下base与不改数值两臂6个场景和在已改Kernel与World的分支克隆上从头编译运行均与base逐帧逐位相同，且计时请求的命令能从头跑完一轮。|0|
|refs/heads/claude/v2-phase3-design-2026-09-23|`7c27246bf57e`|按两位审查者的34条发现逐条修订第三阶段设计文档（绑定改为罚函数靠拢加汇合后线性等式约束、软重叠分离势改为饱和Huber、摩擦门计入滚动与精确蠕变式、化学势补跨室项并冻结材料参考、流出与推力按段起点冻结且推力均匀施加、满腔静水势加溢出项、变质量动量守恒、退避按原因照搬1.x驻留与返回并默认开自由缝宽、窗口缺席保留橡皮筋、标准气量固定与液体计入充盈映射等），新增M节审查处理；验证了1.x源码、需求原文、第二阶段质量表与externalWork符号，并用一次性脚本复核了分离势储能、蠕变比值、k_r(5)与静水势交界导数的量级；仅文档改动。|0|
|refs/heads/claude/v2-portable-cholesky-2026-09-23|`5e38a122687a`|按独立审查与对抗核验逐条修复可移植稀疏Cholesky的七条问题：README与类型注释记录+inf主元与Accelerate的差异并新增主元探针、改正超节点注释与动态run负载，分阶段计时加入同负载交替的S1臂并撤回数值分解与整次求解变快的跨运行结论（同一运行内P/S1符号分析0.33到0.62、数值分解0.92到1.09、整次Kernel全局求解0.94到1.05，数值分解的1.5倍判定标为与负载有关未定），新增随机无结构pattern门P12、强化P5失败后合同、run-math.sh加进程时限与总判定退出码及两进程dump判FAIL，新增红控R7到R10；验证了P1到P12全过、R1到R10全红、两进程9577行位模式与审查前相同、两后端KernelTests 59/59与WorldTests 26/26且日志与审查前逐行相同、portable不设单线程两次26/26逐位相同（计时与另一轨并发，负载8.25到4.96）。|0|
|refs/heads/claude/v2-preview-2026-09-24|`2449b53450b1`|完成动态预览第二轮审查修复（V1至V6）：喉道形态参数改回取相邻腔并对其负值部分设门，充放气只报告窗口补上充气前与放气后的空态，新增2.x自检与质量文件哈希核对并收紧第0帧容差，脚本自动复制清单与日志，按1.x逐顶点λ反解喉道λ并据实测改写README；从头跑完record-v2.sh与render.sh（状态0，帧文件与上一轮逐字节相同），十三条视频、清单与日志全部重出，故障注入验证了质量哈希与顶点错位都会失败退出。|0|
|refs/heads/claude/v2-preview2-2026-09-25|`c5c0c42839db`|第二批2.x动态预览：在d3dbe8b（P3-A摩擦、P3-D1真实气量、SSF-Q67资产）上复制改写第一批管线，出两只round挤压（有摩擦、μ=0对照、先充到极限的高压变体）与round、notes经气嘴充到标准与极限再放空的2.x视频和1.x并排对照共七条，并按neck_main口径登记颈长颈宽、挤压形变、滑移、抓力与腔压；验证了四个序列全部completed且同一输入重录逐字节相同、2.x自检与1.x推导核对通过、SSF round关键帧上e_L复现SSF-Q67表的+0.881、单条视频不超过0.5 MB，Sources、Tests、Kernel.swift、World.swift未改。|0|
|refs/heads/claude/v2-round-neck-2026-09-25|`1c2b3dc5ef25`|新增round颈部与球身候选批（Q69）：复制SSF生成器与认证器实现结口前整段颈部的fullneck颈框（肩部过渡带与乘性横向律），用balloonc编出三种球身乘三档极限颈长共九个round三态资产并全部通过C1到C12（C12新增均匀鼓起、无凸起、无细锥等门，五条红控全红），出三态叠放图与总览，并用P3-D1真实气量与产品渲染器离屏出B1-L17与当前SSF-Q67 round的充放气对照视频（均completed）；推荐B1-L17，未改共享脚本、Kernel、World、Sources、Tests与Resources。|0|
|refs/heads/claude/v2-round-neck2-2026-09-25|`d1245f5f2615`|修正round颈部v2的独立核查问题RN2-V1到RN2-V5：过渡带改为沿弧长映射（极限horn形flare、边比r在S_B到λ_ref·0.98之间、放气=极限/λ_ref），标准态flare改为单调凹圆角接B0尾部40°锥，内部点改为行权重，收口锥改圆弧、圆滑收口间距下限0.8mm且c_H=6；标准与极限逐边逐三角都不超λ_max（严格），放气到标准到极限逐边逐三角只拉伸（颈管三角按Q72允许0.98，实测0.992），渲染残余翻转只剩结口耳三角6个。认证器新增lambdaMaxOK严格判据、onlyStretchOK与renderFlipOK（BalloonRenderMesh复刻），C1到C12全过且C2为正，红控R1到R9全红（R6为上一轮资产）；运动学时序改为逐顶点、按宽度放大率的平滑颈部权与C1单调插值，重出三档视频与截图；尺寸表与图给出颈管与含flare两种颈长读法并与上一轮v2、B0-L17并排；README加核查问题处理一节。只含本目录。|0|
|refs/heads/claude/v2-round-neck3-2026-09-25|`a7003f46e457`|round颈部v3.2（RN32-2026-09-25，Q74补充1至4）：腰作为颈管当前状态到球身当前状态的平滑过渡（cmax_σ构造，默认与调低档恒等不变），很软档停住时为末端接未充气球身的长条形气球，c-i与c-ii两个变体；分区曲率半径门、最宽处以上外凸门、停住与停住后收腰/鼓包门、看不出前沿门，16条故障红控与v3.1、v3实现红控全红；网格边缘留白6mm（渲染日志182降到6）；SSF认证重跑；只含证据，待需求方目检。|0|
|refs/heads/claude/v2-ssf-q67-2026-09-25|`28e408881c16`|按独立审查S1至S6修订SSF-Q67批：认证器（Python与Swift同改）在生成器模式下不带sidecar也做C11与C12、缺sidecar时C7与C8判失败，C12主体项对无孔形状改为269尺度对1与主体相似残差的门（有孔只报告），新增只报告的逐边与逐三角超λ_max读数，README改写toEmpty阶段随分数增加的Newton负担、0.995标为按P3-D1的暂定值并列出P3-D2a与P3-D2b的重核条件、补全ProbeAsset.masses的读者与超λ_max的参考几何；验证了七资产两种认证全过且证书只新增字段、对照门gatePassed且最大差不变、原有八条静态红控失败清单不变、新增R-S1a、R-S1b、R-S4全红且修改前的认证器对它们判通过。|0|
|refs/heads/claude/v2-ssf-q67-perasset-wip-2026-09-25|`89bcbf73536e`|WIP：逐资产极限拉伸分数续跑轨（wf_8815415d-1ca）被编排者停止时的未提交改动（需求方2026-09-25确认统一0.995可接受，不需重做），原样保存在旁支供参考；未验证，不合入。|1|
|refs/heads/claude/v2-ssf-swift-2026-09-24|`7e9dd031b5f3`|完成SSF的Swift移植审查修复（S1至S6）：认证规则改由调用方指定并在产品规则下加孔比精确等于ρ_H_eff与sidecar规则声明检查，新增厚壁双孔输入syn-twoport、C3的D→N自接触夹具、rule2drop与c3dn变异体、rerun_all.sh与R14混沌路径的门定义，用当前代码重生成全部结果并改写README；验证了阶段A门通过、150次记录认证判定全同且过门、106次重生成过门、产品模式40个输入全过且C2为正、syn-twoport在ρ_H=0.45下经认证演示规则1、四个变异体全部被发现。|0|
|refs/heads/claude/v2-tri-state-ssf-2026-09-23|`8d5b5d3a7da3`|SSF第二轮审查逐条修复：认证器新增孔质心随主体平移的C5位置门与放气关键帧对决定5闭式映射的C8核对、C5目标不再跟随sidecar的tube与sink开关、C9改称粗检，流测试新增孔边法向速度与偏心圆孔点汇核对并记录多孔薄壁拒收类别，修正README与设计文档中被推翻的数字与说法；验证了生成资产逐字节不变、默认39个输入C1到C10全过且C2为正、新红控R16到R20与F6、F8按预期检出、sweep通过与失败项不变、阶段C除时间戳外不变。|0|
|refs/heads/claude/v2-world-contact-2026-09-23|`7c7ea1de0c6b`|决策272审查修复结果：D1与D2改为从cc8d354提取Kernel与World重跑，D1除CPU时间与提交号外逐字段相同，D2走当前默认seed路径（(b)接触与分离各早1帧，其余物理量变化不超过2%，两变体0次拆分）并记录seed与拆分字段；README增加「审查与修复」一节，同步W11、W16、W18至W26、R1至R25、D1与D2数字、completed与输入零阶保持的偏离说明及限制。|0|
|refs/heads/claude/v2-world-phase2-2026-09-23|`b3fb06d36c55`|决策272第二阶段审查修复的动态重跑、分析与README：从4ef26eb重跑push七条（逐值相同，路径外功合计逐位相同）并把8条落地延长到10s，分析脚本的静止判据加趋势条件、回弹极限改用观测阶与能量恒等式闭合，README改正加入能量尺度、D8松手后能量去向、D10静止名单（7条改为5条，bunny normal为慢速倾倒、bunny deflated为衰减摇摆）、回弹极限（tau=0时e约0.90）与路径外功规则，新增「审查与修复」逐条记录10条问题与R47至R53；验证10s运行前240帧与2s运行逐值相同、8条全部完成且0拆分0交叉0反向。|0|
|refs/heads/claude/water-render-fix|`d6061b640951`|留档donut腔间液体流动实测：流动顺利无阻碍，另登记单点抓取转不动装水球|0|
|refs/heads/codex/boundary-local-projection-20261002|`5350c599dae6`|experiment: screen bounded boundary projection on real shapes|1|
|refs/heads/codex/external-neck-docs-2026-09-27|`bf8722a37502`|Clarify neck-chain evidence status after Q78 visual acceptance.|30|
|refs/heads/codex/external-q10-lifecycle-2026-09-27|`243e3b70b852`|区分已确认的窗口关闭、最小化和离屏保留，并让2.x球窗连接按这个顺序处理，相关短门16/16。|1|
|refs/heads/codex/external-red-equivalence-2026-09-27|`8dfbbe006cd6`|Record the 488bad3 316-item red judgment comparison.|3|
|refs/heads/codex/external-world2-snapshot-2026-09-27|`5de827bf9d36`|候选步进成功时连同帧返回完整2.x快照|3|
|refs/heads/codex/liquid-integration|`74c405bb0838`|为图案预览接入自定义颜色与预设RGB刷新|0|
|refs/heads/codex/native-baseline-2026-10-02|`95e184e90eac`|docs: freeze independent handoff and pause keepalive|0|
|refs/heads/codex/paused-1.5.17|`78908249bbe5`|docs: record final cleanup footprint and closeout|0|
|refs/heads/codex/q71-world2-port-2026-09-27|`10bfd32f3e5e`|Test Q71 World2 local-fill timing port|2|
|refs/heads/codex/q82-adapter-seven-shapes-2026-09-27|`98342a68a8fa`|test q82 adapter across seven q67 shapes|1|
|refs/heads/codex/q82-gate-prep-2026-09-27|`8ca7d6c01281`|test: compare Q82 triangle fill delta metrics|2|
|refs/heads/codex/solver-feasibility|`4a70035a52fc`|保存累计XPBD约束行基础原型与解析红绿证据|2|
|refs/heads/codex/unified-fit-gradient|`54a7ef60baff`|修正U3d相似拟合链式梯度|17|
|refs/heads/codex/unified-principles|`0366799e17ae`|保存非线性共同求解原型：冻结5绿3红，重线性化8绿|1|
|refs/heads/codex/v1-app-backport-plan-20261002|`be96d3a52c5f`|Keep restoration settings and input gas order until publication|11|
|refs/heads/codex/v1-backport-2026-10-02|`e576a86bebbb`|Keep restoration settings and input gas order until publication|13|
|refs/heads/codex/v1-core-backport-20261002|`88c8bafd8617`|Validate chamber totals and calibrate archives with actual birth law|5|
|refs/heads/codex/v1-g2-fluid-demonstrator-20261002|`ab794aa34905`|固定组2源码通过86门和56独立oracle并提交B_V接入边界|15|
|refs/heads/codex/v2-air-drag-kernel-2026-09-23|`b8f97de72dc2`|Add implicit quadratic air drag to v2 data kernel|1|
|refs/heads/codex/v2-app-integ-2026-09-26|`31bc7057014a`|Integrate Q62 rotation setting transport|0|
|refs/heads/codex/v2-behavior-kernel|`c7e9fba9bd81`|assess global material energy solve|12|
|refs/heads/codex/v2-behavior-probe|`55d419397d92`|冻结真实三角局部形态候选证据|18|
|refs/heads/codex/v2-c2-g-integration-2026-09-27|`5de45ce27771`|记录迁云授权核对与单次重试拒绝|0|
|refs/heads/codex/v2-c2g-solver-2026-09-27|`872ad0360d30`|Batch Accelerate Schur solves for three-ball binding|3|
|refs/heads/codex/v2-contact-boundary-energy-analysis-2026-09-23|`e4b1c77bdcd4`|Verify local corrected contact Hessian and Schur gradient span|2|
|refs/heads/codex/v2-contact-boundary-kernel-2026-09-23|`383cb0c3a4d9`|原型接入边界积分接触能量及完整力分解|1|
|refs/heads/codex/v2-coupled-material-probe|`053e27999d6f`|Record seven-shape normal smoke|36|
|refs/heads/codex/v2-curvature-2026-09-23|`c02a20f0212f`|接入2.x数据原型的接触几何正曲率行|33|
|refs/heads/codex/v2-curvature-dynamics-2026-09-23/worktree|`3c0eb762da5e`|Record notes free drag full gesture comparison|56|
|refs/heads/codex/v2-gas-species-bridge-2026-09-26|`778d5d46897a`|接入逐球换气与新球默认气体命令|36|
|refs/heads/codex/v2-global-energy-cholesky|`45eb3110f5a4`|cache global solve sparse structure|14|
|refs/heads/codex/v2-held-gas-2026-09-26|`b7ad3ceb29f8`|接入按住持续充放气到逐球产品场景|33|
|refs/heads/codex/v2-integ-d3-2026-09-26|`5b3c1a7580a2`|Record integrated P3-D3 targeted red controls|0|
|refs/heads/codex/v2-integ-f-d3-2026-09-26|`31ca2a305eb2`|Integrate P3-F softness with medium and hold|0|
|refs/heads/codex/v2-integ-f2-2026-09-26|`6586bced2aff`|Integrate F2 relative-speed dead zone with P3-E1|0|
|refs/heads/codex/v2-integ-q65-iteration-2026-09-26|`d8db8189905f`|Regenerate red patches for Q65 overload tolerance|0|
|refs/heads/codex/v2-integ-rabbit-render-2026-09-26|`73d6f32e390b`|Record merged rabbit render short gates|0|
|refs/heads/codex/v2-integ-red-speed-2026-09-26|`fe1a24d45dd7`|Audit red runner against current 342 controls|0|
|refs/heads/codex/v2-material-dissipation-kernel-2026-09-23|`3d54fde695b4`|Resolve world contact energy scales and feasible motion boundary|3|
|refs/heads/codex/v2-mixed-gas-kernel-2026-09-27|`15dc32814ddb`|归档混气内核红控与静态盘点证据|2|
|refs/heads/codex/v2-n1-dynamic-bodies-2026-09-26|`64ab55622cc6`|Implement runtime World body insertion and removal|0|
|refs/heads/codex/v2-n2-window-stream-2026-09-26|`00c760fbc327`|Add streaming window frames and runtime removal to World|0|
|refs/heads/codex/v2-n3-half-plane-2026-09-26|`c4e499dc7a74`|Keep survivor wall release after body removal|6|
|refs/heads/codex/v2-n3-product-bridge-2026-09-26|`1ad4edfaad5f`|Bound N4 gas residual against plain controls|66|
|refs/heads/codex/v2-n7-seed-certificate-2026-09-26|`c0009a97f7fc`|Sum N7 certificate weights by body-window pair|1|
|refs/heads/codex/v2-neck-axial-work-2026-09-23|`66312f219499`|记录f120颈轴向虚功分解与保持段读数|4|
|refs/heads/codex/v2-neck-geometry-provenance-2026-09-23|`c11f742d72cd`|记录round与treble标准态可见颈几何来源|1|
|refs/heads/codex/v2-notes-face-release-energy-2026-09-23|`8dd9a4ccaba1`|Diagnose notes face-only release mechanical energy from f264 snapshots|10|
|refs/heads/codex/v2-notes-stiffness-provenance-2026-09-23|`06869d213336`|Correct notes stiffness provenance after normal-slack overwrite|2|
|refs/heads/codex/v2-p3c2-2026-09-26|`04cf3d98ba17`|Add provisional shared-nozzle contact exception and targeted gates|1|
|refs/heads/codex/v2-p3c2-exclusion-review-2026-09-26|`1a46202699a1`|Validate shared nozzle boundary controls and 1000 perturbations|5|
|refs/heads/codex/v2-p3d2a-chain-2026-09-26|`5863a1703706`|Prototype neck and waist local-fill chains for P3-D2a|1|
|refs/heads/codex/v2-p3d2a-chain-followup-2026-09-26|`a81a6844c16f`|Add strict Q82 asset adapter|20|
|refs/heads/codex/v2-p3d2a-lf7-review-2026-09-26|`1b0df7ae0894`|Record LF7 short gate and kappa static risk evidence|3|
|refs/heads/codex/v2-p3d2b-local-fill-2026-09-26|`ec089162f679`|Apply Q71 neck timing per local-fill balloon|8|
|refs/heads/codex/v2-p3d3-2026-09-26|`b8dc612f76c5`|Add prescribed vent short gate and seven nozzle red controls|0|
|refs/heads/codex/v2-p3d3-review-2026-09-26|`189f0f749d65`|Review P3-D3 jet flux and relative-air ledger gates|0|
|refs/heads/codex/v2-p3f-softness-2026-09-26|`bd7b86ef3c64`|P3-F add per-balloon softness mappings, frozen snapshots and focused gates|0|
|refs/heads/codex/v2-p3g-2026-09-26|`0ea20fc26eb6`|P3-G verify exact binding with ground contact and atomic rollback|6|
|refs/heads/codex/v2-p3h-f2-deadzone-2026-09-26|`32f9fd472935`|Verify F2 deadzone short gate and RH35 control|0|
|refs/heads/codex/v2-p3i-matrix-2026-09-26|`e151e082a5ef`|Prepare P3-I GSD4 shape-state matrix adapter|7|
|refs/heads/codex/v2-p3j-app-2026-09-26|`b9f0ff239edc`|Prepare 2.0.0 content menus and single-surface handover|0|
|refs/heads/codex/v2-p3j-rabbit-render-2026-09-26|`75ed329156b1`|Cap render flip threshold for neck chain rabbit-cookie|1|
|refs/heads/codex/v2-poisson-growth-audit-2026-09-23|`d3509043b7c7`|Audit Poisson geometric growth on equivalent annuli|1|
|refs/heads/codex/v2-pressure-neck-2026-09-23|`0969f078bdec`|Record full notes gesture with objective material dissipation|21|
|refs/heads/codex/v2-product-merge-2026-09-27|`e65e7b51728c`|Bridge World2 grab and mixed-gas archive round trip|0|
|refs/heads/codex/v2-q10-window-lifecycle-2026-09-27|`0e4e08393296`|Preserve window bands across Space gaps and remove confirmed ended windows|1|
|refs/heads/codex/v2-q22-display-birth-2026-09-26|`7aa945116aa8`|Map Q22 display-aware birth placement in 2.x scene|27|
|refs/heads/codex/v2-q62-rotation-2026-09-26|`bef89f7f568e`|Prepare Q62 rotation settings for the 2.x World adapter|0|
|refs/heads/codex/v2-q65-controls-app-2026-09-26|`35e09bbbccef`|Prepare Q65 sleep and overload solver controls|1|
|refs/heads/codex/v2-q65-island-sleep-2026-09-26|`68b300e58a00`|Add Q65 island sleep prototype and short gates|1|
|refs/heads/codex/v2-q65-iteration-option-2026-09-26|`f18b4930170c`|Add optional overload Newton tolerance for Q65|1|
|refs/heads/codex/v2-q65-slow-time-2026-09-26|`3601485712d8`|Make Q65 slowdown advance simulation time slowly|0|
|refs/heads/codex/v2-q71-neck-softness-2026-09-26|`a36e02e07452`|Add per-shape neck softness defaults and per-balloon overrides|0|
|refs/heads/codex/v2-q73-size-2026-09-26|`8c38214623b3`|融合Q65慢动作与Q71/Q73及P3-J App，57项短门通过|0|
|refs/heads/codex/v2-q80-product-bridge-2026-09-27|`9356932f5dd8`|对齐Q80混气内核与产品桥并通过定向短门|42|
|refs/heads/codex/v2-red-speed-2026-09-26|`24932e1b40c7`|Retire five Q77 water-content red controls|3|
|refs/heads/codex/v2-shape-pressure-kernel-2026-09-23|`785e85e43489`|Add explicit normal-area material reference for shared-cavity prototype|2|
|refs/heads/codex/v2-shape-pressure-separation-design-2026-09-23|`3e80eb6813f8`|Document static normal-to-max reference and pressure-goal split|1|
|refs/heads/codex/v2-shared-cavity-pressure|`33e5c861d853`|冻结接触几何正曲率离线候选|32|
|refs/heads/codex/v2-startup-diagnosis|`205090972b62`|Archive shared inflation reference experiment|10|
|refs/heads/codex/v2-world-product-bridge-2026-09-26|`85a67301c700`|Route explicit World2 candidate through App physics thread|18|
|refs/heads/codex/v2-world2-gas-commands-2026-09-26|`c45e345d31dc`|接入离屏多球逐球气体命令与原子门|30|
|refs/heads/codex/world2-g-app-experiment-2026-09-27|`8e120825ff1a`|Add opt-in World2 connection experiment argument|1|
|refs/heads/codex/world2-global-softness-2026-09-27|`ff715d2b53f0`|接通2.x全局柔软度设置|1|
|refs/heads/design/liquid-contact-basis-20261029|`be4e583a3642`|记录连通接触基裁减排除依据与保全字段的替代边界|56|
|refs/heads/design/liquid-unified-material-response-20261029|`af9e23ca8490`|提出一次局部材料响应的独立简化方案|59|
|refs/heads/diag/liquid-grab-anchor-stages-20261029|`37d483c7e927`|记录关键抓取步的锚点阶段位置|59|
|refs/heads/diag/liquid-grab-constraints-20261029|`cdedbc82bfda`|记录抓取关键步的约束方向与余量|60|
|refs/heads/diag/liquid-slow-step-20261029|`56382e4a6784`|记录已接受慢步的阶段与接触规模摘要|56|
|refs/heads/external_audit_solutions|`c853baa484b3`|fix(solution-a): align history after reference endpoint backoff|8|
|refs/heads/fix/liquid-app14-local-boundary-contract-20261028|`9ab84eabbc05`|记录Treble合同修复与Heart自由预测首拒并保全恢复链|29|
|refs/heads/fix/liquid-local-boundary-contract-20261028|`9a4cdaba4931`|局部交叉修补与完整物理边界统一合同保留真实终检|27|
|refs/heads/fix/liquid-unified-pose-origin-20261028|`b73e5b93a1f2`|记录统一pose App14实际恢复和30帧证据，保持60fps开放|25|
|refs/heads/main|`4f0bdf3722fc`|Record product bridge Q79 selector mirror|0|
|refs/heads/perf/liquid-area-gradient-20261029|`ddb993de4786`|记录湿态面积梯度对照结果与合流及存储边界|48|
|refs/heads/perf/liquid-async-wet-publication-20261028|`6774ace74545`|Record paired wet product performance result|61|
|refs/heads/perf/liquid-core-pipeline-20261028|`137601a12dfb`|docs(liquid): 记录连通性候选实测未净提速与App9恢复闭环|22|
|refs/heads/perf/liquid-grab-inertial-limit-20261029|`1031174cd263`|按响应速度提高抓取力有限上限|57|
|refs/heads/perf/liquid-grab-response-bound-20261029|`cb3fa4eb15ce`|按弹簧与阻尼需求限定抓取力|58|
|refs/heads/perf/liquid-hermitian-operator-20261028|`12da8baa5bc7`|perf(liquid): preserve unpromoted Hermitian operator experiment|23|
|refs/heads/perf/liquid-hydrostatic-progress-20261028|`af0866e26c5d`|完成静水短路337步产品循环与零步恢复并记录52Hz及存储收口|44|
|refs/heads/perf/liquid-invocation-pose-20261028|`02a76f886eae`|复用ContactSolver调用内材料几何准备并验证原链与隐藏App|34|
|refs/heads/perf/liquid-local-curvature-app14-20261028|`c2a4ef42e17d`|在App14复测单尺度材料求解并保留保持拒绝证据|26|
|refs/heads/perf/liquid-origin-batch-20261029|`bb7a7fc69d21`|批量恢复共享接触起点并保留所有约束|56|
|refs/heads/perf/liquid-paired-real-operator-20261028|`e7f30830d661`|docs(liquid): record App12 evidence and insufficient performance gain|24|
|refs/heads/perf/liquid-pose-context-20261028|`95e6205f6416`|补证拒绝候选未发布及接受态释放接续仍失败|25|
|refs/heads/perf/liquid-preparation-pipeline-20261028|`6860b0aaf397`|docs(liquid): 记录App10求场收益完整闭环与冻结云端交接|23|
|refs/heads/perf/liquid-prepared-material-pass-20261028|`803fa7bc12ef`|封存三项材料简化的限定收益与真实保持拒绝恢复入口|29|
|refs/heads/perf/liquid-product-loop-20261028|`231565875163`|核清当前发布与GPU依赖并交接Core锁内湿态准备边界|41|
|refs/heads/perf/liquid-single-material-pass-20261028|`2928b75d1966`|湿参考体统一接触后的单次材料响应以替代旧重复求解|27|
|refs/heads/perf/liquid-static-responsibility-20261028|`ce600b331958`|chore: release obsolete SDK caches and guard future test outputs|38|
|refs/heads/perf/liquid-terminal-witness-20261028|`078c9eb97732`|短路最终孔内部见证查询并验证真实产品循环有限收益|36|
|refs/heads/perf/liquid-wet-pair-20261029|`acf9d3ee16f2`|交接两湿体纯准备Core与匹配回退验证并收口本轮测试数据|50|
|refs/heads/perf/liquid-wet-publication-20261028|`6ad4c95280f6`|交接同tick湿态值接口与原帧合流契约并记录验证边界|46|
|refs/heads/release/liquid-1.1.0-candidate-23a95aea-20261028|`0a300c515dfa`|Add persistent no-argument liquid release launcher|3|
|refs/heads/release/liquid-next-native-20261028|`ab39bbd587f4`|docs(liquid): record hydrostatic R2 App8 delivery and exact restore|20|
|refs/heads/release/pure-gas-8fcb318c-20261028|`3bc88a447432`|Ship self-contained native BalloonSpace 1.3.0|3|
|refs/heads/svg-next-native-20261028|`b2a877468ab2`|Record self-contained SVG runtime relocation and native authoring closure|20|
|refs/heads/verify/liquid-final-velocity-release-20261028|`315a92ffc166`|Record db0e native hold recovery and App16 bounded validation|30|
|refs/heads/verify/liquid-reference-material-release-20261028|`c55457e0bf65`|Record frozen reference material native consumption and fixture recovery|27|
|refs/heads/verify/liquid-single-scale-db0-release-20261028|`ed064c0898dc`|Record00da native matched-chain gain and App17 tail evidence|33|
|refs/heads/wip/retreat-and-notes-2026-09-17|`efc1216ebce8`|未验收的工作树改动留档：退避三条单向阀的修复、解缠守恒化，与三个离屏探针|1|
|refs/heads/worktree-agent-a08ad8c0200014f1b|`0b74b17b4eab`|轨U2调查README补记本轨分支与提交号，方便U3接续时定位|2|
|refs/heads/worktree-agent-a0edadd2142083ef5|`51733a1a4779`|图案配置页签六条实测缺陷：画布 aspectFit 与真实贴图预览、两栏宽度不随内容变、删叠加位不再越界崩溃|0|
|refs/heads/worktree-agent-a193d17733f479c7e|`18fd539a16a7`|耳朵吸入：跨球缠绕改用一致侧推开（第二十九批缺陷7）|0|
|refs/heads/worktree-agent-a1eb7ab29a2629420|`b35b17142d7f`|节能热压力：判据从「从哪一档开始」改成用户输入的温度数值|0|
|refs/heads/worktree-agent-a5fa54fe74a13a76b|`cf534e9c688a`|补上README里的提交号|0|
|refs/heads/worktree-agent-a67d8b0ee4e960685|`78cc2a139390`|放气态拖不动、拖拽时膜高频抽动、两只放气球乱跑：三条真因定位并修复|0|
|refs/heads/worktree-agent-a72a547013b4f8f8f|`370fd06e6a8c`|留档补齐：顶点级静压分布图与图表、核心十二套件 83 项 0 失败的回归记录|0|
|refs/heads/worktree-agent-a7a377c401313c4de|`c07a5da324b7`|描边拐角改圆角扇形默认、轮廓细分修翻转三角、渲染管线加4×MSAA（1.1.0反馈第7、9条渲染侧）|0|
|refs/heads/worktree-agent-a7ec9ee6ef12c4e84|`a177ac424da2`|第16条：图案配置页签七小条修复，接入真管线预览|0|
|refs/heads/worktree-agent-a8b0be03bca34e954|`e46ede65c5d0`|退避闪动轨：补上核心慢批的测试数字|0|
|refs/heads/worktree-agent-a9d7a16537d6635b2|`dced76d02cf5`|IF-5：新增气体种类，GasSpecies 由枚举改值类型加注册表，GasMixture 定长数组改按槽位|0|
|refs/heads/worktree-agent-aa0b1b1c3db90515e|`15b465aa2c23`|出生自交兜底：第三段判据由「装不下」改成「装不下且真自交」（编排者定案）|0|
|refs/heads/worktree-agent-ac6c53ada7f477b0f|`ba8676be5c62`|修图案画布不透明度那条红线：判据量错了东西，改判据不改实现|0|
|refs/heads/worktree-agent-ae56a95676ca23868|`3d5e8b1b7c59`|气嘴不再跟着喇叭口膨胀、颈改为轴向伸长、气嘴顶墙的自激扭动修掉（第三十批第2、3、10条）|0|
|refs/heads/worktree-agent-aec6f1cba30048d7f|`f55aa21476b1`|四项菜单变更：父项可点、逐球禁用退避（IF-9）、两级移动、菜单栏顶层三项|0|
|refs/heads/worktree-agent-aecec5351f02a1dca|`101e623cca30`|方案B15测试提效：两层跑法（并行+串行），慢套件opt-in|0|
|refs/heads/worktree-agent-aed456a7c59210e6d|`c124b5ff3f0c`|轨U3d：改绕中轴的旋转体模型，局部深度D_e=r_i+r_j替换全局深度、几何体积V=½Σπr²Δz替换面积幂映射，并按n_std'重标定重跑|4|
|refs/heads/worktree-agent-aefed3c70671339f5|`1d660cb53919`|修后层退避球抢窗口点击（缺陷A）与窗口挤压延迟瞬移（缺陷B）|0|
|refs/heads/worktree-agent-af48dc5a4d878b4f5|`dbf886c4152c`|第21条补充：位置重映射加两道闸、诊断记下镜像态|0|
|refs/heads/worktree-agent-af801c3e82eb162ef|`883a1ce472a5`|决策：节能第三批，节能模式、三个触发条件、四种行为、设置项、菜单栏两项（排期批三）|0|
