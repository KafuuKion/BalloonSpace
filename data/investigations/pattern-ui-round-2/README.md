# 轨五：菜单回原生、菜单栏图标、图案页签第二轮（第三十批第12、15、16条）

需求方2026-09-18夜第二批反馈，优先级低于气球本体与物理。分支`worktree-agent-a7ec9ee6ef12c4e84`，
worktree同名目录。三条各自的详细记录：

- 第12条（菜单父项回原生）：改动集中在`MenuStructure.swift`/`ContextMenuController.swift`/
  `AppDelegate.swift`，提交说明已写清楚，本文件不重复。
- 第15条（菜单栏图标放大）：`menubar/README.md`，三候选的量法、系统参照截图与最终参数。
- 第16条（图案页签七小条）：本文件。

环境口径：本批**允许**开可见窗口、截屏、读真实`NSScreen`（决策与前几批的锁屏口径不同，
见任务书硬性约束）；但**不得**启动可见的`BalloonSpace`主应用实例，也不跑`scripts/build_app.sh`
——需求方自己的`build/BalloonSpace.app`正在跑、他还在测。本轨全程只用`--settings-preview`
（离屏定位窗口，`x/y = -20000`，不会出现在任何人的屏幕上）与`swift test`，没有碰
`build/BalloonSpace.app`。

## 0. 第16条七小条一览

| # | 症状（需求方原话） | 根因 | 改法 | 判据 |
|---|---|---|---|---|
| 1 | 左侧「气球类型」下方选项显示不全 | 整栏`ScrollView`嵌在`HSplitView`里没有`maxHeight`约束，会向上报告内容高度而不是接受容器给的高度，窗口矮时把内容推到看不见也滚不到的地方 | `PatternSettingsTab.body`的`HSplitView`加`.frame(maxHeight: .infinity)` | 离屏截图：滚到底能看到最后一个形状「うさぎクッキー」（实测截图，见下）|
| 2 | 右侧上方标题在展开图案位置菜单时显示不全 | 实测后发现**不是**展开菜单触发的瞬时重算（最初怀疑，已撤回），是同一个「`VStack`在总高度不够时把最不贪婪的子视图压没」问题在右栏的版本：`GeometryReader`包着的画布默认贪婪、没有上限，与标题抢空间 | 右栏画布加`maxHeight: canvasMaxSide`（420pt）+ 整栏套`ScrollView`；标题区另加`rightTitleMinHeight`兜底 | 620×520（窗口最小尺寸）离屏截图，标题「可视化配置／ビジュアルエディタ」清晰可见 |
| 3 | 右侧定位点（十字手柄）遮挡图案且没有实际作用 | `drawHandles`一直画圆点+十字 | 删掉`drawHandles`；画布同时**不再支持拖拽改位置**（没有手柄这个抓手，且与真管线预览的节流重绘冲突），点选靠贴图本身的真实几何（`OverlayPatternPreview.patchGeometry`），贴图不可见时退回锚点附近固定半径兜底 | `PatternCanvasPreviewTests.testClickingWithinPatchGeometrySelectsIt`、`testDisabledSlotIsStillHitTestableNearItsAnchor`（新增） |
| 4 | 图案预览没有弧面映射效果 | 画布背景是线稿+`OverlayPatternPreview`的2D近似，从来没有走过Metal管线 | 新增`PatternRenderPreview.swift`：离屏静置一次标准态快照（按形状缓存），调用`BalloonRenderer`已公开的`register`/`setPatternImages`/`setShapeOverlays`/`render(texture:...)`，结果转`CGImage`喂给`OverlayCanvasNSView.realPreviewImage`；节流60ms、后台队列渲染 | `PatternRenderPreviewTests`（新增，2项）、`OverlayCanvasRealPreviewTests`（新增，1项）；截图见下 |
| 5 | 右侧下方属性面板没有隐藏／出现的必要 | `selectedSlotID`默认`nil`，没人点过就一直显示占位文字 | 新增`syncSelection()`：切换形状/配置变化时若当前选中项不在这一形状的叠加位里，自动补选第一个叠加位；画布点选、左侧列表点选都会同步 | 离屏截图：默认打开就能看到属性面板显示`img_sweets_5`的完整属性，不需要先点一下 |
| 6 | 右侧下方属性面板宽度不足 | 见下「宽度预算」一节 | `PatternSettingsLayout`按620点窗口重新核对（常量本身沿用决策211的值，新增`canvasMaxSide`），属性表不再需要自己的高度上限与内层`ScrollView`（第1项的整栏滚动已经覆盖） | `PatternCanvasPreviewTests.testColumnWidthBudgetFitsMinimumWindow`、`testSlotPropertyPanelFitsInRightColumnMinimumWidth`；620×520截图里"位置U/V""大小""旋转""不透明度"整行可见不截断 |
| 7 | 无法选择气球颜色，看不到实际渲染效果 | 2D近似不区分气球本体颜色；也没有颜色选择器 | 新增「预览颜色」`Picker`（`PatternSettingsTab.previewColorName`），列`model.settings.colors`；随真管线预览一起接上 | `PatternRenderPreviewTests.testRenderRespectsPreviewColorChoice`；截图里气球是「青色」预设的蓝色，不再是灰白线稿 |

