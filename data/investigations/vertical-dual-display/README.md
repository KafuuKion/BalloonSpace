# 上下双屏：上屏只画上方一条带、上屏气球点不到（2026-09-18）

需求方实机环境：**双屏上下分布，主屏（MacBook Air 内置屏）较小在下方，外接屏在上方**。两条现象：

- (a) 上屏只渲染了上方约 1/4 的区域；选「连接」（广域模式）时气球一掉出这块区域就直接进入下屏。
- (b) 气球进入上屏后无法点击、也点不出右键菜单，在「屏幕实际位置的下方」能找到触发位置。

本文件是原始数据。结论与改法见回报正文与 `Sources/BalloonSpace/LayerManager.swift` 里的注释。

---

## 一、真实布局（只读探针实测）

探针：`scratchpad/layout_probe.swift`（本目录下留了一份副本 `layout_probe.swift`）。
`NSApplication.setActivationPolicy(.prohibited)`，只枚举 `NSScreen.screens` 与建不上屏的窗口（`defer: true`，
从不 `orderFront`），不显示任何东西。等价的测试是
`Tests/BalloonSpaceTests/VerticalDualDisplayTests.testPrintCurrentLayout`。

```
屏幕数 = 2

[0] displayID=1 isMain=true
    frame        = (0.0, 0.0, 1710.0×1112.0)
    visibleFrame = (0.0, 0.0, 1710.0×1073.0)
    backingScale = 2.0
    物理尺寸(mm)  = 290.5284237303463 × 188.92842525622518
    maximumExtendedDynamicRangeColorComponentValue = 1.0
    maximumPotentialEDRColorComponentValue = 2.0
[1] displayID=2 isMain=false
    frame        = (-462.0, 1112.0, 2560.0×1440.0)
    visibleFrame = (-462.0, 1112.0, 2560.0×1410.0)
    backingScale = 2.0
    物理尺寸(mm)  = 710.6447980703551 × 399.73769891457476
    maximumExtendedDynamicRangeColorComponentValue = 1.0
    maximumPotentialEDRColorComponentValue = 1.0

displayScale = 0.125  主屏物理宽 = 290.5284237303463 mm
pointsPerMeter = 735.7284
  区域(米) id=1  x=0.0000 y=0.0000 w=2.3242 h=1.5114
  区域(米) id=2  x=-0.6279 y=1.5114 w=3.4795 h=1.9572
```

`DisplayManager.refresh()` 跑出来的量（测试里打印，与上面逐位一致）：

```
  id=1 主屏=是 frame=(0, 0, 1710×1112) visible=(0, 0, 1710×1073) scale=2.0 物理宽=290.53 mm
  id=2 主屏=否 frame=(-462, 1112, 2560×1440) visible=(-462, 1112, 2560×1410) scale=2.0 物理宽=710.64 mm
  pointsPerMeter=735.7284 displayScale=0.125000 兜底比例=否
  区域(米) id=1 x=0.0000 y=0.0000 w=2.3242 h=1.5114
  区域(米) id=2 x=-0.6279 y=1.5114 w=3.4795 h=1.9572
```

注意两点：外接屏**比主屏宽**（2560 对 1710），且整体偏左，所以它的 `origin.x` 是负的（-462）。
「上下相接同宽」那种理想布局在这台机器上并不成立。

**一处更正**（2026-09-18 收尾轮复核）：上一版这里写的是「水平方向居中对齐」，**不对**。
居中的话 `origin.x` 应当是 -(2560 - 1710)/2 = **-425**，实测是 **-462**，两屏中心差 37 点
（主屏中心 855、上屏中心 818）。这 37 点不影响下面任何一处结论——(a)(b) 用的是 `origin` 本身，
不是「居不居中」——但它是需求方在系统设置里手动拖出来的位置，写进文件时不该当成规整布局。

**复核**（2026-09-18 收尾轮，同一份 `layout_probe.swift` 重新编译重跑）：上面每一个数字逐位复现，
`NSWindow` 落点六种写法的结果也逐位复现（见第二节）。布局在两轮之间没有变过。

---

## 二、`NSWindow(contentRect:…screen:)` 的解释口径：决策179 推测甲**证实**

同一份探针里对每块屏各建 6 个窗口（`defer: true`，一个都没 `orderFront`），读回 `frame`：

