# BalloonSpace 2D｜接手进展（Claude）

- 日期与环境：2026-12-02，本机仅 Command Line Tools（Swift 6.4.2）。macOS 27.2 SDK 把 SwiftUI `@State` 做成需 Xcode 插件的宏，故用 `SDKROOT=.../MacOSX26.sdk`（build_app.sh 已自动处理）。只能 `swift build -c release`；全量约 4.5 分钟。中间产物在 `$TMPDIR/balloonspace-claude/`。
- 基线与分支：远端 `handoff/2d-external-audit-20261130` @ `9a8c688`；本地工作分支 `claude/2d-continuation`（推送到同名远端分支，不动冻结默认分支）。
- 已做生产修改：
  1. `75eaf98` 修复云端同步源码在 Mac 无法编译的 3 处错误（openWorldFile 主线程隔离、`Region.unpressedVolume` 访问级别、预览颜色 Picker 类型），无行为变化。
  2. `51c41a6` 删除产品 profile 永远不会编译的 `#if` 死分支 63,377 行（32%）及 23 个因此变空的文件；移除拒绝 Debug 构建的 `#error`。核验：前后 release 二进制导出符号表完全一致（86,830 / 197），段大小一致。
- 移除的限制及理由：Debug 构建拒绝（GPT 自加门，非用户要求）。
- 批次 B（Round＋Heart 深侧压互穿）根因分析（读码，未运行）：生产 `stepOwned` 每子步最后的 `late_reference_peer_contact`（PhysicsWorld 内 `compressedPeers` 段）只用**帧首构建的近带候选** `frameCandidates`（materialInteriors:false，约 3 mm＋15 mm 带宽），深压透镜内部顶点根本没有接触行，只修边缘——与第 4 案面积不变吻合。另：单次 Jacobi、每点 10 mm 上限、之后不再与窗/屏边迭代；屏边墙不记为支撑。交接提议的 projectMaterialInteriors 联合路线在生产中被环境变量关闭且排除移动窗，不建议走。
  - 建议修复：把该段换成有界闭合循环（≤3 次）：当前姿态 `buildCandidates(materialInteriors:true)` 重建行 → `project(normalPositionOnly:true)` → 墙/窗 normal-only 重投影；无穿透即退出；`project()` 对 materialInterior 行按 winding 判内侧。先复现：release 内建临时可执行目标，`makeSharedWetReferenceFuture` + `.positionedBirth` Round/Heart + 移动 `WindowObstacle` + 屏边，栅格化测重叠面积。
- 2026-12-03 进展：
  - `463d01c` 删除 GPT 自加、无人运行的测试/脚本/工具 159 个文件（保留 Core 行为回归、App UX/设置/显示/电源、MeshKit/SVG、World2 场景、自定义形状测试）。
  - `e917b23` 批次 B 修复：late peer 段后加「当前姿态重建行（含 winding 判内点）→ normal-only 分离 → 窗/墙 normal-only 重投影」闭合循环（≤4 次，仅在确有点在对方内部时运行，廉价 even-odd 预检）。无头探针 `scripts/dev/sidepress-probe`（与 App 同一 World 构造）：一维走廊深压峰值 1197→98 pt²（3 s 保持期 ~1000→均值 41 pt² 接缝），浅压逐帧轨迹与修前完全相同（780/780），快推瞬态 55→0，最大质心帧跳不变；无重叠时零成本。未上屏、未用真实 f130。
  - 已派 3 个 Opus 子代理（各自 worktree）：输入/点击穿透（Dock 抢点、离开气球后覆盖层仍拦截、静框撤选等）；启动/持久化（精确构建身份门导致静默退出、启动恢复拒绝、缺 60 s 自动保存）；物理热循环浪费（发布路径诊断、从不阻断的逐子步校验、Donut 每帧重细分等）。待合并。
  - 2026-12-03 00:30–01:45 进展（均已推送 origin claude/2d-continuation）：
  - 合并三条子代理分支：输入（Dock 抢点的陈旧手势、离开气球后覆盖层恢复点击穿透、静框撤选、零宽框选、菜单不改投他球、按 World 世代过滤命令、退场球拒收命令、跨屏命中按实际绘制屏）；启动/持久化（启动失败弹窗不再静默退出、存储不再绑定精确构建身份、设置宽松解码逐字段回退、读不了的记录改名保留不删除、60 s 自动保存移到 World 队列且无变化跳过）；物理热循环（发布路径诊断/锁/日志移除、候选构建提速，物理 CPU 约 -40%，探针逐帧轨迹逐字节不变）。
  - `2fcf323` 自定义形状：生成接受编辑器接受的任何 SVG（原生成门拒 DOCTYPE/style/use/href/url()/>100 KB）；失败显示具体原因；保留原颈部模式颈长固定 1.00×。
  - `353f4c5` docs/BalloonSpace-2D-Handoff-2026-12-02/REQUIREMENTS-REVIEW-2026-12-03.md：交接包 vs 需求原文的遗漏/不准/冲突及待用户决定的问题。
  - `10c9d8f` 新 Donut 走通用单腔路线（BalloonMeshAsset.singleCavity() 把 6 个同材质环扇区合成一个腔），专用配方只保留给旧档里已存在的 Donut 恢复。探针：中压 Round+Donut 峰值 573→402 pt²，物理 9.0→7.6 ms/帧。
  - `d25d70f` 球间接触把对方的孔当实心（外环），防止隧穿进孔后被困；Round+Heart 不变。中压 402→348 pt²（剩余为 Donut 结口顶入 Round），深压 4290→2782 pt²，Donut 深压互穿仍开。
  - `77c6f9b` 贴住/解除/永远在一起（R16）在现行路线放开：原命令门与 world_scope 拒绝都是 GPT 自加；探针验证贴住、带贴住的存档/恢复、解除、永远在一起均正常。全局柔软度 0（R12）解除后 World 失败（outsideAuthoredGeometryDomain），保持拒绝，待实现。
  - 已核：单球尺寸倍率在 Round 上可用（无门）。
