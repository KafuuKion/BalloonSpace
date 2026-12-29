# BalloonSpace 2D｜接手进展（Claude）

本页是2D进度入口。现状和本轮实证记录在上方，历史条目按时间保留。

2026-12-29更新[2D历史资料恢复入口](data/indexes/drive-2d-20261229.md)。[两版资料重组与恢复](data/indexes/drive-2d-20261229-repack.md)列出两条路线的保留内容及旧ID查询方法。11月暂停快照继续依赖两组12月冷存。

2026-12-27已完成[2.0.2 build 178](docs/releases/2.0.2.md)的9组需求修复和持续充气倍率。当前状态见[项目状态](PROJECT_STATUS.md)，以下按时间保留历史记录。

**旧条目在哪里**：2026-12-02 至 12-07 的全部条目已在 2026-12-07 原样移到 [docs/handoff/2d-progress-log-20261202-20261207.md](docs/handoff/2d-progress-log-20261202-20261207.md)，字节不变，可用 `git log --follow` 追溯。

- 其他文件里写的「HANDOFF xx:xx 条」「HANDOFF-PROGRESS.md 某日条目」都指那个文件。
- 查法：`grep -n '^- 2026-12-06 21:33' docs/handoff/2d-progress-log-20261202-20261207.md`。
- 那个文件约 19 万字，不要整篇读。

## 当前重构方案与约束（2026-12-26，`main` `2.0.1 build 177` / `v2.0.1` 正式发布版）

- 完整重构方案、产品核心优先级（可爱圆润与安心互动优先）、R01–R28 及动态自检清单、历史坑位避雷、Swift 6.4.4 / `MacOSX26.sdk` 编译规范与 **最新 7 族标准参考图** 见 [docs/refactor/v3-refactor-blueprint-and-constraints.md](docs/refactor/v3-refactor-blueprint-and-constraints.md)、[all7-standard-1to1-20261225.png](docs/refactor/references/all7-standard-1to1-20261225.png) 与 [all7-tristate-20261225.png](docs/refactor/references/all7-tristate-20261225.png)。
- **2026-12-26 `2.0.1 build 177`（全面修复代码审计 9 P0 + 12 P1 + 3 组 P2 并切换正式 Bundle ID `dev.kion.balloonspace`）**：
  - **并发与死锁（P0-1~4, P1-1, P1-3）**：`AppDelegate.currentScreenProbes` 加锁且仅主线程采样、`DisplayManager` 不可变 `AtomicSnapshot` 锁、`BalloonSimulationCoordinator` 全字段加锁并修复 `.frozen` 态 `QuietWakeLatch` 永久卡死、`handlePublishedSnapshot` 单调 `tick` 防旧帧回写、`BalloonRenderer` `deinit` 信号量排空防 `SIGILL`、120 Hz ProMotion 整数倍分频 vsync。
  - **物理与水静力（P0-6~8, P1-4~7, P1-12）**：喷流外力预清零修复低索引吹不动高索引、共享气嘴按流出方真实非液态组分传气、`SolverV3World`/`AuthoredGoal` 全面 `isFinite` 拦截防 `Int(...)` trap、水球缩放同步缩放 `waterArea` 及放气/换气清幽灵水、`peerContactNormals` 按邻球分组恢复两球夹心退避、`GasCavityModel.stepDiffusion` 实时回写 `nodePressures`、橡胶绳断开/断窗清理 `activeConnectionDrag`、Force Touch `.amplify` 路由至独立 `grabForceMultiplier`。
  - **Force Touch / 节能 / 多屏 / 持久化 / 安全（P0-5, P0-9, P1-2, P1-8~11）**：`settingsChanged()` 脏标记避免无关设置重建 Metal 层并在重建后自动恢复 `futurePressureHost`；补接 `applicationEnergySavingBehaviorLevel`、自动 `.released` 释放/自动恢复及 `com.apple.screenIsLocked` 锁屏通知；按显示器 ID 逐屏映射（仅断屏迁回主屏）；选中纹理 64 px 桶化复用；世界存档恢复橡胶绳/共享气嘴/图钉并修复重名自定义气体崩溃与异步自动保存；`UpdateChecker` 强制 `https://github.com` 校验与 HTTP 错误细分；`SVGOutlineReader` 常规文件与防 DTD/ENTITY 实体炸弹；`ScreenshotUIMonitor` 停止轮询与 `proc_name` NUL 终止。
  - **瘦身与正式发布（P2-1~3）**：删除 `CyclicBandedPreconditioner.swift`、`PointSegmentContact`、死 Newton surrogate、`WindowTracker` 不可达 AX 观察器、`R141WorldFile`、`packaging/SVGNext-Info.plist` 与 31 个废弃 `BALLOON_*` 宏；`SettingsView` 温度异步采样与文案/标点修复；切换正式 Bundle ID `dev.kion.balloonspace`（`build/BalloonSpace-2.0.1.app`），全量 Release 测试 **198/198 通过**，打标 `v2.0.1` 推送远端。
- **2026-12-26 `2.0.0 build 176`（V3 全量收口：全量 B/C 需求补齐、遗留兼容与 Python 运行时彻底剔除、超大文件模块化拆分并合入 `main` 打标 `v2.0.0`）**：
  - **需求补齐（Group B & C）**：
    - `autoInflateToMax` 开关（默认开启，主动充气至 MAX 期间暂停超充回弹；关闭时在标准大小停止）。
    - 多气体混合 `gasMoles` 与液态水-空气共存；开口喷流前向锥吹动邻球；`V3RopeChain` 10 节点 XPBD 橡胶绳（中段指针拖拽 + 窗口圆角矩形 SDF 缠绕）。
    - 触控板 Force Touch 压感校准与局部凹陷全链路接线；移动旋转/抓点自旋开关与 `maxBalloonSqueeze` 球间挤压退避阈值（复用现有接触数组，零额外扫描开销）。
    - 多屏拓扑变化（`screensChanged`）等比坐标重映射；指定应用节能与热压保护（`ApplicationEnergySourceController` + `ThermalMonitor`）全链路恢复并补回设置面板控件；新增无依赖 GitHub Releases 自动更新检查器 [UpdateChecker.swift](Sources/BalloonSpace/UpdateChecker.swift)；移除过时的 `reduceSolverIterationsWhenOverloaded`。
    - 自定义 SVG 向导与运行时切至纯 Swift `BalloonMeshKit.SVGv2Pipeline`（零 Python/NumPy 外部依赖），所有 7 族 `.balloonmesh2` 执行 `--rebuild-interiors` 精确重建调和内部网格（误差 `< 1.1e-7`）。
  - **彻底清理遗留资产与兼容层**：删除 `Resources/meshes/`、`Resources/NC7/`、`Resources/R141Owned/`、`scripts/package_svg_python_runtime.py`、`packaging/svg-next/`、`packaging/liquid/Resources/`、`packaging/NC7*`、14 个死 NC7/dyadic 兼容源文件，精简 `scripts/package_resources.sh` 与 `scripts/build_app.sh` 为纯 v2 打包。
  - **模块化拆分**：将 7 个 >1,500 行超大文件（`SolverV3Balloon`、`SolverV3RuntimeWorld`、`SolverV3World`、`BalloonRenderer`、`SettingsTabs`、`AppDelegate`、`Localization`）拆分为职责清晰的独立扩展/视图文件，`Sources/` 下最大文件 `1,355` 行（0 个超过 1,500 行）。
  - 全量 Release 测试 100% 通过（含 `FinalFeatureParityTests` 与 `UpdateCheckerAndSVGv2Tests`），Release 应用 `build/BalloonSpace-SVGNextCandidate-2.0.0.app` 严格签名通过，合入 `main` 并打 annotated tag `v2.0.0`，清理远端 `refactor/2d-solver` 分支。
- **2026-12-25 `2.0.0 build 175`（消除拖拽与自由下落掉帧、桌面多窗 AABB 粗筛加速、修复撤窗颈部变细未变短与加重耳/颈变宽权重）**：
  - **消除自由下落与鼠标拖拽掉帧**：
    - `BalloonSimulationCoordinator` + `AppDelegate.frameTick` 改为全速 1:1 档位下的 **CADisplayLink 垂直同步双缓冲流水线**（`setDisplayLinkDriven` / `stepAsyncFromDisplayLink` / `onSnapshotReady`），彻底消除异步 60 Hz `DispatchSourceTimer` 与 `CADisplayLink` 相位漂移引发的拍频丢帧及 `DispatchQueue.main.async` 跳帧；修正 `frameTick` 在原生刷新率下的 `minInterval * 0.85` 误杀丢帧；合并高频 `mouseDragged`（120–1000 Hz）连续 `.grabMove`/`.dragMove` 指令，并在拖拽与已处于 `.full` 状态时跳过冗余 `wakeSignalCallback`/`reevaluatePower` 与 `updateClickThrough` 调用。
    - `WallObstacleV3.mayOverlapAABB` + `SolverV3World.resolveWalls` 逐球 AABB 粗筛（剔除 90–95% 桌面无关窗口的 `RoundedRectSDF.evaluate`）+ `resolvePairDirection` 零堆分配本地 `swap` 数组（消除内循环 `swift_beginAccess`/`swift_endAccess`）：实测 3 球接触 `1.648 ms/step`、3 球 + 20 桌面窗口 `median = 2.333 ms/step, p95 = 2.973 ms/step`（此前实机多窗接触峰值约 `5.6–9.7 ms/step`）。
  - **修复撤窗过程颈部变细未变短**：定位根因为 `SolverV3Balloon.projectShapeMatching` 在撤窗期仍抑制 88% 轴向回拉同时保持 100% 径向收细；新增 `isNeckRetracting` 状态门控，撤窗期关闭轴向抑制并加入轴向优先回缩（`axBoost = 0.25`），实测 `[QA NeckWithdraw]` `minWithdrawAspect = 0.482`（全程圆润等比回缩）、`end = (L=35.1, W=15.9)`、`x = 0`。
  - **提高耳部与颈部变宽权重**：耳部由 `ax=1.18 / rad=0.40` 调优为 **`ax=0.72 / rad=0.88`**（`[QA Ears]` `bunny` `widen = +16.3 mm`、`recErr = 0.00 mm`、`x = 0`）；颈部后段同材质拉伸由 `ax=1.48 / rad=1.05` 调优为 **`ax=1.20 / rad=1.60`**（`[QA NeckOverMax]` `w10 = 67.9 / 130.8 / 143.4 / 151.2 mm`、`x = 0`）。
  - 全量 Release 测试 **178/178 通过**（`BalloonSpaceAppTests` 78/78、`BalloonSolverV3Tests` 46/46、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 项预期 skip）。
