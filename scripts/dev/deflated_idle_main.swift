import Foundation

// C2放气态静置振动探针。只读现有内核静态开关，不修改Sources。
//
// 编译：
//   python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o /private/tmp/balloon-c2-probe/idle.swift
//   swiftc -O /private/tmp/balloon-c2-probe/idle.swift -o /private/tmp/balloon-c2-probe/idle
// 运行：
//   /private/tmp/balloon-c2-probe/idle --shape treble --case baseline > treble-baseline.csv
//   /private/tmp/balloon-c2-probe/idle --shapes round,heart,treble,notes,donut,bunny,rabbit-cookie --case baseline > baseline-seven.csv

let c2Display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
let c2Dt = 1.0 / 60.0
let c2StdFrames = 240
let c2EmptyFrames = 480
let c2HoldFrames = 600

struct C2Row {
    let shape: String
    let run: String
    let phase: String
    let frame: Int
    let time: Double
    let centroidX: Double
    let centroidY: Double
    let maxSpeed: Double
    let deformationVelocityRMS: Double
    let deformationSecondDifferenceRMS: Double
    let area: Double
    let lambdaMax: Double
    let selfCrossings: Int
    let clampCount: Int
    let centroidJump: Double
}

struct C2VertexRow {
    let shape: String
    let run: String
    let phase: String
    let frame: Int
    let vertex: Int
    let x: Double
    let y: Double
    let displacementX: Double
    let displacementY: Double
}

struct C2StagePeak {
    let stage: String
    let displacementRMS: Double
    let peakVertexDisplacement: Double
    let frame: Int
    let substep: Int
}

func c2Assets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    return names.sorted().compactMap { name in
        guard name.hasSuffix(".balloonmesh"), let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? BalloonMeshAsset.load(data)
    }
}

func c2ApplyCase(_ name: String) {
    switch name {
    case "baseline": break
    case "membraneBendingOff": PhysicsWorld.membraneBendingScale = 0
    case "neckStretchClampOff": SoftBalloon.neckStretchClamp = .off
    case "selfCCDOff": ContactSolver.selfCCDEnabled = false
    case "diagnosticSelfCollisionOff": ContactSolver.diagnosticSelfCollision = false
    case "selfCollisionUntangleOff": PhysicsWorld.selfCollisionUntangle = false
    case "unfoldOff": PhysicsWorld.unfoldRate = 0
    case "selfCapsuleRadius3mm": PhysicsWorld.selfCapsuleRadius = 0.003
    case "selfSkinHalfMillimeter":
        PhysicsWorld.selfCapsuleRadius = 0.0005
        PhysicsWorld.diagnosticsCapsuleRadius = 0.0005
    default:
        fputs("unknown case: \(name)\n", stderr)
        exit(2)
    }
}

func c2TotalArea(_ body: SoftBalloon) -> Double {
    body.regions.filter { !$0.isThroat }.reduce(0) { $0 + max($1.area, 0) }
}

func c2SelfCrossings(_ body: SoftBalloon) -> Int {
    let minRing = SoftBalloon.foldSelfIntersectionMinRing
    var count = 0
    for loop in body.loopRanges {
        guard loop.count > 2 * minRing + 1 else { continue }
        for a in 0..<loop.count {
            let i = loop.start + a
            if body.regionOfVertex[i] >= 0, body.regions[body.regionOfVertex[i]].name == "nozzle" { continue }
            let a1 = body.positions[i], a2 = body.positions[body.nextVertex[i]]
            for b in (a + 1)..<loop.count {
                let distance = min(b - a, loop.count - (b - a))
                guard distance > minRing else { continue }
                let j = loop.start + b
                if body.regionOfVertex[j] >= 0, body.regions[body.regionOfVertex[j]].name == "nozzle" { continue }
                if PolygonMath.segmentsIntersect(a1, a2, body.positions[j], body.positions[body.nextVertex[j]]) {
                    count += 1
                }
            }
        }
    }
    return count
}

