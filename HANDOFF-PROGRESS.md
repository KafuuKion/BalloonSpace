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
  - 1.2.2 基线：用户确认 1.2.2 手感合理、为基准；整体目标为通用算法达标，移除 Donut 独立算法。项目记录：同输入 1/3/5 球 World 调用 1.2.2 为 0.7/1.9/3.3 ms，后续版本 46/140/233 ms。当前树里的 reference `step()` 也已被认证机制改造（第 37 帧 terminal_motion_certificate_budget_exhausted、拒绝移动窗口 unsupported_moving_window），不是 1.2.2。1.2.2 原提交 d9075a6 经历史重写后对应 GitHub main 上的 `869ad59b11`（单提交 fetch 因旧树含大数据失败，改用 API 取源码）。
  - 需求补件 zip 中的需求文件与仓库现有副本逐字节相同，仅新 START.md 索引；交接遗漏/不准审查待做。
- 测试/脚本审计（读码结论）：Tests/ 无 testTarget、从未在本机编译；provenance/certificate/World2 数值/RenderPreview 探针/自述"未运行"草稿等为删除候选；Core 行为回归、App UX/设置/显示/电源、MeshKit 为可复活保留组。scripts/dev 中 amalgamate/*_main.swift/keepalive/存储一次性脚本/preflight/bounded_child/export_source_handoff/ssf_reference/scripts/ssf_standard、Sources/balloonbench、未编译的 RenderPreview.swift 为删除候选。`storage_check.py --pre-build` 低于 10 GiB 硬失败与用户"10 GB 为弹性非硬门"冲突，宜降为警告。
- 未做的真实 Mac 项：未启动 App、未上屏、未验收。
- 下一步：① 合并三个子代理分支并全量构建、探针回归；② 对比 1.2.2（869ad59b11）与现行物理，评估回归 1.2.2 通用算法 + 保留后续功能的大幅简化路线；③ 需求原文 vs 交接包遗漏审查；④ 文件/工作台（C1）缺口：已用自定义形状无法改嘴、SVG 生成门拒常见 SVG 等；⑤ 加 release testTarget 复活保留测试组。
