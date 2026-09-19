# 下一轮开发方案与待办清单（2026-09-19 凌晨，1.2.0 合并态之上）

当前收口修订（决策250）：1.2.1 build15已生成并获用户基本验收，BuildInfo revision为81525ad，正式包和全量验证已完成。两放空气球扭打幅度比旧版本小，notes交错和慢排水按用户边界保留。剩余用户问题分为两类：cookie空态与bunny标准态耳部偶发、混合气液部分腔没有水，登记为物理重构队列；水深蓝遮盖原球皮和图2及图4随机高速闪烁交给Opus独立渲染任务包。闪烁不能先认定为平面冲突，现有水命令和流动不改。3D只保留定性观感要求，当前继续2D重构，不启动3D调查或原型，不作3D技术结论。约10秒排水继续作为体验参考，不是本版硬门禁。
决策251接续：非线性原型已从源分支`codex/unified-principles`提交`5cc9714`按路径归档到`data/investigations/rehaul-2026-09/nonlinear-energy/`，无Sources变更。冻结单次线性化8例通过5例、3例红；非线性外层8/8通过；活塞真力残差9.43e-11N、压墙反力4.66666666666666N，三角形只验证梯度并未动态求解。最小步长契约洞已修复，最终8例重跑通过，固定例未触发失败退出，不能报成真实资产bug。主程序仍legacy，真实膜、CCD、七形状和性能未验。设计完成时周额度剩78%，原型收尾时77%，按用户条件已完成设计和关键数学原型，下一步交Fable担任orchestrator推进真实单球实现。3D模拟仅作初步定性评估，本轮继续2D，不做3D调查或原型。

**最新验收口径（需求方更正，决策235）**：重构基线是定性而非定量。交互满足全部原始预期行为即可，旧版精确内陷、跟随率、拉伸峰值和逐位参考结果只作诊断，不能为保留历史parameter hunting结果继续加补丁。独立物理规律、真实缺陷消失与性能仍须验证。下文保留的历史精确门禁，以此更正和`data/investigations/rehaul-2026-09/INVARIANTS.md`为准。

写给需求方与接手的其他 agent。前提：八轨（决策 214 到 221）已合入 main，1.2.0 出包在合并态全量与交叉核对通过之后。每条待办给出：归属模块、入口文件与调查目录、建议模型、额度量级（按本轮实测：一条 opus 物理根因轨 380k 到 570k 子代理 token、约 1 到 2.5 小时；一条 sonnet 应用层轨 480k 到 760k、1 到 1.7 小时；haiku 机械活约 50k 到 150k）。所有物理改动的硬约束不变：参考对照 A 到 E 逐位不变（两口径 md5 `5f3d81379cfd2a76207b7d702f27de96`、`bdcf5a12deee0385682f45ed7305dacd`）、`press_main --quasi --grab 5` 守门 20.09 到 20.10 mm、既有套件不红、新增测试红绿两次实跑、备选留 static 旗子、原始数据进 `data/investigations/<主题>/README.md`。

## 一、需求方已定案的六项加一项（A7渲染路已完成）