func c2DeformationVelocity(_ body: SoftBalloon) -> (rms: Double, residual: [Vector2]) {
    let totalMass = body.masses.reduce(0, +)
    guard totalMass > 1e-12 else { return (0, []) }
    let (_, vc, omega) = body.rigidVelocity()
    let com = body.centroid
    var residual: [Vector2] = []
    for i in body.positions.indices {
        let r = body.positions[i] - com
        residual.append(body.velocities[i] - vc - Vector2(x: -omega * r.y, y: omega * r.x))
    }
    return (c2RMS(residual, masses: body.masses), residual)
}

func c2RMS(_ values: [Vector2], masses: [Double]) -> Double {
    let m = masses.reduce(0, +)
    guard m > 1e-12 else { return 0 }
    return (zip(values, masses).reduce(0) { $0 + $1.1 * $1.0.dot($1.0) } / m).squareRoot()
}

func c2AlignedDisplacement(_ positions: [Vector2], reference: [Vector2], masses: [Double]) -> [Vector2] {
    guard positions.count == reference.count, positions.count == masses.count else { return [] }
    let mass = masses.reduce(0, +)
    guard mass > 1e-12 else { return [] }
    var pC = Vector2.zero, qC = Vector2.zero
    for i in positions.indices { pC += positions[i] * masses[i]; qC += reference[i] * masses[i] }
    pC *= 1.0 / mass; qC *= 1.0 / mass
    var cross = 0.0, dot = 0.0
    for i in positions.indices {
        let p = positions[i] - pC, q = reference[i] - qC
        cross += masses[i] * (q.x * p.y - q.y * p.x)
        dot += masses[i] * q.dot(p)
    }
    let angle = atan2(cross, dot), c = cos(angle), s = sin(angle)
    var out = Array(repeating: Vector2.zero, count: positions.count)
    var mean = Vector2.zero
    for i in positions.indices {
        let p = positions[i] - pC
        let aligned = qC + Vector2(x: c * p.x + s * p.y, y: -s * p.x + c * p.y)
        out[i] = aligned - reference[i]
        mean += out[i] * masses[i]
    }
    mean *= 1.0 / mass
    return out.map { $0 - mean }
}

func c2Spectrum(_ values: [[Vector2]], dt: Double) -> (frequency: Double, magnitude: Double) {
    guard values.count >= 4, let first = values.first, !first.isEmpty else { return (0, 0) }
    var best = (frequency: 0.0, magnitude: 0.0)
    for k in 1..<(values.count / 2) {
        var power = 0.0
        for vertex in first.indices {
            var reX = 0.0, imX = 0.0, reY = 0.0, imY = 0.0
            for (i, frame) in values.enumerated() {
                let angle = 2.0 * Double.pi * Double(k * i) / Double(values.count)
                reX += frame[vertex].x * cos(angle); imX -= frame[vertex].x * sin(angle)
                reY += frame[vertex].y * cos(angle); imY -= frame[vertex].y * sin(angle)
            }
            power += reX * reX + imX * imX + reY * reY + imY * imY
        }
        let magnitude = power.squareRoot() / Double(values.count)
        if magnitude > best.magnitude { best = (Double(k) / (Double(values.count) * dt), magnitude) }
    }
    return best
}