- 2026-12-03 01:45–02:30 进展（已推送）：
  - `482c6cd` 重力为 0 时删除的气球向屏外加速漂出（原地消失→约 0.9 s 离场）；平移被来源账本拒绝时仍立即删除（未修）。
  - `1abbbb2` 振动滤波改普通浮点（去区间算术认证；同一阻尼规则），物理 -15~19%；`8377f6e` 材质状态完整检查只在构造/重建/恢复跑，热路径只查失败标志（轨迹逐位不变，10 球 25.9→22.6 ms）。
  - `4c6a824` 全局柔软度 0（R12）：解除命令门与 world_scope 刚体拒绝；软度降向 0 时颈口区域目标面积低于原作最小值改为夹到最小形状而非让 World 失败。探针：两球 2 s 形状变化 0/0.4 mm，整体仍刚体运动；恢复默认正常。UI 滑块本就 0–100。
  - `e8ab6b4` 一个湿球的水面数据失败不再让所有湿球的水同时消失（逐球跳过）。
  - 物理成本（静置，现行构造）：3 球 6.1 ms/帧，5 球 10.3，10 球 22.6（超 50 fps 预算）。
  - 保留的测试组全部只跑旧 reference `step()`（产品不用，且在现树里会因认证预算/拒绝移动窗口而失败），无一覆盖产品 stepOwned 路线；暂不复活，产品回归以 sidepress-probe 场景为准。
  - **1.2.2 对照**（tmp 下用 1.2.2 Core 编出同场景探针）：浅压 2 pt²、1.46 ms/帧；中压 11098 pt²、深压 13561 pt²（1.2.2 侧压互穿远比现行严重）。即 1.2.2 基准针对的是自由运动手感与速度，现行物理约慢 2.8×。下一步可做：同一套「自由下落/弹跳、拖拽跟随滞后、静置稳定」手感指标在 1.2.2 与现行之间量化对比。
  - 未改（风险需上屏验证）：暂停时零时长编辑仍使帧号 +1（帧号兼作发布计数）；打开世界文件采用文件里的暂停状态还是保留当前（文档冲突，待用户定）。
- 1.2.2 基线源码：GitHub main `869ad59b11`（d9075a6 重写后）。经 API 取到源码（tmp）：Core 14.5k 行（现 ~98k）。现行路线是同一 1.x XPBD 族加了大量认证/端点/Donut 专用机制；简化方向＝逐层剥离这些机制、保留 1.2.2 之后用户确认的单腔/颈部/退避/视觉裁决。
- 1.2.2 基线：用户确认 1.2.2 手感合理、为基准；整体目标为通用算法达标，移除 Donut 独立算法。项目记录：同输入 1/3/5 球 World 调用 1.2.2 为 0.7/1.9/3.3 ms，后续版本 46/140/233 ms。当前树里的 reference `step()` 也已被认证机制改造（第 37 帧 terminal_motion_certificate_budget_exhausted、拒绝移动窗口 unsupported_moving_window），不是 1.2.2。1.2.2 原提交 d9075a6 经历史重写后对应 GitHub main 上的 `869ad59b11`（单提交 fetch 因旧树含大数据失败，改用 API 取源码）。
  - 需求补件 zip 中的需求文件与仓库现有副本逐字节相同，仅新 START.md 索引；交接遗漏/不准审查待做。
- 测试/脚本审计（读码结论）：Tests/ 无 testTarget、从未在本机编译；provenance/certificate/World2 数值/RenderPreview 探针/自述"未运行"草稿等为删除候选；Core 行为回归、App UX/设置/显示/电源、MeshKit 为可复活保留组。scripts/dev 中 amalgamate/*_main.swift/keepalive/存储一次性脚本/preflight/bounded_child/export_source_handoff/ssf_reference/scripts/ssf_standard、Sources/balloonbench、未编译的 RenderPreview.swift 为删除候选。`storage_check.py --pre-build` 低于 10 GiB 硬失败与用户"10 GB 为弹性非硬门"冲突，宜降为警告。
- 未做的真实 Mac 项：未启动 App、未上屏、未验收。
- 下一步：① Donut 深压互穿与结口顶入；② 自然离场（零速/位移被拒/无显示器时立即删除的分支）；③ 柔软度 0（R12）真实实现；④ 继续剥离端点认证/覆盖提交/振动区间滤波等机制（性能+简化，按 1.2.2 手感）；⑤ C1：已用自定义形状改嘴需「另存为新形状」入口、无 viewBox 草稿帧不一致拒开；⑥ 加 release testTarget 复活保留测试组；⑦ 等用户回答 REQUIREMENTS-REVIEW 末尾问题。子代理：04:20 前不开 Opus 子代理，之后最多 2 个。
