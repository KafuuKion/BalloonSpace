import CryptoKit
import Foundation

// Round-neck batch (RN-2026-09-25) copy of preview-2026-09-25/V2SequenceMain.swift. Only additions: the scene
// `inflate-round` (one round from the deflated keyframe, the inflate protocol of the second batch), the arguments
// --asset-label (named in the title and caption) and the task ID RN-2026-09-25. Everything else is unchanged:
//
// 2.x preview recorder, second batch (task V2-PREVIEW2). Runs a scene with the data-prototype World taken from
// SOURCE_COMMIT (P3-A friction, P3-C1 layers, P3-D1 single-cell gas; no boundary drag) on the SSF-Q67 assets and writes a
// balloon-seq/2 sequence: a JSON manifest <out>.json, a float32 little-endian frame file <out>.bin and a per-frame NDJSON
// reading file <out>.readings.ndjson. Physics runs at the prototype defaults dt = 1/120 s with 2 substeps; every second
// frame is written, so the sequence is 60 frames per second of simulated time.
//
// Frame record (float32): cursorCount (0..2), then 2 cursors of (x, y, kind) with kind 1 grab, 2 move (unused slots 0),
// then per body: fill, flags (bit 0 handled, bit 1 solver stopped), the gas reading pressureDelta (Pa) and n / n_std, then
// the vertexCount boundary positions (x, y) in asset vertex order (the first vertexCount particles of the Kernel state are
// the asset boundary vertices).
//
// Bodies as in the phase-2, P3-B and P3-D1 runners: 271 face-only construction with the shared inflation reference, knot
// distance rows only, the normal-state 1.x inertial mass spread over the latex triangle-area shares, air drag
// 0.5 rho 0.47 A_normal, tau 0.04, gravity g * weight / inertia. Every body is a P3-D1 gas body (registered on the mole path
// at the moles of its start fill, so its masses follow M(n) from the first piece). Friction at the 1.x default sliders:
// body-body mu(80) = 1.0, ground and walls mu(60) = 0.375. Diagnostics: only `segmentState` (the gas and hand readings and
// the area residuals; it feeds back into nothing).
//
// The manifest records the resolved source commit, the SHA-256 of all compiled inputs (from record-v2.sh) and, per body,
// the SHA-256 of the .balloonmesh file and of the mass file it was built from; the renderer refuses a sequence whose
// assets no longer hash the same.

let g = 9.80665
let h0 = SelfContactBarrier.activationDistance

struct Body {
    var kernel: Kernel
    let shape: String
    let vertexCount: Int
    let loopSizes: [Int]
    let ratio: Double
    let assetURL: URL
    let assetSHA256: String
    let massSHA256: String
}

struct SeqBodyInfo: Codable {
    let shape: String
    let color: Int
    let vertexCount: Int
    let loopSizes: [Int]
    let world: Int
    let renderOffset: [Double]
    let assetSHA256: String
    let massSHA256: String
}

struct SeqManifest: Codable {
    let format: String
    let engine: String
    let scene: String
    let title: String
    let caption: String
    let taskID: String
    let sourceCommit: String
    let inputsSHA256: String
    let startedAt: String
    var finishedAt: String
    let frameInterval: Double
    var frameCount: Int
    let camera: [Double]
    let ground: Double?
    let walls: [[[Double]]]
    let bodies: [SeqBodyInfo]
    let balloonFriction: Double
    let windowFriction: Double
    var status: [String]
    var cpuSeconds: Double
    var maxSplits: Int
    var splitSteps: Int
    var maxOuterIterations: Int
}

/// Per written frame: gas readings, area row, hand readings and step statistics since the previous written frame.
struct BodyReading: Codable {
    let moles: Double
    let fill: Double
    let pressureDeltaPa: Double
    let standardRatio: Double
    let limitRatio: Double
    let tied: Bool
    let area: Double
    let areaGoal: Double
    /// -(A - A_goal) / C_A (N/m): the shared-cavity row's constitutive pressure increment (Kernel diagnostics口径).
    let areaPressure: Double
    let inertialMass: Double
}

struct HandReadingOut: Codable {
    let body: Int
    let kind: String
    let force: [Double]
    let forceMagnitude: Double
    let target: [Double]
    let anchor: [Double]
}