| # | 事项 | 做法要点 | 入口 | 模型 | 额度 |
|---|---|---|---|---|---|
| A1 | **已做（决策236）**水球抓取随自重标定 | `PhysicsWorld.grabMaxForceWeightMultiple` 0 → 1，加单测「水球跟随率 ≥ 0.3」，重跑 `deflated_main` 水那一档与 A 到 E | `Sources/BalloonCore/PhysicsWorld.swift`、`data/investigations/deflated-contact-and-grab/` | sonnet | 小，约 100k |
| A2 | 水排空实际通路与体积形态 | 总压头单因果候选已在默认重力、柔软度50、纯水donut直接link验证，面积和压力残差改善；未合入main，冻结高压末态切换、排空、喉道、零重力、混相和其他形状未验。下一步整理完整接口与验收，不扫倍率、不降低膜压 | `Sources/BalloonCore/GasNetwork.swift`、`scripts/dev/liquid_main.swift`、`data/investigations/liquid-pressure-drive-candidate/`、`liquid-command-and-throat-accounting/`、`liquid-direct-interface-fix/`、`liquid-weight-shape-baseline/pressure-transfer/` | 主代理判断，Sol隔离副本单候选 | 待定 |
| A3 | 结口与三角区各形状统一（heart 口径） | `NozzleSynthesis.NeckSpec` 加绝对尺寸 `knotInset`（建议 6.0 mm）、`tipSpan`（建议 25.0 mm），`balloonc --all` 重算七资产、按 0.5 mm 步长重扫 rabbit-cookie 分区门槛、出三帧预览到 `data/assets/nozzle-review-<日期>/`、`--knot-report` 七形状三角宽度差收敛到 heart 的 4.94 px／3.91 mm 附近；**重建全部 A/B 基线**（`neck_contact_main` 84 行、`deflated_main`、`retreat_flicker_main` 21 格、`ear_capture_main --sweep`、`notes_fold_main --sweep`），资产变了这些基线都要重录 | `Sources/BalloonMeshKit/NozzleSynthesis.swift`、`balloon-assets/overrides/`、`Resources/meshes/`、`data/investigations/nozzle-knot-under-squeeze/README.md` §乙 | opus | 大，600k 到 900k |
| A4 | 水位可视化与真实动态联测 | 源码接入、设置、IF-10快照和七形状离屏验证已完成；只剩开发包真实水球的重量感、柔软回弹、液面晃荡和翻转观感，不把受控离屏图当作动态验收 | `data/investigations/liquid-surface-rendering/`、`liquid-surface-setting/` | 发布验收 | 待实测 |
| A5 | notes 软化：CCD 刚度代价降下来且不换回交错 | 现状：决策204 甲 CCD 只夹「本子步新出现的跨越」，旧账只剩解缠每子步拆 25%；`selfCCDMinRing`／`selfCCDMinSkin` 调松会换回交错。方向：给旧账加一条收敛的推开（有符号侧判定加逐步推出，而不是无符号屏障），或把 CCD 夹的对象从「跨越」改成「距离低于皮厚」再配合抓取力按跟随误差放大；验收：`notes_fold_main --sweep` 贴墙 30 格 0 交错且跟随误差从 120 到 188 mm 回到 60 mm 以下、`press_main` 守门不变；顺带治「被窗口挤压后交错」（同一屏障，入口是窗口压不是抓取，`foldRigidFallbackEnabled` 是后备） | `Sources/BalloonCore/ContactSolver.swift`（`sweptSelfContact`、`untangleTarget`）、`SoftBalloon.swift`、`data/investigations/notes-drag-intersection/`、`deflated-contact-and-grab/` | opus | 大，600k 到 1M |
| A6 | **已做（决策226）**温度释放迟滞可配置 | 2026-09-19：100项定向全绿，完整链路与红绿证据见`data/investigations/thermal-release-hysteresis/README.md`。原定方案： `AppSettings` 加 `thermalReleaseHysteresisCelsius`（默认 2，范围 0 到 10），`clamped()`、设置页一行、`ThermalPressureMonitor` 读它，单测 | `Sources/BalloonSpace/{AppSettings,SettingsView,TemperatureSource,PowerGovernor}.swift`、决策210 | sonnet | 小，约 80k |
| A7 | **渲染路已做（决策225）**放气态多边形锯齿至少在观感上修复 | 2026-09-19：运行时七形状离屏验证通过，treble交替率0.5694→0.1667、round0.2917→0.0833，逐环面积误差最大0.0045%，物理与资产未改。实现入口`Sources/BalloonSpace/DeflatedRenderSmoothing.swift`，留档`data/investigations/deflated-render-smoothing/README.md`；C2物理颤动仍待做。原定方案： 两条路至少走一条：(1) 物理侧把放气态转角交替率（bunny 0.4375、rabbit-cookie 0.2292、treble 0.711，量具 `DeflatedSilhouetteAliasingTests.cornerSignAlternationRate`）压回资产关键帧量级（0.08 到 0.16），方向是放气态的弯曲约束在松弛时不该淡出（决策79 的「接近放空时淡出」正是让它皱起来的那条）、或自碰撞推开后补一轮局部拉普拉斯；(2) 渲染侧只对画出来的轮廓做保面积平滑（细分加低通，碰撞与命中仍用原多边形），描边与贴图跟着平滑后的轮廓。验收：七形状放气态离屏图肉眼无锯齿、交替率表、A 到 E 不变 | `Sources/BalloonCore/SoftBalloon.swift`（`projectMembraneBending` 淡出）、`BalloonRenderMesh.swift`、`data/investigations/outline-and-silhouette-aliasing/` | opus（物理路）或 sonnet（渲染路） | 中到大，350k 到 700k |

