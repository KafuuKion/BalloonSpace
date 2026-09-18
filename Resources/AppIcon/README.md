# 应用图标（需求7；2026-09-18 Liquid Glass改版）

主体：rabbit-cookie 形状、「青色」预设（`ColorPreset.defaults[0]`，#5CD2EC）、crystal 材质、regular 形态
（无重力世界里稳定 240+120=360 帧，不充气也不放气）。**所有图像都来自本项目自己的 Metal 离屏渲染管线
（`Sources/BalloonSpace/RenderPreview.swift` 的 `renderIcon`）加纯算法的程序化合成
（`scripts/dev/compose_icon.py`：渐变、高斯模糊、alpha 合成、squircle 蒙版），没有调用任何生成图像的能力。**

> 2026-09-18 需求方反馈「图标显得比较灰暗」，本轮改动：① 气球颜色从「蓝色」（#719EF9）改回**青色**
> （#5CD2EC，`ColorPreset.defaults`第一条，即标准态预设本身）；② 背板从暖白到暖灰褐的对角渐变，
> 改成顶部浅冷白到底部浅青灰的纵向渐变；③ 新增卡片内描边（模拟玻璃切边反光）和顶部玻璃高光弧
> （`00b-sheen.png`），观感对齐 macOS 26 Liquid Glass 的「分层、明亮通透」；④ 投影相应减淡、换成
> 同色系深青色，避免在浅背板上显脏。旧版 1024px 效果留档在 `Resources/AppIcon/previous-1.0.0/`，
> 供并排对比。**实测平均亮度**（1024×1024，卡片范围内、感知亮度 `0.2126R+0.7152G+0.0722B`）：
> 新版 227.2/255，旧版 201.9/255，提升约 12.5%；若按整张画布（含透明角落合成到白底）算，
> 新版 237.8/255，旧版 222.1/255。两种口径下新版都明显更亮。

## 产出文件

| 文件 | 尺寸 | 说明 |
|---|---|---|
| `Resources/AppIcon/layers/02-balloon.png` | 1024×1024 | 气球本体渲染（含高光，透明背景，直通 alpha） |
| `Resources/AppIcon/layers/balloon-alpha-mask.png` | 1024×1024 | 气球轮廓 alpha 遮罩（灰度，整张不透明） |
| `Resources/AppIcon/layers/03-highlight.png` | 1024×1024 | 单独提出的高光近似图（**仅供参考，不参与合成**，见下） |
| `Resources/AppIcon/layers/00-backdrop.png` | 1024×1024 | 背板（squircle 卡片，纵向渐变+内描边，透明背景） |
| `Resources/AppIcon/layers/00b-sheen.png` | 1024×1024 | 玻璃高光弧（新增，卡片上半部柔和白色反光，透明背景） |
| `Resources/AppIcon/layers/01-shadow.png` | 1024×1024 | 投影层（透明背景） |
| `Resources/AppIcon/AppIcon-1024.png` | 1024×1024 | 最终合成结果 |
| `Resources/AppIcon/AppIcon.iconset/*.png` | 16～1024 共10张 | `iconutil` 输入 |
| `Resources/AppIcon.icns` | — | 接进 bundle 的最终图标 |
| `Resources/AppIcon/AppIcon.psd` | 1024×1024，5层 | 设计源文件（见下「PSD」一节） |
| `Resources/AppIcon/previous-1.0.0/AppIcon-1024.png`、`README.md` | — | 1.0.0 验收版旧图标与旧文档存档，供亮度/观感对比 |

## 渲染参数（`RenderPreview.renderIcon`）

- 形状：`rabbit-cookie`；颜色：`ColorPreset.defaults`里`name == "青色"`那条（#5CD2EC，即预设列表第一条、
  需求方2026-09-18需求1指定的标准态）；材质：`crystal`；花纹：`none`。
- 世界：无重力（`gravity = 0`），关掉球皮与气嘴漏气，`overInflationRecoverySlider = 0`——与文件里其余
  `settle(mode: nil, frames: 0)`调用点同一套「规则形态」口径（该函数内部本身跑 240 帧）。
- 图标额外再跑 `extraSettleFrames = 120` 帧（合计 360 帧 = 6 秒 @60Hz），确认速度已经降到可忽略，
  不会因为「刚好在哪一帧截的图」在两次运行里画出两个不同的形状。
- 取景：气球包围盒长边占画布 `balloonFraction = 0.74`（落在需求 70%-78% 区间）。
  相机中心比气球几何中心低 `verticalBiasFraction = 0.03 × span`（世界坐标 y 向上），
  气球因此在画面里居中偏上，下方多留空间给结口——不裁切气球本身。
  形状、取景与物理参数不受颜色预设影响（颜色只是外观属性），故包围盒/留白数据与旧版一致：
  x:[135,888]（左右留白约13.2%/13.3%），y:[177,787]（上留白17.3%，下留白23.1%）。
- 输出用**直通 alpha**（`writeStraightAlpha`）：与`RenderPreview.write`那条「预乘色铺白底、alpha写死255」的
  老路不同，这里把预乘色除回直通色再落盘，PNG 本身背景是透明的。
