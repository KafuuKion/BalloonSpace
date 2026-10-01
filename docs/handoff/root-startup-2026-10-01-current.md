# BalloonSpace主执行者重启入口

最新功能检查点：单条绳断开与独立设置入口Release回归已结束，394通过、1单屏跳过、0失败，145个必需方法全部通过。生产接线已应用；原始失败仅为新增临时缓存生命周期错误假设及旧菜单期望未包含设置入口，已更正并保留证据。当前NSWorkspace公开API按同标识默认定位到1.2.2build16，下一2.1.0候选内部构建号改17并全局持续递增，尚未打包，菜单栏图标显示仍待核验。App已停止，无屏幕共享。本地性能工作仍暂停。

2026-10-01最新优先事项：需求方仅通过build6连接体验，菜单栏图标缺失，未访问设置、未测试节能。系统菜单栏列表只见开启的BalloonSpace-1.2.2，无2.x条目。Root新增只读statusbar IPC、气球右键设置入口及application reopen打开设置，并已应用单条绳scoped队列/原子快照身份接线。全部增量正在Release统一验证，不能声称已通过。独立debug图标诊断因物理线程栈不足提前退出，不是正常build6崩溃证据；两次诊断原设置与存档已恢复，App已停止。只使用Release继续，目录data/menu-bar-icon-missing-2026-10-01/和data/rope-and-settings-entry-regression-2026-10-01/。此前文内未集成、实施中、未编译的绳候选段落是历史状态。

最新功能终点：HEAD里程碑`859bb58`，2.1.0build6已打包，16项包核验、315通过/1单屏跳过功能回归、12项指定App节能原生检查通过。原设置/世界逐字节恢复，全部App已退出，未开屏幕共享。最新工作树由GPT-6.1 Sol负责单条绳命中/右键断开，增量未编译；接续前先核对其文件所有权，AppDelegate只交patch由Root集成。此前「正在构建」措辞是历史状态。性能仍交外部agent，尚无候选回传，不得恢复本地benchmark。

最新接续决定：外部性能agent已开始算法优化，本执行者暂停性能探索、benchmark与原生性能采样，优先完成连接菜单/窗口边缘比例锚点及指定应用独立节能来源。隔离SparseRefactor修订候选实际29项非benchmark检查全通过，尚未测量性能或应用生产；benchmark准备包已封存并拒绝执行。下方21项及剩余8项未执行的段落是历史准备状态，已由本段和`nonperformance-priority-2026-10-01.md`取代。原生性能阻塞仍存在，正式版本未发布，Notes交错后慢移仍在2.1完成后处理。当前设置/节能代码所有权已归还Root，后续修改前仍需查最新文件分工。

日期：2026-10-01。本文是当前主执行者的新对话启动入口，优先于更早的会话快照；项目总约定仍见`CLAUDE.md`、`PROJECT_MAP.md`和`docs/development-guide.md`。开发使用显式路径提交；2026-10-01新增授权允许达到可验证里程碑后自主private push，首次建库/推送仍由需求方执行，须先取得并核对private remote。当前HEAD为`372efc0111ea73e6f90eb63f1a8595b0048c2fa7`，版本2.1.0build5。2.1.0build5原生ABBA测量已结束，四个owned App进程均exit0，主执行者记录App已关闭。新对话不得启动同一App或重跑长测，除非明确需要且和用户现有授权相符。

## 最短启动段，可直接复制

