# 「图案配置」页签六条缺陷的定位与修复（2026-09-18）

- 来源：需求方 2026-09-18 实测「图案配置」设置页签，报六条缺陷（三张截图：预览轮廓拉伸；图像库列表行横向溢出；右栏被撑开、属性表截断）。
- 环境口径：需求方在机器上。**没有开可见窗口、没有 order front、没有截屏、没有跑 `scripts/build_app.sh`**。界面只用离屏方式验：自绘 `NSView` 走 `bitmapImageRepForCachingDisplay` + `cacheDisplay`（不需要窗口），SwiftUI 只量 `NSHostingView.fittingSize`（不需要窗口）。
- worktree：`~/Documents/Dev/BalloonSpace/.claude/worktrees/agent-a0edadd2142083ef5`，分支 `worktree-agent-a0edadd2142083ef5`。
- **没有改** `Sources/BalloonCore/*`；**没有改** `Sources/BalloonSpace/AppDelegate.swift`（另一位 agent 正在合并的分支也动它，本次不需要动，见第 6 条）。

## 0. 一句话结论

| # | 根因 | 文件:行（改前） | 修法 |
|---|---|---|---|
| 1 | 画布相机把 `w+2pad` 映射到画布宽、`h+2pad` 映射到画布高，横纵两个「每米多少点」不相等 | `OverlayCanvasView.swift:36-37` | `OverlayCanvasGeometry.init` 改 aspectFit：两方向同一比例、长边补 `span`、内容居中 |
| 2 | 图像库行是平铺五段（缩略图 + 名称框 `minWidth 90` + 定宽 70 + 定宽 90 + 不限宽引用数），理想宽度随内容长 | `SettingsTabs.swift:756-776`（旧 `imageRow`） | 抽成 `PatternImageLibraryRow`，两行布局 + 单行截断 + `idealWidth/maxWidth` 双钉死 |
| 3 | 右栏属性表用默认 `SliderWithField`（标题列 150 + 输入框 96），一行 246 点；属性表本身不在 `ScrollView` 里 | `SettingsTabs.swift:1003-1089`（旧 `rightColumn`／`slotPropertyPanel`） | 加 `titleWidth`/`fieldWidth` 参数走窄栏口径；属性表套 `ScrollView` 并给 `maxWidth`；左右栏宽度预算写成常量并单测 |
| 4 | 画布 `draw(_:)` 只有 `drawOutline` + `drawHandles`，从没画过贴图 | `OverlayCanvasView.swift:231-240`（旧 `draw`） | 新增 `OverlayPatternPreview`（解码缓存、贴片几何、三档着色）与 `drawPatterns`，裁在轮廓内 |
| 5 | 删除按钮在 `config.wrappedValue = c` **之后**又读 `slot.wrappedValue.id`，而 `slot` 来自 `ForEach($config.slots)` 的**按下标**元素绑定 → 数组越界 trap | `SettingsTabs.swift:987-992`（旧 `slotRow` 删除按钮）、`SettingsTabs.swift:881`（旧 `ForEach(config.slots)`） | 抽 `OverlaySlotRowAction.delete/move` 先取 id 再动数组；列表改按值 `ForEach` + 按 id 现查绑定 |
| 6 | `PatternLibraryEditor.remove` 直接 `slots.removeAll`，不走 `OverlaySlotEditor.removeSlot`，`.fixed(ids)` 里留死引用 | `OverlayCanvasView.swift:99-104`（旧 `remove`） | `remove` 逐位调 `removeSlot`，并返回被摘掉的叠加位 id 供界面清选中项 |

## 1. 预览轮廓被拉伸（实测已确认根因）

改前 `OverlayCanvasGeometry.init`：

```swift
origin = Vector2(x: box.min.x - pad, y: box.min.y - pad)
span   = Vector2(x: w + 2 * pad, y: h + 2 * pad)
```

`worldPoint`/`pixel` 用 `px/viewWidth*spanX` 与 `py/viewHeight*spanY`，所以横向比例是 `viewWidth/(w+2pad)`、纵向是 `viewHeight/(h+2pad)`。画布不是正方形时这两个数不相等，轮廓按面板比例被拉伸——donut 竖向拉长成椭圆环、round 变长条，与截图一致。

改后取 `scale = min(viewW/contentW, viewH/contentH)`，两方向同用它，`span` 按 `viewSize/scale` 补足，原点取包围盒中心减半个 `span`。`worldPoint`/`pixel` 两行公式一个字没动。

