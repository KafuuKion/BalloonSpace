# Claude Opus 5.5接手BalloonSpace 2.x下一阶段编排与实施

状态基线：main提交`f279595`及Astra于2026-09-23定稿的决策272。接手时以main顶部状态为准，并读取下文列出的合同、只读审查和几何分析证据。

## 项目目标与当前边界

1.x已验收并维持`1.2.2build16`。2.x当前按行为优先推进，所有新模型和验证继续留在独立data原型；main的`Sources/`和产品测试未改。本阶段不要为准备交接出包，也不要重跑A到E旧产品测试。默认单SVG应通常自动生成合理三态，手动编辑是独立能力，不要求用户每次手工修形。其他正向行为包括局部连续挤压与自然恢复、气球主体保持形状、颈部长度和宽度都能随压力增长，不能把整球变硬或整体平移误判为局部恢复。

9月19日Fable任务包及早期完整物理方案属于上一阶段设计探索，不能覆盖当前决策。原Fable编排文档已说明最新用户决定优先，并指出旧计划曾被决策234/235等修正。本交接按当前main证据、决策266至272和本次明确的用户分工执行，不从旧任务包恢复已被取代的工作。

## 接手读取顺序与行为要求

先读本文件、`PROJECT_STATUS.md`顶部、`data/investigations/rehaul-2026-09/BEHAVIOR-ACCEPTANCE.md`与272两份合同，再按工作读对应证据README。开发指引§2、§3.3、§7、§8、§10.1的工作/世界调度约定继续适用，具体旧求解器要求以最新2.x裁决为准。不需重读全部历史决策。所有可追溯历史资料留原调查目录或`data/archives/`；`__deprecated`以后会清空。

正向要求不能缩成不穿透：须柔软、弹性、局部变形和自然恢复；颈在deflated→normal可先鼓再缩，normal→max须随实际有效压力可见伸长变宽；结口稳定、孔环鼓起时孔适度缩小、放空态可折叠且静置衰减。Command+左键拖拽和旧精确力值不作硬基准，按压可后置或重做；水可删减但不改1.x既有功能。其它未撤销的气体、环境、柔软度0/100、连接和退避要求仍须在替换产品前接回。CPU/长期运行成本必须测量，当前data数学/notes局部门不构成App性能或完整手感通过。

## 已选择的data原型组合

- 决策266选择`boundaryIntegratedBarrier`边界积分接触能量，替换旧逐边重复累计；固定`h=1e-5m`。完整能量、梯度、Hessian、固定自由度和PSD近似数学门53/53通过，两个红控分别检出漏`g_perp`和漏共享校正。notes 12帧前门、384帧手势与round/treble四条后置回归均已完成。接触候选的模型定义和验证边界见`docs/handoff/v2-contact-discretization-review-2026-09-23.md`，原型见`data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-boundary-integration/`和`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-boundary-integrated-contact-2026-09-23/`。
- 决策268在固定normal参考的face-only颈对照中选择uniform-face三角材料，移除重复膜距离边并保留knot跨边。该限定门通过，但相同改动在固定支撑notes释放对照中释放更快，尚未通过产品手感。不要把零stop/cross/invert等同于行为通过。证据见`docs/handoff/v2-membrane-energy-and-pressure-2026-09-23.md`和`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-face-only-contact-2026-09-23/README.md`。
- 决策269的显式global mode分离normal以上的形状材料参考与raw形状面积目标，数学门55/55通过，round和treble各270帧周期完成。treble实际孔面积normal至max增加70.59%，不是缩孔；normal至max缩孔的通用参考生成仍未解决。旧默认路径不因此自动切换。证据见`docs/handoff/v2-shape-pressure-separation-2026-09-23.md`及`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/README.md`。
- 决策270将notes资产的质量按normal材料三角面积份额分配，并将静止空气中的二次阻力放入同一隐式材料步。数学57/57通过，错误`h²`红控56/57。normal初态完整D轨384帧无stop/cross/invert，但释放末边界速度仍0.246703m/s、去刚体形变6.140mm，不能称静置或手感通过。见`docs/handoff/v2-release-inertia-and-air-drag-2026-09-23.md`和`data/investigations/rehaul-2026-09/behavior-prototype/physics-1x-mass-drag-audit/README.md`。
- 决策271在每个隐式子步冻结起点`F0`，使用线性化应变率耗散，保留静态弹性能不变。数学59/59通过，故意漏掉`/h`的红控58/59；已否决的有限Green应变差候选在指定路径做正功`+0.0864`，冻结算子对应`-0.72`。有限时间步的有限旋转存在四阶离散耗散，不要写成精确旋转不变。

