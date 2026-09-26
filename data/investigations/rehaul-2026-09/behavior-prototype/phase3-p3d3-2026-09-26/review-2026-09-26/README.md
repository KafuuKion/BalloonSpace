# P3-D3独立审查：气嘴流出、推力、喷流

审查基点为`75de60b`，审查分支为`codex/v2-p3d3-review-2026-09-26`。本次只运行单段短门，不运行完整放气时序、全量红控或长时间测试。

## 口径与实现检查

- 1.x公式来源：`Sources/BalloonCore/GasNetwork.swift`中气嘴开口流出使用`Cd·Ao·sqrt(2ΔP/ρ)·P/(RT)`，喷速为`sqrt(2ΔP/ρ)`，推力为流出质量率乘喷速；`Region.depth()`使用`πA/perimeter`及标准深度的10%下限。2.x的`WorldGasNozzle.flow`在段起点用同式取几何、压强与密度，按`q·M·v/h`构造反向推力。1.x`PhysicsWorld.applyJet`的半角15°及`min(1,6d/x)`衰减也已进入2.x。1.x仅对迎风顶点施外力；2.x按阶段设计D.2改为所有同层顶点的相对气流阻力势，这一差异属于已指定的模型口径。
- `World.advanceSegment`先复制`trial`，在副本内构造气量输入、质量变化、推力、气流与账本，只在求解和接受检查后执行`self = trial`。失败路径返回冻结记录而不提交；已有GS16对普通气量输入的失败回滚作逐位检查。本次没有构造带实际喷流且必败的独立失败段，气嘴专属回滚仍依赖此代码路径审查。
- `segmentLedger`将270阻力与边界形阻的相对气流位移计入`dragDissipation`，将气流做功计入`jetWork`，并从材料残差中抵销。新增GSD5ls用静止目标和非零气流检查`dragDissipation=jetAir>0`且材料残差为0，分别覆盖270与默认边界形阻。RD48只翻转气流输入功符号，GSD5ls会变红。
- 单源上限以body索引顺序遍历所有同层目标，对段起点各受喷顶点的力范数求和，二分缩放场。新增GSD5ms用两只目标验证合计动量通量上限，且确认未缩放的场确实超出上限，重复运行的世界状态逐位相同。RD47去掉上限时GSD5ms变红。

## 短门与原始证据

在仓库根目录执行：

`WORLD_TESTS_ONLY='GSD5ms GSD5ls GSD4s GSD4bs GSD5s GS16' MATH_SCRATCH=/tmp/balloon-v2-p3d3-review-short MATH_LOG=data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d3-2026-09-26/math/review-short.log bash data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d3-2026-09-26/math/run-short.sh`

原始输出：`math/review-short.log`，6/6通过。双目标未缩放静止受力分别为30.424642N与35.508823N，确实触发共同上限；缩放后270受力0.324763N、边界形阻受力0.282796N，喷源通量0.327416N。相对气流账本的270耗散5.760000e-7J、边界形阻耗散5.926018e-7J，均与气流输入功相等。

变异验证命令：`MATH_SCRATCH=/tmp/balloon-v2-p3d3-review-rd47 bash data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d3-2026-09-26/math/run-red-short.sh RD47`，`MATH_SCRATCH=/tmp/balloon-v2-p3d3-review-rd48 bash data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d3-2026-09-26/math/run-red-short.sh RD48`。原始输出分别在`math/red-RD47.log`和`math/red-RD48.log`，均为目标门失败且脚本退出0。`regen-red.sh`已对全部8条补丁作无模糊匹配检查。

## 后续范围

完整放气、自动解结、过充恢复、多帧轨迹与全量红控仍待需求方通知。当前的上限是在段起点、静止目标口径计算；目标带初速度、段内运动或多喷源叠加后，实际瞬时合力未由GSD5ms证明。现有实现README也已标明多喷源情况需另验，不能把本次短门作为完整GSD5验收。
