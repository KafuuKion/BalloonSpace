# `BalloonWorld2` 方法与踩坑速查索引

2026-12-20 起，`refactor/2d-solver` 分支已移除搁置的 `Sources/BalloonWorld2`（16 文件、25,474 行）、`Tests/BalloonWorld2Tests` 及相关 `BalloonSpace` 桥接，以减少编译时间与上下文噪声。完整源码永久保留在 `main` 与基线标签 `2d-pre-refactor-20261220`。

```sh
# 随时按文件回查原始源码
git show 2d-pre-refactor-20261220:Sources/BalloonWorld2/Kernel.swift
git show 2d-pre-refactor-20261220:Sources/BalloonWorld2/World.swift
```

## 一、核心避坑清单（切勿重蹈覆辙）

1. **单个复杂接触岛无法并行，导致 30–32 fps 天花板**
   - 独立接触岛最多 4 路并行（`BoundedIslandExecutor`）只对多岛分离场景有效；同一复杂接触岛内部串行无收益，2.1 App 真实呈现长期停在 **30–32 fps**，直接阻塞 60 fps 发布。
2. **放气态直接以 `normal` 作为材料参考会炸裂**
   - 全局面积步会把 `detF` 压至 `-3.67`（round）/ `-0.54`（treble），导致 50–60 mm 边界跳变与 `invalidTopology`；`normal-slack` 会引发 `treble` 充气自交与内孔塌缩。
3. **单腔 `sharedCavity` 与局部充盈（FOLF / Q82）未闭合**
   - `sharedCavity` 在 `treble` 上仍有跨越与释放失败；FOLF 逐顶点参考出现反向、完整放气失败与账本缺口。
4. **`compression-resistant` 局部材料在大外力下分解失败**
   - `notes` 大外力分解失败且求解成本上升。
5. **朴素 `φ=0` 泊松生长会闭合带孔形状内孔（拓扑奇点）**
   - 解析反证：`S_close = -q₀ log(q₀)/(1-q₀) - log(1-q₀)`（`q = a²/R²`）。`treble` 在 **9.97%**、`donut` 在 **47.43%** 的 `normal → max` 面积行程处内孔即闭合，不是网格或步长问题（详见 `codex/v2-poisson-growth-audit-2026-09-23` / `d3509043b`）。
6. **充气颈环向刚度不可耦合到单一集群相似拟合径向度量**
   - 总颈虚功仅 `4.17 N` / `3.68 N` 对抗球身 `-3219 N` / `-319 N`，解出负值 `s = -774` / `-86.9`，导致圆球颈根塌缩 `7.993 → 1.598 mm`（详见 `claude/unified-neck` / `116acb96a`）。
7. **接触边界负顶点修正项不可拆为独立正权 Schur 行**
   - 负顶点修正的梯度与 Hessian 必须作为耦合组整体装配，否则 Hessian/梯度失配（详见 `codex/v2-contact-boundary-energy-analysis-2026-09-23` / `e4b1c77bd`）。
8. **多球长期行为与液体完整模型未在 `World2` 闭合**
   - 流式窗口、冻结/拒帧恢复与旧液体排水模型（51.6 s、9 次复位）均未形成产品闭环；日常交付线于 10 月回到 `BalloonCore` + `R141OwnedAppRuntime`。

## 二、值得复用的已验证方法与组件

| 方法 / 组件 | 所在位置（标签 `2d-pre-refactor-20261220` 或保全引用） | 适用价值 |
|---|---|---|
| 可移植稀疏 Cholesky 与符号结构缓存 | `Sources/BalloonWorld2/PortableSparseCholesky.swift`（另可参考 `Kernel.swift` + Accelerate Schur 批量解） | 统一求解器线性内解参考 |
| 事务性步进与原子回滚 | `Sources/BalloonWorld2/World2FixedScene.swift`、`World.swift` | 拒帧回滚且不破坏已接受状态 |
| 独立接触岛并行调度 | `Sources/BalloonWorld2/BoundedIslandExecutor.swift` | 多球非接触岛并发框架 |
| 接触岛级休眠与能量账本 | `refs/conservation/branches-20261118/codex/v2-q65-island-sleep-2026-09-26`（`68b300e58`） | 仅整岛静止时休眠，清除动能记入 `sleepDissipation` |
| 边界弧长加权 IPC 接触屏障 | `refs/conservation/branches-20261118/codex/v2-contact-boundary-energy-analysis-2026-09-23`（`e4b1c77bd`） | 消除内部网格细分敏感性 |
| N7 NNLS 不可行证书 / 冻结应变率耗散 / BFD 边界阻力 | `Sources/BalloonWorld2/P3GasMediumMath.swift`、`Kernel.swift`、`World.swift` | 不可行判定、客观阻尼 `(μτA/h) B0ᵀB0` 与空气阻力 |
| 7 族颈链凸性证明与 Donut 中轴高光修法 | `refs/conservation/branches-20261118/claude/v2-neck-chain-2026-09-26`（`80223c5a6`） | 圆端喉部凸性必要条件；Donut 高光修法已合入 `main`（`612628295`） |

## 三、原 `Sources/BalloonWorld2` 模块清单（16 文件 / 25,474 行）

| 行数 | 文件 | 职责 |
|---:|---|---|
| 10,870 | `World.swift` | 多球接触/连接岛联合求解、流式窗口、shared nozzle 与原子提交 |
| 5,007 | `Kernel.swift` | 单球全局能量 Newton/Cholesky 内核、接触与几何曲率行 |
| 2,299 | `World2FixedScene.swift` | 固定场景产品适配器、连接/气体/存档与事务性 `step` |
| 2,000 | `P3LocalFill.swift` | 单腔局部充盈（FOLF/Q82）原型逻辑 |
| 924 | `WorldGas.swift` | 混气与气量状态数据结构 |
| 803 | `PortableSparseCholesky.swift` | 可移植稀疏 Cholesky 分解器 |
| 746 | `P3GasMediumMath.swift` | 气体、介质与阻力数学门 |
| 557 | `P3ContactMath.swift` | 接触几何与约束数学 |
| 469 | `P3RetreatController.swift` | 2.x 退避状态机控制器 |
| 423 | `World2ProductProbe.swift` | 单球产品探针入口 |
| 375 | `WorldLocalFill.swift` | 局部充盈世界层接线 |
| 286 | `P3LFTransportAllocation.swift` | 局部充盈输运分配 |
| 267 | `BoundedIslandExecutor.swift` | 最多 4 路独立接触岛并发执行器 |
| 168 | `WorldProductReadings.swift` | 产品读数与指标封装 |
| 149 | `P3LFTransportNetwork.swift` | 局部充盈输运网络 |
| 131 | `P3LFAssetAdapter.swift` | 资产适配层 |

## 四、延伸查阅入口

- 1.2.2 以来全路线矩阵与取舍：[SCHEME-OVERVIEW.md](../../docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md)
- 169 条历史实验检索入口：[experiment-history.md](experiment-history.md)
- 2026-12-20 远端分支清理与 18 个高价值分支提炼：[remote-branch-cleanup-20261220.md](remote-branch-cleanup-20261220.md)
