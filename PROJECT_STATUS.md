# BalloonBoard 项目状态

更新日期：2026-09-15（第九次更新：按需求方审核修正气嘴口径与未充气形态、Q41尺寸倍率入内核、Q40确认；资产与预览重生成待复审）

## 当前阶段

2026-09-14到15，核心模块agent（开发代理模式）完成P1本机验证、P1.3到P1.10、P2核心与外围（`balloonc`）、P3核心与App接入、P6核心与Q31实测。六个形状的`*.balloonmesh`与预览已生成待需求方审核；`treble`待美术覆盖。下一步由开发代理（P3外围Metal、资产接入App、P4、P5、P6其余）与美术代理（覆盖与素材）并行，启动提示词见`docs/handoff/`。

P1完成，P2核心（`BalloonMeshKit`）完成，P3几何层核心（`BalloonMeshBuffers`、资产接入世界）与App接入（软体世界驱动、`DisplayManager`、`LayerManager`三层表面与`CAMetalLayer`、占位绘制）完成，P6核心（`WindowTracker`事件模式与轮询、线程CPU计量、退避经快照层级接入双层迁移）实现完成、事件模式待授权实测。`Sources/BalloonCore/`已含完整软体世界`PhysicsWorld`（开发指引10.1契约，v1.0冻结）、气体网络、附着与连接、层级分组碰撞、退避状态机、密排基准工具；`swift test --disable-sandbox`48项全部通过（本机debug约12 s）；Swift参考试验A到E与Python逐位一致（`data/tests/p1-reference-comparison.md`，67项通过）；20只、60只、200只密排60 s试验已实测（`data/perf/dense-pack-summary-2026-09-15.md`）。`Sources/BalloonMeshKit/`已含资产管线核心（重采样、划分、三帧形态、面积表、三角化与均值坐标、`balloonmesh`v1.1结构与加载），6项测试通过（含加载后60 s悬停）；`WorldCommand.registerMesh`让世界按资产出生，`BalloonMeshBuffers`输出每帧顶点缓冲（内部顶点均值坐标、λ截断、窗口外投影）；总计56项测试通过。App已改为软体世界（物理线程60 Hz、追踪线程、主线程按显示刷新把快照交给`LayerManager`），`.app`烟雾测试6 s存活；窗口追踪轮询模式线程CPU实测7.7%单核，事件模式需需求方授权辅助功能后运行测量命令（见「等待用户确认的事项」）。下一步：模块开发agent接Metal渲染管线（消费`BalloonMeshBuffers`与`LayerManager.metalLayer`）、P4交互、P5设置与`balloonc`外围；核心模块agent待事件模式实测后定默认追踪模式、做多Space与全屏可见性策略（Q34）；模块开发agent可按指引第9节领取P2外围（`balloonc`）、P4、P5（见「后续入口」）。

## 本次产出（2026-09-14，核心模块agent，开发代理模式）