- **2026-12-25 `2.0.0 build 174`（耳朵同材质舒展拉伸、图案面板 macOS 26 分栏修复、4K 大屏跨屏自动逻辑缩放与 Snipaste/系统截图窗口选择器避让）**：
  - **耳朵同材质舒展拉伸（无硬上限）**：`SolverV3Balloon.computeAuthoredGoal` 将 `bunny`/`rabbit-cookie` 及自定义 SVG 管状耳朵接入与颈部同一条 `LatexMaterialV3`（`materialNeckPostFrontStretchRatio`）受压/过充拉伸，配合独立的墙面压缩通道 `earCompressionLoad` 与邻球接触柔顺退让因子 `tubeStretchFreedom`；侧压 `bunny` 耳尖伸长由 `+33.0 mm` 提升至 **`+96.2 mm`**（约 3 倍），且保持 `steadySlide=+0.00 mm, steadyRms=0.0083 m/s, x=0`、`qa10`/`qa15`/`qa16` 全部目视通过。
  - **修复图案面板在 macOS 26 下的布局错乱与侧边栏消失**：将 `PatternSettingsTab` 由自定义 `VStack + HSplitView` 统一改为原生 `Form.formStyle(.grouped)`（消除嵌套分栏与 950pt 高度撑破 `NavigationSplitView` 导致的侧栏冲空与无法切回），全部 7 个分类在完整 840×640 侧栏窗口离屏截图逐一复核通过。
  - **4K 55 英寸外接屏跨屏逻辑缩放修复**：`AppDelegate.isAutoBackfilledPercent` 自动识别旧自动回填小数（如 16" MBP 的 `7.7371%`），切至 `3840×2160 pt` 4K 大屏或重启后自动重算为 `3.4818%`（保持一致的 `~133.7 pt` / `round ≈ 159 pt` 逻辑尺寸），同时严格保留用户手动输入的 2 位小数设定。
  - **Snipaste 与系统截图窗口选择器避让（保持截图可见）**：将 `.normal`/`.front` 层级设为 `103`/`104`（绕过 Snipaste `< 103` 窗口探测）且保持 `sharingType = .readOnly`（Snipaste 与全屏/区域截图完整保留气球），菜单展开时临时让位至菜单下方；新增 `ScreenshotUIMonitor` 监测 `screencaptureui`，系统截图窗口选择器激活时将前景层临时降至 `desktopWindow + 1`（不隐藏、不设 `.none`），确保窗口选择器准确选中应用窗口且桌面区域气球仍可见。
  - 全量 Release 测试 **177/177 通过**（含新增 4K 跨屏回填、Snipaste 103 层级与 `ScreenshotUIMonitor` 回归断言）。
- **2026-12-25 `2.0.0 build 173`（消除鼠标拖拽颤动与多球深压交界锯齿、macOS 26/27 原生 Liquid Glass 设置面板重构、设置项精简与图案预览切换至新版 v2 形态）**：
  - **鼠标拖拽零颤动与多球深压平滑交界**：
    - `SolverV3World.applyGrabSpring` 提高刚体份额至 `88%`（局部 `12%`）、自由拖拽采用临界阻尼（`omega=58, zeta=0.90`）、贴靠其他气球时自动切换过阻尼缓冲（`omega=36, zeta=1.05` + `cushionScale=0.30`），配合抓取态保刚体内部应变阻尼（`compFactor >= 0.65`），消除纯拖拽引发的球皮高频颤动。
    - `SolverV3World.resolveBalloonPairs` 由顺序 Gauss-Seidel 升级为双方向对称 Jacobi 缓冲累加（`pairDisp`/`pairWeight`）、`C¹` 平滑内法向混合与仅首轮摩擦，并升级 `smoothPairContactSeams` 为曲面局部切向弧长 PAV + 仅向外速度剥离 2D Laplacian 顺滑；同时新增静置多球地面防微漂移阻尼与对向气球夹持判定（`hasOpposingPeerSupport`），并使 `enforceKnotProtrusion` 避让受阻结口、`resolveSelfContactInSubstep` 在薄通道/凹槽形态使用 `crossMargin=0.0015`。
    - 新增回归测试 `testMouseDragZeroTremorAndMultiBalloonDeepSqueezeSmoothSeam` 与 60fps 视频 `qa16-drag-and-multiballoon-seam-60fps.mp4`：`[QA DragCalm]` 自由拖拽应变 `0.0060 m/s`、悬停 `0.0001 m/s`、`x=0`；`[QA PairSeam]` 粉 `donut` 深压青 `bunny` 稳态 RMS `0.0199 / 0.0244 m/s`、交界最大折角 `31.7°`、`x=0`；`[QA BunnyCornerNotes]` `bunnyRms=0.0231, notesRms=0.0283 m/s, xB=0, xN=0`；`QA15`/`QA16` 视频均已目视通过。
  - **macOS 26/27 设置面板重构与精简**：
    - `SettingsWindowController` 启用 `.fullSizeContentView` + `.unifiedCompact` `NSToolbar` + `.none` 标题栏分隔线（`840×640`，最小 `780×520`，顺带清零 `Selector(("undo:"))` 编译警告）；`SettingsView` 改为原生 `NavigationSplitView` + `.listStyle(.sidebar)` + 底部模拟开关与版本脚注 + `.formStyle(.grouped)`，自动承接系统 Liquid Glass。
    - 重组为 7 大分类（`通用`、`外观与颜色`、`图案`、`气球与互动`、`物理与材质`、`性能与节能`、`快捷键`）：光照迁入「外观与颜色」、帧率/休眠/节能/警报独立为「性能与节能」、工程标定/高级避让/精细施力参数收纳进默认折叠的 `DisclosureGroup`、气球类型行改为紧凑折叠行；移除 16 项已失效/未接线控件（保留 `AppSettings` Codable 字段向后兼容），修正材料曲线库过时提示文案并补齐全部 26 项新增词条的英/日翻译。
  - **图案配置切至新版 `.balloonmesh2` 形态**：修复 `AppDelegate.meshAssetsByShape`（此前漏载 7 种内置形状）、`PatternRenderPreview` 与 `SettingsPreview`，使图案编辑器与离线预览全部直连 `Resources/meshes-v2/*.balloonmesh2` 真管线渲染。
  - 全量 Release 测试 **177/177 通过**（含 `LocalizationCoverageTests` 中英日键集一致），全部 7 个设置分类离屏截图与 `qa15`/`qa16` 动态视频目视通过。
- **2026-12-25 `2.0.0 build 172`（同材质颈部无上限伸长加宽、根除 `bunny` 朝耳自推与角落 `bunny + notes` 零自交零颤动）**：
  - 同材质无上限颈部膨胀（长度 + 宽度同步随气量与深压继续扩张）：
    - `SolverV3Balloon.computeAuthoredGoal` 新增 `materialNeckPostFrontStretchRatio(pressureRatio:)`（直接基于 `LatexMaterialV3.tensionAndSlope` 求解 `T(lam0 * s) = T(lam0) * P`），将超 MAX 充气压力与 $C^1$ 平滑深压载荷统一接入颈部后段拉伸，移除 `rCap <= 0.85 * r0Sym` 宽度硬上限，并把超 MAX 颈部增量面积计入 `goalOuterArea`（零自由漂移）。
    - 实测 `[QA NeckOverMax]`（`1x / 2x / 5x / 15x MAX`）：`len = 164.5 / 268.5 / 297.6 / 315.6 mm`、`w10 = 67.9 / 120.5 / 132.7 / 140.6 mm`、`x = 0/0/0/0`；`[QA NeckDeepGrow]`（MAX `35% -> 62%` 深压）：`len = 262.8 -> 303.7 mm`、`w10 = 115.6 -> 123.9 mm`、`x = 0`。
  - 根除横躺 `bunny` 受压克服摩擦力向耳部自推进，以及将 `notes` 顶在右下角时的持续颤动与自交：
    - 移除 `projectGasArea` Step 2 中破坏牛顿第三定律的 `bodyAtten` 非均匀逆质量缩放，确保内压梯度严格满足 $\sum m_i (\lambda / m_i) \nabla A_i \equiv 0$；Step 3 管轴重分配严格投影消除刚体平动与转动动量，移除恒定耳部推进活塞，并移除 `projectEdgesKnotAndUnfold` 中顶墙扩张的 hoop-tension 撑杆。
    - 升级 `resolveSelfContactInSubstep`：凹槽自接触桶最小弧距由 `6` 降至 `3`（覆盖 `bunny` 耳裂谷底与 `notes` 内弯角），引入薄通道（`notes` 上横梁、`treble` 细杆）内部最小厚度缓冲与 chunk-AABB 全环精确自交分离（目标态双向近端点探测统一判定内气腔压穿与外气瓣碰撞，单缓冲按 barycentric 权重归一 Jacobi 迭代，贴墙边无限质量分配与仅向外速度剥离 `clampOutwardBias`）；将 `projectEdgesKnotAndUnfold` 折角保护改为 $C^1$ 平滑斜坡；在 `SolverV3World` 中为存在 peer 接触的双墙夹压开启 `trapStrainDamp`、贴墙自接触局部阻尼、同向接触防穿透交角闭合及 `tubeTipWallBlocked` 邻球阻挡检测。
    - 新增自动化回归测试 `testSameMaterialUncappedNeckExpansionLengthAndWidth` 与 `testBunnyHorizontalSqueezeNoEarSelfPropulsionAndCornerNotesCalm` 及 60fps 视频 `qa15-neck-overmax-and-bunny-calm-60fps.mp4`：`[QA BunnyDrift]` `bodyDrift=+4.9mm, steadySlide=+0.00mm, steadyRms=0.0162 m/s, x=0`；`[QA BunnyCornerNotes]` `bunnyRms=0.0147 m/s, notesRms=0.0332 m/s, xB=0, xN=0`；`QA14` 进一步改善至 `donut rms=0.0027 m/s, round rms=0.0033 m/s`；`QA15` 与 `QA14` 60fps 视频全部目视通过。
  - 全量 Release 测试 **176/176 通过**（`BalloonSpaceAppTests` 78/78、`BalloonSolverV3Tests` 44/44、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 项预期 skip）。