## 二、本轮各轨回报里「未做」的项（按阻碍发布程度排）

| # | 事项 | 现状与线索 | 模型 | 额度 |
|---|---|---|---|---|
| B1 | 两只放气球相撞本身仍暴力、触发「不可恢复状态复位」 | Fable X已消除持续C2颤动且pair末态仍分离，但个别格峰速由0.596升至2.415m/s；用户测试重点，仍需后续定位，不能称全面无回归 | opus | 中，300k 到 500k |
| B2 | 缝内被接触求解压到标准面积 0.7% 到 5.8% | 发生在普通层退避之前，`retreat_flicker_main` 缝隙场景可复现；根因在 `ContactSolver` 窗口接触对软体的压缩没有下限，应与「压扁」退避触发线对齐 | opus | 中，300k 到 500k |
| B3 | 单只放气 bunny 吸球（需求方图 05／06）离屏未复现 | 推测是重力下持续接触、与 B1 同源；需要需求方给一段可复现的操作或在真机录快照 | opus | 中，需先复现 |
| B4 | `driftOutOfCover` 挑方向不问「放不放得下」 | 轨三留下；给它一个自由跨度判据（`freeSpanReleaseFactor` 激进档 0.95／0.25 有收益但会撞决策194 那一族，要先重跑 253 格扫描） | opus | 中，300k |
| B5 | heart 挤压下腔压在近 λ_max 处发散；λ 越兜底线与自交在 bunny 0.85 档、notes 变差；notes 自由态 λ 6.145 越 λ_max | 轨二记录，与决策191 的「喇叭口几何」同根：主腔被压掉的面积往哪去 | opus | 大，500k 以上 |
| B6 | **已做（决策228）**世界重建后按实际新ID恢复普通绳、共享气嘴和仍存在的窗口绳 | 三类连接1／0／0→1／1／1，45项定向通过；留档`data/investigations/connection-restoration/README.md` | sonnet | 已完成 |
| B7 | 分辨率变更真机复测 | 需求方插拔镜像外接屏；看 `writeDisplayState` 新日志「看门狗重建次数 > 0」即坐实推测 | 需求方 | 无 |
| B8 | **候选图与重叠已做（决策231）**窗口光照实机复测仍待需求方验收 | 0.25／0.5／1候选在`window-lighting-continuity/final/`，默认0.5；两类遮挡与每窗亮度已验证 | sonnet | 离屏完成，实机待验 |
| B9 | **自定义色已接（决策232）**图案预览使用现有ColorPicker，预设RGB变化刷新；debug首次等待已定位为240步静置 | 真实渲染像素红绿通过；release首张耗时留出包阶段实测 | sonnet | 功能完成，发布测量待做 |
| B10 | **已核查（决策233）**EDR/MSAA正确，旧CV混入材质透明度 | 七形状冻结几何覆盖差0.0020到0.0030px；新增3项像素回归，故意关闭MSAA红检有效；渲染器未改 | sonnet | 已完成 |
| B11 | 单次/长按放气与末端附肢液体记账 | Opus命令记账修正已合入main`ed0c06a`，定向70/70、A到E68/68及两种md5通过。A2液体输送、C8水模型与真实动态、B11非气嘴附肢库存仍待做；下一批液体输送任务包已准备转发，尚未启动 | `data/investigations/liquid-command-and-throat-accounting/integration-review/`、`claude-opus-liquid-transport-2026-09-19.md` | Opus | 小到中 |
| B12 | **已做（决策227）**探针类测试改写留档文件：`FullscreenCornerAreaTests`、`OutlineAndSilhouetteAliasingInvestigationTests` | 默认改为带进程号的系统临时目录，可由专属环境变量显式指定；1项实际输出测试通过，详见`data/investigations/probe-output-isolation/README.md` | haiku | 已完成 |
| B13 | 设置范围盘点 | 只读结论已完成：暂不把轨一二三内部static全量暴露；产品设置只按明确用户可理解的需求另行决定，不作为当前发布阻塞 | `data/investigations/physics-setting-scope/README.md` | 已完成 | - |
| B15 | **已做（决策223，`bb19d11`）** 测试提效 | 需求方 2026-09-19 提出。已落地 `scripts/dev/test_fast.sh`（负载不净下 58.6%，空载 8 worker 未测）。决策224另修定向过滤重复执行与Bash输出变量边界。剩余：空载复测记数字；B12两处留档改写已按决策227修复。原文：现状是 `swift test` 默认串行、一次一个 xctest 进程；物理与资产套件是确定性单线程模拟，天然可并行。做法：写 `scripts/dev/test_fast.sh` 分两层，第一层 `swift test --disable-sandbox --parallel --num-workers <核数-2> --skip CoveredScreenTests --skip <开窗口／读 NSScreen／写留档文件的套件清单>`，第二层把跳过的那几套串行跑；先做一次试跑量实际墙钟时间与是否出现并行造成的假红（共享 static 旗子在不同 worker 进程里互不影响，同一 worker 内仍串行；开真实窗口的套件并行会互相遮挡，`CoveredScreenTests` 已知高负载误退），再决定 worker 数与 skip 清单。第二步是把 `CoveredScreenTests`、`OutlineAndSilhouetteAliasingInvestigationTests`、`FullscreenCornerAreaTests` 这类探针型慢套件改成环境变量 opt-in，日常全量不带它们、出包前带。预期：第一层墙钟随核数近线性下降，全量从约 50 分钟降到 20 分钟上下，下限由最长的串行套件决定，不拆 `CoveredScreenTests` 就是 17 分钟 | sonnet | 小，100k 到 150k |
| B16 | 「挤压」返回判据对空致压窗口集的洞 | 决策222 顺带查出：任何走 `recoverCollapsedBalloon` 的退避都以空 `blockerIDs` 进后层，「挤压」返回判据在空集上恒判放得下、下一帧无条件回普通层。改法：复位退避改走「压扁」那条按全部窗口重叠比判，或复位时把当时压着它的窗口填进 `blockerIDs`；用 `retreat_flicker_main` 场景二加 `SqueezeReleaseThresholdTests` 验收 | opus | 小到中，150k 到 250k |
| B14 | 老遗留：600 点每秒全穿越 13 次 >40 mm 尖峰；bunny「整只扎进耳间槽」一族；`testSmoothingReducesKinks` 只覆盖 donut；图案滚轮缩放／旋转／跨类型复制；`wideArea` 死区 14.47% | 见各自决策条目 | 混合 | 中 |
| B17 | **已做（决策243）**选中态凹角辉光性能 | `prepareSelectionMask`改为一次分量遍历，视觉保持；同构建CPU14.103→3.411ms、GPU2.386→0.602ms；合并后19项直接回归通过。不能称20只球实测，不能称比父版0.897ms快；待发布前bundle/真实桌面验收 | `data/investigations/selection-glow-seams/claude-performance/` | 已完成 | 发布核对 |

