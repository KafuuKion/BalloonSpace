import Foundation

// Phase 3 P3-M pure math, retreat side (design docs/handoff/v2-world-phase3-design-2026-09-23.md H.2 and H.3).
// A pure function of committed per-frame readings: the solver never decides a retreat, the World applies the emitted
// layer events at the start of the next frame, atomically with that frame. Not wired into World (P3-H).
// Triggers, dwell times, decays and return criteria follow 1.x RetreatStateMachine and the PhysicsWorld glue
// (applyCrowdingRetreat, endFrame, retreatLayer, setRetreatDisabled); the declared 2.x differences are the free span
// release being on by default, the cover reason reading only the coverage (design H.2 table, HD6), and no speed limit,
// drift, frame displacement clamp or contact transport cap.

public enum P3RetreatLayer: String, Sendable, Equatable {
    case behind
    case normal
    case front
}

public enum P3RetreatReason: String, Sendable, Equatable {
    case squeeze
    case crush
    case cover
    case crowd
    case spawnedBehind
    case manualOnce
}

public enum P3RetreatContactSource: Sendable, Equatable {
    case window(Int)
    case balloon
    case wall
}

/// One admitted pair's contact force on the ball at x1, summed per object.
public struct P3RetreatContact: Sendable {
    public var source: P3RetreatContactSource
    public var force: Vec2

    public init(source: P3RetreatContactSource, force: Vec2) {
        self.source = source
        self.force = force
    }
}

