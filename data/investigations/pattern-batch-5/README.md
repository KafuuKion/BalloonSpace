# 图案批次5：设置界面 + 批次1到4运行时接线，原始数据

范围：`docs/pattern-overlay-design.md` §6、§9批次5；决策195「批次5必须接的口」。
基线：`main` HEAD `9ea0bd51904d64a96c277055487912514754740d`（决策195落地后）。

## 1. 环境限制（如实记录）

机器锁屏、显示器休眠，拿不到窗口服务器；`--settings-preview`需要真正的`NSWindow`才能让
SwiftUI绘制，**今晚没有做**，也没有尝试。本批次的界面排版因此**没有截图确认**，只验证了：

1. 全部相关代码路径编译通过（`swift build`，见下）。
2. 不依赖`NSWindow`的部分——画布坐标换算（`OverlayCanvasGeometry`/`BalloonMeshAsset.standardPoint(atUV:)`）、
   图像库与叠加位列表的增删改（`PatternLibraryEditor`/`OverlaySlotEditor`）、设置变更的接线判据
   （`OverlaySettingsSync`）——单元测试全部离屏跑通。
3. `BalloonRenderer`确实收到了`setPatternImages`/`setShapeOverlays`（构造真实Metal设备与
   离屏渲染，见`OverlayEditorTests.testSetPatternImagesBuildsTextureArrayAndSliceMap`与
   `testSetShapeOverlaysMakesConfiguredPatternVisibleInRender`）。
4. `--overlay-preview`与`--render-preview`两个离屏诊断命令的输出与改前逐字节比对（本文件第3节）。

`OverlayCanvasNSView`的绘制/拖拽手感、`PatternSettingsTab`的排版布局**没有验证**，需求方在场时
需要现场看一眼（同一份限制，决策157/195已经记过一次，本条是同一件事）。

## 2. 测试执行结果

```
swift test --filter 'BalloonSpaceTests\.(SettingsTests|PersistenceAndIPCTests|PatternImageTests|MaterialTests|ContextMenuTests|InputRouterTests|OverlayEditorTests)'
```

| 套件 | 用例数 | 失败 |
|---|---|---|
| ContextMenuTests | 16 | 0 |
| InputRouterTests | 13 | 0 |
| MaterialTests | 19 | 0 |
| OverlayEditorTests（新增） | 16 | 0 |
| PatternImageTests | 12 | 0 |
| PersistenceAndIPCTests | 15 | 0 |
| SettingsTests | 35 | 0 |
| **合计** | **126** | **0** |

`OverlayEditorTests`新增16项：画布坐标往返2项（`testStandardPointAtUVRecoversVertexPositions`
逐顶点误差≤1e-6、`testCanvasPixelRoundTripForAllShapes`画布像素往返误差≤0.5pt，均覆盖全部7个形状）、
`OverlaySlotEditor`增删改4项、`PatternLibraryEditor`增删改3项、`OverlaySettingsSync`接线判据4项、
`AddOneBalloonButton`出生解析1项、`BalloonRenderer`真实接线2项（纹理数组/片索引、离屏渲染像素级对照）。
`ContextMenuTests`新增3项（右键菜单「新增气球」的出生解析）。

`swift build`（全部target：`BalloonSpace`/`balloonbench`/`balloonc`/`balloonctl`/`BalloonMeshKit`）
逐次通过，无新增警告（新文件`OverlayCanvasView.swift`与改动过的文件都没有编译器警告）。

## 3. `--overlay-preview` / `--render-preview` 改前逐字节对照

**方法**：`main`工作树里有另一位在合并notes出生点分支，`Sources/BalloonCore/PhysicsWorld.swift`等
文件此刻是未提交的工作区改动，直接拿当前工作树跟`git diff`前的状态比没有意义（分不清哪部分差异
来自谁）。所以按以下方式隔离：

1. `git archive HEAD` 导出一份干净快照到`pattern5-baseline`（不含任何人的未提交改动）。
2. 复制一份同样的快照到`pattern5-after`，只把本批次改动/新增的12个文件覆盖上去
   （`Sources/BalloonSpace/{AppDelegate,AppSettings,BalloonRenderer,ContextMenuController,
   IPCCommands,Localization,OverlayResolver,SettingsTabs,SettingsView,OverlayCanvasView}.swift`、
   `Tests/BalloonSpaceTests/{ContextMenuTests,OverlayEditorTests}.swift`），`Sources/BalloonCore/*`
   与`Sources/BalloonMeshKit/*`保持`HEAD`原样，不含另一位的改动。
