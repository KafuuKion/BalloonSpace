import Foundation
import BalloonCore

// P3-H follow-up (rigid-mode hold after a retreat, Q77; task P3-HOLD-DYN): a copy of
// ../../phase3-p3h-retreat-2026-09-25/dynamics/RetreatDynamicsMain.swift with
//   --hold off | standard | <rate>,<duration>,<fadeShare>   the World's retreat hold (default standard, the World default);
//   --asset <name>   the asset of the single-ball modes (default round; notes and donut for the P3-H limits);
//   hd1pair-<s>      two rounds side by side (gap 4h) pressed by one 1.6 m wide window as hd1-<s>;
// and the HD7 readings of the 0.6 s after the (first) retreat of each ball: peak speed of the mass centroid, largest
// per-frame displacement of the mass centroid, rise of the highest outline point above its resting height, rise of the
// mass centroid above its height at the retreat, the time the stored energy's excess over the resting state falls to 10 %
// of its value after the switch frame, the time the height ratio is back at 0.95, and the hold pieces. The header of the
// copied runner follows.

// Phase 3 batch P3-H retreat dynamics (design H.4 HD1-HD7, H4, Q64/HX2; C4 of P3-C1) on the round asset, with the 1.x
// controller replayed frame by frame on the World's own readings (the P3-M comparison of phase3-math-2026-09-23/gas).
// Bodies as in the P3-C1 runner: 271 face-only construction, knot distance rows only, the normal-state 1.x inertial mass
// spread over the latex triangle-area shares, air drag 0.5 rho 0.47 A_normal, tau 0.04, gravity g * weight / inertia with
// g = 9.80665. World: the defaults (BFD boundary drag, outer cap 64) plus friction at the product defaults (balloon slider
// 80, window and ground slider 60, Q13), the retreat controller with the P3-M sliders, window separation and the
// standard separation drive. Frames of 1/120 s with 2 substeps; one ndjson record per frame, written as it is computed.
// Modes (window corner radius 2 mm, speeds 0.3 m/s unless stated; H = height, W = width of the round's outline):
//   hd1-<s>     s = 20, 50, 80: the round resting on the ground, a 0.8 m wide window from 2 mm above it moves down to
//               leave (1 - q_s) H under it (q_s = s/100 + 0.15, at most 0.9), holds until 2.0 s, then lifts 0.6 m; 3.5 s.
//               hd1-50 is HD1, all three are HD7.
//   hd2-100     slider 100, the window's right edge 50 mm left of the round's centre (its corner presses obliquely),
//               down to 0.2 H; 3 s (HD2).
//   hd3-0       slider 0, the window stops 0.03 H into the round; 1.5 s (HD3).
//   hd4-<f>     f = 0.9, 1.2: zero gravity, two full-height windows close from both sides to 0.45 W, hold until 1.2 s,
//               open to a slit of f W; 3 s (HD4).
//   hd5-40      a window without history is inserted over 40 % of the round's area from the right; 2 s (HD5).
//   hd6-cover   a window without history is inserted over the whole round (Q64, HX2), holds until 1.0 s, then moves right;
//               3 s (HD6).
//   hd6-95      a window inserted over 95 % of the outline's box width from the left; 2 s.
//   h4-half     no controller; the window covers x >= centre and moves down at 0.1 m/s until a step fails or it is 0.05 H
//               above the ground (H4 deficit reachability); 4 s at most.
//   c4-stacked-<p>[-nodrive]  p = 30, 10, 3: B is A translated along +y so that they overlap by p % of the normal net
//               area, A stands on the ground, A (back) returns to the normal layer at t = 0; 3 s (C4 of P3-C1).

let g = 9.80665
let h0 = SelfContactBarrier.activationDistance

enum RunError: Error { case usage(String) }

func argument(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func number(_ json: [String: Any], _ key: String) -> Double { (json[key] as! NSNumber).doubleValue }

struct Round {
    var kernel: Kernel
    let ratio: Double
    let masses: [Double]
    let outer: [Int]
}

nonisolated(unsafe) var assetName = "round"

func roundBody(assets: String, massDirectory: String, translation: Vec2) throws -> Round {
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "\(massDirectory)/\(assetName)-standard-mass.json"))) as! [String: Any]
    let inertial = number(json, "inertial_mass_kg")
    let airDrag = 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * number(json, "normal_net_area_m2")
    let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("\(assetName).balloonmesh"))
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    let latexMass = asset.materialMasses.reduce(0.0, +)
    var particles = asset.makeMaterialState(frame: .normal, translation: translation)
    particles.previousPositions = particles.positions
    for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
    var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04))
    kernel.setFill(0.5)
    return Round(kernel: kernel, ratio: number(json, "weight_to_inertia_ratio"), masses: asset.materialMasses.map { $0 * inertial / latexMass }, outer: asset.rings[0].indices)
}

