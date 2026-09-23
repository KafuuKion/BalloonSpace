# Claude Opus 5.5 2.x进展与中断恢复记录

本页由编排者在每个阶段结束时更新并提交，用于需求方离席期间的决策留档与意外中断后的手动恢复。接手入口仍是`docs/handoff/claude-v2-next-stage-2026-09-23.md`；本页只记录其后的实际进展、编排者裁决和恢复方法。

## 当前状态（2026-09-23晚）

|轨|分支与worktree|状态|
|---|---|---|
|世界接触首批（决策273）|`claude/v2-world-contact-2026-09-23`，`.claude/worktrees/v2-world-contact-2026-09-23`|已合入main（`74be68e`），文档`01c05b9`|
|世界接触第二阶段（决策275）|`claude/v2-world-phase2-2026-09-23`|已合入main（`e3889f2`）：I1到I3与审查10条修复（`4ef26eb`、`dda6a53`）；合并前编排者复核KernelTests 59/59、WorldTests 38/38与红控R1到R53日志|
|单SVG自动三态（SSF，决策274）|`claude/v2-tri-state-ssf-2026-09-23`，`.claude/worktrees/v2-tri-state-ssf-2026-09-23`|已合入main（`63210f8`）：第二轮实施决定3到7、审查12条全部处理（`d6929b3`）；合并前编排者复核七资产重新编译逐字节相同、阶段A默认除耗时外逐字节复现|
|可移植确定性稀疏Cholesky（决策276）|`claude/v2-portable-cholesky-2026-09-23`|已合入main（`9b1cc3d`）：S1、S2与审查7条修复（`cdbb2d6`）；合并时补齐三个数学门脚本的编译列表，编排者在合并结果上复核两后端KernelTests 59/59、WorldTests 38/38；空闲机器计时待编排者重跑（命令见证据README）|
|第三阶段设计（仅文档）|`claude/v2-phase3-design-2026-09-23`|已合入main（`f72a362`）：草稿`0d62afd`，两位审查34条（2条critical：绑定刚度按结口质量取值小几个数量级、软重叠分离势在大重叠下爆炸）全部修订为`4e0a1fd`；编排者抽查摩擦模型与门后认可；K节21条口径登记为Q58按建议默认继续|
|第三阶段纯数学部件P3-M|`claude/v2-p3m-contact-2026-09-23`与`claude/v2-p3m-gas-2026-09-23`|已合入main（`dcda279`、`8635f54`）：接触侧绿门12/12、红控22个，气体侧绿门37/37、红控32个，各含审查修复（11条与9条），编排者复核后合并；未接入World|
|第三阶段P3-0|`claude/v2-p3-0-2026-09-24`，`.claude/worktrees/v2-p3-0-2026-09-24`|运行中：InputSchedule（目标类分段线性、速率类分段常数、段终点取值、inputTime原子提交、零阶保持对照）、账本新行与端点规则、dampingRate守卫与R-P3-0a、R-P3-0b，之后审查与修复|
|性能剖析|`claude/v2-perf-profile-2026-09-24`，`.claude/worktrees/v2-perf-profile-2026-09-24`，基点`829598d`|运行中：在临时副本插桩，按阶段分解1、2、3、5只round与单球、两球场景的每帧CPU（portable为主），排序候选优化并对前2到3项实测，之后独立审查；只写证据目录，不改Kernel与World|

需求方2026-09-23晚锁屏离席至次日：期间只做离屏测试（命令行编译、数值运行、Python出图后按文件查看），不调用Chrome或任何浏览器，不截屏、不启动需要显示的App、不做nextDrawable或EDR显示侧测试。

需求方2026-09-23更正：当前阶段遇到的问题即使涉及核心算法，也先由Claude自行尝试解决，真正高难的才交Astra（已写入接手文档）。

## 额度中断（2026-09-23晚）