继续`~/Documents/Dev/BalloonSpace`本地工作，先停止旧主执行者，避免并行主线操作。性能算法已交外部agent，本地暂停算法探索、benchmark及原生性能采样，等待其候选后做本机验证。按`nonperformance-priority-2026-10-01.md`先推进功能：连接数量菜单、固定窗口边及比例锚点、指定App独立节能来源已完成，Release功能回归315通过、1单屏跳过、0失败，123个必需方法全部通过；读取`connection-and-application-energy-2026-10-01.md`和`data/d1-d2-product-regression-2026-10-01/runs/initial/final-verification.json`。初始记录脚本失败不等于测试失败，原始证据已保留。功能App包build6已通过16项核验，随后12项原生节能检查通过；完整绳交互仍待实现，右键单条断开增量由子agent实施中。源码原基线`372efc0`、原包2.1.0build5；继续前先查实际HEAD、工作树及最新构建记录。SparseRefactor修订候选29项非benchmark检查已全部通过，未测量或应用生产，其冻结资料禁止改写。持续性能仍阻塞正式2.0/2.1发布。液体水条件尚不满足，Notes交错慢移仍留在2.1完成后。简单任务使用Luna，高难任务显式使用GPT-6.1 Sol；独占编译最多4路，独立测试9路，屏幕/Metal串行，App测试后退出，不增加其他App权限，已有28分钟keepalive不复制。

UTC23:43:26启动隔离短门执行器`root_run_short_gates_build_fix.py`，先4路Release编译，再9路18项测试，所有输出写`short-gates-retry/`。执行器SHA为`0d61b827c02210fb08ea8239cdd7e87c08b318dd3d2949ec720c46097f4a30d1`。首次`short-gates-executed/`仅因构建子命令参数错误在编译前exit64，源码没有变化，日志保留；新执行器改为本机支持的`swift build --build-tests`，不能把首次记录当数值失败或通过。

## 当前2.0修复、2.1功能与发布门

2.0 Dock、窗口挤压/接触和物理性能修复已进入当前2.1产品线。用户对之前窗口挤压与接触几何给过实际产品反馈，但持续性能问题仍未解决。2.1最多4路独立岛并行、产品接线、稀疏基础矩阵缓冲写入已进入HEAD。每个互相接触或连接的岛仍联合求解；独立岛的外层Newton/约束求解顺序保留，但同一岛内不同气球的材料装配已可通过cohort并行，总并行预算最多4路。配置上限不等于实际worker占用。

最新产品集成Release回归`data/investigations/scalar-buffer-candidate-2026-10-01/product-integration-regression-retry/`四阶段全部exit0：Release构建111.344秒，九worker完整slow进度1154/1154、exit0，屏幕串行38项中37通过、1项因单屏跳过、0失败，独占nil基准两项均PASS。254项代码/测试/资源输入SHA在测试前后完全相同。原始同源码首次构建在编译前被沙盒阻止全局Clang模块缓存，exit1；这是环境失败，不是代码失败，也不计为通过。测试结束后`Info.plist`从build4改为build5，仅版本元数据变化，其他253个捕获输入匹配。

最新同包build5原生ABBA见`data/investigations/scalar-buffer-candidate-2026-10-01/native-run-372efc0/README.md`与同目录`analysis.json`、`measurement-samples.tsv`。App版本2.1.0build5，revision`372efc0`，runner SHA`12f19cc709b5b835ec56f1ca3fa0bec18a16a4d3c6895171a78f8766aac983d1`，事件558条、`experiment.finished.success=true`。顺序为未启用缓存、启用、启用、未启用；cohort并行装配四个arm均开启，worker上限4，每arm12个测量样本。四个owned进程均exit0，世界与设置原始bytes完全恢复。缓存模式经每个测量样本的ping与metrics确认，World2均published且无failure；同一metrics快照内generation、`observedFrames`、`lastTick`和`latestWork.tick`一致。

按四个arm顺序，普通层presented统计均值/中位数约为30.83/29、33.58/30.5、33.75/30.5、29.42/29次/秒；物理发布约31.08/29、33.75/30.5、33.83/31、29.75/30次/秒。full标签子集也约32至35次/秒；标签只对应某次metrics快照，混有idle的arm不能按标签缺口推算完整full秒数。simTime/墙钟、workTotals的首末采样差和精确12秒窗口边界差已分别记录。presented计数不是光学FPS，物理发布不是呈现率；本轮ABBA只是短时描述性比较，不证明因果或统计显著性。应用仍持续约30多次/秒，按现行验收仍低于每秒60次目标，正式发布阻塞没有解除。

