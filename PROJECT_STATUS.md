# BalloonSpace当前状态

## 当前版本 2.0.2 build 178（2026-12-27）

修复9组需求，新增按气量逐球调整的持续充气倍率，默认1倍。Release全量回归233项通过，0失败、0跳过。7种内置气球合计1,680帧的顶点和气量与2.0.1逐字节一致。成品路径、复测和实机验证范围见[2.0.2版本记录](docs/releases/2.0.2.md)，历史资料见[恢复索引](data/indexes/recovery-20261226.md)。

2026-12-29已核对[Drive历史资料](data/indexes/drive-2d-20261229.md)。[两版资料重组与恢复](data/indexes/drive-2d-20261229-repack.md)列出2.0.2和1.5.113的构建输入、旧App、实验结论及Git和冷存恢复步骤。

现行需求与约束见[确认需求](docs/requirements/confirmed-current.md)、[约束](docs/requirements/constraints.md)、[长期用户要求](docs/requirements/user-guidance-20261030/README.md)与 [V3 重构蓝图与约束](docs/refactor/v3-refactor-blueprint-and-constraints.md)。

## V3 正式版状态（2026-12-26，`main` `2.0.1 build 177` / `v2.0.1`）

- **正式发布身份**：Bundle ID 切换为 `dev.kion.balloonspace`（[packaging/Info.plist](packaging/Info.plist)），可执行名 `BalloonSpace`，输出正式包 `build/BalloonSpace-2.0.1.app`；已彻底删除 `packaging/SVGNext-Info.plist` 与 `build-profile.json` 中 31 个零引用历史宏。
- **审计全量修复（9 P0 + 12 P1 + 3 组 P2）**：
  - **并发与状态机**：`currentScreenProbes` 加锁且仅主线程采样、`DisplayManager` 不可变快照锁、`BalloonSimulationCoordinator` 完整锁保护与 `QuietWakeLatch` `.frozen` 态死锁修复、`handlePublishedSnapshot` `tick` 单调防倒退、120 Hz 整数倍分频 vsync、`BalloonRenderer` `deinit` 在途信号量排空与 64 px 桶化选中纹理复用。
  - **物理与交互**：喷流外力独立预清零对称吹动、共享气嘴按真实非液态组分传气、`SolverV3World`/`AuthoredGoal` `NaN/Inf` 拦截防 trap、水球缩放同步缩 `waterArea` 与放气/换气清残留水、`peerContactNormals` 按邻球分组恢复夹心挤压退避、`GasCavityModel.stepDiffusion` 实时更新 `nodePressures`、Force Touch `.amplify` 独立抓取倍率通道、`settingsChanged()` 脏判断与重建后自动恢复 `futurePressureHost`。
  - **多屏、节能、持久化与安全**：按显示器 ID 逐屏等比映射（仅断屏时迁回主屏）；补接 `applicationEnergySavingBehaviorLevel`、自动节能 `.released` 真实释放/自动恢复及 `com.apple.screenIsLocked` 锁屏通知；世界存档完整恢复橡胶绳/共享气嘴/图钉、修复重名自定义气体崩溃与 60 秒自动保存改异步；`UpdateChecker` 限制 `https://github.com/...` 并细分 HTTP 状态码；`SVGOutlineReader` 增加常规文件检查与拦截 `<!DOCTYPE`/`<!ENTITY`；`ScreenshotUIMonitor` 停止轮询与 NUL 终止；清理 560+ 行 Newton/PCG 死代码与不可达 AX 观察器；`SettingsView` 温度异步采样与文案/标点修复。
- **最终 Release 全量核验（2026-12-26，`2.0.1 build 177`）**：
  - `BALLOON_TEST_JOBS=8 bash scripts/dev/run_release_tests.sh`：**198/198 全部通过**（`BalloonSpaceAppTests` 85/85、`BalloonSolverV3Tests` 59/59、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 项预期 skip）；3 球 + 20 桌面窗口 `median = 2.411 ms/step, p95 = 3.161 ms/step`。
  - `build/BalloonSpace-2.0.1.app`（`dev.kion.balloonspace`, `2.0.1 build 177`）Release 打包 + `codesign --verify --deep --strict` 严格签名通过。

## 源码和交付身份（历史记录）

本机生产源码基准对应1.5.17 build43。2026-11-15交付核验记录348项生产输入，指纹为`e9489f57b35c30e50c21d94e38fc2acedc1d162be2065a3c793188be2aa2eb5a`；源基准原提交`c3df95ef744bf1d7206fb28b5f2c0d83893c0c4b`映射为`3a8b386afbd4023933ee13fd1de07ddda8268a10`。[核验回执](data/investigations/project-cleanup-audit-20261115/FINAL-VERIFICATION.json)记录当时的输入、交付包与核验范围。保留的App为1.2.2比较基线、1.3.0正式交付和1.5.17候选。