判据（`OverlayEditorTests`）：
- `testCanvasGeometryUsesUniformScaleOnNonSquareCanvas`：七形状 × 四种画布尺寸，`pixelsPerMeter == pixelsPerMeterVertical`（1e-9）。
- `testCanvasGeometryFitsOutlineInsideViewAndCentres`：轮廓整个落在画布内、两侧留白相等（0.5 点）、画布上的宽高比等于世界里的宽高比（1e-6）。
- `testCanvasPixelRoundTripOnNonSquareCanvas`：420×260 上往返误差仍 <0.5 点。原来的往返测试只用 400×400 正方形，**正好把这一条掩盖掉了**——这是本次能学到的一条教训：几何往返测试必须用非正方形视口。

## 2. 图像库列表行把左栏撑开（实测已确认）

改前一行是 `HStack`：缩略图 28 + 名称 `TextField(minWidth: 90)` + 尺寸 `frame(width: 70)` + 单色判定 `frame(width: 90)` + 「N 个类型引用」（不限宽）+ 间距，最少 400 点上下，而左栏 `minWidth: 300`、没有上限 → 行把 `HSplitView` 的左栏整个推宽。

改后 `PatternImageLibraryRow`：缩略图 24 + 两行（名称 `TextField`、尺寸·单色·引用数拼一条 `caption` 单行截断）。

**只给 `maxWidth` 不够**（本机离屏实测）：短名 182 点、长名 236 点，理想宽度仍随内容长，而 `HSplitView` 看的正是理想宽度。必须 `idealWidth` 与 `maxWidth` 同时钉死，`minWidth: 0` 保证栏被拖窄时压缩而不是溢出。

同一个坑在**叠加位行**上也有一份：`Text(slot.name)` 没有截断、没有宽度上限，而名称是用户自己在属性表里起的、长度不限。一并按同一条口径修（`lineLimit(1)` + `truncationMode(.tail)` + `idealWidth/maxWidth`）。

判据：
- `PatternCanvasPreviewTests.testImageLibraryRowWidthIsIndependentOfContent`——短名（「兔」，8×8，0 引用）与长名（84 字，4096×4096，7 引用）两行的 `fittingSize.width` 相等（±1 点）且 ≤ `leftRowMaxWidth`。
- `PatternCanvasPreviewTests.testSlotRowWidthIsIndependentOfName`——叠加位行同理。

## 3. 右栏被撑开、属性表显示不全且没有滚动条

三处叠加：

1. `SliderWithField` 的标题列写死 150 点、`ValidatedDoubleField` 的输入框写死 96 点，一行硬性需求 246 点以上；属性表里有四行这样的控件，加上 U/V 两个并排的输入框（各 96）。
2. 画布 `.frame(minWidth: 320, minHeight: 320)`，右栏 `.frame(minWidth: 340)`，左栏 `.frame(minWidth: 300)` 且**没有上限**——两栏的硬性需求加起来超过窗口最小宽度 620。
3. 属性表直接放在 `VStack` 里，画布占掉最小高度之后剩下的高度装不下十来行，最后几行（着色、颜色来源、启用）被裁掉且没法滚到。

修法：
- `SliderWithField` 加 `titleWidth`（默认 150）、`fieldWidth`（默认 96）；`ValidatedDoubleField`/`ValidatedIntField` 加 `fieldWidth`（默认 96）。默认值不变，**其余五个页签逐位不受影响**。
- 「图案配置」的左右两栏一律传 `PatternSettingsLayout.formTitleWidth = 86`、`formFieldWidth = 58`。
- 宽度预算写成 `PatternSettingsLayout` 常量：左栏 240–300、右栏 ≥300、画布 ≥260、`SettingsView.minimumWindowWidth = 620`；`300 + 300 ≤ 620`。
- 属性表套 `ScrollView` 并给 `maxHeight: 300`、`maxWidth: rightColumnMinWidth`。

判据（`PatternCanvasPreviewTests`）：
- `testSlotPropertyPanelFitsInRightColumnMinimumWidth`：把 `slotPropertyPanel` 单独塞进 `NSHostingView`（名称 30 字、随机颜色列表两项），`fittingSize.width ≤ 300`。
- `testColumnWidthBudgetFitsMinimumWindow`：左栏上限 + 右栏下限 ≤ 窗口最小宽度；画布最小边长 ≤ 右栏最小宽度。