## 四、1.2.0 实测新增（需求方 2026-09-19，第三十一批，截图 `data/investigations/1.2.0-field-test/images/`）

| # | 事项 | 线索与做法 | 入口 | 模型 | 额度 |
|---|---|---|---|---|---|
| C1 | bunny 耳朵拖进主腔仍抽动 | 决策214 修后残留：轨一量到 bunny 1.66 mm、四项全关仍 0.91 mm，说明还有第三条来源（推测：耳朵喉道区与主腔的面积约束在耳被压进时每子步来回；或 CCD 对耳壁与主腔壁的夹持在两侧交替）。用 `deflated_main` 抽动量具把耳朵拖进主腔 0.7 到 0.9 停住，逐子步记合力与各约束修正量，找出翻转项；与 A5 同轨做 | `SoftBalloon.swift`、`ContactSolver.swift`、`data/investigations/deflated-contact-and-grab/` | opus | 中，300k 到 450k（并入 A5 轨） |
| C2 | treble 放气态自己颤动 | 放气态松弛膜的自激：轨二记过 notes 自由态 λ 6.145 越 λ_max 后内部振动被放大；treble 放气态转角交替率 0.711。量 treble 放气态静置 10 s 的顶点位移功率谱，二分弯曲约束淡出（决策79）、颈宽帽、CCD；与 A7 物理路同源，一起做 | `SoftBalloon.swift`（`projectMembraneBending` 淡出、`clampNeckStretch`）、`outline-and-silhouette-aliasing/` 量具 | opus | 中，300k（并入 A7 物理路） |
| C3 | 退避后窗口移开，返回瞬间大形变弹走 | 返回那一帧球从后层回到普通层时形状与窗口的关系没有插值：推测是 (1) 后层里球仍贴着窗口位置、返回瞬间被 `driftOutOfCover` 或接触修正一次性推出 40 mm 帽；(2) 返回时窗口帧插值（决策208）把已移开的窗口按旧帧再压一次。用 `retreat_flicker_main` 加「窗口压住再移开」场景，量返回后 10 帧的峰值位移与面积比；修法候选：返回前先在后层把形状松弛到静息、返回帧禁用接触搬运、或用 `restoreCommands` 的速度清零 | `PhysicsWorld.swift` 退避段、`RetreatStateMachine.swift`、`WindowFrameInterpolation.swift`、`retreat-flicker-and-gap-seeking/` | opus | 中，300k 到 450k（与 B4、B16 同轨） |
| C4 | **源码与离屏已做（决策231）** 窗口光照换边突变；多窗口叠加时光画在最前 | 两条：(1) `WindowEdgeLighting.glows` 对一个球只取最近的一条边，边切换时是阶跃；改为对四条边（或所有窗口的所有边）按距离权重连续叠加、归一化；(2) 光斑没有遮挡判断，后面那扇窗口的边缘光被画在前面那扇上；改为只对**可见边缘**发光：先用窗口 z 序与矩形并集算每扇窗口的可见边缘线段（被更前窗口覆盖的边段剔除），再对可见段算 SDF。离屏对照图：两窗交叠、球分别在前窗边、后窗被盖住的边、两窗交界 | `Sources/BalloonSpace/WindowLighting.swift`、`BalloonRenderer.spotMesh`、`window-lighting-visibility/` | sonnet | 中，250k 到 400k |
| C5 | 颈只少量变长，变宽不够明显 | 决策215 的 `neckWidthAllowance 1.20` 把径向夹得过紧；需求是同时变长和变宽。扫 1.20／1.5／2.0／2.5 与 `neckWidthStations`，目标：颈长% 与颈宽% 同量级且都肉眼可见（例如 0.90 档各 +30% 到 +60%），同时结口宽增幅仍 ≤ +10%、角落 112 例尖峰 ≤ 21 mm；七形状三档表 | `SoftBalloon.swift` 颈宽帽、`neck_contact_main --knot`、`nozzle-knot-under-squeeze/` | opus | 小到中，200k 到 300k |
| C6 | 极限充气或受特定外力后结口三角内缩（图 01） | 三角尖端被 `knotBeyondClamp`（结后 1.02）与 `projectNozzleTip` 一起夹住后，极限压差把结口前的颈推大、三角相对内缩或翻折进结口；查 `projectKnot`／`projectNozzleTip` 在 λ 接近 λ_max 与外力（拖气嘴、撞墙）时的顶点序是否翻转（`hasTrueSelfIntersection` 局部版），修法候选：三角顶点相对结口做刚体跟随（决策61 未充气那套）、或给结后区加最小外凸角约束；用 `neck_main --force` 与极限充气快照复现，七形状 | `SoftBalloon.swift` 气嘴段、`neck_main.swift`、`knot-triangle-visibility/` | opus | 中，300k |
| C7 | 放气态仍立刻吸住别人的细部（颈、半充气耳朵）后混乱运动 | 决策209／214 的缠绕认定对「细部被皱皮包住」这一族仍成立：细部顶点少、一致度低；`earWrapMinHostSlack 0.5` 只挡了宿主松弛的情形。方向：把「被围住」判定从法向一致度改为几何包围测试（细部顶点是否落在对方多边形内且对方在该处凹）加分离方向取细部轴向；用 `ear_capture_main --sweep` 加「放气球对颈／对半充气耳」新场景，96 例加新格，改前改后未分离数与末进入合计 | `ContactSolver.swift`（`collectIntrusions`、`wrappedEscape`）、`ear-capture/`、`deflated-contact-and-grab/` | opus | 大，450k 到 700k（与 B1、B3 同轨） |
| C8 | 水球重量感和真实渲染观感 | 总压头候选让donut高宽比相对零重力下降由29.4%改善到10.93%，容量和膜压残差改善，但仍有底部扁化；仅验证默认重力、柔软度50、纯水直接link。拖拽、按压回弹、实际渲染、其他形状和零重力等仍待验收，不能称C8完成 | `data/investigations/liquid-pressure-drive-candidate/`、`liquid-weight-shape-baseline/`、`liquid-volume-membrane-coupling/`、`Region.swift`、`GasNetwork.swift`、`SoftBalloon.swift` | 主代理判断/发布验收 | 先核对 |

