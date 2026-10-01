# macOS实时气球背景模糊技术调研

2026-10-01用户实屏反馈：系统材质路线能看到模糊，深/浅色模式分别带dark/light tint；切CALayer后模糊消失、完全透明，模糊量选项没有可见效果。当前原型不满足透明气球与可调模糊量的目标，暂不接入产品；不把当前CALayer配置的结果推广成所有公开配置均无效。动态背景、轮廓/孔洞和成本尚未确认。半径选项只接CALayer，系统材质/无模糊模式现已禁用该选项，radius-control-v4源码独立编译通过，未重新启动；已运行App包仍是v3，用户自行启动的实例不操作。用户原文见data/investigations/live-balloon-background-blur-2026-10-01/root-review-2026-10-01/user-visual-observation.json。

日期：2026-10-01。目标是评估未来是否能给每只气球提供可开关、可调模糊量的实时桌面背景模糊。本次只查公开Apple API与当前渲染架构，不改实现、不请求屏幕录制权限、不启动App、不编译。来源URL和支持的结论另存于同目录`sources.md`。

官方资料再次复核：六份Apple原始Markdown文档、URL、下载时间和SHA-256保存在[复核记录](official-recheck-2026-10-01/fetch.json)，处理脚本为[recheck_official_docs.py](recheck_official_docs.py)。资料证明背窗模糊与alpha遮罩能力，不证明本产品的实际开销、可调强度或跨窗口滤镜行为；本轮未进行原生原型或性能测量。

最新用户决定：排除「屏幕捕获后自行模糊」方案，不再将其作为后备实现；下文该路线只保留调研历史。NSVisualEffectView背窗效果加轮廓遮罩、CALayer.backgroundFilters加Gaussian blur两条路线列为低优先级原型，先完成与物理/性能算法独立的功能。决定原文见[user-decision-2026-10-01.json](user-decision-2026-10-01.json)，原型现已编译并完成三次有界原生运行：正常退出、路线切换及显式滤镜子图层结构成立；工具截图连无模糊对照也缺少已知背景，不能判定跨窗口效果。视觉和成本目标仍待确认，未接入产品。最新记录见[root-review-2026-10-01/README.md](root-review-2026-10-01/README.md)，上面的不启动/不编译描述仅记录最初调研阶段。

## 结论

公开API不止两条路线。AppKit的`NSVisualEffectView`可使用`.behindWindow`，官方定义为模糊当前窗口后面的内容，包含桌面上的其它窗口和App；该系统背板效果通过`maskImage`的alpha通道裁形，可作为气球轮廓范围的候选。它无需应用自行读取屏幕像素，因此不使用ScreenCaptureKit时无需申请屏幕录制授权。官方没有承诺BalloonSpace这种透明覆盖窗口上的每帧更新时间或跨所有窗口场景的具体延迟，实际桌面动态、多窗口和多显示器表现仍未验证。材质颜色由系统材质及系统设置决定，公开文档不保证保留背景的原始色彩。

`CALayer.backgroundFilters`是另一条公开API：可将Core Image滤镜施加于layer后方透过它显示的内容，支持Gaussian blur及修改半径。Apple文档示例是同一个superlayer中的重叠文字层，文字说明通常后方内容属于superlayer。它没有写明独立NSWindow的其他App桌面背板采样、刷新频率或透明浮窗行为，所以对本产品跨窗口实时模糊仍属未验证，不能据此断言可用或不可用。`CIGaussianBlur`公开radius参数，但要求调用方提供`CIImage`；它是滤镜而非桌面捕获API。`layerUsesCoreImageFilters`文档还说明直接给layer挂滤镜会要求AppKit将layer层级回到进程内渲染，这可能影响性能，需要实测。若此layer路线能实际处理背板，可能无需屏幕录制权限；当前公开文档不足以确认这点。

若经低成本隔离验证后上述系统层路线不能满足跨窗口动态刷新或可调半径，另一方案是捕获桌面图像后用自有Metal/图像管线做高斯模糊，再以逐球mask合成。SwiftUI公开`blur(radius:)`也允许指定半径，但它针对传入视图图像，不能自行取得覆盖窗口后方任意其它App像素。ScreenCaptureKit可以捕获显示器、App或窗口；官方要求屏幕录制授权。它增加持续帧捕获、过滤自身窗口、缓冲、纹理处理和模糊计算，真实性能成本需按球数、屏幕分辨率、更新频率、遮罩面积和设备测量。

macOS26的`NSGlassEffectView`是公开API，提供`style`、`cornerRadius`、`tintColor`和交互属性；SwiftUI也公开`glassEffect(_:in:)`、自定义`Shape`、合并容器等能力。检查到的公开配置没有模糊半径参数。Liquid Glass的`regular`/`clear`是系统样式，不等于可调半径。因此「Liquid Glass的小模糊半径」没有找到可公开引用的数值，也不应推测。AppKit `NSGlassEffectView`公开的`cornerRadius`是形状圆角，不是模糊半径。

现有旧裁决把`NSGlassEffectView`说成圆角矩形并将其排除；当前Apple公开API文档确认其圆角半径和样式属性，但本次研究的是用户要求的实时背景模糊，不据此推翻旧的渲染决策。旧裁决还指出当前Metal着色器没有桌面背板纹理；这与公开API边界一致。若未来选择系统效果，应优先验证NSVisualEffectView的maskImage背窗路线，而不是把Metal overlay当作可直接取WindowServer backdrop的接口。

