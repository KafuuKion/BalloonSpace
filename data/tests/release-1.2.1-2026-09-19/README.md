# BalloonSpace 1.2.1正式包验证

## 构建

- 命令：`scripts/build_app.sh release`
- 构建结果：成功，日志见`../build-release-1.2.1-2026-09-19.log`
- 包：`build/BalloonSpace.app`
- 版本：1.2.1
- build：15
- BuildInfo revision：`81525ad`
- BuildInfo configuration：release
- 资源：7个`balloonmesh`、`AppIcon.icns`、`MenuBarIcon.png`、`MenuBarIcon@2x.png`均存在
- 签名：`codesign --verify --deep --strict`通过，designated requirement为`identifier "dev.kion.balloonspace"`
- 实例处理：构建脚本检测到旧主实例后通过`balloonctl quit`正常退出；验证结束时没有运行中的主实例
- 编译警告：3条既有未使用变量警告，构建无错误

完整核对输出见`release-verification.log`。

## 离屏渲染

命令：`build/BalloonSpace.app/Contents/MacOS/BalloonSpace --render-preview data/tests/release-1.2.1-2026-09-19/render-preview`

- 退出码：0
- 产物：7个形状各6张，共42张PNG，无0字节文件
- 内容：standard、max、deflated、selected、1x结口裁切、4x结口裁切
- 代表图`treble-deflated.png`为900×900，目检画面完整且主体未裁切
- stdout与stderr原样保存在`render-preview/`
- stderr为既有`BalloonRenderMesh`翻转三角形诊断，没有进程错误

发布目检覆盖七形状的standard、max、deflated共21张，以及treble、notes、donut的selected共3张。未见空白或严重破形；3张selected的选中带连续，孔与凹角没有断裂。donut-standard、donut-max和donut-selected顶端贴近画布边缘，其中selected最明显；这是离屏导出的取景边距，未判定为主应用裁切。

这些静态图只验证对应渲染状态与选中带，没有覆盖C2放气态动态接触行为，也没有覆盖液体水位渲染。

## 设置页离屏预览

命令：`build/BalloonSpace.app/Contents/MacOS/BalloonSpace --settings-preview data/tests/release-1.2.1-2026-09-19/settings-preview`

- 退出码：0
- 产物：10张PNG，无0字节文件
- 覆盖general、colors、patterns、balloons、physics、hotkeys、all及最小窗口/滚动状态
- 代表图`settings-all.png`为1280×1440，目检内容完整且未裁切
- stdout与stderr原样保存在`settings-preview/`

发布目检覆盖`settings-all.png`与`settings-physics.png`，未见控件文字重叠。

## 20球GPU抽测

命令：`build/BalloonSpace.app/Contents/MacOS/BalloonSpace --render-bench 20 data/tests/release-1.2.1-2026-09-19/render-bench-20`

- 退出码：0
- 口径：release正式包，2560×1600离屏纹理，20只气球，10秒，`MTLCommandBuffer`的GPU时间戳
- GPU中位数：1.576ms
- GPU 99分位：6.581ms
- GPU最大值：9.886ms
- 三角形总数：16186
- 20球GPU中位数低于既有3ms目标。本次没有运行60球或200球，也不与不同负载的旧结果比较。
- stdout、stderr与工具生成的原始Markdown保存在`render-bench-20/`
