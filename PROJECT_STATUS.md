# BalloonSpace当前状态

本页记录 BalloonSpace 2D。2026-12-23 至 2026-12-25 在 `refactor/2d-solver` 分支完成 **BalloonSpace V3 全量重构（Phase 1–4 + 实机体验精调至 `2.0.0 build 175`）** 并保留历史 1.5.x 记录于下方。

现行需求与约束见[确认需求](docs/requirements/confirmed-current.md)、[约束](docs/requirements/constraints.md)、[长期用户要求](docs/requirements/user-guidance-20261030/README.md)与 [V3 重构蓝图与约束](docs/refactor/v3-refactor-blueprint-and-constraints.md)。

## V3 重构完成状态（2026-12-25，`refactor/2d-solver` `2.0.0 build 175`）

- **核心物理与几何**：
  - Schema v2 单一资产合约（`balloonmesh/2.0`，[Resources/meshes-v2](Resources/meshes-v2)），7 族统一 D3 直颈与清晰肩部转角、零负权重调和内部网格、均匀肩部渲染透明度。
  - `BalloonSolverV3`（[Sources/BalloonSolverV3](Sources/BalloonSolverV3)）：Implicit/XPBD 统一材料曲线驱动（`LatexMaterialV3` 无硬上限拉伸、消耗式圆润颈部前沿、耳/颈加宽与撤窗同步回缩、对向对称 Jacobi 多球接触、AABB 桌面多窗粗筛、零负体积、零自交、零 `-enforce-exclusivity=unchecked`）。
  - **Wet-Cavity Hydrostatics**（Phase 4.1）：倾角晃动摆 + 精确 Sutherland-Hodgman 水线二分 + 散度定理边界静水压与浸没惯性质量分布，`LiquidSurfaceSnapshot` 直通 Metal 着色器，无双算重力。
  - **SVG v2 Single Contract**（Phase 4.2）：新增 [Sources/BalloonMeshKit/SVGv2Pipeline.swift](Sources/BalloonMeshKit/SVGv2Pipeline.swift)（目前核心库与测试已完备，App 端自定义形状向导接线待收口）。
- **渲染、交互与设置收口**：单 pass memoryless 4x MSAA Metal 渲染管线 + `CADisplayLink` 双缓冲帧同步流水线；macOS 26/27 Liquid Glass 原生 `NavigationSplitView` + `.formStyle(.grouped)` 7 分类设置面板；4K 大屏跨屏逻辑分辨率自动缩放；Snipaste (`level 103/104`) 与系统截图 `screencaptureui` 窗口选择器避让；`AppDelegate` 收口为 4 个职责清晰的协调器，完整保留 `packaging/Info.plist` (`dev.kion.balloonspace`) 与 `packaging/SVGNext-Info.plist` (`com.balloonspace.svg-next-candidate`)。
- **最近一次 Release 全量核验（2026-12-25，`2.0.0 build 175`）**：
  - `BALLOON_TEST_JOBS=8 bash scripts/dev/run_release_tests.sh`：4 个目标 32 suites **178/178 全部通过**（`BalloonSpaceAppTests` 78/78、`BalloonSolverV3Tests` 46/46、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 项预期 skip `testGasMolarMassOverride`）。
  - 性能指标：`1x round` `0.332 ms/step`、`1x donut` `0.558 ms/step`、3 球接触 `1.648 ms/step`、3 球 + 20 桌面窗口 `median = 2.333 ms/step`（`p95 = 2.973 ms/step`）；Metal 4x MSAA GPU `0.21–0.33 ms/frame`（零稳态堆分配）。
  - **尚未合入 `main` 的收尾门禁**：合并 `refactor/2d-solver -> main` 并打里程碑 Tag、按用户决策清理旧版残留（`Resources/meshes/*.balloonmesh`、`Resources/NC7`、`Resources/R141Owned`、旧 NC7/Pressure 兼容代码）及确认是否补接剩余需求缺口（Force Touch 压力、应用/热压节能接线、`SVGv2Pipeline` 接向导、绳中段拖拽）。

## 源码和交付身份（历史记录）

本机生产源码基准对应1.5.17 build43。2026-11-15交付核验记录348项生产输入，指纹为`e9489f57b35c30e50c21d94e38fc2acedc1d162be2065a3c793188be2aa2eb5a`；源基准原提交`c3df95ef744bf1d7206fb28b5f2c0d83893c0c4b`映射为`3a8b386afbd4023933ee13fd1de07ddda8268a10`。[核验回执](data/investigations/project-cleanup-audit-20261115/FINAL-VERIFICATION.json)记录当时的输入、交付包与核验范围。保留的App为1.2.2比较基线、1.3.0正式交付和1.5.17候选。