## 三、建议的推进顺序与分工

1. **先出 1.2.0 给需求方实测**（合并态全量与交叉核对通过即出）。本轮改动大，实机反馈会改变下面的优先级。
2. **阻碍发布一档（并行四轨，worktree 隔离）**：A7渲染路已完成（决策225），C2的treble颤动仍从物理路接续；A5 notes 软化加 C1 耳朵抽动残留；B1 加 B2 加 C7（接触求解对放气态、窄缝、细部缠绕）；C3 加 B4 加 B16（退避返回与释放判据）。前三轨都会碰 `ContactSolver`／`SoftBalloon`，合并 agent 收口。C5、C6 两条气嘴项合一轨排在其后（同样碰 `SoftBalloon`）。
3. **小项一批**：A1、A6、B6、B12、B8、B9、B10已完成或待发布核对；A2停止参数扫描，B13只读结论已完成。
4. **资产、渲染、光照、液体**：A3结口统一、C4窗口光照和C8水球形态按发布阻塞排序；A4源码与离屏已完成，安排真实开发包动态验收；A2先做总驱动力方向单因果核对。
5. **第二轮物理**：B4、B5、B3（需先复现）、B11、B14。

转交给其他 agent 时，每条给：本文件对应行、决策条目号、调查目录 README、入口文件、验收数字与门禁命令；要求它们遵守 `docs/development-guide.md` §2 到 §3 与 §11，原始数据落 `data/investigations/`，回报只给数字。编排者侧的规则见 `docs/development-guide.md` §8 与 `PROJECT_STATUS.md` 第三十批。