```
[0] 屏幕 frame = (0.0, 0.0, 1710.0×1112.0)
    甲 contentRect=全局frame, screen: s        -> frame = (0.0, 0.0, 1710.0×1112.0)
    乙 contentRect=屏内(0,0,size), screen: s   -> frame = (0.0, 0.0, 1710.0×1112.0)
    丙 contentRect=全局frame, screen: nil      -> frame = (0.0, 0.0, 1710.0×1112.0)
    丁 丙 + setFrame(frame, display:false)     -> frame = (0.0, 0.0, 1710.0×1112.0)
    戊 甲 + setFrame(frame, display:false)     -> frame = (0.0, 0.0, 1710.0×1112.0)
    己 甲 + setFrameOrigin(origin)             -> frame = (0.0, 0.0, 1710.0×1112.0)
[1] 屏幕 frame = (-462.0, 1112.0, 2560.0×1440.0)
    甲 contentRect=全局frame, screen: s        -> frame = (-924.0, 2224.0, 2560.0×1440.0)   ← 原点翻倍
    乙 contentRect=屏内(0,0,size), screen: s   -> frame = (-462.0, 1112.0, 2560.0×1440.0)
    丙 contentRect=全局frame, screen: nil      -> frame = (-462.0, 1112.0, 2560.0×1440.0)
    丁 丙 + setFrame(frame, display:false)     -> frame = (-462.0, 1112.0, 2560.0×1440.0)
    戊 甲 + setFrame(frame, display:false)     -> frame = (-462.0, 1112.0, 2560.0×1440.0)
    己 甲 + setFrameOrigin(origin)             -> frame = (-462.0, 1112.0, 2560.0×1440.0)
```

**甲就是产品改之前的写法**（`LayerManager.makeSurface`）。带 `screen:` 时 `contentRect` 按**该屏自己的坐标系**
（原点在该屏左下）解释，传全局矩形等于把屏幕原点加了两遍：`(-462, 1112)` → `(-924, 2224)`。
主屏原点恒为 `(0,0)`，翻倍等于没动——**这条缺陷只在副屏上出现，单屏机器永远复现不了**，
这正是决策179 当初只能把它列成「推测甲」的原因。

`constrainFrameRect` 没有介入：borderless 窗口的 `setFrame` 给出的 frame 与传进去的逐位相同（丁、戊、己三行）。

这份实测已经写成测试 `VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`
（单屏机器上自动跳过）。

---

## 三、(a)「上屏只渲染了上方约 1/4」的数字

上屏 frame `x ∈ [-462, 2098]`、`y ∈ [1112, 2552]`；被位移后的覆盖窗口 `x ∈ [-924, 1636]`、`y ∈ [2224, 3664]`。

| 量 | 值 |
|---|---|
| 交集纵向 | 2552 − 2224 = **328 点**，占 1440 的 **22.78%**（贴在屏幕**顶部**） |
| 交集横向 | 1636 − (−462) = **2098 点**，占 2560 的 **81.95%** |
| 交集面积占该屏 | 2098 × 328 ÷ (2560 × 1440) = **18.67%** |

渲染原点仍取真实的 `Surface.screenFrame`，所以**画出来的位置 = 真实位置 + (−462, +1112)**。
于是：

- 真实纵坐标落在上屏**下缘那 328 点**（`y ∈ [1112, 1440]`）里的气球，才会被画到屏幕上，
  而且被画到屏幕**顶部**那 328 点里（`y ∈ [2224, 2552]`）；
- 真实纵坐标高于 1440 的气球，画出来的位置在 2552 以上——桌面之外，**看不见**；
- 气球继续下落、真实纵坐标跌破 1112 就换到下屏的表面（那张表面的窗口在原点 (0,0)，没有被位移），
  于是**立刻**出现在下屏顶部。带子下沿离上屏下缘正好 1112 点（= 下屏高度），
  所以观感就是「从上屏顶部那条带子的下沿直接跳到下屏」。

这三条合起来就是需求方说的「上屏只渲染了上方约 1/4 的区域，气球一掉出这块区域就直接进入下屏」。
判据写成测试 `VerticalDualDisplayTests.testVisibleBandOnTopScreenIsAboutOneQuarter`。

**那条带子的 328 点是什么**（编排者问的「是否等于主屏高度或两屏高度差」）：

```
带子高 = 上屏顶 − 位移后窗口底 = (1112 + 1440) − 2×1112 = 1440 − 1112 = 328 点
```

也就是**两屏高度之差**（上屏 1440 − 主屏 1112），**不是**主屏高度。
带子占上屏的 328 ÷ 1440 = **22.78%**，需求方目测的「约 1/4」对得上。
这个恒等式只在「窗口原点被翻倍」这条根因下成立：位移量恰好等于上屏 `origin.y` = 主屏高度 1112，
而上屏本身高 1440，两者一减就是高度差。
换一台上下双屏、两屏**等高**的机器，带子高就是 0——**上屏会一条都画不出来**，
而不是「画出上面 1/4」。需求方能看到一条带子，纯粹是因为他的外接屏比内置屏高 328 点。

## 四、(b)「触发位置在下方」的数字

三处口径本该一致，被位移后分了岔：

| 口径 | 代码 | 用的是哪个矩形 |
|---|---|---|
| 渲染原点 | `LayerManager.render`：`displays.toWorld(s.screenFrame)` | 真实屏幕矩形 |
| 命中换算 | `InputRouter.toWorld` = `displays.toWorld(全局鼠标点)` | 全局坐标（等价于真实屏幕矩形） |
| 画布实际所在 | `NSWindow.frame` | **被位移的**矩形 |

渲染原点与命中换算都是对的、彼此一致；错的只有第三条。因此：

