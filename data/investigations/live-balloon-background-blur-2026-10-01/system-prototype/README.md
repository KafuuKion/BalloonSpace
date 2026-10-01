# 实时背景模糊系统原型

2026-10-01用户实屏反馈：系统材质路线能看到模糊，深/浅色模式分别带dark/light tint；切CALayer后模糊消失、完全透明，模糊量选项没有可见效果。当前原型不满足透明气球与可调模糊量的目标，暂不接入产品；不把当前CALayer配置的结果推广成所有公开配置均无效。动态背景、轮廓/孔洞和成本尚未确认。半径选项只接CALayer，系统材质/无模糊模式现已禁用该选项，radius-control-v4源码独立编译通过，未重新启动；已运行App包仍是v3，用户自行启动的实例不操作。用户原文见data/investigations/live-balloon-background-blur-2026-10-01/root-review-2026-10-01/user-visual-observation.json。

日期：2026-10-01。此目录是隔离的AppKit原型，不属于BalloonSpace产品代码。它不导入产品模块、不连接设置或World、不改用户数据、不请求权限，也不包含屏幕捕获或自行模糊屏幕图像的路线。原型已做三次有界原生运行，全部正常退出。最新filter-layer-v3在显示后再次确认滤镜层有父层且属于覆盖视图根层；路线切换已观察。跨窗口视觉效果仍未确认，汇总见[Root复核](../root-review-2026-10-01/README.md)。

## 原型内容

`LiveBackgroundBlurPrototype.swift`创建同一进程的两个窗口：一个持续移动高饱和颜色圆形和网格的背景窗口，以及一个透明覆盖窗口。覆盖窗口有气球形状的模糊区域和中央透明孔洞，提供三种路线：无模糊对照、`NSVisualEffectView`的`.behindWindow`加`maskImage`、`CALayer.backgroundFilters`加`CIGaussianBlur`。`NSVisualEffectView`遮罩现在用主体和孔洞子路径组成的even-odd填充，并以copy合成模式显式清空位图背景；修复前源码副本保留为`LiveBackgroundBlurPrototype.pre-fix-2026-10-01.swift`。滤镜由覆盖视图根layer的显式子layer承载，公开父层关系、frame与所选半径写入启动和延迟布局事件。滤镜路线可选0、小（6px）、中（18px）；这些是用于比较的原型参数，并非产品建议值。系统材质路线没有公开数值半径，不显示或暗示存在半径控制。关闭任一窗口会关闭本原型的全部窗口；菜单提供正常退出，默认300秒自动退出，显式参数限制在1到300秒。

## 构建与运行

当前可双击App包仍是已运行的v3。最新radius-control-v4仅编译到忽略目录下独立二进制，不覆盖用户可能正在运行的App包。需要更新包时先退出该原型，使用新的COMPILE_LABEL；构建入口会拒绝覆盖已有日志/记录，也会拒绝替换仍在运行的原型。未重新启动的UI禁用修正不能记成原生验证。

由Root审阅源码后串行安排本机上屏。编译只处理此单文件，结果包在忽略的`.build-system-blur-prototype/LiveBackgroundBlurPrototype.app`，bundle ID为`dev.kion.balloonspace.blur-prototype`。filter-layer-v3源码SHA、编译退出码和产物路径记录在`compile-result-filter-layer-v3.json`，日志在`compile-filter-layer-v3.log`；layout-v2及更早记录均保留。

```sh
COMPILE_LABEL=radius-control-v4-bundle sh data/investigations/live-balloon-background-blur-2026-10-01/system-prototype/compile.sh
```

2026-10-01按Root要求修复孔洞mask、增加事件记录与布局诊断后，Swift单文件编译通过。v2布局日志显示控件frame有效，但旧filterHost独立view layer的`superlayer`为false；它不能证明该次配置具备有效的跨窗口滤镜承载层。filter-layer-v3改用挂在BalloonOverlayView根layer上的子layer，并在窗口显示1秒后再次记录其公开父层关系。该改动只解决试验配置的层级条件，不证明滤镜可跨窗口取样，也不推断所有系统平台都不支持。此前首轮失败和修复前成功记录仍保留在`compile-attempt-1.log`与`compile-attempt-2.log`。当前编译只确认Swift/SDK接口可编译，不表示运行效果或模糊路线已验证。编译命令和忽略目录内的产物均与产品构建隔离。

Root确认上屏时，可使用有界runner启动独立App：

```sh
python3 data/investigations/live-balloon-background-blur-2026-10-01/system-prototype/run_probe.py --timeout-seconds 300
```

