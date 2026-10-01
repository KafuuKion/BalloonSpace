2026-10-01当前覆盖：Root已完成真实GUI检查，结果和边界见../native-component-review-2026-10-01/README.md；全部受控实例已退出。下文「GUI未执行」描述保留为代理最初交付时点，不能作为当前状态。

# 原生图案页隔离检查夹具v7

日期：2026-10-01。已完成独立组件编译及无GUI存储检查。未启动GUI、未操纵用户App、未运行性能/benchmark/FPS检查、未修改生产Sources/Tests/Package。后续由Root审阅并启动，再用Cua检查。

## 已执行结果

- `build_fixture.py`最终编译exit0，Swift编译线程最多4，复用41个现有Release的BalloonCore/BalloonMeshKit对象，不重编整个App。前三次依赖缺失的日志保留在`attempts/`，另一次声明边界修正发生在调用编译器前。
- 二进制：`~/Documents/Dev/BalloonSpace/.build-pattern-ui-fixture-v7/PatternComponentFixture.app/Contents/MacOS/PatternComponentFixture`，533万字节级。SHA256：`2970333fbbc8a27ae98468a27de9106b5595e1f43c9620597e3b447d22c42f90`。
- 无GUI存储运行：`runs/20261001T162546-1982/execution.json`，PID2000，exit0，已确认退出。原生事件记录见`runtime/native-events.jsonl`，出现`seeded`及`storage-check-passed`。真实SettingsStore保存后重新加载等于原设置，真实PatternImageLibrary导入合成图案成功。
- `input-audit.json`核对22份源码/提取输入SHA未漂移。所有复用对象的路径和SHA在`build-execution.json`；对应当前源文件SHA及时间只作为辅助来源观察，不能反推旧object的原始编译输入。本次没有重编Core/MeshKit。

## 保持真实组件与隔离方式

真实`PatternSettingsTab`、`PatternImageLibraryRow`、`PatternSettingsLayout`、SettingsModel、数字输入控件、图案布局辅助和颜色桥接从当前源码按完整声明原样提取到`ExtractedDeclarations.swift`。PowerLevel、PowerPolicy、ApplicationEnergyTargets只补齐静态类型依赖；World2BackendCandidate只提取当前legacy启动参数常量，不编译该后端。准确字节边界、行号、原文件SHA和提取片段SHA在`build-execution.json`的`extractions`中。

9份真实源码直接参与编译：AppSettings、OverlayConfig、OverlayResolver、OverlayCanvasView、BalloonRenderer、PatternRenderPreview、Localization、DeflatedRenderSmoothing、FrameCadenceDiagnostics。后两个只满足当前renderer依赖，不采集性能。

2份诊断副本只改存储路径：`SettingsStore.swift.diff`把默认目录重定向到本目录`runtime`；`PatternImageLibrary.swift.diff`把库目录重定向到`runtime/patterns`。即使误用SettingsStore.shared也只能落到私有目录。SettingsModel仍显式传私有SettingsStore。生产源码不变。独立main不编译AppDelegate、产品main、WorldPersistence、IPC、完整设置窗口或桌面气球世界。

PatternRenderPreview、BalloonRenderer及OverlayCanvasView已读源码核对：前者不读取SettingsStore.shared、用户存档或UserDefaults；renderer纹理与canvas图像全部通过已重定向的PatternImageLibrary读取。本页在完整App中依赖AppDelegate同步的3个renderer参数及图层上限，由独立main按相同赋值方式同步。未改图案渲染或画布手势。

预览沿用当前PatternRenderPreview中的1.x标准态静置240步。这是真实图案组件的既有预览合同，只能检查图案编辑/预览功能，不能证明2.x受力、拉伸透明度或材质自然度。旧PatternRenderPreviewTests也使用该入口，而且写到共享图案目录，本次未执行。

## Root运行入口

默认无GUI，仅存储检查：

```bash
python3 ~/Documents/Dev/BalloonSpace/data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-fixture-v7/run_fixture.py
```

Root审阅后运行GUI：

```bash
python3 ~/Documents/Dev/BalloonSpace/data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-fixture-v7/run_fixture.py --gui
```

runner固定核对二进制SHA，记录PID、执行命令、输入清单SHA、启动时间和退出码。App正常在240秒后自动退出，runner最迟在279秒内回收其自身创建的child；不会枚举或退出其他BalloonSpace进程。关闭检查窗口或菜单「退出检查」会正常退出。若需提前从外部停止，仅在本目录`runtime/stop`创建标记；runner下次启动会把旧stop移动到`__deprecated`。不要绕过runner直接长期开启二进制。

独立App名是PatternComponentFixture，窗口标题「图案配置组件检查v7（隔离数据）」。所有新settings、合成源图及库PNG都在本目录`runtime`，不会备份、改写或恢复用户真实数据。该独立App只暴露检查菜单「保存并重开图案页」及「退出检查」，没有完整产品菜单。

## Cua待执行项

初始round有2个叠加位，可检查左右栏缩放和滚动、数值输入、图层选择、旋转、大小、颜色入口及当前预览。通过菜单「保存并重开图案页」（Command-R）触发失焦提交，0.5秒后构建新的私有SettingsStore/SettingsModel并从磁盘重开；通过事件`settings-changed`、`reopen-requested`、`page-opened`和`reopened-from-disk`对照文件。还需直接回读`runtime/settings.json`记录具体值与预览所见。

本次未执行任何上述UI操作。不要执行「移除图像」或删除层按钮，本次只检查编辑/选择/保存且不删除文件。画布拖拽已由决策218移除，本夹具不恢复。菜单发现性、气球右键菜单、完整App图案导航和保存体验均不在独立组件通过范围；拉伸透明度/2.x物理验收仍未执行。

## 文件与所有权

构建和运行记录都在本目录；产物及模块缓存在忽略目录`.build-pattern-ui-fixture-v7`。生产目录无本地差异。当前原生child已退出，本目录及缓存所有权归还Root。