3. 两份快照各自`swift build`（`BalloonSpace`可执行文件），各自跑一次
   `--overlay-preview <out>/overlay`与`--render-preview <out>/render`，对全部输出PNG算md5。

```
baseline: pattern5-baseline/.build/debug/BalloonSpace --overlay-preview out-baseline/overlay
          pattern5-baseline/.build/debug/BalloonSpace --render-preview  out-baseline/render
after:    pattern5-after/.build/debug/BalloonSpace    --overlay-preview out-after/overlay
          pattern5-after/.build/debug/BalloonSpace    --render-preview  out-after/render
```

**结果：31个文件（3张`overlay-preview` + 28张`render-preview`）逐字节全部相同**（`diff`退出码0）。

```
4460175a3071fd5fdc7753e752fe3388  overlay/overlay-curved.png
a70d6211df1528c95b6293f1cfaeb115  overlay/overlay-flat.png
7814f56b3ebe09e0ac32a4da2a4fe6d5  overlay/overlay-matte-agate.png
9a98785bbf6f7bdb453e9a02a91c594a  render/bunny-deflated.png
73df90b17b2e34767f93af8e39e6bd82  render/bunny-max.png
8b14fea89f4a42ac6689e3fafb18a57e  render/bunny-selected.png
4217f0fcd2ea3328839dceb609a733fa  render/bunny-standard.png
7afe6bb7f7c516747a6a890603d53eda  render/donut-deflated.png
341a7acc6b95a226b5e72fe73fdcb947  render/donut-max.png
89a3332bf135788b5bbf0c21dafbffdd  render/donut-selected.png
1a09770b430b9c362931b22344320658  render/donut-standard.png
794b4ea164e3474fe9dd032e6e6c5c32  render/heart-deflated.png
d11b1dfc33d67d06ae6ebc4c26147cf2  render/heart-max.png
4a05bf2b1f6d699916293d597edda441  render/heart-selected.png
a461eb7fe4cde0fb5bde527e2303a16a  render/heart-standard.png
8d3efb81c313bc397b68992a087071b3  render/notes-deflated.png
ad42147b4c3b24937ac1750035f3dbd9  render/notes-max.png
3d931f634eab770f4222adbb011d73ee  render/notes-selected.png
bd243b64f24317180f6d4175d3b99d67  render/notes-standard.png
56e2fa87547e237c3292557398a5c820  render/rabbit-cookie-deflated.png
32b376f7f5b3e89e41203bee05dcd6dc  render/rabbit-cookie-max.png
93bb6d05fb0c0c3fbcc2d9d47f1ba7c5  render/rabbit-cookie-selected.png
93eb33ac5e430c55a4f29b2c9e3e6e24  render/rabbit-cookie-standard.png
73156af2f5845948c799c0cd5c42acc6  render/round-deflated.png
d11f57962547770a753b8cd4b32d4171  render/round-max.png
50ca8236e4f5b43842e1cf5f3c5595a3  render/round-selected.png
a86fa7367cb7f78af96ad15f2e9fdf77  render/round-standard.png
53f07390d652232f95ac16f4acb0865d  render/treble-deflated.png
c250cc30e6c910d817132ff97eabae3f  render/treble-max.png
43004ff3b3eaaae4dc003d83850e3d3a  render/treble-selected.png
72c0348d83b4186f58f3b2c8dacfefd7  render/treble-standard.png
```

（`pattern5-baseline`与`pattern5-after`两份产物哈希逐行相同，above是`pattern5-baseline`那份；
`diff <(md5 baseline) <(md5 after)`在按文件名排序、去掉路径前缀之后没有任何输出。）

**这一次rabbit-cookie的4张也是逐字节相同**，比决策195记录的更好；但决策195的结论
（"rabbit-cookie那4张在改前二进制自身连跑两次之间也不一致"）说的是**同一个二进制反复跑**的
运行间不确定性（疑似settle帧数或资产加载顺序，与本批次无关），与本次"两个不同二进制各跑一次"
是两件事，不能因为这次比对上就推翻那条记录——那条不确定性依然待查，只是没有在本次单次对照里
出现。

## 4. Q49到Q53的落地口径（编排者的决定，需求方不在场）

- **Q49（新增气球菜单深度）**：本批次**没有改**右键菜单或菜单栏的层级，维持决策167的
  「形状→颜色→花纹」三层不变。图案菜单入口留给批次6（方案原文的建议：粘性`NSPopUpButton`
  加「新增气球」子菜单顶部一行，另加已有气球的右键「图案」子菜单）。
