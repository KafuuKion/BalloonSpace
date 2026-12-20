# 远端分支清理与历史提炼汇总（2026-12-20）

清理日期：2026-12-20，本地基线 `main@fce6ba8a8`。本次由 5 个 Helium 只读审计子代理逐支核对远端 `origin`（`KafuuKion/BalloonSpace`）全部 **245** 个分支与 `main` 的合并、摘取、代码吸收及未来 2D 重构价值，按用户确认方案**仅保留 `main`**，删除其余 **244** 个远端分支。

- 远端两个 tag（`2d-milestone-20261206`、`handoff-2026-09-17`）与 `refs/notes/ai` 均未改动。
- 工作区原有的 2026-12-19 未提交审计文件与既有本地 `refs/conservation/`、`refs/recovery/`、`refs/codex/`、`refs/tags/` 均完整保留。
- 本机新增 3 条保全引用（`refs/conservation/branches-20261220/*`），覆盖 12 月 3 个高价值未合入分支；其余 15 个高价值未合入分支已受既有 `refs/conservation/branches-20261118/*` 保护。

## 统计总览

| 分类 | 数量 | 处置方式 |
|---|---:|---|
| `main`（当前主线） | 1 | **保留**（远端与本地同为 `fce6ba8a8`） |
| `USED_IN_MAIN`（严格祖先 85 + cherry-pick/squash/backport 吸收 89） | 174 | 直接删除远端分支，本页保留核心记录 |
| `UNUSED_ABANDONED_OR_LOW_VALUE`（已否决/被取代/方法已抛弃/临时诊断） | 52 | 提炼结论与核心方法/公式后删除远端分支 |
| `UNUSED_STILL_USEFUL`（仍具当前修复或未来 2D 重构价值） | 18 | 本机 `refs/conservation/` 保全 + 本页整理核心方法与代码，删除远端分支 |
| **合计** | **245** | 远端删除 **244**，保留 **1** |

---

## 一、高价值未合入资产（`UNUSED_STILL_USEFUL`，18 个分支）

### A. 可直接 cherry-pick 或立即参考的现存缺陷修复与测试（4 项）

1. **`codex/v1-backport-2026-10-02`（`e576a86be`，关键提交 `16d707419`）** — `RetreatStateMachine.swift` 窄压缩退避释放死锁修复
   - **现状**：`main:Sources/BalloonCore/RetreatStateMachine.swift:364` 仍存在此缺陷（`MinimizedWindowSampler.swift` 已在 `454c72ecf` 合入，唯独释放宽度修复遗漏；可能与 `SqueezeReleaseThresholdTests` 失败相关）。
   - **问题**：气球被压得比 `reference.width * factor` 更窄时，`box.expanded(by: safetyMargin)` 永远放不下所需自由跨度，导致即便所有窗口均已移走也无法结束退避。
   - **核心修复**（含 `FreeGapReleaseBackportTests.swift`）：
     ```swift
     let spanWidth = Swift.max(box.width, reference.width * factor)
     let zone = BoardRect(x: box.center.x - spanWidth / 2, y: box.minY,
                          width: spanWidth, height: box.height).expanded(by: safetyMargin)
     ```
2. **`codex/v1-core-backport-20261002`（`88c8bafd8`，关键提交 `4eb11e0d9`）** — `SharedNozzleContactExclusions` 共享气嘴接触排除范围修复
   - **现状**：`main:Sources/BalloonCore/ContactSolver.swift`（约 L588/763/835/945/958）仍使用全局 `excludedVertices: [Set<Int>]?`，误将共享气嘴顶点排除在**自碰撞与第三球碰撞**之外。
   - **核心修复**（含 `SharedNozzleContactScopeTests.swift`；**勿整支合并**，仅按需摘取）：改为 `SharedNozzleContactExclusions(groupIDs: [Int], vertices: [Set<Int>])`，仅当 `bi != ob && ex.sharesNode(bi, ob)` 时排除。
   - 分支另含 `GasContentSnapshot` / `GasChamberContent` 稳定 ID 契约及 4 套未合入测试（`GasContentOverflowTests`、`GasContentRestoreTests`、`LegacyArchiveCalibrationTests`、`LegacyWindowBackportTests`）。
3. **`claude/v2-neck-chain-2026-09-26`（`80223c5a6`）与 `codex/external-neck-docs-2026-09-27`（`bf8722a37`，共享关键提交 `6cf71e66a`）** — Donut 颈中轴锯齿高光修复 + NC7 颈链凸性证明
   - **渲染修复 `6cf71e66a`**（`Sources/BalloonCore/BalloonMeshBuffers.swift`，+17/−1，**main 尚未合入**）：Donut 颈中轴处两侧面积加权梯度近乎抵消（`coherence = |Σ∇d| / Σ|∇d|` 跌至 `0.0053–0.2039`），旧逻辑归一化残差噪声产生锯齿状高光。修复：按 `strength = clamp((coherence - 0.25) / 0.25, 0, 1)` 平滑衰减 `inPlaneNormal`，不改变几何与物理。
   - **几何证明（§8.8 / §8.9）**：`notes`（row 47→57）与 `treble`（row 47→56）平均弦角 `13.042°` / `20.012°`，而首段 47→48 为 `8.715°` / `-2.957°`；仅调中间肩部行无法消除凹陷，须联合重设计喉部斜率、早端头宽与轴向前缘（至少外移 `0.125 mm` / `0.754 mm`）。分支另含 NC7 7 族生成/认证脚本（`neckchain.py`、`nc_cert.py`、`holes.py`、`build_shape.py`）与 Donut `s0` 接缝均值修复。
4. **`claude/2d-halfwin`（`cf9bcd421`）** — 2 个未编译的 R15 半高窗退避测试
   - 主代码 `6a9e55d8c`（`closingWallPinchEscape`）已在 main（`1e9b1f42b`，44/44 行一致）。仅剩 `Tests/BalloonCoreTests/ClosingWallPinchTests.swift` 新增两个未编译测试：`halfHeightWindowRetreatsBeforeTheThrow`、`halfHeightWindowThrowsWithoutTheEscapeRule`（阈值 `0.95`、`15 mm`、`40 mm` 待实测校准）。

### B. 面向未来 2D 物理重构的核心算法、原型与数学护栏

- **`worktree-agent-a1cfbcd1b80312240`（`e81429b18`）**：未实测的两个默认关接触开关。
  - `bfpost`（`ContactSolver.contactFrictionAfterPasses` 0/1/2）：在法向阻尼后、子步结束前，对记录的接触行跑 Gauss-Seidel Coulomb 摩擦（`limit = friction * correctedPenetration`），分别作用在历史位置（模式 1，零净动量）或当前位置（模式 2），避免 Jacobi 摩擦过冲与两子步角震荡。
  - `pmem`（`ContactSolver.pairPenetrationMemoryDecay`）：无行子步时将 `lastPairPenetration[i]` 按 `keep` 指数衰减而非归零，减少贴边悬停顶点的穿透迟滞抖动。
- **`claude/2d-pressknot`（`6a4c6d95c`，关键提交 `9e8d25771`；文档已在 main）**：
  - `balanceOnChamber(_:body:)`：在力空间对 `spared` 外顶点按 `solverMasses` 权重做 3 遍平衡（消净力 → 消净力矩 `alpha = torque / inertia` → 残留净力清理），配合探针 `BS_PRESSTRACE=1` 输出 `reqjtrace-*.csv`。实测移除颈部 hold 可消除 `pull` 折叠（1000 N 下 fold=0），而 `press` 仍有未查明的第二原因。**注意**：不要复用过宽的 `hangingNozzleMask()`（Round 覆盖 126/166 顶点），应改用弧长颈部掩码。