- **画出来的位置 = 真实位置 + (−462, +1112)**；
- **能点到的位置 = 真实位置**，也就是**画出来的位置 + (462, −1112)**——
  比看到的位置**偏下 1112 点、偏右 462 点**。1112 正好是下屏的高度、上屏 `frame.origin.y`。

这就是「在屏幕实际位置的下方能找到触发位置」。另外，事件只在窗口**真的盖住**的地方才进得来：
上屏的覆盖窗口只盖住 `y ∈ [2224, 2552]`，而可见气球的真实纵坐标在 `[1112, 1440]`，两者不相交，
所以**看得见的那些气球一只都点不到**；真实纵坐标落在 `[2224, 2552]` 的气球点得到，但它们画在桌面之外、看不见。
需求方那句「在下方能找到触发位置」对应的是贴着上屏下缘那一档：它的触发点落在 1112 附近，
正好是**下屏顶部**那条线上，下屏的覆盖窗口盖得到。

**那 1112 点是什么**（同一个问题）：**等于主屏高度**，也等于上屏的 `frame.origin.y`
（上下相接的布局里这两个数必然相等），**不是**两屏高度差（那是 328，见第三节）。
横向那 462 点是上屏 `frame.origin.x` 的绝对值，与任何高度都无关——这一点同时排除了
「CG／AppKit 的 y 翻转」那条假设（第八节），y 翻转不可能凭空造出一个横向偏移。
一句话：**偏移量 = 该屏 `frame.origin`**，两个分量都是，因为初始化时原点被加了两遍。

判据写成测试 `VerticalDualDisplayTests.testOldContentRectRuleMissesByExactlyTheScreenOrigin`
与 `testFixedSurfacesRenderWhereTheyAreHit`。

`DisplayDiagnostics` 里的 `surfaceWindowOffScreen`（决策179 加的那条致命判据）**口径本来就是对的**
——它比较 `windowFrame` 与 `screenFrame`，只是从来没有在多屏机器上跑过。修好之后它自然不再报，
`VerticalDualDisplayTests.testRebuildPlacesEveryOverlayWindowOnItsOwnScreen` 在真实双屏上钉住这一条。

---

## 五、`wideArea` 死区（顺带，未修）

| 布局 | 外接矩形死区占比 |
|---|---|
| 上下相接**同宽**（决策179 表里那一格） | **0%** |
| 需求方的真实布局（1710×1112 下、2560×1440 上、上屏 `origin.x` = −462） | **14.47%** |

真实布局不是同宽，外接矩形比两屏并集多出 14.47%。决策179 记的「`wideArea` 外接矩形死区」那条
在这台机器上**成立**，本次没有修（要动边界建墙口径，仍是单独立项）。
数字写成测试 `VerticalDualDisplayTests.testWideAreaDeadZone`。

---

## 六、全局光的单位修正（决策185 末段甲案）

`LayerManager.globalLight` 原来拿 `first.frame`（**点**）当米用，而着色器的
`falloff = 1/(1+(distance/radius)^2)` 在世界坐标（米）里算。

| | 位置 | 半径 |
|---|---|---|
| 改前（点当米） | (0, 1112)「米」 | 2039.8「米」 |
| 改后（`first.region.frame`，米） | (0, 1.5114) m | 2.7724 m |

本机主屏 1710×1112 点、735.7284 pt/m。改后区域对角线那一头 `falloff` 正好 0.5
（改前 2039.8 m 的半径下整屏恒等于 1，等于一盏均匀光）——这就是需求方接受的观感变化。

`--lighting-preview` **不经过** `globalLight`：`RenderPreview.lighting` 只设 `lightingGain` 与
`maxLightsPerBalloon`，从不给 `renderer.extraLights` 赋值，而 `globalLight` 是
`LayerManager.render(_:displays:)` 里唯一写 `extraLights` 的地方。所以这条修改**不改变
`--lighting-preview` 的任何 PNG 的 md5**（`--render-preview` / `--material-preview` 同理）。

判据写成 `LightingTests.testGlobalLightGeometryIsInMeters` 与
`testGlobalLightUsesMeterRegionNotScreenPoints`。

---

## 七、EDR 色彩空间修正

需求方 2026-09-18 实机：在 MacBook Air 内置屏上开 EDR 后「所有气球颜色变浅」。

真因：`makeMetalLayer` 给 EDR 层设的是 `CGColorSpace.extendedLinearSRGB`——**线性**空间。
而本工程着色器从 `BalloonColor` 的分量一路算到输出，全程是 **sRGB 编码值**（拾色器里的 0 到 1，
没有任何解码）。合成器把缓冲当线性光强解读、再按 sRGB 传递函数编码去显示，等于多做了一次
「线性 → sRGB」的提亮：0.5 会被显示成 0.735，整屏发白。

改法（两条里选改动小的那条）：色彩空间换成 `CGColorSpace.extendedSRGB`。它同样是扩展范围
（允许小于 0、大于 1，高光头空间照留），但传递函数是 sRGB，与着色器输出的编码一致。
着色器与 `BalloonRenderer` 一行未动。