1. 本机首跑：Swift 6.3.3工具链，`swift test`一次通过；`swiftc -O`跑出对照JSON并生成`data/tests/p1-reference-comparison.md`（67项通过，与Python相对偏差1e-8量级）。
2. P1.3剩余：圆角矩形窗口接触接入世界（SDF逐顶点接触加库仑摩擦，含采样间扫掠与深穿透速度上限）；固定顺序中的附着约束位。
3. P1.4：`GasMixture`物种记账、`GasNetwork`（单次与大幅充放气斜坡、自动充气、球皮与气嘴漏气、过充恢复、喷射与推力、K×K线性化隐式流动、喉道施加压差）、`LinearTransition`与`EnvironmentTransition`（气压、重力、柔软程度、介质密度按过渡时长线性过渡）。产品类`GasNetwork`复现试验B三个时刻在±1 s内。
4. P1.5剩余：液体静压（液面求解、闭合弦承压、净力等于液体重量到1e-3）、广域横向吸引；刚体模式（冻结面积、β=1）与零张力模式接入。
5. P1.6：`PhysicsWorld.step`契约实现（命令、设置过渡、子步固定顺序、边界、窗口、气球间接触、附着、退避、移除、快照）；旧`PhysicsWorld`改名`LegacyPhysicsWorld`，App与测试同步；Spike A的5项回归以米单位与命令接口迁到`WorldTests`并全部通过；另加确定性、出生规则、数量上限、暂停、设置过渡、快照字段测试。
6. P1.7：`SoftAnchor`、`PointAttachment`（抓住、贴住，刚体响应，追赶限速）、`RubberBand`（单向、XPBD柔度1/k）、`SharedNozzleNode`（限速靠拢后硬合并，质量相加）、打结与自动解结（Q24，只在跨过1%瞬间触发一次）。
7. P1.8：`SpatialHash`、`ContactSolver`（按层级分组、顶点对胶囊取最近特征、自碰撞对称推开、库仑摩擦、修正限幅、共享气嘴邻域排除）、深度重叠整体分离；两球正碰动量守恒到1e-6，不同层级零接触。
8. P1.9：`balloonbench`可执行目标（release构建，20/60/200只密排60 s，逐帧csv与汇总Markdown写`data/perf/`）；结论见下节。
9. P1.10：对照报告生成流程写入指引11节；试验B的XCTest恢复60 s全程。
10. P2核心（2026-09-15）：`BalloonMeshKit`库目标（划分、三帧、面积表、三角化、均值坐标、资产结构与加载），`SoftBalloon`多环与三帧混合形状匹配；6项测试；文档见指引4.1决策39、40与10.3、技术架构第6节v1.1。
11. P3几何层核心（2026-09-15）：资产类型移入`BalloonCore`（`MeshAsset.swift`），`WorldCommand.registerMesh`与按资产出生，`BalloonMeshBuffers`（指引10.2 v1.0）；`WorldMeshTests`2项。
12. P3接入与P6核心（2026-09-15）：`Sources/BalloonBoard/`重写为软体世界驱动（`AppDelegate`物理线程与快照交接、`DisplayManager`、`WindowTracker`独立线程含辅助功能事件模式与CPU计量、`LayerManager`三层表面与`CAMetalLayer`加CoreGraphics占位绘制），Spike A的`OverlayCoordinator`移入`__deprecated/`；`--measure-tracking`测量模式；`Info.plist`版本0.4.0、bundle id去掉spike-a、打包脚本加ad hoc签名（改Info.plist后未重签会被系统以签名无效杀掉）；Q34首发策略落地（不进原生全屏Space、锁屏与休眠暂停，指引4.1决策42）。实测：轮询7.7%单核（`data/perf/tracking-polling-2026-09-15.csv`），事件模式未授权时回退轮询8.0%（`tracking-event-2026-09-15.csv`）。
14. P2外围与资产（2026-09-15）：`Sources/balloonc/`（SVG解析、合成气嘴颈、预览PNG、覆盖JSON、报告、`--trace`），`Resources/meshes/`六个资产，`data/assets/preview/`七个形状各四张预览（treble的预览为失败前的划分与形态，供参考），`data/assets/balloonc-report.md`。指引4.1决策43到46。
15. 环形资产稳定口径与内核修复（2026-09-15）：管状体积映射、每腔自洽的n_std与n_max、扇区极限0.9λ_max、整环簇与直接链路；喉道λ求根小压差误取高分支与区域周长未初始化两处缺陷修复（Python参考同步），56项测试通过，参考对照68项通过且输出逐位不变。指引4.1决策47、48。
16. 球皮厚度因子（需求方2026-09-15提出）：`Region.thicknessScale`、气嘴自动定厚、资产与覆盖字段；`treble`探索方案写入指引4.1决策49与Q41。
17. 其他（2026-09-15）：Q37默认值、主显示器默认、打包签名designated requirement、Q31事件模式实测0.89%（指引4.1决策50）；启动提示词拆为`docs/handoff/startup-prompt-dev.md`与`startup-prompt-art.md`；项目文档去掉具体代理产品名（平台中立），旧启动提示词移入`__deprecated/docs/handoff/`。
18. 审核修正（2026-09-15，需求方审核round极限与bunny、rabbit-cookie未充气预览后）：气嘴改为厚度决定λ_std（默认厚度4，极限37 kPa下颈只鼓起一成，round极限的连接处收窄消除）；未充气松弛保留形状匹配（bunny、rabbit-cookie未充气成为等比缩小的剪影）；喉道面积表容差10%；六个资产与预览重生成。指引4.1决策51、52。
19. Q41尺寸倍率入内核（`PhysicsSettings.shapeSizeScale`、`MeshInstantiation.makeBalloon(sizeScale:)`），Q40确认为秒数输入；决策53。
20. 设计留存（未实现）：逐边厚度场（气嘴过渡带平滑、甜甜圈极限孔洞收小）见决策54与Q42；区域λ_std按压力一致推导见Q43。
13. 文档：开发指引v1.3（4.1第二批文件表、决策8到38、10.1契约v1.0冻结记录、11节命令）、算法设计v1.4（第6节Swift复现列、5.2漏气推力修正、5.6接触补充、7.1实测）、技术架构（模块对应、测试策略、P1完成）、口径清单H节Q36、Q37、`PROJECT_MAP.md`。