func c2Run(shape: BalloonShape, run: String, assets: [BalloonMeshAsset]) -> ([C2Row], (Double, Double), [C2VertexRow], [C2StagePeak]) {
    c2ApplyCase(run)
    var settings = PhysicsSettings()
    settings.gravity = 0
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
    var obstacles = ObstacleSnapshot(timestamp: 0, displays: [c2Display], windows: [])
    var snap = world.step(realElapsed: c2Dt, obstacles: obstacles,
                          commands: assets.map { .registerMesh($0) } + [.addBalloon(shape: shape, color: .ice, count: 1)])
    guard let id = snap.balloons.last?.id, let body = world.body(of: id) else { return ([], (0, 0), [], []) }
    world.translate(id: id, by: Vector2(x: 1.15, y: 0.75) - body.centroid)
    world.setVelocity(of: id, .zero)
    var rows: [C2Row] = []
    var holdDisplacementHistory: [[Vector2]] = []
    var holdReference: [Vector2]? = nil
    var holdDisplacements: [[Vector2]] = []
    var vertexRows: [C2VertexRow] = []
    var stageStartPositions = body.positions
    var currentPhase = "startup"
    var currentFrame = 0
    var currentSubstep = 0
    var stagePeakValues: [String: C2StagePeak] = [:]
    SoftBalloon.diagnosticStageHook = { stage, stagedBody in
        guard currentPhase == "hold" else { return }
        if stage == "1预测+膜" {
            stageStartPositions = stagedBody.previousPositions
            currentSubstep += 1
        }
        let displacement = c2AlignedDisplacement(stagedBody.positions, reference: stageStartPositions, masses: stagedBody.masses)
        guard !displacement.isEmpty else { return }
        let rms = c2RMS(displacement, masses: stagedBody.masses)
        let peak = displacement.map { $0.length }.max() ?? 0
        // Keep the frame of the largest cumulative RMS. The vertex peak is
        // reported at that same frame, so the two maxima are not conflated.
        if let old = stagePeakValues[stage], old.displacementRMS >= rms { return }
        stagePeakValues[stage] = C2StagePeak(stage: stage, displacementRMS: rms, peakVertexDisplacement: peak,
                                             frame: currentFrame, substep: currentSubstep)
    }
    defer { SoftBalloon.diagnosticStageHook = nil }
    var previousCentroid = body.centroid
    var previousClamp = 0
    func sample(_ phase: String, _ frame: Int) {
        guard let b = world.body(of: id) else { return }
        let dv = c2DeformationVelocity(b)
        var second = 0.0
        var holdDisplacement: [Vector2]? = nil
        if phase == "hold" {
            if holdReference == nil { holdReference = b.positions }
            let displacement = c2AlignedDisplacement(b.positions, reference: holdReference!, masses: b.masses)
            if holdDisplacementHistory.count >= 2 {
                let delta = zip(displacement, zip(holdDisplacementHistory[holdDisplacementHistory.count - 1], holdDisplacementHistory[holdDisplacementHistory.count - 2])).map {
                    $0.0 - $0.1.0 * 2 + $0.1.1
                }
                second = c2RMS(delta, masses: b.masses)
            }
            holdDisplacementHistory.append(displacement)
            if holdDisplacementHistory.count > 2 { holdDisplacementHistory.removeFirst() }
            holdDisplacement = displacement
        }
        let speed = b.maxSpeed()
        let centroid = b.centroid
        let jump = centroid.distance(to: previousCentroid)
        let clamp = snap.frameDisplacementClampCount
        rows.append(C2Row(shape: shape.rawValue, run: run, phase: phase, frame: frame, time: Double(frame) * c2Dt,
                          centroidX: centroid.x, centroidY: centroid.y, maxSpeed: speed,
                          deformationVelocityRMS: dv.rms, deformationSecondDifferenceRMS: second,
                          area: c2TotalArea(b), lambdaMax: b.edgeLambdas().max() ?? 0,
                          selfCrossings: c2SelfCrossings(b), clampCount: clamp - previousClamp, centroidJump: jump))
        previousCentroid = centroid
        previousClamp = clamp
        if let displacement = holdDisplacement {
            holdDisplacements.append(displacement)
            for i in b.positions.indices {
                vertexRows.append(C2VertexRow(shape: shape.rawValue, run: run, phase: phase, frame: frame, vertex: i,
                                               x: b.positions[i].x, y: b.positions[i].y,
                                               displacementX: displacement[i].x, displacementY: displacement[i].y))
            }
        }
    }
    for frame in 1...c2StdFrames {
        currentPhase = "standard"; currentFrame = frame
        snap = world.step(realElapsed: c2Dt, obstacles: obstacles, commands: frame == 1 ? [.tieNozzle(id: id)] : [])
        sample("standard", frame)
    }
    for frame in 1...c2EmptyFrames {
        currentPhase = "empty"; currentFrame = c2StdFrames + frame
        snap = world.step(realElapsed: c2Dt, obstacles: obstacles, commands: frame == 1 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : [])
        sample("empty", c2StdFrames + frame)
    }
    for frame in 1...c2HoldFrames {
        currentPhase = "hold"; currentFrame = c2StdFrames + c2EmptyFrames + frame
        snap = world.step(realElapsed: c2Dt, obstacles: obstacles, commands: [])
        sample("hold", c2StdFrames + c2EmptyFrames + frame)
    }
    let spectrum = c2Spectrum(holdDisplacements, dt: c2Dt)
    return (rows, spectrum, vertexRows, Array(stagePeakValues.values).sorted { $0.stage < $1.stage })
}