struct FrameReading: Codable {
    let frame: Int
    let time: Double
    let bodies: [BodyReading]
    let hands: [HandReadingOut]
    let splits: Int
    let maxOuter: Int
    let segments: Int
    let cpu: Double
}

enum RunError: Error { case usage(String) }

func argument(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func sha256(_ path: String) throws -> String {
    SHA256.hash(data: try Data(contentsOf: URL(fileURLWithPath: path))).map { String(format: "%02x", $0) }.joined()
}

func number(_ json: [String: Any], _ key: String) -> Double { (json[key] as! NSNumber).doubleValue }

func bounds(_ p: [Vec2]) -> (lower: Vec2, upper: Vec2) {
    (Vec2(x: p.map(\.x).min()!, y: p.map(\.y).min()!), Vec2(x: p.map(\.x).max()!, y: p.map(\.y).max()!))
}

/// Asset body whose keyframe `state` is translated so that its bounding box is centred at `centerX` with its lowest point
/// at `bottom`; Kernel fill 0, 0.5 or 1 for the deflated, normal and max keyframe.
func assetBody(_ shape: String, state: AssetFrame, assets: String, massDirectory: String, centerX: Double, bottom: Double) throws -> Body {
    let massPath = "\(massDirectory)/\(shape)-standard-mass.json"
    let assetURL = URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh")
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: massPath))) as! [String: Any]
    let inertial = number(json, "inertial_mass_kg")
    let airDrag = 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * number(json, "normal_net_area_m2")
    let asset = try AssetAdapter.load(assetURL)
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    let latexMass = asset.materialMasses.reduce(0.0, +)
    let box = bounds(asset.materialPositions(for: state))
    let translation = Vec2(x: centerX - 0.5 * (box.lower.x + box.upper.x), y: bottom - box.lower.y)
    var particles = asset.makeMaterialState(frame: state, translation: translation)
    particles.previousPositions = particles.positions
    for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
    particles.velocities = Array(repeating: .zero, count: particles.positions.count)
    var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04))
    kernel.setFill(state == .deflated ? 0.0 : (state == .normal ? 0.5 : 1.0))
    kernel.updateActiveInflationReference()
    return Body(
        kernel: kernel, shape: shape, vertexCount: asset.raw.vertexCount, loopSizes: asset.rings.map(\.count),
        ratio: number(json, "weight_to_inertia_ratio"), assetURL: assetURL,
        assetSHA256: try sha256(assetURL.path), massSHA256: try sha256(massPath)
    )
}

/// Solid rectangle outside the scene: a left wall (face at x, material to the left) or a right wall.
func wall(face x: Double, left: Bool, height: Double) -> [Vec2] {
    let d = left ? -0.2 : 0.2
    let x1 = x + d
    let lo = -0.3, hi = height + 0.3
    // Counter-clockwise.
    return left
        ? [Vec2(x: x1, y: lo), Vec2(x: x, y: lo), Vec2(x: x, y: hi), Vec2(x: x1, y: hi)]
        : [Vec2(x: x, y: lo), Vec2(x: x1, y: lo), Vec2(x: x1, y: hi), Vec2(x: x, y: hi)]
}

/// One hand of a scene: kind, body, press time and press point (chosen on the state at the press), the cursor path from
/// the press point (absolute time) and the release time.
struct HandScript {
    let kind: HandKind
    let body: Int
    let press: Double
    let pressVertex: (Kernel, Int) -> Int
    let path: (Double) -> Vec2
    let release: Double
}

/// A gas command at a time: target and the transition duration it is laid out over (1.x majorChangeTransitionDuration).
struct GasCommand {
    let time: Double
    let target: WorldGasTarget
    let transition: Double
}

@main
enum V2SequenceMain {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        guard let assets = argument("--assets"), let massDirectory = argument("--mass-dir"), let output = argument("--output"),
              let scene = argument("--scene") else {
            throw RunError.usage("--assets --mass-dir --output <stem> --scene squeeze|squeeze-mu0|squeeze-max|inflate|inflate-round [--commit] [--asset-label]")
        }
        let commit = argument("--commit") ?? "working-tree"
        let assetLabel = argument("--asset-label") ?? "SSF-Q67资产"
        let inputsSHA256 = argument("--inputs-sha256") ?? "unknown"
        let dt = PrototypeDefaults.timeStep
        let substeps = PrototypeDefaults.substeps
        var balloonFriction = FrictionCoefficient.mu(slider: 80.0)
        let windowFriction = FrictionCoefficient.mu(slider: 60.0)