## 密排试验与耗时（P1.9实测）

机器与构建：MacBook Air（Apple M5，10核，16 GB），macOS 26.5.1，`swift build -c release`；60 Hz tick、4子步；场景为13.6英寸屏幕1:8等效区域2.317 m × 1.506 m，默认设置（重力、浮力、阻力、摩擦80/60）。逐帧数据`data/perf/dense-pack-<N>-2026-09-15.csv`，汇总`data/perf/dense-pack-summary-2026-09-15.md`，生成工具`Sources/balloonbench/main.swift`。

| 气球数 | 填充率（标准面积/区域） | 每帧中位数（ms） | 99分位（ms） | 最大（ms） | 峭壁数（>16.7 ms） | 单核占用（平均/16.7 ms） | 全程最大边λ | 末帧动能（J） | 末帧最大顶点速度（m/s） | 末帧总面积/标准面积 | 接触档位 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 20 | 0.42 | 1.440 | 1.972 | 3.386 | 0 | 8.8% | 6.912（出生推开瞬态，λ_max×1.2 = 6.967以内） | 3.435e-04 | 0.225 | 1.000 | 完整（顶点对胶囊 + 深度重叠分离） |

| 60 | 1.26 | 3.254 | 4.447 | 8.764 | 0 | 19.8% | 6.026 | 2.030e-01 | 0.818 | 1.000 | L3自动（超容量，整体分离与包围圆边界） |

| 200 | 4.19 | 11.593 | 14.656 | 37.472 | 9 | 69.6% | 6.026 | 1.224e+00 | 0.847 | 1.000 | L3自动 |

结论：三种规模60 s均无发散，边λ与动能满足P1.9口径；60只与200只在13.6英寸等效区域内本就超容量（Q19），按开发指引4.1决策35自动进入L3（气球间与边界都按包围圆整体处理），互相嵌入地挤着而不塌缩。耗时方面：P1只做了候选生成与气体读数复用两项优化，20只每帧1.440 ms（约8.8%单核）高于算法文档7.1「<3%」的估算，200只11.593 ms接近16.7 ms预算且有9个峭壁；`sample`显示接触候选生成仍是最大项，其次是每子步3次而不是1次的A_eq求解（气体网络读数与面积约束各算一次）与快照生成，优化项已列入状态文件「后续入口」。留档：`data/perf/before-csr-hoist/`是L3边界整体化与热循环优化之前的一轮，其中200只在60 s内被逐顶点墙接触压扁到总面积0.4%，是决策35的依据。

## 测试记录

