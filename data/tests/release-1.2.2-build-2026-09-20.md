# 1.2.2 build16 出包记录

## 版本与位置

- 包：`build/BalloonSpace-1.2.2.app`（**首个按版本号命名的正式包**，需求方2026-09-20定案）
- `CFBundleShortVersionString` 1.2.2，`CFBundleVersion` 16，`CFBundleIconFile` AppIcon
- `Contents/Resources/BuildInfo.txt`：`revision=d9075a6`、`built_at=2026-09-20T02:18:17Z`、`configuration=release`
- 上一正式包`build/BalloonSpace-1.2.1.app`（原`BalloonSpace.app`，就地改名保留供对比），`revision=81525ad`
- 出包命令：`/bin/bash scripts/build_app.sh release`

## 本版内容

水渲染轨`claude/water-render-fix`五个提交经`--no-ff`合入main（合并提交`d84fe84`），修掉1.2.1现场验收登记的两项渲染问题：

1. **水的深蓝颜色遮盖原球皮颜色。** 原来把水下底色`mix`到固定深蓝`(0.08, 0.37, 0.72)`、权重0.74到0.84。改为按通道给透射率`exp(-(0.755, 0.341, 0.171) × 厚度)`乘到底色上，光程取该处球体的前后厚度而不是液面以下深度，系数由需求方参考图沿水平中线的读数定标。去掉界面亮带，液面过渡带2 mm。
2. **混合气液旋转或形变时的随机高速闪烁。** 定位为满腔时`liquidSurfaceWidth`退化为0使波长落到1e-3下限，而`surfaceWave`上限仍是0.25倍液深，水线斜率`2πA/λ`达一百多，在一个像素里穿越几十次。按Stokes破碎极限`A/λ = 1/7`夹住振幅。

产品改动只有`Sources/BalloonSpace/BalloonRenderer.swift`的片元着色器与新增`Tests/BalloonSpaceTests/LiquidSurfaceFieldTestRenderTests.swift`。`BalloonCore`、资产、物理参数、`WorldCommand`、`WorldSnapshot`、现有水命令与流动实现均未改。

同批还改了出包命名与脚本（`scripts/build_app.sh`、`scripts/run_app.sh`）与相关文档。

## 测试

出包前门禁`scripts/dev/test_fast.sh --slow`：

- 第一层墙钟1204 s，worker=8，`exit=0`，进度计数到726项，隔离重跑合计失败0
- 第二层墙钟8 s，串行37项，`exit=0`，0失败
- 合计墙钟1212 s
- 参考对照A到E与压力曲线全部在内并通过（`ReferenceExperimentTests`的`testExperimentAMatchesPython`到`testExperimentEMatchesPython`、`testPressureCurveMatchesCSV`、`testDerivedDefaultsMatchCalibrationV13`）
- 原始输出：`data/tests/test-fast-2026-09-20.log`，分层日志同目录

水渲染本轮新增8项App渲染测试，全部在生产离屏入口上量，改前红改后绿，数字见`data/investigations/liquid-surface-render-fix/`的`before-red.txt`、`round2-before-red.txt`与`after-green.txt`。

## 包核验

- 七个`.balloonmesh`与仓库逐字节相同
- `AppIcon.icns`、`MenuBarIcon.png`、`MenuBarIcon@2x.png`齐
- `MacOS/`下`BalloonSpace`与`balloonctl`都在
- `codesign --verify --deep --strict`通过；`Identifier=dev.kion.balloonspace`、`Signature=adhoc`
- release二进制离屏冒烟：`--render-preview`出42张图，退出码0

## 已知与待办

- 水渲染的观感是主观要求，需求方尚未对第二轮之后的出图作最终确认。
- 三条不属于渲染边界、本版未处理、交编排者的事项：bunny的耳朵与颈部在资产里是喉道不是腔（水按设计进不去）；单点抓取绕圈只能把装水的donut转过115.8°到180.6°、松手净转角约0°（抓取力矩权限问题，与液体输运无关）；`liquidOrigins[6]`与`chambers.prefix(6)`的六腔上限，donut正好用满、再多会被静默丢掉。
- **改名可能影响辅助功能授权**：包路径由`build/BalloonSpace.app`变为`build/BalloonSpace-1.2.2.app`。打包脚本的designated requirement按`identifier "dev.kion.balloonspace"`匹配而不是路径或cdhash，正常情况下授权应当保留；但TCC也记路径，首次运行新包时若「窗口追踪」相关功能不正常，到系统设置的辅助功能里把新包重新勾一次即可。