新SparseRefactor复用v1候选已完成4路隔离Release编译，exit0；随后9路18项短门全部失败，输入没有漂移。根因是错误把Apple库symbolic输出属性当成真实矩阵输入属性；独立2×2诊断和原始失败均已留档。v1未进行benchmark或应用生产，正独立准备真实输入签名v2。先检查`data/investigations/sparse-refactor-research-2026-10-01/candidate/short-gates-retry/execution.json`、`session-init-diagnosis.md`及`candidate-input-signature-v2`是否已有新终点；不要重复启动v1，不改其冻结记录。v2必须重新过正确性门后才独占配对测量。当前生产缓冲写入已应用，离线计时收益不证明真实帧率改善。旧337项数学故障注入与未变异基线结果只适用于当时冻结的旧源码；当前Kernel等数学源改变后最终数学red适用性复核/重跑尚未执行，不得宣布当前build5全数学门通过。候选、隔离freeze和历史red产物不能改写或复用成当前证明。

全局测试资源规则：在既有授权和预算内自主错峰安排，Release编译最多4路，slow/定向测试最多9路，屏幕/Metal共享资源套件串行；大RAM构建与测试运行不重叠，性能测量不与大回归并跑。SwiftPM`[n/N] Testing`是分发进度，不是逐项PASS；必须按XCTest逐项结果及汇总统计。测试/测量完成就退出owned App。2.1连续低速仍为发布阻塞，不能再描述为少数偶发低于60次/秒。

## 长期需求顺序及未关闭范围

完整决定以`docs/handoff/expanded-backlog-decisions-2026-10-01.md`为准。排除当前2.0/2.1发布收尾和液体水内容物本体后，已授权顺序如下：

1. 完成发布阻塞与build5数学/产品验收。回归自动化结果不能替代持续原生运动发布表现和用户真实交互感受。
2. 2.1完成后处理Notes气球交错后的自行慢移。用户本次确认要做，但必须等2.1完成后开始。冻结8场景基线已完成，约8.567秒进入睡眠导致之后长轨迹冻结；没有重现左右头部交错，长时静态段不能证明长期平衡。先从原需求恢复数值门槛，不自行添加阈值。
3. 处理明确留待后续的能力：Notes局部充盈完整物理与产品化，包含完整充气/静置/放气循环、LF3/LF12账本、无拒绝段及用户目检；SVG自定义形状导入，允许用户选择气嘴或颈区域、调颈长，认证失败明确回退标准气嘴；局部唤醒仍保持保守全场唤醒，后续如做须受影响接触/连接分量局部唤醒且失败后从已提交状态重算；窗口自动让位和冻结后重建仍需真实round持续受载、交错、恢复接触和F4阈值门。Notes试验默认关闭，历史完整放气在第2359段`seedTriangleInfeasible`失败；不能把离线或短门写成完整功能验收。
4. 低优先级1.x后期需求和旧模型核实：按已选气球数量变化的连接菜单(D1)、指定App独立节能来源(D2)、拉伸透明度与真实材质观感(D3)、图案编辑器/菜单的真实体验目检、可选过载Newton迭代削减的长期能量与观感验证、橡皮筋绳珠碰撞与绳重反作用。图案数据、预览、保存、既有球右键图案菜单批次1至6已实现，未完成的是排版/画布手感/菜单可发现性的目检。过载削减设置和产品接线已存在且默认关闭，保留长期效果验证，不重做接线。绳珠反作用仍是低优先级，不得升入明确后续高优先组。旧模型形状参数稳定性(Q47)和SoftBalloon残余运动(Q48)只在接近发布时再核实旧现象是否映射到2.x；暂缓，不声称当前2.x故障。
5. 以上后续组之后修复EDR(扩展动态范围)启用后的基色变暗、镜面高光未超过paper white。用户已在MacBook Air与XDR MacBook Pro都观察到，不能按设备能力排除；默认EDR关闭，验收要同时保持SDR输出、EDR非高光基色及透明边缘并证明高光越过paper white。
6. 最后调研可开关、可调模糊量的气球实时桌面背景模糊。现有Apple API路线、屏幕录制需求和未知项见`data/investigations/live-balloon-background-blur-2026-10-01/`。完成研究后依据成本、实时跨窗口效果、模糊量控制和保色自行决定是否实现；难以低成本满足时交报告即可。公开资料没有Liquid Glass blur半径数值，不得猜。
7. 液体水内容物工作继续受用户原条件限制：只有本次会话所有授权工作范围全部完成且用户仍未返回，才开始。本次用户已返回，因此当前不启动液体水任务。不要将之前液体水研究当成当前授权开始实现的条件。