- 2026-09-15 11:05 `swift test --disable-sandbox`：56项通过，26.1 s（气嘴厚度口径、未充气形状匹配、尺寸倍率）；`compare_reference.py`68项通过，参考输出除耗时字段外逐位不变。
- 2026-09-15 11:02 `balloonc --all`（release）：六个形状生成，treble仍失败（同上）。
- 2026-09-15 10:32 `swift test --disable-sandbox`：56项通过，24.5 s（含环形口径、厚度因子与两处修复）；`compare_reference.py`68项通过，`swift-reference-run-2026-09-15-local.json`除耗时字段外与上一版逐位相同。
- 2026-09-15 10:31 `balloonc --all`（release）：round、heart、bunny、donut、notes、rabbit-cookie生成，treble失败（`areaTableNotMonotonic(region: "s0", index: 33)`，见Q41）。
- 2026-09-14 20:21 `swift test --disable-sandbox`：12项通过（首次本机运行，含参考对照）。
- 2026-09-15 09:21 `swift test --disable-sandbox`：56项通过，17.6 s；`compare_reference.py`67项通过，`swift-reference-run-2026-09-15-local.json`与09-14逐位相同。
- 2026-09-15 09:08 `swift test --disable-sandbox`：56项通过，17.8 s（新增`WorldMeshTests`2项）。
- 2026-09-15 09:01 `swift test --disable-sandbox`：54项通过，17.1 s（新增`MeshKitTests`6项）。
- 2026-09-15 08:33 `swift test --disable-sandbox`：48项通过，12.6 s（`LegacyPhysicsWorldTests`5、`ReferenceExperimentTests`7、`ShapeBuilderTests`2、`GasNetworkTests`11、`ContactTests`4、`HydrostaticsTests`3、`AttachmentTests`5、`WorldTests`11）。
- 2026-09-14 `scripts/dev/compare_reference.py`：67项通过（`data/tests/p1-reference-comparison.md`），试验A到E与Python参考逐位一致。

## 需求方已确认的关键决策（2026-09-14，两轮）

- 2D体积映射与「mL」口径采用设计建议；20次到标准只是参考值。
- 柔软程度=100为零张力模式；柔软程度=0为球皮完全坚硬，充放气只改内压不改外形。浮沉后果按模型自然结果：浮力不变、气体质量改变，打气变重、放气变轻（设计v1.1曾把方向写反，v1.2已更正）。
- 需求4.2.2.1的曲线是气球内压曲线；未来曲线工具编辑单调张力律并预览压力曲线。
- 腔级均匀、腔间梯度的粒度可接受。
- 液态水按等体积替换；环境为水时接受强浮力与强阻力。
- 退避0.16 s门限保留，数值可调。
- 摩擦映射、时间速度子步上限、显示比例依据、气嘴区定义、连接与绑定实现均采用设计建议。
- 未充气与极限形态由管线生成、美术审阅；donut孔不闭合。
- 第三轮（Q18）：12英寸气球平铺实测全长13.5 cm、主体7.5×7.0 cm；约定「12英寸」为主体标准剪影宽（对平铺宽7 cm），极限主体宽16英寸。据此λ_std = 4.354、λ_max = 5.806、t0 = 0.271 mm，标准压差4.1 kPa，默认单次充气771 mL，全部试验重跑结论不变（算法文档附录E）。
- 需求内部不一致C1到C5全部确认，C3「后方」为笔误，C5性能口径同意修改。
- 第二轮：不同层级气球不互碰，超容量允许互压；「大幅变更过渡时长」设置项默认与最低0.5 s、无上限，「单次充气平滑时长」设置项默认0.1 s；新气球标准气量、无窗口占据处随机出生、零初速；贴住不锁定转动；完全放气后自动解结；Q25到Q30采用设计建议。
- 提交到Git，不push；开发计划确认，暂不执行。
- 第四轮（Q31到Q35）：辅助功能权限走「说明后弹窗、拒绝退回轮询、设置内再授权」，若实测事件模式CPU明确更低则默认事件模式；「所有窗口」过滤做成按类别勾选的设置项，默认值按建议；基准机、规模、显示器上限、刷新率按建议；多Space与原生全屏按建议，Stage Manager当前不做专门适配；首发含气球间光照，窗口采色为后续可选。
- 开发分工：核心模块由设计本方案的agent（核心模块agent）开发，其余模块在核心接口稳定后由模块开发agent接手；接口契约见开发指引第10节。

## 数值试验结论（`scripts/physics/xpbd_ring_experiment.py`，60 Hz × 4子步，每子步1轮，v1.3实测标定参数）

