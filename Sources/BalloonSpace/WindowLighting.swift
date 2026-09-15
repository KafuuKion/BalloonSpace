import AppKit
import BalloonCore
import ScreenCaptureKit

/// 「窗口参与光照计算」（需求4.2.3.3的可选高级功能）：低分辨率捕捉屏幕，算出各窗口矩形的平均颜色，
/// 把窗口当作面光源交给渲染器。
///
/// 用ScreenCaptureKit（macOS 14起的正式接口；`CGWindowListCreateImage`已废弃且无权限时静默返回空图）。
/// 采样频率低（默认2 Hz）：窗口配色变化慢，抓屏是这个功能里最贵的一步。
/// 没有屏幕录制权限时`SCShareableContent`会抛错，这里只记一次日志并让功能静默失效，不影响其余部分。
final class WindowLightSampler {
    /// 采样周期，秒。默认5 Hz：窗口配色变化慢，需求3.4的调研结论也建议5到15 Hz采色而不是跟着物理循环。
    var interval: TimeInterval = 0.2
    /// 捕捉的宽度（像素）：只要平均颜色，64像素宽足够，开销可以忽略。
    var captureWidth = 96

    /// 最近一次采样结果：窗口ID到平均颜色。
    private(set) var colors: [Int: SIMD3<Float>] = [:]
    private var lastSample: TimeInterval = 0
    private var sampling = false
    private var loggedFailure = false
    private let lock = NSLock()

    /// 由渲染循环调用；到点才真正抓屏，其余时候直接返回上次结果。
    func sampleIfNeeded(displayID: CGDirectDisplayID, windows: [WindowObstacle], toPoints: @escaping (BoardRect) -> NSRect) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastSample >= interval, !sampling else { return }
        lastSample = now
        sampling = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.sampling = false }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else { return }
                // 排除自己的覆盖窗口，否则采到的是气球自己的颜色
                let ownPID = ProcessInfo.processInfo.processIdentifier
                let excluded = content.windows.filter { $0.owningApplication?.processID == ownPID }
                let filter = SCContentFilter(display: display, excludingWindows: excluded)
                let config = SCStreamConfiguration()
                let scale = Double(self.captureWidth) / Double(display.width)
                config.width = self.captureWidth
                config.height = max(Int(Double(display.height) * scale), 1)
                config.showsCursor = false
                config.capturesAudio = false
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                self.updateColors(from: image, display: display, windows: windows, toPoints: toPoints)
            } catch {
                if !self.loggedFailure {
                    self.loggedFailure = true
                    NSLog("BalloonSpace: 窗口光照采样失败（可能缺少屏幕录制权限）：%@", String(describing: error))
                }
            }
        }
    }

    private func updateColors(from image: CGImage, display: SCDisplay, windows: [WindowObstacle],
                              toPoints: (BoardRect) -> NSRect) {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return }
        let width = image.width, height = image.height
        let stride = image.bytesPerRow
        let components = image.bitsPerPixel / 8
        guard components >= 3 else { return }
        // 屏幕点坐标到捕捉图像像素：图像左上为原点、y向下
        let displayFrame = CGRect(x: CGFloat(display.frame.origin.x), y: CGFloat(display.frame.origin.y),
                                  width: CGFloat(display.width), height: CGFloat(display.height))
        var next: [Int: SIMD3<Float>] = [:]
        for w in windows {
            let rect = toPoints(w.frame)
            // AppKit全局坐标（左下原点）换成显示器内的左上原点坐标
            let localX = rect.minX - displayFrame.minX
            let localTop = displayFrame.maxY - rect.maxY
            let sx = Double(width) / Double(display.width)
            let sy = Double(height) / Double(display.height)
            let x0 = max(Int(Double(localX) * sx), 0), x1 = min(Int(Double(localX + rect.width) * sx), width)
            let y0 = max(Int(Double(localTop) * sy), 0), y1 = min(Int(Double(localTop + rect.height) * sy), height)
            guard x1 > x0, y1 > y0 else { continue }
            var r = 0.0, g = 0.0, b = 0.0, n = 0.0
            var y = y0
            while y < y1 {
                var x = x0
                let row = y * stride
                while x < x1 {
                    let i = row + x * components
                    // BGRA
                    b += Double(bytes[i]); g += Double(bytes[i + 1]); r += Double(bytes[i + 2])
                    n += 1
                    x += 1
                }
                y += 1
            }
            guard n > 0 else { continue }
            next[w.id] = SIMD3(Float(r / n / 255.0), Float(g / n / 255.0), Float(b / n / 255.0))
        }
        lock.lock()
        colors = next
        lock.unlock()
    }

    /// 窗口作为光源交给渲染器：位置取窗口中心，半径取短边的一半，强度按面积略微衰减（大窗口不至于压过气球）。
    func lights(for windows: [WindowObstacle], intensity: Double)
        -> [(position: Vector2, radius: Double, intensity: Double, color: SIMD3<Float>)] {
        lock.lock()
        let table = colors
        lock.unlock()
        guard !table.isEmpty else { return [] }
        return windows.compactMap { w in
            guard let color = table[w.id] else { return nil }
            let radius = min(w.frame.width, w.frame.height) * 0.5
            guard radius > 0 else { return nil }
            return (w.frame.center, radius, intensity, color)
        }
    }
}

