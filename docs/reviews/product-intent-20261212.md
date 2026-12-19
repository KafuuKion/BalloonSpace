# 2026-12-12 实际操作与原始需求复核

[用户实机反馈与两张截图](../requirements/confirmed-current.md)明确允许受压后气体重新分配、球身拉长和快速撤窗后的自然回弹。判断时看气球能否在可用空间内连续变形、压力解除后能否自然恢复。固定宽高比、始终贴窗、绝不弹起都不作为验收条件。

## 已修正的限制

|实际操作|处理方式|依据|
|---|---|---|
|两扇窗口夹住气球，或窗口从下方压向屏顶|移除按固定周长估算容量后直接退避的判断。两窗仍有空间时按对向接触的局部宽度和持续时间判断。屏顶保留实际向上夹闭时的保护。|[原需求4.1.4.3](../requirements/BalloonBoard-requirements-v1.md)、[Q12](../requirements-open-questions.md)、[局部宽度定义](../../Sources/BalloonCore/RetreatStateMachine.swift)|
|深压静置后迅速移开窗口|收到窗口几何变化就退出静止降频，按最近两次真实采样推进窗口。撤窗后允许气球自然脱离。|[节能设计第3节](../power-saving-design.md)、[窗口更新](../../Sources/BalloonSpace/R141OwnedAppRuntime.swift)|
|正常启动后修改气量位置、颈部柔软度与恢复步长|解除旧调试参数对设置和恢复默认值的限制。七种内置形状可设置新球颈部柔软度。自动充气和手动充气均按所选位置记录气源。|[原需求4.1.4.3、4.2.1](../requirements/BalloonBoard-requirements-v1.md)、[10月14日对Q71的纠正](../requirements-open-questions.md)|
|放空后开启自动充气|仅在启动且确需补气时按「充气时自动打结」执行一次。关闭该选项或中途主动解结时保留真实喷流。|[Q24](../requirements-open-questions.md)、[开发决策71](../handoff/entry-history-20261116/docs/development-guide.md)|
|调整数量、转动、休眠与过载行为|默认数量接受非负整数，实际新增受1-200只的上限约束。调低上限保留已有气球。区分命令行拖移与鼠标抓取。恢复可配置休眠。过载削减迭代默认关闭，开启后只跟随本机负载，不随存档转移。|[原需求4.1.4.3](../requirements/BalloonBoard-requirements-v1.md)、[Q62与Q65](../requirements-open-questions.md)|

## 验证与保留条件

- [全屏高双窗测试](../../Tests/BalloonCoreTests/ClosingCorridorPreferenceTests.swift)将圆球压到原宽度约38%，单独关闭面积亏空退避。最大挤压量90时气球继续变形，50时短暂受压留在普通层、持续受压才退避。快速闭死时仍提前避开，防止窗口把轮廓压穿。遮盖、拥挤、面积亏空继续独立判断。
- [实际模拟测试](../../Tests/BalloonCoreTests/OperationalSettingsTests.swift)、[设置与采样测试](../../Tests/BalloonSpaceAppTests/OperationalPreferenceTests.swift)和[数量存档测试](../../Tests/BalloonSpaceAppTests/OwnedBirthCountSettingsTests.swift)已通过定向Release验证。覆盖同流量不同气源、自动打结、休眠唤醒、过载、撤窗首帧插值和超限存档重开。各批日志在本机临时目录`$TMPDIR/bs-dec12-shared/release-tests-{low-retry,p3,p4}.log`，按对应套件的最新结果查阅。
- 肩颈过渡仍需看受压时两侧完整外缘，尤其是颈中段到肩部先收窄再外翻的位置。少数截面的宽度改善仅用于定位。结口继续保持小尺寸，颈部和肩部允许随负载一起伸展。自定义SVG的颈部调节待实际生成轮廓验证。