较早的1.x后期决定也继续有效：D1窗口连接点在建立时选定窗口边，窗口移动按屏幕局部比例保持端点；1只连最上层窗口、2只互连、3只以上普通连接禁用并解释，「永远在一起」不受数量限制。D2指定App按bundle identifier及系统启动/退出通知，不增加高频轮询，退出后默认自动停用该独立节能来源，用户可选择保持到手动解除；不得覆盖温度/电池/手动等其他原因。N4/F4旧长门在9月27之前记录的边界仍有效：发生过交错、未重接触或无边界诊断的旧数据不能改写成安全证书；后续`n4-f4-current-readiness-2026-10-01.md`已区分机制测试、用户接受的标准工况披露与尚缺真实验收。旧模型探索必须与SoftBalloon实际边界区分。

## 可交给外部平台agent的无冲突任务

三个独立任务包与复制给agent的完整任务段见`docs/handoff/external-platform-work-package-2026-10-01.md`。可分别处理：EDR基色/高光渲染候选；实时背景模糊官方API调研；图案编辑器与菜单UX审阅及最小候选。每项都必须从本节HEAD独立checkout/worktree开展，输出patch、实际验证记录和Markdown，不得直接改主checkout，不修改物理Kernel/World/Executor/网格，也不得改`AppDelegate.swift`等集成入口。必要集成改动只交未应用的建议patch。模糊任务当前只调研，不实现、不启动App、不请求权限。图案批次1至6已完成，外部review不得重做数据模型、持久化或既有渲染接线。

## 接手纪律、定时任务与历史证据

- 模型按任务复杂度选择：简单任务可用Luna，高难任务显式使用GPT-6.1 Sol；没有固定主执行模型的约定。
- 已有「BalloonSpace 2.x接手保活」自动化，按每28分钟检查授权工作是否仍需继续。不要另建重复的28分钟keepalive自动化；任务完成后按其既有约定停用。其存在和ACTIVE状态见`docs/handoff/resume-session-2026-09-30.md`，自动化是否运行不等于工作执行证据。
- `scripts/dev/keepalive.sh`是另一种提示缓存脚本，现有实现55分钟后退出，只用于主agent等待已派发子agent回报，不得复制成第二份，也不得用它轮询或等待长跑。预估超过1小时的长跑按CLAUDE.md与`docs/development-guide.md`流程交由用户本机命令增量记录，不静默sleep。
- 查旧状态时按当前commit、日期、原始日志和输入SHA交叉核对。早于9月27的历史事项没有因日期自动失效，须依据`expanded-backlog-decisions`、9月19日需求决定、9月27交接及后续代码明确标成有效、已替代、已撤销或待核实；禁止把失败的旧夹具未经当前代码核对当作现行bug。
- 清理旧文件只能移动到项目内`__deprecated/`，不得删除。不要复制已有的保活脚本、自动化、冻结结果、runner或注册表来绕过其边界。
- 更新项目资料时先检查同一文件是否归属另一任务；本次已生成的外部任务包和本启动入口先由主执行者复核，再更新其他状态文档。当前文档未授权修改生产源码。