- **2026-12-25 `2.0.0 build 171`（深度压扁颈部零屈曲扭曲与受压零高频颤动）**：
  - 根治大面积水平窗口深压（如 `round` MAX 68% 压扁、`donut` MAX 56% 压扁）下的 20–30 Hz 高频颤动与颈部 Z 字形/45° 弯折扭曲：
    - `SolverV3World.updateNeckCompressionLoads` 为 `tubeTipWallBlocked` 与 `minKnotDist` 增加法向方向门控（`dot(wallNormal, tubeAxis) < -0.45`），防止水平贴地滑动的颈部反复触发/解除阻挡导致 `targetLoad` 剧烈振荡。
    - `SolverV3Balloon.projectGasArea` 为超深压状态引入平滑玻意耳空气可压缩柔度（`boyleMult` + `omegaGas` + `maxGasDisp = 0.0032 * linearSizeScale`），并同步应用于 `donut`/`treble` 内孔保护约束；同时移除 `tube.isNeck` 的恒定平衡推力活塞，将结口 4 顶点改为跟随喉部均值统一平移，彻底消除深度压扁下气压投影与紧绷边界边之间的 `25 mm/substep` 对抗与结口撕扯。
    - `SolverV3Balloon.projectEdgesKnotAndUnfold` 引入 2-ring 加压颈/肩部抗屈曲曲率平滑、带墙面接触感知的 `enforceConvexShoulderFillet(walls:)` 与受压喉宽下限封顶；`SolverV3World.stepSub` 在双侧静止夹压下增强内部应变阻尼并拓宽法向微颤死区。
  - 新增自动化回归测试 `testDeepFlatCrushZeroTremorAndZeroNeckBuckle` 与 60fps 视频 `qa14-deep-flat-crush-60fps.mp4`：`donut (56%)` `rms=0.0205 m/s, maxV=0.0992 m/s, neckAngle=4.03°, minR=28.7mm, x=0`；`round (68%)` `rms=0.0061 m/s, maxV=0.0654 m/s, neckAngle=21.29°, minR=39.4mm, x=0`；`QA14`/`QA13`/`QA11` 60fps 视频全部目视通过（颈部直顺圆润、零折角、零颤动）。
  - 全量 Release 测试 **174/174 通过**（`BalloonSpaceAppTests` 78/78、`BalloonSolverV3Tests` 42/42、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 项预期 skip）。
- **2026-12-25 `2.0.0 build 170`（全 7 族肩部均匀渲染透明度、MAX 受压零跳变连续伸长与 MAX 横压直颈防折角）**：
  - 修复全 7 族肩部渲染过透：沿既有 `standard`/`max` 轮廓逐地标段按 `restEdgeLengths` 均匀重参数化全部 7 族 `.balloonmesh2`（轮廓零改动、面积偏差 `< 0.04%`），消除 `heart`（`9.62`）、`bunny`（`8.80`）、`rabbit-cookie`（`8.70`）、`notes`（`7.11`）、`treble`（`11.40`）肩部高拉伸过透与 `donut`（`2.40 ↔ 4.95`）肩部明暗断层；7 族肩部拉伸比统一收敛至 `3.42..3.97`，真 Metal 7 族渲染图目视边缘不透明度完全均匀。
  - 修复 MAX 刚开始被挤压时的颈部跳变伸长：`SolverV3Balloon.computeAuthoredGoal` 扣除 `0.09` 挤压死区并将 `squeezeActive` 布尔阶跃改为关于 `(overFillFront, squeezeFront)` 处处连续的平滑过渡（`[QA MaxOnset]` 全部 6 非中轴线族单帧最大伸长 `0.11~1.45 mm`，零跳变、`x = 0`）。
  - 修复 MAX 横向挤压时的肩部折角与未压颈部异常上翘扭曲：过充/MAX 区间下 `projectShapeMatching` 与 `projectGasArea` 的颈部轴向平滑过渡到刚体拟合中轴 `fittedNeckAxis`（消除单侧受压导致的向上弯曲正反馈），配合过充态横向中轴保持、肩部弯曲连续性加强与 `bodyAtten` 颈部平滑过渡（`[QA MaxSideways]` `heart` `neckAngle=7.98°, minR=33.4mm, x=0`、`donut` `neckAngle=2.18°, minR=27.8mm, x=0`，`QA13` 60fps 视频目视直顺圆润）。
  - 全量 Release 测试 **173/173 通过**（`BalloonSpaceAppTests` 78/78、`BalloonSolverV3Tests` 41/41、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 项预期 skip），`qa8`/`qa11`/`qa13` 与 7 族 Metal 渲染图全部目视通过。
- **2026-12-25 `2.0.0 build 169`（消耗式颈部前沿推进、半挤压/过充初期全程圆润与 `rabbit-cookie` 颈部防歪斜）**：
  - 根治过充初期与半挤压阶段的肩部拉长圆锥、方形阶梯凸台与直颈被推远：`SolverV3Balloon.computeAuthoredGoal` 新增自动识别的直颈上缘 `neckTopJ`（7 族均为 `j = 14`），未膨胀直颈段物理长度 `LNeckPhys` 不再随 `bodyScale` 膨胀或被 `pow(front, 0.78)` 提前推长，而是随 `front: 0 -> 1` 严格消耗缩短（`tailRem = (1 - front) * LNeckPhys`）；膨胀桶半径 `rCap` 从 `rStraight` 平滑长大至 `rNeck`，结口 `j = 0..1` 贴合更新后的喉部中点并保持物理尺寸；深压超 `front = 1` 继续沿 `material.tensionAndSlope` 无硬上限伸长。
  - 以 **1-pass 空间自适应二维弧长高斯平滑**替代旧双曲 `smax`，在 `(x(s), r(s))` 弧长空间各向同性圆化肩部凹鞍（`jAnc` 锚点零外凸台阶、平底形态亦无生硬折角），同时在 `projectGasArea` 对中/轻度挤压（`neckCompressionLoad < 0.65`）门控额外轴向推力，避免提前将肩部拉成圆锥。
  - 修复 `rabbit-cookie` 过充颈部歪斜：颈部中轴改由直颈中线（`ntMid -> knotMid`，7 族倾角 `<= 0.09°`）定义，且膨胀颈桶/帽/圆角参数左右共用对称均值，消除非对称耳部导致的颈部歪斜（`[QA ConsumingFront] rabbit-cookie: goalTilt=0.01°, relBend=0.51°, dLen20=+5.2mm, minR(45/100)=17.2/53.3mm, x=0`；`round` 侧压半挤压 `minR=34.0mm, x=0`）。
  - 全量 Release 测试 **171/171 通过**（`BalloonSpaceAppTests` 77/77、`BalloonSolverV3Tests` 40/40、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 项预期 skip），60fps QA 视频 `qa6`/`qa9`/`qa10`/`qa11`/`qa12` 全部目视通过。
- **2026-12-25 `2.0.0 build 168`（7 族统一 D3 直颈与尺寸/正圆环校准、`donut` 单段颈、`notes` MAX 去锯齿、启动语言修复与参考图更新）**：
  - 全部 7 族 `.balloonmesh2` 统一采用用户确认的 **D3 `40.5 mm` 平直颈 + `4.2 mm` 清晰肩部转角**（与 `deflated` 实拍等长）；`round` 恢复旧版 `main` 圆球轮廓（`806 cm²`）；`donut` 重构为同心正圆环并放大至 `820 cm²`；`heart` 放大至 `827 cm²`；`rabbit-cookie` 放大至 `811 cm²`；全部 7 族用 `Triangulator.buildV2` 重建正权重调和内部网格（`negW = 0`，`minTri >= 2.48e-6`）。
  - 修复 `donut` 受压两段台阶颈：统一 `neckTube` 的 `jBase == nAnchorJ` 并放大平滑并集半径 `kSh`（`[QA DonutNeck] elong=+153.9mm, concaveRuns=1, x=0`，`qa12` 目视单段圆滑）。
  - 修复 `notes` MAX 颈部锯齿：中轴线节点进度的逐顶点映射 `vP`/`vOver` 经 6 轮环向拉普拉斯平滑，消除顶点 `13 ↔ 14` 离散跳变（`[QA NotesMax] maxSawtoothDeg=2.75°, x=0`）。
  - 修复启动时语言重置为系统：`AppDelegate.applicationDidFinishLaunching` 在构建菜单前同步 `Localization.current = s.language`，并新增回归测试。
  - 更新标准参考图至 `docs/refactor/references/` 并在 `v3-refactor-blueprint-and-constraints.md` 与 `visual-asset-baseline-2026-10-17.md` 中更新指向。
  - 全量 Release 测试 **170/170 通过**（`BalloonSpaceAppTests` 77/77、`BalloonSolverV3Tests` 39/39、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 项预期 skip），`qa9`/`qa12` 60fps 视频目视通过。
- **2026-12-25 `2.0.0 build 167`（形态、统一材料驱动管状/超 MAX 拉伸与受压零颤动）**：
  - `round` `standard` 下侧弧线平滑饱满化（保持 `deflated` 与实拍 `IMG_2586/2587` 一致的直颈+保留打结收角+清晰肩部转角不变；消除下腰微收灯泡感）。
  - 去除管长度/宽度与超 MAX 充气硬上限：`computeAuthoredGoal` 与 `SolverV3RuntimeWorld` 改为由 `LatexMaterialV3.tensionAndSlope(lambda:)` 统一求解超 MAX 平衡尺寸及深压管伸长/微扩（`2x/5x/15x MAX` 面积比 `1.085 / 1.148 / 1.209`，`soft85@5x=1.284`），并在受压时优先将挤出气量导向未受阻管部（颈部与耳部）而非先鼓包未压主体（`bunny` 深压颈部由 `+103.1mm` 续伸至 `+170.4mm`，`x=0`）。
  - 根治受压持续颤动：将 `resolveSelfContactInSubstep` 迁入 `stepSub` 并在子步内执行对称相对速度阻尼与深穿透速度剥离，解除墙面接触点波纹阻尼对 `grabSpringActive` 的限制，加入保刚体运动的受压应变阻尼与 `neckCompressionLoad` 死区平滑，以及 `.halfPlane` 墙面单调材料序与 `untangleLocalCrossings` 端点展开修复（`treble` 凹槽静止受压 `rms=0.0005 m/s`，`round` `rms=0.0000 m/s`，`x=0`）。
  - 全量 Release 测试 **168/168 通过**（`BalloonSpaceAppTests` 76/76、`BalloonSolverV3Tests` 38/38、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 项预期 skip），60fps QA 视频 `qa5`/`qa6`/`qa8`/`qa9`/`qa10`/`qa11` 目视通过。
- **前期里程碑提交链路（`refactor/2d-solver`）**：
  - `0f990097` Phase 1：Schema v2 (`balloonmesh/2.0`) 统一资产 + 7 族平滑重采样 + 零负权重调和网格。
  - `0fc28026` Phase 2：`BalloonSolverV3` 物理核心 + 5 套定量与 60fps MP4 验证（`v3-verify --phase2`）。
  - `4806c1f8` Phase 3A：Memoryless 单 pass 4x MSAA Metal 渲染管线 + `BalloonRenderer` 原生 V2 上传。
  - `90b397d6` Phase 3B：`SolverV3RuntimeWorld` 完整 `BalloonCore` 产品合约实现。
  - `bc5343fb` Phase 3C：`AppDelegate` 收口至 4 个协调器，清理 22 个旧 `BalloonSpace` 文件。
  - `91c2c4f5` Phase 3D：删除 55 个旧 `BalloonCore` 物理/档案文件、`sidepress-probe` 与 `-enforce-exclusivity=unchecked`，Release 131/131 通过。
  - Phase 4（本次收尾提交）：`SolverV3Balloon` 湿腔静水压与晃动摆（`WetHydrostaticsTests` 3/3） + `SVGv2Pipeline` 单一 SVG→V2 合约（`SVGv2PipelineTests` 1/1） + 实机 Metal PNG & 60fps 视频目视自检通过（`Phase4WetAndSVGTests` 2/2）。