/// Axis-aligned rectangle with the 1.x BoardRect arithmetic (maxX = x + width, expanded = inset by -amount).
public struct P3RetreatRect: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }

    public func expanded(by amount: Double) -> P3RetreatRect {
        let dx = -amount, dy = -amount
        return P3RetreatRect(x: x + dx, y: y + dy, width: width - 2 * dx, height: height - 2 * dy)
    }

    public static func bounding(_ points: [Vec2]) -> P3RetreatRect {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return P3RetreatRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

public struct P3RetreatWindow: Sendable {
    public var id: Int
    public var frame: P3RetreatRect
    /// The window blocks the normal (window) layer.
    public var blocksNormalLayer: Bool

    public init(id: Int, frame: P3RetreatRect, blocksNormalLayer: Bool = true) {
        self.id = id
        self.frame = frame
        self.blocksNormalLayer = blocksNormalLayer
    }
}

/// Committed readings of one ball at the end of one frame (H.2 readings).
public struct P3RetreatReadings: Sendable {
    public var layer: P3RetreatLayer
    public var isPinned = false
    public var isRemoving = false
    public var retreatDisabled = false
    /// Grabbed or moved by the user (retreats to the front when both directions are enabled).
    public var isHeld = false
    public var contacts: [P3RetreatContact] = []
    /// Committed boundary positions (projected width w_n, bounding box).
    public var boundary: [Vec2]
    /// Free reference form at the current fill, posed in the world frame (free width w_free).
    public var freeShape: [Vec2]
    /// delta_A = 1 - A / A_std (1.x standardAreaDeficit).
    public var areaDeficit = 0.0
    /// Largest single-window coverage of the bounding box and that window (deferred windows in 2.x).
    public var coverage = 0.0
    public var coveringWindowID: Int?
    public var crowded = false
    public var windows: [P3RetreatWindow] = []

    public init(layer: P3RetreatLayer, boundary: [Vec2], freeShape: [Vec2]) {
        self.layer = layer
        self.boundary = boundary
        self.freeShape = freeShape
    }
}

/// Slider mapping of 1.x PhysicsSettings (squeezeThreshold, balloonSqueezeThreshold, areaDeficitThreshold,
/// behindRetreatChance) plus the 2.x free span defaults.
public struct P3RetreatSettings: Sendable {
    public var squeezeThreshold: Double
    public var balloonSqueezeThreshold: Double
    public var areaDeficitThreshold: Double
    public var coverageThreshold: Double
    public var coverageHysteresis: Double
    public var frontEnabled: Bool
    public var behindEnabled: Bool
    public var behindChance: Double
    public var freeSpanFactor = 1.0
    public var freeSpanMinVerticalOverlap = 0.5
    public var contactForceThreshold = 1e-4 // N

    public init(maxSqueezeSlider: Double = 50, maxBalloonSqueezeSlider: Double = 80, maxAreaDeficitSlider: Double = 45,
                coverageThreshold: Double = 0.9, coverageHysteresis: Double = 0.15, frontEnabled: Bool = true,
                behindEnabled: Bool = true, behindProbability: Double = 90) {
        func threshold(_ slider: Double) -> Double { slider >= 100 ? Double.infinity : max(0.0, slider) / 100.0 }
        squeezeThreshold = threshold(maxSqueezeSlider)
        balloonSqueezeThreshold = threshold(maxBalloonSqueezeSlider)
        areaDeficitThreshold = threshold(maxAreaDeficitSlider)
        self.coverageThreshold = coverageThreshold
        self.coverageHysteresis = coverageHysteresis
        self.frontEnabled = frontEnabled
        self.behindEnabled = behindEnabled
        if !behindEnabled && !frontEnabled {
            behindChance = 0
        } else if behindEnabled && !frontEnabled {
            behindChance = 1
        } else if !behindEnabled && frontEnabled {
            behindChance = 0
        } else {
            behindChance = min(max(behindProbability, 0), 100) / 100.0
        }
    }

    public var canRetreat: Bool { frontEnabled || behindEnabled }
}

public enum P3RetreatTiming {
    public static let squeezeDelay = 0.16 // s, Q12
    public static let crushDelay = 3.0 // s, decision 169
    public static let crowdDelay = 0.6 // s, cover and crowd
    public static let minimumDwell = 0.35 // s, squeeze, crush and cover returns
    public static let squeezeDecayRate = 2.0
    public static let crowdDecayRate = 3.0
    public static let crushSchmittFraction = 0.8
    public static let squeezeReleaseMaxOverlap = 0.30
    public static let crushReleaseMaxOverlap = 0.25
    public static let safetyMargin = 0.018 // m
    public static let opposedNormalDot = -0.55
}

/// SplitMix64, the 1.x RandomSource algorithm, as committed controller state.
public struct P3RetreatRandom: Sendable, Equatable {
    public private(set) var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func nextUnitDouble() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }
}

/// Committed timers and cause of one ball.
public struct P3RetreatState: Sendable, Equatable {
    public var compressionDuration = 0.0
    public var compressionBlockers: [Int] = []
    public var reason: P3RetreatReason?
    public var blockers: [Int] = []
    public var crowdDuration = 0.0
    public var retreatedDuration = 0.0
    public var lastSqueeze = 0.0

    public init() {}

    public var isRetreated: Bool { reason != nil }
}

/// World commands that touch the controller state (applied between the frame-end and frame-start parts, as in 1.x).
/// Each carries the layer the World command sets.
public enum P3RetreatCommand: Sendable, Equatable {
    /// pin, unpin, setLayer(sticky: true): explicit placement clears every cause.
    case reset(layer: P3RetreatLayer)
    /// The ball was placed behind at spawn or restore.
    case registerSpawnedBehind(layer: P3RetreatLayer)
    /// setLayer(sticky: false): moved once, returns like a retreat. A move to the normal layer registers nothing and
    /// only resets (1.x PhysicsWorld setLayer registers manualOnce only when `layer != .normal`).
    case registerManualOnce(layer: P3RetreatLayer)
    /// setRetreatDisabled(true) arrived this frame.
    case disable
}

public enum P3RetreatEvent: Sendable, Equatable {
    case retreat(layer: P3RetreatLayer, reason: P3RetreatReason, blockers: [Int])
    case returnToNormal(reason: P3RetreatReason)
    case disabledReturn
}