- **`claude/unified-integration`（`8ff391f91`，27 提交）**：9 月搁置的最完整统一 2D 位置求解原型（U1–U6b；main 仅留 `UnifiedRows.swift`）。
  - 核心方法：① 旋转体局部深度 `D_e = r_i + r_j`、体积 `V = ½ Σ π r² Δz` + 集群相似拟合环箍（将按压对侧比从 `59.1%` 压到 `3.3%`）；② 带状 Cholesky 预条件 PCG + Woodbury + 单边 active-set 精确内解（取代 GS 的非下降方向，`0/11520 → 6731/11520` 收敛）；③ 横向几何刚度辅助行（Treble 梯度爆炸 `5842.3 → 0.0231 N`）；④ 局部 `A·∇²D` 曲率辅助行（消除外层 Newton 平台）；⑤ **关键教训**：放气到充气斜坡下严格提交仅 1.3% 通过导致冻结/飞散，未来统一求解器须配同伦/阻尼充气斜坡或稳健线搜索。
- **`claude/unified-neck`（`116acb96a`，在 `7720e130e` 上独有 1 提交）**：按资产标准几何除以 `nozzleLambdaStd = 1.15` 固定气嘴 4 项静息量并分离可充气颈与结口刚度。**反证**：在单一集群相似拟合径向度量下，总颈虚功仅 `4.17 N`/`3.68 N` 对抗球身 `-3219 N`/`-319 N`，解出负值 `s = -774`/`-86.9`（Round 颈根塌缩 `7.993 → 1.598 mm`）；**切勿**将充气颈环向刚度耦合到单一集群相似拟合径向度量。
- **`codex/v1-g2-fluid-demonstrator-20261002`（`ab794aa34`，独有 2 提交 `3ce607464`、`ab794aa34`）**：独立有限体积流体演示器（86/86 Swift Release + 56/56 Shapely 预言机 + 4 负控；main 仅留归档指针 README）。
  - 核心方法：真实多边形耳切（剔除孔与尾）求交参考单元；`V = Σ V0 J^1.5`、`d = d0 √J`（冻结严格正 `d0`）；**精确体积梯度 `gradV = 1.5 * d * gradA`**（勿用 `meanDepth * gradA`）；混气 `E_gas = -NRT log(V_g)`、纯水 `C = V - V_l`（`dt` 变更时 `λ *= new_h²/old_h²`）；`FluidTransaction.swift` 原子流体力学事务（校验→候选几何→通量/存量提案→力学可接受性→单次提交）。
- **`codex/v1-app-backport-plan-20261002`（`be96d3a52`）**：`LegacyRestorationState.swift`（199 行）原子延迟恢复发布模式（在出生与连接发布前扣住恢复设置与输入气体顺序）+ 3 套持久化测试。勿整支合并到新生命周期上。
- **`codex/v2-q65-island-sleep-2026-09-26`（`68b300e58`）**：`WorldSleepConfiguration`/`WorldSleepState` 接触岛级休眠（`main` 零命中）。仅当整个接触岛均静止超过阈值时跳过 `solveIsland`，并将清除的动能显式记入统一耗散账本 `sleepDissipation`（在 `trial` 内随失败回滚），短门 4/4 通过。
- **`codex/v2-contact-boundary-energy-analysis-2026-09-23`（`e4b1c77bd`）**：消除内部网格细分敏感性的 2D 边界弧长加权 IPC 接触屏障 `b(d) = -(d-h)² log(d/h)`，`w_i = (|X_i - X_prev| + |X_next - X_i|)/2`，`Ψ_i = Σ_{e∈E_i} b(d(x_i,e)) - Σ_{v∈J_i} b(|x_i - x_v|)`。**Schur 警告**：负顶点修正项的梯度与 Hessian 必须作为耦合组整体装配，不能拆成独立正权 Schur 行。
- **`codex/v2-poisson-growth-audit-2026-09-23`（`d3509043b`）**：解析 ODE 反证（未来带孔/双孔 SVG 参考生成必避坑）。圆环 `φ=0, v=-∇φ` 泊松生长下 `q = a²/R²` 在精确对数面积行程 `S_close = -q₀ log(q₀)/(1-q₀) - log(1-q₀)` 处闭合内孔：**`treble` 9.97%、`donut` 47.43%**（拓扑奇点，非网格/步长问题）。
- **`design/liquid-unified-material-response-20261029`（`af9e23ca8`，仅 tip 未合入）**：单次冻结姿态块范数对角材料松弛设计（替代 `projectReferenceCompliantEdges → projectShapeMatching → projectMembraneImplicit` 串行链）：`d_i += w_s ||C_si||₂ Σ_j ||C_sj||₂`，`D_i = m_i/dt² + d_i`，`δ_i = -g_i / D_i`，仅对曲率分量做面积中性投影（`aᵀ δ_curvature = 0`）后 `removeRigidComponent`。
- **`design/liquid-contact-basis-20261029`（`be4e583a3`，仅 tip 未合入）**：实测 27 次非直接晚接触求解（`fieldsAndObservations` 1.657 ms、`materialMetric` 1.013 ms、`eventAndWrite` 1.076 ms）。**禁止裁减接触基列**（两遍 MGS 与平台列已去冗余，再裁会丢失孔/墙/折/补空间自由度）。替代优化：每体/场预打包 `F`（`O(BV)`），用条件 `Accelerate` 批量计算对称 Gram 矩阵 `FᵀF` 与 `Fᵀd`。
- **`candidate/liquid-exterior-nearest-20261029`（`6a2ba1c5f`，代码 `3c6b8bc8d`）**：虽单次未记录 App 窗退化（54.39→46.54 Hz），但其数值安全守卫（`hasValidTopology` 防 `next` 越界 + `permitsExteriorIndex` 用 `headroom=0x1p44, limit=radius*0x1p20` 预检浮点范围）与 50,030 例 `bitPattern` 差分测试脚本 `liquid_exterior_nearest_probe.py` 极具复用价值。
- **`candidate/liquid-composed-goal-reuse-20261029`（`3bd9ba3d6`）**：`MaterialComposedGoalWitness` 同步调用缓存范式——标量用 IEEE-754 `bitPattern` 比较，数组用 `withUnsafeBufferPointer` 比较 `count` 与 `baseAddress`，杜绝 COW 别名与浮点近似误命中。

### C. 18 个高价值分支本地保全映射表

| 分支名 | Tip SHA | 关键提交 | 本地保全引用 |
|---|---|---|---|