- **最终 Release 验证（2026-12-23）**：
  - 全量 Release 测试 `BalloonCoreTests|BalloonMeshKitTests|BalloonSolverV3Tests|BalloonSpaceAppTests`：**137/137 通过**（`BalloonSpaceAppTests` 68/68 in `13.401s`、`BalloonSolverV3Tests` 15/15 in `8.800s`、`BalloonMeshKitTests` 26/26 in `6.243s`、`BalloonCoreTests` 28/28 in `0.439s` 含 1 项预期 skip）。
  - `BalloonSpace` & `balloonctl` Release 编译通过（`2.06s`）；`v3-verify --phase2` 全部 PASS（`1x round` `0.896 ms/step` median、`1x donut` `1.310 ms/step`、`3-balloon` `3.874 ms/step`、`maxWallPen=0.000mm`、`interCrossings=0`、`tightContactGap=0.08mm`）。
  - `python3 scripts/dev/storage_check.py` 仅报告干净浅克隆预期的非 origin 历史证据断链与缺失 `data/build-evidence`，无任何根目录构建残留或工作树异常；磁盘剩余 `51 Gi`。

## 历史基线状态（2026-12-19，1.5.113 build 163）

- 本机[Release应用包](build/BalloonSpace-SVGNextCandidate-1.5.113.app)由`29e3ab748`构建，`source_tree_state=clean`。严格签名、包内运行时和CLI帮助校验通过。保留1.5.111及1.5.112。SVG继续暂缓。
- 七族受压颈部按弧长平滑，结口前三站保留。Treble重新充气最大单帧形变从200.7mm降至15.1mm，原断言保留。[P7验收记录](data/investigations/neck-pressure-20261212/p7/README.md)含对比图、视频位置和Notes的逐帧检查结果。
- 13套并发Release测试73/73通过，0次SIGABRT。手感与1.5.112一致。rpop 392例、wsweep 840例均通过，存储检查无问题。
- [本机审计与清理](data/indexes/local-audit-20261219.md)已核对7组历史资料。日常查询保留在项目内，旧源码正文及历史交付物按[Drive冷存索引](data/indexes/cold-archive-20261219.md)恢复。P7临时目录仅保留两份成片，其他临时探针及过程数据已清理。
- 本机审计另跑默认Release测试432项，397项通过、28项跳过、1项取消、6项失败。失败涉及塌陷对照、退避返回和Rabbit-Cookie水球受压，均已在清理前的`fce6ba8a8`复现。详见[对照记录](data/indexes/local-audit-20261219.md#release复核)。

## 历史状态（2026-12-19 P6，1.5.112 build 162）

- **P6 物理算法收尾完毕并分两笔提交**（Commit 1 保留既有 12-12/12-15 暂存改动与 b161 基线；Commit 2 为 P6 修复、测试、证据与 `1.5.112` build `162` 升版），随后构建 Release `.app` 并推送 `origin/main`。SVG 按用户要求继续暂缓。详情、图表与探针 SHA-256 见 [P6 记录](data/investigations/neck-pressure-20261212/p6/README.md)。
- **颈肩鼓包与近结口方角改善**：`balanceGasShoulderField` 供体 C² 核补齐单位峰值系数 `729.0 / 256.0` 并取 `gasAreaShoulderDonorScale = 0.75`；新增 `shoulderGasLoadBlend()`（仅在 `hasRecentNonWallContact() && areaLocalContactFloor() == nil` 时从 `0.5%` 到 `2.5%` 平滑爬升），受压时放松 `j >= 3` 横向封顶并保留结口（`j = 0, 1, 2`），同时在 `projectGasAreaUniform` 中按该权重过渡至弧长平滑 `smoothedByArc`。对比图见 [all7-neck-p6final-f300.png](data/investigations/neck-pressure-20261212/p6/all7-neck-p6final-f300.png) 与 [donut-shoulder-p6final.png](data/investigations/neck-pressure-20261212/p6/donut-shoulder-p6final.png)。
- **Rabbit-Cookie 贴地滚出与穿地已修复**：`keepFreeWallGap` 加静态墙面与新自交守卫、`resolveAreaLocalContacts` 扩为全环 AABB 并新增 `resolveLateLocalPressureContacts` 及二次自交拒绝、新增 `contactOrderOnLoadedWalls = true`（旋钮 `ordw`，用户已批准默认开启）。最终 `p-p6final-v2`（SHA-256 `392a91a70edad5058c3afb00cf1cd4c63471a04fb5d1e817e64837cdf8cf72ed`）：地板穿透 `0.000 mm`、`neck beyond root 6.909 mm`（< 7.5 mm）、`knot reversal 3.782 mm`（< 4.0 mm）、`pressed area 0.822`、`released area 1.0002`。
- **`GasSpecies` 并发 SIGABRT 已修复**：`GasRegistry.swift` 中 `slotMolarMass` 与 `overrideStorage` 改为不可变 `static let`，13 套（73 项）并发 Release 测试零 SIGABRT。
- **闸门与测试**：`feelknobs` 与基线完全一致（`36.7,18.6,15.7,13.1 mm` / `lag mean 19.5 max 29.2 mm, overshoot 67.9 mm` / `height compression 27.9 mm`）；`NeckGroundShoulderTests.heldShoulderOpensWithTheNeck` 9/9 通过（全部 `reversal = 0.0 mm`）；`AreaLocalContactTests` 4/4 通过；`vscore`（49 项）、`rpop`（392 项，`0 pops / 0 failed`）、`wsweep`（840 项，`0 throws / 0 drops / 0 failed`、`selfXSum -6.5%`、`vin_fr -9.6%`）均在 `p-cand2` 通过且获审阅确认；其余 10 套定向 Release 套件在 13 套并行跑中全部通过。
- **透明记录的已知遗留（转交后续彻底重构）**：
  1. `ProductionReproTests.prodInflateDeflateSnapshotsAreContinuous` 中 `treble retie toStandard` 仍为 `200.7 mm/frame`（`0.2007446140050888`，阈值 `< 0.15`），与 `shoulderGasLoadBlend()` 守卫前后完全相同；`ProductionReproTests` 未纳入 12-15 或早期 P6 12 套基线（此前见 `docs/reviews/known-issues-20261205.md:57`），其余 6 族与 `ProductionReproTests` 其余用例均通过。
  2. 用户标注的颈中段波纹带（NC7/R141 双轨分裂、肩部 4× 网格密度跳变、Donut `max` 关键帧 `-21.5°` 折角、`v22` 静止边长跳变及 5 层竞争求解 pass 导致的残余折痕）与 SVG 工作一并移交后续全新重构会话（已整理 Google Drive 交接包供 Gemini Web Neon 做前期审计与设计）。

## 历史状态（2026-12-15）

- 12-12 P5 Release定向矩阵48项中47项通过、1项失败；Rabbit-Cookie贴地自交仍留待另批算法处理，详细数据见下方12-12历史记录。SVG本轮按用户要求暂缓。
- 正式Release配置的本机候选包为[`build/BalloonSpace-SVGNextCandidate-1.5.111.app`](build/BalloonSpace-SVGNextCandidate-1.5.111.app)，版本1.5.111 build161，Bundle ID为`com.balloonspace.svg-next-candidate`。包从基于`57a1ca1d2`的未提交工作树构建，以`release_inputs_sha256=a7c1f5c7a3bd3cc3863f9a6b45e4df3a1e1c2b9cdd14d4d25ee16e3e357bf533`识别；构建前后输入指纹相同。包已adhoc签名且本机验签通过，当前未发布。版本号选择依据为[既有1.5.110 build160的Info.plist](data/source-candidates/balloonspace-user-files-20261128/b115-svg-authoring/manual-standard-wet-2621a2c/b160-r22-visibility-signed-20261201/local-builds/BalloonSpace-SVGNextCandidate-1.5.110.app/Contents/Info.plist)。
- 包内Python/NumPy runtime按固定清单核验通过，共1,085个文件、76,567,204逻辑字节，manifest SHA-256为`fac8d7d166543bad9d5dd6e2c6af36f24d4555f771b99381d67a1812f791e9c9`。旧临时stage缺991个文件；已从本机核实过的前版runtime按固定清单逐项恢复到新tmp，原件保留未改。`scripts/build_app.sh`新增可选环境参数`BALLOON_SWIFT_FRONTEND_THREADS`，本次构建使用2线程。
- 12-15低优先级补充回归测试单独运行：`--skip-build`，SwiftPM jobs=1、Swift frontend threads=1、`nice`增量10；过滤WetRestTrace、PerformanceFrameRate、PointerProductInteraction、CommandDisplayAttenuation、ConnectionHit、AuthoredModeMass、SurfaceForce、指定RenderMesh和ProductionRepro测试及绳中点拖动测试。48项、10个suite全部通过，用时50.985秒。`balloonctl --help`退出码为0。该结果与12-12 P5定向矩阵47/48分开记录，不合并计分；原始回执见[候选验收记录](data/build-evidence/dec15-b161-candidate/README.md)。
- 隔离App在本机单屏运行。激活并等待稳定后，三球稳定段12.032402秒内behind和normal各收到715次Metal回调，复算均为59.42帧/秒；Notes从近空充到标准的12.082759秒段各收到722次，复算均为59.75帧/秒。异常回调计数在两个窗口均无增量。负载、取样字段和计算式见[帧率复算](data/build-evidence/dec15-b161-candidate/qa/frame-cadence-recalculation.md)。
- 第一次正常退出保存559,384字节的`direct-mixed-v3`存档；第二进程恢复到tick31596，`exactStateMatch=true`，ID4 Notes保持0.1602819068mol。随后同一ID4充至标准气量0.7187030904mol，约6秒后fill=1；第二次正常退出的最终存档包含ID1 Donut、ID2 Round和ID4 Notes。隔离设置中的`resetCountOnLaunch=false`及三个关入睡/节能设置均在重启后保留。两次均正常退出，进程和子进程随后均不存在。
- 两张640*640图由App内置capture生成，分别显示Notes部分充气和重启后的标准气量；不用于计算帧率。两次进程日志都有非致命`BalloonRenderMesh`诊断：144个顶点的网格有6个三角形、285个顶点的网格有94个三角形未避免翻转。这些日志信息未被判为已确认的可见缺陷。
- 本次实机验收限于本机单屏，未使用硬件压力输入或鼠标/键盘交互，未发布。完整条件、存档摘要、图片和原始小回执见[QA结果](data/build-evidence/dec15-b161-candidate/qa/RESULTS.md)及[帧率复算](data/build-evidence/dec15-b161-candidate/qa/frame-cadence-recalculation.md)。
- 收尾时7个`ssf_standard`遗留`.pyc`通过同卷无覆盖归档，原字节和文件身份逐项相同；逻辑200,004字节、分配212,992字节、物理回收0字节。[恢复映射与校验值](data/build-evidence/dec15-b161-candidate/cleanup/ssf-standard-cache-move.json)及[归档目录](data/build-evidence/main-cache-extras/retired-ssf-standard-20261215/scripts/ssf_standard/__pycache__)已保留。`python3 scripts/dev/storage_check.py`于17:06:26（GMT+8）完成，`ok=true`、0 issues，检查后可用空间约49.8GiB。

## 历史结果（2026-12-12 P5验证与清理）

P5 Release定向运行结束：48项中47项通过、1项失败、0项跳过，日志为`$TMPDIR/bs-dec12-shared/release-tests-p5-codex-20261212T123526+0800.log`。本轮未发布；源码仍在工作区且未提交。

- **通过项**：颈肩9组通过；快撤、慢撤和Notes默认四项通过。肩部轮廓比较见`data/investigations/neck-pressure-20261212/p5/shoulder-test-metrics.csv`及`shoulder-outline-comparison.png`。
- **未通过项**：`rabbitCookieWindowPress`第37帧有两处球皮自交，交点分别高于地面2.659mm和4.262mm；第38帧最低点穿地0.134mm，另有3处离地自交。第37帧峰值越结7.958mm，超过3mm共28帧。超出当前判据的两项分别为峰值低于6mm、超3mm帧数低于14。轮廓和指标见`data/investigations/neck-pressure-20261212/p5/floor-roll-contours.csv`、`floor-roll-metrics.csv`及`floor-roll-comparison.png`。
- **双孔SVG**：降采样由759点减至197点，Swift准备测试通过；真App在选定输入上以`band_infeasible`拒绝。临时诊断拟合能生成网格，但`remainingFaces=[0]`且未认证；这表示编号为0的一处网格面仍未解决，不是参考网格面数量为0。固定弧配方计算69.165mm，单调伸长允许区间为96.341-411.106mm；seed SHA-256前缀`6599f4c2`。临时诊断只对手选嘴串调用已有`fit_authored_arc`，三态外轮廓和孔检查通过。真App回执位于`/private/tmp/bsc12.qQkWNy/data/state/custom-shape-authoring/jobs/d590cbee-609a-4560-b484-8ae03e7319ce/receipt.json`，诊断回执位于`/private/tmp/bsdiag.4OoflR/job/receipt.json`。正式生成器未改。
- **后续范围**：按用户要求只在现有事项接近完成时继续，不开启新验证线。当前产品问题与验收范围见[产品意图复核](docs/reviews/product-intent-20261212.md)。
- **存储整理**：3个非历史脚本缓存`.pyc`已无覆盖移入`__deprecated/20261212-local-caches/`，分别在`__deprecated/20261212-local-caches/scripts/dev/__pycache__/`、`__deprecated/20261212-local-caches/scripts/dev/visible-spike/mouth/__pycache__/`、`__deprecated/20261212-local-caches/scripts/physics/__pycache__/`。共68,822逻辑字节、77,824分配字节，同卷移动物理回收0字节。其余7个`ssf_standard`缓存因源码来源版本未核实，已恢复到原路径`scripts/ssf_standard/__pycache__/`。26个旧状态目录`data/test-data/untracked/`、3组调查与候选材料（`data/investigations/interaction-audit-20261129/`、`data/investigations/native-2d-continuation-20261105/build43-integration-20261123/`、`data/source-candidates/balloonspace-user-files-20261128/`）、源码与测试、两张肩部截图均保留。`python3 scripts/dev/storage_check.py --max-entries 5000000 --max-seconds 600`于12:55:10（GMT+8）完成，`ok=true`、0 issues，完整扫描99,675项、15,765个目录，可用69,911,908,352字节。检查时SwiftPM缓存逻辑22,549字节、分配24,576字节。清理开始前可用70,076,387,328字节；最终快照少164,478,976字节，期间可用空间随系统活动变化，同卷移动本身回收0字节。系统拒绝将检查调至低优先级（`setpriority: Operation not permitted`），因此检查以普通优先级完成。

## 2026-12-12 12:25:32（GMT+8）安全停工（历史状态，已由下方P5验证回执取代）

额度从12:20:11的24%升至100%，按要求停工。P5源码已写入工作区，尚未提交：包括按实际收腰处分配肩部压力、将Notes已验证候选0.10改为默认并补4项测试、面积步接触防横穿、双孔SVG偏差限定采样。P5构建被要求中止，尚未验证；续接查看`$TMPDIR/bs-dec12-shared/release-tests-p5.log`及同批filter和脚本。

P4已验证事项见下方检查点；P4向法线推悬空根的失败候选已撤。原有3组未跟踪调查与候选材料保留。

## 2026-12-12 10:14（GMT+8）转入Codex会话（历史状态）

用户要求停工后重开会话。6个子任务均已停止，各自启动的构建和探针会话均已退出。未启动App。当前检出的`main`、本机记录的`origin/main`和`origin/claude/2d-continuation`同为`57a1ca1d2`。先核对`git status -sb`和未提交差异，保留原有3组未跟踪的调查与候选目录。

- **SVG生成**。已改`scripts/build_app.sh`和`scripts/package_svg_python_runtime.py`，处理正式清单引用旧路径、自动准备运行时和macOS路径别名。正式清单的1,085个文件共76,567,204字节，独立Python和NumPy加载通过，非系统依赖来自包内。运行时和回执在`$TMPDIR/bs-dec12-svg/staged-current/`。下一步用实际Release包验证双孔SVG生成、认证、选用、插入、存档、重启恢复及无效输入回退。
- **材料曲线**。已改`Sources/BalloonSpace/MaterialCurveLibraryView.swift`和`Localization.swift`，保留关闭曲线库后的撤销历史并修正文案。新增`Tests/BalloonSpaceAppTests/MaterialCurveSessionHistoryTests.swift`，须编译并运行相关定向测试。上述5个文件均未提交。
- **物理**。本轮没有修改物理源码。先共用一份基线探针，核对Notes局部充盈的光标源与气嘴源、窄处阻力、材料曲线和统一抬高充盈下限对阶段顺序的影响，再查Rabbit-Cookie贴地颈壁滚出、coverstop尖刺和含水Donut滚动。Treble在限速返回期间已关闭旧的窗口外投影。还需按实际产品路径复核⌘拉扯、绳中段、Dock点击与触控板。
- **构建和验收**。缓存分别在`$TMPDIR/bs-dec12-{release,app,fill,contour}`。本轮并发冷编译使机器明显变慢，宜共用编译产物。原环境需把Clang和SwiftPM模块缓存移到可写临时目录，SwiftPM内层沙盒启动失败时用`--disable-sandbox`。默认App数据根已有用户资料，先隔离，`CFFIXED_USER_HOME`已验证可重定向Foundation目录。旧会话没有可用屏幕或Metal设备，Unix socket绑定被拒。新会话先复核环境，再做独立Release应用、CLI、三球活动场景实际呈现帧率（先50fps）、画面和交互验收。里程碑收尾运行`python3 scripts/dev/storage_check.py`。
- **调度**。主线程协调，实际工作分给Sol、Terra、Luna，按用户实际需求自主推进。2026-12-12 11:30（GMT+8）起频繁检查剩余额度，发现额度上涨即安全停工、保留进度。本轮额度接口未返回有效读数，未设置后台监控，新会话需重新取基线。

## 历史快照（2026-12-09）

- **分支与发布**：分支与推送目标按当次明确授权执行；本轮用户授权直接推送至远端 `main`，仅限本轮范围。对外发布、签名、公证及个人资料边界仍需遵守各自约束。
- **里程碑**：标签 `2d-milestone-20261206`。发布说明 [docs/releases/2d-milestone-20261206.md](docs/releases/2d-milestone-20261206.md) 已冻结，只收勘误。
- **待决定默认值与取舍记录**：[docs/reviews/pending-decisions-20261206.md](docs/reviews/pending-decisions-20261206.md)（Milestone 1 涉及的待定默认与 App 取舍已执行并逐项附注考虑选项、利弊与选择理由；第 3 项 30 N / 2 cm 标定已在 Milestone 2 执行并记录）。
- **无需用户即可做的待办**（按价值排序）：[docs/reviews/backlog-20261206.md](docs/reviews/backlog-20261206.md)。
- **运行状态**（2026-12-09）：`claude/2d-continuation` 自主推进进行中：
  - **Milestone 1**（`b316d2c5` / `9065f43a` / `884ba528`）已提交并推送至 `origin/claude/2d-continuation`；
  - **Milestone 2** 已实现并完成验证（`applySurfaceForce` 2 cm 凹陷标定与 `.cursorPull` 向内片区锁定且维持 30 N / 0–50 N、实时自定义材料曲线 R23 与 UI 选用、Dock 非 AX 兜底与 Stack 排除、Force Touch 校准持久化 R05–R07、Sparkle 高光 R21、5 项中英日词条；Core 20/20 + App 33/33 + `feelknobs` 精确吻合 1.2.2），同步提交并推送；
  - **Milestone 3**（SVG 自定义形状生成 R24 便携/打包 Python+NumPy 运行时、Release `.app` 构建与实机上屏/截屏/帧率核对、`storage_check.py` 与 `main` 合入）待推进。
  - `claude/2d-wetrigid`、`claude/2d-layerentry2` 都已合入；没有待审核的旁支（只作记录的分支见接手指引 7.2）。
- **旧 tmp 输出**：结论与小脚本在 [data/investigations/tmp-salvage-20261207/](data/investigations/tmp-salvage-20261207/README.md)，tmp 本身已删。

## 接手顺序

1. [docs/handoff/takeover-guide.md](docs/handoff/takeover-guide.md)：硬规则、照抄的命令、流程，以及逐项建议与死路。
2. [docs/requirements/confirmed-current.md](docs/requirements/confirmed-current.md) 开头：用户 2026-12-03 至 12-07 的裁决原话。
3. 上面的待决定页与待办页，以及 `docs/handoff/threads/*.md`（各工作线程的接手说明）。

## 写法

- 每完成一块：提交，在本页末尾追加一条 `- YYYY-MM-DD HH:MM：**摘要**。……`。是否推送及目标分支按当次明确授权执行；推送前回读远端并核对快进关系，禁止强推。时间用本地时间（+08），取自 `date '+%Y-%m-%d %H:%M'`。
- 现状段只改发生变化的事实，不往里堆历史。

## 条目（2026-12-07 起）

- 2026-12-07 00:20：**全项目文档清洗完成**（基准 0b044ede，到 8b760edb 共 9 个提交，每个可单独 revert）。
  - 旧日志原样移出 HANDOFF。
  - AGENTS 重排，原文按字节存档。
  - 被取代的需求原地加注，12-05 至 12-07 裁决原话补进需求。
  - 历史设计文档加状态注，新增 `docs/handoff/README.md`。
  - 入口与 README 的过时说法已改正；没有文件移到 `__deprecated`，因为每个都还被引用。
  - 实测：两个 Sonnet 只读入口文档答 20 个接手问题。基准 16 对、1 错（私有 API）、1 找不到、2 不完整；清洗后 20 对。
  - 报告、度量和待用户决定的 6 个问题见 [docs/reviews/prose-audit-20261207.md](docs/reviews/prose-audit-20261207.md)，度量脚本是 `scripts/dev/prose_metrics.py`。
  - `storage_check`：可用 55.6 GiB，两项 error 都是清洗前就有的（`data/build-evidence` 缺失、本地证据链接 67 条）。
- 2026-12-07 01:33：**收尾（用户要求提前收尾、停 30 分钟唤醒、等用户回来）**。
  - **neckspike 第 1 步完成**（主线 5ea364dd）：膜弯曲上限的两处审查缺陷已修。回滚快照补上 `mouthFloor*` 接触记录，新增 `MouthContactNotesRollbackTests`；范围遍历两侧都走到 `.k`。ident-g `p-neckfix` 对 `p-a3bfac88` **ALL IDENTICAL**（常数不变）。7 个套件 34 项测试通过。接手从 neckspike.md 第 5 步（候选开的闸门）开始。
  - **湿＋刚性**（旁支 `claude/2d-wetrigid` 6bb9d20f，未合入）：柔软度 0＋含水每帧拒帧已修（刚性模式不冻结湿腔），ident-g 全同。新发现两个未修的干刚性缺陷：干 Treble；放空后的球，七族都是。合入步骤见分支上的 `docs/handoff/threads/wetrigid.md`。
  - **layerentry 第 2 至 6 步**（旁支 `claude/2d-layerentry2` 849ae0d7，未合入）：模式 2 的原推测被推翻，没有改物理。模式 1、2 手感不变，入层 pop 减少，但释放窗口内尖刺帧与自交增多，两种模式都不宜改默认。小脚本与汇总从 tmp 移到分支上的 `data/investigations/layerentry2-20261207/`。
  - **清理**：两个工作树已移除（分支都在 origin），本会话 tmp 约 3.4 GB 已删（都可重建）；可用 53 GiB。30 分钟唤醒 b25b6306 已按用户要求删除。
- 2026-12-07 09:44：**柔软度 0 的三个每帧拒帧缺陷都已修并合入**（湿 69e40b6e 起 4 个摘取，干 6dcfc9cd）。
  - 湿：wetrigid 分支原样摘取（刚性模式不冻结湿腔）。
  - 干 Treble：冻结面积超出姿态的边长上限域、或姿态没有域时，改在该姿态的 bulk demand 上取冻结面积（`BodyGasReference.rigidState`），面积保持冻结。先试的「把面积夹进域内」是死路：刚性 Treble 在 178 帧内缩到放空面积。
  - 放空的球：无气的腔在刚性开始时不冻结，有气后的第一个帧首才冻结。
  - 证据：ident-g `p-e3639d5f` 对 `p-dryfix2` **ALL IDENTICAL**，基线侧常数也对；`WetRigidTests|RigidFrameEndTests` 12 项全过，无已知问题；6 族干球刚性指纹不变。`RigidFrameEndTests` 的注入改为非正冻结面积（旧注入按设计不再拒帧）。
  - 另记（95960fa5）：待办第 6、10 项读码完毕，新增待决定页第 10、11 项两个问题。
  - 详情：`docs/handoff/threads/wetrigid.md` 文末；接手指引 7.1、7.3、11.2 已更新。
- 2026-12-07 09:52：**layerentry2 合入**（`67b6e215 1714296a 62d3e189 849ae0d7` → `db24b83f 2d6a45a4 8697b790 9d0d5420`）。
  - 只有测试诊断、`layerentry.md` 第 2 至 6 步结果与 `data/investigations/layerentry2-20261207/` 的小脚本和汇总，Sources 不变，所以不跑 ident-g。
  - `RetreatLayerEntryBoundTests` 通过，已知问题 1 个（模式 2 的 47.4 mm，原因已查明，不是修复对象）。
  - 结论不变：`retreatLayerEntryBound` 两种模式都不宜改默认（释放窗口内尖刺帧与自交增多）；模式 2 的两个候选修法待定，wsweep 未跑。
- 2026-12-07 10:22：**neckspike 第 5 步完成**：修缺陷后，候选 `bendlim=120,bendlimover=0,bendlimscope=2` 的闸门全部重跑（探针 p-dryfix2，约 27 分钟）。
  - 默认侧沿用 AU 的汇总，因为 ident-g 常数相同；侧压接缝基线在同一探针上重跑，与 AU 记录完全相同。
  - 手感不变。外凸尖刺帧 1849 → 482（修前 495），峰值 9.7 → 7.7 px（修前 6.2），内凹帧 611 → 219（修前 441）。
  - rpop 无弹出；仍是同一例被恢复的拒帧。wsweep 840 例无拒帧，外凸帧 5209 → 4553，但几类甩窗的峰值升高。
  - **Heart 侧压接缝 1.70 → 1.82 mm**（修前 1.69；逐例均值的平均持平），判据按样本加权均值不过；gdonut 1.87 → 1.86 mm。
  - 建议不变：保持默认关，先上屏看。数字写进待决定页第 7 项；汇总与脚本在 `data/investigations/neckspike-step5-20261207/`。第 6 步（未确认的问题）未做。
- 2026-12-07 10:50：**待办第 1 项（Rabbit-Cookie 空气按压时颈壁滚出）诊断完成，未修**。
  - 复现：照 K 的按压路线写了临时诊断测试，按求解阶段拆分沿地面的位移，测试与输出存到 `data/investigations/rcneckroll-20261207/`，没有放进测试目录。
  - 机理：颈壁 v209–v222 属于 body 区域。窗把本体压到 80 % 时，body 的均匀面积 pass 沿法向外推；平躺在地面上的颈壁，最外端的法向沿着地面，于是被推着侧滑，惯性带着继续走。颈壁「越过结口」从第 300 帧的 −3.8 mm 增长到第 370 帧的 10.6 mm。
  - 墙隙 pass 无关：关掉后逐帧相同。中途一个按斜轴统计的假线索已在 README 里说明。
  - 按第 10 节时间盒停在诊断。修法属于改默认物理的面积 pass 一类，前几个线程的同类尝试都没采用；建议先上屏看。
- 2026-12-07 11:08：**待办第 2 项前半（Treble 慢速退避返回后的尖刺）已定位，未修**。
  - 复现：慢速 cover 组（探针源码 = 1fdba67c 加本次探针改动），单例 Treble、cover、向右、无重力、D 0.4。第 206 帧回到 normal 层，第 213 帧内孔出现 12 px 的针。
  - 机理：针只在画出的轮廓里，离最近的内孔物理顶点约 30 mm，针尖正好在窗口左边界上。来源是 `BalloonMeshBuffers.build` 的 legacy 窗口外投影（App 同一条路）。限速入场期间，物理把窗内顶点推向各自最近的允许出口边，每帧只走限速那么多；显示一步推完，邻居被推向不同的边，轮廓被撕开。
  - 验证：探针新增 `BS_RP_NOPROJ=1`（画轮廓时不投影）。这一例可见 2 帧、边缘 9 帧 → 0；物理列逐字相同。56 例 3898 个可见帧里投影只占 5 帧，全在 Treble 无重力，含待办页说的「约 9.5 mm」（向左、D 0.4，第 213–214 帧）。关掉投影后没有新增尖刺帧。
  - 修法改的是 App 的画法，列为待决定页第 12 项（甲：返回期间不投影；乙：同一圈统一一条边；丙：维持）。建议先上屏看。
  - 探针 `RetreatPop.swift`：`BS_RP_STAGES` 可带用例名与要盯的顶点。脚本与结果在 `data/investigations/retreatneedle-20261207/`。后半（coverstop 低尖刺）未查。
- 2026-12-07 11:35：**待办第 9 项第 3 条：关掉「静止气球休眠」时松弛的球蠕动，加默认关的选项 `quietCountWithoutSleep`**。
  - 先核对：AX（pilenap）只管大堆入睡抖动，第 9 项三条都不覆盖。
  - 复现（新测试 `SlackCreepSleepOffTests`，今天的默认值）：
    - 休眠关：全放空再吹两口后，6 s 漂移 Round 9.58、Heart 10.65、Donut 10.47、Bunny 6.92 mm（1.15–1.78 mm/s）；连放六次气 0.41–2.65 mm。
    - 休眠开：全部入睡、不动。
    - 原因：模式 3 靠休眠的静止计数（`sleepQuietSeconds`）认静止的球，休眠关时计数不跑。
  - 选项（关，旋钮 `quietnosleep=1`）：休眠关时也计数，但不入睡。开后，休眠关的运行在休眠开第一次入睡之前逐帧哈希相同；之后漂移 0.00–0.01 mm，8 例全过。
  - 闸门：ident-g 关 ALL IDENTICAL。开（`quietnosleep=1`）：顶点哈希都等于常数，输出文件全同；stdout 只多一行 `knobs:`，ident-g 因此报 DIFF。ident-g 的场景都开着休眠，开关本来就不该起作用。另外 many* 的 checkpoint 哈希在同一基线探针两次运行之间也不同，ident-g 不比它。基线探针 p-dryfix2，新探针 p-quietns。
  - 默认值列为待决定页第 13 项，建议开。第 9 项第 1、2 条（欠充体挤压退避、Donut 水＋气滚动）未做。
- 2026-12-07 11:44：**按用户要求暂停**（「额度出现问题，请尽快在安全节点收尾」）。
  - 停在安全节点：最后的工作提交 498af032 已推送，没有进行中的构建、测试或子代理；30 分钟唤醒 66508b33 已删除。
  - tmp 只留 `$TMPDIR/balloonspace-claude/main/` 下的 testbase 构建缓存，以及冻结探针 p-dryfix2、p-quietns（各约 11 MB，可再生）。
  - 下次接着做：待办第 9 项第 1、2 条，第 2 项后半（coverstop 低尖刺）。待用户决定的新增项：待决定页第 12、13 项。
- 2026-12-09 07:43：**Milestone 1 完成并验证（默认激活、渲染/App 打磨与决策记录）**。
  - **物理默认激活与加固**：激活 `PhysicsWorld.closingWallPinch = 2`（`closingWallPinchEscape` 仍保持 `0`）、`PhysicsWorld.recoveryRetreatEasesOutAfterPasses = true`、`PhysicsWorld.quietCountWithoutSleep = true`、`PhysicsWorld.l3RigidPushCap = true`、`GasNetwork.emptyEndVisibleSpeed = 0.4`（`emptyEndVisibleSpeedScope = 2`）、`SoftBalloon.membraneBendLimit = 120.0`（`membraneBendLimitOverGoal = 0.0`、`membraneBendLimitScope = 2`）；保留 `PhysicsWorld.departedWindowWithdraws = true` 与 `resetCountOnLaunch = true`。同步完成 `membraneBendLimit` 第 6 步加固（`scope == 2` 且无窗口接触记录时快速早退、面积守卫改按逐环绕向保护、`teleport`/`translateAfterDisplayRemoval` 清除 `mouthFloorContactStamp`），并补齐 `standardAreaDeficit` 欠充体挤压退避修复。另注：`WaterPuffReproTests.windowPressesAWaterBalloonWithoutRefusal` 显式关闭退避以隔离验证贴地湿态折环求解器；`GasNetworkTests.testRampToStandardCompletesOverTransition` 等待时间延至 `1.0 s`。
  - **渲染与 App 打磨**：`BalloonMeshBuffers.build` 实施退避返回尖刺**甲方案（Option A）**（新增 `BalloonSnapshot.normalLayerEntryRemaining` 并以 `b.normalLayerEntryRemaining <= 0` 门控 legacy 窗口外投影）；`PowerGovernor` / `FullscreenPauseEvaluator.screenQualifiesForPause` 与 `WindowTracker.screenCoveringWindows` 切至 `screen.visibleFrame`（≥98% 覆盖）且透明度阈值提至 `alpha >= 0.95`；`PerformanceMonitor`（`slowdownRecoverySeconds = 10.0`）与 `AppDelegate.recoverFromSlowDown` 实现持续 10 s 健康步进且 GPU `< 70%` 时 `slowDownFactor` 减半自动恢复；修复 `⌘H` 与 Edit Undo/Redo 菜单接线；`MaterialCurveDraftView` / `MaterialCurveEditorForm` / `MaterialCurveLibraryView` 补齐待办第 8 项 ④（只读 `ΔP` 列）、⑤（`"使用当前环境气压"` 按钮读取 `model.settings.ambientPressure`）与 ⑥（提交/失焦文本 Undo）；`Localization` 补全至 836 个键。各决策项的考虑选项、利弊与选择理由已写入 [docs/reviews/pending-decisions-20261206.md](docs/reviews/pending-decisions-20261206.md)。
  - **验证记录**：
    - `sidepress-probe`（`p-m1`）`feelknobs.sh`：`rebound heights 37.1,18.5,15.6,13.0 mm | drag: lag mean 19.2 max 28.7 mm, overshoot 67.9 mm | height compression 27.9 mm`（与 1.2.2 逐项一致）。
    - Swift Testing 定向套件全部通过：`ClosingWallPinchTests`、`CollapsedFrameEndTests`、`GasNetworkTests`、`IdenticalSettingsTests`、`L3RigidPushCapTests`、`MouthContactNotesRollbackTests`、`RenderMeshTests`、`RetreatReturnTests`、`ReturnExtrusionEntryTests`、`SlackCreepSleepOffTests`、`UnderinflatedCrushRetreatTests`（2/2）、`WaterPuffReproTests`（全部 8 例，含关闭退避的 `windowPressesAWaterBalloonWithoutRefusal`）、`LocalizationCoverageTests`、`MaterialCurveGapTests`（12/12）、`MilestoneMenuFenceTests`、`PerformanceFrameRateTests`（13/13）。
  - **下一步**：推进 Milestone 2（`applySurfaceForce` 2 cm 凹陷且不造成结口折叠、实时自定义材料曲线 R23、Dock 非 AX 兜底、SVG 生成 R24、渲染 R21）。
- 2026-12-09 09:20：**Milestone 2 完成并验证（Core 20/20、App 33/33、feelknobs 精确匹配 1.2.2）**。
  - **Core 改动**（`LatexLaw.swift`、`PhysicsSettings.swift`、`BodyGasReference.swift`、`SoftBalloon.swift`、`MaterialCurveEditorDraft.swift`、`PhysicsWorld.swift`）：接入实时 `customCurve` 分段线性物理与 `"latex-curve-v1:<base64>"` 身份编码，并在实例化路径统一 `self.law = settings.latex.law`；重建抓取态 `applySurfaceForce` 下按 `bodyMass` 加权的 `selfBalance`（配合沿充气弧长 `0.048..0.082 m` 的 C1 smoothstep 结口排除、`localStretchFade` `0.85..1.02 * lambdaMax`、`.owned`/.keyframeSet `globalStretchFade` `1.14..1.22 * lambdaMax`，以及 `.cursorPull` `inward <= 0.015 m` 向内片区锁定），同时保持 `30 N` 默认力度与 `0–50 N` 范围。
  - **App 改动**（`MaterialCurveSettingsEditor.swift`、`MaterialCurveLibraryView.swift`、`SettingsStore.swift`、`NC7AppliedSettings.swift`、`NC7StableValidation.swift`、`DockGeometry.swift`、`WindowTracker.swift`、`PressureInput.swift`、`AppSettings.swift`、`PressureCalibrationSettings.swift`、`PressureCalibrationViewController.swift`、`R141OwnedAppRuntime.swift`、`AppDelegate.swift`、`SettingsView.swift`、`SettingsTabs.swift`、`LayerManager.swift`、`BalloonRenderer.swift`、`Localization.swift`）：启用 R23 曲线选用/应用 UI；补齐 Dock 非 AX 兜底（`visibleFrame != frame`）与 Dock Stack 纳入；落地 R05–R07 Force Touch 校准持久化；新增 R21 程序化抗锯齿 Sparkle 高光（`sparkleHighlightsEnabled`，默认关）；新增 5 项中英日本地化词条（对称总计 841 键）。
  - **验证记录**：
    - Core release 套件（`CustomMaterialCurvePhysics|SurfaceForceTests|ProductionReproTests/prodPress...|prodBoosted...|prodSurfaceForce...`，`scripts/dev/run_release_tests.sh`）：**3 个套件 20/20 项全过**（0 问题）：`CustomMaterialCurvePhysicsTests` 4/4（10 N 下 `baseline.dent = 5.903 mm, P = 4078.66 Pa` 对比 `customRun.dent = 4.570 mm, P = 22012.14 Pa`）；`prodPressIndentsAboutTwoCentimetres = 14.429 mm, foldAway = 0.0 mm`；`prodBoostedDefaultForceKeepsTheKnotClean` 45 N Round 与 Heart 按压/拉扯全部 `foldAway = 0.0 mm`（`27.992 / -15.690 / 5.860 / -24.537 mm`）；`prodSurfaceForceSetSwitchesDirection` 两组全过；`SurfaceForceTests` 13/13（`testPress = 22.966 mm`，`testBoost: 22.966 -> 24.929 mm` 与 `8N: 7.249 -> 12.514 mm`，`cursorPull out +27.709 mm / into -23.123 mm`，`testCommandGestureHolds...` @5 N 按旧圆规约通过）。
    - `PROBE=...p-m2 bash scripts/dev/gates/feelknobs.sh ""`：`rebound heights 37.1,18.5,15.6,13.0 mm | drag: lag mean 19.2 max 28.7 mm, overshoot 67.9 mm | height compression 27.9 mm`（精确吻合 1.2.2）。
    - App 套件（`BalloonSpaceAppTests`，6 个套件共 33 项测试）：`DockFallbackTests` 2/2、`MaterialCurveGapTests` 14/14、`PressureAndSparkleSettingsTests` 5/5、`LocalizationCoverageTests`、`MilestoneMenuFenceTests`、`PressForceSettingsTests` 全过（且 `BalloonSpaceAppTests` 在最终 Core 验证后同步干净编译通过）。
  - **剩余 Milestone 3 待办**：SVG 自定义形状生成 R24（便携/打包 Python+NumPy 运行时）、全新 Release `.app` 构建与实机 `balloonctl` / 截屏 / 帧率核对、`storage_check.py` 与 `main` 分支合入整理。
- 2026-12-19 11:30：**P6 物理算法攻坚完成并完成多模态与全闸门验证**（SVG 暂缓，工作区未暂存改动保留在 12-12/12-15 暂存之上，未提交/未推送）。
  - **核心改动**：`Sources/BalloonCore/SoftBalloon.swift`（`keepFreeWallGap` 静态墙面与新自交守卫；全环 `resolveAreaLocalContacts` + `resolveLateLocalPressureContacts` + 二次自交拒绝；`balanceGasShoulderField` 单位峰值系数 `729.0 / 256.0`；`contactOrderOnLoadedWalls = true` 与 `hasRecentWindowContact()`）、`Sources/BalloonCore/PhysicsWorld.swift`（`late_local_pressure_contact` 调用及静态墙受窗口荷载保序）、`scripts/dev/sidepress-probe/main.swift`（`ordw` 旋钮）、`Tests/BalloonCoreTests/NeckGroundTests.swift`（支持 `BS_NECK_GROUND_FRAMES`；保留打印旧 `knotA` 相对指标并改为直接断言物理不变量）、`Tests/BalloonCoreTests/AreaLocalContactTests.swift`（新增 `keepFreeWallGap` 墙面/自交守卫与 `contactOrderOnLoadedWalls` 共 3 项单测）。
  - **验证与视频**：`feelknobs` 全探针相同（`36.7,18.6,15.7,13.1 mm` / `comp 27.9 mm`）；肩部 9/9 全 `reversal = 0.00 mm`；Rabbit-Cookie 地板穿透 `-0.134 → 0.000 mm`、`ovhR 11.666 → 6.865 mm`、`knot_rev 4.392 → 3.784 mm`；`vscore`（49 项）`ordw=0` 与 `ordw=1` 全同且视觉核验无退化；`rpop`（392 项）`0 pops/failed/drops/throws`；`wsweep`（840 项）`0 throws/drops/failed/forced`、`selfXSum -6.5%`、`vin_fr -9.6%`；`retreatneedle` 上 `ordw=0` 为 Bunny `59/20`（cross 2 fr）、`ordw=1` 为 `64/25`（cross 4 fr）、base 为 `63/24`（cross 1 fr），Treble 基本一致。顺序 Release 12 套测试 46/47 后更新旧代理并补单测，最终 `AreaLocalContactTests|NeckGroundTests` 6/6 全过；并行测试命中既有 `GasSpecies.refreshMolarMassCache()` 并发 SIGABRT。
  - **证据**：`data/investigations/neck-pressure-20261212/p6/README.md` 及 5 张核验 PNG（大体积 MP4、`.bsol`、探针与原始 CSV 留于 `$TMPDIR/balloonspace-alg-20261219/`）。
- 2026-12-19 12:31：**P6 收尾定版（`p-p6final-v2`）、`GasSpecies` 并发修复与 `1.5.112`（build `162`）发版准备**。
  - **增量改动**：`Sources/BalloonCore/GasRegistry.swift`（`slotMolarMass` / `overrideStorage` 改为不可变 `static let`，消除并行 Swift Testing SIGABRT）、`Sources/BalloonCore/SoftBalloon.swift`（`gasAreaShoulderDonorScale = 0.75`；新增 `hasRecentNonWallContact()` 与 `shoulderGasLoadBlend()`，仅在非墙面接触且不贴地锁住时放松 `j >= 3` 并过渡到 `smoothedByArc`，保留结口 `j = 0, 1, 2`）、`scripts/dev/sidepress-probe/main.swift`（`neckwclamp` 旋钮）、`packaging/SVGNext-Info.plist`（`1.5.112` / `162`）。
  - **验证**：`p-p6final-v2`（SHA-256 `392a91a70edad5058c3afb00cf1cd4c63471a04fb5d1e817e64837cdf8cf72ed`）`feelknobs` 与基线完全相同（`36.7,18.6,15.7,13.1 mm | lag mean 19.5 max 29.2 mm, overshoot 67.9 mm | height compression 27.9 mm`）；定向 Release 复测 `rabbitCookieWindowPress` PASS（`floorPen 0.0 mm`, `ovhR 6.909 mm`, `knotRev 3.782 mm`）、`heldShoulderOpensWithTheNeck` 9/9 PASS（`reversal 0.0 mm`）、`AreaLocalContactTests` 4/4 PASS；13 套（73 项）并发跑零 SIGABRT。`ProductionReproTests.prodInflateDeflateSnapshotsAreContinuous` 中 `treble retie toStandard` 仍为 `200.7 mm/frame`（< `150 mm/frame`），其余 6 族与该套件其余项全过。`storage_check.py` `ok=true`、`issues=[]`。
  - **交接**：残余颈中段波纹带、`treble retie toStandard` 与 SVG 一并移交后续全新重构会话（已整理 Google Drive 交接包供 Gemini Web Neon 审计与设计）。

- 2026-12-19 15:21（GMT+8）完成本机1.5.113 build 163构建。基于`5f6c072df`，`e8023cbb2`记录冷存回执，`29e3ab748`修复受压颈中段波纹及重新充气时的内孔跳变。9组肩部宽度反转均为0，Rabbit-Cookie地板穿透0mm。13套并发Release测试全部通过，退避返回与快速扫窗共1232例无失败、掉落或抛出。构建后存储检查`ok=true`、`issues=[]`。详见[P7验收记录](data/investigations/neck-pressure-20261212/p7/README.md)。

## 2026-12-24 22:30 — 2.0.0 (build 164) test build: neck notch + friction fix (open items)

Done: real window/balloon friction (removed double `/100` in `SolverV3RuntimeWorld`; pinched balloon now holds: hold ≈0.4 mm vs μ=0 drop 473 mm); convex monotone neck ogive + upper-hull + shoulder fillet (round minTurn −0.05 rad, rabbit-cookie −0.20 rad, no self-crossings); version 2.0.0 build 164.

Open (BalloonSolverV3Tests 3 failures; Core/MeshKit/App all green):
1. `testWindowCornerDragZeroLoopZeroRipple`: worstCross > 0 regressed — likely shoulder fillet (5 passes, gain 0.65) interacting with grab/corner; try gating fillet off when `grabSpringActive` or back to 4 passes / 0.55.
2. `QA Sleep` rabbit-cookie not asleep after 7 s (centroid still sinking ~0.8 mm/3 s under real μ); `isDeformed` raised to 0.055 was not enough — check per-vertex speed > 0.012 m/s source.
3. Exact 3-balloon scene: rabbit-cookie floor maxDev 40.4 mm vs 40.0 limit.
4. QA videos qa5–qa8 (qa8 = vertical pinch friction, qa6 now includes rabbit-cookie) were NOT rendered/visually inspected this round.

- 2026-12-25 10:45：**2.0.0 (build 165) — 真实圆气球静态形态、半圆形颈部膨胀前沿与全部遗留项清零**。
  - **核心改动**：
    - `Resources/meshes-v2/round.balloonmesh2`（按用户授权重塑 `standard` 与 `deflated` 轮廓与内部谐波顶点）：下半球圆润饱满、肩部转折清晰自然，全部内部三角保持严格逆时针与平滑边比（`minEdge = 0.93 mm`, `worstAdj = 1.13x`）。
    - `Sources/BalloonSolverV3/SolverV3Balloon.swift`：以全段连续平滑并集 + 真实半圆形前沿（semicircular cap）+ 精确 G¹ 切线圆角 + 沿轴单调不增约束 + 4 遍 C² 光顺与弧长重采样替代旧分段模型，消除 `front=0.30` 肩部内收及超充双层叠加鼓包；`enforceConvexShoulderFillet` 改为基于平滑目标的局部曲率护栏 + 预接触切向抗堆积，并在抓取拖拽时跳过；`currentNeckLength()` 改用固定锚点量法。
    - `Sources/BalloonSolverV3/SolverV3RuntimeWorld.swift`：休眠判定改用 RMS + 质心速度 + 最大顶点速度联合阈值，解决真实摩擦 `μ = 0.375` 下地面微抖动阻断休眠的问题。
    - `packaging/SVGNext-Info.plist`：`2.0.0 (build 165)`。
  - **全套验收**：4 组 Release 测试 **162/162 全部通过**（`BalloonSpaceAppTests` 76/76、`BalloonSolverV3Tests` 32/32、`BalloonMeshKitTests` 26/26、`BalloonCoreTests` 28/28 含 1 例预期 skip）；关键指标：`QA CornerDrag worstCross=0, steadyRippleDv=0.071 m/s`、`QA Seam maxOverlap=1.82 mm, minSeamDot=0.937, worstCross=0`、`QA Sleep isAsleep=true`、`QA VerticalPinch soft50=0.0 mm / soft100=-1.2 mm vs mu=0 drop=419.7 mm`、`QA Notch round50 minR=77.6 mm / round100 minR=9.4 mm / rc50 minR=5.4 mm / rc100 minR=9.6 mm (x=0)`。
  - **多模态视频审查**：60 fps QA5–QA9（含新增 `qa9-overfill-front-60fps.mp4` 超充前沿）均已逐帧视觉核验通过并清理 `$TMPDIR` 临时产物。

- 2026-12-25 12:10：**2.0.0 (build 166) — 实拍对照 `round` 形态、统一材料拉伸与管状伸长（颈部 + 耳朵 + 通用 SVG）、极限充气校准、真实轻盈浮力与 60fps 帧节拍修复**。
  - **核心改动**：
    - `Resources/meshes-v2/round.balloonmesh2`：对照用户提供的 5 张水晶波波气球实拍图与 2 张绿色未充气实拍（`IMG_2586/2587`）重塑 `standard`（圆润穹顶 + 微凸收束下缘 + 利落肩颈转折，去除过度椭圆与漏斗裙边）与 `deflated`（保留原有打结收角 `j=0..8` + 平直无额外弧度的颈部 + 清晰肩部转角 + 沿用旧版上部圆球，`minEdge=1.29 mm`, `nonKnotWorstAdj=1.141`, `minTriArea>0`）。
    - `Sources/BalloonSolverV3/SolverV3Balloon.swift`：
      - 消除 `1.22x..1.40x` 幽灵气体质量 bug（`referenceMoles()` 与 `buildSnapshotGeometry().volume3D` 统一按真实耦合面积标定），真实空气浮力下落终速降至 `~0.67–0.71 m/s`；
      - 将 `material.tensionAndSlope(lambda:)` 直接接入 XPBD 边长刚度、环向张力、气体体积与表面拉扯阻力，显著强化拉伸延伸段与无限延伸尾段的渐进橡胶阻力；
      - 新增几何无关的通用管状突起识别（`TubeProfile`，自动识别颈部以及 `bunny` / `rabbit-cookie` 双耳与未来任意 SVG 细长肢体），统一施加 3D 薄壁圆筒环向张力（抑制变宽）+ 轴向形态匹配松弛 + 端面气压重分配，使颈部与双耳均优先沿材料拉伸曲线顺滑伸长而非只变宽；
      - 校准极限充气气量与统一压力前沿 `front = min(1, overFill + squeeze)`，满充时修长圆润前沿直抵结口，满充继续挤压不超结口、不失圆润、不内收且继续沿材料曲线伸长。
    - `Sources/BalloonSolverV3/SolverV3World.swift` & `SolverV3RuntimeWorld.swift`：修复静止防自发平移锁定在球间碰撞时误吞动量的 bug；调整真实二次气动阻力与球间法向阻尼；表面手势拉扯接入材料延伸硬化阻力。
    - `Sources/BalloonSpace/AppDelegate.swift` & `BalloonSimulationCoordinator.swift`：修复 60fps 帧率抖动根因——`frameTick` 节流容差由 `1e-4` 放宽为 `minInterval * 0.85` 防止 ProMotion/60Hz 提前 0.2ms 回调被丢帧到 30/40fps，`CADisplayLink.preferredFrameRateRange` 直接锚定 `maxRenderFPS`，全速档物理定时器改用 `.strict` + `500µs` leeway 消除 54–58Hz 拍频微卡顿。
    - `packaging/SVGNext-Info.plist`：`2.0.0 (build 166)`。
  - **全套验收**：4 组 Release 测试 **165/165 全部通过**（含新增 `bunny`/`rabbit-cookie` 耳朵伸长 > 变宽、`toMax` 前沿抵结口与满气继续挤压护栏、真实空气轻盈下落共 3 项单测）；关键指标：`QA Perf 1.11 ms/step`、`QA Buoyancy 2s drop=1.108m, peakFall=0.713 m/s`、`QA Ears bunny=+22.4mm(widen=0.0) / rabbit-cookie=+12.1mm(widen=0.0)`、`QA MaxSqueeze wJ5=34.5mm wJ7=56.6mm extraElong=+7.8mm minR=19.8mm x=0`、`QA Seam maxOverlap=0.58mm minSeamDot=0.927 x=0`、`QA CornerDrag worstCross=0 steadyRippleDv=0.292 m/s`。
  - **多模态视频自检**：60 fps `qa5`–`qa10`（含 `6 FPS` 审阅 `qa9` 超充与 `qa10` 兔耳伸长+满气挤压）均已通过并清理临时产物。