/// 「窗口光照」（需求4.2.3.3的另一项可选高级功能）：气球的颜色透射到窗口边缘。
///
/// 调研结论：可实现，且不需要额外的窗口。应用本来就有三张点击穿透的覆盖表面，
/// 前方表面在窗口之上，把辉光画在那里即可；窗口矩形由`WindowTracker`已经提供，不需要再次抓屏。
enum WindowEdgeLighting {
    /// 生成要画的辉光四边形：沿着窗口离气球最近的那条边，长度按气球宽度，颜色取气球颜色。
    /// 返回的每一项是(起点, 终点, 半宽, 颜色与不透明度)，交给渲染器的线段绘制路径。
    static func glows(balloons: [BalloonSnapshot], windows: [WindowObstacle], reach: Double)
        -> [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] {
        var out: [(Vector2, Vector2, Double, SIMD4<Float>)] = []
        for w in windows {
            for balloon in balloons {
                let c = Vector2(x: Double(balloon.centroid.x), y: Double(balloon.centroid.y))
                // 最近的边：把质心夹到窗口矩形上，看落在哪条边
                let clampedX = min(max(c.x, w.frame.minX), w.frame.maxX)
                let clampedY = min(max(c.y, w.frame.minY), w.frame.maxY)
                let distance = Vector2(x: clampedX, y: clampedY).distance(to: c)
                guard distance < reach, distance > 1e-6 else { continue }
                let fade = 1.0 - distance / reach
                let radius = Double(BalloonRenderer.equivalentRadius(balloon))
                // 沿最近边铺一段，长度约为气球直径
                let dx = min(abs(c.x - w.frame.minX), abs(c.x - w.frame.maxX))
                let dy = min(abs(c.y - w.frame.minY), abs(c.y - w.frame.maxY))
                let vertical = c.x < w.frame.minX || c.x > w.frame.maxX || dx < dy
                let a: Vector2, b: Vector2
                if vertical {
                    let x = c.x < w.frame.center.x ? w.frame.minX : w.frame.maxX
                    a = Vector2(x: x, y: max(clampedY - radius, w.frame.minY))
                    b = Vector2(x: x, y: min(clampedY + radius, w.frame.maxY))
                } else {
                    let y = c.y < w.frame.center.y ? w.frame.minY : w.frame.maxY
                    a = Vector2(x: max(clampedX - radius, w.frame.minX), y: y)
                    b = Vector2(x: min(clampedX + radius, w.frame.maxX), y: y)
                }
                guard a.distance(to: b) > 1e-4 else { continue }
                let alpha = Float(0.35 * fade * fade)
                out.append((a, b, max(radius * 0.35, 0.004),
                            SIMD4(Float(balloon.color.red), Float(balloon.color.green), Float(balloon.color.blue), alpha)))
            }
        }
        return out
    }
}