## 路线比较

| 路线 | 是否看到其它窗口/App | 逐球轮廓 | 模糊量能否由公开参数调节 | 屏幕录制授权 | 主要成本与限制 |
|---|---|---|---|---|---|
| `NSVisualEffectView`加`.behindWindow` | 官方说明会模糊窗口后方内容，包括桌面其它窗口；属系统背板合成 | `maskImage` alpha可遮罩效果；每球动态轮廓需要维护遮罩图或验证其他公开mask方式 | 未发现半径属性；用户只能选语义材质和状态，效果由系统决定 | 公开API走系统背板，不需要应用捕获屏幕 | 小范围视图由系统管理；实际多球、多屏/动画更新成本及实时表现无公开性能数字；材料和外观可能受系统设置影响 |
| SwiftUI `glassEffect(_:in:)` / AppKit `NSGlassEffectView` | Liquid Glass是系统动态玻璃材质；独立桌面覆盖窗口的实时跨App刷新承诺未见于文档。`NSVisualEffectView.behindWindow`明确涵盖桌面/其它窗口 | `NSVisualEffectView.maskImage`按alpha遮罩效果区域，适合评估逐球轮廓 | 没有公开blur radius；`Glass.regular`/`clear`为样式选择。调mask/整体opacity或色层可能改变观感强度，但是否能稳定形成用户定义的“模糊量”及保色效果未验证 | 系统背板路线不要求ScreenCaptureKit | 多球独立窗口中共享/重复系统效果的成本未知；需低成本原生样例检查窗口遮挡、刷新、颜色和合成 |
| `CALayer.backgroundFilters`+`CIGaussianBlur` | Core Animation明确滤镜处理layer后方透过其显示的内容，常见来源是superlayer；官方例子仅覆盖同一层级内的文字 | 由各balloon layer遮罩范围；超出layer边界可由`masksToBounds`控制 | Core Image Gaussian blur的radius可调（像素单位） | 公开文档没有说明此API能否取得其它NSWindow/桌面内容；屏幕录制需求未验证 | `layerUsesCoreImageFilters`可能使layer层级回到应用内渲染；跨窗口帧率、隔离窗口和system compositor交互均未验证 |
| ScreenCaptureKit捕获+Metal模糊+逐球mask | 可选择显示器、App或窗口捕获，可配置过滤；能获得实际帧后自行合成 | 可以按物理帧更新自有逐球mask | 可以自有模糊shader定义连续半径参数 | **需要用户授予屏幕录制权限**，并在Info.plist说明用途 | 持续捕获帧、过滤自身窗口避免递归、样本缓冲/颜色空间和上传、GPU模糊以及同步；真实成本未知，需专门性能预算 |
| 仅对气球自己的Metal/SwiftUI内容模糊 | 否，输入是应用自身视图或纹理 | 可做 | 可调公开高斯模糊半径 | 不需要屏幕录制 | 无法实现用户所说的「桌面背景」模糊；会模糊球本身或App自有内容 |

## 实现边界与尚待验证问题

- `NSVisualEffectView`官方契约给出behind-window与in-window两种源：前者来自窗口之后，后者来自当前窗口内部。它提供系统背板能力，不是可供Metal读取的通用WindowServer纹理API。公开材料值定义的是语义用途，不是数值模糊半径。
- 将效果作为桌面透明覆盖窗口内容的一部分在API层面可行；文档没有写明独立非激活、多窗口、屏幕切换、Space切换、显示器缩放和高频移动下的帧率或延迟保证。该部分只能在将来实际测量，当前不做确定性承诺。
- 逐球mask应覆盖用户看到的气球外轮廓，孔洞和自交轮廓也要符合气球几何。`maskImage`公开说明使用alpha，但没有公开一个直接接收Metal texture或每帧动态Path的接口；若每帧重建图像，CPU/GPU搬运成本需测量。SwiftUI任意Shape及GlassEffectContainer可能简化形状表达，但从Metal姿态更新到SwiftUI每帧Path的成本未量化。
- `NSVisualEffectView`没有公开数值半径，但opacity/mask alpha与前景染色可以作为控制主观视觉强度的候选路径；它们是否控制“模糊量”而非仅混合强度、能否保色必须离屏/原生验证。`CALayer.backgroundFilters`直接提供radius参数，但能否跨BalloonSpace窗口取样未验证。若这些低成本系统路线都不足，再评估ScreenCaptureKit的权限及性能代价，不能预先把它说成唯一可调路径。
- 屏幕录制授权是否可接受尚未确认；本次未触发权限提示。未授权时系统NSVisualEffectView路线仍可提供系统定义的模糊，但没有半径控制。

## 建议的后续决策门

本阶段只做文档调研，不实现、不启动App、不申请屏幕录制权限。既有任务授权允许研究者依据API能力、实现成本、半径可调能力和保色效果自主判断是否值得做低成本隔离验证；难以低成本满足可调与保色时，留下报告即可，不实现。Liquid Glass小模糊半径没有公开可查的数值。实际桌面跨窗口实时性尚未测试。若后续尝试原型，先评估`NSVisualEffectView`背窗mask/alpha与`CALayer.backgroundFilters`的最小原生验证路径，再按证据决定是否探索ScreenCaptureKit。任何性能实测标注机器、系统、屏幕、分辨率、球数、更新频率及捕获配置。