runner不注入交互、不截图，最多运行300秒，并给App设置更短的自动退出时间。App只在`data/investigations/live-balloon-background-blur-2026-10-01/system-prototype/native-runs/`下接受`--evidence-dir`，记录`started`、`startup_layout`、实际发生的`route_changed`与`radius_changed`、以及`termination`事件。没有人工切换的事件不会生成；未运行时不产生运行记录。App直接启动时默认300秒自动退出。

## 已有原生观察

v1运行记录位于`native-runs/run-20261001T074221Z-21914/`：由Root使用Cua在两个窗口间切换无模糊、`CALayer backgroundFilters`及18px，并从Quit菜单正常退出；runner和事件文件分别记录两次路线变化、一次半径变化、一次正常退出。Root反馈透明overlay的Cua截图显示白底且没有自有背景窗口的彩色内容；该截图不能代表桌面合成，不能据此判定模糊失败。Accessibility能选到控件，但截图中没有控件像素，且popup曾显示在左上角。v2运行记录位于`native-runs/run-20261001T075358Z-40944/`：背景/覆盖窗口可见，picker与help frame有效；`filter_host_layer_has_superlayer=false`，所以该次运行不能作为有效跨窗口滤镜试验。filter-layer-v3运行记录位于`native-runs/run-20261001T080721Z-62501/`：60秒runner启动，真实Cua切换背景滤镜模式并从Quit退出；显示1秒后`filter_layer_has_superlayer=true`及`filter_layer_parent_is_overlay_root=true`，frame为760×520。结构条件成立，但截图仍不显示已知背景，跨窗口视觉结果依然不能判定。三轮汇总及源码SHA复核见[处理脚本](../root-review-2026-10-01/review_native_runs.py)和[复核结果](../root-review-2026-10-01/native-review.json)。

## 上屏观察判据

以下是原型观察条件，不是已通过结论，也不包含性能测量。

- 无模糊对照：气球轮廓和中央孔洞均保持透明，孔内及轮廓外的背景网格与移动色块清晰可见。
- `NSVisualEffectView`路线：效果应跟随背景窗口中移动的色块，限制在气球轮廓内且孔洞保持透明；若只显示静止内容、显示在轮廓外或孔洞被模糊覆盖，此路线本次原型判失败。记录颜色是否仍容易辨认。系统没有公开数值半径，所以只观察系统效果，不以数值强度可调作为此路线的通过条件。
- `CALayer.backgroundFilters`路线：滤镜应取到并持续更新另一个窗口的背景，限于气球轮廓并保留孔洞。0px应与无模糊对照近似；6px、18px应对移动网格产生可见的递增模糊。若当前公开配置只作用于当前窗口内容、跨窗口无图像、内容不更新、遮罩不正确，或不同半径没有可辨差别，只说明这次最小原型配置未产生目标效果，不推断所有平台都不支持。
- 保色只作人工观感观察：并排切换无模糊与两条模糊路线，记录红、绿、蓝、黄区域的辨认情况及系统材质覆盖感。此检查不提供像素精度、色差值或颜色保留率结论。
- 原型只有在真实跨窗口动态背景、轮廓边缘和孔洞均符合对应路线的判据时，才说明该路线在这个最小样例中可观察到目标行为。它不代表产品功能通过，不证明多球效果、动画姿态更新成本、跨Space/多显示器行为或可接受性能。

## 公开API依据

- [NSVisualEffectView](https://developer.apple.com/documentation/appkit/nsvisualeffectview)：公开系统视觉效果视图与材质配置。
- [NSVisualEffectView.maskImage](https://developer.apple.com/documentation/appkit/nsvisualeffectview/maskimage)：遮罩图像的alpha通道决定材质显示范围。
- [NSVisualEffectView.BlendingMode.behindWindow](https://developer.apple.com/documentation/appkit/nsvisualeffectview/blendingmode-swift.enum/behindwindow)：behind-window效果使用窗口后方内容。
- [CALayer.backgroundFilters](https://developer.apple.com/documentation/quartzcore/calayer/backgroundfilters)：公开背景滤镜属性；文档未保证独立窗口能取样其它App或桌面背景。
- [CIFilter.gaussianBlur()](https://developer.apple.com/documentation/coreimage/cifilter-swift.class/gaussianblur%28%29)：公开高斯模糊滤镜构造入口及半径配置示例，输入仍需有`CIImage`来源。
- [NSView.layerUsesCoreImageFilters](https://developer.apple.com/documentation/appkit/nsview/layerusescoreimagefilters)：说明AppKit视图使用Core Image layer滤镜的公开设置及渲染注意事项。

本原型不使用CGS、SkyLight、KVC隐藏参数、ScreenCaptureKit或任何授权提示，也不采集或统计帧率、耗时、GPU/CPU、内存或性能数据。
