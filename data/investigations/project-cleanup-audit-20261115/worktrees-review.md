# 工作树清理方案（2026-11-15，只读审计）

目标是最终只保留主工作树`~/Documents/Dev/BalloonSpace`。目前登记有效的实体有主树、Gemini候选树和`data/worktrees/`内6棵；另外在`~/.codex/worktrees/__deprecated/`发现6棵仍有实体但登记指向旧位置的历史Codex工作树。它们不应漏计。`.claude/worktrees/`不存在；本次按Git登记、Codex工作树根和Gemini项目根查找项目副本，没有遍历其他私人目录。完整路径、HEAD、分支、逐项脏路径、忽略项和34条旧登记见[机器记录](worktrees-review.json)。

采用[用户清理原则](../../../docs/requirements/user-guidance-20261030/SPACE-CLEANUP-USER-TEXT.md)的最小工作集：代码历史留分支，必要变更摘取为小补丁或归入已有专题，过时实验留结论，不为无用中间产物建立整树备份。已有归档用于核对，不把原样重建整树作为前提。所有退役仍是方案：先保护实际有价值的输入和现存dirty，确认无正在使用的写入者，再按支持的Git/管理器生命周期办理；无法恢复且无价值的对象按精确批次列清影响并依现行要求获批。项目暂停覆盖旧任务继续执行的假设，旧`ACTIVE`或`idle`只说明当时状态，不是永久保留理由。主agent随后在沙盒外成功查看`ps`，当时未见BalloonSpace、Swift、Claude或Antigravity进程；执行前应再次核对。

## 注册有效的工作树

| 工作树及身份 | 当前差异与判断 | 保留和退役建议 |
|---|---|---|
| 主树，`ee2a58cc`，`codex/v2-c2-g-integration-2026-09-27` | 约2.68万条未跟踪路径、130条已跟踪变更，含用户及其他工作；盘点时可能继续变化。 | 主树保留。按各专题整理，保护现有index及dirty。 |
| Gemini `external_audit_solutions`，`f175e8d15`，同名分支 | Git状态clean；相对主HEAD有8个提交，公共祖先到HEAD有18个源码/资源路径变化，含`ContactSolver.swift`、`SoftBalloon.swift`、`PhysicsWorld.swift`、Treble资源及App运行路径。忽略项含`build/`、缓存及continuation报告。 | 精确核对与主树dirty的冲突，保留有价值候选源码差异及实验/验证结论到`data/investigations/external-audit-20261114/`；挑选确有用途的包和报告。分支保留代码历史后退役工作树；丢弃其余完整检出、低价值缓存与临时输出。当前未决定把候选覆盖主产品源码。 |
| `h1-newwin-20261030`，`b78b8eaf`，detached | 相对主HEAD无独有提交；2个dirty源文件，83行新增，窗口新出现时退避。 | 依据`LOCAL-CONTINUATION-20261031.md`与`eval-newwin/newwin.patch`对照当前差异，保留有效补丁和结论到H1集成专题，之后退役整树，丢弃无价值中途产物。 |
| `h1-rollback-20261030`，`86ee90e4`，detached | 无独有提交；14个dirty源文件，896增/14删，帧事务回滚候选。 | 对照`eval-txn/rollback.patch`、`rollback-core.patch`保留必要差异与默认开关、尚存失败的结论到H1专题；然后退役整树。 |
| `h1-zerostep-20261030`，`a060b238`，detached | 无独有提交；2个dirty源文件，232增/27删。旧评审指出单独修gate1会造成整世界零步冻结。 | 核对并保留`eval-zerostep/zero-step.patch`和失败结论到H1专题；丢弃其余检出和低价值过程。 |
| `liquid-product-loop-20261028`，`56ea988e`，`perf/liquid-async-wet-publication-20261028` | 相对主HEAD有61个独有提交；15131条tracked删除，源码工作区无dirty。共同祖先到HEAD含大量旧基础提交，61项不可解释为61项新功能。 | 留现有分支、湿态异步发布与面积梯度关键结论和可定位源码；核对删除集合是否含应保留的删除意图，不复制全部已删除文件。归`data/build-evidence/liquid-product-loop-20261028/`；退役检出，丢弃重复工作副本及低价值中间物。 |
| `liquid-slow-step-20261029`，`823e1e6b`，`candidate/liquid-contact-gram-20261029` | 66个相对主HEAD独有提交，clean；涉及接触网格跳段、湿态性能及恢复问题，部分历史与上一分支重叠。 | 留分支和相关结果，现有`data/test-data/untracked/liquid-slow-step-app-20261029/`仅作为待审输入，选用结论转入正常专题；确认实际必要恢复引用后退役整树。 |
| `svg-next-native-20261028`，`9f621436`，同名分支 | 20个相对主HEAD独有提交；11431条tracked删除，源码工作区无dirty。包含SVG运行时和原生创作。 | 留分支及必要结论；`external-agent-progress-20261030/PROGRESS.md`点名`packaging/liquid/runtime-seed/recorded-obstacles.json`及其自定义形状`generated.balloonmesh`，先判定现行用途并保存有价值输入到`data/investigations/external-agent-handover-20261030/`。核对删除意图后退役整树，丢弃过时检出和中间物。 |

