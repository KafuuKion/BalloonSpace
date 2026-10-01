# Standard seed集成夹具

`main.swift`是独立命令行入口，输入只来自现有`CustomShapeStandardMeshSeedExporterTests`中的rectangle、rectangle-with-hole和两区域rectangle夹具及其boundary/specification构造规则。三个seed都通过真实`CustomShapeStandardMeshBuilder.prepare`与`CustomShapeStandardMeshSeedExporter.export`生成，输出包含真实source bytes、SHA-256、准备指纹和seed SHA。rectangle两区域划分是确定性测试夹具，不代表任意SVG自动分区策略。

`--emit-seeds`要求显式绝对输出目录，并拒绝`.build`外路径。它将三个source SVG、三个`standardmeshseed/1.0` JSON和`fixture-manifest.json`写到该目录。manifest记录真实source SHA、SVG转换recipe、颈部选择、cut深度/容差、参考recipe、分区名称、三角参数、材料输入、精度、builder/exporter资源限额和初始化上下文。执行Exporter会经过其规定的一次`KeyframeGenerator.makeBalloon`静态材料初始化；入口自身不调用关键帧生成、子步或物理积分，不启动App或窗口。

`--decode`可读取`.build`内给定的真实`balloonmesh` JSON，并经`BalloonMeshAsset.load`解码。可选地传入`.build`内的sidecar JSON，摘要会携带其中的`standardSeed`元数据。摘要把认证状态写为`unverified`，只报告schema解码和字段计数，不表示认证通过。

## 后续构建计划

Root使用现有macOS arm64 Release模块与对象文件，先确认对象来自且只来自`BalloonCore.build`、`BalloonMeshKit.build`、`BalloonWorld2.build`和`BalloonSpace.build`。排除`BalloonSpace.build/main.swift.o`及所有`*Tests.build`对象，避免启动App入口或把测试断言混进夹具。使用`.build/arm64-apple-macosx/release/Modules`、`-enable-testing`和本文件作为命令行入口，把可执行文件放进`.build/standard-seed-integration-fixture-v1/`；按Package.swift的World2链接设置保留Accelerate。具体对象清单由Root从当前Release构建产物挑选，不能用宽泛通配符纳入主入口或测试对象。

构建后由Root显式调用`--emit-seeds "$PWD/.build/standard-seed-integration-fixture-v1/seeds"`。Python API及旧kernel parity比较由Root另行执行。需要读回Python产生的真实`balloonmesh`时，调用`--decode`并传`.build`中的资产及可选sidecar路径。此准备阶段没有编译、执行、启动App或运行数值生成。
