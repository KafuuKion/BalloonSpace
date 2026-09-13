# BalloonBoard 项目地图

更新日期：2026-09-13

## 入口

- `~/Documents/Dev/BalloonBoard/README.md`：构建、启动和人工验证说明。
- `~/Documents/Dev/BalloonBoard/PROJECT_STATUS.md`：当前阶段、已完成内容和下一步。
- `~/Documents/Dev/BalloonBoard/Package.swift`：Swift Package 工程定义。

## 源代码

- `~/Documents/Dev/BalloonBoard/Sources/BalloonCore/`：不依赖界面的物理与几何核心。
- `~/Documents/Dev/BalloonBoard/Sources/BalloonBoard/`：AppKit 生命周期、窗口追踪、双层透明窗口和绘制。
- `~/Documents/Dev/BalloonBoard/Tests/BalloonCoreTests/`：物理核心的单元测试。

## 构建与打包

- `~/Documents/Dev/BalloonBoard/scripts/run_app.sh`：唯一推荐的重建并启动入口。
- `~/Documents/Dev/BalloonBoard/scripts/build_app.sh`：构建、组装 `.app` 并核验可执行文件。
- `~/Documents/Dev/BalloonBoard/packaging/Info.plist`：应用包元数据。
- `~/Documents/Dev/BalloonBoard/build/`：生成产物，不纳入 Git。

## 文档与证据

- `~/Documents/Dev/BalloonBoard/docs/macos26-feasibility.md`：macOS 26 技术可行性调查。
- `~/Documents/Dev/BalloonBoard/docs/spike-a-v0.1.md`：首版原型的决策、范围和验收口径。
- `~/Documents/Dev/BalloonBoard/docs/spike-a-v0.2.md`：追踪频率、扫掠碰撞、延迟退避和退出入口实验。
- `~/Documents/Dev/BalloonBoard/docs/spike-a-v0.3.md`：固定宽度状态栏图标与备用数据入口实验。
- `~/Documents/Dev/BalloonBoard/data/research/macos26-api-sources.md`：官方资料与资产观察索引。
- `~/Documents/Dev/BalloonBoard/data/tests/spike-a-v0.1-user-test-2026-09-13.md`：首轮真实桌面测试的原始反馈与处理结论。
- `~/Documents/Dev/BalloonBoard/data/tests/spike-a-v0.2-user-test-2026-09-13.md`：第二轮物理通过与状态栏问题记录。

## 设计资产

- `~/Documents/Dev/BalloonBoard/balloon-assets/`：现有 SVG、PNG、清单和授权文件；Spike A v0.1 暂未接入运行时。