H1的候选补丁、基底和历史结论见`data/investigations/external-agent-handover-20261030/external-agent-progress-20261030/LOCAL-CONTINUATION-20261031.md`以及`data/investigations/h1-2d-cloud-integration-20261031/LOCAL-INTEGRATION-20261031.md`。这两份有用结论足以指导挑选，旧检查日期不证明当前文件与补丁一致；执行时只核变更项。

## 六棵外部回收站实体

这些实际路径为`~/.codex/worktrees/__deprecated/<名称>/BalloonSpace`。Git登记的原路径均不存在，因此显示prunable，但实体仍在回收站且`.git`仍指向主库管理记录。2026-10-15的[独立恢复核验](../codex-worktree-registration-repair-20261015/README.md)及[保全载体](../../archives/worktree-conservation-20261014/README.md)覆盖当时七树身份及原dirty值。现发现每树多出同样两份未跟踪CSV，较旧清单的当时状态有所变化：`baseline-seven.vertices.csv`为35,813,567B，SHA256 `12c81db42e0405429466e85f0af4aff5aed113bd535832f1326614df9d8c1f1d`；`seven.vertices.csv`为35,864,790B，SHA256 `35cad272743966520da7a2490fa9b1e28cec6985e305e94ad415e43d099c40de`。六处同名内容分别相同，主树对应路径当前不存在。先判断是否仍有证据价值，有价值则在`data/investigations/deflated-idle-vibration/`保留一份并更新索引；低价值则在待批对象中说明丢弃，不复制六份。

| 名称 / HEAD | 当前可见状态与处置重点 |
|---|---|
| `edr-msaa-coverage` / `ca4145d7` | 1个`BalloonRenderer.swift`修改、41个未跟踪；除上述2份外，对应旧39项。旧归档及结果可支撑摘取有用渲染源码/结论，剩余副本退役。 |
| `q71-world2-port-2026-09-27` / `e8dc3a68` | 2个上述未跟踪CSV；相对主HEAD2个独有提交，历史`.build`为缓存。留有用提交定位及结论，丢弃过时构建与检出。 |
| `q82-gate-prep` / `ba4e8e24` | 2个上述未跟踪CSV；2个独有提交。留有用结论和源码定位，退役检出。 |
| `v2-c2g-ccd-opt-2026-09-27` / `d222128d` | 2个`Kernel.swift`修改、9个未跟踪，含上述2份；旧资料有7项实验。留有用CCD源码/结论，低价值日志和检出退役。 |
| `v2-p3c2-integration-2026-09-27` / `bec9afc7` | 仅2个上述未跟踪CSV；无相对主HEAD独有提交。留所需结论，退役副本。 |
| `world2-g-app-experiment` / `ab3c3355` | 2个上述未跟踪CSV；1个独有提交。留需要的源码定位及结论，退役副本。 |

这些副本在项目外，实际处置需执行环境许可；其回收站位置不说明用户已批准永久删除。对六棵搬迁实体，可先逐棵以`git worktree repair`修复精确的新路径，再以`git worktree remove`移除；事前须完成方案批准、必要内容提炼以及HEAD、dirty、路径和活动写入者复核。若控制器或管理器拒绝，记录原错误并交由用户执行[默认只预览的脚本模板](worktree-controller-fallback.sh)，不以通用`rm -rf`替代。

## 旧登记与执行顺序

34条prunable登记中，6条对应上述仍存在的外部回收站实体；其余28条的登记指向不存在的路径，包括项目内H1两项和已退役的历史登记。每条路径、HEAD、分支保存在JSON。先核其原实体、保留范围及分支/管理器归属；六棵已搬迁实体按上述精确路径修复并移除，其他不存在实体的登记最终可执行`git worktree prune`；脚本仅展示`prune --dry-run`，实际prune另待最终方案批准；不要把「prunable」当成内容可丢或执行许可。登记元数据与工作树实体分开核，未建议清分支、prune对象或改写Git历史。

建议按主树dirty梳理与Gemini候选比对、H1三树、小型历史分支、六棵外部回收站实体的顺序准备精确批次。现阶段没有证据说明任何额外工作树必须长期留存；分支、必要补丁和专题结论足以构成目标方案，但执行前仍需完成有价值增量与活跃写入者核对。Documents/Codex中的源码副本由外部空间审计覆盖，不计入本报告14个Git工作树实体。空间数量、分配量与潜在回收由全项目metadata扫描统一给出，本报告不将移动或逻辑大小当物理回收。
