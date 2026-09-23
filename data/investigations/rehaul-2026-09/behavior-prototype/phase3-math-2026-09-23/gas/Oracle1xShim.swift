import Foundation

// Read-only 1.x oracle for P3GasMediumTests: compiled into the BalloonCore module together with the unchanged
// Sources/BalloonCore/*.swift (Swift 5 mode, as the 1.x package builds it) by run-math.sh. It adds no behavior to
// 1.x; it only exposes what the Swift 6 test cannot reach across the module boundary (mutable statics, internal
// setters) and transcribes the private PhysicsWorld glue around the real RetreatStateMachine:
// applyCrowdingRetreat (PhysicsWorld.swift 2075-2146), the retreat block of endFrame (2625-2702), retreatLayer
// (644-655), windowCoverage (616-639), restReleaseBox (864-871), the setLayer command (437-462) and the
// setRetreatDisabled command (465-477).

public enum Oracle1xKnobs {
    public static func setFreeSpanReleaseFactor(_ value: Double) { RetreatStateMachine.freeSpanReleaseFactor = value }
    public static var minRetreatDwellSeconds: Double { RetreatStateMachine.minRetreatDwellSeconds }
    public static var squeezeReleaseMaxOverlap: Double { RetreatStateMachine.squeezeReleaseMaxOverlap }
    public static var crushReleaseMaxOverlap: Double { PhysicsWorld.crushReleaseMaxOverlap }
    public static var crowdRetreatDelay: Double { PhysicsWorld.crowdRetreatDelay }
    public static var crushRetreatDelay: Double { PhysicsWorld.crushRetreatDelay }
    public static var driftOutOfCoverEnabled: Bool { PhysicsWorld.driftOutOfCoverEnabled }
}

public enum Oracle1xCommand {
    case none
    case reset(BalloonLayer)
    case spawnedBehind(BalloonLayer)
    case manualOnce(BalloonLayer)
    case disable
}

public struct Oracle1xRetreatEvent: Equatable {
    public var kind: String // "retreat", "return", "disabledReturn"
    public var layer: BalloonLayer
    public var reason: String
    public var blockers: [Int]
}

public final class Oracle1xRetreatHarness {
    public private(set) var machine = RetreatStateMachine()
    public private(set) var layer: BalloonLayer = .normal
    public private(set) var rng: RandomSource
    public let body: SoftBalloon
    public var settings = PhysicsSettings()
    public var isPinned = false
    public var isRemoving = false
    public var retreatDisabled = false
    public var isHeld = false

    /// A regular N-gon disc chamber; its goal area is pinned to the rest area so goalWidth is the rest width.
    public init(radius: Double, count: Int, seed: UInt64) {
        let points = (0..<count).map { k in
            Vector2(x: radius * cos(2.0 * Double.pi * Double(k) / Double(count)),
                    y: radius * sin(2.0 * Double.pi * Double(k) / Double(count)))
        }
        let region = Region(name: "c0", kind: .chamber, vertexIDs: Array(0..<count),
                            standardArea: PolygonMath.signedArea(of: points, indices: Array(0..<count)),
                            lambdaStd: BalloonCalibration.lambdaStd)
        body = SoftBalloon(positions: points, regions: [region])
        region.targetArea = body.restAreas[0]
        rng = RandomSource(seed: seed)
    }

    public var restPositions: [Vector2] { body.restPositions }

    public func setShape(_ positions: [Vector2]) {
        body.setPositions(positions, resetVelocity: true)
        body.regions[0].targetArea = body.restAreas[0]
    }

    /// PhysicsWorld.windowCoverage: largest single normal-layer window coverage of the bounding box.
    public func coverage(windows: [WindowObstacle]) -> (coverage: Double, windowID: Int?) {
        let box = body.boundingBox
        let area = box.width * box.height
        guard area > 1e-12 else { return (0, nil) }
        var best = 0.0
        var bestID: Int?
        for w in windows where w.layer == .normal {
            let x0 = Swift.max(w.frame.minX, box.minX), x1 = Swift.min(w.frame.maxX, box.maxX)
            let y0 = Swift.max(w.frame.minY, box.minY), y1 = Swift.min(w.frame.maxY, box.maxY)
            guard x1 > x0, y1 > y0 else { continue }
            let ratio = (x1 - x0) * (y1 - y0) / area
            if ratio > best { best = ratio; bestID = w.id }
        }
        return (best, bestID)
    }

    private var canRetreat: Bool {
        settings.retreatEnabled && (settings.retreatFrontEnabled || settings.retreatBehindEnabled)
    }

    private func retreatLayer() -> BalloonLayer {
        let front = settings.retreatFrontEnabled
        let behind = settings.retreatBehindEnabled
        if front && !behind { return .front }
        if behind && !front { return .behind }
        if !front && !behind { return .normal }
        if isHeld { return .front }
        return rng.nextUnitDouble() < settings.behindRetreatChance ? .behind : .front
    }

    private func restReleaseBox() -> BoardRect {
        let box = body.boundingBox
        let w = Swift.max(body.goalWidth(along: Vector2(x: 1, y: 0)), box.width)
        let h = Swift.max(body.goalWidth(along: Vector2(x: 0, y: 1)), box.height)
        let c = box.center
        return BoardRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
    }

    private func reasonName() -> String {
        if machine.isCrowded { return "crowd" }
        if machine.isCovered { return "cover" }
        if machine.isCrushed { return "crush" }
        if machine.isSpawnedBehind { return "spawnedBehind" }
        if machine.isManualOnce { return "manualOnce" }
        return "squeeze"
    }

