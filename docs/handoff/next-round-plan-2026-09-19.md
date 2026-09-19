# 下一轮开发方案与待办清单（2026-09-19 凌晨，1.2.0 合并态之上）

写给需求方与接手的其他 agent。前提：八轨（决策 214 到 221）已合入 main，1.2.0 出包在合并态全量与交叉核对通过之后。每条待办给出：归属模块、入口文件与调查目录、建议模型、额度量级（按本轮实测：一条 opus 物理根因轨 380k 到 570k 子代理 token、约 1 到 2.5 小时；一条 sonnet 应用层轨 480k 到 760k、1 到 1.7 小时；haiku 机械活约 50k 到 150k）。所有物理改动的硬约束不变：参考对照 A 到 E 逐位不变（两口径 md5 `5f3d81379cfd2a76207b7d702f27de96`、`bdcf5a12deee0385682f45ed7305dacd`）、`press_main --quasi --grab 5` 守门 20.09 到 20.10 mm、既有套件不红、新增测试红绿两次实跑、备选留 static 旗子、原始数据进 `data/investigations/<主题>/README.md`。

## 一、需求方已定案、本轮未实施的六项加一项

| # | 事项 | 做法要点 | 入口 | 模型 | 额度 |
|---|---|---|---|---|---|
| A1 | 水球抓取随自重标定 | `PhysicsWorld.grabMaxForceWeightMultiple` 0 → 1，加单测「水球跟随率 ≥ 0.3」，重跑 `deflated_main` 水那一档与 A 到 E | `Sources/BalloonCore/PhysicsWorld.swift`、`data/investigations/deflated-contact-and-grab/` | sonnet | 小，约 100k |
| A2 | 水排空调到约 10 s | 扫 `GasNetwork.liquidOrificeAreaScale`（轨七量到 8.7 倍对应 12 s，起点取 10 到 12 倍），七形状排空落在 8 到 14 s，定默认值；单测 | `Sources/BalloonCore/GasNetwork.swift`、`scripts/dev/liquid_main.swift`、`data/investigations/liquid-water-outflow/` | sonnet | 小，约 120k |
| A3 | 结口与三角区各形状统一（heart 口径） | `NozzleSynthesis.NeckSpec` 加绝对尺寸 `knotInset`（建议 6.0 mm）、`tipSpan`（建议 25.0 mm），`balloonc --all` 重算七资产、按 0.5 mm 步长重扫 rabbit-cookie 分区门槛、出三帧预览到 `data/assets/nozzle-review-<日期>/`、`--knot-report` 七形状三角宽度差收敛到 heart 的 4.94 px／3.91 mm 附近；**重建全部 A/B 基线**（`neck_contact_main` 84 行、`deflated_main`、`retreat_flicker_main` 21 格、`ear_capture_main --sweep`、`notes_fold_main --sweep`），资产变了这些基线都要重录 | `Sources/BalloonMeshKit/NozzleSynthesis.swift`、`balloon-assets/overrides/`、`Resources/meshes/`、`data/investigations/nozzle-knot-under-squeeze/README.md` §乙 | opus | 大，600k 到 900k |
| A4 | 水位可视化（渲染侧） | IF-10 快照已有；补顶点到区域映射（`regionOfVertex` 进快照或顶点属性）、着色器 `d = dot(p-origin, normal) - amp·cos(...)` 水下换色加波纹、`PhysicsWorld.liquidSurfacesEnabled` 默认开、设置项开关、离屏对照图七形状半水静止／晃／翻转 | `Sources/BalloonSpace/BalloonRenderer.swift`（着色器）、`Sources/BalloonCore/WorldSnapshot.swift`、`data/investigations/liquid-water-outflow/README.md` §(三) | sonnet（渲染）加 opus 复核晃荡参数 | 中到大，400k 到 700k |
| A5 | notes 软化：CCD 刚度代价降下来且不换回交错 | 现状：决策204 甲 CCD 只夹「本子步新出现的跨越」，旧账只剩解缠每子步拆 25%；`selfCCDMinRing`／`selfCCDMinSkin` 调松会换回交错。方向：给旧账加一条收敛的推开（有符号侧判定加逐步推出，而不是无符号屏障），或把 CCD 夹的对象从「跨越」改成「距离低于皮厚」再配合抓取力按跟随误差放大；验收：`notes_fold_main --sweep` 贴墙 30 格 0 交错且跟随误差从 120 到 188 mm 回到 60 mm 以下、`press_main` 守门不变；顺带治「被窗口挤压后交错」（同一屏障，入口是窗口压不是抓取，`foldRigidFallbackEnabled` 是后备） | `Sources/BalloonCore/ContactSolver.swift`（`sweptSelfContact`、`untangleTarget`）、`SoftBalloon.swift`、`data/investigations/notes-drag-intersection/`、`deflated-contact-and-grab/` | opus | 大，600k 到 1M |
| A6 | 温度释放迟滞可配置 | `AppSettings` 加 `thermalReleaseHysteresisCelsius`（默认 2，范围 0 到 10），`clamped()`、设置页一行、`ThermalPressureMonitor` 读它，单测 | `Sources/BalloonSpace/{AppSettings,SettingsView,TemperatureSource,PowerGovernor}.swift`、决策210 | sonnet | 小，约 80k |
| A7 | 放气态多边形锯齿至少在观感上修复 | 两条路至少走一条：(1) 物理侧把放气态转角交替率（bunny 0.4375、rabbit-cookie 0.2292、treble 0.711，量具 `DeflatedSilhouetteAliasingTests.cornerSignAlternationRate`）压回资产关键帧量级（0.08 到 0.16），方向是放气态的弯曲约束在松弛时不该淡出（决策79 的「接近放空时淡出」正是让它皱起来的那条）、或自碰撞推开后补一轮局部拉普拉斯；(2) 渲染侧只对画出来的轮廓做保面积平滑（细分加低通，碰撞与命中仍用原多边形），描边与贴图跟着平滑后的轮廓。验收：七形状放气态离屏图肉眼无锯齿、交替率表、A 到 E 不变 | `Sources/BalloonCore/SoftBalloon.swift`（`projectMembraneBending` 淡出）、`BalloonRenderMesh.swift`、`data/investigations/outline-and-silhouette-aliasing/` | opus（物理路）或 sonnet（渲染路） | 中到大，350k 到 700k |

