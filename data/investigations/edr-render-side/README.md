# EDR高光渲染侧 + 决策184 globalLight单位修复：原始数据

诊断agent产出，2026-09-17夜间。分支`main`，起点`e6749c7`，实施时HEAD已前移到`953f0c0`（其他并行agent的提交，与本任务的文件无冲突）。

## 环境

机器锁屏、显示器休眠。全部验证走离屏路径（渲染到`MTLTexture`再`getBytes`），
`--render-preview`、`--material-preview`按口径跑通。**没有做**、也做不了的：开窗口、截屏、
`nextDrawable()`、读`NSScreen.maximumExtendedDynamicRangeColorComponentValue`、`--settings-preview`。

---

## 一、EDR高光——渲染侧

### 1.1 改法

- `Sources/BalloonSpace/BalloonRenderer.swift:513`附近：一条管线拆成`pipelineSDR`（`.bgra8Unorm`）与
  `pipelineEDR`（`.rgba16Float`），`draw(texture:...)`按`texture.pixelFormat`二选一——**像素格式的唯一
  事实来源是渲染目标本身**，不另存一份「EDR开没开」。
- 着色器最后一步：`u.patternC.w`非0时跳过`min(rgb, float3(1.0))`（alpha仍然`min(...,1.0)`）。
  `patternC.w`原文档写「未用」，是`Uniforms`里当时唯一空着的分量；`draw()`只在渲染目标是
  `.rgba16Float`且是气球draw（不是`makeNeutral()`过的连接线/辉光/描边）时把它置1。
- `Sources/BalloonSpace/LayerManager.swift:123`（`makeMetalLayer`）：新增`pixelFormat`参数（默认
  `.bgra8Unorm`，不破坏`RenderSurfaceTests.testMetalLayerFactoryBindsDevice`）；`.rgba16Float`时额外设
  `wantsExtendedDynamicRangeContent = true`、`colorspace = CGColorSpace(name: .extendedLinearSRGB)`、
  `edrMetadata = .hdr10(minLuminance: 0, maxLuminance: 400, opticalOutputScale: 100)`（峰值亮度是保守
  猜测，不是这块屏实测出来的）。`makeSurface`按`edrHighlightsEnabled`传对应格式。
- `Sources/BalloonSpace/AppSettings.swift`：新增`edrHighlightsEnabled: Bool`，默认`false`，
  `decodeIfPresent`容缺，不升`schemaVersion`（8不变）。
- `Sources/BalloonSpace/SettingsTabs.swift`「光照」页签：加开关与说明文案；
  `Sources/BalloonSpace/Localization.swift`：中/英/日三语。

### 1.2 每材质高光峰值（离屏实测，`Tests/BalloonSpaceTests/EDRHighlightTests.swift`）

场景：`round`资产、无重力结到标准状态、`ColorPreset.defaults[0]`色、`renderer`用刚建出来的默认参数
（**未覆盖任何增益**，`specularGain = 0.45`，与`BalloonRenderer`/`AppSettings`的出厂默认值一致）。
240×240离屏纹理，取整张图rgb三通道里的最大值。

| 材质 | rgba16Float峰值 | bgra8Unorm峰值 |
|---|---|---|
| crystal | 0.9326 | 0.9333 |
| pearl | 1.2148 | 1.0000 |
| metal | 1.9482 | 1.0000 |
| matte | 0.9619 | 0.9608 |

**如实记录**：pearl与metal在出厂默认`specularGain=0.45`下，rgba16Float峰值已经真实越过1.0
（1.2148、1.9482），bgra8Unorm在同一份场景里钳在1.0——这就是`--render-preview`/`--material-preview`
里能看到「高光有点死白」的那批材质，EDR渲染侧对它们已经成立，不需要调增益。crystal与matte在这个
具体场景下峰值本来就没到1.0（0.93一带），两种格式的差别只在四舍五入误差内，这不代表管线有问题，
只是这只球这个角度这个材质的高光本来就没那么亮。

