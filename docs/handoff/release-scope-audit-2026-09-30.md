# 2.1范围与发布流程核对

## 当前状态

本文件后续旧核对结果是当时的审查快照，不代表当前测试或发布状态。当前状态以[PROJECT_STATUS.md](../../PROJECT_STATUS.md)顶部为准；2.1冻结范围、逐项验证矩阵及未验证的Dock与FPS人工验收见[2.1发布范围合同](v2.1-release-scope-2026-09-30.md)。

2.0完整slow、当前red结果复核、修复后profile、新2.0包及实机验收必须依据最新运行日志更新。2.1产品默认有界独立岛并行最多4路；Core数学默认1。未完成矩阵门之前，不得将旧测试计数或既有基准标记为2.1验收通过。此前profile中的墙钟不是GUI FPS，不能声称60fps。

## 历史审查快照：2026-09-30早期记录

以下内容保留本审查写作时取得的原始状态与当时测试结果，仅供追溯。后续出现的测试结果、当前执行状态及范围裁定以本文件顶部链接为准。

轨迹Release组合238项、1skip、0失败；静态边界框组合141项、1skip、0失败，覆盖Q71与maxFrame metadata兼容。Q65实现及11项sleep短门通过；211项旧组合里的nozzleFlow资格误判已修正，DockLayerObstacle3与插值门在该组合通过。Kernel双后端各59/59，337份活动red补丁静态预检通过，实际red尚未运行。

correct static-history 1200帧Release profile中4球均入睡，首球9.7333s、全睡10.6667s；全睡稳定帧p50为1/4 workers 3.28/3.96ms，稳定后0次island solve，过渡帧仍可能有3次solve。启动前3模拟秒p50为52.16/38.84ms且长尾明显。wall计时包含solver与archive，不是GUI FPS，不能声称60fps。此前1800帧gas-fixed、static-bounds、layout-energy启动profile均为每帧窗口appearance工况，不适用于静止窗口性能判断或并行收益结论；原始记录保留。产品island benchmark逐帧trajectory bit-exact；4独立球p50 13.54/8.53ms，4球连接岛21.57/20.62ms。实际solve counts见CSV，不据预测worker上界推断worker占用。

全产品缓存修正Release本轮601项、72项跳过、21项失败；失败均为图标/Metal renderer nil或PatternCanvas写入用户Application Support被sandbox拒绝，不是物理断言。BalloonSleep12/12通过，StartupPlacement旧门通过；Dock新门是否包含在本轮编译产物尚待核实。static-history定向门旧日志20项、1skip、1failure，唯一失败的quietSeconds=0断言已改为h=0.0041667s，待主执行者重跑。Q65用户命令仍全局唤醒，2.1局部唤醒尚未实现。全量slow、实际red、修正后新构建/profile、实际startup FPS、新正式包及实机验收未完成；未正式发布。

历史证据：[1200帧profile](../../data/investigations/startup-2026-09-30/profile-static-history-1200-summary.json)、[sleep phase](../../data/investigations/startup-2026-09-30/profile-static-history-1200-sleep-phase.json)、[20项定向测试](../../data/investigations/startup-2026-09-30/release-static-history-tests.log)、[全产品Release日志](../../data/investigations/startup-2026-09-30/release-product-and-sleep-cache-fixed.log)、[island汇总](../../data/investigations/island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711-summary.json)、[island逐帧CSV](../../data/investigations/island-parallel-2026-09-30/product-islands-2026-09-30T06-42-55Z-67711.csv)。

## 历史范围结论（早期审查快照）

- 液体水内容物不是已确认的2.1必做项。Q58/Q77明确从2.0.0移除水内容物，且requirements记录说「气体与液体共存以及液体水内容物安排在2.0.0之后」，具体版本与验收尚未定。2.1若要纳入，需另有范围确认。水环境介质保留，不等于水内容物已实现。依据：`docs/requirements-open-questions.md:376-399`；`docs/development-guide.md:989-993`。
- 分岛并行是目前唯一明确写入2.1方向的能力：2.0.0披露说明称后续2.1引入分岛并行解决多球单核上限。应作为本轮2.1发布目标核验，但本次搜到的交接记录没有独立的2.1范围冻结或并行数值验收合同。依据：`docs/handoff/agent-session-2026-09-29-changes.md:168-170,263-265`；设计说明`docs/handoff/v2-product-integration-design-2026-09-24.md:184-186,289`。
- 自定义形状没有被指定为2.1必须项。设计把App内SVG导入列为未来能力，并建议只支持`balloonc`命令行导入及资源加载，App导入另行立项；通用性文档也把自动三态生成与手动编辑分开验收。已有七种资源的静置烟雾通过不构成泛化验收。依据：`docs/handoff/v2-product-integration-design-2026-09-24.md:276,456`；`docs/development-guide.md:951`；`docs/handoff/v2-generality-review-2026-09-22.md:27-31`。
- 用户补充的Notes交错慢移已推迟到2.1之后再经确认，故不是2.1发布卡点；本次指定两份交接文档未见更早承诺与之冲突。

## 历史实现缺口核对（早期审查快照）

- 并行：当前已有有界分岛执行器及Release基准/确定性用例；组合套件通过，trial参考完整Frame提交字段逐位对照通过。全拒绝53在实际轨迹中未发生，当前由独立梯子测试覆盖。Q65逐球休眠已实现且11项短门通过；性能验证、全量slow、实际red及发布验收仍未完成，不宣称正式交付或60fps达标。
- 液体水内容物：App菜单过滤`.liquidWater`，World的`setGas`与自动充气路径拒绝液体；因此内容物水及其物理通路当前缺失。水位渲染设置/渲染结构仍存在，不能据此认定物理内容物可用。依据：`Sources/BalloonSpace/MenuStructure.swift:22-23`；`Sources/BalloonWorld2/World.swift:8751-8754,8791-8793`。
- 自定义形状：App后端以`BalloonShape`作字典键，并要求资产名可映射到该封闭枚举；运行时未映射资产会降级。App内SVG导入、开放形状标识与导入界面未完成。依据：`Sources/BalloonSpace/World2BackendCandidate.swift:57-81,173-176`；设计`docs/handoff/v2-product-integration-design-2026-09-24.md:276,456`。

## 2.0发布流程与交接件记录（早期审查快照）

2.0.0流程记录要求在剩余事项书面接受后按当前提交重跑活动红控fast及`scripts/dev/test_fast.sh --slow`，通过后只改`packaging/Info.plist`版本并运行`scripts/build_app.sh release`生成不覆盖旧包的版本化产物；2.0.0还必须经实机验收后才可宣布正式发布。依据：`docs/handoff/agent-startup-2026-09-28.md:34-46,64-69`。脚本读Info.plist版本、执行Swift release构建并打包签名；慢门脚本说明`--slow`是出包前流程：`scripts/build_app.sh:1-30,80-112`；`scripts/dev/test_fast.sh:16-22,155-180`。

按要求检查的`handover_2.0.0_fixes_and_pending_issues.md`在仓库主目录及`docs/`下均不存在。故本记录不以该文件推断2.1范围，也未修改其他文件。
