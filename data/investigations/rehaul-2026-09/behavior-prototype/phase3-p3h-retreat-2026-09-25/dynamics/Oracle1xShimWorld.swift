import Foundation

// P3-H (phase3-p3h-retreat-2026-09-25): the read-only 1.x oracle of phase3-math-2026-09-23/gas/Oracle1xShim.swift on an
// arbitrary outline, compiled into the BalloonCore module together with that file and the unchanged Sources/BalloonCore
// (Swift 5 mode). `Oracle1xWorldHarness` is `Oracle1xRetreatHarness` copied verbatim except its initializer, which takes
// the outline instead of building a regular disc; the frame glue (endFrame retreat block, commands, applyCrowdingRetreat),
// retreatLayer, windowCoverage and restReleaseBox are the same transcription of PhysicsWorld around the real
// RetreatStateMachine.

public final class Oracle1xWorldHarness {
    public private(set) var machine = RetreatStateMachine()
    public private(set) var layer: BalloonLayer = .normal
    public private(set) var rng: RandomSource
    public let body: SoftBalloon
    public var settings = PhysicsSettings()
    public var isPinned = false
    public var isRemoving = false
    public var retreatDisabled = false
    public var isHeld = false

    /// A one-chamber body on an arbitrary outline (counter-clockwise; P3-H passes the World ball's posed free outline):
    /// its goal area is pinned to the rest area so goalWidth is the rest width, as for the disc harness.
    public init(outline points: [Vector2], seed: UInt64) {
        let count = points.count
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
