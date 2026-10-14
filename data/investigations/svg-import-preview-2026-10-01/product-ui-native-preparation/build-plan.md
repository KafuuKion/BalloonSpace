# 原生草稿界面检查夹具准备

状态：源文件与构建方案已准备，未编译、未启动。此夹具供后续使用Cua检查生产自定义形状草稿界面。

## 使用的生产代码

主窗口直接实例化`CustomShapeDraftLibraryController(store:)`，导入后由生产`CustomShapeDraftWizardController`和`CustomShapeImportPreviewView`负责操作。语言菜单只调用生产`Localization`和Library的`refreshLocalizedInterface()`。坏来源行也通过真实`CustomShapeStore.save`建立，再仅在本次隔离运行目录中损坏`source.svg`。

编译输入包括`Sources/BalloonSpace/CustomShapeDraftLibrary.swift`、`CustomShapeDraftWizard.swift`、`CustomShapeImportPreviewView.swift`、`CustomShapeImportPreviewModel.swift`、`CustomShapeStore.swift`、`CustomShapeModel.swift`、`Localization.swift`、`PatternImageLibrary.swift`、本目录`FixtureAppLanguage.swift`和`main.swift`。另需链接Release构建输出中的`BalloonCore`与`BalloonMeshKit`模块及其目标文件，因为Store使用`BalloonMeshAsset`，SVG解析使用`SVGOutlineReader`。系统依赖为AppKit、SwiftUI、UniformTypeIdentifiers、Foundation、CoreGraphics、Metal及生产`PatternImageLibrary.swift`本身所引入的框架。

`FixtureAppLanguage.swift`只提供`Localization.swift`需要的四个`AppLanguage`取值，避免引入`AppSettings.swift`及其设置、物理和世界依赖。这里不构造`SettingsModel`、`SettingsStore`或完整`AppDelegate`，也不创建World2线程。

## 文件和写入边界

`main.swift`将Store显式指向每次运行的`runs/<时间戳>-<随机后缀>/custom-shapes`。坏源样例、Library和Wizard都只访问同一个显式Store根目录。App不打开用户设置、存档、Application Support或`PatternImageLibrary.shared`。`PatternImageLibrary.swift`仅被Store摘要代码调用静态`sha256Hex`；构建副本应把其默认目录实现改成从`BALLOON_DRAFT_FIXTURE_RUN_DIR`派生的运行目录下子目录，并在环境值缺失时失败关闭，不能落回用户目录。不得修改生产文件。

`fixture-shape.svg`固定提供一个外轮廓和一个封闭内圆，供目视确认主体与孔洞。`run_fixture.py`直接启动唯一的fixture可执行文件，要求bundle ID为`dev.kion.balloonspace.svg-draft-ui-fixture`，为每次运行新建不可复用目录，并记录实际子进程PID、开始结束时间、退出状态、超时状态和App事件日志。App 300秒自动退出，runner最多等待305秒；手动结束可在本次运行目录写入`stop`文件。所有产物只留在本目录的`build/`或`runs/`中，不覆盖旧运行，也不删除文件。

## 后续构建方式

等Root当前统一构建结束后，参照`data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-fixture-v8/build_fixture.py`中的直接`swiftc`编译和App bundle打包方式即可。v8脚本自身绑定另一个生产Picker变更与声明抽取，不应直接复用或执行。构建输出留在本目录的`build/`，使用新module cache；从`.build/arm64-apple-macosx/release/Modules`和对应`BalloonCore.build`、`BalloonMeshKit.build`读取编译产物。编译命令需要显式列出上述生产Swift源文件、fixture支持文件和`main.swift`，并给`Info.plist`设置独立bundle ID、可执行名及最低系统版本。构建及启动尚未执行，因此当前没有声称编译或运行成功。

## Cua目视检查目标

在真实Library/Wizard中检查导入SVG面板、主体和孔洞预览、自动建议与手选气嘴/颈部、保存后刷新及重开、未保存关闭时取消、坏来源项目可见、中文/英文/日文切换，以及Library与多个编辑窗口的关闭顺序。确认所有保存只落在运行目录。上述界面行为必须由生产controller/view呈现；夹具自身只负责启动、隔离存储、语言切换入口、损坏样例和进程记录。
