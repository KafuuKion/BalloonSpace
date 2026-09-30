# 官方来源与支持范围

检索日期：2026-10-01。只引用Apple Developer官方页面；以下链接用于复查调研判断。

| 来源 | URL | 支持的判断 |
|---|---|---|
| AppKit `NSVisualEffectView` | https://developer.apple.com/documentation/appkit/nsvisualeffectview | AppKit提供系统管理的半透明/模糊材质；behind-window使用窗口后的内容，in-window使用本窗口内容；支持material、blendingMode和maskImage。 |
| AppKit `NSVisualEffectView.maskImage` | https://developer.apple.com/documentation/appkit/nsvisualeffectview/maskimage | maskImage的alpha通道决定视觉效果材质哪些部分显示。 |
| AppKit `NSVisualEffectView.blendingMode` | https://developer.apple.com/documentation/appkit/nsvisualeffectview/blendingmode-swift.property | BehindWindow模糊窗口后的内容，WithinWindow模糊当前窗口视图后的内容。 |
| AppKit `NSGlassEffectView` | https://developer.apple.com/documentation/appkit/nsglasseffectview | macOS AppKit公开动态玻璃视图；公开属性包括contentView、cornerRadius、style、tintColor和交互标记，没有blur radius属性。 |
| SwiftUI `glassEffect(_:in:)` | https://developer.apple.com/documentation/swiftui/view/glasseffect%28_%3Ain%3A%29 | Liquid Glass有regular默认样式，可用Shape指定轮廓；系统在形状后绘制材料并施加前景效果。 |
| SwiftUI `Glass` | https://developer.apple.com/documentation/swiftui/glass | 公开Liquid Glass配置是regular/clear/identity样式及tint/interactive，没有半径参数。 |
| SwiftUI Liquid Glass性能建议 | https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views | 多个效果应考虑容器合并；过多容器或容器外效果可能降低性能。 |
| SwiftUI `blur(radius:opaque:)` | https://developer.apple.com/documentation/swiftui/visualeffect/blur%28radius%3Aopaque%3A%29 | 对SwiftUI视图渲染应用高斯模糊，并公开radius参数；这不提供其它App/窗口的背板像素。 |
| ScreenCaptureKit | https://developer.apple.com/documentation/screencapturekit | 捕获显示器、App和窗口内容，产生可由应用处理的样本缓冲；文档要求请求用户屏幕录制权限及`NSScreenCaptureUsageDescription`。 |
| Apple示例：macOS捕获屏幕内容 | https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos | ScreenCaptureKit可选择显示器或窗口，首次运行示例会请求Screen Recording权限。 |
| `CALayer.backgroundFilters` | https://developer.apple.com/documentation/quartzcore/calayer/backgroundfilters | Core Animation公开可调的背景滤镜；文档说处理layer后方透过该layer显示的内容，通常属于superlayer，并示范同一layer树内的重叠文字层。没有写明独立窗口或其它App桌面背板，也没有承诺跨窗口刷新行为。 |
| `CIGaussianBlur` | https://developer.apple.com/documentation/coreimage/cigaussianblur | Core Image滤镜需要明确的`inputImage`，并公开像素半径；自身不提供跨窗口像素来源。 |
| `CIFilter.gaussianBlur()` | https://developer.apple.com/documentation/coreimage/cifilter-swift.class/gaussianblur%28%29 | 官方示例从传入`CIImage`输出模糊图像，可调radius。 |
| `NSView.layerUsesCoreImageFilters` | https://developer.apple.com/documentation/appkit/nsview/layerusescoreimagefilters | 直接给layer挂Core Image滤镜时需要告知AppKit；文档说明这会让layer层级回到应用进程内渲染，且AppKit通过view的滤镜属性接入时会自动处理。 |
| `NSVisualEffectView` | https://developer.apple.com/documentation/appkit/nsvisualeffectview | behind-window把桌面/其它窗口内容作为背景；系统材料会受材质与系统设置影响，不按用户指定的颜色选择。文档未公开数值半径，也不保证色彩保留比例或实时延迟。 |
| `NSVisualEffectView.maskImage` | https://developer.apple.com/documentation/appkit/nsvisualeffectview/maskimage | alpha通道遮罩视觉效果材质范围；没有说明alpha可调节模糊半径。 |
| `NSVisualEffectView.BlendingMode.behindWindow` | https://developer.apple.com/documentation/appkit/nsvisualeffectview/blendingmode-swift.enum/behindwindow | 明确包括桌面或其它窗口内容；这是系统管理的跨窗口背板公开入口。 |

官方文档没有给出Liquid Glass小模糊半径的公开数值，也没有给出NSVisualEffectView背景实时刷新的逐帧延迟保证。报告不推测这些数字。`CALayer.backgroundFilters`是否可在BalloonSpace现有独立透明窗口跨窗口取样、刷新和避开窗口自反馈，公开文档不足以确认，标为未验证。
