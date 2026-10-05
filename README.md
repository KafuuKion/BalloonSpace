# BalloonSpace

macOS桌面软体气球工具。P1软体内核（`BalloonCore`）、P2资产管线（`BalloonMeshKit`算法与`balloonc`命令行）与P3几何层核心已完成并接入App；七个形状的网格资产已生成在`Resources/meshes/`；渲染仍是CoreGraphics占位（Metal管线待接入），交互与设置界面待P4、P5。当前状态与后续入口见`PROJECT_STATUS.md`，开发者先读`docs/development-guide.md`；启动提示词在`docs/handoff/`（开发代理与美术代理各一份）。

## 当前可体验内容

- 启动后3只圆形软体气球（顶点环 + 腔 + 气嘴区）在所有显示器组成的桌面范围内运动：空气球下沉落地、受窗口挤压变形、被窗口持续挤压0.16 s后退避到窗口后方、窗口离开后返回。
- 窗口追踪在独立线程进行：默认「自动」模式，已授权辅助功能时用事件驱动（辅助功能事件触发查询 + 2 Hz校准），否则30 Hz轮询；不采集屏幕像素，不请求屏幕录制权限。
- 菜单栏气球图标与Dock应用菜单显示：气球数、渲染帧率、物理每帧中位耗时、追踪模式与频率、辅助功能授权状态；菜单可新增气球、全部充气一次、全部换成氦气、重置、请求辅助功能权限、退出。

## 启动

```bash
~/Documents/Dev/BalloonSpace/scripts/run_app.sh
```

脚本重新构建、打包到`build/BalloonSpace-<版本>.app`并启动（版本取自`packaging/Info.plist`，旧版本保留供对比，见开发指引2.5）。退出用菜单栏气球图标菜单或`Command-Q`。

## 测试与测量

```bash
# 单元测试（BalloonCore与BalloonMeshKit共56项）
swift test --disable-sandbox
# 资产管线：由balloon-assets/*.svg生成Resources/meshes/*.balloonmesh与data/assets/preview/*.png（--trace逐帧打印极限形态生成过程）
swift build -c release && .build/release/balloonc --all
# 参考对照A到E与密排基准：见docs/development-guide.md第11节
# 窗口追踪线程CPU占用（Q31）：轮询 / 事件（事件需先在系统设置授权辅助功能）
./scripts/build_app.sh debug
build/BalloonSpace-1.2.2.app/Contents/MacOS/BalloonSpace --measure-tracking polling 60
build/BalloonSpace-1.2.2.app/Contents/MacOS/BalloonSpace --measure-tracking event 60
```

## 目录

- `Sources/BalloonCore/`：物理内核与世界（无平台依赖）。
- `Sources/BalloonMeshKit/`：资产管线核心算法。
- `Sources/balloonc/`：资产管线命令行（SVG解析、气嘴颈合成调用、预览PNG、覆盖JSON、报告）。
- `balloon-assets/`：美术源SVG与覆盖JSON。
- `Resources/meshes/`：生成的`*.balloonmesh`资产。
- `Sources/BalloonSpace/`：AppKit应用。
- `Sources/balloonbench/`：密排试验与耗时基准。
- `docs/`：需求、口径清单、算法设计、技术架构、开发指引。
- [`PROJECT_LAYOUT.md`](PROJECT_LAYOUT.md)：项目目录职责、外部存储根、归档索引与恢复入口。
- `data/`：物理数据、试验结果、对照报告、性能记录、人工实测记录、资产预览与报告（`data/assets/`）。
- `docs/handoff/`：开发代理与美术代理的启动提示词。
