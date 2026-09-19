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

/// 每帧`world.step`的墙钟耗时，µs（`--timing-out`）。
struct C2TimingRow {
    let shape: String
    let run: String
    let phase: String
    let frame: Int
    let microseconds: Double
}

/// hold段逐子步的自碰撞屏障出力统计（`--barrier-out`）。
/// 每行是一个子步：屏障真的出力（pen<0）的候选数、其中`r > g`的数目，以及环距、r、dist、g的分布，
/// 再加上同一子步「2接触后」相对子步起点的最大顶点位移与那个顶点是否就在屏障出力的顶点集里。
struct C2BarrierRow {
    let frame: Int
    let substep: Int
    let penetratingCount: Int
    let radiusExceedsGoalCount: Int
    let noGoalCount: Int
    let ringMin: Int
    let ringMax: Int
    let radiusMean: Double
    let radiusMax: Double
    let distanceMean: Double
    let goalGapMean: Double
    let goalGapMax: Double
    let contactPeakDisplacement: Double
    let contactPeakVertex: Int
    let peakVertexIsPushed: Bool
    /// 按「接触间距目标是否大过目标形状自身的间距」分成两类，各自的穿透量合计与峰值、环距均值。
    /// 只数候选个数不够：`r <= g` 那一类多半是环距小、半径本来就只有球间口径3 mm的浅接触，
    /// 出力很小；真正把顶点推开的是 `r > g` 那一类。
    let exceedsPenetrationSum: Double
    let exceedsPenetrationMax: Double
    let exceedsRingMean: Double
    let otherPenetrationSum: Double
    let otherPenetrationMax: Double
    let otherRingMean: Double
    /// 环距>=`selfRadiusFarRing`（26）那一档，也就是屏障半径已经吃满16 mm的候选：个数与它们的目标形状间距均值。
    let thickShellCount: Int
    let thickShellGoalGapMean: Double
    let thickShellRadiusMean: Double
    /// 不在同一条环上的候选（`ringDistance`返回`Int.max`）：环距过渡直接吃满，半径恒为16 mm。
    let crossLoopCount: Int
    let crossLoopGoalGapMean: Double
}

func c2Percentile(_ sorted: [Double], _ q: Double) -> Double {
    guard !sorted.isEmpty else { return 0 }
    if sorted.count == 1 { return sorted[0] }
    let pos = q * Double(sorted.count - 1)
    let lo = Int(pos.rounded(.down)), hi = Swift.min(lo + 1, sorted.count - 1)
    return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - Double(lo))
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
    // C2修法的A/B：关掉「接触间距不超过目标形状间距」这条封顶，回到改前行为（见`ContactSolver.selfGoalGapBound`）
    case "selfGoalGapBoundOff": ContactSolver.selfGoalGapBound = false
    // 诊断（a1的那一档）：把`rSpacing`的下限去掉，只留`g × 份额`。
    // 用来回答「剩下的那点颤动是不是这条下限与放气目标之间的残余冲突」。
    // a5起`selfContactGapFloor = 0`的含义改成了「用球间胶囊半径3 mm」（见那里的注释），
    // 所以这一档要取一个**接近零的正数**才是原来的意思，不能再写0。
    case "gapFloorZero": ContactSolver.selfContactGapFloor = 1e-9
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

struct C2RunResult {
    var rows: [C2Row] = []
    var spectrum: (Double, Double) = (0, 0)
    var vertexRows: [C2VertexRow] = []
    var stagePeaks: [C2StagePeak] = []
    var timingRows: [C2TimingRow] = []
    var barrierRows: [C2BarrierRow] = []
}