| `candidate/liquid-composed-goal-reuse-20261029` | `3bd9ba3d6` | `e5f7d5f16`, `3bd9ba3d6` | `refs/conservation/branches-20261118/candidate/liquid-composed-goal-reuse-20261029` |
| `candidate/liquid-exterior-nearest-20261029` | `6a2ba1c5f` | `3c6b8bc8d` | `refs/conservation/branches-20261118/candidate/liquid-exterior-nearest-20261029` |
| `claude/2d-halfwin` | `cf9bcd421` | `cf9bcd421` | `refs/conservation/branches-20261220/claude/2d-halfwin` |
| `claude/2d-pressknot` | `6a4c6d95c` | `9e8d25771` | `refs/conservation/branches-20261220/claude/2d-pressknot` |
| `claude/unified-integration` | `8ff391f91` | `8ff391f91` | `refs/conservation/branches-20261118/claude/unified-integration` |
| `claude/unified-neck` | `116acb96a` | `116acb96a` | `refs/conservation/branches-20261118/claude/unified-neck` |
| `claude/v2-neck-chain-2026-09-26` | `80223c5a6` | `6cf71e66a`, `80223c5a6` | `refs/conservation/branches-20261118/claude/v2-neck-chain-2026-09-26` |
| `codex/external-neck-docs-2026-09-27` | `bf8722a37` | `6cf71e66a`, `bf8722a37` | `refs/conservation/branches-20261118/codex/external-neck-docs-2026-09-27` |
| `codex/v1-app-backport-plan-20261002` | `be96d3a52` | `be96d3a52` | `refs/conservation/branches-20261118/codex/v1-app-backport-plan-20261002` |
| `codex/v1-backport-2026-10-02` | `e576a86be` | `16d707419` | `refs/conservation/branches-20261118/codex/v1-backport-2026-10-02` |
| `codex/v1-core-backport-20261002` | `88c8bafd8` | `4eb11e0d9` | `refs/conservation/branches-20261118/codex/v1-core-backport-20261002` |
| `codex/v1-g2-fluid-demonstrator-20261002` | `ab794aa34` | `ab794aa34` | `refs/conservation/branches-20261118/codex/v1-g2-fluid-demonstrator-20261002` |
| `codex/v2-contact-boundary-energy-analysis-2026-09-23` | `e4b1c77bd` | `e4b1c77bd` | `refs/conservation/branches-20261118/codex/v2-contact-boundary-energy-analysis-2026-09-23` |
| `codex/v2-poisson-growth-audit-2026-09-23` | `d3509043b` | `d3509043b` | `refs/conservation/branches-20261118/codex/v2-poisson-growth-audit-2026-09-23` |
| `codex/v2-q65-island-sleep-2026-09-26` | `68b300e58` | `68b300e58` | `refs/conservation/branches-20261118/codex/v2-q65-island-sleep-2026-09-26` |
| `design/liquid-contact-basis-20261029` | `be4e583a3` | `be4e583a3` | `refs/conservation/branches-20261118/design/liquid-contact-basis-20261029` |
| `design/liquid-unified-material-response-20261029` | `af9e23ca8` | `af9e23ca8` | `refs/conservation/branches-20261118/design/liquid-unified-material-response-20261029` |
| `worktree-agent-a1cfbcd1b80312240` | `e81429b18` | `e81429b18` | `refs/conservation/branches-20261220/worktree-agent-a1cfbcd1b80312240` |

---

## 二、已废弃 / 低价值分支提炼汇总（`UNUSED_ABANDONED_OR_LOW_VALUE`，52 个分支）

### 核心结论与提炼公式（按时代归类）

1. **12 月 2D 线（5 个）**
   - `claude/2d-knotneedle2`（`4d26d908b`）：`mouthSolidAreaFloor` 的 4 个子选项全部未过闸门（`mfloorflat=1` 导致 Round wrest `10→82`、RC neck100 `0→68` 针帧；`mfloorflatlatch` Heart gap 0.6 跳 `26–41 mm`；`mfloorspstop` 新内凹根槽 `78→182`）。两个小诊断思路：`neckpat.py` 打印 `rootA|piece|rootB` 接触字形图；`foldpat.py` 投影颈顶点到 `knotA→knotB`（`0 < s < L` 判定折颈）。
   - `claude/2d-mass`（`826218703`）：证实落地反弹储存在轮廓形状恢复而非膜应变率，隐式 Kelvin-Voigt 阻尼（`γ = τ/h`，置于 XPBD 分母外保静刚度：span 行 `dl -= γ·rate/(denom + γ(wi + 0.25(wp+wq)))`，张力弦行 `min(..., 0)`）仅将反弹从 `58.4→52.2–54.7 mm` 却恶化拖拽滞后 `19.2→22.2/24.3 mm`。`gasMassBlend` 每挡均增可见尖刺（`174→310` 帧）。另含 `BS_FEELSTAGE` 按阶段落地动能诊断思路。
   - `claude/2d-waterpuff`（`c7fe8d656`）：启发式跳过局部交叉/保持旧湿载原型，已被 main `waterfix`（`2599a454`/`3a827e2d`/`bf960df9`）真几何局部折环裁切取代。
   - `claude/2d-neckspike`（`c13e883fb`）：前 5 提交已在 main；scope 4/5 虽压低地板结针（`65→44/48` 帧），但改变 1.2.2 基准手感（`37.1/18.5/15.6/13.0 → 36.3/17.6/15.1/13.2 mm`）被拒。
   - `claude/2d-pilenap`（`d8d43f0e6`）：`739aa43d` 已在 main；tip `cornerwin` 编译即被中止（EXIT 143），从未实测。
2. **10 月底液态性能 / 边界线（18 个）**
   - `release/pure-gas-8fcb318c-20261028`：冻结 1.3.0 build 24 纯气独立快照，已被统一线取代。
   - **矩阵装配不是主瓶颈**：App9 高度扫描连通性局部省 `0.219 ms` 无整 World 净收益；复数 Hermitian 配对触发 `[Double]` QP 硬行去重 ULP 敏感漂移（31→34 行，Treble v88 偏 `1.051 mm`）；App12 实数配对装配（42→21 band updates）过全部闸门但整 World 仅提速 **1.0045%**（−0.179 ms）。
   - **不可随意跳过早期膜 pass**：`perf/liquid-prepared-material-pass-20261028` 与 `single-material-pass` 证明 `begin`（接触前）与 `internal`（接触后）评估不同姿态，合并属材料时序变更而非等价去重。
   - **自由预测先产生折叠**：`fix/liquid-app14-local-boundary-contract-20261028` 去掉人工弦面积代理修好 Treble 第 4 步，同时暴露 Heart 第 4 步：`before-prediction` 0 交叉 → `before-membrane` 已有 7 对 → 膜降至 4 对 → 面积/边扩回 8 对，局部修补卡在残余 `26.0 µm`（提高容差只会掩盖真缺陷）。
   - **两湿体 GCD 并发与按需弯曲均反退化**：`wet-pair`/`async-wet-publication`（58.31/58.71 → 48.97/49.44 Hz）、`bending-demand`（53.04/52.99 → 49.37/49.27 Hz）。
   - **接触成本拆分**（源自 `candidate/liquid-internal-split-20261029`）：internal 总中位数 `6.806 ms` = `bodyConstraints` `1.112 ms` + `attachments` `0.020 ms` + **共享闭包 `5.677 ms`**（候选 `1.543 ms`、嵌套求解 `3.551 ms`）。
3. **9 月 V2 早期原型与 9–11 月杂项（29 个）**
   - **放气态参考失配**：放气态直接以 `normal` 为参考执行全局面积步会令 `detF` 炸裂至 `-3.67`（round）/ `-0.54`（treble）；共享充气参考 `X(fill)` 虽过冒烟但违背气压驱动颈生长。
   - **接触 2×2 正曲率 Schur 行**：`A = T·(δv-(1-s)δa-sδb)`、`B = N·(δb-δa)`、`u = (-f/L)|aRow||bRow|`、`v = (-fd/L²)|bRow|²`、`λ⁺ = (v+hypot(v,2u))/2`。
   - **冻结应变率耗散与二次空气阻力**：`D = μτA|r|²/(2h)`（精确半正定 Hessian `(μτA/h) B0ᵀB0`）；`D_i = c_i|d_i|³/(3h²)`。
   - **U3d 相似拟合链式法则梯度**（`codex/unified-fit-gradient`）：冻结中轴 `m_i` 导致有限差分梯度误差 `12.8–20.1%`；补齐散射项 `∂U/∂x_j += (w_j/M)F + (w_j/Q)(r_j A + J r_j B)` 后误差降至 `4.8e-7`，但使每行变稠密（treble 19,780 J-entries）且单步未收敛。
   - **9-17 动量守恒 3 点解缠**（`wip/retreat-and-notes-2026-09-17`，亦同 tag `handoff-2026-09-17`）：按 `uP=1/m_v, uA=(1-t)²/m_e0, uB=t²/m_e1` 分配，虽消减 `notes` 自旋（`1.0984→0.0025`）但回退 `AssetRuntimeTests`（treble 0.461 > 0.35）被拒。
   - **`claude/liquid-transport`**：`Region.equilibriumArea` 在 `moles <= 0` 时返回 `max(deflatedArea, aLiquid)` 产生虚假压力头（0.236 m 球上报 `4454–4907 Pa`）；仅把过大的水力宽度 `2A/P` 改成实际共享弦长（0.19–0.91×）会暴露驱动缺失并破坏 donut 默认排水（0.74% → 25.44–35.10% 残余）。
   - **V9 仅边界 XPBD**（`codex/boundary-local-projection-20261002`）：归一化正 MVC 权重使惯量膨胀 `1.3–1.8×`，4 球链仅 `5/32` 接受。
   - **`red_runner` 经验**（`codex/external-red-equivalence-2026-09-27`）：316/316 等价；快跑对象复用偶发 SIGSEGV（exit 139），须自动回退全量重编重跑。
   - **`closeout/balloonspace-local-work-20261130`**：仅文档索引快照（已在 `refs/recovery/20261210/local-audit-before-global-main`）；留存两份本地包校验值：`p1-residuals-and-evidence.tar.xz` `ccf13ba9dbf74e3c86b9c47bfc1eacd7942821ce86dab1b8d1e5bfb309ee8f79`、`bs-closeout-working-evidence-local-only-20261130.tar.xz`（96,625,664 B）`85cad681bf8b5f73c81f023a41e43b12c1c83cbb3d4e980284e9203954349482`。