## 决策272设计合同与新几何边界

Astra已定决策272，继续现有2D近似动力学，未改产品代码。双球各保留自身拓扑、质量与腔，实际接触或连接时组成联合系统；对称跨球接触能量的梯度、各球材料/惯性块和面积约束共同求解。地面按半平面处理，窗口用包含真实圆角矩形的保守外包折线作最终可行域，SDF只作宽相筛选。移动窗口不允许从已处在窗口内部的旧球位置直接做障碍Newton：先由真实无约束预测y构造严格正间隙seed z，再以z初始化原惯性目标求解，最后把位置、速度、质量、气量/参考进度和窗口时间原子提交。此合同仍待实现和分门验证，不能描述成已支持地面、窗口或多球。

作者几何继续与动力学分工。现有作者三态可继续做内核及资产工作；受支持的单SVG默认自动生成合理三态仍未解决，手动编辑是独立能力。原样Poisson自由边界增长被否决，因为解析等面积圆环在目标面积到达前闭孔。该数据是圆环几何反例，不是实际treble或donut多边形的闭孔预测，也未运行Poisson真实资产演化。详细约束见`docs/handoff/v2-world-contact-contract-2026-09-23.md`、`docs/handoff/v2-reference-authoring-decision-2026-09-23.md`和只读审查`docs/handoff/v2-contact-world-design-audit-2026-09-23.md`；圆环推导、积分、原始资产输入与脚本见`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/poisson-geometric-growth-audit-2026-09-23/README.md`，来源提交`99592f4d393724bb32ccfea976e93fecc6669722`。

## 决策271唯一候选的行为结果

全形状统一`tau=0.04s`只是一个产品建模假设，不是乳胶实测，也不是从notes搜索出的最优值。短段40个释放子步全部黏性离散功非正；随后完整固定支撑notes手势384帧0 stop/cross/invert。保持末边界速度RMS由对照`0.079204m/s`降至`0.000227m/s`；释放末`f384`相对normal去刚体形变由`6.140mm`降至`3.648mm`，边界速度由`0.246703m/s`降至`0.051699m/s`，仍在运动。末30帧边界速度RMS均值`0.193176→0.094043m/s`。动态峰抓力`5.139→5.548N`，约增8%。保持末抓力`4.1597→4.1645N`、形变`61.623→61.408mm`接近；但对照保持末仍有`0.079204m/s`边界速度，因此不能叫静态平衡或静态手感通过。`f384`速度平方份额为平移21.5%、转动29.7%、非刚性48.7%，不能把剩余运动都归为刚体运动。末30帧分项因未保存位置和速度向量而未补算。

当前决定是保留这一条通用耗散候选进入跨形状验证，不扫tau，不再叠加全局速度衰减。完整模型及限制见`docs/handoff/v2-objective-material-dissipation-2026-09-23.md`和`docs/physics-v2-behavior-model.md`。

## 原型来源和重放入口

数学来源提交为`56a5d4c37f6f77fa58ae9efdde4a81e452d9bcc2`。data原型代码位于`data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift`、`KernelTests.swift`，数学日志位于`data/investigations/rehaul-2026-09/behavior-prototype/kernel/objective-material-dissipation/`。此代码是独立data原型，产品`Sources/`未改。

短段结果、输入和驱动器位于`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-objective-material-dissipation-short-2026-09-23/`，入口为`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-objective-material-dissipation-short-2026-09-23/run-short.sh`。完整轨结果、两张图、逐帧和速度分解位于`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-objective-material-dissipation-full-2026-09-23/`，入口为`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-objective-material-dissipation-full-2026-09-23/run-full.sh`。两个runner都从数学提交固定提取`Kernel.swift`到临时目录，避免误用将来更新的main Kernel；共用适配器和mesh资源已核对与数学来源相同。现有结果足以归档，不要为交接重跑。未来每个新验证都应保留真实输入、原始输出、摘要脚本与固定来源入口；若失败，写明实际失败帧/状态和后果，若通过则限定到实际测试范围，不把数值门扩大成产品结论。