func c2Run(shape: BalloonShape, run: String, assets: [BalloonMeshAsset],
           collectBarrier: Bool) -> C2RunResult {
    c2ApplyCase(run)
    var settings = PhysicsSettings()
    settings.gravity = 0
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
    var obstacles = ObstacleSnapshot(timestamp: 0, displays: [c2Display], windows: [])
    var snap = world.step(realElapsed: c2Dt, obstacles: obstacles,
                          commands: assets.map { .registerMesh($0) } + [.addBalloon(shape: shape, color: .ice, count: 1)])
    guard let id = snap.balloons.last?.id, let body = world.body(of: id) else { return C2RunResult() }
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
    var barrierRows: [C2BarrierRow] = []
    // 本子步屏障出力的候选：顶点号与逐候选的环距、r、dist、g
    var barrierVertices: Set<Int> = []
    var barrierRing: [Int] = []
    var barrierRadius: [Double] = []
    var barrierDistance: [Double] = []
    var barrierGoalGap: [Double] = []
    var barrierNoGoal = 0
    func c2FlushBarrier(contactPeak: Double, contactPeakVertex: Int) {
        guard collectBarrier, !barrierRadius.isEmpty else { return }
        let n = Double(barrierRadius.count)
        var exceeds = 0
        var ePenSum = 0.0, ePenMax = 0.0, eRing = 0.0, eRingN = 0
        var oPenSum = 0.0, oPenMax = 0.0, oRing = 0.0, oCount = 0, oRingN = 0
        var thickCount = 0, thickGap = 0.0, thickRadius = 0.0
        var crossCount = 0, crossGap = 0.0
        var ringFinite = 0
        for i in barrierRadius.indices {
            if barrierRing[i] == Int.max {
                crossCount += 1
                if barrierGoalGap[i] >= 0 { crossGap += barrierGoalGap[i] }
            } else {
                ringFinite += 1
            }
            if barrierRing[i] >= 26 {
                thickCount += 1
                thickRadius += barrierRadius[i]
                if barrierGoalGap[i] >= 0 { thickGap += barrierGoalGap[i] }
            }
            // 屏障的穿透量：pen = dist - r，这里记它的绝对值（出力时 dist < r）
            let pen = Swift.max(barrierRadius[i] - barrierDistance[i], 0)
            if barrierGoalGap[i] >= 0 && barrierRadius[i] > barrierGoalGap[i] {
                exceeds += 1
                ePenSum += pen; ePenMax = Swift.max(ePenMax, pen)
                if barrierRing[i] != Int.max { eRing += Double(barrierRing[i]); eRingN += 1 }
            } else {
                oCount += 1
                oPenSum += pen; oPenMax = Swift.max(oPenMax, pen)
                if barrierRing[i] != Int.max { oRing += Double(barrierRing[i]); oRingN += 1 }
            }
        }
        barrierRows.append(C2BarrierRow(
            frame: currentFrame, substep: currentSubstep,
            penetratingCount: barrierRadius.count,
            radiusExceedsGoalCount: exceeds,
            noGoalCount: barrierNoGoal,
            ringMin: barrierRing.min() ?? 0,
            ringMax: barrierRing.filter { $0 != Int.max }.max() ?? -1,
            radiusMean: barrierRadius.reduce(0, +) / n, radiusMax: barrierRadius.max() ?? 0,
            distanceMean: barrierDistance.reduce(0, +) / n,
            goalGapMean: barrierGoalGap.filter { $0 >= 0 }.reduce(0, +) / Swift.max(n - Double(barrierNoGoal), 1),
            goalGapMax: barrierGoalGap.max() ?? -1,
            contactPeakDisplacement: contactPeak, contactPeakVertex: contactPeakVertex,
            peakVertexIsPushed: barrierVertices.contains(contactPeakVertex),
            exceedsPenetrationSum: ePenSum, exceedsPenetrationMax: ePenMax,
            exceedsRingMean: eRingN > 0 ? eRing / Double(eRingN) : -1,
            otherPenetrationSum: oPenSum, otherPenetrationMax: oPenMax,
            otherRingMean: oRingN > 0 ? oRing / Double(oRingN) : -1,
            thickShellCount: thickCount,
            thickShellGoalGapMean: thickCount > 0 ? thickGap / Double(thickCount) : -1,
            thickShellRadiusMean: thickCount > 0 ? thickRadius / Double(thickCount) : -1,
            crossLoopCount: crossCount,
            crossLoopGoalGapMean: crossCount > 0 ? crossGap / Double(crossCount) : -1))
    }
    if collectBarrier {
        ContactSolver.diagnosticSelfBarrierHook = { ring, radius, distance, goalGap, vertex, edge0, edge1 in
            guard currentPhase == "hold" else { return }
            barrierVertices.insert(vertex)
            barrierVertices.insert(edge0)
            barrierVertices.insert(edge1)
            barrierRing.append(ring)
            barrierRadius.append(radius)
            barrierDistance.append(distance)
            barrierGoalGap.append(goalGap)
            if goalGap < 0 { barrierNoGoal += 1 }
        }
    }
    defer { ContactSolver.diagnosticSelfBarrierHook = nil }
    SoftBalloon.diagnosticStageHook = { stage, stagedBody in
        guard currentPhase == "hold" else { return }
        if stage == "1预测+膜" {
            stageStartPositions = stagedBody.previousPositions
            currentSubstep += 1
            barrierVertices.removeAll(keepingCapacity: true)
            barrierRing.removeAll(keepingCapacity: true)
            barrierRadius.removeAll(keepingCapacity: true)
            barrierDistance.removeAll(keepingCapacity: true)
            barrierGoalGap.removeAll(keepingCapacity: true)
            barrierNoGoal = 0
        }
        let displacement = c2AlignedDisplacement(stagedBody.positions, reference: stageStartPositions, masses: stagedBody.masses)
        guard !displacement.isEmpty else { return }
        let rms = c2RMS(displacement, masses: stagedBody.masses)
        let lengths = displacement.map { $0.length }
        let peak = lengths.max() ?? 0
        if stage == "2接触后", collectBarrier {
            let peakVertex = lengths.firstIndex(of: peak) ?? -1
            c2FlushBarrier(contactPeak: peak, contactPeakVertex: peakVertex)
        }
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
    // 每帧`world.step`的墙钟耗时。只量`step`本身，探针自己的采样与谱计算不算进去。
    var timingRows: [C2TimingRow] = []
    func timedStep(_ phase: String, _ frame: Int, _ commands: [WorldCommand]) {
        let t0 = ProcessInfo.processInfo.systemUptime
        snap = world.step(realElapsed: c2Dt, obstacles: obstacles, commands: commands)
        let t1 = ProcessInfo.processInfo.systemUptime
        timingRows.append(C2TimingRow(shape: shape.rawValue, run: run, phase: phase, frame: frame,
                                      microseconds: (t1 - t0) * 1e6))
    }
    for frame in 1...c2StdFrames {
        currentPhase = "standard"; currentFrame = frame
        timedStep("standard", frame, frame == 1 ? [.tieNozzle(id: id)] : [])
        sample("standard", frame)
    }
    for frame in 1...c2EmptyFrames {
        currentPhase = "empty"; currentFrame = c2StdFrames + frame
        timedStep("empty", c2StdFrames + frame, frame == 1 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : [])
        sample("empty", c2StdFrames + frame)
    }
    for frame in 1...c2HoldFrames {
        currentPhase = "hold"; currentFrame = c2StdFrames + c2EmptyFrames + frame
        timedStep("hold", c2StdFrames + c2EmptyFrames + frame, [])
        sample("hold", c2StdFrames + c2EmptyFrames + frame)
    }
    let spectrum = c2Spectrum(holdDisplacements, dt: c2Dt)
    return C2RunResult(rows: rows, spectrum: spectrum, vertexRows: vertexRows,
                       stagePeaks: Array(stagePeakValues.values).sorted { $0.stage < $1.stage },
                       timingRows: timingRows, barrierRows: barrierRows)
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
// 第二轮 A/B（2026-09-19，只写现有 static，不新增旗子；不给就是产品默认）：
// --ccdring N   `ContactSolver.selfCCDMinRing`（CCD／带符号内外判定／兜底夹持的最小环距，默认8）
// --goalfrac X  `ContactSolver.selfGoalGapFraction`（接触间距在目标形状间距 g 里占的份额，默认1.0）
// --gapfloor X  `ContactSolver.selfContactGapFloor`（`rSpacing`的下限兼近端起步值，默认0 即球间胶囊
//               半径3 mm；给`0.00054117715158862284`就是两层乳胶厚度那一档）
if let v = c2Option("--ccdring").flatMap(Int.init) { ContactSolver.selfCCDMinRing = v }
if let v = c2Option("--goalfrac").flatMap(Double.init) { ContactSolver.selfGoalGapFraction = v }
if let v = c2Option("--gapfloor").flatMap(Double.init) { ContactSolver.selfContactGapFloor = v }
let vertexOutput = c2Option("--vertices-out")
let stageOutput = c2Option("--stage-out")
let timingOutput = c2Option("--timing-out")
let barrierOutput = c2Option("--barrier-out")
var allVertexRows: [C2VertexRow] = []
var allStagePeaks: [C2StagePeak] = []
var allTimingRows: [C2TimingRow] = []
var allBarrierRows: [C2BarrierRow] = []
print("shape,run,phase,frame,time_s,centroid_x_m,centroid_y_m,max_speed_mps,deformation_velocity_rms_mps,deformation_second_difference_rms_m,area_m2,lambda_max,self_crossings,clamp_count,centroid_jump_m")
for name in shapeNames {
    guard let shape = shapeMap[name] else { fputs("unknown shape: \(name)\n", stderr); exit(2) }
    let result = c2Run(shape: shape, run: run, assets: assets, collectBarrier: barrierOutput != nil)
    let rows = result.rows, spectrum = result.spectrum, stages = result.stagePeaks
    allVertexRows.append(contentsOf: result.vertexRows)
    allStagePeaks.append(contentsOf: stages)
    allTimingRows.append(contentsOf: result.timingRows)
    allBarrierRows.append(contentsOf: result.barrierRows)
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
    // 每帧`step`耗时：逐phase的中位数、p99、均值（µs）。不同场景的负载不同，这几个数只能同场景比。
    for phase in ["standard", "empty", "hold"] {
        let values = result.timingRows.filter { $0.phase == phase }.map { $0.microseconds }.sorted()
        guard !values.isEmpty else { continue }
        print(String(format: "TIMING,shape=%@,run=%@,phase=%@,frames=%d,median_us=%.3f,p99_us=%.3f,mean_us=%.3f,max_us=%.3f",
                     name, run, phase, values.count, c2Percentile(values, 0.5), c2Percentile(values, 0.99),
                     values.reduce(0, +) / Double(values.count), values.last ?? 0))
    }
    // 屏障出力统计：hold段全部子步合计。`radius_exceeds_goal`就是「接触间距目标大过形状目标自身间距」的候选数。
    if !result.barrierRows.isEmpty {
        let total = result.barrierRows.reduce(0) { $0 + $1.penetratingCount }
        let exceeds = result.barrierRows.reduce(0) { $0 + $1.radiusExceedsGoalCount }
        let noGoal = result.barrierRows.reduce(0) { $0 + $1.noGoalCount }
        let pushedPeak = result.barrierRows.filter { $0.peakVertexIsPushed }.count
        let peaks = result.barrierRows.map { $0.contactPeakDisplacement }.sorted()
        let ePen = result.barrierRows.reduce(0.0) { $0 + $1.exceedsPenetrationSum }
        let oPen = result.barrierRows.reduce(0.0) { $0 + $1.otherPenetrationSum }
        let eMax = result.barrierRows.map { $0.exceedsPenetrationMax }.max() ?? 0
        let oMax = result.barrierRows.map { $0.otherPenetrationMax }.max() ?? 0
        print(String(format: "BARRIER,shape=%@,run=%@,substeps_with_barrier=%d,penetrating_candidates=%d,radius_exceeds_goal=%d,no_goal=%d,peak_vertex_pushed_substeps=%d,contact_peak_median_m=%.9f,contact_peak_max_m=%.9f",
                     name, run, result.barrierRows.count, total, exceeds, noGoal, pushedPeak,
                     c2Percentile(peaks, 0.5), peaks.last ?? 0))
        print(String(format: "BARRIERPEN,shape=%@,run=%@,exceeds_pen_sum_m=%.6f,exceeds_pen_max_m=%.9f,other_pen_sum_m=%.6f,other_pen_max_m=%.9f,exceeds_share_of_pen=%.4f",
                     name, run, ePen, eMax, oPen, oMax, ePen + oPen > 0 ? ePen / (ePen + oPen) : 0))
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
if let timingOutput {
    var text = "shape,run,phase,frame,step_us\n"
    for r in allTimingRows {
        text += String(format: "%@,%@,%@,%d,%.3f\n", r.shape, r.run, r.phase, r.frame, r.microseconds)
    }
    try? text.write(toFile: timingOutput, atomically: true, encoding: .utf8)
}
if let barrierOutput {
    var text = "frame,substep,penetrating_candidates,radius_exceeds_goal,no_goal,ring_min,ring_max,radius_mean_m,radius_max_m,distance_mean_m,goal_gap_mean_m,goal_gap_max_m,contact_peak_displacement_m,contact_peak_vertex,peak_vertex_pushed,exceeds_pen_sum_m,exceeds_pen_max_m,exceeds_ring_mean,other_pen_sum_m,other_pen_max_m,other_ring_mean,thick_shell_count,thick_shell_goal_gap_mean_m,thick_shell_radius_mean_m,cross_loop_count,cross_loop_goal_gap_mean_m\n"
    for r in allBarrierRows {
        text += "\(r.frame),\(r.substep),\(r.penetratingCount),\(r.radiusExceedsGoalCount),\(r.noGoalCount),"
        text += "\(r.ringMin),\(r.ringMax),\(r.radiusMean),\(r.radiusMax),\(r.distanceMean),"
        text += "\(r.goalGapMean),\(r.goalGapMax),\(r.contactPeakDisplacement),\(r.contactPeakVertex),"
        text += "\(r.peakVertexIsPushed ? 1 : 0),\(r.exceedsPenetrationSum),\(r.exceedsPenetrationMax),"
        text += "\(r.exceedsRingMean),\(r.otherPenetrationSum),\(r.otherPenetrationMax),\(r.otherRingMean),"
        text += "\(r.thickShellCount),\(r.thickShellGoalGapMean),\(r.thickShellRadiusMean),"
        text += "\(r.crossLoopCount),\(r.crossLoopGoalGapMean)\n"
    }
    try? text.write(toFile: barrierOutput, atomically: true, encoding: .utf8)
}
if let vertexOutput {
    var text = "shape,run,phase,frame,vertex,x_m,y_m,aligned_displacement_x_m,aligned_displacement_y_m\n"
    for r in allVertexRows {
        text += String(format: "%@,%@,%@,%d,%d,%.9f,%.9f,%.9f,%.9f\n", r.shape, r.run, r.phase, r.frame, r.vertex,
                       r.x, r.y, r.displacementX, r.displacementY)
    }
    try? text.write(toFile: vertexOutput, atomically: true, encoding: .utf8)
}