public struct P3RetreatStepResult: Sendable {
    public var state: P3RetreatState
    public var random: P3RetreatRandom
    public var layer: P3RetreatLayer
    public var events: [P3RetreatEvent]
}

public enum P3RetreatController {
    /// One frame on the committed readings of the previous frame. Order, as in 1.x on the same state: frame-end part
    /// (dwell tick, squeeze observation or return criteria), then commands, then frame-start part (crowd, cover and
    /// crush triggers).
    public static func step(state input: P3RetreatState, random: P3RetreatRandom, readings r: P3RetreatReadings,
                            commands: [P3RetreatCommand] = [], settings: P3RetreatSettings, dt: Double) -> P3RetreatStepResult {
        var s = input
        var rng = random
        var layer = r.layer
        var events: [P3RetreatEvent] = []
        let box = P3RetreatRect.bounding(r.boundary)

        // Frame-end part (1.x PhysicsWorld.endFrame).
        if !r.isRemoving && !r.isPinned {
            if s.isRetreated { s.retreatedDuration += dt }
            if layer == .normal {
                let allowed = settings.canRetreat && !r.retreatDisabled
                let threshold = allowed ? settings.squeezeThreshold : Double.infinity
                let balloonThreshold = allowed ? settings.balloonSqueezeThreshold : Double.infinity
                if observeSqueeze(&s, readings: r, threshold: threshold, balloonThreshold: balloonThreshold,
                                  forceThreshold: settings.contactForceThreshold, dt: dt) {
                    let blockers = s.blockers
                    enter(&s, reason: .squeeze, blockers: blockers)
                    layer = chooseLayer(settings: settings, held: r.isHeld, random: &rng)
                    events.append(.retreat(layer: layer, reason: .squeeze, blockers: blockers))
                }
            } else if let reason = s.reason {
                if returns(s, reason: reason, readings: r, box: box, settings: settings) {
                    s.reason = nil
                    s.blockers = []
                    s.retreatedDuration = 0
                    layer = .normal
                    events.append(.returnToNormal(reason: reason))
                }
            }
        }

        // Commands.
        for command in commands {
            switch command {
            case let .reset(l):
                s = P3RetreatState()
                layer = l
            case let .registerSpawnedBehind(l):
                s = P3RetreatState()
                enter(&s, reason: .spawnedBehind, blockers: [])
                layer = l
            case let .registerManualOnce(l):
                s = P3RetreatState()
                if l != .normal { enter(&s, reason: .manualOnce, blockers: []) }
                layer = l
            case .disable:
                if s.isRetreated && !r.isPinned && !r.isRemoving {
                    s = P3RetreatState()
                    layer = .normal
                    events.append(.disabledReturn)
                }
            }
        }
        let disabled = r.retreatDisabled || commands.contains(.disable)

        // Frame-start part (1.x PhysicsWorld.applyCrowdingRetreat).
        if settings.canRetreat && !r.isRemoving && !r.isPinned && layer == .normal && !disabled {
            let coverLine = min(max(settings.coverageThreshold, 0.05), 1.0)
            let engulfer = r.coverage >= coverLine ? r.coveringWindowID : nil
            let covered = engulfer != nil
            let crushed = r.areaDeficit >= settings.areaDeficitThreshold
            if !(r.crowded || covered || crushed) {
                if r.areaDeficit < settings.areaDeficitThreshold * P3RetreatTiming.crushSchmittFraction {
                    s.crowdDuration = max(0, s.crowdDuration - dt * P3RetreatTiming.crowdDecayRate)
                }
            } else {
                let delay = (crushed && !r.crowded && !covered) ? P3RetreatTiming.crushDelay : P3RetreatTiming.crowdDelay
                s.crowdDuration += dt
                if s.crowdDuration >= delay {
                    let reason: P3RetreatReason = r.crowded ? .crowd : (covered ? .cover : .crush)
                    let blockers = engulfer.map { [$0] } ?? []
                    enter(&s, reason: reason, blockers: blockers)
                    layer = chooseLayer(settings: settings, held: r.isHeld, random: &rng)
                    events.append(.retreat(layer: layer, reason: reason, blockers: blockers))
                }
            }
        }
        return P3RetreatStepResult(state: s, random: rng, layer: layer, events: events)
    }