探针读到的 EDR 能力（见第一节）：内置屏 `maximumPotentialEDRColorComponentValue = 2.0`、
外接屏 **1.0**（没有头空间）。设置文案因此补了一句「非 HDR 屏（含 MacBook Air 内置屏）没有头空间，
看不到高于纸白的高光」，三语都改了。

离屏对照见回报正文与 `EDRHighlightTests.testEDRAndSDRPixelsAgreeBelowOneWhileHighlightsSurvive`。
**离屏纹理路径碰不到 `CAMetalLayer.colorspace`**，所以色彩空间本身无法在离屏实测，
只能断言层的属性（`testEDRLayerUsesNonLinearExtendedSRGB`）加上「两条渲染路径在 0 到 1 内像素一致」，
最终确认仍然要需求方在内置屏上看一眼。

---

## 八、编排者转来的 CG／AppKit 翻转假设：**实测否定**（2026-09-18）

假设：`CGWindowListCopyWindowInfo` 的 bounds 是 CG 坐标（主屏**左上**为原点、y 向下），
`NSScreen.frame` 是 AppKit 坐标（主屏**左下**、y 向上），某处不翻转就会把上下两屏对调。

**逐处核对（读代码）**：CG 与 AppKit 相遇的地方全仓只有一处——
`WindowTracker.pointsFrame(cgBounds:mainScreenTop:insetPoints:)`，
配 `WindowTracker.mainScreenTopPoints(screens:)`。`DisplayManager`、`LayerManager`、`InputRouter`
全程只用 AppKit 全局坐标（`NSScreen.frame`、`NSEvent.mouseLocation`），
`CGDisplayScreenSize` 只给物理毫米、不含坐标。

**实测（`cg_probe.swift`，只读，不建窗口）**：

```
mainScreenTop = 1112.0
  id=1 CGDisplayBounds=(0, 0, 1710×1112)      翻转后=(0, 0, 1710×1112)      AppKit frame=(0, 0, 1710×1112)      一致=true
  id=2 CGDisplayBounds=(-462, -1440, 2560×1440) 翻转后=(-462, 1112, 2560×1440) AppKit frame=(-462, 1112, 2560×1440) 一致=true

合计 16 个窗口：落在某块屏上 16，一块都不落 0
  屏 0 上 12 个   屏 1 上 4 个
```

翻转公式 `ak.minY = mainScreenTop - cg.maxY`（x 不变）对**两块屏**都给出逐位正确的结果，
桌面上 16 个真实窗口换算后全部落在某块真实屏幕上，没有一个被换到别的屏。**翻转是对的。**

**数字也不支持翻转假设**：实测的位移是 **(−462, +1112)**。1112 确实等于主屏高度，
但**横向那 462 点**是上屏 `frame.origin.x`，y 翻转**不可能**改变 x。而
`NSWindow(contentRect:…screen:)` 的原点翻倍恰好同时给出这两个分量（原点是 (−462, 1112)，翻倍后多出一份原点）。
所以 (a)(b) 的真因是第二节那条，已实测钉死，不是翻转。

（甲）「仅主屏时主屏的窗口被判成在别的屏上而过滤掉」也**不成立**：
`WindowTracker.refresh` 与 `PhysicsWorld` 里**都没有**按显示器过滤窗口的代码，
窗口表是全桌面的一份，`screenProbes` 给的又是 `NSScreen.screens` 全部（不是被选中的那些）。

**复跑**（2026-09-18 收尾轮，同一个 `cg_probe.swift`，桌面上的窗口已经换了一批）：

```
mainScreenTop = 1112.0
  id=1 CGDisplayBounds=(0, 0, 1710×1112)        翻转后=(0, 0, 1710×1112)        一致=true
  id=2 CGDisplayBounds=(-462, -1440, 2560×1440) 翻转后=(-462, 1112, 2560×1440)  一致=true

合计 19 个窗口：落在某块屏上 19，一块都不落 0   屏 0 上 13 个   屏 1 上 6 个
```

窗口数从 16 变成 19、内容也换了，结论一个字没变：翻转公式对两块屏都逐位正确，
19 个窗口没有一个被换到别的屏上。**否定结论稳定。**

## 九、「仅主屏时窗口对气球完全不起作用」的首要候选：`windowLayerCrowding` 的分母变小

不是坐标问题，是**面积判据**问题。`PhysicsWorld.applyCrowdingRetreat`：

```
let crowded = windowLayerCrowding() > 1.0
```

`crowded` 成立时**在任何接触解算之前**把每一只普通层气球挪到退避层（`.behind`），
退避层不与窗口碰撞——观感就是「窗口对气球完全不起作用」。

`windowLayerCrowding()`：
`free = allowedBounds 面积 − Σ 各窗口裁剪到 allowedBounds 后的面积`，**重叠部分被重复计**；
`crowding = 2 × 最大一只气球的标准面积 ÷ free`。

「仅主屏」改的正是 `allowedBounds`：

| | allowedBounds | 面积 | 触发门限（covered 超过多少就退避） |
|---|---|---|---|
| 仅主屏 **开** | 主屏区域 2.3242 × 1.5114 m | **3.5129 m²** | 3.367 m² |
| 仅主屏 **关** | 两屏外接矩形 3.4795 × 3.4687 m | **12.0694 m²** | 11.923 m² |

