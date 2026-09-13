# macOS 26 API 调查证据索引

- 采集日期：2026-09-13
- 用途：支撑 `~/Documents/Dev/BalloonBoard/docs/macos26-feasibility.md` 的技术判断，并区分 Apple 明文事实、方案推论和待实测事项。

## Apple 官方资料

### 窗口信息

1. [CGWindowListCopyWindowInfo](https://developer.apple.com/documentation/coregraphics/cgwindowlistcopywindowinfo(_:_:))
   - 返回当前用户会话中所选窗口的信息字典。
   - 可获得窗口边界、窗口 ID 和 Window Server 管理信息。
   - Apple 明确写明：生成系统窗口字典是相对昂贵的操作，应做性能分析并调整使用方式。

2. [kCGWindowBounds](https://developer.apple.com/documentation/coregraphics/kcgwindowbounds)
   - 窗口矩形位于屏幕坐标系。
   - 原点在主显示器左上角。

3. [CGWindowListCreateDescriptionFromArray](https://developer.apple.com/documentation/coregraphics/cgwindowlistcreatedescriptionfromarray(_:))
   - 可针对一组已知窗口 ID 获取信息。
   - 已关闭的窗口 ID 会被忽略，返回数量不保证与输入一致。

4. [SCWindow.frame](https://developer.apple.com/documentation/screencapturekit/scwindow/frame)
   - ScreenCaptureKit 的 `SCWindow` 也暴露显示器内的窗口矩形。
   - 该类型属于屏幕捕获框架，不是无权限高频窗口追踪的首选依据。

### 窗口层级与排序

5. [CGWindowLevelKey](https://developer.apple.com/documentation/coregraphics/cgwindowlevelkey)
   - Apple 定义了 `desktopWindow`、`desktopIconWindow`、`normalWindow`、`floatingWindow` 等标准层级键。

6. [NSWindow.order(_:relativeTo:)](https://developer.apple.com/documentation/appkit/nswindow/order(_:relativeto:))
   - 可把一个窗口放在指定窗口编号的正前或正后。
   - 传入 0 时是在本窗口所属层级内放到全部窗口前方或后方。

### 权限与隐私提示

7. [允许辅助功能 App 访问 Mac](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac)
   - 当前页面明确适用于 macOS Tahoe 26。
   - 第三方 App 请求通过辅助功能访问和控制 Mac 时会收到提示，用户必须在「隐私与安全性」中授权。

8. [CGPreflightScreenCaptureAccess](https://developer.apple.com/documentation/coregraphics/cgpreflightscreencaptureaccess())
   - Apple 为屏幕捕获权限提供独立预检 API。
   - 文档本身只给出函数签名，不能据此证明所有窗口元数据调用在未来版本永远无提示。

9. [“Your screen is being observed” message on Mac lock screen](https://support.apple.com/en-us/120315)
   - Apple 说明正在共享、镜像或录制屏幕时，锁屏界面可能显示屏幕正被观察的隐私提醒。

### ScreenCaptureKit

10. [Take ScreenCaptureKit to the next level](https://developer.apple.com/videos/play/wwdc2022/10155/)
    - Apple 将 ScreenCaptureKit 描述为高性能屏幕捕获框架。
    - 捕获缓冲区由 GPU 内存支持，缩放、颜色空间和像素格式转换可硬件加速。
    - 可通过 `minimumFrameInterval` 控制目标捕获帧率。
    - 队列深度增加会提高内存占用，并可能产生延迟权衡。
    - Apple 示例证明捕获可达到 60fps 或更高，但这证明的是像素捕获能力，不证明无录屏权限的窗口元数据能以低成本逐帧刷新。

## 本地资产证据

检查文件：

- `~/Documents/Dev/BalloonBoard/balloon-assets/manifest.json`
- `~/Documents/Dev/BalloonBoard/balloon-assets/round-rose-front.svg`
- `~/Documents/Dev/BalloonBoard/balloon-assets/bunny-rose-front.svg`
- `~/Documents/Dev/BalloonBoard/balloon-assets/donut-rose-front.svg`
- `~/Documents/Dev/BalloonBoard/balloon-assets/treble-rose-front.svg`

观察结果：

- manifest 修订号为 1.6.4，列出 7 种形状和 3 种颜色。
- round 和 bunny 主体为单闭合路径，另有高光、暗边、结口等图元。
- donut 主体为带一个内孔的复合路径，使用 `fill-rule="evenodd"`。
- treble 主体包含内孔，并使用 clipPath 约束内部装饰。
- 渐变和装饰目前绑定 SVG 坐标；若主体实时形变，需转换为 UV、语义锚点或随网格变形的数据，不能只改主体 path。

## 事实与推论边界

### Apple 明文事实

- 公共窗口列表 API 能返回窗口矩形。
- Apple 警告全量系统窗口字典生成相对昂贵。
- macOS 26 对辅助功能访问要求用户授权。
- Apple 提供桌面、桌面图标和普通窗口等层级键。
- ScreenCaptureKit 是实际像素捕获框架，并允许配置捕获帧率。

### 方案推论

- 只读取 Core Graphics 窗口元数据、不启动像素捕获流，按 API 分工不属于正在录制屏幕；预计不会触发录屏中的持续指示器。
- 双渲染表面可在视觉上实现气球从普通窗口层退到桌面层。
- 窗口事件加低频全量校准，预计比 60Hz 全量查询更省资源。

这些推论必须通过 macOS 26 目标小版本原型验证，不能把它们写成 Apple 的兼容性保证。

### 尚未验证

- macOS 26 各小版本中，窗口元数据查询是否始终不触发任何隐私 UI。
- 辅助功能移动和缩放通知在不同应用中的实际频率和延迟。
- Stage Manager、原生全屏和 Space 过渡时的窗口层级稳定性。
- 目标最低机型上，不同气球数量、网格密度和查询频率的能耗与帧时间。