## 4. 加了叠加位预览里没有图案（实测已确认）

改前 `OverlayCanvasNSView.draw(_:)` 只有 `drawOutline` + `drawHandles`，`drawHandles` 画的就是需求方看到的「粉色圆加十字」。图案从来没被画过，所以改位置／大小／不透明度／着色／颜色来源／颜色／启用**一律没有反馈**。

新增 `OverlayPatternPreview`：

- `image(for:)`：从 `PatternImageLibrary.fileURL(for:)` 解码，按 `PatternImage.id` 缓存（拖一次手柄要重画几十帧）。导入/移除图像时 `invalidateCache()`。
- `patchGeometry(slot:imageAspect:asset:geo:)`：**尺寸口径照抄着色器**（`BalloonRenderer.shaderSource` 里 `d.x *= bboxAspect`）——`halfWidth` 的单位是「参考包围盒**高度**的比例」，所以世界半宽 = `halfWidth × H`，世界半高 = 世界半宽 ÷ 图像宽高比。旋转在画布坐标系里反号（世界 y 向上、画布 y 向下）。
- `tintColor(_:presets:)`：固定色用自己；随机列表取**第一个**候选（预设按名字查，与 `BalloonRenderer.setShapeOverlays` 同一口径，查不到退白）；取气球色用第一个颜色预设按 `lighten` 掺白（编辑器里没有具体某只球）。
- `inked(_:mode:tint:)`：乘色 = 画图 + `.multiply` 填色 + `.destinationIn` 把 alpha 拿回来（不补最后一步，图案外那圈透明区会被整块填成实色）；蒙版 = 画图 + `.sourceIn` 填色。

`drawPatterns` 裁在轮廓之内（`NSBezierPath.addClip`，even-odd，donut 的孔也正确镂空），按数组顺序画（末尾最上），`enabled == false` 与 `opacity ≈ 0` 直接跳过。

**是 2D 近似**：不做弧面映射（`CurvedSurfaceMapping`）。好处是贴片中心与手柄严格重合；代价是球边缘附近的贴片在真机上会比预览里稍大、并向外挪一点（着色器里 `halfU *= k`、`arc = centre + (anchor-centre)*k`，轮廓处 k→π/2≈1.571）。这是需求方 2026-09-18「平摊坐标、2D 近似即可，不必走 Metal」对方案 §6.3「背景必须走真管线」的放宽，**记为有意偏离**。

判据（`PatternCanvasPreviewTests`，离屏 `NSView` 画到 `NSBitmapImageRep`）：
- `testCanvasDrawsConfiguredPatternPixels`：有叠加位时红色像素成片（>200 个），没有叠加位时 0 个。
- `testCanvasPreviewFollowsEverySlotParameter`：大小（半宽翻倍面积 >2 倍）、位置（包围盒中心横移 >10 点）、旋转（64×16 的长条转 90° 后包围盒由横变竖）、不透明度（0.35 时纯红像素变少、0 时归零）、着色（蒙版档红→蓝）、颜色来源（随机列表第一个候选按预设名生效）、启用（关掉归零）——逐项断言。
- `testCanvasClipsPatternToBalloonOutline`：半宽 0.9 时画布四角不许被染红，球内仍有 >1000 个贴图像素。
- `testPatternIsNotStretchedOnNonSquareCanvas`：420×260 画布上，正方形的图画出来的包围盒仍是方的（±2 点）。
- `testMissingImageFileDrawsNothingAndDoesNotCrash`：库目录里的 PNG 被删只是不画这一层。
- `OverlayEditorTests` 里另有三条纯几何判据：`testPatchGeometryPreservesImageAspect`、`testPatchGeometryHalfWidthMatchesShaderConvention`、`testPatchGeometryRotationIsFlippedForCanvas`，与 `testPreviewTintColourResolution`。

## 5. 删除叠加位立即崩溃（崩溃点已**实测**确认）

### 崩溃点

`SettingsTabs.swift` 旧 `slotRow` 的删除按钮：

```swift
Button {
    var c = config.wrappedValue
    OverlaySlotEditor.removeSlot(&c, id: slot.wrappedValue.id)
    config.wrappedValue = c                                  // ← 数组在这一行变短
    if selectedSlotID == slot.wrappedValue.id { ... }        // ← 这一行再读已经越界的元素绑定
} label: { Image(systemName: "trash") }
```