    static func enter(_ s: inout P3RetreatState, reason: P3RetreatReason, blockers: [Int]) {
        s.reason = reason
        s.blockers = blockers
        s.compressionDuration = 0
        s.compressionBlockers = []
        s.crowdDuration = 0
        s.retreatedDuration = 0
    }

    /// 1.x RetreatStateMachine.observe with the contact normals taken from the per-object force vectors.
    static func observeSqueeze(_ s: inout P3RetreatState, readings r: P3RetreatReadings, threshold: Double,
                               balloonThreshold: Double, forceThreshold: Double, dt: Double) -> Bool {
        func decay() {
            s.compressionDuration = max(0, s.compressionDuration - dt * P3RetreatTiming.squeezeDecayRate)
            if s.compressionDuration == 0 { s.compressionBlockers = [] }
        }
        if s.isRetreated { return false }
        let contacts = r.contacts.compactMap { c -> (P3RetreatContactSource, Vec2)? in
            let length = c.force.length
            return length > forceThreshold ? (c.source, c.force / length) : nil
        }
        if (threshold.isInfinite && balloonThreshold.isInfinite) || contacts.isEmpty {
            decay()
            return false
        }
        var opposed: Vec2?
        var opposedIsBalloon = false
        outer: for (i, a) in contacts.enumerated() where a.0 != .wall {
            for (j, b) in contacts.enumerated() where j != i {
                if Vec2.dot(a.1, b.1) < P3RetreatTiming.opposedNormalDot {
                    opposed = a.1
                    opposedIsBalloon = a.0 == .balloon || b.0 == .balloon
                    break outer
                }
            }
        }
        guard let n = opposed else {
            decay()
            return false
        }
        let active = opposedIsBalloon ? balloonThreshold : threshold
        if active.isInfinite {
            decay()
            return false
        }
        let width = projectedWidth(r.boundary, along: n)
        let free = projectedWidth(r.freeShape, along: n)
        let q = free > 0 ? 1.0 - width / free : 0.0
        s.lastSqueeze = q
        if q >= active {
            s.compressionDuration += dt
            for c in contacts {
                if case let .window(id) = c.0, !s.compressionBlockers.contains(id) { s.compressionBlockers.append(id) }
            }
            s.compressionBlockers.sort()
        } else {
            decay()
        }
        if s.compressionDuration >= P3RetreatTiming.squeezeDelay && !s.compressionBlockers.isEmpty {
            s.blockers = s.compressionBlockers
            return true
        }
        return false
    }

    static func returns(_ s: P3RetreatState, reason: P3RetreatReason, readings r: P3RetreatReadings, box: P3RetreatRect,
                        settings: P3RetreatSettings) -> Bool {
        let dwell = s.retreatedDuration >= P3RetreatTiming.minimumDwell
        switch reason {
        case .crowd:
            return !(settings.canRetreat && r.crowded)
        case .crush:
            return dwell && !releaseBlocked(r, box: box, maxOverlap: P3RetreatTiming.crushReleaseMaxOverlap,
                                            settings: settings) { $0.blocksNormalLayer }
        case .cover:
            let line = max(settings.coverageThreshold - settings.coverageHysteresis, settings.coverageThreshold * 0.5)
            return dwell && r.coverage < line
        case .manualOnce, .spawnedBehind:
            return overlapRatio(r.windows, box: box) { $0.blocksNormalLayer } <= P3RetreatTiming.crushReleaseMaxOverlap
        case .squeeze:
            return dwell && !releaseBlocked(r, box: box, maxOverlap: P3RetreatTiming.squeezeReleaseMaxOverlap,
                                            settings: settings) { s.blockers.contains($0.id) }
        }
    }