let args = CommandLine.arguments
func c2Option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
let run = c2Option("--case") ?? "baseline"
let shapeNames = (c2Option("--shapes") ?? c2Option("--shape") ?? "treble").split(separator: ",").map(String.init)
let shapeMap: [String: BalloonShape] = ["round": .round, "heart": .heart, "treble": .treble, "notes": .notes,
                                        "donut": .donut, "bunny": .bunny, "rabbit-cookie": .rabbitCookie]
let assets = c2Assets()
let vertexOutput = c2Option("--vertices-out")
let stageOutput = c2Option("--stage-out")
var allVertexRows: [C2VertexRow] = []
var allStagePeaks: [C2StagePeak] = []
print("shape,run,phase,frame,time_s,centroid_x_m,centroid_y_m,max_speed_mps,deformation_velocity_rms_mps,deformation_second_difference_rms_m,area_m2,lambda_max,self_crossings,clamp_count,centroid_jump_m")
for name in shapeNames {
    guard let shape = shapeMap[name] else { fputs("unknown shape: \(name)\n", stderr); exit(2) }
    let (rows, spectrum, vertices, stages) = c2Run(shape: shape, run: run, assets: assets)
    allVertexRows.append(contentsOf: vertices)
    allStagePeaks.append(contentsOf: stages)
    for r in rows {
        print(String(format: "%@,%@,%@,%d,%.6f,%.9f,%.9f,%.9f,%.9f,%.9f,%.9f,%.6f,%d,%d,%.9f",
                    r.shape, r.run, r.phase, r.frame, r.time, r.centroidX, r.centroidY, r.maxSpeed,
                    r.deformationVelocityRMS, r.deformationSecondDifferenceRMS, r.area, r.lambdaMax,
                    r.selfCrossings, r.clampCount, r.centroidJump))
    }
    print(String(format: "SPECTRUM,shape=%@,run=%@,hold_seconds=%.3f,primary_frequency_hz=%.6f,magnitude=%.9f",
                 name, run, Double(c2HoldFrames) * c2Dt, spectrum.0, spectrum.1))
    for s in stages {
        print(String(format: "STAGE,shape=%@,run=%@,stage=%@,max_displacement_rms_m=%.9f,peak_vertex_displacement_m=%.9f,frame=%d,substep=%d",
                     name, run, s.stage, s.displacementRMS, s.peakVertexDisplacement, s.frame, s.substep))
    }
}
if let stageOutput {
    var text = "shape,run,stage,max_displacement_rms_m,peak_vertex_displacement_m,frame,substep\n"
    for s in allStagePeaks {
        text += String(format: "%@,%@,%@,%.9f,%.9f,%d,%d\n", shapeNames.first ?? "", run, s.stage,
                       s.displacementRMS, s.peakVertexDisplacement, s.frame, s.substep)
    }
    try? text.write(toFile: stageOutput, atomically: true, encoding: .utf8)
}
if let vertexOutput {
    var text = "shape,run,phase,frame,vertex,x_m,y_m,aligned_displacement_x_m,aligned_displacement_y_m\n"
    for r in allVertexRows {
        text += String(format: "%@,%@,%@,%d,%d,%.9f,%.9f,%.9f,%.9f\n", r.shape, r.run, r.phase, r.frame, r.vertex,
                       r.x, r.y, r.displacementX, r.displacementY)
    }
    try? text.write(toFile: vertexOutput, atomically: true, encoding: .utf8)
}
