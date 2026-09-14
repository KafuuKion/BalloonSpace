# BalloonBoard 项目地图

更新日期：2026-09-14

## 入口

- `~/Documents/Dev/BalloonBoard/README.md`：构建、启动和人工验证说明（仍描述Spike A原型）。
- `~/Documents/Dev/BalloonBoard/PROJECT_STATUS.md`：当前阶段、已完成内容和下一步。
- `~/Documents/Dev/BalloonBoard/Package.swift`：Swift Package工程定义。

## 需求

- `~/Documents/Dev/BalloonBoard/docs/requirements/BalloonBoard-requirements-v1.md`：需求v1全文（由Word机械转换，未改写）。
- `~/Documents/Dev/BalloonBoard/docs/requirements/source/`：需求原始docx。
- `~/Documents/Dev/BalloonBoard/docs/requirements/media/`：需求内嵌图（球皮阻力曲线示意）。
- `~/Documents/Dev/BalloonBoard/docs/requirements-open-questions.md`：口径清单Q1到Q35与C1到C5全部已确认（F节为P6前平台决策，G节为开发分工）；新问题从Q36起编号。

## 设计文档（2026-09-14新增）

- `~/Documents/Dev/BalloonBoard/docs/development-guide.md`：**接手开发先读这个**。开发指引与标准v1.1（必读顺序、工作规范、技术标准、物理实现硬性规则、P1任务分解与容差表、P2规格、已知陷阱、交接协议、第9节开发分工、第10节接口契约、命令速查）。
- `~/Documents/Dev/BalloonBoard/docs/physics-algorithm-design.md`：物理模拟算法设计v1.3（模型、公式、约束顺序、数值验证A到E、性能预算、需求覆盖对照、附录C审阅处理、附录D第二轮确认、附录E实测标定）。
- `~/Documents/Dev/BalloonBoard/docs/technical-architecture.md`：技术架构v1.3（模块、线程、数据流、设置到参数映射含Q31/Q32新增设置项、资产格式、测试策略、已确认的开发计划P0到P7）。
- `~/Documents/Dev/BalloonBoard/docs/reviews/physics-algorithm-review-2026-09-14.md`：独立子代理对算法设计v1.0的审阅报告（历史记录，其中的数字对应v1.0与当时的脚本）。
- `~/Documents/Dev/BalloonBoard/docs/macos26-feasibility.md`：macOS 26技术可行性调查（2026-09-13）。
- `~/Documents/Dev/BalloonBoard/docs/spike-a-v0.1.md` `spike-a-v0.2.md` `spike-a-v0.3.md`：原型实验记录。

## 物理数据与验证（2026-09-14新增）

- `~/Documents/Dev/BalloonBoard/data/physics/physics-data-sources.md`：常数与材料数据来源索引，区分可查证、推论、推测。
- `~/Documents/Dev/BalloonBoard/data/physics/derived-defaults.md` 与 `derived-defaults.json`：应用默认值推导结果（脚本生成，勿手改）。
- `~/Documents/Dev/BalloonBoard/data/physics/pressure-curve.csv`：球皮张力与球形气球压力曲线采样。
- `~/Documents/Dev/BalloonBoard/data/physics/xpbd-experiment-results.json`：数值试验A到E的结果。
- `~/Documents/Dev/BalloonBoard/data/physics/plots/`：试验图（exp_a_pressure_curve、exp_b_two_chamber_flow、exp_c_squeeze）。
- `~/Documents/Dev/BalloonBoard/scripts/physics/derive_defaults.py`：默认值推导脚本。
- `~/Documents/Dev/BalloonBoard/scripts/physics/xpbd_ring_experiment.py`：2D软体气球算法最小实现与试验A到E（纯Python，非产品代码；文件头记录v1到v5演进）。

## 源代码（Spike A原型，尚未按新设计重构）

- `~/Documents/Dev/BalloonBoard/Sources/BalloonCore/`：圆形刚体气球、窗口碰撞、退避状态机。
- `~/Documents/Dev/BalloonBoard/Sources/BalloonBoard/`：AppKit生命周期、窗口追踪、双层透明窗口和绘制。
- `~/Documents/Dev/BalloonBoard/Tests/BalloonCoreTests/`：5项物理回归测试。

## 构建与打包

- `~/Documents/Dev/BalloonBoard/scripts/run_app.sh`：重建并启动原型。
- `~/Documents/Dev/BalloonBoard/scripts/build_app.sh`：构建、组装`.app`并核验。
- `~/Documents/Dev/BalloonBoard/packaging/Info.plist`：应用包元数据。
- `~/Documents/Dev/BalloonBoard/build/`：生成产物，不纳入Git。

## 证据与测试记录

- `~/Documents/Dev/BalloonBoard/data/research/macos26-api-sources.md`：Apple官方资料与资产观察索引。
- `~/Documents/Dev/BalloonBoard/data/tests/`：Spike A三轮用户实测记录。

## 设计资产

- `~/Documents/Dev/BalloonBoard/balloon-assets/`：7种形状×3色的SVG/PNG、清单、授权。运行时尚未接入；资产管线设计见技术架构第3.3节与算法文档5.9节。
