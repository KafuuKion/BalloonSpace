# 应用图标（需求7）

主体：rabbit-cookie 形状、「蓝色」预设（`ColorPreset.defaults[3]`，#719EF9）、crystal 材质、regular 形态
（无重力世界里稳定 240+120=360 帧，不充气也不放气）。**所有图像都来自本项目自己的 Metal 离屏渲染管线
（`Sources/BalloonSpace/RenderPreview.swift` 的 `renderIcon`）加纯算法的程序化合成
（`scripts/dev/compose_icon.py`：渐变、高斯模糊、alpha 合成、squircle 蒙版），没有调用任何生成图像的能力。**

## 产出文件

| 文件 | 尺寸 | 说明 |
|---|---|---|
| `Resources/AppIcon/layers/02-balloon.png` | 1024×1024 | 气球本体渲染（含高光，透明背景，直通 alpha） |
| `Resources/AppIcon/layers/balloon-alpha-mask.png` | 1024×1024 | 气球轮廓 alpha 遮罩（灰度，整张不透明） |
| `Resources/AppIcon/layers/03-highlight.png` | 1024×1024 | 单独提出的高光近似图（**仅供参考，不参与合成**，见下） |
| `Resources/AppIcon/layers/00-backdrop.png` | 1024×1024 | 背板（squircle 卡片，渐变，透明背景） |
| `Resources/AppIcon/layers/01-shadow.png` | 1024×1024 | 投影层（透明背景） |
| `Resources/AppIcon/AppIcon-1024.png` | 1024×1024 | 最终合成结果 |
| `Resources/AppIcon/AppIcon.iconset/*.png` | 16～1024 共10张 | `iconutil` 输入 |
| `Resources/AppIcon.icns` | — | 接进 bundle 的最终图标 |
| `Resources/AppIcon/AppIcon.psd` | 1024×1024，4层 | 设计源文件（见下「PSD」一节） |

## 渲染参数（`RenderPreview.renderIcon`）

- 形状：`rabbit-cookie`；颜色：`ColorPreset.defaults`里`name == "蓝色"`那条（#719EF9）；材质：`crystal`；花纹：`none`。
- 世界：无重力（`gravity = 0`），关掉球皮与气嘴漏气，`overInflationRecoverySlider = 0`——与文件里其余
  `settle(mode: nil, frames: 0)`调用点同一套「规则形态」口径（该函数内部本身跑 240 帧）。
- 图标额外再跑 `extraSettleFrames = 120` 帧（合计 360 帧 = 6 秒 @60Hz），确认速度已经降到可忽略，
  不会因为「刚好在哪一帧截的图」在两次运行里画出两个不同的形状。
- 取景：气球包围盒长边占画布 `balloonFraction = 0.74`（落在需求 70%-78% 区间；实测长边 753/1024 ≈ 73.5%）。
  相机中心比气球几何中心低 `verticalBiasFraction = 0.03 × span`（世界坐标 y 向上），
  气球因此在画面里居中偏上，下方多留空间给结口——不裁切气球本身。
  实测：包围盒 x:[135,888]（左右留白 13.2%/13.3%，接近对称），y:[177,787]（上留白17.3%，下留白23.1%，下方留白更多，符合设计意图）。
- 输出用**直通 alpha**（`writeStraightAlpha`）：与`RenderPreview.write`那条「预乘色铺白底、alpha写死255」的
  老路不同，这里把预乘色除回直通色再落盘，PNG 本身背景是透明的。

### 高光层为什么不叠进最终合成

`Sources/BalloonSpace/BalloonRenderer.swift` 的片元着色器是单趟渲染，高光是**加性光**直接叠在体色上算出最终颜色
（约505行：`rgb = base*a + gainRGB*(0.35+0.65*a)`），没有独立的「高光缓冲」可以取。`03-highlight.png`是把体色换成
近黑色（`red=green=blue=0.0008`）重渲染一遍、再按亮度重算 alpha 得到的**近似**高光图——它已经是`02-balloon.png`
渲染过程的一部分，`02-balloon.png`本身已经天然包含这份高光。如果再把`03-highlight.png`叠加到`02-balloon.png`上面，
高光会被算两遍，观感是过曝、发白。所以：
- **最终合成（`AppIcon-1024.png`）只用 `02-balloon.png`，不叠 `03-highlight.png`。**
- `03-highlight.png`保留作为独立的设计参考层（在 PSD 里默认**隐藏**），供设计侧需要更强高光时手工叠加一次参考用。

## 合成图层参数（`scripts/dev/compose_icon.py`）