门限相差 **3.54 倍**。用需求方桌面上**当前真实的**窗口表实测（`crowd_probe.swift`，只读）：

```
窗口数（layer 0、≥48、非本应用）= 15
仅主屏 开：面积 3.5129 m²；窗口覆盖（重叠重复计）13.9592 m²（覆盖率 397.4%）；free = 0.0000 m² → crowding = ∞ → 拥挤成立
仅主屏 关：面积 12.0694 m²；窗口覆盖（重叠重复计）18.2945 m²（覆盖率 151.6%）；free = 0.0000 m² → crowding = ∞ → 拥挤成立
```

单窗口面积（世界米制）：Claude 2.053 m²、Feishu 2.550 m²（桌面上有两份）、アクティビティモニタ 1.252 m²……
**在小主屏上，Claude 加一个 Feishu（4.60 m²）就已经越过 3.367 m² 的门限**；
两屏合起来则要约 11.92 m²，大约五个同样大的窗口。这就是「仅主屏时不起作用、关掉就正常」的机理。

两点要说清楚：
- 这是**按判据的算术**用真实窗口表算出来的，**不是**跑起来的世界复现（要跑世界得动 `Sources/BalloonCore/*`，
  本次不在授权范围内）。所以标为**首要候选**，不是已证实的真因。
- 当下这份窗口表两种配置都已经 `free = 0`，说明**关掉「仅主屏」也会中**——只是需要更多窗口。
  需求方那次「关掉后挤压就正常」应当是当时开的窗口比现在少。
- 判据本身有一处可议：`covered` 把重叠重复计，实测覆盖率算到 **397%**，
  而两屏并集的真实覆盖率不可能超过 100%。注释里写的「偏保守（更早退避），这正是需要的方向」
  在小屏上会变成「几乎恒真」。改法是按并集算面积（扫描线或栅格近似），
  在 `Sources/BalloonCore/PhysicsWorld.swift`，不属本次授权文件。

### 重叠重复计虚高了多少：并集对照（2026-09-18 收尾轮补测）

上一版只说「重复计会虚高」，没给出虚高多少、也没证明「按并集算就不该触发」。
新探针 `crowd_union_probe.swift`（只读，与 `crowd_probe.swift` 同一份窗口表、同一套裁剪口径，
只多算一列扫描线并集面积）把这一条补上：

```
窗口数（layer 0、≥48、非本应用）= 17，needed = 2 × 标准面积 = 0.1459 m²

仅主屏 开（allowedBounds = 主屏区域，3.5129 m²）
    重叠重复计 covered = 17.3893 m²（495.0%）  free = 0 → crowding = ∞ → 拥挤成立
    并集      covered =  3.1345 m²（ 89.2%）  free = 0.3784 m² → crowding = 0.386 → 不拥挤
    虚高倍数 = 5.55×
仅主屏 关（allowedBounds = 两屏外接矩形，12.0694 m²）
    重叠重复计 covered = 30.5760 m²（253.3%）  free = 0 → crowding = ∞ → 拥挤成立
    并集      covered =  9.2234 m²（ 76.4%）  free = 2.8460 m² → crowding = 0.051 → 不拥挤
    虚高倍数 = 3.32×
```

这三行把结论从「首要候选」推到了**判据算术上的确证**：同一份真实窗口表，
**按现行的重复计口径两种配置都判「拥挤」（crowding = ∞），按并集口径两种配置都判「不拥挤」**
（0.386 与 0.051，离门限 1.0 还差一大截）。也就是说需求方看到的「窗口对气球完全不起作用」
不需要任何别的解释，`covered` 重复计这一条就足够了；而「仅主屏」只是把虚高倍数从 3.32 推到 5.55、
把分母从 12.07 m² 砍到 3.51 m²，让它更早、更稳地恒真而已。

仍要说明的边界：这是**判据的算术**，不是跑起来的世界复现（要跑世界得动 `Sources/BalloonCore/*`）。
**这条 hunk 已转给退避轨**；本轮复查时该轨已经在 `PhysicsWorld` 里落了并集面积
（`Sources/BalloonCore/PhysicsWorld.swift` 里出现了「并集面积一帧只算一次」的缓存，
新测试 `Tests/BalloonCoreTests/WindowCrowdingUnionTests.swift` 共 8 条），本轨不再重复改。

---

## 十、点击气球时闪烁一次（2026-09-18 新增，本轨第四条）

### 真因链条（两段，第二段与第九节是同一件事）

**第一段——换表面那一帧两张表面都没有它。** 点中一只气球时 `PhysicsWorld` 的 `grabBegin`
（`Sources/BalloonCore/PhysicsWorld.swift` 的 `grabBegin` 分支，本轮实测在 368 行；
这几个文件别的轨每天都在改，行号会漂，认符号不要认行号）在 `b.layer != .normal` 且没被钉住时把它提到 `.front`
（决策187 的前移），`grabEnd` 经 `restoreGrabPromotedLayer`（`PhysicsWorld.swift:834`）还回去。
层级一换，`LayerManager.render` 就把它从「该屏后方层表面」换到「该屏前方层表面」。
改之前那一帧里：

