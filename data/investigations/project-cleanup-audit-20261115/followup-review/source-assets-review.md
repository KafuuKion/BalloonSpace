# 当前Package、源码、资源与build身份静态核对

日期：2026-11-16。只读检查`Package.swift`、build profile、源码与资源清单、打包脚本、现有App的Info.plist/BuildInfo及清理收据。没有构建、生成资源、运行测试或启动App，也没有重新哈希App包或可执行文件。

## 当前Package实际选入的源码

`Package.swift:7-10`只读取`packaging/liquid/build-profile.json`，`targets`里是`OrientationEnvironment`、`BalloonCore`、`BalloonMeshKit`、`BalloonWorld2`、`BalloonSpace`五个target；产品是App和三个library（`Package.swift:12-30`）。`OrientationEnvironment`由单独目录target声明，其他四个Swift target由profile逐文件列出。

profile列入312个Swift文件：BalloonCore166、BalloonSpace121、BalloonMeshKit9、BalloonWorld216。它们都能在对应目录中找到，profile没有重复文件项。`Sources/`里共有319个Swift文件；当前profile没有列入的七个文件是：

|路径|当前Package未选入的内容|保留价值|
|---|---|---|
|`Sources/BalloonSpace/RenderPreview.swift`|离屏preview相关实现|开发指引将其用于图标、离屏预览、材质/形状诊断；不应因当前release profile排除而视为无用。|
|`Sources/balloonc/KnotReport.swift`、`Preview.swift`、`RuntimePreview.swift`、`main.swift`|CLI资产解析、三态网格/结口处理、报告和预览外围|开发指引记录`balloonc`读取SVG与override并输出mesh、PNG和报告。当前Package没有`balloonc`target，故这条再生成入口未纳入现行Package。|
|`Sources/balloonbench/main.swift`|密排与每帧耗时bench|开发指引记作历史密排/性能工具；不属于当前release产品target。|
|`Sources/balloonctl/main.swift`|Unix socket IPC operator CLI|源码和开发文档有诊断价值；当前Package没有该target，build script仅在SwiftPM实际产生可执行文件时才复制它。|

当前profile的71个编译定义中，包含daily NC7/SVG、R141、owned contact/epoch projector、Donut product preparation和shared wet reference等分支。它们表示编译配置选择了这些条件编译分支；每个分支的运行时接线和产品接受状态仍需分别按源码/收据判断，不能只从macro名称推出。

其它保留的配置文件包括`NC7GasProduct-profile.json`、`NC7GasProduct-tests-profile.json`、`NC7Ordinary1xDaily-Info.plist`和source pins。当前Package只加载`liquid/build-profile.json`；`build_app.sh:44-59`给当前daily+SVG组合选`nc7-ordinary1x-daily-svg`身份，单独的daily或gas-product名称没有已审bundle identity时直接拒绝。

## Art源、生成网格和App打包的关系

根目录`balloon-assets`共有151个文件，包括21个shape/color正面SVG、21个对应PNG、七个形状override JSON、4套wallpaper中的48个实例（每个实例有SVG和PNG）、两个manifest、license和说明/系统文件。`manifest.json`记录七种形状、三种颜色及revision1.6.4。七个`overrides/<shape>.json`当前均存在。

开发指引明确写出mesh生成链：

```mermaid
flowchart LR
  A[balloon-assets 正面SVG] --> C[balloonc 解析与三态/网格生成]
  B[balloon-assets/overrides] --> C
  C --> D[Resources/meshes/*.balloonmesh]
  C --> E[data/assets 预览与报告]
  D --> F[AppDelegate运行时加载]
  D --> G[package_resources.sh复制进App]
```

具体依据是开发指引[1055行附近输入/输出说明](<~/Documents/Dev/BalloonSpace/docs/development-guide.md:1055>)及[1189-1191行命令](<~/Documents/Dev/BalloonSpace/docs/development-guide.md:1189>)；运行时由[AppDelegate](<~/Documents/Dev/BalloonSpace/Sources/BalloonSpace/AppDelegate.swift:1903>)从`Resources/meshes`读取mesh；release打包脚本[`package_resources.sh`](<~/Documents/Dev/BalloonSpace/scripts/package_resources.sh:26>)只复制现成mesh、图标和配置资源。当前Package没有`balloonc`target，`build_app.sh`也没有调用它，所以当前release构建依赖已存在的七个`Resources/meshes/*.balloonmesh`，不会在打包时从SVG重生成它们。Art源、override和mesh本身都应保留，保证以后可以追溯或恢复资产生成流程。

Wallpaper另有一条产物链：manifest记录四个主题、48个实例和SVG/PNG输出；它声明的脚本` scripts/skin/build-wallpaper-balloon-assets.mjs`目前不在checkout中。Wallpaper目录不在`package_resources.sh`复制范围内；应把它当作单独保留的视觉材料，不与App mesh资源混为一类。

`Resources`共43个文件。生产打包关系如下：