- A 单腔逐次充气：virial压差与解析球压差偏差≤0.12%；平衡压差、virial、气体定律逐位一致；腔内λ均匀。
- B 顺序充气（两叶腔 + 喉道区）：左腔5.4 s、右腔12.8 s达标准面积60%，喉道区拉伸在两次跳变之间上升，最终三区域压差相等。顺序由气路决定，不需要按区域调材料。
- C 双墙挤压到直径46%：面积守恒94.2%（其余为气体压缩），气球被压成竖长条上伸；逐边λ可超出λ_max（钉住接触带导致），已口径化为渲染截断。
- D 环境气压1 s内降到50 kPa / 10 kPa / 1 kPa / 0：全部稳定停在极限之下；瞬跳瞬态0.17 m/s。
- E 气量一步到位对比过渡：一步到位4到37 m/s；0.5 s过渡下最大1.16 m/s（放气到未充气），开发指引容差定为1.5 m/s。
- 排除方案与失败机理：逐边非线性张力约束、腔级周长约束、喉道区带面积约束、等效球深度用于细管、单角点簇耦合、非加权或不去动量的形状匹配、用当前面积代入气体定律作读数。

## Swift内核对照结论（2026-09-14，本机swiftc -O；首轮在线编译器结果保留在`data/tests/swift-vs-python-2026-09-14.md`）

- A到E全部指标通过开发指引3.3容差；与Python相对偏差1e-8量级（逐位一致，受传回时8位有效数字裁剪限制），说明Swift是Python v5的逐步等价实现。P1第二批对`SoftBalloon`与`Region`的全部改动都保持了这一等价性（新增能力默认关闭或不影响试验路径；决策1记录了一次偏离与撤回）。
- 性能（MacBook Air M5，`swiftc -O`）：64顶点单腔每子步约8 µs（Python 281 µs），试验B（90顶点、3区域、每子步4次平衡压差求解）60 s共14400子步0.26 s。世界层每帧耗时见「密排试验与耗时」。
- 3.3表C行阈值0.97与Python参考0.9425不符，已修正为0.93并说明原因。

## 当前结论

- 产品整体可实现。P1软体世界在20只、60只、200只密排下均无发散（数字见「密排试验与耗时」）；P1实现未做性能优化，20只时的每帧耗时高于设计7.1的估算，优化方向已列出（每子步只解一次A_eq并复用、Newton替代40轮二分、接触候选按需重建、L1休眠）；200只密排必然深度重叠，靠整体分离维持不发散，是否自动降级由P6性能监视决定。
- 形状匹配是本方案唯一的形变刚度与稳定性来源，β不得低于0.01；此外P1增加的稳健性措施（深穿透速度上限、最近特征接触、修正限幅、深度重叠整体分离、附着刚体响应与限速、气嘴质量共享与刚度倍率、喉道目标限幅）每一项都对应一次本机复现的爆散，见指引4.1决策8到38，不要在优化时移除。
- λ_std、λ_max、t0已按实测标定；剩余推测参数C1、C2只影响压差绝对量级（现4.1 kPa），必要时按比例调C1。

## 等待用户确认的事项