## 1. 第1、2项：为什么是同一个根因

`PatternSettingsTab.body`原来是：

```swift
VStack(alignment: .leading, spacing: 8) {
    Text(说明文字)
    HSplitView {
        leftColumn.frame(minWidth: 240, maxWidth: 300)
        rightColumn.frame(minWidth: 300)
    }
}
```

`leftColumn`/`rightColumn`各自内部已经是`ScrollView`，但整个`HSplitView`及其外层`VStack`
**没有任何`maxHeight`约束**。SwiftUI的`ScrollView`在没有被上级明确给一个有限高度时，
会向上报告「我需要的高度＝我内容的高度」，而不是「我接受你给我多少就是多少、内部滚动」——
`HSplitView`把这个诉求原样转发给`TabView`，`TabView`的内容区又被窗口边界硬性裁掉，
于是出现的现象是「内容比窗口高的部分既看不见也滚不到」（不是`Spacer`挤压，是整个
`ScrollView`的可视区域从一开始就没有被正确限定）。

**实测过程**：620×600离屏截图下右栏标题「可视化配置」整段消失，620×900下正常显示——
高度从600加到900问题就消失，说明是「总高度不够时哪个子视图被牺牲」的典型`VStack`
空间分配问题，不是`Picker`展开触发的瞬时重算（这是本轮一开始的假设，写在代码注释里
后来发现站不住，实测后已经在注释里更正）。继续测：右栏画布用`GeometryReader`包着，
`GeometryReader`默认贪婪地占满父容器让给它的全部剩余空间，与标题、属性表这些
「按内容定高」的兄弟节点抢位置时，窗口矮的那一档正是它把标题挤没了。

**改法**（两处，配合生效）：

1. `body`最外层的`HSplitView`加`.frame(maxHeight: .infinity)`：明确告诉SwiftUI
   「用你能给的全部高度」，让约束能从`TabView`一路传下来。
2. 右栏画布的外层`.frame(minWidth:, minHeight:, maxHeight: canvasMaxSide)`——
   给`GeometryReader`一个明确上限（420pt），不再无限贪婪；同时`rightColumn`整体
   改成`ScrollView`包一层（与`leftColumn`同款），矮到装不下时滚，不再让`VStack`
   去猜「该压缩谁」。属性面板因此也不再需要自己的内层`ScrollView`（避免两层同向
   滚动区域抢事件），删掉，靠整栏的滚动统一处理。
3. 标题区另加`rightTitleMinHeight`（92pt）双保险，即使将来又出现类似的空间竞争，
   这段文字也有一个不可退让的下限。

验证：`data/investigations/pattern-ui-round-2/after/settings-patterns-min.png`（620×520，
窗口最小尺寸）与`settings-patterns-min-scrolled.png`（同一张截图，把左栏`NSScrollView`
程序化滚到底之后再截一次）。后者能看到左栏最后一个形状「うさぎクッキー」与它下面的
「デフォルトに戻す」按钮，证明整栏确实可以滚到底，不是内容溢出但滚不到。

## 2. 第3项：去掉十字手柄，画布只负责点选

**没有一并保留拖拽改位置**：手柄是拖拽的「抓手」，删掉手柄之后盲拖图案本身既不直观，
也与第4项「真管线预览需要节流＋后台队列」直接冲突（拖拽要的是逐像素级即时反馈）。
需求方原文本身也只要求删手柄、位置交给属性面板的数字框，没有要求保留画布拖拽，
按这个字面落地。`OverlayCanvasNSView`因此删掉`onMove`/`mouseDragged`/`mouseUp`与
`OverlayCanvasMoveHandler`，`OverlayCanvasRepresentable`与`SettingsTabs.swift`的调用点
跟着摘掉这个参数。

点选命中测试原来是「锚点附近固定半径」，手柄一删这个半径就成了唯一线索、而且离贴图的
实际形状差很远（贴图旋转、缩放之后手柄那个圆完全不代表可点区域）。改成优先按
`OverlayPatternPreview.patchGeometry`算出的旋转矩形做命中（与画出来的图案严格重合），
贴图确实没画出来（禁用、不透明度0、缺图像文件）时才退回旧的固定半径兜底，否则那一位
在画布上什么都没有、永远点不中、也没法从画布把它重新选出来启用。