### 完整 52 行索引表

| 分支名 | Tip SHA | 主题 | 结论 |
|---|---|---|---|

| `candidate/liquid-bending-demand-20261029` | `deb20264c` | 10月液态/性能线 | 统一路径按需弯曲准备 1505 步反退化（53.04→49.37 Hz） |
| `candidate/liquid-connected-response-review-20261029` | `51f2c8d74` | 10月液态/性能线 | 纯文档评审：确认连通斑块裁列与现有 `ContactSolver` 平台机制重复 |
| `candidate/liquid-internal-split-20261029` | `5a5917882` | 10月液态/性能线 | 临时阶段耗时插桩；中位数拆分已提炼（internal 6.806 ms / 共享闭包 5.677 ms） |
| `claude/2d-knotneedle2` | `4d26d908b` | 12月2D线 | `mfloor` 4 个子选项全部未过闸门；仅 `foldpat.py`/`neckpat.py` 检查思路值得记录 |
| `claude/2d-mass` | `826218703` | 12月2D线 | `kvtau` 与 `gmblend` 均被闸门否决；保留隐式 Kelvin-Voigt 公式与 `BS_FEELSTAGE` |
| `claude/2d-neckspike` | `c13e883fb` | 12月2D线 | 前 5 提交已在 main；tip `c13e883fb`（scope 4/5）改动 1.2.2 手感被拒 |
| `claude/2d-pilenap` | `d8d43f0e6` | 12月2D线 | `739aa43d` 已在 main；tip `d8d43f0e6`（`cornerwin`）未编译未实测（EXIT 143） |
| `claude/2d-waterpuff` | `c7fe8d656` | 12月2D线 | WIP 原型已被 main 中 `waterfix` 真几何局部折环裁切取代 |
| `claude/liquid-transport` | `378e30493` | 9-11月杂项 | README 已在 main；仅改共享边宽掩盖气压来源不自洽，破坏 donut 默认排水 |
| `claude/v2-ssf-q67-perasset-wip-2026-09-25` | `89bcbf735` | 9月V2早期原型 | 已叫停的逐资产极限拉伸 WIP；用户 09-25 确认统一 `0.995` 可接受 |
| `closeout/balloonspace-local-work-20261130` | `dddedaf2d` | 9-11月杂项 | 纯文档/盘点收尾快照，已被 `data/archives/README.md` 取代（亦在 `refs/recovery/20261210/`） |
| `codex/boundary-local-projection-20261002` | `5350c599d` | 9-10月杂项 | V9 仅边界 XPBD 原型被拒（5/32 接受，MVC 惯量膨胀 1.3–1.8×），冻结摘要已在 main |
| `codex/external-red-equivalence-2026-09-27` | `8dfbbe006` | 9-10月杂项 | World2 突变测试等价日志（316/316 一致），提炼段错误回退重编规则 |
| `codex/unified-fit-gradient` | `54a7ef60b` | 9-10月杂项 | U3d 相似拟合链式法则梯度推导已写入 main 文档；矩阵变密且 1 步未收敛而搁置 |
| `codex/v2-air-drag-kernel-2026-09-23` | `b8f97de72` | 9月V2早期原型 | 隐式二次空气阻力内核门，已被 BFD 边界阻力取代 |
| `codex/v2-behavior-kernel` | `c7e9fba9b` | 9月V2早期原型 | 证实放气态用 `normal` 参考做全局面积步令 `detF` 炸至 `-3.67`/`-0.54` |
| `codex/v2-behavior-probe` | `55d419397` | 9月V2早期原型 | 早期真实资产 XPBD 短场基线（4/12 运行，8/12 `invalidTopology`） |
| `codex/v2-contact-boundary-kernel-2026-09-23` | `383cb0c3a` | 9月V2早期原型 | 边界积分接触屏障原型钩子（对应数学推导见 #20 `e4b1c77bd`） |
| `codex/v2-coupled-material-probe` | `053e27999` | 9月V2早期原型 | 耦合材料步+7 族冒烟探针，已被 `BalloonWorld2` 取代 |
| `codex/v2-curvature-2026-09-23` | `c02a20f02` | 9月V2早期原型 | 接触 2×2 正曲率 Schur 行原型（公式已提炼） |
| `codex/v2-curvature-dynamics-2026-09-23/worktree` | `3c0eb762d` | 9月V2早期原型 | 曲率/边界接触/自由拖拽动态探针栈，已被 Phase 3 取代 |
| `codex/v2-global-energy-cholesky` | `45eb3110f` | 9月V2早期原型 | 早期全局材料能量 Cholesky 缓存原型，已被 `BalloonWorld2/Kernel.swift` 取代 |
| `codex/v2-material-dissipation-kernel-2026-09-23` | `3d54fde69` | 9月V2早期原型 | 冻结应变率材料耗散原型（已提炼公式 `(μτA/h) B0ᵀB0`） |
| `codex/v2-neck-axial-work-2026-09-23` | `66312f219` | 9月V2早期原型 | `f120` 颈轴向虚功分解与保持段漂移读数 |
| `codex/v2-neck-geometry-provenance-2026-09-23` | `c11f742d7` | 9月V2早期原型 | `round`/`treble` 可见颈几何来源静态索引（docs only） |
| `codex/v2-notes-face-release-energy-2026-09-23` | `8dd9a4cca` | 9月V2早期原型 | `notes` 仅面接触释放机械能 `f264` 诊断 |
| `codex/v2-notes-stiffness-provenance-2026-09-23` | `06869d213` | 9月V2早期原型 | 溯源确认 `notes` 无形状刚度特例，来自资产标准几何静息边长 |
| `codex/v2-p3d2a-lf7-review-2026-09-26` | `1b0df7ae0` | 9月V2早期原型 | 仅 LF7 预检日志与审查脚本，严格祖先于已并入的 `p3d2a-chain-followup` |
| `codex/v2-p3i-matrix-2026-09-26` | `e151e082a` | 9月V2早期原型 | P3-I 组合矩阵预检阻塞且 `donut` 被拒，无复用产品代码 |
| `codex/v2-pressure-neck-2026-09-23` | `0969f078b` | 9月V2早期原型 | 汇集颈部/仅面接触/阻力/耗散的大探针包，已被 Phase 3 文档取代 |
| `codex/v2-shape-pressure-kernel-2026-09-23` | `785e85e43` | 9月V2早期原型 | `normalAreaAboveNormal` 充气参考原型模式 |
| `codex/v2-shape-pressure-separation-design-2026-09-23` | `3e80eb681` | 9月V2早期原型 | 静态 `normal→max` 参考与压目标分离测量记录（docs only） |
| `codex/v2-shared-cavity-pressure` | `33e5c861d` | 9月V2早期原型 | 共享腔压+离线曲率冻结单帧试验，已被 `BalloonWorld2` 取代 |
| `codex/v2-startup-diagnosis` | `205090972` | 9月V2早期原型 | 放气启动与共享充气参考反例（已移除 `behavior-prototype/`） |
| `diag/liquid-grab-anchor-stages-20261029` | `37d483c7e` | 10月液态/性能线 | 临时诊断插桩：抓取锚点阶段位置日志 |
| `diag/liquid-grab-constraints-20261029` | `cdedbc82b` | 10月液态/性能线 | 临时诊断插桩：抓取约束方向与余量日志 |
| `diag/liquid-slow-step-20261029` | `56382e4a6` | 10月液态/性能线 | 临时诊断插桩：慢步阶段与接触规模摘要日志 |
| `fix/liquid-app14-local-boundary-contract-20261028` | `9ab84eabb` | 10月液态/性能线 | 修好 Treble 第 4 步，暴露 Heart 自由预测先产生 7 对自交（残余 26.0 µm） |
| `fix/liquid-local-boundary-contract-20261028` | `9a4cdaba4` | 10月液态/性能线 | 单尺度+统一边界合同重抓第 11 步仍被 Heart 拒绝（41.4 µm） |
| `perf/liquid-async-wet-publication-20261028` | `6774ace74` | 10月液态/性能线 | 集成测试 `wet-pair` 317 步反从 58.31/58.71 Hz 退化至 48.97/49.44 Hz |
| `perf/liquid-core-pipeline-20261028` | `137601a12` | 10月液态/性能线 | App9 高度扫描连通性局部省 0.219 ms 但整 World 无净收益 |
| `perf/liquid-hermitian-operator-20261028` | `12da8baa5` | 10月液态/性能线 | 复数 Hermitian 算子触发 QP 行去重浮点敏感漂移（Treble v88 +1.051 mm），未提升 |
| `perf/liquid-local-curvature-app14-20261028` | `c2a4ef42e` | 10月液态/性能线 | App14 复测 span-1 曲率重抓第 11 步拒绝，已被云端 `00da` 取代 |
| `perf/liquid-paired-real-operator-20261028` | `e7f30830d` | 10月液态/性能线 | App12 实数配对装配过全部闸门但整 World 仅提速 1.00%（−0.179 ms） |
| `perf/liquid-pose-context-20261028` | `95e6205f6` | 10月液态/性能线 | App10 span-1 曲率持握第 18 步拒绝，已被云端 `00da` 取代 |
| `perf/liquid-prepared-material-pass-20261028` | `803fa7bc1` | 10月液态/性能线 | 跳过早期膜 pass 重抓第 8 步拒绝，揭示 `begin`/`internal` 姿态时序不同 |
| `perf/liquid-single-material-pass-20261028` | `2928b75d1` | 10月液态/性能线 | 接触后单次膜 pass 在原 8 步第 5 步被 Heart 局部几何拒绝 |
| `perf/liquid-wet-pair-20261029` | `acf9d3ee1` | 10月液态/性能线 | 两湿体 GCD 预取在真实 App 循环退化（见上一行），已停止 |
| `release/pure-gas-8fcb318c-20261028` | `3bc88a447` | 10月液态/性能线 | 冻结的 1.3.0 build 24 纯气独立快照，已被统一代码库取代 |
| `wip/retreat-and-notes-2026-09-17` | `efc1216eb` | 9-11月杂项 | 退避三阀已在 main；质量加权 3 点解缠导致 `AssetRuntimeTests` 回退被拒（同 tag `handoff-2026-09-17`） |
| `worktree-agent-a08ad8c0200014f1b` | `0b74b17b4` | 9-11月杂项 | U2 严格祖先于 `claude/unified-integration`（0 独有提交） |
| `worktree-agent-aed456a7c59210e6d` | `c124b5ff3` | 9-11月杂项 | U1/U3a/U3c/U3d 严格祖先于 `claude/unified-integration`（0 独有提交） |