        var bodies: [Body] = []
        var colors: [Int] = []
        var gravity = Vec2(x: 0.0, y: -g)
        var duration = 0.0
        var hands: [HandScript] = []
        var gasCommands: [GasCommand] = []
        var tiedAtStart = true
        var camera: [Double] = [-0.86, -0.10, 1.72, 0.9675]
        var groundY: Double? = 0.0
        var walls: [[Vec2]] = []
        var title = ""
        var caption = ""
        func body(_ shape: String, _ state: AssetFrame = .normal, x: Double, bottom: Double) throws -> Body {
            try assetBody(shape, state: state, assets: assets, massDirectory: massDirectory, centerX: x, bottom: bottom)
        }
        let leftmost: (Kernel, Int) -> Int = { k, n in (0..<n).min { k.state.positions[$0].x < k.state.positions[$1].x }! }
        let rightmost: (Kernel, Int) -> Int = { k, n in (0..<n).max { k.state.positions[$0].x < k.state.positions[$1].x }! }
        /// Hand path: 0 until t0, then `stroke` (signed x) linearly over [t0, t1], then held.
        func stroke(_ dx: Double, _ t0: Double, _ t1: Double) -> (Double) -> Vec2 {
            { t in Vec2(x: dx * min(max(t - t0, 0.0) / (t1 - t0), 1.0), y: 0.0) }
        }

