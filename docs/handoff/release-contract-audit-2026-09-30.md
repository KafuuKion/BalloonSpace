# 2.0.0未完成事项与兼容合同核对

日期：2026-09-30。依据9月27日至9月30日交接及当前`World2BackendCandidate`、`WorldPersistence`、`World2FixedScene`源码只读核对。文中「未找到接受记录」表示指定资料范围没有明示接受，不替用户作决定。

轨迹Release组合238项、1skip、0失败；静态边界框组合141项、1skip、0失败，覆盖Q71与maxFrame metadata兼容。Q65实现及11项sleep短门通过；211项旧组合里的nozzleFlow资格误判已修正，DockLayerObstacle3与插值门在该组合通过。Kernel双后端各59/59，337份活动red补丁静态预检通过，实际red尚未运行。

correct static-history 1200帧Release profile中4球均入睡，首球9.7333s、全睡10.6667s；全睡稳定帧p50为1/4 workers 3.28/3.96ms，稳定后0次island solve，过渡帧仍可能有3次solve。启动前3模拟秒p50为52.16/38.84ms且长尾明显。wall计时包含solver与archive，不是GUI FPS，不能声称60fps。此前1800帧gas-fixed、static-bounds、layout-energy启动profile均为每帧窗口appearance工况，不适用于静止窗口性能判断或并行收益结论；原始记录保留。产品island benchmark逐帧trajectory bit-exact；4独立球p50 13.54/8.53ms，4球连接岛21.57/20.62ms。实际solve counts见CSV，不据预测worker上界推断worker占用。

全产品缓存修正Release本轮601项、72项跳过、21项失败；失败均为图标/Metal renderer nil或PatternCanvas写入用户Application Support被sandbox拒绝，不是物理断言。BalloonSleep12/12通过，StartupPlacement旧门通过；Dock新门是否包含在本轮编译产物尚待核实。static-history定向门旧日志20项、1skip、1failure，唯一失败的quietSeconds=0断言已改为h=0.0041667s，待主执行者重跑。Q65用户命令仍全局唤醒，2.1局部唤醒尚未实现。全量slow、实际red、修正后新构建/profile、实际startup FPS、新正式包及实机验收未完成；未正式发布。

证据：[1200帧profile](../../data/investigations/startup-2026-09-30/profile-static-history-1200-summary.json)、[sleep phase](../../data/investigations/startup-2026-09-30/profile-static-history-1200-sleep-phase.json)、[20项定向测试](../../data/investigations/startup-2026-09-30/release-static-history-tests.log)、[全产品Release日志](../../data/investigations/startup-2026-09-30/release-product-and-sleep-cache-fixed.log)、[island汇总](../../data/investigations/island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711-summary.json)、[island逐帧CSV](../../data/investigations/island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711.csv)。

## 2.0.0仍需完成或复核

- 启动与运行稳定性：构建`7385653`报告`world2Authority=not-published`和`outerBudgetExhausted`是修正前的历史快照。当前诊断、启动恢复、锁屏节能及Dock相关组合用例通过；实机验收仍未完成。
- 性能：此前Accelerate/portable及1800帧启动profile均为窗口每帧appearance工况，不用于真实静止窗口的性能/并行结论；详情见本节当前状态。StartupRecovery修正后的新构建/profile与实际startup FPS尚待验收，不能宣称性能已好或达到60fps。
- 发版验证：无新正式产品包。轨迹Release组合238项、1跳过、0失败；静态框组合141项、1跳过、0失败；Q65专门短门11/11通过。尚需活动红控fast、慢回归、StartupRecovery窗口历史修正后的新profile与实际startup FPS验收、新包核验及实机验收。依据：[sleep短门](../../data/investigations/startup-2026-09-30/release-sleep-gas-eligibility-tests.log)、[轨迹组合](../../data/investigations/startup-2026-09-30/release-trajectory-combined-tests.log)、[静态框组合](../../data/investigations/startup-2026-09-30/release-static-bounds-tests.log)。
- App可见行为与历史存档：Q71 override和cursor位置描述见下方「修正前历史」部分，不是当前实现缺口。当前行为与测试状态以兼容修正记录及最新组合日志为准。

## 已有明确接受的2.0.0披露