---

## 三、已使用 / 已合入 `main` 分支核心记录（`USED_IN_MAIN`，174 个分支）

### 3.1 `main` 严格祖先（85 个分支，零历史丢失）

| 日期 | Tip SHA | 分支名 |
|---|---|---|

| 2026-09-17 | `ba19a18d8` | `claude/eager-hamilton-a9fa90` |
| 2026-09-18 | `912826baa` | `claude/happy-burnell-cc1ea5` |
| 2026-09-18 | `51733a1a4` | `worktree-agent-a0edadd2142083ef5` |
| 2026-09-18 | `18fd539a1` | `worktree-agent-a193d17733f479c7e` |
| 2026-09-18 | `b35b17142` | `worktree-agent-a1eb7ab29a2629420` |
| 2026-09-18 | `cf534e9c6` | `worktree-agent-a5fa54fe74a13a76b` |
| 2026-09-18 | `78cc2a139` | `worktree-agent-a67d8b0ee4e960685` |
| 2026-09-18 | `370fd06e6` | `worktree-agent-a72a547013b4f8f8f` |
| 2026-09-18 | `c07a5da32` | `worktree-agent-a7a377c401313c4de` |
| 2026-09-18 | `a177ac424` | `worktree-agent-a7ec9ee6ef12c4e84` |
| 2026-09-18 | `e46ede65c` | `worktree-agent-a8b0be03bca34e954` |
| 2026-09-18 | `dced76d02` | `worktree-agent-a9d7a16537d6635b2` |
| 2026-09-18 | `15b465aa2` | `worktree-agent-aa0b1b1c3db90515e` |
| 2026-09-18 | `ba8676be5` | `worktree-agent-ac6c53ada7f477b0f` |
| 2026-09-18 | `3d5e8b1b7` | `worktree-agent-ae56a95676ca23868` |
| 2026-09-18 | `f55aa2147` | `worktree-agent-aec6f1cba30048d7f` |
| 2026-09-18 | `1d660cb53` | `worktree-agent-aefed3c70671339f5` |
| 2026-09-18 | `dbf886c41` | `worktree-agent-af48dc5a4d878b4f5` |
| 2026-09-18 | `883a1ce47` | `worktree-agent-af801c3e82eb162ef` |
| 2026-09-19 | `74c405bb0` | `codex/liquid-integration` |
| 2026-09-19 | `101e623cc` | `worktree-agent-aecec5351f02a1dca` |
| 2026-09-20 | `d6061b640` | `claude/water-render-fix` |
| 2026-09-23 | `7c27246bf` | `claude/v2-phase3-design-2026-09-23` |
| 2026-09-23 | `8d5b5d3a7` | `claude/v2-tri-state-ssf-2026-09-23` |
| 2026-09-23 | `7c7ea1de0` | `claude/v2-world-contact-2026-09-23` |
| 2026-09-24 | `26449e628` | `claude/v2-bfd-impl-2026-09-24` |
| 2026-09-24 | `33806e18e` | `claude/v2-diffdoc-2026-09-24` |
| 2026-09-24 | `d8120c9b7` | `claude/v2-drag-b1-2026-09-24` |
| 2026-09-24 | `51dd0a87e` | `claude/v2-drag-design-2026-09-24` |
| 2026-09-24 | `dbb825cf0` | `claude/v2-integ-design-2026-09-24` |
| 2026-09-24 | `4c0cf7554` | `claude/v2-integ-p3acd-2026-09-24` |
| 2026-09-24 | `5bdd2d2d6` | `claude/v2-localfill-design-2026-09-24` |
| 2026-09-24 | `991b92166` | `claude/v2-p3-0-2026-09-24` |
| 2026-09-24 | `d36a63a81` | `claude/v2-p3a-2026-09-24` |
| 2026-09-24 | `16d2a76be` | `claude/v2-p3b-2026-09-24` |
| 2026-09-24 | `968cc2774` | `claude/v2-p3c1-2026-09-24` |
| 2026-09-24 | `4d3bc7fb8` | `claude/v2-p3d1-2026-09-24` |
| 2026-09-24 | `3f8f51b10` | `claude/v2-p3m-contact-2026-09-23` |
| 2026-09-24 | `bf7ec8111` | `claude/v2-p3m-gas-2026-09-23` |
| 2026-09-24 | `a623e6450` | `claude/v2-perf-opt-2026-09-24` |
| 2026-09-24 | `8253fe671` | `claude/v2-perf-profile-2026-09-24` |
| 2026-09-24 | `c3dd11848` | `claude/v2-perf-struct-2026-09-24` |
| 2026-09-24 | `5e38a1226` | `claude/v2-portable-cholesky-2026-09-23` |
| 2026-09-24 | `2449b5345` | `claude/v2-preview-2026-09-24` |
| 2026-09-24 | `7e9dd031b` | `claude/v2-ssf-swift-2026-09-24` |
| 2026-09-24 | `b3fb06d36` | `claude/v2-world-phase2-2026-09-23` |
| 2026-09-25 | `e4719df79` | `claude/v2-integ-bfd-2026-09-24` |
| 2026-09-25 | `f93afa179` | `claude/v2-integ-bfd-fix-2026-09-25` |
| 2026-09-25 | `cf603707e` | `claude/v2-integ-ssf-2026-09-25` |
| 2026-09-25 | `e60b33979` | `claude/v2-neck-max-2026-09-24` |
| 2026-09-25 | `54f170a79` | `claude/v2-newton-budget-2026-09-24` |
| 2026-09-25 | `ad38e9775` | `claude/v2-newton-impl-2026-09-25` |
| 2026-09-25 | `42935dc7b` | `claude/v2-p3d2a-2026-09-25` |
| 2026-09-25 | `1e844525f` | `claude/v2-p3h-2026-09-25` |
| 2026-09-25 | `c5c0c4283` | `claude/v2-preview2-2026-09-25` |
| 2026-09-25 | `1c2b3dc5e` | `claude/v2-round-neck-2026-09-25` |
| 2026-09-25 | `d1245f5f2` | `claude/v2-round-neck2-2026-09-25` |
| 2026-09-25 | `a7003f46e` | `claude/v2-round-neck3-2026-09-25` |
| 2026-09-25 | `28e408881` | `claude/v2-ssf-q67-2026-09-25` |
| 2026-09-26 | `e6a1df890` | `claude/v2-p3e1-2026-09-26` |
| 2026-09-26 | `fa3655bea` | `claude/v2-p3h-hold-2026-09-25` |
| 2026-09-26 | `31bc70570` | `codex/v2-app-integ-2026-09-26` |
| 2026-09-26 | `5b3c1a758` | `codex/v2-integ-d3-2026-09-26` |
| 2026-09-26 | `31ca2a305` | `codex/v2-integ-f-d3-2026-09-26` |
| 2026-09-26 | `6586bced2` | `codex/v2-integ-f2-2026-09-26` |
| 2026-09-26 | `d8db81899` | `codex/v2-integ-q65-iteration-2026-09-26` |
| 2026-09-26 | `73d6f32e3` | `codex/v2-integ-rabbit-render-2026-09-26` |
| 2026-09-26 | `fe1a24d45` | `codex/v2-integ-red-speed-2026-09-26` |
| 2026-09-26 | `64ab55622` | `codex/v2-n1-dynamic-bodies-2026-09-26` |
| 2026-09-26 | `00c760fbc` | `codex/v2-n2-window-stream-2026-09-26` |
| 2026-09-26 | `b8dc612f7` | `codex/v2-p3d3-2026-09-26` |
| 2026-09-26 | `189f0f749` | `codex/v2-p3d3-review-2026-09-26` |
| 2026-09-26 | `bd7b86ef3` | `codex/v2-p3f-softness-2026-09-26` |
| 2026-09-26 | `32f9fd472` | `codex/v2-p3h-f2-deadzone-2026-09-26` |
| 2026-09-26 | `b9f0ff239` | `codex/v2-p3j-app-2026-09-26` |
| 2026-09-26 | `bef89f7f5` | `codex/v2-q62-rotation-2026-09-26` |
| 2026-09-26 | `360148571` | `codex/v2-q65-slow-time-2026-09-26` |
| 2026-09-26 | `a36e02e07` | `codex/v2-q71-neck-softness-2026-09-26` |
| 2026-09-26 | `8c3821462` | `codex/v2-q73-size-2026-09-26` |
| 2026-09-27 | `e65e7b517` | `codex/v2-product-merge-2026-09-27` |
| 2026-10-02 | `95e184e90` | `codex/native-baseline-2026-10-02` |
| 2026-11-07 | `5de45ce27` | `codex/v2-c2-g-integration-2026-09-27` |
| 2026-11-18 | `8a34567eb` | `codex/paused-1.5.17` |
| 2026-12-02 | `9a8c688c4` | `handoff/2d-external-audit-20261130` |
| 2026-12-09 | `57a1ca1d2` | `claude/2d-continuation` |