        switch scene {
        case "squeeze", "squeeze-mu0":
            // The first-batch squeeze protocol (zero gravity, no ground): two round normal 20 mm apart, each grabbed at its
            // outermost vertex from t = 0, the targets move 60 mm toward each other over 0.2-0.7 s, hold to 1.7 s, both
            // release, 4 s. squeeze-mu0 is the frictionless control of the same run (body-body mu = 0).
            if scene == "squeeze-mu0" { balloonFriction = 0.0 }
            gravity = .zero
            groundY = nil
            let a = try body("round", x: -0.15, bottom: 0.25)
            let aBox = bounds(Array(a.kernel.state.positions.prefix(a.vertexCount)))
            var b = try body("round", x: 0.0, bottom: 0.25)
            let bBox = bounds(Array(b.kernel.state.positions.prefix(b.vertexCount)))
            b = try body("round", x: aBox.upper.x + 0.020 + 0.5 * (bBox.upper.x - bBox.lower.x), bottom: 0.25)
            bodies = [a, b]
            colors = [0, 3]
            // Wider than the first batch: the 1.x pair of the comparison leaves +-0.86 m by the end.
            camera = [-1.0, 0.14, 2.0, 1.125]
            duration = 4.0
            hands = [
                HandScript(kind: .grab, body: 0, press: 0.0, pressVertex: leftmost, path: stroke(0.060, 0.2, 0.7), release: 1.7),
                HandScript(kind: .grab, body: 1, press: 0.0, pressVertex: rightmost, path: stroke(-0.060, 0.2, 0.7), release: 1.7)
            ]
            title = scene == "squeeze" ? "两只round挤压后松手（有摩擦）" : "两只round挤压后松手（μ=0对照）"
            caption = "零重力，两只round标准态相距20mm，t=0起外侧顶点各抓住，0.2至0.7s相向各移60mm，保持到1.7s同时松手"
        case "squeeze-max":
            // High-pressure variant: the same two round placed so that their max keyframes are 20 mm apart, toMax at t = 0
            // (1 s transition, over-inflation recovery off so that they stay at n_max), grabbed at the outermost vertices at
            // 2.0 s, the targets move 60 mm toward each other over 2.2-2.7 s, hold to 3.7 s, both release, 6 s.
            gravity = .zero
            groundY = nil
            let probe = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("round.balloonmesh"))
            let maxBox = bounds(probe.materialPositions(for: .max))
            let maxWidth = maxBox.upper.x - maxBox.lower.x
            let centre = 0.5 * (maxWidth + 0.020)
            bodies = [try body("round", x: -centre, bottom: 0.40), try body("round", x: centre, bottom: 0.40)]
            colors = [0, 3]
            // After the release the pair separates at about 0.25 m/s and drifts down (to y = -0.32 m, x = +-0.96 m by 6 s).
            camera = [-1.2, -0.45, 2.4, 1.35]
            duration = 6.0
            gasCommands = [GasCommand(time: 0.0, target: .maximum, transition: 1.0)]
            hands = [
                HandScript(kind: .grab, body: 0, press: 2.0, pressVertex: leftmost, path: stroke(0.060, 2.2, 2.7), release: 3.7),
                HandScript(kind: .grab, body: 1, press: 2.0, pressVertex: rightmost, path: stroke(-0.060, 2.2, 2.7), release: 3.7)
            ]
            title = "两只round充到极限后挤压（高压）"
            caption = "零重力，两只round标准态出生，t=0起1s内充到极限（极限态间距20mm），2.0s抓外侧顶点，2.2至2.7s相向各移60mm，保持到3.7s同时松手"
        case "inflate-round":
            // RN-2026-09-25: one round from the deflated keyframe on the ground (nozzle open), the inflate protocol of the
            // second batch: toStandard at 0.3 s (2 s), toMax at 3.3 s (2 s), rest at the limit to 7.3 s, toEmpty at 7.3 s
            // (3 s), 11.5 s; over-inflation recovery off; walls at x = +-0.8 m.
            bodies = [try body("round", .deflated, x: 0.0, bottom: 2.0 * h0)]
            colors = [0]
            duration = 11.5
            tiedAtStart = false
            walls = [wall(face: -0.8, left: true, height: 0.9), wall(face: 0.8, left: false, height: 0.9)]
            camera = [-0.62, -0.04, 1.24, 0.8]
            gasCommands = [
                GasCommand(time: 0.3, target: .standard, transition: 2.0),
                GasCommand(time: 3.3, target: .maximum, transition: 2.0),
                GasCommand(time: 7.3, target: .empty, transition: 3.0)
            ]
            title = "round经气嘴充放气：\(assetLabel)"
            caption = "round从放气态关键帧起在地面上（气嘴开），P3-D1真实气量：0.3s起2s充到标准，3.3s起2s充到极限，静置到7.3s，7.3s起3s放空"
        case "inflate":
            // round and notes from the deflated keyframe on the ground (nozzle open), inflated through the nozzle with the
            // P3-D1 gas: toStandard at 0.3 s (2 s), toMax at 3.3 s (2 s), rest at the limit to 7.3 s, toEmpty at 7.3 s (3 s),
            // 11.5 s; over-inflation recovery off; walls at x = +-0.8 m.
            bodies = [try body("round", .deflated, x: -0.38, bottom: 2.0 * h0), try body("notes", .deflated, x: 0.32, bottom: 2.0 * h0)]
            colors = [0, 1]
            duration = 11.5
            tiedAtStart = false
            walls = [wall(face: -0.8, left: true, height: 0.9), wall(face: 0.8, left: false, height: 0.9)]
            gasCommands = [
                GasCommand(time: 0.3, target: .standard, transition: 2.0),
                GasCommand(time: 3.3, target: .maximum, transition: 2.0),
                GasCommand(time: 7.3, target: .empty, transition: 3.0)
            ]
            title = "round与notes经气嘴充放气（放气态→标准→极限→静置→放气）"
            caption = "round、notes从放气态关键帧起在地面上（气嘴开），P3-D1真实气量：0.3s起2s充到标准，3.3s起2s充到极限，静置到7.3s，7.3s起3s放空"
        default:
            throw RunError.usage("unknown scene \(scene)")
        }

        var configuration = WorldConfiguration()
        configuration.diagnostics = WorldDiagnostics(ledger: false, convergedEnergy: false, linearResidual: false, segmentState: true)
        configuration.balloonFriction = balloonFriction
        configuration.windowFriction = windowFriction
        if let groundY { configuration.ground = Ground(y: groundY) }
        configuration.obstacles = walls.map { KinematicPolyline(vertices: $0) }
        var world = try World(bodies: bodies.map(\.kernel), configuration: configuration, weightRatios: bodies.map(\.ratio))
        var settings = WorldGasSettings()
        settings.overInflationRecoverySlider = 0.0
        world.setGasSettings(settings)
        for (b, body) in bodies.enumerated() {
            world.registerGas(body: b, registration: try WorldGasRegistration.load(url: body.assetURL), tied: tiedAtStart, molePath: true)
        }

        var pressed = Array(repeating: false, count: hands.count)
        var released = Array(repeating: false, count: hands.count)
        var pressPoint = Array(repeating: Vec2.zero, count: hands.count)
        var sentGas = Array(repeating: false, count: gasCommands.count)
        var stopped = false

        let formatter = ISO8601DateFormatter()
        let frictionText = balloonFriction > 0 ? "球间μ=\(String(format: "%.3g", balloonFriction))、地面与墙μ=\(String(format: "%.3g", windowFriction))" : "球间μ=0（对照）"
        var manifest = SeqManifest(
            format: "balloon-seq/2", engine: "v2", scene: scene, title: title,
            caption: caption + (walls.isEmpty ? "" : "，左右墙在±0.8m") + "；\(frictionText)，\(assetLabel)，P3-D1气体，data原型\(commit.prefix(7))",
            taskID: scene == "inflate-round" ? "RN-2026-09-25" : "V2-PREVIEW2", sourceCommit: commit, inputsSHA256: inputsSHA256,
            startedAt: formatter.string(from: Date()), finishedAt: "", frameInterval: 2.0 * dt, frameCount: 0, camera: camera,
            ground: groundY, walls: walls.map { $0.map { [$0.x, $0.y] } },
            bodies: bodies.enumerated().map { b, body in
                SeqBodyInfo(shape: body.shape, color: colors[b], vertexCount: body.vertexCount, loopSizes: body.loopSizes, world: 0,
                            renderOffset: [0.0, 0.0], assetSHA256: body.assetSHA256, massSHA256: body.massSHA256)
            },
            balloonFriction: balloonFriction, windowFriction: windowFriction,
            status: ["completed"], cpuSeconds: 0.0, maxSplits: 0, splitSteps: 0, maxOuterIterations: 0
        )
        FileManager.default.createFile(atPath: output + ".bin", contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output + ".bin"))
        defer { try? handle.close() }
        FileManager.default.createFile(atPath: output + ".readings.ndjson", contents: nil)
        let readingHandle = try FileHandle(forWritingTo: URL(fileURLWithPath: output + ".readings.ndjson"))
        defer { try? readingHandle.close() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")

        var cursors: [(Vec2, Int)] = []
        var lastGas: [WorldGasReading] = []
        var lastHands: [WorldHandReading] = []
        var windowSplits = 0, windowOuter = 0, windowSegments = 0, windowCPU = 0.0
        func gasReading(_ b: Int) -> WorldGasReading? { lastGas.first { $0.body == b } }
        func writeFrame() throws {
            var record: [Float] = [Float(cursors.count)]
            for k in 0..<2 {
                if k < cursors.count { record += [Float(cursors[k].0.x), Float(cursors[k].0.y), Float(cursors[k].1)] } else { record += [0, 0, 0] }
            }
            var readings: [BodyReading] = []
            for (b, body) in bodies.enumerated() {
                let kernel = world.bodies[b].kernel
                var handled = false
                for k in hands.indices where hands[k].body == b && pressed[k] && !released[k] { handled = true }
                let cell = world.gas.cell(b)!
                var pressureDelta = cell.map.state(moles: cell.moles).pressure - world.gas.settings.ambientPressure
                if let reading = gasReading(b) { pressureDelta = reading.pressureDelta }
                record.append(Float(kernel.fill))
                record.append(Float((handled ? 1 : 0) | (stopped ? 2 : 0)))
                record.append(Float(pressureDelta))
                record.append(Float(cell.moles / cell.standardMoles))
                for p in kernel.state.positions.prefix(body.vertexCount) { record += [Float(p.x), Float(p.y)] }
                let area = Geometry.netArea(positions: kernel.state.positions, rings: kernel.reference.rings)
                readings.append(BodyReading(
                    moles: cell.moles, fill: kernel.fill, pressureDeltaPa: pressureDelta, standardRatio: cell.moles / cell.standardMoles,
                    limitRatio: cell.moles / cell.limitMoles, tied: cell.tied, area: area, areaGoal: kernel.areaGoal,
                    areaPressure: -(area - kernel.areaGoal) / kernel.parameters.areaCompliance, inertialMass: cell.inertialMass))
            }
            record.withUnsafeBufferPointer { handle.write(Data(buffer: $0)) }
            let handOut = lastHands.map { r in
                HandReadingOut(body: r.body, kind: r.kind == .grab ? "grab" : "move", force: [r.total.x, r.total.y], forceMagnitude: r.total.length,
                               target: [r.target.x, r.target.y], anchor: [r.anchor.x, r.anchor.y])
            }
            var line = try encoder.encode(FrameReading(frame: manifest.frameCount, time: world.time, bodies: readings, hands: handOut,
                                                       splits: windowSplits, maxOuter: windowOuter, segments: windowSegments, cpu: windowCPU))
            line.append(0x0A)
            readingHandle.write(line)
            windowSplits = 0; windowOuter = 0; windowSegments = 0; windowCPU = 0.0
            manifest.frameCount += 1
        }
        try writeFrame()
        let frames = Int((duration / dt).rounded())
        var cpu = 0.0
        for n in 1...frames {
            let t0 = Double(n - 1) * dt, t1 = Double(n) * dt
            cursors = []
            for (k, command) in gasCommands.enumerated() where !sentGas[k] && t0 >= command.time - 1e-12 {
                var s = world.gas.settings
                s.majorChangeTransitionDuration = command.transition
                world.setGasSettings(s)
                for b in bodies.indices { world.gasRamp(body: b, to: command.target) }
                sentGas[k] = true
            }
            for (k, hand) in hands.enumerated() {
                let b = hand.body
                if !pressed[k], t0 >= hand.press - 1e-12 {
                    let kernel = world.bodies[b].kernel
                    let vertex = hand.pressVertex(kernel, bodies[b].vertexCount)
                    pressPoint[k] = kernel.state.positions[vertex]
                    world.beginHand(hand.kind, HandAnchor.grab(kernel: kernel, point: pressPoint[k], gravity: g), body: b)
                    pressed[k] = true
                }
                if pressed[k], !released[k] {
                    if t1 > hand.release + 1e-12 {
                        world.endHand(hand.kind, body: b)
                        released[k] = true
                    } else {
                        // Target at the end of this frame (ramp mode: reached at the frame end).
                        let cursor = pressPoint[k] + hand.path(t1)
                        world.moveHand(hand.kind, to: cursor, body: b)
                        cursors.append((cursor, hand.kind == .grab ? 1 : 2))
                    }
                }
            }
            let started = clock()
            if !stopped {
                let result = world.step(dt: dt, substeps: substeps, gravity: gravity)
                if !result.stopReason.isSuccess {
                    stopped = true
                    manifest.status = ["stopped:\(result.stopReason.rawValue) at t=\(String(format: "%.4f", t1))s"]
                    print("world stopped: \(result.stopReason.rawValue) at frame \(n)")
                }
                if let last = result.segments.last {
                    if let gas = last.gas { lastGas = gas.readings }
                    lastHands = last.handReadings
                }
                let outer = result.segments.map(\.outer.count).max() ?? 0
                windowSplits += result.splits
                windowOuter = max(windowOuter, outer)
                windowSegments += result.segments.count
                manifest.maxSplits = max(manifest.maxSplits, result.splits)
                manifest.maxOuterIterations = max(manifest.maxOuterIterations, outer)
                if result.splits > 0 { manifest.splitSteps += 1 }
            }
            let used = Double(clock() - started) / Double(CLOCKS_PER_SEC)
            cpu += used
            windowCPU += used
            if n % 2 == 0 { try writeFrame() }
            if n % 120 == 0 { print("t=\(String(format: "%.2f", t1)) cpu=\(String(format: "%.1f", cpu))s") }
            if stopped { break }
        }
        manifest.cpuSeconds = cpu
        manifest.finishedAt = formatter.string(from: Date())
        let manifestEncoder = JSONEncoder()
        manifestEncoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try manifestEncoder.encode(manifest).write(to: URL(fileURLWithPath: output + ".json"))
        print("DONE scene=\(scene) frames=\(manifest.frameCount) status=\(manifest.status) cpu=\(String(format: "%.1f", cpu))s splitSteps=\(manifest.splitSteps) maxOuter=\(manifest.maxOuterIterations)")
    }
}
