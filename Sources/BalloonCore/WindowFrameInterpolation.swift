import Foundation

/// 窗口帧的逐帧插值（缺陷B，需求方2026-09-18 第10条）。
///
/// **为什么需要**：窗口表是`WindowTracker`按`captureHz`采样送来的（决策168，事件模式下由辅助功能
/// 事件驱动、轮询模式下按`captureHz`定时），而物理按`physicsHz`（默认60）推进。两者不同频时，
/// 同一份快照会被连续几个物理帧消费，**两次采样之间的窗口位移被当成一次搬运一口气施加**
/// （`SoftBalloon.resolveContact`的「新增穿透」在那一帧等于整段位移，决策172）。观感就是需求方说的
/// 「隔几帧才更新一次被挤压状态，两次之间物理照常算，变化大就瞬移」。节能第二批（决策192）的静止档
/// 还会把`captureHz`降到2 Hz，此时一份快照要吃30个物理帧，位移量再乘15倍。
///
/// **做法**：不改采样频率，只改**喂给物理的那一份**——记住上一物理帧真正喂进去的矩形（`presented`），
/// 每来一份新采样就开一段「从当前呈现位置走到新采样位置」的插值，时长取**真实采样间隔**
/// （由两份快照的`timestamp`差分得到，不是猜的）。随后每个物理帧按本帧的`dt`推进插值进度。
/// 于是物理每帧看到的窗口位移正好是真实的`dt`秒位移，与采样频率无关。
///
/// 稳态核对（这三档是`band_main --sweep/--grow`量的那三档的构造）：
/// - 采样60 Hz、物理60 Hz：每帧都来新采样，`dt/duration = 1`，进度一帧走满，呈现值**逐位等于**原始值，
///   与改前行为相同（不给既有的同频路径引入任何滞后）。
/// - 采样30 Hz、物理60 Hz：每份采样带两帧的位移，`dt/duration = 0.5`，每物理帧走半段＝一帧的真位移。
/// - 采样2 Hz、物理60 Hz：每份采样带30帧的位移，每物理帧走1/30段＝一帧的真位移。
///
/// **代价是至多一个采样间隔的滞后**（呈现值落在真实位置之后），这是把「一次跳完」换成「逐帧走完」
/// 必然的代价：位移总量不变，只是摊到了这一段时间里。滞后量与采样间隔同阶，60 Hz采样时约1帧、
/// 30 Hz采样时约2帧；2 Hz那一档由缺陷B(2)（窗口在动时不进静止档）保证不会出现在窗口移动期间。
///
/// **放在`BalloonCore`而不是`BalloonSpace`**：它是对`ObstacleSnapshot`的纯值变换，不碰AppKit、
/// 不碰线程，既能离屏单测，也能被`scripts/dev/band_main.swift`（amalgamate 整个`BalloonCore`）
/// 直接用来量改前改后。真正的接线在`AppDelegate`的物理线程侧（取`latestObstacles`的那一处）。
public struct WindowFrameInterpolator {
    /// 单段插值的时长上限，秒。采样间隔再长也不会让一段插值拖过这个时间——否则一次长时间断采
    /// （例如被冻结后恢复）会把窗口的「补位」摊成几秒钟的慢动作。0.5 s 正是静止档2 Hz的间隔，
    /// 也就是说这个上限在正常路径上从不生效，只兜异常。
    public var maxSegmentSeconds: Double = 0.5
    /// 短于这个值的采样间隔不插值：采样比物理还快时，插值既无收益又会凭空引入滞后。
    public var minSegmentSeconds: Double = 1.0 / 240.0

    /// 一段插值：从`from`走到`to`，进度`u ∈ [0,1]`，总时长`duration`秒。
    /// 进度用**本帧的`dt`累加**而不是「现在减去开始时刻」：后者在「每个物理帧都来一份新采样」
    /// （采样与物理同频）时会把进度永远钉在0，呈现值就永久停在上一份采样上（写这个类型时踩过一次）。
    private struct Segment {
        var from: BoardRect
        var to: BoardRect
        var progress: Double
        var duration: Double
    }

    private var segments: [Int: Segment] = [:]
    /// 上一物理帧真正喂给世界的矩形，用于衔接下一段插值及已在上一份采样出现的窗口的扫掠。
    /// `previousFrame`为空时，`windowContactRamp`用它识别首次出现的窗口。
    private var presented: [Int: BoardRect] = [:]
    /// 上一份**原始**快照的采样时间戳，用来判断「这一帧是不是来了新采样」并量真实采样间隔。
    private var lastRawTimestamp: Double?

    public init() {}

    /// 冻结／重开物理线程、换算比例变化之后调用：丢掉全部插值状态，下一份采样直接全额呈现。
    /// 与`WindowTracker.resetVelocityHistory()`同一个精神（决策184归2）——跨越一次不连续之后，
    /// 旧的呈现位置不再是合法的插值起点。
    public mutating func reset() {
        segments.removeAll()
        presented.removeAll()
        lastRawTimestamp = nil
    }