## 后续分工与接手顺序

当前分工（需求方2026-09-23定案）：Claude Opus 5.5担任orchestrator并负责全部剩余实现与验证阶段，Fable不再参与；Astra只处理Opus 5.5无法解决的核心模型难题。决策272由Astra定稿，已在上节给出合同和来源。通用SVG三态作者几何尚无已通过算法，不能把Poisson反例报告成真实资产故障。

接手顺序：先处理272世界接触合同的局部门，双球能量与作用反作用、固定查询点面对目标共线拆边的PE-PP抵消、移动直墙在严格正间隙起点后的持续推进；每门记录冻结输入、预期、真实失败位置和后果。其后再扩到窗口角点、resize、已有资产三态、七形状及环境/多球行为；独立处理通用单SVG作者几何，不用手工编辑替代默认生成。行为门通过后按项目流程进入Sources、集成与出包，无需逐段向用户重新申请授权。当前data阶段不重跑A到E；真正改动Sources后，按受影响产品路径运行必要回归并按出包流程验收。

发现普通实现错误时由Opus 5.5或其派出的实现者直接修正，不为实现错误升级Astra。只有出现核心模型反例，才将冻结复现、当前候选数值、预测与后果汇总后批量交Astra；每批1个主问题，最多附2个直接相关问题。预计单项长跑至少1小时，需把taskID、commit、日期、可复制的一行命令、阶段性结果路径写入MD交用户在本机运行；不能只报耗时、让用户盯状态或让agent长时间轮询。继续使用现有agent上下文，不因模型版本变化重建会话。提交前核对索引，只提交显式路径，使用`git commit -F msg -- <paths>`，不push。证据放`data/investigations/`，历史候选放原路径或`data/archives/`，不覆盖旧结果、不移入`__deprecated`。状态文档按项目约定集中维护。

需求方2026-09-23更正：当前阶段遇到的问题即使涉及核心算法，也先由Claude自行尝试解决（独立候选、对抗核验与有界验证），只有真正高难的才整理后交Astra，交付时写明已尝试的做法及失败原因。

## 已更新的历史状态边界

本次已将决策266接触复核的「尚无结果」、决策269 handoff尾部的「270动态尚未开始」、模型求解段的「271尚无数学或动态」和自定义形状准备度文档中旧`areaWeightedBarrier`仍是当前阻塞等语句，标注为历史或改为当前状态。老段落保留供追溯；优先读取`PROJECT_STATUS.md`顶部、`PROJECT_MAP.md`和`docs/physics-v2-behavior-model.md`顶部，不把后文历史推导误当当前实现。

## 可复制的启动短提示

项目在`~/Documents/Dev/BalloonSpace`。先读`docs/handoff/claude-v2-next-stage-2026-09-23.md`及其指定的当前状态、行为要求与272合同；这份是本轮接手入口，旧Claude记忆或旧任务包不可覆盖最新决策。你接任BalloonSpace 2.x orchestrator，负责272合同及全部剩余行为阶段的实现、验证和集成；Astra只接核心模型难题，普通实现错误由你解决。当前data门不重跑A到E。先从main最新状态核对272合同，再用独立worktree实施双球联合接触及移动边界可行seed，按冻结复现验证真实行为和失败后果；再推进窗口、多球、已有作者三态与通用SVG自动生成。默认单SVG通常自动生成合理三态与可独立手改，两项分别验收。达到行为门后按产品规范接入Sources、跑相应产品回归并完成集成/出包，不需逐阶段重新申请授权。仅核心模型反例按1主问题加最多2个相关问题批量升级Astra；长跑至少1小时把taskID、commit、日期、一行可复制命令和阶段结果路径写入MD交用户本机运行。保持tau=0.04s单一候选，不扫tau或再叠全局速度衰减。原始输入、输出、脚本和日志归档于`data/investigations/`，逐主题显式路径本地commit，不push。