9月29日交接记录明示需求方采纳Q82路线A和N4/F4路线A，并批准2.x作为App默认权威循环及将极端多球密排算力上限列入披露。汇总的五项披露是：Q82极深自身接触放气尾段失败且实验默认关闭；标准盖板工况F4连续24段冻结门未触发；RA21红控已知失配；极端多球密排单核算力上限；G抓取参数仍为研发暂用值且2.0.0不含液体水。依据：`docs/handoff/agent-session-2026-09-29-changes.md:111-114,151-155,252-265`；最新接手清单复述Q82、F4及2.x权威循环接受：`docs/handoff/agent-startup-2026-09-28.md:38-41`。

以上接受只覆盖这些列明披露，不等于接受其它兼容性变化、实机问题或未通过验证。RA21的接受记录是9月29日历史裁定；337份补丁dry-run和旧实机问题均为历史证据，不替代当前组合测试与验收。最新回归和产品状态以本文件开头的当前状态、主交接及调查README为准。历史候选包交付记录不能覆盖当前无新正式包的事实。

## 修正前历史：旧存档Q71 override与充放位置

### 非nil neckSoftnessOverride会被主动拒绝

`SavedBalloon.neckSoftnessOverride`是可解码的可选存档字段，且1.x存档恢复命令会原样带入：`Sources/BalloonSpace/WorldPersistence.swift:50-53,368-382`。但2.x旧存档恢复要求该值为nil；非nil时抛出`unmapped Q71 override`错误。固定场景对`.restoreBalloon`也要求`neckOverride == nil`，否则命令被拒绝。2.x写回存档时若渲染快照含非nil override，同样拒绝写回。依据：`Sources/BalloonSpace/WorldPersistence.swift:262-284,201-210`；`Sources/BalloonWorld2/World2FixedScene.swift:788-797`。因此，携带Q71 override的旧存档当前不是向后兼容；2.x候选会在启动恢复时回退，不能描述成自动迁移或忽略后成功恢复。交接记录曾说明Q71颈部时序只在实验World中作用、产品菜单尚未映射：`docs/handoff/codex-v2-high-difficulty-live-2026-09-27.md:9,19`。在检索范围内未找到需求方接受丢弃、重算或拒绝这类旧存档的明确结论。

### cursor充放位置被强制改为nozzle

当前`AppDelegate.configureWorld2Backend`在默认权威模式下把`inflatePlacement`、`deflatePlacement`、`autoInflatePlacement`分别改为`.nozzle`、`.nozzleRemove`、`.nozzle`：`Sources/BalloonSpace/AppDelegate.swift:715-744`。固定场景拒绝带cursor位置的充气与按住充气命令：`Sources/BalloonWorld2/World2FixedScene.swift:836-849`。9月29日交接把强制改值记为修复旧`.cursor`触发probe拒绝的兼容性增强：`docs/handoff/agent-session-2026-09-29-changes.md:215-220`；隔离预览测试仅证明预览副本改成nozzle而用户设置值不变：`Tests/BalloonSpaceTests/World2BackendCandidateTests.swift:172-182`。这不证明正式权威路径保留cursor操作，也不构成用户接受更改该设置含义的证据。在9月27日之后交接记录及上述实现中，未找到需求方明确接受默认权威模式强制替换原始cursor设置的结论。

## 后续项目，不应误列为已接受披露之外的2.0.0完成项

- Q82局部充盈实验已明确默认关闭并作为已知披露；连续行为、LF12和产品画面仍是后续物理专项，不能把实验路径写成2.0.0已经完整支持。依据：`docs/handoff/agent-session-2026-09-29-changes.md:254-258`；历史工作边界及未过门项：`docs/handoff/codex-v2-high-difficulty-live-2026-09-27.md:9-15,23-26`。
- 液体水内容物被明确排除在2.0.0之外：`docs/handoff/agent-session-2026-09-29-changes.md:264-265`；固定场景也显式拒绝液体物种：`Sources/BalloonWorld2/World2FixedScene.swift:1900-1904`。检索到的范围记录没有把它指定为2.1必做项；具体未来版本未找到明确接受结论。
- 分岛并行是2.1方向，9月29日披露记录称计划在2.1推进；9月30日交接把分岛并行列为当前推进工作。依据：`docs/handoff/agent-session-2026-09-29-changes.md:262-265`；`docs/handoff/codex-session-2026-09-30.md:7,19`。
- Notes交错后慢移按当前用户指示排到2.1之后，且需再经确认；因此当前不是2.1发布卡点。依据：`docs/handoff/codex-session-2026-09-30.md:7`。
- 自定义形状未找到被明确指定为2.1必做项或已获接受披露的记录；在本次限定交接范围内未作版本承诺。