    /// Start from the latest visible rectangles after a manual pause. Motion in
    /// this already captured table happened while the world was held; the next
    /// different capture still contributes its actual displacement and velocity.
    public mutating func rebase(on raw: ObstacleSnapshot) {
        segments.removeAll()
        presented = Dictionary(raw.windows.map { ($0.id, $0.frame) }, uniquingKeysWith: { _, latest in latest })
        lastRawTimestamp = raw.timestamp
    }

    /// 还在补位中的窗口个数（诊断与测试用）。
    public var interpolatingWindowCount: Int {
        segments.values.filter { $0.duration > 0 && $0.progress < 1 }.count
    }

    /// 推进一个物理帧，返回这一帧要喂给`PhysicsWorld.step`的障碍物快照。
    ///
    /// - Parameters:
    ///   - raw: `WindowTracker`送来的**原始**快照（同一份可能被连续多帧传进来）。
    ///   - dt: 这一个物理帧的时长，秒。
    public mutating func step(raw: ObstacleSnapshot, dt: Double) -> ObstacleSnapshot {
        let startsContinuity = lastRawTimestamp == nil
        let hasFreshSample = lastRawTimestamp != raw.timestamp
        if hasFreshSample {
            let interval = lastRawTimestamp.map { raw.timestamp - $0 } ?? 0
            lastRawTimestamp = raw.timestamp
            let duration = Swift.min(Swift.max(interval, 0), maxSegmentSeconds)
            var next: [Int: Segment] = [:]
            next.reserveCapacity(raw.windows.count)
            for w in raw.windows {
                // Tracker可能在两个物理帧之间看到窗口先消失再重现。
                // previousFrame为空时直接呈现当前矩形，旧的presented不再是插值起点。
                if w.previousFrame != nil, duration >= minSegmentSeconds,
                   let from = presented[w.id], from != w.frame {
                    next[w.id] = Segment(from: from, to: w.frame, progress: 0, duration: duration)
                } else {
                    next[w.id] = Segment(from: w.frame, to: w.frame, progress: 1, duration: 0)
                }
            }
            segments = next
        }

        var windows: [WindowObstacle] = []
        windows.reserveCapacity(raw.windows.count)
        var nextPresented: [Int: BoardRect] = [:]
        nextPresented.reserveCapacity(raw.windows.count)
        for w in raw.windows {
            var frame = w.frame
            if var segment = segments[w.id], segment.duration > 0 {
                var next = segment.progress + Swift.max(dt, 0) / segment.duration
                // 收尾要**吸附**到1。`duration`是两个时间戳相减出来的，与`dt`即使在数学上相等，
                // 浮点上也可能差一个ulp（采样与物理同频时实测`dt/duration = 0.9999999999999998`）。
                // 不吸附的话呈现值会停在`lerp(from, to, 0.999…)`＝比采样值差一个ulp的位置上，
                // 同频路径就不再逐位等于原值——`WindowFrameInterpolationTests
                // .testSameRateSamplingIsBitIdentical`钉的正是这一条。
                if next >= 1 - 1e-9 { next = 1 }
                segment.progress = Swift.min(1, next)
                segments[w.id] = segment
                frame = WindowFrameInterpolator.lerp(segment.from, segment.to, segment.progress)
            }
            var out = w
            out.frame = frame
            // Reset installs an outline, not a sweep from the tracker’s prior
            // coordinate space or from motion while this World was not advancing.
            out.previousFrame = w.previousFrame.map { startsContinuity ? frame : (presented[w.id] ?? $0) }
            // Keep measured motion through the last advancing physics frame.
            // Holding a finished sample does not continue that motion: friction
            // and contact on the held outline must see a stationary surface.
            if startsContinuity || (!hasFreshSample && presented[w.id] == frame) {
                out.velocity = .zero
            }
            windows.append(out)
            nextPresented[w.id] = frame
        }
        presented = nextPresented
        return ObstacleSnapshot(timestamp: raw.timestamp, displays: raw.displays, windows: windows,
                                removedWindowIDs: raw.removedWindowIDs,
                                windowLifecycleEvents: raw.windowLifecycleEvents)
    }

    /// 这一份原始快照里有没有窗口在动（缺陷B(2)：静止判据必须看**插值前**的真实速度）。
    public static func anyWindowMoving(_ windows: [WindowObstacle], velocityEpsilon: Double = 1e-4) -> Bool {
        windows.contains { $0.velocity.length > velocityEpsilon }
    }

    static func lerp(_ a: BoardRect, _ b: BoardRect, _ t: Double) -> BoardRect {
        if t <= 0 { return a }
        if t >= 1 { return b }
        return BoardRect(x: a.x + (b.x - a.x) * t,
                         y: a.y + (b.y - a.y) * t,
                         width: a.width + (b.width - a.width) * t,
                         height: a.height + (b.height - a.height) * t)
    }
}