## 五、重构建议（编排者 2026-09-19 评估，需求方要求写成可执行边界）

**执行口径更新（决策234、235）**：本节保留原建议供追溯，其中「唯一根因」「动能单调」「20N标定」「P1删尽全部帽」与直接覆盖旧参考不作为现行要求。需求方已授权有界原型及并行独立修复；当前按`data/investigations/rehaul-2026-09/INVARIANTS.md`执行，完整P0尚未完成。决策97已推翻80的主要归因，既有`implicitArea`不得当成本轮新实现。

### 5.0 判断

物理内核已是「限幅器叠限幅器」：气嘴与颈（决策 51、52、55、59、61、66、73、186、191、193、205、215，C5、C6）、自碰撞与球间接触与抓取（204、209、214、222，C1、C7）、退避状态机（181、187、194、202、208、213、216、222，B16、C3）三块各改了十轮上下，每轮加一个判据或一个帽。结构性根因只有一条且早有记录（决策 77、80、191）：**面积约束是零柔度硬约束，其余是每子步不收敛的高斯-赛德尔软约束加限幅，平衡态由最后一个收敛的限幅器决定**，主腔被压掉的面积总挤到约束最弱处（喇叭口、结口鼓起、颈不伸长、塌到 1%）。球间接触没有可变形多边形的内外判定，「被围住」只能用一致度、顶点数、松弛度猜。参数扫描是这种不可预测性的症状：门限彼此耦合，动一个要重录一片基线。应用层、资产管线、渲染不属于这个问题。