`slot` 来自 `ForEach(config.slots) { $slot in ... }`，即**绑定集合版**的 `ForEach`。

### 实测证据：这条元素绑定确实按下标读数组

临时探针（跑完即删，不入库）：把 `ForEach($items)` 里每一行的 `$slot` 在 body 求值时捕获出来，`NSHostingView` 离屏布局之后再动源数组。

```
PROBE captured=8
PROBE after remove index0, captured[1] = c      # 原本是 b
PROBE 结论：按下标
```

再把数组清空后读同一条绑定：

```
Swift/ContiguousArrayBuffer.swift:692: Fatal error: Index out of range
error: Process '.../xctest ...' exited with unexpected signal code 5
```

这就是需求方看到的「立即崩溃」：用户「添加叠加位」后数组只有一个元素，点删除 → 写回之后数组为空 → 最后那一行读 `slots[0]` → trap，进程 signal 5。

### 修法（两道）

1. `OverlaySlotRowAction.delete/move`（`OverlayCanvasView.swift`）：**先取 id 再动数组**，写回之后一次都不再读元素绑定。界面按钮与单测走的是同一条路径。
2. 列表由 `ForEach(config.slots) { $slot in }` 改成 `ForEach(config.wrappedValue.slots) { slot in }` + `slotBinding(shape:id:)`（按 id 现查，查不到返回 nil），连「按下标读的元素绑定」本身都不再存在。

### 改前 / 改后

把 `OverlaySlotRowAction.delete` 临时改回旧顺序后跑：

```
testDeletingTheOnlySlotNeverReadsElementBindingAfterMutation
  error: XCTAssertEqual failed: ("1") is not equal to ("0")
         - 删除路径在写回之后又读了按下标的元素绑定——真实 SwiftUI 在这里直接崩
  error: XCTAssertNil failed: "6AA3BA16-…" - 删掉的正是当前选中位，选中项要跟着清掉
testDeletingMiddleSlotClearsTheRightSelection
  error: XCTAssertEqual failed: ("nil") is not equal to ("Optional(2DA81352-…)")
         - 删的是 b，选中的 c 不该被清掉
Executed 2 tests, with 3 failures
```

改回修复版后两条都过（并入 `OverlayEditorTests` 全套 29 项 0 失败）。

单测里的 `IndexedSlotBindingProbe` 是那条按下标元素绑定的**复刻**，越界时记一次数而不是 trap——真 trap 会把整个测试进程带走（上面那段 signal 5 就是），没法断言。被测的是生产代码 `OverlaySlotRowAction`，不是这份复刻。

## 6. 移除图像与删除叠加位走同一条路径

改前 `PatternLibraryEditor.remove` 直接 `overlays[key]?.slots.removeAll { $0.imageID == imageID }`——`selection == .fixed(ids)` 里那几个 id 留成死引用。用「删叠加位」按钮删同一位会一并清（`OverlaySlotEditor.removeSlot` 有这一步），用「移除图像」删却不会，两条路径行为不一致。

改后 `remove` 逐位调 `OverlaySlotEditor.removeSlot`，并返回被摘掉的叠加位 id 集合；`PatternSettingsTab.removeImage` 据此清 `selectedSlotID`，并清一次贴图解码缓存。

已出生气球的 decor：`AppDelegate.fixupOverlayIndices(previous:current:)`（决策 198）对比新旧 `shapeOverlays`，对受影响形状的每只球用 `indexRemap`/`remapDecor` 算新 decor 再发 `setDecor`。移除图像同样会改 `shapeOverlays`，所以这条路径**本来就覆盖**，`AppDelegate` 不需要改。新增 `testRemoveImageRemapsDecorOfBornBalloons` 把这件事钉死：三层叠加删掉中间一层后，`decor.slots` 由 `[0,1,2]` 变 `[0,1]`、`tints` 由 `[3,4,5]` 变 `[3,5]`（被摘那一位的 tint 跟着走，不错位）、`seed` 不变；只叠了被删那一层的球修正后没有图案。

## 改了哪些文件