| 表面 | `list` | 提交了什么 |
|---|---|---|
| 显示器N／behind | 空（球已不归它） | `hadContent` 为真 → 提交一张**空**帧，把球擦掉 |
| 显示器N／front | `[球]` | 提交一张画着球的帧 |

两张表面是**两个独立的 `CAMetalLayer`**，各自 `nextDrawable()`、各自呈现，彼此之间没有任何同步。
只要后方层那张「擦掉」先落到屏幕上、前方层那张还没到，屏幕上就有一瞬间**两张表面都没有这只球**。
观感就是极短地消失再出现。与节能设置无关：`render` 那一帧是照常提交的，问题在两次呈现的先后。

**第二段——为什么「点哪只都闪」。** 需要更正一处任务书口径：转换是 **`.behind` → `.front`，
不是 `.normal` → `.front`**。普通层的球点下去根本不换层（`grabBegin` 那道 `b.layer != .normal` 拦住了），
所以只有**退避中**的球会闪。而由第九节：在这台小主屏上 `windowLayerCrowding()` 几乎恒真，
`applyCrowdingRetreat` 把普通层的球整批压到 `.behind`，于是常态下几乎每只球都在退避层——
**这条闪烁与第九节那条「仅主屏时窗口不起作用」是同一个拥挤判据的两个表现**。

### 复现（离屏，`Tests/BalloonSpaceTests/ClickFlickerTests.swift`）

同一只球连续三帧、`layer` 由 `.behind` 变 `.front`，读 `LayerManager.lastFrameAssignment`
（新加的只读量：上一次提交时每张表面各画了哪些球）。改之前第二帧的结果是
`{N/front: [1]}`——后方层那张什么都没有；改之后是 `{N/front: [1], N/behind: [1]}`。
六种层级转换全遍历（`testBalloonIsNeverAbsentFromEverySurfaceDuringAnyLayerChange`）。

说明边界：「两张 `CAMetalLayer` 的呈现谁先谁后」是合成器的事，离屏测不了。
能测、也已经钉住的是**充分条件**——不存在「两张表面都没有它」的那一帧。
最终观感确认仍要需求方点一下看看。

**这几条第一次真跑时全红**（2026-09-18 收尾轮，5 条里 4 条红、共 37 处断言失败），
原因不在产品代码，在测试自己少了一步：`LayerManager.render` 的第一道过滤是

```swift
for b in snapshot.balloons where registered.contains(b.shape.rawValue)   // LayerManager.render 开头
```

`registered` 来自 `renderer.registeredShapes`，而 `ClickFlickerTests` 只 `rebuild` 了表面、
**从没调过 `layers.register(asset:)`**，于是每一帧 `lastFrameAssignment` 都是空的，
所有「被画在哪几张表面上」的断言一律拿到 `[]`。产品路径里这一步由 `AppDelegate` 在装载资产时做，
离屏测试必须自己补。修法是在 `makeManagers()` 里读 `Resources/meshes/round.balloonmesh` 注册一次
（读不到就 `XCTSkip`，不把资产轨的中间态算成失败）。

记在这里是因为它说明了一件事：**上一轮「四个测试文件都编译通过」只证明了编译**，
这几条在那之前从来没有真的跑过。

### 改法

`LayerManager.handoverKeys(current:previous:existing:)`（纯函数）：换表面那一帧**新旧两张都画**，
下一帧 `previous` 已等于 `current`，旧表面上那份自然消失——等价于「延后一帧从旧表面移除」，
不需要额外的帧计数。交接帧里球被画两遍、位置完全重合，只持续一帧。

三处配套：
- 连接线跟着端点A的表面走，同样会断，用同一条规则（`render` 里 `linesByKey` 那段）；
- `hasLingeringSurfaceCopies`：交接的**下一帧必须真的提交**，不能被「相同帧跳过」拦住。
  按下之后光标不动、快照逐位不变恰恰是最常见的情形，跳过的话旧表面上那份会一直留着，
  变成「按一下多出一只重影」。交接结束后「相同帧跳过」照常生效（有测试钉住，省电路径没废掉）；
- `rebuild`／`teardown` 调 `resetSurfaceHandover()`：表面销毁重建后旧的归属记录作废，
  否则重建后第一帧会往刚建好的表面上多画一份。

顺带覆盖到的一条（同一条规则，未单独立项）：气球被拖过屏幕边界时 `displayID` 变化也是换表面，
改之前同样会闪一下，现在一并修了。

---

## 十一、收尾轮的验收数字（2026-09-18 下午）

这一节是**跑出来的结果**，不是推断。机器解锁、上下双屏都在，测试进程一律不上屏
（`LayerManager.suppressesOrderFrontForTesting`，见第十节的说明）。

### 11.1 十二个套件

