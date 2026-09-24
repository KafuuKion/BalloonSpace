import CryptoKit
import Foundation

// 2.x preview recorder (task V2-PREVIEW). Runs a scene with the data-prototype World (Kernel.swift, World.swift and
// P3ContactMath.swift taken from SOURCE_COMMIT, no friction: mu = 0) and writes a balloon-seq/1 sequence: a JSON manifest
// <out>.json and a float32 little-endian frame file <out>.bin. The product renderer driver (SequenceRenderMain.swift)
// turns the sequence into video frames. Physics runs at the prototype defaults dt = 1/120 s with 2 substeps; every second
// frame is written, so the sequence is 60 frames per second of simulated time.
//
// Frame record (float32): cursorCount (0..2), then 2 cursors of (x, y, kind) with kind 1 grab, 2 move (unused slots 0),
// then per body: fill, flags (bit 0 handled, bit 1 solver stopped), then the vertexCount boundary positions (x, y) in asset
// vertex order (the first vertexCount particles of the Kernel state are the asset boundary vertices).
//
// Bodies as in the phase-2 and P3-B runners: 271 face-only construction with the shared inflation reference, knot distance
// rows only, the normal-state 1.x inertial mass spread over the latex triangle-area shares, air drag 0.5 rho 0.47 A_normal,
// tau 0.04, gravity g * weight / inertia.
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
    let masses: [Double]
    let ratio: Double
    let inertial: Double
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
    var status: [String]
    var cpuSeconds: Double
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
/// at `bottom`.
func assetBody(_ shape: String, state: AssetFrame, assets: String, massDirectory: String, centerX: Double, bottom: Double) throws -> Body {
    let massPath = "\(massDirectory)/\(shape)-standard-mass.json"
    let assetPath = URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh").path
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: massPath))) as! [String: Any]
    let inertial = number(json, "inertial_mass_kg")
    let airDrag = 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * number(json, "normal_net_area_m2")
    let asset = try AssetAdapter.load(URL(fileURLWithPath: assetPath))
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
    return Body(
        kernel: kernel, shape: shape, vertexCount: asset.raw.vertexCount, loopSizes: asset.rings.map(\.count),
        masses: asset.materialMasses.map { $0 * inertial / latexMass }, ratio: number(json, "weight_to_inertia_ratio"), inertial: inertial,
        assetSHA256: try sha256(assetPath), massSHA256: try sha256(massPath)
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

/// One hand of a scene: kind, body (index in its world), press point at t = 0 (the grab point, or the press point of a
/// move), the cursor path from the press point and the release time.
struct HandScript {
    let kind: HandKind
    let world: Int
    let body: Int
    let pressVertex: (Body) -> Int
    let path: (Double) -> Vec2
    let release: Double
}

@main
enum V2SequenceMain {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        guard let assets = argument("--assets"), let massDirectory = argument("--mass-dir"), let output = argument("--output"),
              let scene = argument("--scene") else {
            throw RunError.usage("--assets --mass-dir --output <stem> --scene drop|throw|move|squeeze|stack|inflate|lineup [--commit]")
        }
        let commit = argument("--commit") ?? "working-tree"
        let inputsSHA256 = argument("--inputs-sha256") ?? "unknown"
        let dt = PrototypeDefaults.timeStep
        let substeps = PrototypeDefaults.substeps

        var worlds: [[Body]] = []
        var configurations: [WorldConfiguration] = []
        var offsets: [[Vec2]] = []
        var colors: [[Int]] = []
        var gravity = Vec2(x: 0.0, y: -g)
        var duration = 0.0
        var hands: [HandScript] = []
        var fillSchedule: ((Double) -> Double)?
        var camera: [Double] = [-0.86, -0.10, 1.72, 0.9675]
        var groundY: Double? = 0.0
        var walls: [[Vec2]] = []
        /// Extra ground bands drawn in the render only (the upper row of the lineup).
        var bands: [[Vec2]] = []
        var title = ""
        var caption = ""
        let topVertex: (Body) -> Int = { body in
            (0..<body.vertexCount).max { body.kernel.state.positions[$0].y < body.kernel.state.positions[$1].y }!
        }
        // Screen-like side walls (faces at x = +-0.8 m, as the 1.x display edges of the comparison) for the ground scenes.
        let screenWalls = [wall(face: -0.8, left: true, height: 0.9), wall(face: 0.8, left: false, height: 0.9)]
        func base(walls withWalls: Bool = true) -> WorldConfiguration {
            var c = WorldConfiguration()
            c.ground = Ground(y: 0.0)
            c.diagnostics = .none
            if withWalls { c.obstacles = screenWalls.map { KinematicPolyline(vertices: $0) } }
            return c
        }
        func body(_ shape: String, _ state: AssetFrame = .normal, x: Double, bottom: Double) throws -> Body {
            try assetBody(shape, state: state, assets: assets, massDirectory: massDirectory, centerX: x, bottom: bottom)
        }

        switch scene {
        case "drop":
            // round and notes normal, lowest point 150 mm above the ground, 5 s.
            worlds = [[try body("round", x: -0.35, bottom: 0.15), try body("notes", x: 0.35, bottom: 0.15)]]
            configurations = [base()]
            colors = [[0, 1]]
            duration = 5.0
            title = "round与notes落地静置"
            caption = "round、notes标准态，最低点离地150mm自由下落，5s"
        case "throw":
            // round normal resting on the ground (lowest point 2 h0 up); grabbed at the top vertex at 0.3 s, lifted 0.2 m in
            // 0.5 s, dragged left 0.4 m at 0.5 m/s, then right 0.75 m at 1.5 m/s and released while moving (2.1 s); walls at
            // x = +-0.8 m; 5 s.
            worlds = [[try body("round", x: 0.0, bottom: 2.0 * h0)]]
            configurations = [base()]
            colors = [[0]]
            duration = 5.0
            hands = [HandScript(kind: .grab, world: 0, body: 0, pressVertex: topVertex, path: { t in
                if t < 0.3 { return .zero }
                if t < 0.8 { return Vec2(x: 0.0, y: 0.4 * (t - 0.3)) }
                if t < 1.6 { return Vec2(x: -0.5 * (t - 0.8), y: 0.2) }
                return Vec2(x: -0.4 + 1.5 * (min(t, 2.1) - 1.6), y: 0.2)
            }, release: 2.1)]
            title = "抓住round拖动并甩出"
            caption = "round标准态，抓顶点，上提0.2m、左拖0.4m（0.5m/s）、右甩0.75m（1.5m/s）移动中松手"
        case "move":
            // notes normal on the ground; move (mass-weighted centroid) pressed at the top vertex at 0.3 s, lifted 0.1 m in
            // 0.2 s, +x 0.8 m at 1 m/s, held to 2.0 s, released, 4.5 s.
            worlds = [[try body("notes", x: -0.45, bottom: 2.0 * h0)]]
            configurations = [base()]
            colors = [[1]]
            duration = 4.5
            hands = [HandScript(kind: .move, world: 0, body: 0, pressVertex: topVertex, path: { t in
                if t < 0.3 { return .zero }
                if t < 0.5 { return Vec2(x: 0.0, y: 0.5 * (t - 0.3)) }
                return Vec2(x: 1.0 * (min(t, 1.3) - 0.5), y: 0.1)
            }, release: 2.0)]
            title = "移动notes（1m/s）"
            caption = "notes标准态，移动（质量加权质心）上提0.1m后以1m/s右移0.8m，停0.7s后松手落地"
        case "squeeze":
            // Zero gravity (as the phase-2 squeeze): two round normal 20 mm apart, each grabbed at its outermost outer vertex
            // from t = 0, the targets move 60 mm toward each other over 0.2-0.7 s, hold to 1.7 s, both release, 2.3 s more.
            // During the hold the pair turns about the grab points and rises, after the release both drift up and apart, so
            // the camera is raised 0.24 m to keep the whole run (y 0.25 to 0.91 m) below the title lines; the physics is
            // translation invariant here (no gravity, ground or walls), so the bodies keep their placement.
            gravity = .zero
            groundY = nil
            let a = try body("round", x: -0.15, bottom: 0.25)
            let aBox = bounds(Array(a.kernel.state.positions.prefix(a.vertexCount)))
            var b = try body("round", x: 0.0, bottom: 0.25)
            let bBox = bounds(Array(b.kernel.state.positions.prefix(b.vertexCount)))
            b = try body("round", x: aBox.upper.x + 0.020 + 0.5 * (bBox.upper.x - bBox.lower.x), bottom: 0.25)
            worlds = [[a, b]]
            var c = WorldConfiguration()
            c.diagnostics = .none
            configurations = [c]
            colors = [[0, 3]]
            camera = [-0.86, 0.14, 1.72, 0.9675]
            duration = 4.0
            let leftmost: (Body) -> Int = { body in (0..<body.vertexCount).min { body.kernel.state.positions[$0].x < body.kernel.state.positions[$1].x }! }
            let rightmost: (Body) -> Int = { body in (0..<body.vertexCount).max { body.kernel.state.positions[$0].x < body.kernel.state.positions[$1].x }! }
            hands = [
                HandScript(kind: .grab, world: 0, body: 0, pressVertex: leftmost, path: { t in Vec2(x: 0.060 * min(max(t - 0.2, 0.0) / 0.5, 1.0), y: 0.0) }, release: 1.7),
                HandScript(kind: .grab, world: 0, body: 1, pressVertex: rightmost, path: { t in Vec2(x: -0.060 * min(max(t - 0.2, 0.0) / 0.5, 1.0), y: 0.0) }, release: 1.7)
            ]
            title = "两只round挤压后松手"
            caption = "零重力，两只round标准态相距20mm，t=0起外侧顶点各抓住，0.2至0.7s相向各移60mm，保持到1.7s同时松手"
        case "stack":
            // Two round normal side by side (10 mm apart) on the ground and a third one 50 mm above their tops, centred; all
            // present from t = 0; 5 s.
            let a = try body("round", x: -0.145, bottom: 2.0 * h0)
            let b = try body("round", x: 0.145, bottom: 2.0 * h0)
            let top = max(bounds(a.kernel.state.positions).upper.y, bounds(b.kernel.state.positions).upper.y)
            let c3 = try body("round", x: 0.0, bottom: top + 0.050)
            worlds = [[a, b, c3]]
            configurations = [base()]
            colors = [[0, 2, 1]]
            duration = 5.0
            title = "三只round叠放"
            caption = "两只round标准态并排（间隔10mm）置于地面，第三只在其顶上方50mm居中下落，5s"
        case "inflate":
            // round from the deflated keyframe on the ground; fill 0 -> 0.5 (standard) over 0.3-2.3 s, held to 3.3 s,
            // 0.5 -> 1.0 (max) to 5.3 s, held to 6.3 s, 1.0 -> 0 to 9.3 s, held to 10.5 s.
            worlds = [[try body("round", .deflated, x: 0.0, bottom: 2.0 * h0)]]
            configurations = [base()]
            colors = [[0]]
            duration = 10.5
            fillSchedule = { t in
                func ramp(_ t: Double, _ t0: Double, _ t1: Double, _ f0: Double, _ f1: Double) -> Double {
                    f0 + (f1 - f0) * min(max((t - t0) / (t1 - t0), 0.0), 1.0)
                }
                if t < 3.3 { return ramp(t, 0.3, 2.3, 0.0, 0.5) }
                if t < 6.3 { return ramp(t, 3.3, 5.3, 0.5, 1.0) }
                return ramp(t, 6.3, 9.3, 1.0, 0.0)
            }
            title = "round充放气（放气态→标准→极限→放气）"
            caption = "round从放气态关键帧起在地面上充气：0.3至2.3s充到标准，3.3至5.3s充到极限，6.3至9.3s放回放气态（fill线性斜坡）"
        case "lineup":
            // Seven shapes normal, each in its own World (no walls), lowest point 100 mm above the ground, 4 s. Laid out for the
            // render only in 0.75 m slots, four in the upper row (its ground drawn at y = 0.8 m) and three in the lower row.
            let shapes = ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie"]
            for (k, shape) in shapes.enumerated() {
                worlds.append([try body(shape, x: 0.0, bottom: 0.10)])
                configurations.append(base(walls: false))
                let row = k < 4 ? 0 : 1
                let column = row == 0 ? Double(k) : Double(k - 4) + 0.5
                offsets.append([Vec2(x: -1.125 + 0.75 * column, y: row == 0 ? 0.80 : 0.0)])
                colors.append([k % 7])
            }
            bands = [[Vec2(x: -1.6, y: 0.70), Vec2(x: 1.6, y: 0.70), Vec2(x: 1.6, y: 0.80), Vec2(x: -1.6, y: 0.80)]]
            camera = [-1.5, -0.10, 3.0, 1.60]
            duration = 4.0
            title = "七形状normal落地一览"
            caption = "七个形状标准态各自独立世界，最低点离地100mm下落，4s（两行排布只为出图，上行地面画在0.8m）"
        default:
            throw RunError.usage("unknown scene \(scene)")
        }
        if offsets.isEmpty { offsets = worlds.map { Array(repeating: Vec2.zero, count: $0.count) } }
        if configurations.allSatisfy({ !$0.obstacles.isEmpty }) { walls = screenWalls }

        var states: [World] = []
        for (w, bodies) in worlds.enumerated() {
            states.append(try World(bodies: bodies.map(\.kernel), configuration: configurations[w], weightRatios: bodies.map(\.ratio)))
        }
        // Hands press (the anchor is created and the cursor drawn) at t = 0.3 s, except the squeeze whose two grabs are held
        // from t = 0 (their paths stay at the press point until 0.2 s).
        let pressTime = scene == "squeeze" ? 0.0 : 0.3
        var pressed = Array(repeating: false, count: hands.count)
        var released = Array(repeating: false, count: hands.count)
        var pressPoint = Array(repeating: Vec2.zero, count: hands.count)
        var moveOffset = Array(repeating: Vec2.zero, count: hands.count)
        var stopped = Array(repeating: false, count: worlds.count)

        let formatter = ISO8601DateFormatter()
        var manifest = SeqManifest(
            format: "balloon-seq/1", engine: "v2", scene: scene, title: title,
            caption: caption + (walls.isEmpty ? "" : "，左右墙在±0.8m") + "；μ=0（摩擦未合入），data原型\(commit.prefix(7))", taskID: "V2-PREVIEW", sourceCommit: commit, inputsSHA256: inputsSHA256,
            startedAt: formatter.string(from: Date()), finishedAt: "", frameInterval: 2.0 * dt, frameCount: 0, camera: camera,
            ground: groundY, walls: (walls + bands).map { $0.map { [$0.x, $0.y] } },
            bodies: worlds.enumerated().flatMap { w, bodies in
                bodies.enumerated().map { b, body in
                    SeqBodyInfo(shape: body.shape, color: colors[w][b], vertexCount: body.vertexCount, loopSizes: body.loopSizes, world: w,
                                renderOffset: [offsets[w][b].x, offsets[w][b].y], assetSHA256: body.assetSHA256, massSHA256: body.massSHA256)
                }
            },
            status: Array(repeating: "completed", count: worlds.count), cpuSeconds: 0.0
        )
        FileManager.default.createFile(atPath: output + ".bin", contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output + ".bin"))
        defer { try? handle.close() }
        var cursors: [(Vec2, Int)] = []
        let handBodies = hands.map { [$0.world, $0.body] }
        func writeFrame() {
            var record: [Float] = [Float(cursors.count)]
            for k in 0..<2 {
                if k < cursors.count { record += [Float(cursors[k].0.x), Float(cursors[k].0.y), Float(cursors[k].1)] } else { record += [0, 0, 0] }
            }
            for (w, bodies) in worlds.enumerated() {
                for (b, body) in bodies.enumerated() {
                    let kernel = states[w].bodies[b].kernel
                    let handled = handBodies.indices.contains { handBodies[$0] == [w, b] && pressed[$0] && !released[$0] }
                    record.append(Float(kernel.fill))
                    record.append(Float((handled ? 1 : 0) | (stopped[w] ? 2 : 0)))
                    for p in kernel.state.positions.prefix(body.vertexCount) { record += [Float(p.x), Float(p.y)] }
                }
            }
            record.withUnsafeBufferPointer { handle.write(Data(buffer: $0)) }
            manifest.frameCount += 1
        }
        writeFrame()
        let frames = Int((duration / dt).rounded())
        var cpu = 0.0
        for n in 1...frames {
            let t0 = Double(n - 1) * dt, t1 = Double(n) * dt
            cursors = []
            for (k, hand) in hands.enumerated() {
                let world = hand.world, b = hand.body
                if !pressed[k], t0 >= pressTime - 1e-12 {
                    let current = worlds[world][b]
                    var probe = current
                    probe.kernel = states[world].bodies[b].kernel
                    let vertex = hand.pressVertex(probe)
                    pressPoint[k] = probe.kernel.state.positions[vertex]
                    let anchor = hand.kind == .move
                        ? HandAnchor.move(kernel: probe.kernel, gravity: g)
                        : HandAnchor.grab(kernel: probe.kernel, point: pressPoint[k], gravity: g)
                    moveOffset[k] = anchor.target - pressPoint[k]
                    states[world].beginHand(hand.kind, anchor, body: b)
                    pressed[k] = true
                }
                if pressed[k], !released[k] {
                    if t1 > hand.release + 1e-12 {
                        states[world].endHand(hand.kind, body: b)
                        released[k] = true
                    } else {
                        // Target at the end of this frame (ramp mode: reached at the frame end).
                        let cursor = pressPoint[k] + hand.path(t1)
                        states[world].moveHand(hand.kind, to: cursor + moveOffset[k], body: b)
                        cursors.append((cursor, hand.kind == .grab ? 1 : 2))
                    }
                }
            }
            if let fillSchedule {
                for w in states.indices { for b in states[w].bodies.indices { states[w].setFill(fillSchedule(t1), body: b) } }
            }
            let started = clock()
            for w in states.indices where !stopped[w] {
                let result = states[w].step(dt: dt, substeps: substeps, gravity: gravity)
                if !result.stopReason.isSuccess {
                    stopped[w] = true
                    manifest.status[w] = "stopped:\(result.stopReason.rawValue) at t=\(String(format: "%.4f", t1))s"
                    print("world \(w) stopped: \(result.stopReason.rawValue) at frame \(n)")
                }
            }
            cpu += Double(clock() - started) / Double(CLOCKS_PER_SEC)
            if n % 2 == 0 { writeFrame() }
            if n % 120 == 0 { print("t=\(String(format: "%.2f", t1)) cpu=\(String(format: "%.1f", cpu))s") }
            if stopped.allSatisfy({ $0 }) { break }
        }
        manifest.cpuSeconds = cpu
        manifest.finishedAt = formatter.string(from: Date())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(manifest).write(to: URL(fileURLWithPath: output + ".json"))
        print("DONE scene=\(scene) frames=\(manifest.frameCount) status=\(manifest.status) cpu=\(String(format: "%.1f", cpu))s")
    }
}