- `Sources/BalloonSpace/OverlayCanvasView.swift`：aspectFit；`OverlayPatchGeometry`/`OverlayPatternPreview`；`drawPatterns`；`OverlaySlotRowAction`；`PatternLibraryEditor.remove` 返回被摘 id 并走同一条删除路径；`OverlayCanvasNSView` 加 `images`/`colorPresets`。
- `Sources/BalloonSpace/SettingsTabs.swift`：`PatternSettingsLayout`；`PatternImageLibraryRow`；左右栏宽度；窄栏口径；`ForEach` 换按值 + 按 id 绑定；删除/上移/下移走 `OverlaySlotRowAction`；属性表套 `ScrollView`；画布接图像库与颜色预设。
- `Sources/BalloonSpace/SettingsView.swift`：`SettingsView.minimumWindowWidth/Height` 常量；`SliderWithField.titleWidth/fieldWidth`、`ValidatedDoubleField.fieldWidth`、`ValidatedIntField.fieldWidth`（**都有默认值，其余页签逐位不变**）。
- `Tests/BalloonSpaceTests/OverlayEditorTests.swift`、`Tests/BalloonSpaceTests/PatternCanvasPreviewTests.swift`（新增）。
- `Sources/BalloonSpace/Localization.swift`：**顺手补两个批次 5 就漏掉的键**——`L("图案")`（叠加位没起名时的占位）与 `L("着色")`（属性表的着色模式）从批次 5 起就被调用，却从没进过英日两张表，英日界面上这两处一直露中文。补之前按决策 157 的口径先 `grep -c` 确认两表里都是 0 才新增（重复键会在首次使用时 `fatalError`）。`PersistenceAndIPCTests.testLocalizationTablesCoverSameKeys` 守着两表对齐。
- 没有新增其他本地化键（沿用已有的「单色，可换色」「多色」「个类型引用」等）。

## 验证

构建口径：

```
swift build --disable-sandbox --scratch-path <worktree>/.build --jobs 4
swift test  --disable-sandbox --scratch-path <worktree>/.build --jobs 4 --filter ...
```

任务点名的六个套件（一次跑完，最终代码）：

| 套件 | 执行数 | 失败 |
|---|---|---|
| ContextMenuTests | 20 | 0 |
| OverlayEditorTests | 29（原 16，本次 +13） | 0 |
| PatternCanvasPreviewTests（新增） | 9 | 0 |
| PatternImageTests | 12 | 0 |
| PersistenceAndIPCTests | 23 | 0 |
| SettingsTests | 41 | 0 |
| **合计** | **134** | **0** |

应用层整目标（`--filter BalloonSpaceTests`，32 个套件）：**361 项 0 失败**，335 秒。
改到的 `SliderWithField`／`ValidatedDoubleField`／`ValidatedIntField` 是五个页签共用的控件，
新增参数都带默认值，这一轮就是用来确认其余页签没有被带坏的。

**没跑全量 `swift test`**：不带 `--filter` 会把 `BalloonCoreTests` 的物理长跑一起带上，本机同时还有另一位 agent 在 `.build-merge` 里跑测试，27 分钟只推进到第 8 个套件（`AppIconRenderTests`／`AssetRuntimeTests`／`AttachmentTests`／`ClickFlickerTests`／`CollapseResistanceTests`／`ConnectionBandTests`／`ContactTests`／`ContextMenuTests` 全过、0 失败），于是中止，改跑应用层。本次改动**只碰应用层四个文件**，不涉及 `BalloonCore`，核心物理不受影响。

## 没做 / 需求方要看

- **观感一律没验**：颜色、间距、字号、分栏拖动手感、画布拖拽手感、右键菜单弹出位置。本次只保证「宽度不随内容变」「贴图区域有像素且随参数变」这类可量化的判据。
- 预览是 2D 近似，不做弧面映射（见第 4 条）；球边缘附近的贴片与真机会有可见差异。方案 §6.3「背景必须走真管线」仍未实现。
- `followBalloon` 档在预览里用「第一个颜色预设按 lighten 掺白」代表，真机是逐球取自己的颜色。
- 随机颜色列表在预览里取第一个候选，不随机。
- 画布滚轮缩放、option 旋转、跨类型复制（方案 §6.3 列的四条交互需求里的后两条）仍未做。
- `PatternSettingsLayout` 里的几个数（240/300/260/86/58/300）是按 620 点窗口最小宽度反推的一组，能排下但不一定好看，需求方在场时可调；调了之后 `testColumnWidthBudgetFitsMinimumWindow` 会守着不许超预算。