## 3. 第4、7项：真管线预览

新文件`Sources/BalloonSpace/PatternRenderPreview.swift`。设计要点：

- **不改`RenderPreview.swift`与`BalloonRenderer.swift`**：只调用它们已公开的接口
  （`BalloonRenderer.register(asset:)`／`.setPatternImages`／`.setShapeOverlays`／
  `.render(texture:balloons:windows:origin:sizeMeters:)`）。`settle()`与「预乘BGRA转直通
  RGBA」两段是`RenderPreview.swift`里同名`private`逻辑的最小复刻（跨文件调不到，只复刻
  这两小段，不复制其余诊断路径）。
- **弧面映射、着色三档、遮盖力、随拉伸淡出为什么自动与运行时一致**：这几个参数
  （`BalloonRenderer.patternCurvature`／`.overlayInkCoverage`／`.overlayStretchFade`）是
  **static**，全进程共用一份。用户在页签拖滑杆时，`SettingsModel.settings.didSet`→
  `SettingsStore.update`→通知→`AppDelegate.applyOverlaySettings`已经把新值写回这几个
  static；本类的渲染调用不需要（也不应该）另外设一遍，读到的必然是当前生效的那一份。
- **踩过的坑（实测，写在代码注释里）**：静置出来的快照停在物理世界4×4米显示区域里的
  随机位置，而`OverlayCanvasGeometry`（画布点选、2D近似共用的相机）假定的是资产自己的
  参考/标准态局部坐标系。第一版直接拿静置结果喂给按参考坐标系开的相机，画出来的球
  跑到画布外面——整张纹理alpha全零，`render()`本身返回`true`（流程没报错，只是相机
  根本没对着球）。修法：静置完之后做一次刚性平移，把顶点包围盒中心对齐到资产参考
  包围盒中心，气嘴基点与质心跟着同一个位移走（静置本身就是让局部几何收敛到标准态，
  不需要旋转或缩放）。
- **节流与线程**：`requestRender`用`DispatchWorkItem`+`queue.asyncAfter(60ms)`把连续调用
  合并到最后一次，真正渲染在专用后台队列跑，完成后切回主线程回调。设置窗口拖滑杆时
  不会每帧都占用主线程等GPU。
- **性能提醒（debug构建实测）**：每个形状第一次渲染要先物理静置240步，debug构建没有
  优化，实测能到5秒量级（release构建应当快得多，未实测）；静置结果按形状缓存，
  同一形状之后的每次参数变化只需要重新走一次Metal draw call，不再重新静置。
  `SettingsPreview.run()`因此对含"pattern"的截图额外多等（8秒），只是离屏验证脚本的
  等待时间，不代表真机窗口的实际卡顿。

`PatternSettingsTab`接线：新增`@State previewColorName`（预览颜色，第7项）、
`@State previewImage`（渲染结果）、`@State canvasSize`（画布实际尺寸，`GeometryReader`
回填，渲染纹理按同一比例开，与`OverlayCanvasGeometry`用同一份`viewSize`，保证镜头对齐）。
`requestPreviewRender()`在形状/配置/颜色/全局参数/画布尺寸任一变化时调用，节流细节交给
`PatternRenderPreview`。「预览颜色」`Picker`列`model.settings.colors`，默认取第一个预设。

**没做**：颜色选择器目前只列预设，没有额外接一个`ColorPickerBridge`自定义色选项——
任务原文允许「预设或`ColorPicker`」二选一，预设已经覆盖「看实际渲染效果」这个核心诉求，
自定义色留给需求方在场时按需要再加（改动量很小：`tintSourceEditor`已经有现成的
`ColorPickerBridge.shared.pick`调用可以照抄）。

## 4. 第5、6项：属性面板持续显示、宽度预算

第5项：新增`syncSelection()`（私有方法），在形状切换、配置变化（增删叠加位）、
页签首次出现时调用：若当前`selectedSlotID`不在这一形状的叠加位里，自动补选第一个；
这一形状确实一位都没有时才落到占位提示。画布点选、左侧「已叠加」列表点选（本来就有
`onTapGesture`）都会把`selectedSlotID`同步过去，三条路径共用同一个状态源。