### 3.2 经 cherry-pick / squash / backport 吸收进 `main`（89 个分支）

| 日期 | Tip SHA | 分支名 | 吸收说明 |
|---|---|---|---|

| 2026-09-19 | `5a32dcb33` | `claude/b17-performance` | 经 `466759229` 吸收：`BalloonRenderer.prepareSelectionMask` 单遍包围盒循环（8.945→0.061 ms） |
| 2026-09-19 | `068a5af0e` | `claude/c2-release-fix` | 经 `a727fd32b`（v1.2.1）吸收：`rGuard`/`rSpacing` 分离与 `DeflatedIdleStabilityTests.swift` 在 main |
| 2026-09-19 | `11b10ad8c` | `claude/liquid-command-fix` | 已吸收进 main：`drainsLiquidToEmpty`、`vented`、`LiquidCommandTests.swift` |
| 2026-09-19 | `4a70035a5` | `codex/solver-feasibility` | 已归档至 main `70ab62a4c` / `a4cc3be89`（`--maxstride` 修正与 `ConstraintRows` 基线） |
| 2026-09-19 | `0366799e1` | `codex/unified-principles` | 已归档至 main `7c719dc5b`；决策 251 摘要保留在 `docs/handoff/next-round-plan-2026-09-19.md` |
| 2026-09-26 | `778d5d468` | `codex/v2-gas-species-bridge-2026-09-26` | 逐球气体种类与默认气体命令已并入 `main:Sources/BalloonWorld2/`（经 `80a9a3bd7`） |
| 2026-09-26 | `b7ad3ceb2` | `codex/v2-held-gas-2026-09-26` | 按住持续充放气命令已并入 `main:Sources/BalloonWorld2/` |
| 2026-09-26 | `c4e499dc7` | `codex/v2-n3-half-plane-2026-09-26` | `WorldHalfPlane`/`WorldBoundaryMode` 已并入 `main:Sources/BalloonWorld2/` |
| 2026-09-26 | `c0009a97f` | `codex/v2-n7-seed-certificate-2026-09-26` | exact cherry-pick（`9d47e3c9f`），N7 NNLS 不可行证书按球-窗对求和 |
| 2026-09-26 | `04cf3d98b` | `codex/v2-p3c2-2026-09-26` | `WorldNozzleExclusion` 已并入 `main:Sources/BalloonWorld2/World.swift`（经 `0c987175d`） |
| 2026-09-26 | `5863a1703` | `codex/v2-p3d2a-chain-2026-09-26` | 颈/腰局部充气链已并入 `main:Sources/BalloonWorld2/P3LocalFill.swift` |
| 2026-09-26 | `ec089162f` | `codex/v2-p3d2b-local-fill-2026-09-26` | Q71 颈部时序已并入 `main:Sources/BalloonWorld2/WorldLocalFill.swift` |
| 2026-09-26 | `0ea20fc26` | `codex/v2-p3g-2026-09-26` | `WorldConnections`/`WorldRubberBand`/`WorldBandEndpoint` 已在 `main:Sources/BalloonWorld2/World.swift` |
| 2026-09-26 | `75ed32915` | `codex/v2-p3j-rabbit-render-2026-09-26` | exact cherry-pick（`d89374bb3`），渲染翻转阈值上限在 `BalloonRenderMesh.swift` |
| 2026-09-26 | `7aa945116` | `codex/v2-q22-display-birth-2026-09-26` | Q22 屏幕感知出生位置已并入 `main:Sources/BalloonWorld2/World2FixedScene.swift` |
| 2026-09-26 | `35e09bbbc` | `codex/v2-q65-controls-app-2026-09-26` | `BalloonSleepOptions` 与过载降迭代选项已在 `main:Sources/BalloonCore/PhysicsSettings.swift` |
| 2026-09-26 | `f18b49301` | `codex/v2-q65-iteration-option-2026-09-26` | 过载 Newton 容差（`1e-7→1e-6 m`）已并入 `44b1d43aa` |
| 2026-09-26 | `24932e1b4` | `codex/v2-red-speed-2026-09-26` | 提速已并入 `3dcfd075d`（tip 仅在旧 TSV 退役 5 条 Q77 水红控） |
| 2026-09-26 | `85a67301c` | `codex/v2-world-product-bridge-2026-09-26` | `World2BackendCandidate`/N1+N2+Q73 桥已并入 `main:Sources/BalloonSpace/` 与 `BalloonWorld2/` |
| 2026-09-26 | `c45e345d3` | `codex/v2-world2-gas-commands-2026-09-26` | 多球气体命令与原子门已并入 `main:Sources/BalloonWorld2/` |
| 2026-09-27 | `243e3b70b` | `codex/external-q10-lifecycle-2026-09-27` | Q10 生命周期补丁并入 main `1cec703bc` |
| 2026-09-27 | `5de827bf9` | `codex/external-world2-snapshot-2026-09-27` | 3 提交全部并入 main（`98d7e7204` / `767a8b7d1` / `332110853`） |
| 2026-09-27 | `10bfd32f3` | `codex/q71-world2-port-2026-09-27` | `WorldLocalFill.swift` 与测试逐字节并入 main `2fc6f1548` |
| 2026-09-27 | `98342a68a` | `codex/q82-adapter-seven-shapes-2026-09-27` | 已整合入 main `5d8385489` |
| 2026-09-27 | `8ca7d6c01` | `codex/q82-gate-prep-2026-09-27` | `git cherry` 确认 `+0 -2` 全量 patch-id 匹配 main |
| 2026-09-27 | `872ad0360` | `codex/v2-c2g-solver-2026-09-27` | 批量 Schur 与 `WorldNozzlePreform` 已在 `main:Sources/BalloonWorld2/World.swift:957` |
| 2026-09-27 | `15dc32814` | `codex/v2-mixed-gas-kernel-2026-09-27` | `WorldGasMixture`/`WorldGasSpeciesAmount` 已并入 `main:Sources/BalloonWorld2/WorldGas.swift` |
| 2026-09-27 | `1ad4edfaa` | `codex/v2-n3-product-bridge-2026-09-26` | N4/F4/F1/Q79（`World2SeedDeferralPolicy` 与测试）已在 `main:Sources/BalloonWorld2/` |
| 2026-09-27 | `1a4620269` | `codex/v2-p3c2-exclusion-review-2026-09-26` | `WorldSharedNozzleContainment` 保护上限规则已并入 `main:Sources/BalloonWorld2/World.swift` |
| 2026-09-27 | `a81a6844c` | `codex/v2-p3d2a-chain-followup-2026-09-26` | `P3LFAssetAdapter`/`P3LFTransportNetwork` 等已并入 `main:Sources/BalloonWorld2/` |
| 2026-09-27 | `0e4e08393` | `codex/v2-q10-window-lifecycle-2026-09-27` | exact cherry-pick（`cccededb1`），经 `1cec703bc` 合并 |
| 2026-09-27 | `9356932f5` | `codex/v2-q80-product-bridge-2026-09-27` | Q80 混气产品桥与存档往返已并入 `main:Sources/BalloonWorld2/`（`e65e7b517`） |
| 2026-09-27 | `8e120825f` | `codex/world2-g-app-experiment-2026-09-27` | `git cherry` 确认 `+0 -1` patch-id 匹配 main |
| 2026-09-27 | `ff715d2b5` | `codex/world2-global-softness-2026-09-27` | 已整合入 main `afa9a8745`（附 3 行安全守卫） |
| 2026-10-28 | `b73e5b93a` | `fix/liquid-unified-pose-origin-20261028` | `a8aa7f1d7`（App14 统一联合接触起点）已并入主干 → `3cba624e6` |
| 2026-10-28 | `6860b0aaf` | `perf/liquid-preparation-pipeline-20261028` | 主干：App10 同子步湿场准备复用，已整合入 `3cba624e6` |
| 2026-10-28 | `0a300c515` | `release/liquid-1.1.0-candidate-23a95aea-20261028` | Oct 液态主干根，已整合入 `3cba624e6` |
| 2026-10-28 | `ab39bbd58` | `release/liquid-next-native-20261028` | 主干：App6/7/8 湿态需求与静水拓扑缓存，已整合入 `3cba624e6` |
| 2026-10-28 | `b2a877468` | `svg-next-native-20261028` | `Sources/`、`packaging/svg-next/*`、`ThirdPartyLicenses/*`、`package_svg_python_runtime.py` 已并入 `856cc5a55` |
| 2026-10-29 | `72fb65899` | `candidate/liquid-contact-cell-skip-20261029` | `BalloonCore`/`BalloonSpace` 与 main `939145618` 逐字节一致 |
| 2026-10-29 | `f3e37af64` | `candidate/liquid-contact-gram-20261029` | 全部 `Sources/` 与 main `66565d75b` 逐字节一致 |
| 2026-10-29 | `998463ff0` | `candidate/liquid-unified-material-bulk-response-20261029` | `BalloonCore`/`BalloonSpace` 与 main `3cba624e6` 逐字节一致 |
| 2026-10-29 | `dfce09778` | `candidate/liquid-unified-material-response-20261029` | 主干：`FrozenMaterialResponse.swift` 单次冻结姿态响应 → `3cba624e6` |
| 2026-10-29 | `ddb993de4` | `perf/liquid-area-gradient-20261029` | `dc8694d30`（同序湿态面积梯度复用）已摘取进主干 `c49c7946f` → `3cba624e6` |
| 2026-10-29 | `1031174cd` | `perf/liquid-grab-inertial-limit-20261029` | 主干：按响应速度设定抓取力有限上限，已整合入 `3cba624e6` |
| 2026-10-29 | `cb3fa4eb1` | `perf/liquid-grab-response-bound-20261029` | 主干：按弹簧+阻尼需求限定抓取力，已整合入 `3cba624e6` |
| 2026-10-29 | `af0866e26` | `perf/liquid-hydrostatic-progress-20261028` | 主干：零液体/无进展静水搜索精确短路（52 Hz），已整合入 `3cba624e6` |
| 2026-10-29 | `02a76f886` | `perf/liquid-invocation-pose-20261028` | 主干：`ContactSolver` 单次调用材料几何准备复用，已整合入 `3cba624e6` |
| 2026-10-29 | `bb7a7fc69` | `perf/liquid-origin-batch-20261029` | 主干：批量恢复共享接触起点，已整合入 `3cba624e6` |
| 2026-10-29 | `231565875` | `perf/liquid-product-loop-20261028` | 主干：移除逐帧汇总诊断并接入有界隐藏产品循环，已整合入 `3cba624e6` |
| 2026-10-29 | `ce600b331` | `perf/liquid-static-responsibility-20261028` | 核心 `434326230` 在 `3cba624e6`；测试数据守卫脚本 `ce600b331` 已在 main |
| 2026-10-29 | `078c9eb97` | `perf/liquid-terminal-witness-20261028` | 与主干 `25c482651` 相同 patch-id（`a215a332ab3c`），已整合入 `3cba624e6` |
| 2026-10-29 | `6ad4c9528` | `perf/liquid-wet-publication-20261028` | 主干：拆分湿态锁内采样与无锁纯计算，已整合入 `3cba624e6` |
| 2026-10-29 | `315a92ffc` | `verify/liquid-final-velocity-release-20261028` | 主干：云端 `db0e` 非刚性阻尼消费（App16），已整合入 `3cba624e6` |
| 2026-10-29 | `c55457e0b` | `verify/liquid-reference-material-release-20261028` | 主干：云端冻结数值材料消费（App15），已整合入 `3cba624e6` |
| 2026-10-29 | `ed064c089` | `verify/liquid-single-scale-db0-release-20261028` | 主干：云端 `00da` 单一数值曲率尺度（App17），已整合入 `3cba624e6` |
| 2026-11-14 | `c853baa48` | `external_audit_solutions` | 用户选定 1.5.17 build 43 Solution A 基线；Core/Space 与 `workingPreviousPositions = safe` 已在 main |
| 2026-12-03 | `8cb624849` | `claude/feel-candidate-throat-frame` | patch-id 匹配 main（喉部额外形状权重作用于喉部坐标系） |
| 2026-12-03 | `a70a4be61` | `claude/seam-candidates` | 用户选定变体 C，无环境变量合入为 `8927ec72e`（`frames.csv` 逐字节一致）；变体 B 已否决 |
| 2026-12-05 | `532d65988` | `claude/2d-emptynotch` | patch-id 匹配 main（`freeWallGapFloor`、`gasAreaBridgeVertexOnce`） |
| 2026-12-05 | `d4525d098` | `claude/2d-firstpuff` | 代码已在 main 生效（`GasNetwork.swift:509,513` 默认 `0.4` / scope `2`，经 `b316d2c5f`） |
| 2026-12-05 | `5ffc1e598` | `claude/2d-knotneedle` | patch-id 匹配 main（`mouthSolidAreaFloor` + `BS_STAGEPOS`） |
| 2026-12-05 | `7b3dfc800` | `claude/2d-material` | patch-id 匹配 main（材料曲线 CSV 导入、未保存守卫、编辑备份、另存为） |
| 2026-12-05 | `d404253d6` | `claude/2d-perf20` | patch-id 匹配 main（端点提交/扫描/冲突性能、膜输入读取与策略锁） |
| 2026-12-05 | `70f6d4a70` | `claude/2d-perf20b` | patch-id 匹配 main（并行接触查询、气体/速度阶段与无变化姿态跳过） |
| 2026-12-05 | `c6b22a6d8` | `claude/2d-pilesleep` | patch-id 匹配 main（deep-pair inelastic mode 2、凹角行、堆叠休眠选项） |
| 2026-12-05 | `13d44407d` | `claude/2d-pilesleep2` | patch-id 匹配 main（friction mode 9 静止序贯；探针行统计） |
| 2026-12-05 | `fabfa9e45` | `claude/2d-prodrepro` | patch-id 匹配 main（在生产 World 回放参考已知问题） |
| 2026-12-05 | `224db79dc` | `claude/2d-renderlight` | patch-id 匹配 main（清晰网格单元绕向缓存 + 多线程渲染准备） |
| 2026-12-05 | `d2f0cf7b9` | `claude/2d-restorefreeze` | patch-id 匹配 main（气球数下限守卫 + 旧存档恢复测试） |
| 2026-12-05 | `a5cdd4ed0` | `claude/2d-spikeaudit` | patch-id 匹配 main（`BS_OUTLINES`、可见尖刺度量与清单） |
| 2026-12-05 | `6bae007e5` | `claude/2d-testfix` | patch-id 匹配 main（重写 3 个过时窗口层测试） |
| 2026-12-05 | `f1b51346d` | `claude/2d-tests` | patch-id 匹配 main（恢复 Core 与 MeshKit 的 release Swift Testing 目标） |
| 2026-12-06 | `ff9432671` | `claude/2d-crushentry` | patch-id 匹配 main（`closingWallPinch`、`wallpinch` 旋钮、wsweep 追踪） |
| 2026-12-06 | `194bdd4ec` | `claude/2d-l10n` | patch-id 匹配 main（补全中英日 UI 翻译、曲线导入去重与不可读库守卫） |
| 2026-12-06 | `833da2131` | `claude/2d-l3cap` | patch-id 匹配 main（`l3RigidPushCap`、退避返回挤出入口延续、`l3cap.md`） |
| 2026-12-06 | `62a816812` | `claude/2d-layerentry` | 逐行核对并入 main `80468a1b5`（246/246 新增行全同，0 分支独有行） |
| 2026-12-06 | `a4cb8abfc` | `claude/2d-membranevel` | patch-id 匹配 main（存储速度读取真实运动，历史输运分离） |
| 2026-12-06 | `6e68cdfbb` | `claude/2d-msfix-ui` | patch-id 匹配 main（`balloonctl` 帮助、设置清理、生成器清单与 Unpin 菜单） |
| 2026-12-06 | `e63b53859` | `claude/2d-rcjump` | patch-id 匹配 main（`recoveryRetreatEasesOutAfterPasses` 与文档） |
| 2026-12-06 | `0ac7fe6c9` | `claude/2d-restore20` | patch-id 匹配 main（`QuitRestoreBalloonCountTests` 3→10→20） |
| 2026-12-06 | `526bf590a` | `claude/2d-retreatpop` | patch-id 匹配 main（`rpop` 探针模式、`retreatReturnExtrusion`、`retreatReturnMaxCut`） |
| 2026-12-06 | `02acff347` | `claude/2d-rigidend` | patch-id 匹配 main（刚性模式帧末气体试算检查与拒帧命名） |
| 2026-12-06 | `f53c3e714` | `claude/2d-waterfix` | patch-id 匹配 main（`gasAreaMouthRigid`，默认关，`027b29304`） |
| 2026-12-06 | `9b1177681` | `claude/2d-watersleep` | patch-id 匹配 main（`substepStaticFriction` 3、液态稳定休眠、挤压退避） |
| 2026-12-06 | `dce53271c` | `claude/2d-wetsettle` | patch-id 匹配 main（全子步静摩擦防止水球滑动） |
| 2026-12-06 | `8df148e10` | `claude/2d-windowsweep` | 代码匹配 `63b273ff`；文档提交 `8df148e10` 已并入 `docs/handoff/2d-progress-log-20261202-20261207.md:215` |
| 2026-12-07 | `849ae0d7a` | `claude/2d-layerentry2` | patch-id 匹配 main（`layerentry2` 诊断与第 2–6 步汇总 `db24b83f..9d0d5420`） |
| 2026-12-07 | `6bb9d20fb` | `claude/2d-wetrigid` | patch-id 匹配 main（刚性模式湿腔修复 `69e40b6e..e3639d5f` 与 `wetrigid.md`） |

---

## 四、保留引用与核验范围

- 远端 `origin` 仅保留：`refs/heads/main`（`fce6ba8a8d3c6126d5caaa849e11300fd4ebbfe7`）、`refs/tags/2d-milestone-20261206`、`refs/tags/handoff-2026-09-17`、`refs/notes/ai`。
- 本页共精确收录 **244** 个已删除远端分支（`174 + 52 + 18 = 244`）与 **1** 个保留主线分支 `main`。