1. Q31已实测（事件0.89%对轮询7.7%单核），默认事件模式；Q36、Q37已由需求方确认（Q37定为过充60 s回到标准、后方90%、前方10%，已写入默认值）；决策1到42已阅接受。Q39到Q41已登记在`docs/requirements-open-questions.md`，新问题从Q42起编号（Q38见口径清单）；接口变更请求从IF-1起编号。
2. 需求方2026-09-15要求早期测试App只在主显示器显示，已作为App默认（`DisplayManager.selection = .mainOnly`），多显示器五模式由P5设置接入时替换。
3. 核心模块agent在P1到P6中自行做出的决策1到42列于指引4.1，其中改动设计口径的有：决策10（喷射推力按质量分摊、漏气推力量级修正）、14（腔间流动按子步）、30（深度重叠整体分离）、31（每tick出生2只）、33（喉道目标限幅）、35（超容量层自动进入L3整体分离）、38（气嘴不并入主腔簇）；请需求方过目。
4. 复审（2026-09-15第二轮）：round极限（连接处收窄已消除，主体梨形收进颈部）、bunny与rabbit-cookie未充气（不再扁长）、donut极限（孔洞仍随整体放大，Q42方案待实施）；treble未收敛未审。其余同下。
5. 美术素材待审（人工审核）：`data/assets/preview/<shape>-{regions,deflated,standard,max}.png`（七个形状）、`data/assets/balloonc-report.md`、`Resources/meshes/*.balloonmesh`（六个）。重点：合成气嘴颈的粗细与长度（Q39）、bunny与rabbit-cookie的末端喉道合并是否符合意图、donut极限时孔仍开、treble失败现象。需要调整时由美术代理写`balloon-assets/overrides/<shape>.json`后重跑（提示词`docs/handoff/startup-prompt-art.md`）。
6. Q40、Q41已确认（秒数输入；接受差异并加按形状尺寸倍率，已入内核）；Q42（甜甜圈极限孔洞）、Q43（区域λ_std按压力一致推导）待观察。
7. 可选：把Q18的两张平铺照片放入`data/physics/measurements/`留档（目前只有读数留档，照片未存为文件）。
8. 可选：`.git/__stale/`若仍存在可删除（本机git不再产生残留锁文件）。

## Spike A历史结论（2026-09-13，保持不变）

- v0.1：窗口交互、受压退避、恢复、无录屏指示器四项通过；10 Hz采样下快速拖窗误退避；菜单栏图标不显示。
- v0.2：30 Hz追踪、采样间扫掠碰撞、持续受压0.16 s后退避通过；Dock退出有效；菜单栏仍无图标。
- v0.3：固定宽度状态栏图标仍不可见；根因未定；按用户决定暂停排查，待按需求构建App后集中处理。
- 自动验证：`swift test --disable-sandbox` 5项通过；v0.3编译、打包、3秒启动烟雾测试通过。

## 后续入口

1. 开发代理（启动提示词`docs/handoff/startup-prompt-dev.md`，先读指引第1节清单）：P3外围Metal渲染管线（消费`BalloonMeshBuffers`与`LayerManager.metalLayer`，替换CoreGraphics占位层）；资产接入App（读`Resources/meshes/*.balloonmesh`、`WorldCommand.registerMesh`、按形状出生）；P4交互与菜单；P5设置与持久化（含多显示器五模式替换当前的主显示器默认、追踪模式设置、Q40滑杆刻度）；P6其余（多显示器区域、`PerformanceMonitor`、性能警报后行为、Dock与菜单栏图标、登录项）。契约见指引10.1到10.4，不改物理算法；改`BalloonCore`必须重跑测试与参考对照。
2. 美术代理（启动提示词`docs/handoff/startup-prompt-art.md`）：`treble`覆盖试验（厚度因子、扇区数、孔大小）；复核六个形状预览与合成颈；装饰层素材与坐标约定；整理审核页交需求方。审核由需求方本人进行。
3. 核心模块（按需）：逐边厚度场（指引4.1决策54：气嘴过渡带平滑、孔环加厚让甜甜圈极限孔洞收小，Q42）；若美术覆盖无法让`treble`稳定，按决策49的内核候选处理（面积约束近λ_max有柔度或面积目标取膜边上限）；P1遗留优化项（A_eq每子步一次并复用、Newton替代40轮二分、接触候选按需重建、L1休眠）在P6性能监视给出数据后再做。
4. P7光照最后；菜单栏图标问题在P6集中排查。

## 接口变更请求

（空。模块开发agent按指引10.5在此登记IF-1起的条目。）

## 源代码管理状态

Git仓库，默认分支`main`。2026-09-14的设计文档、数据、脚本、状态文件、P1第一批与第二批源码均已提交到本地仓库（a41b8a7起），未push。开发代理模式在Mac本机运行git，不再产生沙箱残留锁文件；早先沙箱阶段挪到`.git/__stale/`的残留若仍在可直接删除。2026-09-15第二批（balloonc、资产、环形口径、厚度因子、提示词、平台中立）已提交，未push。