当前源码及profile入口见[项目地图](PROJECT_MAP.md)。云端实验和本机基准各有来源身份，交换时沿既有CURRENT目录与记录核对，避免覆盖较新云端结果。

## 1.5.x 线：候选 1.5.20 build 46（原 Mac 的记录，2D 线未用）

本候选直接从冻结的 **1.5.17 build 43**（`8a34567eb13e14cdf69abad8dc5b2ee43830c3be`）续接，不叠加独立保留的 build 44（`87b7068d6`）或 build 45（`91b8d7e17`）。只选入两项源码：同一表面提交复用球间光照的等效半径（来源 `780703c48`），将本 App 的普通层级 Settings 窗纳入既有指针遮挡采样（来源 `1e949aac1`）。不改材料、物理、Dock 路由，不增加测试或诊断框架。

多球与高速耳拖暂未定位可下手的默认产品热区，不合入猜测性改动。未上屏、未做帧率验收、未发布。

## 2D接续线

2026-12-19本机当前候选为[1.5.113 build 163](build/BalloonSpace-SVGNextCandidate-1.5.113.app)，产品提交`29e3ab748`，交接提交`fce6ba8a8`。详见[当前进度](HANDOFF-PROGRESS.md)和[受压轮廓及充气连续性验收](data/investigations/neck-pressure-20261212/p7/README.md)。SVG继续暂缓。

[本机项目审计](data/indexes/local-audit-20261219.md)记录本次清理范围和核验结果。旧资料按[Drive冷存索引](data/indexes/cold-archive-20261219.md)恢复，项目可独立于回收目录运行。

### 1.5.111历史验收

12-12 P5 Release定向矩阵48项中47项通过、1项失败；Rabbit-Cookie贴地自交留待另批算法处理，SVG本轮暂缓。本机正式Release候选包为[build/BalloonSpace-SVGNextCandidate-1.5.111.app](build/BalloonSpace-SVGNextCandidate-1.5.111.app)，从基于Revision `57a1ca1d2`的未提交工作树构建，以`release_inputs_sha256=a7c1f5c7a3bd3cc3863f9a6b45e4df3a1e1c2b9cdd14d4d25ee16e3e357bf533`识别。12-15补充Release回归测试`--skip-build`运行48项、10个suite，48/48通过，用时50.985秒；与12-12 P5矩阵分开记录。候选本机adhoc签名和包内runtime核验通过，当前未发布。隔离App在本机单屏两段12秒窗口中，三球稳定时behind和normal各为59.42帧/秒，Notes充气时behind和normal各为59.75帧/秒；重启恢复精确，ID4 Notes在重启后充至标准气量，两次均正常退出。未做硬件压力输入或鼠标/键盘交互。回执、截屏、存档和适用范围见[接手进展](HANDOFF-PROGRESS.md)及[候选验收记录](data/build-evidence/dec15-b161-candidate/README.md)。

2026-12-06里程碑标签`2d-milestone-20261206`及当时的构建、验证范围见[发布说明](docs/releases/2d-milestone-20261206.md)。后续Milestone 1和2的实现及定向验证记录见[接手进展](HANDOFF-PROGRESS.md)和[历史记录](docs/handoff/2d-progress-log-20261202-20261207.md)。这些结果按各自测试范围使用。Dock栏体物理障碍排除Stack弹层，后方指针遮挡采样纳入弹层，见`WindowTracker.swift`和`DockFallbackTests.swift`。

首个production App和CLI的1.5.102 build152隔离构建与实测记录、12-12 P5详细结果、存储整理和本机Git引用快照均保留在[接手进展](HANDOFF-PROGRESS.md)对应的日期条目中；这些记录不代表当前候选包的验收结果。

## 整理与后续

11月15日A-G整理记录见[最终报告](data/investigations/project-cleanup-audit-20261115/FINAL-REPORT.md)。11月16日获批的入口、目录和历史检索调整见[执行记录](data/investigations/project-cleanup-audit-20261115/followup-review/implementation-20261116/README.md)；历史尝试见[查询入口](data/indexes/experiment-history.md)，原始源码和条件见[保全读取](data/investigations/project-cleanup-audit-20261115/preservation/README.md)。

旧状态全文按原字节保留在[历史副本](docs/handoff/entry-history-20261116/PROJECT_STATUS.md)，原标题、锚点及原行范围见[迁移表](data/indexes/document-history-map.json)。历史中的「当前」以记录时点解释。

## 待确认

后续产品恢复和验收按用户最新安排与[现行需求](docs/requirements/confirmed-current.md)确定。已有证据及开放事项按其对应版本和适用范围查阅。
