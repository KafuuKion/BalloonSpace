# Q73单球尺寸接线

2026-09-26，分支`codex/v2-q73-size-2026-09-26`，基于Q71分支`2d7f4a3`。

## 已完成

需求方2026-09-26确认：单球滑块范围0.25到4倍，乘在全局与形状倍率之上；调整已出生气球时保持质心、相对标准气量比例和速度，当前几何整体同比缩放。右键「尺寸倍率」只修改右键点中的气球，可回到原倍率1。每只气球同时保存滑块倍率和实际有效尺寸倍率；恢复时按存档里的实际倍率重建网格与标准气量基准，即使其后全局或形状设置改变，旧球尺寸仍相同。旧存档两个键都没有时，按当前设置出生。存档字段用`Double?`容缺，未改存档版本号。

运行中改尺寸时，世界重建资产或程序网格与气量基准，绕原质心同比缩放每个顶点的位置，逐顶点保留速度；逐腔按新旧标准摩尔数及标准体积的比例转移混合气体、液体和未走完的充放气斜坡，保留各斜坡进度、自动充气状态与气嘴打结状态。当前资产拓扑若在运行中被换成不同顶点或区域，尺寸命令拒绝搬运，以免把旧顶点和腔内容错配；常规启动时资产固定，无此情形。

Q73原文称1.x已有单球尺寸滑块；本地仓库源码核查仅找到设置页的全局与逐形状倍率，旧右键菜单没有单球尺寸项。这个结论来自本地repo文件，与macOS读取其他应用资料的权限无关，本轮未操作其他应用。

## 视觉专用模式评估

需求方同日补充，希望可在真实尺寸缩放与仅观感尺寸缩放间选择，若后者难以可靠实现可略过。当前渲染、命中测试与物理接触共享世界快照的顶点；只放大画面而保留旧碰撞边界会让可见球皮穿过窗口、地面或其他气球，右键命中范围也可能与画面不符。给快照增加双份顶点并分别接到渲染与命中仍不能解决可见接触错位；让碰撞改按可见外形处理则已是物理缩放。本批按需求方授权略过视觉专用模式，保留真实物理缩放。

## 短门

首次结构检查：`swift test --filter 'PersistenceAndIPCTests|ContextMenuTests|CustomGasTests' -j 4`，76项0失败，约10秒测试加22秒首次编译。真实缩放首轮78项有2项失败：旧菜单条目枚举未包含新尺寸项，已修正；旧异步存档测试等待5秒时一次读取超时，同一命令此前通过。随后受影响复验：`swift test --filter 'SizeMultiplierTests|ContextMenuTests|PersistenceAndIPCTests/testWorldStateRoundTrip|PersistenceAndIPCTests/testSizeMultiplierRescalesOnlyOneBalloonAndPreservesFill|PersistenceAndIPCTests/testEffectiveSizeScaleSurvivesSaveAndRestore|PersistenceAndIPCTests/testOldSavedBalloonFallsBackToCurrentSizeSettings' -j 4`，39项0失败，约2.9秒测试。覆盖两球只改一球、质心与轮廓同比缩放、逐顶点速度、混气份额、未完成气量斜坡、相对标准气量、右键目标与倍率边界、旧存档、设置变化后的存档恢复。原始控制台记录在本机`/private/tmp/balloon-q73-gates.log`，工作分支未收录临时日志。

## 后续

完整App目检、2.x模型接线、长时序和全量红控按当前阶段策略延后。集成时需与Q71和其他App设置分支解决同文件改动。

## App侧融合检查点

同日把Q65慢动作分支`5bed203`融合到本分支。两支都从Q71检查点`2d7f4a3`分出，自动合并无文本冲突，`Localization.swift`同时保留Q73的尺寸菜单译文和Q65的慢动作说明。此分支现同时包含P3-J App首批的菜单去水内容物与换层同帧去重、Q71逐形状默认值和单球覆盖、Q73真实单球尺寸、Q65过载时放慢模拟时间。Q65现只完成第二项；静止岛休眠、可选削减迭代及性能阈值仍待后续批次。

这只是App侧与现有1.x产品内核的融合检查点，2.x的统一求解World尚未接到App。Q71滑块尚未映射到P3-D2b颈部局部充盈物理，Q73的单球尺寸命令也需在2.x世界接线时移植或适配；Q65的慢动作喂时接口需随2.x世界替换复核。不能把本次短门判作2.0.0产品验收。

融合短门：`swift test --filter 'ContextMenuTests|PersistenceAndIPCTests/testSizeMultiplier|PersistenceAndIPCTests/testShapeNeckSoftnessDefault|PersistenceAndIPCTests/testNeckSoftnessOverride|SizeMultiplierTests|PerformanceMonitorTests|SettingsTests/testPerformanceAction|SettingsTests/testShapeNeckSoftness|SameFrameSkipTests' -j 4`。首轮57项有1项旧性能监视测试失败：测试试图只把GPU读数降到阈值下，却仍读取测试进程的真实CPU占用，因此在实际CPU瞬时超过100%时会误判仍处于警报。给性能监视器增加可注入的累计CPU秒数读数，仅在该测试中固定为0；生产默认仍读实际进程CPU。复验57项0失败，约3秒测试；原始复验输出在本机`/private/tmp/balloon-q73-q65-integration-short-rerun.log`，Q65原分支的初始短门日志随合并保留。