    /// One reading, in the 1.x order on the same state: endFrame of the frame that produced it, the next frame's
    /// commands, then that frame's applyCrowdingRetreat. `areaDeficit` stands for body.standardAreaDeficit().
    public func frame(contacts: [WindowContactObservation], windows: [WindowObstacle], crowded crowding: Bool,
                      areaDeficit: Double, command: Oracle1xCommand, dt frameDt: Double) -> [Oracle1xRetreatEvent] {
        var events: [Oracle1xRetreatEvent] = []
        // endFrame (retreat block).
        let crowded = settings.retreatEnabled && crowding
        if !isRemoving && !isPinned {
            machine.tickSpeedLimit(frameDt)
            machine.tickRetreated(frameDt)
            if layer == .normal {
                let allowed = canRetreat && !retreatDisabled
                let threshold = allowed ? settings.squeezeThreshold : Double.infinity
                let balloonThreshold = allowed ? settings.balloonSqueezeThreshold : Double.infinity
                if machine.observe(contacts: contacts, balloon: body, dt: frameDt,
                                   squeezeThreshold: threshold, balloonSqueezeThreshold: balloonThreshold) {
                    machine.forceRetreat(blockers: machine.blockerIDs, crowded: false,
                                         speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    layer = retreatLayer()
                    events.append(Oracle1xRetreatEvent(kind: "retreat", layer: layer, reason: "squeeze",
                                                       blockers: machine.blockerIDs.sorted()))
                }
            } else if machine.isRetreated {
                let reason = reasonName()
                var back = false
                if machine.isCrowded {
                    back = machine.observeCrowdRelease(stillCrowded: crowded)
                } else if machine.isCrushed {
                    back = machine.observeCrushRelease(windows: windows, boundingBox: body.boundingBox,
                                                       restBox: restReleaseBox(),
                                                       maxOverlap: PhysicsWorld.crushReleaseMaxOverlap)
                } else if machine.isCovered {
                    back = machine.observeCoverageRelease(coverage: coverage(windows: windows).coverage,
                                                          threshold: settings.retreatCoverageThreshold,
                                                          hysteresis: settings.retreatCoverageHysteresis)
                } else if machine.isManualOnce {
                    back = machine.observeManualMoveRelease(windows: windows, boundingBox: body.boundingBox,
                                                            maxOverlap: PhysicsWorld.crushReleaseMaxOverlap)
                } else if machine.isSpawnedBehind {
                    back = machine.observeSpawnBehindRelease(windows: windows, boundingBox: body.boundingBox,
                                                             maxOverlap: PhysicsWorld.crushReleaseMaxOverlap)
                } else {
                    back = machine.observeRetreated(windows: windows, boundingBox: body.boundingBox,
                                                    restBox: restReleaseBox(),
                                                    maxOverlap: RetreatStateMachine.squeezeReleaseMaxOverlap)
                }
                if back {
                    layer = .normal
                    machine.beginSpeedLimit(seconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    events.append(Oracle1xRetreatEvent(kind: "return", layer: .normal, reason: reason, blockers: []))
                }
            }
        }
        // Commands of the next frame.
        switch command {
        case .none: break
        case let .reset(l):
            machine.reset()
            layer = l
        case let .spawnedBehind(l):
            machine.reset()
            layer = l
            machine.forceRetreat(blockers: [], crowded: false, spawnedBehind: true,
                                 speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
        case let .manualOnce(l):
            // setLayer(sticky: false) (PhysicsWorld.swift 437-462): reset, and register manualOnce only off the normal layer.
            machine.reset()
            layer = l
            if l != .normal {
                machine.forceRetreat(blockers: [], crowded: false, manualOnce: true,
                                     speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            }
        case .disable:
            if !isRemoving {
                retreatDisabled = true
                if machine.isRetreated && !isPinned {
                    machine.reset()
                    layer = .normal
                    events.append(Oracle1xRetreatEvent(kind: "disabledReturn", layer: .normal, reason: "", blockers: []))
                }
            }
        }
        // applyCrowdingRetreat of the next frame.
        if canRetreat && !isRemoving && !isPinned && layer == .normal && !retreatDisabled {
            let threshold = Swift.min(Swift.max(settings.retreatCoverageThreshold, 0.05), 1.0)
            let (cover, coverID) = coverage(windows: windows)
            let engulfer = cover >= threshold ? coverID : nil
            let squeeze = body.worstSqueezeFraction()
            let squeezeThreshold = settings.squeezeThreshold
            let squeezedEnough = squeezeThreshold.isFinite && squeeze >= squeezeThreshold
            let covered = engulfer != nil && squeezedEnough
            let crushed = areaDeficit >= settings.areaDeficitThreshold
            if !(crowding || covered || crushed) {
                if areaDeficit < settings.areaDeficitThreshold * 0.8 { machine.decayCrowd(frameDt) }
            } else {
                let delay = (crushed && !crowding && !covered)
                    ? PhysicsWorld.crushRetreatDelay : PhysicsWorld.crowdRetreatDelay
                if machine.tickCrowd(frameDt, delay: delay) {
                    machine.forceRetreat(blockers: engulfer.map { Set([$0]) } ?? [],
                                         crowded: crowding, covered: !crowding && covered,
                                         crushed: !crowding && !covered && crushed,
                                         speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    layer = retreatLayer()
                    events.append(Oracle1xRetreatEvent(kind: "retreat", layer: layer, reason: reasonName(),
                                                       blockers: machine.blockerIDs.sorted()))
                }
            }
        }
        return events
    }
}
