# Apple官方API资料

检索日期：2026-10-01。以下均为Apple Developer官方资料，支持范围严格限于页面所述内容。

| API/文档 | URL | 原始要点与支持范围 |
|---|---|---|
| `NSVisualEffectView` | https://developer.apple.com/documentation/AppKit/NSVisualEffectView?language=objc | behind-window使用窗口后面的内容，效果跨越桌面其它窗口/App；支持material、blendingMode和maskImage。官方提醒不要按呈现颜色挑材质。 |
| `NSVisualEffectView.maskImage` | https://developer.apple.com/documentation/appkit/nsvisualeffectview/maskimage?changes=__9&language=objc | 图像alpha通道遮罩视觉效果材质；不说明alpha控制模糊半径。 |
| `NSVisualEffectView.BlendingMode.behindWindow` | https://developer.apple.com/documentation/appkit/nsvisualeffectview/blendingmode-swift.enum/behindwindow | 定义为和窗口后方内容（例如桌面或其它窗口）融合并模糊；重叠效果视图时层级靠下者生效。 |
| `CALayer.backgroundFilters` | https://developer.apple.com/documentation/quartzcore/calayer/backgroundfilters | Core Image滤镜作用于透过layer显示的后方内容，通常该内容属于superlayer；支持动画。未描述跨NSWindow的其它App桌面背板。 |
| `CIGaussianBlur` | https://developer.apple.com/documentation/coreimage/cigaussianblur | 高斯模糊滤镜有半径参数，但必须有输入图像；不是桌面捕获API。 |
| SwiftUI `blur(radius:opaque:)` | https://developer.apple.com/documentation/swiftui/visualeffect/blur%28radius%3Aopaque%3A%29 | 对提供给SwiftUI视图的内容做模糊并可设半径；不提供别的App窗口像素。 |
| SwiftUI `Glass` | https://developer.apple.com/documentation/swiftui/glass | Liquid Glass公开样式为regular/clear等配置；页面未提供数值模糊半径。 |
| AppKit `NSGlassEffectView` | https://developer.apple.com/documentation/appkit/nsglasseffectview | 提供系统动态玻璃视图及style、tintColor、cornerRadius等属性；没有公开数值模糊半径。 |
| ScreenCaptureKit | https://developer.apple.com/documentation/ScreenCaptureKit?language=objc | 可以流式捕获屏幕内容，输出CMSampleBuffer，并要求事先请求用户的屏幕录制权限。 |
| Apple示例「Capturing screen content in macOS」 | https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos | 可选显示器/App/窗口并更新流；首次运行会请求Screen Recording权限。 |

## 本轮网页检索的原始摘要

- `NSVisualEffectView`：behind-window uses content behind the window; maskImage masks the material through alpha.
- `CALayer.backgroundFilters`：filters apply to content immediately behind the layer; typically this content belongs to the superlayer.
- ScreenCaptureKit：provides selectable screen streams and explicitly requests screen recording permission.

Apple没有公开NSVisualEffectView的用户设定数值半径，也没有承诺其在独立透明桌面气球窗口中的逐帧刷新、跨Space表现、保色精度或多球成本。上述未知不能由系统玻璃效果名称推导。