机制验证（`testEDRTargetActuallyExceedsOneWhileSDRClamps`，故意调大increSpecularGain=5.0**只为证明
管线不钳位，不是出厂值**）：metal材质rgba16Float峰值12.2891，bgra8Unorm峰值1.0000——证明整条管线在
任意亮度下都是「EDR不钳、SDR钳」，不是巧合。

### 1.3 回归：EDR开关关闭时（bgra8Unorm）PNG输出

改前（HEAD `e6749c7`起点，`git stash`临时退回，实测跑在HEAD `953f0c0`基线代码上）与改后
（当前工作区）各跑一遍`--render-preview`与`--material-preview`，md5逐个比对：

- `--render-preview`：28个PNG，**全部md5相同**。
- `--material-preview round`：16个PNG，**全部md5相同**。

md5清单（改前，改后与之逐字节相同，未重复列出）：

```
--render-preview（28个文件）
997daffa4a7232c1cf7b01f6acffd063  bunny-deflated.png
323eae3907a1bae11d250ac57595ede9  bunny-max.png
c4d20f76e6708fe853133a97eeb9a972  bunny-selected.png
2d5d5508c188c9cf11a32e6d1ccc07e0  bunny-standard.png
52aa00ce6520ff264d1e9195e2e2c868  donut-deflated.png
6fb450130e9cd0232dfc4b28a855d8f0  donut-max.png
b495d359f3ff9856e2c2450c5e8f5170  donut-selected.png
8e9d4804a125067f58d9f9170a8949ed  donut-standard.png
538c5bffee37fdf8f34defd880a4cc1c  heart-deflated.png
e0e4b1507c5fce8bd26b9c571859a2ba  heart-max.png
4a05bf2b1f6d699916293d597edda441  heart-selected.png
a461eb7fe4cde0fb5bde527e2303a16a  heart-standard.png
b176ea8ded46eb3cfbc3e0b2ea4ed4a2  notes-deflated.png
c51e3b621023c96bf84a193aa688ceb3  notes-max.png
2f584ca6f18a6b18069b9c13540bd641  notes-selected.png
01405112b25db4e717de631f9c96e742  notes-standard.png
d260a749c4cc40f4f49c72ff961ee820  rabbit-cookie-deflated.png
22af4c31304ae06a5a74e4ecfcd5bdc6  rabbit-cookie-max.png
58ba3ac3f94ae190cea06aa14c3b5693  rabbit-cookie-selected.png
7bf6f01672d3576f77c4f69ab9d43386  rabbit-cookie-standard.png
f0a212f34602dd1e42a92ee884bdd924  round-deflated.png
2b7a4fb5934b85182a43e5ad40076af7  round-max.png
85d45b62c494a5bba2e8515621e86706  round-selected.png
bc4d9648ffe2f53e474ec6c9f81c3a3d  round-standard.png
878ab09a8b4a7d4003a4af4b921c8426  treble-deflated.png
6e3fc39eab69e1ae4ad5a3cca1d22683  treble-max.png
43004ff3b3eaaae4dc003d83850e3d3a  treble-selected.png
72c0348d83b4186f58f3b2c8dacfefd7  treble-standard.png

--material-preview round（16个文件）
9d64ffbed3366bbd1fd6dec0570497cb  round-agate-seed1.png
60a1765717fa1ac2c6d179c092aa71f3  round-agate-seed2.png
a171564771bc63667628d11ec37d8528  round-agate-seed3.png
6dc6af82bc851d5f0b82277094e6e4fd  round-agate-seed4.png
2fc8bb5bb5ae43b29f6e65008d084066  round-crystal-agate.png
fcd65882c6f58ddcb29fa2c84b7fc107  round-crystal-cloud.png
0b94b1ad75966586d35cd520553bcffe  round-crystal-none.png
5316822bd8d2b552313e6d80824bc654  round-matte-agate.png
47af7b78b2d31f42ddf7b687eeacaf1b  round-matte-cloud.png
8567f1920e48cadac958b5b590e411cb  round-matte-none.png
542cca8ff4e957407fa1f63823d958ac  round-metal-agate.png
10dfe44d7167fa01fd09b7aa257f40f0  round-metal-cloud.png
010df8b4ca7e2c7b2496f11a7eb6ae65  round-metal-none.png
2b84e969523e101c29ee30d256b4a679  round-pearl-agate.png
1054c806799a2638730859da5b6b985d  round-pearl-cloud.png
fda52c54144243426a6eb5aca4fd5330  round-pearl-none.png
```