三条工作流的子agent先后报「You've hit your weekly limit · resets Sep 26 at 5pm (Asia/Singapore)」。按项目约定额度不足只记录不实施：编排者停止派出新工作，把各轨中断时未提交的产物保存为分支上的WIP提交（见上表，均未验证），未合入main，也不再运行保活。SSF第二轮（决策274）在中断前已合入并复核，不受影响。

额度恢复后（2026-09-26 17:00 Asia/Singapore以后）的续做顺序：

1. 世界接触第二阶段：先在worktree复核`563ec68`（按`world-contact-phase2-2026-09-23/math/`的run-math.sh重跑KernelTests、WorldTests与全部红控），决定保留还是回退I3中间产物，再派实现者完成I3（挤压松手、叠放、七形状三态、成本、回弹分解），之后做两位审查、核验与修复，全部通过后编排者复核并合入main，登记决策275。I1与I2的实现者已自报的结论（例如窗口角点撞球边中段时自由球被击开而非压入约20mm、resize外功另记时空路径线积分）在审查前不写入状态文件。
2. 可移植稀疏Cholesky：复核`3d2b6a0`（`portable-cholesky-2026-09-23/math/run-math.sh`），完成S1剩余项与S2，再审查与修复；计时在机器空闲时由编排者重跑。
3. 第三阶段设计：对`0d62afd`跑两位审查与修订，编排者审阅后合入main并登记需求空白，再按文档的实施批次派工。
4. 原会话内可用`resumeFromRunId`续跑（第二阶段`wf_839ccb8b-b5b`、Cholesky`wf_754ecb68-976`、设计`wf_a5ea3397-e5f`），已完成的agent从缓存返回，但失败的agent会从头开始而不知道WIP提交，续跑前应在提示中补写WIP提交号；新会话则按本节重新派工。

需求方2026-09-23 22:30告知额度已恢复，三条轨当晚续跑（同一运行ID续跑，已完成的agent从缓存返回；续跑提示补写了WIP提交号与复核要求），工作流脚本副本在`.claude/worktrees/_wf-scripts/`。第二阶段I3的WIP显示push-treble、squeeze与cost-5均以`acceptPathContact`在第3层拆分后失败，中断的实现者判为接触距离上沿凸角切向滑移时直弦x0→x切进角点，已开始实现「直弦不通过时按(x0,W0)→(z,W1)→已接受Newton迭代点→x的折线逐段认证」的接受规则；编排者原则上认可（任何经认证的连续无接触路径都证明无隧穿），要求续跑者先用失败现场确认原因、补数学门与红控，并交审查者专门核验该规则。

## 编排者裁决记录