## 二、本轮各轨回报里「未做」的项（按阻碍发布程度排）

| # | 事项 | 现状与线索 | 模型 | 额度 |
|---|---|---|---|---|
| B1 | 两只放气球相撞本身仍暴力、触发「不可恢复状态复位」 | round 对 bunny 峰速 6.2 m/s，早于 1.1.0，关掉缠绕修法也一样；先用 `deflated_main` 两球对撞档定位是接触修正限幅还是整体分离兜底 | opus | 中，300k 到 500k |
| B2 | 缝内被接触求解压到标准面积 0.7% 到 5.8% | 发生在普通层退避之前，`retreat_flicker_main` 缝隙场景可复现；根因在 `ContactSolver` 窗口接触对软体的压缩没有下限，应与「压扁」退避触发线对齐 | opus | 中，300k 到 500k |
| B3 | 单只放气 bunny 吸球（需求方图 05／06）离屏未复现 | 推测是重力下持续接触、与 B1 同源；需要需求方给一段可复现的操作或在真机录快照 | opus | 中，需先复现 |
| B4 | `driftOutOfCover` 挑方向不问「放不放得下」 | 轨三留下；给它一个自由跨度判据（`freeSpanReleaseFactor` 激进档 0.95／0.25 有收益但会撞决策194 那一族，要先重跑 253 格扫描） | opus | 中，300k |
| B5 | heart 挤压下腔压在近 λ_max 处发散；λ 越兜底线与自交在 bunny 0.85 档、notes 变差；notes 自由态 λ 6.145 越 λ_max | 轨二记录，与决策191 的「喇叭口几何」同根：主腔被压掉的面积往哪去 | opus | 大，500k 以上 |
| B6 | `WorldPersistence.connectionCommands` 无调用点：连接（绳子、共享气嘴）在任何重启路径都不恢复 | 轨八绕开；接进 `restoreCommands` 并加恢复测试 | sonnet | 小到中，150k |
| B7 | 分辨率变更真机复测 | 需求方插拔镜像外接屏；看 `writeDisplayState` 新日志「看门狗重建次数 > 0」即坐实推测 | 需求方 | 无 |
| B8 | 窗口光照实机复测、`spotOutwardFraction` 0.25／1.0 候选出图、多窗口重叠 | 轨六留下 | sonnet | 小，100k |
| B9 | 图案预览接自定义 `ColorPicker`；debug 下首次真管线预览需静置 5 s | 轨五留下 | sonnet | 小，100k |
| B10 | EDR 下 MSAA 变异系数偏高（1.150 对 0.313）；MSAA 像素级回归断言 | 轨四留下 | sonnet | 小，100k |
| B11 | 放气命令只扣摩尔数不扣液体；喉道区不记账内容物（bunny 耳朵进不了水） | 轨七留下；后者是 P1 口径改动，慎动 | opus | 小加中 |
| B12 | 探针类测试改写留档文件：`FullscreenCornerAreaTests`、`OutlineAndSilhouetteAliasingInvestigationTests` | 改成写到 scratch 或带当天日期的新文件 | haiku | 小，50k |
| B13 | 旗子进 `PhysicsSettings` 与设置界面：`maxContactTransportPerFrame`、轨一二三的新 static | 先列清单再决定哪些暴露 | sonnet | 小到中，150k |
| B15 | **已做（决策223，`bb19d11`）** 测试提效 | 需求方 2026-09-19 提出。已落地 `scripts/dev/test_fast.sh`（负载不净下 58.6%，空载 8 worker 未测）。剩余：空载复测记数字；B12 那两处留档改写仍未修。原文：现状是 `swift test` 默认串行、一次一个 xctest 进程；物理与资产套件是确定性单线程模拟，天然可并行。做法：写 `scripts/dev/test_fast.sh` 分两层，第一层 `swift test --disable-sandbox --parallel --num-workers <核数-2> --skip CoveredScreenTests --skip <开窗口／读 NSScreen／写留档文件的套件清单>`，第二层把跳过的那几套串行跑；先做一次试跑量实际墙钟时间与是否出现并行造成的假红（共享 static 旗子在不同 worker 进程里互不影响，同一 worker 内仍串行；开真实窗口的套件并行会互相遮挡，`CoveredScreenTests` 已知高负载误退），再决定 worker 数与 skip 清单。第二步是把 `CoveredScreenTests`、`OutlineAndSilhouetteAliasingInvestigationTests`、`FullscreenCornerAreaTests` 这类探针型慢套件改成环境变量 opt-in，日常全量不带它们、出包前带。预期：第一层墙钟随核数近线性下降，全量从约 50 分钟降到 20 分钟上下，下限由最长的串行套件决定，不拆 `CoveredScreenTests` 就是 17 分钟 | sonnet | 小，100k 到 150k |
| B16 | 「挤压」返回判据对空致压窗口集的洞 | 决策222 顺带查出：任何走 `recoverCollapsedBalloon` 的退避都以空 `blockerIDs` 进后层，「挤压」返回判据在空集上恒判放得下、下一帧无条件回普通层。改法：复位退避改走「压扁」那条按全部窗口重叠比判，或复位时把当时压着它的窗口填进 `blockerIDs`；用 `retreat_flicker_main` 场景二加 `SqueezeReleaseThresholdTests` 验收 | opus | 小到中，150k 到 250k |
| B14 | 老遗留：600 点每秒全穿越 13 次 >40 mm 尖峰；bunny「整只扎进耳间槽」一族；`testSmoothingReducesKinks` 只覆盖 donut；图案滚轮缩放／旋转／跨类型复制；`wideArea` 死区 14.47% | 见各自决策条目 | 混合 | 中 |