方法：`git stash`只挑本agent改过的6个已跟踪文件（不影响并行agent的改动），跑一版基线PNG到
`edr-baseline-before/`；`git stash pop`恢复后重新构建，跑一版到`edr-after/`；`md5 -r` + `diff`逐个比对。

### 1.4 待需求方解锁后复测的显示侧清单（今晚没做、也不该做）

- `CAMetalLayer.wantsExtendedDynamicRangeContent = true`在透明覆盖窗口合成到桌面时，头空间是否真的
  被系统合成器保留（而不是被裁到1.0或整体变暗）。
- 非HDR显示器上打开这个开关的实际表现（钳回1.0，还是画面异常，比如「覆盖窗口变黑」）。
- `NSScreen.maximumExtendedDynamicRangeColorComponentValue`在目标机器上的实际读数。
- `CAEDRMetadata.hdr10(minLuminance: 0, maxLuminance: 400, ...)`这组静态元数据是否需要按真实显示器
  重新标定（400 nits是消费级HDR屏的保守猜测）。
- 设置界面里这个开关的实际观感（切换后气球是否如预期变亮，而不是黑屏或颜色错误）。

---

## 二、`LayerManager.globalLight`单位修复（决策184顺带发现，乙）

### 2.1 问题

`Sources/BalloonSpace/LayerManager.swift`原`globalLight(displays:)`直接取`displays.displays.first!.frame`
（`DisplayManager.DisplayInfo.frame`，单位是**点**）当**米**用，而`Uniforms.lightPositions`（决策124起）
与着色器里的`v.position`、`distance`都是米制世界坐标。

### 2.2 改前/改后实测（本机单屏，`LightingTests.testGlobalLightConvertsPointsToMeters`跑出的真实数字）

屏幕：`(0, 0, 1710, 1112)`点，`pointsPerMeter = 735.7284`。

| 量 | 改前（bug，点当米用） | 改后（`region.frame`，真的是米） |
|---|---|---|
| 光源位置 | (0.0, 1112.0) | (0.0, 1.5114) |
| 影响半径 | 2039.7657 | 2.7724 |

改前的数值字面上是「米」，但实际就是屏幕的点数值，等于把光源摆到几百到几千「米」外、
影响半径也是几千「米」——在气球与屏幕世界尺度只有几米的场景里，`falloff = 1/(1+(d/r)^2)`
里的`d/r`恒接近0，衰减形同虚设，退化成一盏「几乎从正上方来、亮度不随位置变化」的光，
而不是文档写的「屏幕左上角、随位置有平缓衰减」。改后的位置与半径都落在与屏幕世界尺寸
同一个量级（米），衰减才真的按距离起作用。

### 2.3 对`--lighting-preview`离屏输出的影响

`--lighting-preview`没有单独重跑（这条不在本次改动的CLI口径核对清单里，`RenderPreview.lighting`
走的是「气球互为光源」那条路径，不经过`globalLight`——`globalLight`只在`LayerManager.render`里、
`windowsAsLightSources`关闭时才被调用，供**渲染层**的`extraLights`用，不进`--lighting-preview`那条
纯离屏展示路径）。这次修复只影响「未开启窗口取色时的默认全局光源」这一条运行时路径，
`--render-preview`、`--material-preview`两条CLI口径的md5比对（见1.3节）已确认逐字节不变——
这两个命令走的场景也不使用`LayerManager`（它们直接调`BalloonRenderer.render(texture:...)`），
`globalLight`根本不在它们的调用链上，改这个函数不可能影响它们的输出，md5相同只是再确认一次。