当前源码及profile入口见[项目地图](PROJECT_MAP.md)。云端实验和本机基准各有来源身份，交换时沿既有CURRENT目录与记录核对，避免覆盖较新云端结果。

## 1.5.x 线：候选 1.5.20 build 46（原 Mac 的记录，2D 线未用）

本候选直接从冻结的 **1.5.17 build 43**（`8a34567eb13e14cdf69abad8dc5b2ee43830c3be`）续接，不叠加独立保留的 build 44（`87b7068d6`）或 build 45（`91b8d7e17`）。只选入两项源码：同一表面提交复用球间光照的等效半径（来源 `780703c48`），将本 App 的普通层级 Settings 窗纳入既有指针遮挡采样（来源 `1e949aac1`）。不改材料、物理、Dock 路由，不增加测试或诊断框架。

多球与高速耳拖暂未定位可下手的默认产品热区，不合入猜测性改动。未上屏、未做帧率验收、未发布。

## 2D接续线

2026-12-19本机当前候选为[1.5.113 build 163](data/indexes/recovery-20261226.md#file-02)，产品提交`29e3ab748`，交接提交`fce6ba8a8`。详见[当前进度](HANDOFF-PROGRESS.md)和[受压轮廓及充气连续性验收](data/investigations/neck-pressure-20261212/p7/README.md)。SVG继续暂缓。

[本机项目审计](data/indexes/local-audit-20261219.md)记录本次清理范围和核验结果。旧资料按[Drive冷存索引](data/indexes/cold-archive-20261219.md)恢复，项目可独立于回收目录运行。

### 1.5.111历史验收

12-12 P5 Release定向矩阵48项中47项通过、1项失败；Rabbit-Cookie贴地自交留待另批算法处理，SVG本轮暂缓。本机正式Release候选包为[build/BalloonSpace-SVGNextCandidate-1.5.111.app](data/indexes/recovery-20261226.md#file-01)，从基于Revision `57a1ca1d2`的未提交工作树构建，以`release_inputs_sha256=a7c1f5c7a3bd3cc3863f9a6b45e4df3a1e1c2b9cdd14d4d25ee16e3e357bf533`识别。12-15补充Release回归测试`--skip-build`运行48项、10个suite，48/48通过，用时50.985秒；与12-12 P5矩阵分开记录。候选本机adhoc签名和包内runtime核验通过，当前未发布。隔离App在本机单屏两段12秒窗口中，三球稳定时behind和normal各为59.42帧/秒，Notes充气时behind和normal各为59.75帧/秒；重启恢复精确，ID4 Notes在重启后充至标准气量，两次均正常退出。未做硬件压力输入或鼠标/键盘交互。回执、截屏、存档和适用范围见[接手进展](HANDOFF-PROGRESS.md)及[候选验收记录](data/indexes/recovery-20261226.md#file-06)。

2026-12-06里程碑标签`2d-milestone-20261206`及当时的构建、验证范围见[发布说明](docs/releases/2d-milestone-20261206.md)。后续Milestone 1和2的实现及定向验证记录见[接手进展](HANDOFF-PROGRESS.md)和[历史记录](docs/handoff/2d-progress-log-20261202-20261207.md)。这些结果按各自测试范围使用。Dock栏体物理障碍排除Stack弹层，后方指针遮挡采样纳入弹层，见`WindowTracker.swift`和`DockFallbackTests.swift`。

首个production App和CLI的1.5.102 build152隔离构建与实测记录、12-12 P5详细结果、存储整理和本机Git引用快照均保留在[接手进展](HANDOFF-PROGRESS.md)对应的日期条目中；这些记录不代表当前候选包的验收结果。

## 整理与后续

11月15日A-G整理记录见[最终报告](data/investigations/project-cleanup-audit-20261115/FINAL-REPORT.md)。11月16日获批的入口、目录和历史检索调整见[执行记录](data/investigations/project-cleanup-audit-20261115/followup-review/implementation-20261116/README.md)；历史尝试见[查询入口](data/indexes/experiment-history.md)，原始源码和条件见[保全读取](data/investigations/project-cleanup-audit-20261115/preservation/README.md)。

旧状态全文按原字节保留在[历史副本](docs/handoff/entry-history-20261116/PROJECT_STATUS.md)，原标题、锚点及原行范围见[迁移表](data/indexes/document-history-map.json)。历史中的「当前」以记录时点解释。

## 待确认

后续产品恢复和验收按用户最新安排与[现行需求](docs/requirements/confirmed-current.md)确定。已有证据及开放事项按其对应版本和适用范围查阅。