**建议做三块定向重构加一个结构化的结口，不整体重写；先冻结这三块的补丁式修复，把 C1、C2、C3、C5、C6、C7、B1、B2、B4、B5、B16、A5、A7 物理路全部并入重构。** 量级 3M 到 5M 子代理 token、两到三天墙钟、全部 opus，与最近两天的补丁周期同量级，之后每条新问题的修复成本掉一个量级。

### 5.1 范围（四项）

- **R1 求解器核心**：统一 XPBD。腔面积按气体状态方程给有限柔度（压差对面积的导数就是柔度的倒数，液体腔按静压量级），边的 λ 上限做成**单独一遍、一致收敛的应变限制**（strain limiting），膜弯曲约束（决策79）并入同一迭代。统一态下**删掉或合并**这些限幅器：帧位移帽 40 mm（181）、接触搬运帽 40 mm（208）、`unfoldInvertedRegions` 翻转兜底（123）与它的三个跳过旗（215、222）、`recoverCollapsedBalloon`、`clampEdgeStretch` 两档（191）、`neckWidthClamp*`／`knotBeyondClamp*`／`nozzleTargetSqueezeCap`（215）、`deformationBrake` 与三代抓取衰减（151、204、214）、`perRegionRisk`。保留：子步固定顺序契约（§10.1）、`SolverOptions` 入口、快照字段。
- **R2 接触**：对可变形多边形用绕数做内外判定，配合现有 CCD；推开方向取一致侧成为结构。删掉 `earFixMode` 全族（209）、`earWrapMin*`（214）、解缠 25% 棘轮的启发式；刚体动量补偿（190）视 R1 结果决定去留。窗口与边界接触仍走 SDF，但修正量进 R1 的统一迭代而不是单独限幅。
- **R3 退避**：五条释放路径（压扁、挤压、遮盖、后层出生、仅移动一次）收成一个谓词「静息形状放回自由空间放不放得下」（对全部窗口的并集判，含缝宽对球宽），加时间滞回（现 0.35 s 停留）与空间滞回；门限从物理量（mm、s）推导，`crushReleaseMaxOverlap`／`squeezeReleaseMaxOverlap`／`freeSpan*`／`restShapeRelease*` 全部退役；退避进入用同一谓词取反加延迟。B16 的空致压集问题随之消失。
- **R4 结口**：结口后的三角与唇做成挂在颈端的近刚体（决策61 未充气态那套跟随的推广），有质量、可被推弯、不参与面积与压力；「结口之后不膨胀」成为结构。资产侧 `knotInset`／`tipSpan` 绝对尺寸（A3）在 R4 之后做。

### 5.2 非目标

不改 `WorldCommand`／`WorldSnapshot` 的既有字段（只许加）；不改 `.balloonmesh` v1.1 格式；不碰 `Sources/BalloonSpace/`（渲染、光照、菜单、设置）；不加新功能；不重写资产管线。