| 图层 | 位置/尺寸 | 不透明度 | 混合方式 | 参数 |
|---|---|---|---|---|
| `00-backdrop.png` | 824×824 squircle 居中（画布内偏移 100,100），圆角 185px | 100%（squircle外透明） | 正常 | 对角渐变：右上 `#F7F1E8`（暖白）→ 左下 `#D9CBC0`（暖灰褐）。色相（~30°-40°暖色）与气球蓝（#719EF9，色相约221°）互补拉开，亮部对齐渲染里高光落点（右上）。 |
| `01-shadow.png` | 由 `balloon-alpha-mask.png` 派生，1024×1024 | 30%（`SHADOW_OPACITY`） | 正常 | 高斯模糊半径 26px；偏移 (-14, +30)（左下，与背板暗部同向，即光源反方向）；颜色 `#1B2540`（深靛蓝，不用纯黑，落在暖色背板上不显脏）；裁切到 squircle 范围内，避免模糊溢出卡片边缘。 |
| `02-balloon.png` | 1024×1024（渲染时已居中） | 100% | 正常（over） | 见上「渲染参数」 |
| `03-highlight.png` | 1024×1024 | 不参与合成；PSD 里默认隐藏，60%（若手工启用） | 正常 | 亮度重算 alpha（`luminance × 1.6` 夹到[0,1]），黑色区域alpha记0 |

Squircle 蒙版用 4× 超采样画圆角矩形再 LANCZOS 缩小，避免直接栅格化圆角矩形出现锯齿。

## PSD

`Resources/AppIcon/AppIcon.psd` 由 `pytoshop`（`pip3 install --user pytoshop`，此环境有网络，装上了）写出，
4 个图层，自底向上：`背板 backdrop` → `投影 shadow` → `气球（含高光）balloon` → `高光参考层（不叠加，仅供调参）
highlight-reference`（默认隐藏）。全部是 1024×1024、位置 (0,0) 的整幅图层，Affinity 打开后按名字对应本文档的层表重新调整即可。
用 `psd-tools`（`pip3 install --user psd-tools`）读回校验过图层名、可见性、尺寸与本文档一致。

写盘用 `compression=raw`（不是默认的 RLE）：pytoshop 1.2.1 的 RLE 压缩路径依赖一个未安装的
`packbits` 包，直接用默认参数写盘会在运行时抛 `NameError: name 'packbits' is not defined`。
raw 体积更大（约19MB），但不依赖那个包，PSD 本身能被 Affinity/Photoshop 正常打开。

## 未采用的可选项

需求里列的「(e) 可选：细的白色边缘光或结口下方一小段线绳」没有加：
1024px下线绳的粗细天然只有一两像素，缩到32/16px图标尺寸时要么被抗锯齿糊掉、要么在没抗锯齿的整数缩放路径上
产生锯齿噪点，两种情况都会比不画更难看。渲染管线本身在轮廓处已经有 Fresnel 边缘光（着色器`rim`项，见
`BalloonRenderer.swift`片元着色器约492行），`02-balloon.png`里已经能看到气球自身轮廓一圈的亮边，
不需要再额外画一层白色描边。

## 小尺寸目检结论

- **1024px**：气球居中，两只耳朵与结口都完整，投影自然，背板与气球色相/明度对比清楚。
- **256px**：耳朵形状、结口、球皮高光条纹都还能看清，整体识别度好。
- **32px**：整体轮廓仍可辨认出「一个圆润主体 + 两个耳状凸起」，结口只剩一个不明显的小凹口，
  细节但不影响作为「气球」被识别。
- **16px**：细节（耳朵分界、结口）基本消失，只剩「浅色卡片上一个蓝色圆润色块」的剪影，
  这是 macOS 图标在最小尺寸下的常见取舍（多数系统图标在16px也只保留剪影与主色），
  没有再做特殊的16px专用简化版本。

## 帧数与参数复现

```
RenderPreview.renderIcon(shapeName: "rabbit-cookie", colorPresetName: "蓝色",
                         material: "crystal", sizePixels: 1024,
                         outputDirectory: "Resources/AppIcon/layers")
# 等价于 extraSettleFrames=120, balloonFraction=0.74, verticalBiasFraction=0.03（均为默认值）
```

```
python3 scripts/dev/compose_icon.py
```

```
iconutil -c icns Resources/AppIcon/AppIcon.iconset -o Resources/AppIcon.icns
```
（`compose_icon.py`内部已经调用了`iconutil`，上面这行仅供单独重跑时参考。）