- 每次都复制`Resources/meshes`七个legacy `.balloonmesh`、`AppIcon.icns`和两种MenuBar PNG。
- 当前daily+SVG profile令`build_app.sh`设置`nc7_resources=1`及`r141_owned_resources=1`，`package_resources.sh`会额外复制整个`Resources/NC7`和`Resources/R141Owned`目录。
- `Resources/NC7`有五份实际NC7 geometry JSON和accepted index；`Resources/R141Owned`有Donut、Treble geometry、settings和accepted index。两份index均列出七个family，并记`allowed_use=geometry inspection and isolated geometry replay only`。文件进入候选bundle证明了资源被打包，不会自行扩大index中记录的允许用途或完成运行验收。
- 图标设计源保存在`Resources/AppIcon/AppIcon.psd`、layers和iconset；打包脚本只取最终`.icns`。这些设计源仍有恢复价值，但不会随runtime资源脚本整目录复制。

Release输入指纹由`build_app.sh:154-185`按源码目录、已选资源目录、Package及脚本计算。上游`balloon-assets`不在这组指纹路径中；`Sources/balloonc`等当前未编译文件仍属于`find Sources -type f`范围，也参与输入指纹。编译选入清单与指纹覆盖集合分别记录；生成后的mesh与NC7/R141资源也参与指纹。`build-profile`的source pin/原始SVG仍是追溯上游来源的重要证据。

## build中三个App身份与FINAL清单

`find build -maxdepth 1`只读到三个App bundle和`.DS_Store`。它们与`FINAL-VERIFICATION.json`的`retained_apps`及`app-decisions.csv`的retain行一致。下面信息来自三个bundle的Info.plist/BuildInfo与现有receipt，不包含本轮重新哈希。

|build路径|版本/build|Bundle ID|Executable|系统最低版本|用途/现有收据|
|---|---|---|---|---|---|
|`BalloonSpace-1.2.2.app`|1.2.2 (16)|`dev.kion.balloonspace`|`BalloonSpace`|14.0|体验比较基线；BuildInfo revision `d9075a6`。|
|`BalloonSpace-1.3.0.app`|1.3.0 (24)|`com.balloonspace.r141-optical-isolated-20261021`|`BalloonSpaceR141OpticalIsolated`|26.0|正式交付；BuildInfo记录`native-self-contained-pure-gas`。|
|`BalloonSpace-SVGNextCandidate-1.5.17.app`|1.5.17 (43)|`com.balloonspace.svg-next-candidate`|`BalloonSpaceSVGFuture`|26.0|最新候选；BuildInfo profile `nc7-ordinary1x-daily-svg`、NC7/R141 resources=1、release输入fingerprint `e9489f57…aa2eb5a`。|

项目最终回执确认生产源码版本build43、348个生产输入fingerprint与交付App一致，source commit映射至`3a8b386af...`；本次只读核对当前build目录中的Info.plist/BuildInfo身份与清单一致，没有重算bundle/二进制哈希，也未启动旧或当前App。

## 应保留与边界

- 当前profile已列入的312个Swift源、OrientationEnvironment C target、七个mesh、当前打包的NC7/R141Owned数据、图标/菜单栏资源和对应plist/accepted index属于当前release输入或身份材料。
- 未profile的`balloonc`/`RenderPreview`是mesh与preview再生成能力；`balloonbench`是历史性能工具；`balloonctl`是operator诊断工具。它们没有进入当前Package不代表无价值，也不能从当前App收据推断它们曾参与build43。
- `balloon-assets`中的SVG、PNG、七个override、wallpaper manifest/输出和AppIcon PSD/layers，是上游视觉或再生成材料，不是当前打包器复制的runtime资源。
- 当前生产bundle包含NC7/R141Owned几何资源，但accepted-index仍把其用途标成几何检查/隔离回放；runtime路径接线与产品接受状态需保留各自明确证据。
- Wallpaper generator在当前checkout缺失；因此现存wallpaper可确认是有manifest的生成产物，完整本地再生成链仍未知。

## 可复核静态来源

- [`Package.swift`](<~/Documents/Dev/BalloonSpace/Package.swift:12>)、[`build-profile.json`](<~/Documents/Dev/BalloonSpace/packaging/liquid/build-profile.json>)
- [`build_app.sh`](<~/Documents/Dev/BalloonSpace/scripts/build_app.sh:26>)、[`package_resources.sh`](<~/Documents/Dev/BalloonSpace/scripts/package_resources.sh:26>)
- [`FINAL-REPORT.md`](<~/Documents/Dev/BalloonSpace/data/investigations/project-cleanup-audit-20261115/FINAL-REPORT.md:7>)、[`FINAL-VERIFICATION.json`](<~/Documents/Dev/BalloonSpace/data/investigations/project-cleanup-audit-20261115/FINAL-VERIFICATION.json>)、`app-decisions.csv`

主owner复核修订：按build_app.sh:169-184纠正「未编译balloonc源不参与指纹」的原初表述；源码编译范围与整目录身份计量范围分开。资源index中的历史允许用途按形成时原文保存，后续采用及覆盖关系由当前需求/交付依据另行解释。