- 命令行入口：`BalloonSpace --icon-render <输出目录> rabbit-cookie 青色 crystal 1024`
  （`AppDelegate.swift`的`--icon-render`分支，激活策略`.prohibited`，不开窗口）。

### 高光层为什么不叠进最终合成

`Sources/BalloonSpace/BalloonRenderer.swift` 的片元着色器是单趟渲染，高光是**加性光**直接叠在体色上算出最终颜色
（约505行：`rgb = base*a + gainRGB*(0.35+0.65*a)`），没有独立的「高光缓冲」可以取。`03-highlight.png`是把体色换成
近黑色（`red=green=blue=0.0008`）重渲染一遍、再按亮度重算 alpha 得到的**近似**高光图——它已经是`02-balloon.png`
渲染过程的一部分，`02-balloon.png`本身已经天然包含这份高光。如果再把`03-highlight.png`叠加到`02-balloon.png`上面，
高光会被算两遍，观感是过曝、发白。所以：
- **最终合成（`AppIcon-1024.png`）只用 `02-balloon.png`，不叠 `03-highlight.png`。**
- `03-highlight.png`保留作为独立的设计参考层（在 PSD 里默认**隐藏**），供设计侧需要更强高光时手工叠加一次参考用。

## 合成图层参数（`scripts/dev/compose_icon.py`）

自底向上：

| 图层 | 位置/尺寸 | 不透明度 | 混合方式 | 参数 |
|---|---|---|---|---|
| `00-backdrop.png` | 824×824 squircle 居中（画布内偏移 100,100），圆角 185px | 100%（squircle外透明） | 正常 | 纵向渐变：顶部 `#F4FBFB`（浅冷白，微偏青）→ 底部 `#DDEFF1`（浅青灰）。色相跟气球「青色」同色系降饱和降对比，而不是像旧版那样跟气球色互补拉开。叠加内描边：距卡片外缘3px、线宽2px、白色、55%不透明度，模拟玻璃切边反光。 |
| `00b-sheen.png` | 1024×1024（新增） | 峰值32%（`SHEEN_PEAK_OPACITY`，落在需求25%-40%区间） | 正常 | 卡片上半部椭圆（左右各比卡片宽60px，顶边在卡片顶部再往上55%卡片高、底边在卡片顶部往下36%卡片高）经高斯模糊（半径70px）羽化、按峰值归一化后统一乘32%，模拟玻璃/亚克力顶部受光的柔和白色反光弧；裁到 squircle 范围内。 |
| `01-shadow.png` | 由 `balloon-alpha-mask.png` 派生，1024×1024 | 18%（`SHADOW_OPACITY`，落在需求15%-22%区间） | 正常 | 高斯模糊半径26px；偏移(-14,+30)（左下，与背板暗部同向，即光源反方向）；颜色`#1C3F47`（气球「青色」#5CD2EC整体乘约30%亮度得到的深青色，同色系加深，不用旧版配暖背板的深靛蓝）；裁切到squircle范围内，避免模糊溢出卡片边缘。 |
| `02-balloon.png` | 1024×1024（渲染时已居中） | 100% | 正常（over） | 见上「渲染参数」 |
| `03-highlight.png` | 1024×1024 | 不参与合成；PSD里默认隐藏，60%（若手工启用） | 正常 | 亮度重算alpha（`luminance × 1.6`夹到[0,1]），黑色区域alpha记0 |

Squircle 蒙版用 4× 超采样画圆角矩形再 LANCZOS 缩小，避免直接栅格化圆角矩形出现锯齿；内描边同样用超采样描边蒙版（`rounded_rect_stroke_mask`），线宽在缩小后仍保持平滑。

## PSD

`Resources/AppIcon/AppIcon.psd` 由 `pytoshop`（`pip3 install --user pytoshop`，此环境有网络，装上了）写出，
**5 个图层**（比旧版多了`sheen`），自底向上：`背板（含内描边） backdrop` → `玻璃高光弧 sheen` → `投影 shadow` →
`气球（含高光）balloon` → `高光参考层（不叠加，仅供调参）highlight-reference`（默认隐藏）。全部是 1024×1024、
位置 (0,0) 的整幅图层，Affinity 打开后按名字对应本文档的层表重新调整即可。
用 `psd-tools`（`pip3 install --user psd-tools`）读回校验过图层名、可见性（仅`highlight-reference`为`False`，
其余均为`True`）、尺寸（均1024×1024，位置(0,0)）与本文档一致。

写盘用 `compression=raw`（不是默认的 RLE）：pytoshop 1.2.1 的 RLE 压缩路径依赖一个未安装的
`packbits` 包，直接用默认参数写盘会在运行时抛 `NameError: name 'packbits' is not defined`。
raw 体积更大（约23MB，比旧版4层的19MB略大，因为多了一层），但不依赖那个包，PSD 本身能被 Affinity/Photoshop 正常打开。

## 未采用的可选项