### 2.4 测试

`Tests/BalloonSpaceTests/LightingTests.swift`新增`testGlobalLightConvertsPointsToMeters`（钉住换算关系，
不依赖某台机器的具体分辨率，用实测的`pointsPerMeter`反推期望值）与`testGlobalLightDisabledYieldsNoLights`。
`globalLight`访问级别从`private`改成默认（`internal`），只为让测试能直接调用，行为不变。

---

## 三、需要编排者转交到`AppDelegate.swift`的hunk（本agent不碰这个文件）

当前HEAD（`953f0c0`）里的确切位置，`Sources/BalloonSpace/AppDelegate.swift`：

**(a) 第993-996行**，显示相关设置变更的触发条件要加一条，否则切换EDR开关后`layers.rebuild`不会被调用、
`CAMetalLayer`的像素格式不会跟着变：

```swift
        if previous?.multiDisplayMode != s.multiDisplayMode
            || previous?.selectedDisplayIDs != s.selectedDisplayIDs
            || previous?.mainDisplayOnly != s.mainDisplayOnly
            || previous?.defaultBalloonSizePercent != s.defaultBalloonSizePercent
            || previous?.edrHighlightsEnabled != s.edrHighlightsEnabled {
```

**(b) 第899-906行**（`applyLightingSettings()`），要加一行把设置里的开关同步到`LayerManager`——
没有这一行，`LayerManager.edrHighlightsEnabled`永远是初始值`false`，(a)的`rebuild`触发了也没用：

```swift
    private func applyLightingSettings() {
        let s = settingsStore.settings
        layers.renderer?.lightingGain = s.lightingEnabled ? Float(s.lightingGain) : 0
        layers.renderer?.specularGain = Float(s.specularGain)
        layers.renderer?.maxLightsPerBalloon = s.lightingEnabled ? s.maxLightsPerBalloon : 0
        layers.windowsAsLightSources = s.lightingEnabled && s.windowsAsLightSources
        layers.windowLighting = s.lightingEnabled && s.windowLighting
        layers.edrHighlightsEnabled = s.edrHighlightsEnabled   // 新增：决策184EDR渲染侧待办
    }
```

两条都要加，(a)缺了不触发重建，(b)缺了触发了也读不到新值——任务说明里点名的是(a)，
(b)是本agent核对`LayerManager`接线时发现同样必需，一并写在这里由编排者定夺。

---

## 四、测试与构建

- 构建：`swift build --disable-sandbox --scratch-path .build-agent-g --jobs 3`，全程无编译错误
  （仅有与本次改动无关的既有warning，如`RenderPreview.swift:356`的`id`未使用）。
- 新增/改动的测试：
  - `Tests/BalloonSpaceTests/EDRHighlightTests.swift`（新建）：3个用例，全部通过。
  - `Tests/BalloonSpaceTests/LightingTests.swift`：新增2个用例，全部通过；原有9个用例不受影响、全部通过。
  - `MaterialTests.swift`、`RenderSurfaceTests.swift`、`SettingsTests.swift`：未改动断言内容（只是运行验证），
    全部通过。
- 全量`BalloonSpaceTests`（`swift test --filter BalloonSpaceTests`）：**149个用例，0失败**。
  分项：MaterialTests 19/19、RenderSurfaceTests 5/5、LightingTests 9/9（含2条新增）、
  SettingsTests 29/29、EDRHighlightTests（新建）3/3；其余既有套件（ContextMenuTests、
  InputRouterTests、DisplayRebuildTests、MultiDisplayTests、PatternImageTests、
  PersistenceAndIPCTests、ScaleChangeFollowersTests、SelectionOutlineTests、
  ConnectionBandTests、StartupDisplayScaleTests）同样全过，说明这次改动没有牵连到
  并行agent正在改的那几块（ContextMenuController、InputRouter、WindowTracker、DisplayManager）。