    /// Still pressed (true = no return): the overlap ratio, then the free span gate (on by default in 2.x).
    static func releaseBlocked(_ r: P3RetreatReadings, box: P3RetreatRect, maxOverlap: Double, settings: P3RetreatSettings,
                               include: (P3RetreatWindow) -> Bool) -> Bool {
        if overlapRatio(r.windows, box: box, include: include) > maxOverlap { return true }
        if settings.freeSpanFactor > 0 {
            let reference = max(projectedWidth(r.freeShape, along: Vec2(x: 1, y: 0)), box.width)
            let zone = box.expanded(by: P3RetreatTiming.safetyMargin)
            if freeSpanWidth(r.windows, zone: zone, minVerticalOverlap: settings.freeSpanMinVerticalOverlap,
                             include: include) < reference * settings.freeSpanFactor {
                return true
            }
        }
        return false
    }

    /// Covered area of the bounding box expanded by the safety margin, over its area (1.x overlapRatio).
    public static func overlapRatio(_ windows: [P3RetreatWindow], box: P3RetreatRect,
                                    include: (P3RetreatWindow) -> Bool) -> Double {
        let zone = box.expanded(by: P3RetreatTiming.safetyMargin)
        let area = max(zone.width * zone.height, 1e-12)
        var overlap = 0.0
        for w in windows where include(w) {
            let x0 = max(w.frame.minX, zone.minX), x1 = min(w.frame.maxX, zone.maxX)
            let y0 = max(w.frame.minY, zone.minY), y1 = min(w.frame.maxY, zone.maxY)
            if x1 > x0 && y1 > y0 { overlap += (x1 - x0) * (y1 - y0) }
        }
        return overlap / area
    }

    /// Widest free run of the zone's horizontal band not blocked by windows covering at least the given fraction of
    /// its height (1.x freeSpanWidth).
    public static func freeSpanWidth(_ windows: [P3RetreatWindow], zone: P3RetreatRect, minVerticalOverlap: Double,
                                     include: (P3RetreatWindow) -> Bool) -> Double {
        var blocked: [(Double, Double)] = []
        for w in windows where include(w) {
            let y0 = max(w.frame.minY, zone.minY), y1 = min(w.frame.maxY, zone.maxY)
            guard y1 - y0 >= zone.height * minVerticalOverlap else { continue }
            let x0 = max(w.frame.minX, zone.minX), x1 = min(w.frame.maxX, zone.maxX)
            if x1 > x0 { blocked.append((x0, x1)) }
        }
        if blocked.isEmpty { return zone.width }
        blocked.sort { $0.0 < $1.0 }
        var best = 0.0
        var cursor = zone.minX
        for (a, b) in blocked {
            if a > cursor { best = max(best, a - cursor) }
            cursor = max(cursor, b)
        }
        return max(best, zone.maxX - cursor)
    }

    static func projectedWidth(_ points: [Vec2], along n: Vec2) -> Double {
        var lo = Double.infinity, hi = -Double.infinity
        for p in points {
            let d = p.x * n.x + p.y * n.y
            lo = min(lo, d); hi = max(hi, d)
        }
        return hi - lo
    }

    /// 1.x PhysicsWorld.retreatLayer.
    static func chooseLayer(settings: P3RetreatSettings, held: Bool, random: inout P3RetreatRandom) -> P3RetreatLayer {
        let front = settings.frontEnabled, behind = settings.behindEnabled
        if front && !behind { return .front }
        if behind && !front { return .behind }
        if !front && !behind { return .normal }
        if held { return .front }
        return random.nextUnitDouble() < settings.behindChance ? .behind : .front
    }
}