需求里列的「(e) 可选：细的白色边缘光或结口下方一小段线绳」没有加：
1024px下线绳的粗细天然只有一两像素，缩到32/16px图标尺寸时要么被抗锯齿糊掉、要么在没抗锯齿的整数缩放路径上
产生锯齿噪点，两种情况都会比不画更难看。渲染管线本身在轮廓处已经有 Fresnel 边缘光（着色器`rim`项，见
`BalloonRenderer.swift`片元着色器约492行），`02-balloon.png`里已经能看到气球自身轮廓一圈的亮边，
不需要再额外画一层白色描边。（本轮新增的内描边`RIM_*`是背板/卡片边缘的描边，与这里指气球本体的描边线绳是两回事。）

## 小尺寸目检结论（2026-09-18改版后实测）

- **1024px**：气球居中，两只耳朵与结口都完整；背板顶部浅冷白、底部浅青灰，纵向渐变清楚；卡片上方能看到
  一条柔和的白色玻璃高光弧；投影自然、颜色与气球同色系不显脏；整体观感通透明亮，与旧版暖灰褐背板+深靛蓝
  投影的组合相比明显更「亮」。
- **256px**：耳朵形状、结口、球皮高光条纹都还能看清，卡片的浅色渐变和顶部高光弧依然可辨，整体识别度好。
- **32px**：整体轮廓仍可辨认出「一个圆润主体 + 一长一短两个耳状凸起」，长耳（右上）轮廓清楚，短耳（左侧）
  与主体轮廓部分融合但仍有起伏可辨；结口只剩一个不明显的小凹口；浅色卡片背景仍能辨认，不细节但不影响
  作为「气球」被识别。
- **16px**：细节（耳朵分界、结口）基本消失，只剩「浅色卡片上一个青色圆润色块」的剪影，
  这是 macOS 图标在最小尺寸下的常见取舍（多数系统图标在16px也只保留剪影与主色），
  没有再做特殊的16px专用简化版本。

## 菜单栏图标（需求方2026-09-18需求2；`Resources/MenuBar/`）

同一轮改版把菜单栏图标从SF Symbol `balloon.fill`换成rabbit-cookie标准态的剪影（模板图）。产出：

| 文件 | 尺寸 | 说明 |
|---|---|---|
| `Resources/MenuBar/MenuBarIcon.png` | 18×18 | 状态栏模板图，纯黑剪影+透明背景 |
| `Resources/MenuBar/MenuBarIcon@2x.png` | 36×36 | 同上，独立按36px重新采样（不是18px放大2倍），Retina下更清晰 |

生成逻辑在`scripts/dev/compose_icon.py`的`make_menu_bar_icon()`（`python3 scripts/dev/compose_icon.py`跑一次全部重出，
含这两张）：源直接用同一次`--icon-render`落盘的`layers/balloon-alpha-mask.png`，不额外截图/不额外画——
该mask的灰度值是crystal材质本身的alpha（半透明、边缘因Fresnel而更亮），先在1024px原分辨率二值化
（`MENU_BAR_MASK_THRESHOLD = 2`，任何非零覆盖都算"在气球内"，避免直接拿半透明值当轮廓做出中空的环形剪影），
再按二值结果裁边界框、四周留白`MENU_BAR_PADDING_FRAC = 0.08`（避免贴满画布显局促），
分别缩小到18px和36px（LANCZOS重采样自然产生平滑抗锯齿边缘）。RGB固定写0（纯黑），
颜色由`NSImage.isTemplate = true`交给AppKit按菜单栏深浅色外观接管——图标本身不含颜色信息。

**实测**（本轮核对时重跑脚本验证）：两张图尺寸分别为18×18、36×36；可见像素（alpha>10）的RGB均值都是`(0,0,0)`
（纯黑，无杂色）；alpha取值范围0-255（边缘有抗锯齿的渐变，不是生硬的二值边）；背景透明。
18pt下目检：长耳（右上）轮廓完整清楚，短耳（左侧）以主体旁一个明显的小凸起形式可辨，结口在底部留一个小凹口，
整体仍读作"一个圆润主体+两个耳状凸起"而不是糊成一团。

状态栏接线（`AppDelegate.swift`的`statusBarIcon()`）不在本轨文件归属内，留给核心轨接——用法应为
`Bundle.main.image(forResource: "MenuBarIcon")` 取图、设`isTemplate = true`、`size`设`NSSize(width: 18, height: 18)`，
读不到时回退现有SF Symbol `balloon.fill`。

## 帧数与参数复现

```
RenderPreview.renderIcon(shapeName: "rabbit-cookie", colorPresetName: "青色",
                         material: "crystal", sizePixels: 1024,
                         outputDirectory: "Resources/AppIcon/layers")
# 等价于 extraSettleFrames=120, balloonFraction=0.74, verticalBiasFraction=0.03（均为默认值）
# 命令行等价形式：
# BalloonSpace --icon-render Resources/AppIcon/layers rabbit-cookie 青色 crystal 1024
```

```
python3 scripts/dev/compose_icon.py
```

```
iconutil -c icns Resources/AppIcon/AppIcon.iconset -o Resources/AppIcon.icns
```
（`compose_icon.py`内部已经调用了`iconutil`，上面这行仅供单独重跑时参考。）
