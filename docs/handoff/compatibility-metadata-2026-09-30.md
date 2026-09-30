# 2.0.0逐球颈部设置与充放气位置兼容修正

日期：2026-09-30。分支：`codex/v2-c2-g-integration-2026-09-27`。本记录只覆盖兼容合同与能力说明，构建、测试和产品验收由主执行者统一执行。

轨迹Release组合238项、1skip、0失败；静态边界框组合141项、1skip、0失败，覆盖Q71与maxFrame metadata兼容。Q65实现及11项sleep短门通过；211项旧组合里的nozzleFlow资格误判已修正，DockLayerObstacle3与插值门在该组合通过。Kernel双后端各59/59，337份活动red补丁静态预检通过，实际red尚未运行。

correct static-history 1200帧Release profile中4球均入睡，首球9.7333s、全睡10.6667s；全睡稳定帧p50为1/4 workers 3.28/3.96ms，稳定后0次island solve，过渡帧仍可能有3次solve。启动前3模拟秒p50为52.16/38.84ms且长尾明显。wall计时包含solver与archive，不是GUI FPS，不能声称60fps。此前1800帧gas-fixed、static-bounds、layout-energy启动profile均为每帧窗口appearance工况，不适用于静止窗口性能判断或并行收益结论；原始记录保留。产品island benchmark逐帧trajectory bit-exact；4独立球p50 13.54/8.53ms，4球连接岛21.57/20.62ms。实际solve counts见CSV，不据预测worker上界推断worker占用。

全产品缓存修正Release本轮601项、72项跳过、21项失败；失败均为图标/Metal renderer nil或PatternCanvas写入用户Application Support被sandbox拒绝，不是物理断言。BalloonSleep12/12通过，StartupPlacement旧门通过；Dock新门是否包含在本轮编译产物尚待核实。static-history定向门旧日志20项、1skip、1failure，唯一失败的quietSeconds=0断言已改为h=0.0041667s，待主执行者重跑。Q65用户命令仍全局唤醒，2.1局部唤醒尚未实现。全量slow、实际red、修正后新构建/profile、实际startup FPS、新正式包及实机验收未完成；未正式发布。

证据：[1200帧profile](../../data/investigations/startup-2026-09-30/profile-static-history-1200-summary.json)、[sleep phase](../../data/investigations/startup-2026-09-30/profile-static-history-1200-sleep-phase.json)、[20项定向测试](../../data/investigations/startup-2026-09-30/release-static-history-tests.log)、[全产品Release日志](../../data/investigations/startup-2026-09-30/release-product-and-sleep-cache-fixed.log)、[island汇总](../../data/investigations/island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711-summary.json)、[island逐帧CSV](../../data/investigations/island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711.csv)。

## 合同依据

- `docs/requirements-open-questions.md`的Q71（逐球颈部柔软度）明确规定出生时复制形状默认值，已有球不随后续默认变化，单球覆盖值随存档保留，清除覆盖值后恢复该球出生默认值。时序物理须等局部充盈接入验证，滑块不得改变标准态与max态参考形状。
- Q82（局部充盈内部通道）的相关裁决只覆盖隔离分配层验证方向，未证明默认产品支持光标局部源。`docs/handoff/agent-session-2026-09-29-changes.md:252`起的发版披露仍要求局部充盈实验默认关闭。
- `docs/handoff/release-contract-audit-2026-09-30.md`指出未找到用户接受拒绝合法旧颈部覆盖存档或强制替换持久位置设置的记录。修正不把这些变化写成历史上用户已接受的披露。

## 本轮自主决定与实现

1. 逐球保留`neckSoftnessDefault`（出生默认值）及`neckSoftnessOverride`（覆盖值）。初始构造缺少默认值时只复制一次当前形状默认，之后读取逐球字段。新增球在实际出生时复制默认值；恢复命令保留存档字段；尺寸变更保留逐球字段；`applySettings`接受形状默认设置变化，但不覆盖已有球字段。
2. 固定场景支持`setNeckSoftnessOverride`更新或清除保存值，仅改元数据，不调用颈部时序物理，不重置球形或气量。合法恢复元数据为有限的0至100值；非法NaN、无穷和越界存档仍拒绝。命令与原1.x合同一致，对有限越界覆盖命令夹到0至100。
3. 2.x存档不再因合法覆盖值或不同于当前设置的出生默认值而拒绝恢复或写回。混合气体组分、总气量和连接仍走原有恢复路径，元数据不触碰这些路径。
4. 颈部滑块、数值框和使用默认值入口禁用，继续显示已有数值。文案改为「颈部充气时序暂不可调节，已有设置会保留」，移除「物理效果将在2.0.0接入」的版本承诺。形状默认颈部柔软度同样禁用并显示说明。对应设置组恢复默认不清空这些当前不可调整的保存值。
5. 默认2.x模型接受nil或有限光标坐标的充气/按住充气命令，并继续按当前全身统一气体模型执行。不增加位置到局部源的物理映射，未知ID、删除中的目标、NaN或无穷坐标仍拒绝。该有限兼容由主执行者依据本轮自主授权作出，不能写成用户此前接受局部效果退化。
6. 默认2.x设置页禁用充气位置、放气位置和自动充气位置Picker，继续显示持久值及「当前均匀充放气；局部充放气暂不可用」。对应设置组恢复默认不改变当前不可用的持久位置字段。显式`--legacy-world1-backend`仍保留1.x位置调整入口。
7. AppDelegate由主执行者负责：初始化与动态`applySettings`共用candidate本地nozzle兼容副本，不修改SettingsStore或用户持久位置。`World2ProductProbe.makeGasSettings`的现有位置限制不变。