- **Q50（墨层两个系数）**：`overlayInkCoverage`默认0.75、`overlayStretchFade`与花纹同口径，
  两个初值都维持`BalloonRenderer`原有的静态量不变，本批次只是把它们开放成`AppSettings`字段
  （`patternCurvature`/`overlayInkCoverage`/`overlayStretchFade`），可在「图案配置」页签的
  「全局参数」段调，默认值与批次4之前逐位相同。
- **Q51（多色图能不能换色）**：未改。`OverlayTintMode`维持原色/乘色/蒙版三档，多色图的换色限制
  仍按`PatternImageLibrary.analyse`导入时的单色判定处理，本批次没有新增「强制换色」开关。
- **Q52（图像尺寸与容量上限）**：**读码确认已在批次1实现，本批次未改动**。
  `PatternImageLibrary.maxSliceSide = 2048`、`sliceSide(for:)`按库里最大图的长边向上取2的幂后
  夹在`[256, 2048]`，`rasterise(_:side:)`用`ctx.draw(image, in: rect)`把原图等比缩进`side×side`
  的片——原图本身不缩（原样存盘），但纹理片超过2048时已经在栅格化那一步等比缩小，与需求方
  2026-09-17对Q52的定案（"提高分辨率但按需动态决定，不是一律用上限"）一致，任务描述里给的
  "取2048×2048、超出等比缩小"落地口径与既有实现相符，因此没有新代码改动。
- **Q53（气嘴/喉道区的图案）**：**没有做**。方案§3.6要求界面把这两个区域画成浅色「不建议区」，
  允许摆但给提示；本批次的`OverlayCanvasNSView`只画了标准态轮廓与手柄，没有画气嘴/喉道的
  高亮区域。原因：这纯粹是画布视觉层的锦上添花，今晚排版本来就验证不了，与其在无法肉眼确认
  的情况下往几何映射里加新代码（气嘴/喉道顶点集合到画布坐标的高亮渲染），不如明确留白、
  记入下面的「没做完」清单，避免引入验证不了的新bug。硬限制（不允许摆）**没有**加，符合
  编排者的决定（只提示不限制）。

## 5. 已知未完成 / 批次6要接的口

1. **`BalloonRenderer.Uniforms`固定4层的硬顶**：方案§5.1原文「最多叠1到8层」，实现受限于
   `overlayPlacement`/`overlayShape`/`overlayTint`三个定长4元组字段，`AppSettings.maxOverlayLayers`
   本批次夹在`1...4`。真要支持到8层需要同时改`Uniforms`布局与MSL的循环展开（`for (int L = 0; L < 4...)`
   那一段），是比这一批更大的改动。
2. **叠加位重排（上移/下移/置顶/置底）不修正已出生气球的`decor`**：`BalloonDecor.slots`存的是
   下标，重排会让已经生成的气球引用到错的下标、图案对错位。方案§5.3建议的修复（重排后遍历
   世界快照发一批命令，逐球按新下标重新对齐）需要`WorldCommand`新增一个`setDecor`类命令——
   `Sources/BalloonCore/*`本批次不让碰（另一位在合并notes出生点分支），这属于IF流程的接口级
   改动，留给批次6。
3. **Q53气嘴/喉道区的「不建议区」视觉提示**：见上，未实现。
4. **`OverlayCanvasNSView`的画布背景是标准态轮廓线稿，不是方案§6.3要求的真管线渲染**：
   按编排者对本批次任务的描述简化（"画该形状的标准态轮廓"），换成真管线渲染时只需替换
   `draw(_:)`里画轮廓的那几行，手柄与拖拽交互不用动。
5. **画布交互只做了拖拽移动、右键置顶/置底/删除**：方案§6.3提到的滚轮缩放、option+拖拽旋转、
   shift约束水平/垂直、"复制到其他类型"菜单项，本批次未实现（不影响核心「配置能落盘、能画出来」
   这条主线，但排版细节需要需求方在场看过之后再打磨）。
6. **「气球配置」页签「图案…」跳转按钮与「图案配置」页签的实际排版**：需求方在场时要看一眼
   （决策157/195同款限制，今晚没有窗口服务器）。
7. **IPC `add`命令走`onMain`同步等待出生解析**：修了一个我自己在接线时才发现的数据竞争
   （`overlayRNG`是`AppDelegate`的可变状态，只应在主线程摸；IPC命令跑在自己的`DispatchQueue`上），
   已用`onMain`包住，但没有为这条并发路径单独写压力测试，只做了代码走查。