| 套件 | 执行数 | 失败数 |
|---|---|---|
| `MultiDisplayTests` | 14 | 0 |
| `DisplayRebuildTests` | 4 | 0 |
| `RenderSurfaceTests` | 5 | 0 |
| `LightingTests` | 9 | 0 |
| `StartupDisplayScaleTests` | 5 | 0 |
| `EDRHighlightTests` | 5 | 0 |
| `MaterialTests` | 19 | 0 |
| `ScaleChangeFollowersTests` | 5 | 0 |
| `InputRouterTests` | 13 | 0 |
| `SameFrameSkipTests` | 9 | 0 |
| `VerticalDualDisplayTests` | 9 | 0 |
| `ClickFlickerTests` | 5 | 0 |
| **合计** | **102** | **0** |

`VerticalDualDisplayTests` 九条**一条都没跳过**——包括那三条只有多屏机器才跑得起来的
（`testWindowInitInterpretsContentRectInScreenSpace`、`testRebuildPlacesEveryOverlayWindowOnItsOwnScreen`、
`testScreenToWorldRoundTripOnThisMachine`）。其中 `testRebuildPlacesEveryOverlayWindowOnItsOwnScreen`
就是「**修后每张表面的窗口 frame 等于它那块屏的全局 frame**」这一条，在真实双屏上通过。

过程里两次撞到别的轨正在改的文件（`QuietWakeLatchTests.swift` 的 `PowerGovernor.ReasonVerdict`、
`BalloonRenderer.swift` 的 `spotMesh`），按约定等 110 秒重试，各一到两次后自行消失，**不是本轨的问题**。

### 11.2 `--render-preview` / `--material-preview` 的逐字节对照

工作树里有别的轨改过的网格与 `RenderPreview.swift`，直接拿工作树对 `HEAD` 会把别人的改动算进来。
所以做的是**只隔离本轨改动**的 A/B：`git archive HEAD` 解出两份干净快照，
B 上只打本轨那三个文件的 diff（`LayerManager.swift` / `Localization.swift` / `SettingsTabs.swift`），
各自 `swift build` 出 `BalloonSpace` 再跑两个预览。

结果：**28 张 `--render-preview` + 16 张 `--material-preview`，44 张全部 md5 逐字节相同。**

A 侧（= `HEAD`）的 md5；B 侧（= `HEAD` 加本轨三个文件的 diff）逐行相同，`cmp` 也是 44 张零差异：

```
--- --render-preview（28 张）---
1a09770b430b9c362931b22344320658 donut-standard.png
32b376f7f5b3e89e41203bee05dcd6dc rabbit-cookie-max.png
341a7acc6b95a226b5e72fe73fdcb947 donut-max.png
3d931f634eab770f4222adbb011d73ee notes-selected.png
4217f0fcd2ea3328839dceb609a733fa bunny-standard.png
43004ff3b3eaaae4dc003d83850e3d3a treble-selected.png
4a05bf2b1f6d699916293d597edda441 heart-selected.png
50ca8236e4f5b43842e1cf5f3c5595a3 round-selected.png
53f07390d652232f95ac16f4acb0865d treble-deflated.png
56e2fa87547e237c3292557398a5c820 rabbit-cookie-deflated.png
72c0348d83b4186f58f3b2c8dacfefd7 treble-standard.png
73156af2f5845948c799c0cd5c42acc6 round-deflated.png
73df90b17b2e34767f93af8e39e6bd82 bunny-max.png
794b4ea164e3474fe9dd032e6e6c5c32 heart-deflated.png
7afe6bb7f7c516747a6a890603d53eda donut-deflated.png
89a3332bf135788b5bbf0c21dafbffdd donut-selected.png
8b14fea89f4a42ac6689e3fafb18a57e bunny-selected.png
8d3efb81c313bc397b68992a087071b3 notes-deflated.png
93bb6d05fb0c0c3fbcc2d9d47f1ba7c5 rabbit-cookie-selected.png
93eb33ac5e430c55a4f29b2c9e3e6e24 rabbit-cookie-standard.png
9a98785bbf6f7bdb453e9a02a91c594a bunny-deflated.png
a461eb7fe4cde0fb5bde527e2303a16a heart-standard.png
a86fa7367cb7f78af96ad15f2e9fdf77 round-standard.png
ad42147b4c3b24937ac1750035f3dbd9 notes-max.png
bd243b64f24317180f6d4175d3b99d67 notes-standard.png
c250cc30e6c910d817132ff97eabae3f treble-max.png
d11b1dfc33d67d06ae6ebc4c26147cf2 heart-max.png
d11f57962547770a753b8cd4b32d4171 round-max.png
--- --material-preview（16 张）---
0684d206d966881aaf1e6834c3458357 round-matte-cloud.png
0dc769169d297ef8ab62e4114228b16c round-crystal-none.png
2a9e5192608aab519d329758dcb0e810 round-pearl-cloud.png
4afc2f48db96eaadc5fa28f9e8e65d77 round-metal-cloud.png
4b89f523fa10ea270b6a119b2e1aa3fe round-agate-seed1.png
698306402b7307170ef62410317251bf round-crystal-cloud.png
905cad4f5b0730dda5b5a60379f04b5e round-matte-agate.png
9e4acee1e59985070c3a9577f49ef030 round-metal-none.png
a1f6367d785b21943c32f77f888b467e round-crystal-agate.png
a648afa03221e84eb0d537042fe6b95a round-agate-seed3.png
b499a7fdfa399a7120b5074a77031622 round-matte-none.png
ba9afc206ea7ae58329234ce8298435c round-agate-seed4.png
c255681e6c73d4bceac8aaa759151a4c round-pearl-agate.png
d67ed1d38f82cfcae6c6904b42bb07d4 round-metal-agate.png
d8ab36eb474dd570a79243e81eace888 round-agate-seed2.png
e21194cc4b065198858a6ba71cb945ee round-pearl-none.png
```