## 修改文件

- `Sources/BalloonWorld2/World2FixedScene.swift`：逐球元数据保存、出生/恢复/设置/快照合同和有限光标兼容校验。
- `Sources/BalloonSpace/WorldPersistence.swift`：只修改颈部元数据验证和恢复参数，保留主执行者已有存档快照复用、启动归一化及并行参数修改。
- `Sources/BalloonSpace/ContextMenuController.swift`、`Sources/BalloonSpace/SettingsTabs.swift`：禁用入口、显示能力说明、保持不可用设置。
- `Tests/BalloonWorld2Tests/FixedSceneFrameTests.swift`：新增出生默认跨设置/清除覆盖/恢复/尺寸变更/原子拒绝，以及finite cursor与nil完整Frame等价验证；原合法cursor拒绝断言改为无效坐标拒绝。
- `Tests/BalloonSpaceTests/PersistenceAndIPCTests.swift`：原合法覆盖值拒绝用例改为不同出生默认与覆盖值、混合气体逐组分气量、气球连接的两次存档往返；增加无效元数据拒绝。

## 实现时的验证状态快照（已被上方当前状态更新）

- 本段记录当时仅完成源码核对和`git diff --check`的状态；Q71相关门已由后续Release组合运行并通过，见本节上方。
- 默认模型未接入颈部时序、位置局部充放气。局部充盈实验默认关闭，核心物理与实验阈值未改。
- `World2FixedScene`的合法元数据保存不承诺从旧存档重建旧膜形动态速度，沿用现有存档恢复合同。
- Notes交错后慢移仍排在2.1之后并需再经确认，本修正没有提前执行该专项。

## 单帧位移上限兼容补充

2026-09-30追加时的实现说明。依据`docs/handoff/v2-world-phase3-design-2026-09-23.md:703`及`docs/v2-vs-v1-differences.md`的「设置-2」，`maxFrameDisplacement`在2.x只为Codable兼容保留，不执行1.x位移夹取。该修正后的静态边界Release组合已包含metadata兼容门并通过。

本轮决定保留原持久字段和值，默认2.x下禁用「单帧位移上限」滑块，设置组恢复默认也不修改该字段。说明改为「当前物理模型不使用单帧位移上限，已有设置会保留」，补齐英文及日文翻译。显式`--legacy-world1-backend`保留原可调入口、原生效说明和恢复默认行为。

`World2FixedScene.applySettings`接受该字段的合法元数据变更，合法范围与界面1至1000mm一致，即0.001至1.0m，且必须为有限值。它随scene保留的`PhysicsSettings`更新，不进入World求解、速度帽或搬点。非法值仍拒绝整个命令批次。scene的设置读回仅增加模块内`private(set)`可读性，用于核查该字段已保留；不开放外部改写。

新增`FixedSceneFrameTests.testLegacyFrameDisplacementMetadataUpdatesWithoutChangingWorldFrames`：四档包含范围端点的元数据变化与默认场景物理Frame逐位精确对比，同时检查保存设置的Codable往返。NaN、正负无穷、负数、0和范围外值拒绝后，scene物理快照及保留设置应完全不变。此门已在`release-static-bounds-tests.log`运行并通过。

Q65逐球休眠已完成实现并通过11项Release专门短门。核心数学World默认关闭休眠，以保留既有awake与红控参考路径；产品2.x权威入口按用户偏好映射为默认开启、默认3秒，设置页显示可调项。显式legacy后端仍隐藏该控制。首轮211项组合里产品桥测试因潜在nozzleFlow误判失败，eligibility判定已修正且11项短门通过。此前1800帧profile已完成但使用每帧新appearance的fixture，不能据此判断实际存档休眠资格或CPU收益。StartupRecovery已修窗口历史，仍待新构建/profile与实机startup FPS验收；不能宣称性能收益或60fps达标。Q79不替代Q65。本段之前关于核心默认off及产品映射未完成的描述已过时。