### 5.3 阶段与门

| 阶段 | 内容 | 过门条件 | 额度 |
|---|---|---|---|
| P0 基线冻结 | 把现有全部探针的七形状表（`press`、`neck_contact --knot/--corner`、`deflated` 七支、`notes_fold --sweep`、`ear_capture --sweep`、`retreat_flicker` 21 格、`liquid --drain`、`balloonc --knot-report`、密排 20／60／200 只每帧 ms）与 A 到 E 现输出存成「重构前基线」目录；写下**不变量集**：任何时刻无真自交、λ ≤ λ_max（不是 1.5 倍兜底线）、腔面积比在 [0.85, 1.05] 除主动放气、20 N 内陷 20 ± 1 mm、松手后系统总动能单调衰减到阈值以下、60 只密排 60 s 不发散 | 目录与不变量文档提交 | 150k 到 250k |
| P1 R1 | 新求解器挂在 `SolverKind.unified`，旧的保留为 `legacy`，同一世界可切换 | 统一态下 P0 全部表**不差于** legacy，限幅器清单在统一态一个不剩；**需求方看七形状三态离屏图与拖拽、挤压、放气录像后放行**（观感门） | 1.2M 到 1.8M |
| P2 R2 | 接触改绕数加一致侧，启发式删除 | `ear_capture --sweep` 96 例未分离 0、`notes_fold --sweep` 0 交错、两只放气球静置 600 帧路程 ≤ 50 mm、`--pressdrag` 七形状自交 0、守门不变 | 0.8M 到 1.2M |
| P3 R3 | 退避谓词加滞回 | `retreat_flicker` 21 格换层 ≤ 1 次每 30 s、缝隙场景最小面积比 ≥ 0.85、`RetreatCoverage`／`SqueezeRelease`／`RetreatRestore` 判据改写为不变量后全绿、C3 场景返回后 10 帧峰值位移 ≤ 10 mm | 0.4M 到 0.6M |
| P4 R4 | 结口近刚体 | `--knot-report` 七形状三角尺寸差 ≤ 1.3 倍、挤压三档结口宽增幅 ≤ +10%、极限充气与顶墙无内缩（C6 场景）、角落 112 例尖峰合计 ≤ 21 mm | 0.3M 到 0.5M |
| P5 收尾 | 删 legacy 与全部退役旗子；A 到 E 重建为新参考（重跑 JSON、按 §3.3 容差对照，逐条写明相对旧基线的宏观量变化：末态面积、时刻、能量）；§3.2 硬性规则改写；测试判据改成断言不变量；一条决策 | 全量 `test_fast.sh --slow` 0 失败；P0 各表齐 | 0.3M 到 0.5M |

每阶段一个 worktree 分支、一条决策条目、一次合并；阶段之间可以出包给需求方实测（P1 之后就值得出一版）。

### 5.4 纪律（重构与否都该做）

旗子设保质期：默认关的候选下一版不转正就删。门限一律用物理量表达并写明推导。测试判据断言不变量（不自交、面积比范围、能量不增、λ 上限），不钉具体实现数字；本轮 `ClickFlickerTests`、`WorldTests`、`EarCaptureTests` 的判据改动就是钉实现的代价。参数扫描只用于验证边界，不用于寻找设计。

### 5.5 与其他待办的关系

并入重构：A5、A7 物理路、B1、B2、B4、B5、B16、C1、C2、C3、C5、C6、C7。独立照做：A4、C4、A1、A2、A6、B6、B8 到 B13、B15 复测。A3 排 P4 之后。A7 渲染路可以先做（不动物理，重构后仍有用）。

### 5.6 风险

A 到 E 逐位不变必然作废，改为容差对照并记录宏观量变化；手感会变（20 N 内陷守门、拖拽跟随、挤压回弹都要重验，P1 观感门由需求方把关）；性能要守住密排 20／60／200 只每帧中位数不高于现值（统一迭代可能更贵，用收敛阈值换）；重构期间三块地方不接补丁，实测新问题先登记。