这本来就是预期：`RenderPreview` 的每一条离屏路径都是 `.bgra8Unorm`（即「EDR 关」那一档），
`makeMetalLayer` 的色彩空间改动只作用在 `CAMetalLayer` 上，离屏纹理根本碰不到；
而 `globalLight` 只在 `LayerManager.render(_:displays:)` 里给 `renderer.extraLights` 赋值，
`RenderPreview.swift` 全文没有一处引用 `LayerManager`。md5 是这条推断的实测背书。

### 11.3 EDR 开／关的逐像素对照

`EDRHighlightTests.testEDRAndSDRPixelsAgreeBelowOneWhileHighlightsSurvive`，240×240 离屏，
出厂默认 `specularGain = 0.45`，四种材质各跑一遍 `.rgba16Float` 与 `.bgra8Unorm`：

| 材质 | 0到1内比较的像素数 | 该范围内最大偏差 | >1.0 的像素数 | EDR 峰值 |
|---|---|---|---|---|
| crystal | 230400 | 0.622/255 | 0 | 1.0000 |
| pearl | 227341 | 0.623/255 | 3059 | 1.2148 |
| metal | 224664 | 0.622/255 | 5736 | 1.9473 |
| matte | 230400 | 0.623/255 | 0 | 1.0000 |

两条都成立：**0 到 1 这一段两条路径的像素差都在 1/255 以内**（最大 0.623/255，就是 16 位浮点
与 8 位定点之间的量化差），**高于纸白的高光在 EDR 路径上保留**（pearl 1.21、metal 1.95，
SDR 路径上这两个材质的峰值恒为 1.0000，被钳掉了）。

必须说清的边界（**推测与实测的分界线就在这里**）：
- **实测**：上表、层属性 `colorspace == extendedSRGB`（`testEDRLayerUsesNonLinearExtendedSRGB`）、
  以及探针读到的两块屏 EDR 头空间（内置屏 `maximumPotentialEDR = 2.0`、外接屏 `1.0`）。
- **推测**：「改用 `extendedSRGB` 之后需求方在内置屏上看到的颜色不再变浅」。
  色彩空间是 `CAMetalLayer` 的属性，离屏纹理路径碰不到它，合成器那一步在离屏环境里根本不发生。
  能证的只有「两条渲染路径在 0 到 1 内产出同一张图」加「层声明的传递函数与着色器输出的编码一致」。
  **最终确认要需求方在内置屏上开一次 EDR 看一眼。**

### 11.4 需要落到别人文件里的 hunk

只剩一条，而且**已经不在本轨手上**：

| hunk | 文件 | 现状 |
|---|---|---|
| `windowLayerCrowding()` 的 `covered` 按**并集**算，不再重叠重复计 | `Sources/BalloonCore/PhysicsWorld.swift` | 已转退避轨；本轮复查时该轨已落地（`PhysicsWorld` 里出现了并集面积的每帧缓存，新测试 `Tests/BalloonCoreTests/WindowCrowdingUnionTests.swift` 8 条） |

本轨这边只补了量：见第九节末尾那三行，同一份真实窗口表按重复计恒判「拥挤」、按并集两种配置都判「不拥挤」。

顺带核过、**不需要**改的两处：
- `NSWindow(contentRect:…screen:)` 这条坑全仓只有 `LayerManager.makeSurface` 一处踩到。
  另外两处建窗口的地方（`SettingsPreview.swift`、`SettingsWindowController.swift`）都没有传 `screen:`，
  不受影响。
- `DisplayDiagnostics.surfaceWindowOffScreen` 的判据本来就对，只是从没在多屏机器上跑过，不必动。

### 11.5 没做完的

- **EDR 显示侧**：只能证到「层声明的色彩空间对了、两条渲染路径在 0 到 1 内一致」，
  「内置屏上颜色不再变浅」要需求方看一眼（11.3 末段）。
- **闪烁的最终观感**：离屏只证了充分条件（不存在「两张表面都没有它」的那一帧），
  「两张 `CAMetalLayer` 谁先呈现」测不了，要需求方点一下看看。
- **`wideArea` 外接矩形死区 14.47%**（第五节）：本轮未修，仍是单独立项。
- **全局光改后的观感**：需求方已在决策项 (1) 里接受甲案，但改后的实际画面没人看过
  （`--lighting-preview` 不经过 `globalLight`，截不出对照图）。