func bounds(_ p: [Vec2]) -> (lower: Vec2, upper: Vec2) {
    (Vec2(x: p.map(\.x).min()!, y: p.map(\.y).min()!), Vec2(x: p.map(\.x).max()!, y: p.map(\.y).max()!))
}

func rect(_ l: Double, _ r: Double, _ b: Double, _ t: Double) -> WindowRectangle { WindowRectangle(left: l, right: r, bottom: b, top: t) }
func shifted(_ w: WindowRectangle, _ dx: Double, _ dy: Double) -> WindowRectangle { rect(w.left + dx, w.right + dx, w.bottom + dy, w.top + dy) }
func window(_ path: [(Double, WindowRectangle)]) -> KinematicWindow {
    KinematicWindow(radius: 0.002, keyframes: path.map { WindowKeyframe(time: $0.0, rectangle: $0.1) })
}

func rigidFitResidual(current: [Vec2], reference: [Vec2], masses: [Double]) -> Double {
    let total = masses.reduce(0.0, +)
    let cx = zip(current, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    let cr = zip(reference, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    var s = 0.0, c = 0.0
    for i in current.indices {
        let r = reference[i] - cr, x = current[i] - cx
        s += masses[i] * Vec2.cross(r, x)
        c += masses[i] * Vec2.dot(r, x)
    }
    let angle = atan2(s, c)
    let (sn, cs) = (sin(angle), cos(angle))
    var worst = 0.0
    for i in current.indices {
        let d = reference[i] - cr
        worst = max(worst, (current[i] - (cx + Vec2(x: cs * d.x - sn * d.y, y: sn * d.x + cs * d.y))).length)
    }
    return worst
}

func eventName(_ e: P3RetreatEvent) -> String {
    switch e {
    case let .retreat(layer, reason, blockers): return "retreat \(layer.rawValue) \(reason.rawValue) \(blockers)"
    case let .returnToNormal(reason): return "return normal \(reason.rawValue) []"
    case .disabledReturn: return "disabledReturn normal  []"
    }
}

func eventName(_ e: Oracle1xRetreatEvent) -> String { "\(e.kind) \(e.layer.rawValue) \(e.reason) \(e.blockers)" }

/// The P3-M controller's projected width (1.x `projectedWidth`).
func width(_ points: [Vec2], along n: Vec2) -> Double {
    var lo = Double.infinity, hi = -Double.infinity
    for p in points {
        let d = p.x * n.x + p.y * n.y
        lo = min(lo, d); hi = max(hi, d)
    }
    return hi - lo
}

struct BodyRecord: Codable {
    let layer: String
    let centroid: [Double]
    let centroidVelocity: [Double]
    let maxVertexSpeed: Double
    let frameCentroidDisplacement: Double
    let deRigid: Double
    let heightRatio: Double
    let widthRatio: Double
    let areaDeficit: Double
    let top: Double
    let holdTerm: Bool
}

struct Record: Codable {
    let kind: String
    let frame: Int
    let time: Double
    let stopReason: String
    let splits: Int
    let pieces: Int
    let events: [String]
    let events1x: [String]
    let match1x: Bool
    let timers: [Double]
    let timers1x: [Double]
    let squeeze: Double
    let coverage: Double
    let contacts: [String]
    let windowPairs: [String]
    let bodyPair: String?
    let windowRects: [[Double]]
    let separationEnergy: Double
    let driveTerms: Int
    let driveWork: Double
    let releaseEnergy: Double
    let separationAdmission: Double
    let separationRelease: Double
    let atomic: Bool
    let crossing: String?
    let bodies: [BodyRecord]
    let cpuMS: Double
    /// Stored energy before and after the frame and the pair potentials the first piece switched off (hold follow-up).
    let storedStart: Double
    let stored: Double
    let switchedOff: Double
    let holdPieces: Int
}

struct Header: Codable {
    let kind: String
    let mode: String
    /// maxSqueezeSlider, maxBalloonSqueezeSlider, maxAreaDeficitSlider, coverage threshold (percent).
    let sliders: [Double]
    let seed: UInt64
    let outlineHeight: Double
    let outlineWidth: Double
    let inertialMassKg: Double
    let weightRatio: Double
    let sourceCommit: String
    let taskID: String
    let startedAt: String
}

struct Summary: Codable {
    let kind: String
    let mode: String
    let frames: Int
    let failedAt: Double?
    let failure: String?
    let splits: Int
    let events: [String]
    let events1x: [String]
    let firstMismatch1x: String?
    let atomicViolations: Int
    let crossings: Int
    let maxSqueeze: Double
    let maxAreaDeficit: Double
    let retreatTime: Double?
    let returnTime: Double?
    let layerChangesPerSecond: Double
    let releasePeakVertexSpeed: Double?
    let releaseMaxFrameDisplacement: Double?
    let releaseRecoveryTime: Double?
    let admittedTime: Double?
    let maxCentroidSpeedWhileDeferred: Double?
    let maxVertexSpeedWhileDeferred: Double?
    let driveWork: Double
    let meanCPUms: Double
    let hold: String
    let asset: String
    let holdReleases: [HoldReleaseReading]
}

struct HoldReleaseReading: Codable {
    let body: Int
    let retreatFrame: Int
    let peakCentroidSpeed: Double
    let maxFrameCentroidStep: Double
    let apexRise: Double
    let centroidRise: Double
    let decayTo10: Double?
    let heightBack95: Double?
    let holdPieces: Int
    let storedExcessAfterSwitch: Double
    let endCentroid: [Double]
}

final class HoldTracker {
    let body: Int
    let restTop: Double
    let restStored: Double
    var trigger = -1
    var triggerTime = 0.0
    var triggerCentroidY = 0.0
    var peakSpeed = 0.0, maxStep = 0.0, apex = -Double.infinity, rise = -Double.infinity
    var decay: Double?, height: Double?
    var pieces = 0
    var excess0 = -1.0
    var end = Vec2.zero
    init(body: Int, restTop: Double, restStored: Double) { self.body = body; self.restTop = restTop; self.restStored = restStored }
    var reading: HoldReleaseReading? {
        trigger < 0 ? nil : HoldReleaseReading(body: body, retreatFrame: trigger, peakCentroidSpeed: peakSpeed, maxFrameCentroidStep: maxStep, apexRise: apex,
                                               centroidRise: rise, decayTo10: decay, heightBack95: height, holdPieces: pieces, storedExcessAfterSwitch: excess0, endCentroid: [end.x, end.y])
    }
}

func massCentroid(_ s: ParticleState) -> (c: Vec2, v: Vec2) {
    var m = 0.0, c = Vec2.zero, v = Vec2.zero
    for (i, inv) in s.inverseMasses.enumerated() where inv > 0.0 { m += 1.0 / inv; c += s.positions[i] / inv; v += s.velocities[i] / inv }
    return (c / m, v / m)
}

@main
enum RetreatDynamicsMain {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        guard let assets = argument("--assets"), let massDirectory = argument("--mass-dir"), let output = argument("--output"), let mode = argument("--mode") else {
            throw RunError.usage("--assets --mass-dir --output --mode <mode> [--commit --task]")
        }
        let commit = argument("--commit") ?? "working-tree"
        let task = argument("--task") ?? "P3-HOLD-DYN"
        assetName = argument("--asset") ?? "round"
        let holdArgument = argument("--hold") ?? "standard"
        let stopAfterRetreat = argument("--after").map { Double($0)! }
        let hold: WorldRetreatHold?
        switch holdArgument {
        case "off": hold = nil
        case "standard": hold = .standard
        default:
            let v = holdArgument.split(separator: ",").map { Double($0)! }
            hold = WorldRetreatHold(duration: v[1], fadeShare: v[2], rate: v[0])
        }
        let dt = 1.0 / 120.0
        let substeps = 2
        let seed: UInt64 = 0x5EED_2026
        let probe = try roundBody(assets: assets, massDirectory: massDirectory, translation: .zero)
        let b0 = bounds(probe.outer.map { probe.kernel.state.positions[$0] })
        let H = b0.upper.y - b0.lower.y, W = b0.upper.x - b0.lower.x
        let centerX = 0.5 * (b0.lower.x + b0.upper.x)
        // Resting placement: the outline's centre over x = 0, its lowest point 2h above the ground at y = 0.
        let resting = Vec2(x: -centerX, y: 2.0 * h0 - b0.lower.y)
        let inertial = probe.masses.reduce(0.0, +)

        var squeeze = 50.0
        var frames = 360
        var gravity = Vec2(x: 0.0, y: -g)
        var ground: Ground? = Ground(y: 0.0)
        var windows: [KinematicWindow] = []
        var inserted: [KinematicWindow] = []
        var controller = true
        var drive: WorldSeparationDrive? = .standard
        var bodies: [Round] = []
        var stackedLayers: [WorldLayer]? = nil
        var stopBottom: Double?
        let top = H + 2.0 * h0
        if mode.hasPrefix("hd1pair-") {
            squeeze = Double(mode.dropFirst(8))!
            let q = min(squeeze / 100.0 + 0.15, 0.9)
            let start = rect(-0.8, 0.8, top + 0.002, top + 0.502)
            let hold = shifted(start, 0.0, (1.0 - q) * H - start.bottom)
            let lifted = shifted(start, 0.0, 0.6)
            let down = (start.bottom - hold.bottom) / 0.3
            windows = [window([(0.0, start), (down, hold), (2.0, hold), (2.0 + (lifted.bottom - hold.bottom) / 0.3, lifted)])]
            frames = 420
            let offset = 0.5 * W + 2.0 * h0
            bodies = [try roundBody(assets: assets, massDirectory: massDirectory, translation: resting + Vec2(x: -offset, y: 0.0)),
                      try roundBody(assets: assets, massDirectory: massDirectory, translation: resting + Vec2(x: offset, y: 0.0))]
        } else if mode.hasPrefix("hd1-") {
            squeeze = Double(mode.dropFirst(4))!
            let q = min(squeeze / 100.0 + 0.15, 0.9)
            let start = rect(-0.4, 0.4, top + 0.002, top + 0.502)
            let hold = shifted(start, 0.0, (1.0 - q) * H - start.bottom)
            let lifted = shifted(start, 0.0, 0.6)
            let down = (start.bottom - hold.bottom) / 0.3
            windows = [window([(0.0, start), (down, hold), (2.0, hold), (2.0 + (lifted.bottom - hold.bottom) / 0.3, lifted)])]
            frames = 420
            bodies = [try roundBody(assets: assets, massDirectory: massDirectory, translation: resting)]
        } else if mode == "hd2-100" {
            squeeze = 100.0
            let start = rect(-0.85, -0.05, top + 0.002, top + 0.502)
            let hold = shifted(start, 0.0, 0.2 * H - start.bottom)
            windows = [window([(0.0, start), ((start.bottom - hold.bottom) / 0.3, hold)])]
            bodies = [try roundBody(assets: assets, massDirectory: massDirectory, translation: resting)]
        } else if mode == "hd3-0" {
            squeeze = 0.0
            let start = rect(-0.4, 0.4, top + 0.002, top + 0.502)
            let hold = shifted(start, 0.0, 0.97 * H - start.bottom)
            windows = [window([(0.0, start), ((start.bottom - hold.bottom) / 0.3, hold)])]
            frames = 180
            bodies = [try roundBody(assets: assets, massDirectory: massDirectory, translation: resting)]
        } else if mode.hasPrefix("hd4-") {
            let factor = Double(mode.dropFirst(4))!
            gravity = .zero
            ground = nil
            let center = Vec2(x: -centerX, y: -0.5 * (b0.lower.y + b0.upper.y))
            let half = 0.5 * W
            let closeTo = 0.225 * W, openTo = 0.5 * factor * W
            let left = rect(-half - 1.0, -half - 0.002, -1.0, 1.0), right = rect(half + 0.002, half + 1.0, -1.0, 1.0)
            let tc = (half + 0.002 - closeTo) / 0.3, to = 1.2 + abs(openTo - closeTo) / 0.3
            windows = [window([(0.0, left), (tc, shifted(left, half + 0.002 - closeTo, 0.0)), (1.2, shifted(left, half + 0.002 - closeTo, 0.0)), (to, shifted(left, half + 0.002 - openTo, 0.0))]),
                       window([(0.0, right), (tc, shifted(right, -(half + 0.002 - closeTo), 0.0)), (1.2, shifted(right, -(half + 0.002 - closeTo), 0.0)), (to, shifted(right, -(half + 0.002 - openTo), 0.0))])]
            bodies = [try roundBody(assets: assets, massDirectory: massDirectory, translation: center)]
        } else if mode == "hd5-40" || mode == "hd6-95" || mode == "hd6-cover" {
            let body = try roundBody(assets: assets, massDirectory: massDirectory, translation: resting)
            bodies = [body]
            let x = body.kernel.state.positions
            let n = x.count
            let rings = body.kernel.reference.rings
            let area = Geometry.netArea(positions: x, rings: rings)
            let bb = bounds(body.outer.map { x[$0] })
            if mode == "hd5-40" {
                var lower = bb.lower.x, upper = bb.upper.x
                for _ in 0..<80 {
                    let m = 0.5 * (lower + upper)
                    let poly = [Vec2(x: m, y: -1.0), Vec2(x: 2.0, y: -1.0), Vec2(x: 2.0, y: 2.0), Vec2(x: m, y: 2.0)]
                    let ov = PolygonOverlapMath.overlap(positions: x + poly, first: rings, second: [Ring(indices: Array(n..<(n + 4)), role: .outer)]).area
                    if ov > 0.4 * area { lower = m } else { upper = m }
                }
                inserted = [window([(0.0, rect(0.5 * (lower + upper), 2.0, bb.lower.y - 0.2, bb.upper.y + 0.2))])]
                frames = 240
            } else if mode == "hd6-95" {
                inserted = [window([(0.0, rect(bb.lower.x - 0.2, bb.lower.x + 0.95 * (bb.upper.x - bb.lower.x), bb.lower.y + 1e-3, bb.upper.y + 0.2))])]
                frames = 240
            } else {
                let cover = rect(bb.lower.x - 0.05, bb.upper.x + 0.05, bb.lower.y + 1e-3, bb.upper.y + 0.05)
                inserted = [window([(0.0, cover), (1.0, cover), (3.0, shifted(cover, 0.6, 0.0))])]
            }
        } else if mode == "h4-half" {
            controller = false
            let start = rect(0.0, 0.8, top + 0.002, top + 0.502)
            let end = shifted(start, 0.0, 0.05 * H - start.bottom)
            windows = [window([(0.0, start), ((start.bottom - end.bottom) / 0.1, end)])]
            stopBottom = 0.05 * H
            frames = 480
            bodies = [try roundBody(assets: assets, massDirectory: massDirectory, translation: resting)]
        } else if mode.hasPrefix("c4-stacked-") {
            let rest = mode.dropFirst("c4-stacked-".count)
            let share = Double(rest.split(separator: "-")[0])! / 100.0
            if rest.hasSuffix("-nodrive") { drive = nil }
            let a = try roundBody(assets: assets, massDirectory: massDirectory, translation: resting)
            let x = a.kernel.state.positions, n = x.count, rings = a.kernel.reference.rings
            let normal = Geometry.netArea(positions: x, rings: rings)
            var lower = 0.0, upper = H
            for _ in 0..<80 {
                let m = 0.5 * (lower + upper)
                let ov = PolygonOverlapMath.overlap(positions: x + x.map { $0 + Vec2(x: 0.0, y: m) }, first: rings, second: rings.map { Ring(indices: $0.indices.map { $0 + n }, role: $0.role) }).area
                if ov > share * normal { lower = m } else { upper = m }
            }
            let b = try roundBody(assets: assets, massDirectory: massDirectory, translation: resting + Vec2(x: 0.0, y: 0.5 * (lower + upper)))
            bodies = [a, b]
            stackedLayers = [.back, .normal]
            frames = 360
        } else {
            throw RunError.usage("unknown mode \(mode)")
        }

        var configuration = WorldConfiguration()
        configuration.ground = ground
        configuration.windows = windows
        configuration.balloonFriction = FrictionCoefficient.mu(slider: 80.0)
        configuration.windowFriction = FrictionCoefficient.mu(slider: 60.0)
        configuration.windowSeparation = true
        configuration.separationDrive = drive
        let settings = P3RetreatSettings(maxSqueezeSlider: squeeze)
        if controller { configuration.retreat = WorldRetreatConfiguration(settings: settings, seed: seed, hold: hold) }
        // The ledger's path rule of a window admitted to a ball moving at 0.3 m/s needs thousands of sub-intervals per
        // piece; the window runs read no ledger (diagnostic only; the drive work is NaN there and written as 0).
        configuration.diagnostics.ledger = windows.isEmpty && inserted.isEmpty
        var world = try World(bodies: bodies.map(\.kernel), configuration: configuration, weightRatios: bodies.map(\.ratio), layers: stackedLayers)
        for w in inserted { _ = try world.insertWindow(w) }
        if stackedLayers != nil { world.setLayer(.normal, body: 0) }

        // 1.x replay of body 0 (single-ball modes with the controller): the harness is built on the World's posed free
        // outline, counter-clockwise, and reads the same outline, contact directions, windows and deficit every frame.
        let replay = controller && bodies.count == 1
        var outlineOrder = bodies[0].outer
        let freeAtStart = world.retreatFreeShape(body: 0)
        var ccw = true
        do {
            var twice = 0.0
            for k in freeAtStart.indices { twice += Vec2.cross(freeAtStart[k], freeAtStart[(k + 1) % freeAtStart.count]) }
            ccw = twice > 0.0
            if !ccw { outlineOrder.reverse() }
        }
        func oriented(_ p: [Vec2]) -> [Vector2] { (ccw ? p : p.reversed()).map { Vector2(x: $0.x, y: $0.y) } }
        Oracle1xKnobs.setFreeSpanReleaseFactor(1.0)
        let harness = Oracle1xWorldHarness(outline: oriented(freeAtStart), seed: seed)
        harness.settings.maxSqueezeSlider = squeeze
        harness.settings.maxBalloonSqueezeSlider = 80.0
        harness.settings.maxAreaDeficitSlider = 45.0
        harness.settings.retreatCoverageThreshold = 0.9
        harness.settings.retreatCoverageHysteresis = 0.15
        harness.settings.retreatFrontEnabled = true
        harness.settings.retreatBehindEnabled = true
        harness.settings.retreatBehindProbability = 90.0

        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func write<T: Encodable>(_ value: T) throws {
            handle.write(try encoder.encode(value))
            handle.write("\n".data(using: .utf8)!)
        }
        let started = ISO8601DateFormatter().string(from: Date())
        try write(Header(kind: "header", mode: mode, sliders: [squeeze, 80.0, 45.0, 90.0],
                         seed: seed, outlineHeight: H, outlineWidth: W, inertialMassKg: inertial, weightRatio: bodies[0].ratio,
                         sourceCommit: commit, taskID: task, startedAt: started))

        var events2: [String] = [], events1: [String] = []
        var firstMismatch: String?
        var atomicViolations = 0, crossings = 0, totalSplits = 0
        var maxSqueeze = 0.0, maxDeficit = 0.0
        var retreatTime: Double?, returnTime: Double?
        var layerChanges = 0
        var cpu = 0.0
        var failedAt: Double?, failure: String?
        var previousCentroids = bodies.indices.map { k in world.bodies[k].kernel.state.positions.reduce(Vec2.zero, +) / Double(world.bodies[k].kernel.state.positions.count) }
        let references = bodies.indices.map { world.bodies[$0].kernel.state.positions }
        var releaseSpeed: Double?, releaseDisplacement: Double?, recovery: Double?
        var admittedTime: Double?, deferredCentroidSpeed: Double?, deferredVertexSpeed: Double?
        var driveWork = 0.0
        var framesRun = 0
        var lastLayers = world.layers
        let trackers = world.bodies.indices.map { k in
            HoldTracker(body: k, restTop: world.bodies[k].kernel.state.positions.map(\.y).max()!,
                        restStored: world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)))
        }
        for frame in 0..<frames {
            let start = world.time
            let before = world.retreat.events.count
            let preCentroids = world.bodies.map { massCentroid($0.kernel.state).c }
            let storedBefore = controller ? world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) : .nan
            let clock0 = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: gravity)
            cpu += Double(clock() - clock0) / Double(CLOCKS_PER_SEC)
            framesRun += 1
            totalSplits += result.splits
            if !result.stopReason.isSuccess {
                failedAt = start
                failure = "\(result.stopReason)"
                break
            }
            let newEvents = world.retreat.events[before...].filter { $0.body == 0 }.map { eventName($0.event) }
            events2 += newEvents.map { "\(frame): \($0)" }
            // H2 on the committed frame.
            var atomic = result.segments.dropFirst().allSatisfy { $0.retreatEvents.isEmpty } && result.segments.allSatisfy { $0.layers == world.layers }
            let filter = world.pairFilter
            for a in world.bodies.indices {
                for b in world.bodies.indices where b > a && filter.bodyAdmitted[a][b] { atomic = atomic && world.bodyPairFilter(a, b, filter) }
                for k in 0..<world.externalCount where world.pairAdmitted[a][k] { atomic = atomic && world.externalPairFilter(body: a, external: k, filter) }
            }
            if !atomic { atomicViolations += 1 }
            let crossing = world.endStateViolation(world.bodies.map(\.kernel.state.positions)).map { "\($0)" }
            if crossing != nil { crossings += 1 }
            if world.layers != lastLayers { layerChanges += zip(world.layers, lastLayers).filter { $0 != $1 }.count; lastLayers = world.layers }
            // 1.x replay.
            var names1: [String] = []
            var timers1: [Double] = []
            let state = world.retreat.states[0]
            if replay, let r = world.retreat.lastReadings.first {
                harness.setShape(oriented(r.boundary))
                let windows1x = r.windows.map { WindowObstacle(id: $0.id, frame: BoardRect(x: $0.frame.x, y: $0.frame.y, width: $0.frame.width, height: $0.frame.height), layer: $0.blocksNormalLayer ? .normal : .behind) }
                let contacts1x = r.contacts.compactMap { c -> WindowContactObservation? in
                    let length = c.force.length
                    guard length > 1e-4 else { return nil }
                    let normal = Vector2(x: c.force.x / length, y: c.force.y / length)
                    switch c.source {
                    case let .window(id): return WindowContactObservation(normal: normal, windowID: id)
                    case .balloon: return WindowContactObservation(normal: normal, windowID: nil, isBalloon: true)
                    case .wall: return WindowContactObservation(normal: normal, windowID: nil)
                    }
                }
                harness.isHeld = r.isHeld
                names1 = harness.frame(contacts: contacts1x, windows: windows1x, crowded: r.crowded, areaDeficit: r.areaDeficit, command: .none, dt: dt).map(eventName)
                events1 += names1.map { "\(frame): \($0)" }
                timers1 = [harness.machine.compressionDuration, harness.machine.crowdDuration, harness.machine.retreatedDuration]
                if firstMismatch == nil && (names1 != newEvents || timers1 != [state.compressionDuration, state.crowdDuration, state.retreatedDuration]) {
                    firstMismatch = "frame \(frame): 2.x \(newEvents) timers \([state.compressionDuration, state.crowdDuration, state.retreatedDuration]) vs 1.x \(names1) timers \(timers1)"
                }
            }
            if newEvents.contains(where: { $0.hasPrefix("retreat") }) && retreatTime == nil { retreatTime = start }
            if newEvents.contains(where: { $0.hasPrefix("return") }) && returnTime == nil { returnTime = start }
            // Body readings.
            var bodyRecords: [BodyRecord] = []
            for k in world.bodies.indices {
                let s = world.bodies[k].kernel.state
                let masses = s.inverseMasses.map { 1.0 / $0 }
                let m = masses.reduce(0.0, +)
                let c = zip(s.positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / m
                let v = zip(s.velocities, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / m
                let outline = bodies[k].outer.map { s.positions[$0] }
                let free = world.retreatFreeShape(body: k)
                let hr = width(outline, along: Vec2(x: 0, y: 1)) / width(free, along: Vec2(x: 0, y: 1))
                let wr = width(outline, along: Vec2(x: 1, y: 0)) / width(free, along: Vec2(x: 1, y: 0))
                let deficit = 1.0 - Geometry.netArea(positions: s.positions, rings: world.bodies[k].kernel.reference.rings) / world.standardArea(body: k)
                maxDeficit = max(maxDeficit, deficit)
                let centroid = s.positions.reduce(Vec2.zero, +) / Double(s.positions.count)
                let displacement = (centroid - previousCentroids[k]).length
                previousCentroids[k] = centroid
                bodyRecords.append(BodyRecord(layer: "\(world.layers[k])", centroid: [c.x, c.y], centroidVelocity: [v.x, v.y],
                                              maxVertexSpeed: s.velocities.map(\.length).max()!, frameCentroidDisplacement: displacement,
                                              deRigid: rigidFitResidual(current: s.positions, reference: references[k], masses: masses),
                                              heightRatio: hr, widthRatio: wr, areaDeficit: deficit,
                                              top: bodies[k].outer.map { s.positions[$0].y }.max()!, holdTerm: world.retreat.holds[k] != nil))
            }
            maxSqueeze = max(maxSqueeze, state.lastSqueeze, 1.0 - bodyRecords[0].heightRatio)
            // HD7: the 0.5 s after the retreat.
            if let rt = retreatTime, start - rt <= 0.5 + 1e-9 {
                releaseSpeed = max(releaseSpeed ?? 0.0, bodyRecords[0].maxVertexSpeed)
                releaseDisplacement = max(releaseDisplacement ?? 0.0, bodyRecords[0].frameCentroidDisplacement)
                if recovery == nil && start > rt && bodyRecords[0].heightRatio >= 0.95 { recovery = start + dt - rt }
            }
            // HD7 with the hold: the 0.6 s after the first retreat of each ball.
            let storedNow = controller ? world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) : .nan
            for tracker in trackers {
                let k = tracker.body
                if tracker.trigger < 0, world.retreat.events[before...].contains(where: { e in e.body == k && { if case .retreat = e.event { return true }; return false }() }) {
                    tracker.trigger = frame
                    tracker.triggerTime = start
                    tracker.triggerCentroidY = preCentroids[k].y
                    // Stored excess at the release: the committed state before the switch with the switched pair
                    // potentials removed (releaseEnergy, separationRelease of the switch piece), over the resting state.
                    let switched = result.segments.first.map { $0.releaseEnergy + $0.separationRelease } ?? 0.0
                    tracker.excess0 = max(storedBefore + switched - tracker.restStored, 1e-30)
                }
                guard tracker.trigger >= 0 else { continue }
                let t = start + dt - tracker.triggerTime
                let s = world.bodies[k].kernel.state
                let mc = massCentroid(s)
                tracker.pieces += result.segments.filter { $0.retreatHolds > 0 }.count
                if storedNow.isFinite && t <= 1.5 {
                    if tracker.decay == nil && storedNow - tracker.restStored <= 0.1 * tracker.excess0 { tracker.decay = t }
                }
                if tracker.height == nil && bodyRecords[k].heightRatio >= 0.95 { tracker.height = t }
                if t <= (stopAfterRetreat ?? 0.6) + 1e-9 {
                    tracker.peakSpeed = max(tracker.peakSpeed, mc.v.length)
                    tracker.maxStep = max(tracker.maxStep, (mc.c - preCentroids[k]).length)
                    tracker.apex = max(tracker.apex, bodies[k].outer.map { s.positions[$0].y }.max()! - tracker.restTop)
                    tracker.rise = max(tracker.rise, mc.c.y - tracker.triggerCentroidY)
                }
                tracker.end = mc.c
            }
            // C4: the separation phase of the stacked pair.
            if bodies.count == 2 {
                if admittedTime == nil {
                    deferredCentroidSpeed = max(deferredCentroidSpeed ?? 0.0, bodyRecords.map { ($0.centroidVelocity[0] * $0.centroidVelocity[0] + $0.centroidVelocity[1] * $0.centroidVelocity[1]).squareRoot() }.max()!)
                    deferredVertexSpeed = max(deferredVertexSpeed ?? 0.0, bodyRecords.map(\.maxVertexSpeed).max()!)
                    if world.pairState(0, 1) == .admitted { admittedTime = world.time }
                }
            }
            let drives = result.segments.reduce(0) { $0 + $1.separationDrives }
            let driveAcc = result.segments.reduce(0.0) { $0 + ($1.separationDrives > 0 && !$1.separationDriveWork.isNaN ? $1.separationDriveWork : 0.0) }
            driveWork += driveAcc
            let contacts = world.retreat.lastReadings.first?.contacts.map { "\($0.source):\($0.force.x),\($0.force.y)" } ?? []
            let rects = world.configuration.windows.map { w -> [Double] in let r = w.rectangle(at: world.time); return [r.left, r.right, r.bottom, r.top] }
            try write(Record(kind: "frame", frame: frame, time: world.time, stopReason: "\(result.stopReason)", splits: result.splits, pieces: result.segments.count,
                             events: newEvents, events1x: names1, match1x: !replay || (names1 == newEvents && timers1 == [state.compressionDuration, state.crowdDuration, state.retreatedDuration]),
                             timers: [state.compressionDuration, state.crowdDuration, state.retreatedDuration], timers1x: timers1,
                             squeeze: state.lastSqueeze, coverage: world.retreat.lastReadings.first?.coverage ?? 0.0, contacts: contacts,
                             windowPairs: (0..<world.externalCount).map { "\(world.pairState(body: 0, external: $0))" },
                             bodyPair: world.bodies.count == 2 ? "\(world.pairState(0, 1))" : nil, windowRects: rects,
                             separationEnergy: world.separationEnergy(positions: world.bodies.map(\.kernel.state.positions)),
                             driveTerms: drives, driveWork: driveAcc,
                             releaseEnergy: result.segments.reduce(0.0) { $0 + $1.releaseEnergy },
                             separationAdmission: result.segments.reduce(0.0) { $0 + $1.separationAdmission },
                             separationRelease: result.segments.reduce(0.0) { $0 + $1.separationRelease },
                             atomic: atomic, crossing: crossing, bodies: bodyRecords, cpuMS: 1000.0 * Double(clock() - clock0) / Double(CLOCKS_PER_SEC),
                             storedStart: storedBefore, stored: storedNow, switchedOff: result.segments.first.map { $0.releaseEnergy + $0.separationRelease } ?? 0.0,
                             holdPieces: result.segments.filter { $0.retreatHolds > 0 }.count))
            if let stop = stopBottom, let r = world.configuration.windows.first?.rectangle(at: world.time), r.bottom <= stop + 1e-12 { break }
            if let after = stopAfterRetreat, let first = trackers.filter({ $0.trigger >= 0 }).map(\.triggerTime).min(), world.time - first >= after - 1e-9 { break }
        }
        let summary = Summary(kind: "summary", mode: mode, frames: framesRun, failedAt: failedAt, failure: failure, splits: totalSplits,
                              events: events2, events1x: events1, firstMismatch1x: replay ? (firstMismatch ?? "identical") : nil,
                              atomicViolations: atomicViolations, crossings: crossings, maxSqueeze: maxSqueeze, maxAreaDeficit: maxDeficit,
                              retreatTime: retreatTime, returnTime: returnTime, layerChangesPerSecond: Double(layerChanges) / (Double(framesRun) * dt),
                              releasePeakVertexSpeed: releaseSpeed, releaseMaxFrameDisplacement: releaseDisplacement, releaseRecoveryTime: recovery,
                              admittedTime: admittedTime, maxCentroidSpeedWhileDeferred: deferredCentroidSpeed, maxVertexSpeedWhileDeferred: deferredVertexSpeed,
                              driveWork: driveWork, meanCPUms: 1000.0 * cpu / Double(max(framesRun, 1)),
                              hold: holdArgument, asset: assetName, holdReleases: trackers.compactMap(\.reading))
        try write(summary)
        handle.closeFile()
        let text = String(data: try encoder.encode(summary), encoding: .utf8)!
        print(text)
    }
}