## 三、建议的推进顺序与分工

1. **先出 1.2.0 给需求方实测**（合并态全量与交叉核对通过即出）。本轮改动大，实机反馈会改变下面的优先级。
2. **阻碍发布一档（并行三轨，worktree 隔离）**：A7 锯齿观感（先走渲染路，快且不动物理；物理路作为第二轮）；A5 notes 软化加挤压交错；B1 加 B2（同属接触求解对放气态与窄缝的压缩下限，可合一轨）。三轨都会碰 `ContactSolver`／`SoftBalloon`，合并 agent 收口。
3. **小项一批（一条 sonnet 轨顺序做完）**：A1、A2、A6、B6、B12、B13、B8、B9、B10（B15 已做，先用 `scripts/dev/test_fast.sh` 空载复测一次记数字）。互不相干、每条一个提交，半天。
4. **资产与渲染两大项（各一轨，可与 2 并行）**：A3 结口统一（会作废 A/B 基线，安排在物理三轨合并之后再录基线，否则要录两遍）；A4 水位可视化。
5. **第二轮物理**：B4、B5、B3（需先复现）、B11、B14。

转交给其他 agent 时，每条给：本文件对应行、决策条目号、调查目录 README、入口文件、验收数字与门禁命令；要求它们遵守 `docs/development-guide.md` §2 到 §3 与 §11，原始数据落 `data/investigations/`，回报只给数字。编排者侧的规则见 `docs/development-guide.md` §8 与 `PROJECT_STATUS.md` 第三十批。