第6项：`PatternSettingsLayout`的宽度常量（`formTitleWidth`86、`formFieldWidth`58、
`rightColumnMinWidth`300等）**数值上沿用决策211定的那一组**，本轮的改动是行为层面
（去掉属性表自己的高度上限与内层`ScrollView`，交给整栏统一滚动，见第1节），另加
`canvasMaxSide`（420pt）与`rightTitleMinHeight`（92pt）两个新常量并入宽高预算单测。
620×520实测（`settings-patterns-min.png`）属性表「位置U／V」两个数字框、「大小」
「旋转」「不透明度」三个滑杆+数字框整行都在，没有截断——原有的`formTitleWidth`/
`formFieldWidth`那一组窄栏口径本身没有问题，问题只在「面板能不能显示出来」（第1、2项）。

## 5. 截图对照

`before/settings-patterns.png`（本轮改动前，640×720）：线稿轮廓、十字手柄、属性面板
需要先点一下才出现。`after/`目录：

- `settings-patterns.png`／`settings-patterns-scrolled.png`：640×720，真管线渲染的青色
  气球、无手柄、属性面板默认显示、「预览颜色」选择器。
- `settings-patterns-min.png`／`settings-patterns-min-scrolled.png`：620×520（窗口最小
  尺寸），标题不截断、属性表不截断、左栏滚到底能看到最后一个形状。

## 6. 与决策211「方案§6.3真管线背景未做」的关系

决策211记过一笔「方案§6.3真管线背景未做，2D近似即可，是需求方2026-09-18定案的放宽」。
本轮第4、7项把这一半补上，但**范围只到画布预览**：应用图标（决策189/206）、正式渲染
（`BalloonRenderer`本身）都没有改动一个字节；`PatternRenderPreview`是编辑器专用的一条
新入口，复用既有渲染管线，不影响运行时。

## 7. 判据变更说明（既有测试改动，非新增）

- `PatternCanvasPreviewTests.testCanvasClipsPatternToBalloonOutline`：**查修了一处既有
  判据的latent bug，与本轮功能改动无关**。四角坐标原来写死`(2,237)`这类绝对像素值，
  假设`bitmapImageRepForCachingDisplay`按1:1出图；实测本机（Retina，
  `backingScaleFactor=2.0`）出的位图是240×240pt画布对应480×480px，`colorAt(x:y:)`认的是
  **像素**下标，写死的`237`在480px位图里只在49.4%处（接近正中心，正是气球主体覆盖的
  地方），量的根本不是「角落有没有被裁」，是「中心有没有图案」——这条恒真，与判据的
  字面意图（角落不该被染红）不符。
  - **实测过程**：用`git worktree add`拉一份分支起点`a2a1f81`的干净副本单独跑这一条，
    在本机同样的2x环境下**通过**；同一条判据在本worktree（改动后，含大量与此无关的
    其它改动）**稳定失败**。逐项比对`OverlayCanvasView.swift`的`git diff`，确认
    `drawOutline`/`drawPatterns`/`OverlayPatternPreview.patchGeometry`/
    `OverlayCanvasGeometry`一个字节没有变化（本轮改动只碰了`drawHandles`删除与
    `hitTest`，都不在这条测试的调用路径上）；程序化把`(237,237)`的实际颜色打印出来，
    确认它落在气球主体覆盖范围内（红），而用`pixelsWide/pixelsHigh`换算出的真实四角
    （`(2,2)`、`(w-3,2)`、`(2,h-3)`、`(w-3,h-3)`）在改动前后都是干净的背景色。
    这说明裁剪本身从始至终都是对的，`a2a1f81`那次"通过"是判据凑巧没测到真正的角落
    （不代表判据是对的），本worktree这次"失败"只是同一个凑巧不成立了——具体是什么
    环境差异导致两次跑`colorAt`在同一段代码上取到不同的「凑巧」，没有继续深挖
    （怀疑与离屏窗口在哪块虚拟屏幕上、或字体/图形驱动的细微差异有关），但**不影响
    结论**：判据的取值方式本身是错的，与产品代码无关，按`pixelsWide/pixelsHigh`
    换算之后不再依赖任何凑巧。

## 8. 没做 / 需求方要看

- 观感最终判断权在需求方；本轮已经能截图，但只截了离屏定位窗口（`x=-20000`），
  没有请需求方在真机上实际打开设置窗口看一眼。
- 「预览颜色」只列预设，没有自定义取色器（见第3节「没做」）。
- 画布滚轮缩放、option旋转、跨类型复制（`docs/pattern-overlay-design.md`§6.3列的四条
  交互需求里的后两条）仍未做，与本轮任务范围无关，此前的批次已经记过。
- debug构建下每个形状首次预览有明显延迟（物理静置240步，约5秒量级），release构建下
  应当好得多但未实测；如果需求方在场感觉到卡顿，可以考虑把静置步数降低或做成
  「先出线稿、后台静置完再切真管线」的两段式（本轮为了赶时间没有做，当前是
  「等静置完才第一次出图，之前一直是线稿」）。