1. 决策273（已登记于开发指引§4.1）：Newton用尽outer预算但通过全部接受检查的段照常提交；fill与grab每次step内零阶保持，帧内连续输入斜坡在接入气体输入时实现；Accelerate多线程稀疏分解不能逐位复现，data逐位门统一`VECLIB_MAXIMUM_THREADS=1`，产品内核须改用确定且不依赖Accelerate的可移植稀疏Cholesky。
2. 外部几何直边按固定世界间距5e-3m共线拆分作为反向积分源点（实现选择，理由见`data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/README.md`）。
3. SSF设计（`docs/handoff/v2-tri-state-reference-ssf-design-2026-09-23.md`第0节）：max结块随主体相似；默认孔比ρ_H=0.72登记Q55；第二轮决定3到7（孔形保持改外部Neumann流、薄环逐孔`ρ_H_eff=max(ρ_H,ρ_tube(f))`、放气态颈身按λ_std^(-1/2)缩小并登记Q57、无装饰SVG合成标准颈并登记Q56、手动三态结块相似只上报）。
4. SSF阶段A触发的停止规则第3条与薄环、孔细长化问题不再交Astra，由第二轮自行修正；有限阶段B证实动态孔按净面积同比例缩放作者孔度量，颈的normal→max伸长变宽全部来自压力，结口稳定。
5. 恢复系数：第二阶段分解表明h→0约0.19，主要来自271材料黏性；暂不改tau，摩擦接入后与notes释放一并重评，偏闷与否由开发包目检决定（决策275）。
6. SSF第二轮审查的三项遗留（已登记于决策274）：多孔总份额超过0.7213时逐孔ρ_tube使外轮廓缩小，产品移植时f改取全部孔的总份额；κ按修正后的s_m重算留到产品移植，不为0.00024的孔比偏差重跑一小时determinism；无装饰颈长×1.5保持Q56建议默认，等需求方在开发包目检。认证器C9只作粗检。
7. balloonc无装饰颈合成属于1.x资产编译器改动，七个现有资产逐字节不变，不影响1.2.2build16的运行时，按决策274合入main；产品包未重出。
8. 第三阶段设计（`docs/handoff/v2-world-phase3-design-2026-09-23.md`）按审查修订版采用：改World.swift的批次等第二阶段合入后开工，纯数学部件P3-M即刻在main上分两条轨先行；Q11「永远在一起」按汇合后精确等式约束实现（不合并粒子，保持每球拓扑与质量）；液体水按保留静水势、删减晃荡与腔间转移的默认继续（Q58第7条），均待需求方目检。
9. 第二阶段两项裁决（决策275）：接受检查按「直弦或经seed与Newton迭代点的折线」任一认证路径；账本外功以端点规则为准，路径线积分作诊断。P3-M气体侧的两处出入：遮盖退避只看覆盖比（2.x中延迟对没有接触力，要求挤压会使遮盖退避不可达），遮盖返回沿用1.x的0.35s驻留门，设计HD6按此修正。

## 后续顺序（编排者计划）

1. 第二阶段：已完成，合入main并登记决策275（2026-09-24）。
2. SSF第二轮：已完成，合入main并登记决策274（2026-09-23晚）。
3. 第三阶段按设计J节分批：P3-M已合入；P3-0（输入调度与账本）之后分两条轨，轨一P3-A摩擦→P3-C1层级与延迟加入→P3-C2共享气嘴→P3-H退避，轨二P3-B抓取→P3-D1单气室气体→P3-E1介质→P3-F柔软度→P3-D2多气室，交汇后P3-D3气嘴流出、P3-G连接，P3-E2液体待Q58第7条确认，最后P3-I组合回归。
3a. 性能：第二阶段测得5只round单线程每帧中位0.213s，可移植Cholesky返回后先做按阶段剖析（装配、接触、CCD、账本、求解），再定优化批次，账本等诊断量在产品路径中可关闭。
4. 可移植确定性稀疏Cholesky已合入（决策276）；待办：空闲机器重跑bench，产品内核接入设计（BalloonCore须可在无GUI环境测试）。P3-0分支基点早于本合并，合入时须给它复制来的run-math.sh补上`PortableSparseCholesky.swift`。
5. 行为门通过后按项目流程接入Sources、跑受影响产品回归、出dev包供需求方目检。

## 意外中断后的手动恢复

- 查看各轨提交：`git -C ~/Documents/Dev/BalloonSpace log --oneline main..claude/v2-world-phase2-2026-09-23` 与 `git -C ~/Documents/Dev/BalloonSpace log --oneline main..claude/v2-tri-state-ssf-2026-09-23`。子agent每完成一步就在分支上提交；未提交的中间文件留在对应`.claude/worktrees/`目录，可用`git -C <worktree> status`查看。
- 复核世界接触数学门：在对应worktree或main中运行`bash data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/math/run-math.sh`（约10分钟，含红控）。只看绿门时可按该脚本前两段单独编译运行KernelTests与WorldTests。
- 新开Claude会话恢复时，先读本页和接手文档，再按「后续顺序」从未完成的一项继续；工作流运行ID只在原会话内可续跑，新会话需重新派工，已提交的结果不必重跑。
