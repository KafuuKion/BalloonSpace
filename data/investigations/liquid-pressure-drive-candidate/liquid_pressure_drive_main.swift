import Foundation

// 调查候选：donut的直接相邻link用液面水头加膜平衡压差水头选方向。
// 喉道link完整保留现行液面、堰高与截面分支。本方法只存在于派生amalgam，不进入产品源码。
extension GasNetwork {
    @discardableResult
    func probePressureDrivenTransferLiquid(dt: Double, env: GasEnvironment) -> Bool {
        if !GasNetwork.liquidFlowBetweenChambers || links.isEmpty { return false }
        let g = env.gravity.length
        if g <= 0 { return false }
        if !mixtures.contains(where: { $0.liquidVolume > 0 }) { return false }
        let down = env.gravity * (1.0 / g)
        let tensionScale = SoftnessMapping.tensionScale(50)
        var level = [Int: Double]()
        var totalHead = [Int: Double]()
        for ci in chamberIndices {
            let region = balloon.regions[ci]
            let surfaceLevel: Double
            if let surface = balloon.liquidSurface(region: region, down: down) {
                surfaceLevel = surface.level
            } else {
                surfaceLevel = region.vertexIDs.map { -balloon.positions[$0].dot(down) }.min() ?? 0
            }
            level[ci] = surfaceLevel
            let pressure = region.equilibriumPressure(env: env, law: law, tensionScale: tensionScale)
            totalHead[ci] = surfaceLevel + pressure / (PhysicsConstants.waterDensity * g)
        }
        var moved = false
        for link in links {
            guard let la = level[link.chamberA], let lb = level[link.chamberB],
                  let ha = totalHead[link.chamberA], let hb = totalHead[link.chamberB] else { continue }
            let hi: Int
            let lo: Int
            let head: Double
            let gap: Double
            if let ti = link.throat {
                // 未验证喉道压力水头，本候选保持产品现行分支原样。
                if la == lb { continue }
                hi = la > lb ? link.chamberA : link.chamberB
                lo = la > lb ? link.chamberB : link.chamberA
                let throat = balloon.regions[ti]
                let width = 2.0 * max(throat.area, 0) / max(throat.perimeter, 1e-9)
                gap = Double.pi * width * throat.depth() / 4.0
                let sill = throat.vertexIDs.map { -balloon.positions[$0].dot(down) }.min() ?? -Double.infinity
                head = max(la, lb) - max(min(la, lb), sill)
            } else {
                if ha == hb { continue }
                hi = ha > hb ? link.chamberA : link.chamberB
                lo = ha > hb ? link.chamberB : link.chamberA
                head = abs(ha - hb)
                let ra = balloon.regions[link.chamberA]
                let rb = balloon.regions[link.chamberB]
                let small = ra.area <= rb.area ? ra : rb
                let width = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
                gap = Double.pi * width * min(ra.meanDepth(), rb.meanDepth()) / 4.0
            }
            if mixtures[hi].liquidVolume <= 0 || gap <= 0 || head <= 0 { continue }
            var dv = orificeDischargeCoefficient * gap * (2.0 * g * head).squareRoot() * dt
            dv = min(dv, 0.25 * mixtures[hi].liquidVolume)
            let destination = balloon.regions[lo]
            let maximumArea = destination.deflatedArea * law.lambdaMax * law.lambdaMax
            dv = min(dv, max(destination.volume(area: maximumArea) - mixtures[lo].liquidVolume, 0))
            if dv <= 0 { continue }
            mixtures[hi].liquidVolume -= dv
            mixtures[lo].liquidVolume += dv
            moved = true
        }
        return moved
    }
}

// C8水球重量形变基线。由scripts/dev/amalgamate.py与BalloonCore合并后用swiftc -O编译。
// 每次只跑一个形状，stdout写JSON，stderr保留PhysicsWorld的不可恢复复位日志。

struct WeightShapeFrame {
    var loops: [[Vector2]]
    var contactVertices: [Int]
}

struct WeightShapeMetric: Codable {
    var liquidML: Double
    var mainWidthMM: Double
    var mainHeightMM: Double
    var mainHeightWidthRatio: Double
    var silhouetteAreaCM2: Double
    var bottomContactSpanMM: Double
    var bottomContactVertices: Int
    var centroidYMM: Double
}

struct DeformationMetric: Codable {
    var meanRMSMPS: Double
    var peakRMSMPS: Double
    var peakVertexMPS: Double
    var areaRangePercent: Double
    var aspectRangePercent: Double
}

struct WeightShapeResult: Codable {
    var shape: String
    var head: String
    var boardWidthM: Double
    var boardHeightM: Double
    var gravityRampSeconds: Double
    var touchTimeSeconds: Double
    var postTouchSeconds: Double
    var mainBodyDefinition: String
    var initial: WeightShapeMetric
    var touch: WeightShapeMetric
    var final: WeightShapeMetric
    var zeroGravityFinal: WeightShapeMetric
    var finalLastSecond: DeformationMetric
    var zeroGravityLastSecond: DeformationMetric
    var image: String
}

let probeBoard = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
let probeObstacles = ObstacleSnapshot(timestamp: 0, displays: [probeBoard], windows: [])
let probeTallObstacles = ObstacleSnapshot(timestamp: 0,
    displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 40, height: 700))], windows: [])

func probeLoadMeshes() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
    return names.sorted().compactMap { name in
        guard name.hasSuffix(".balloonmesh"),
              let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? BalloonMeshAsset.load(data)
    }
}

func probeSettings(gravity: Double) -> PhysicsSettings {
    var settings = PhysicsSettings()
    settings.gravity = gravity
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    settings.overInflationRecoverySlider = 0
    settings.maxBalloonCount = 1
    settings.retreatBehindEnabled = false
    settings.retreatFrontEnabled = false
    return settings
}

/// 两组都先在零重力下把标准气态静置3秒。换水之前只做一次初始摆位与清速度。
/// 实验组随后用真实applySettings把重力目标切回默认值，沿用产品规定的0.5秒过渡。
func probeMakeWorld(shape: BalloonShape) -> (PhysicsWorld, BalloonID) {
    let world = PhysicsWorld(settings: probeSettings(gravity: 0), rng: RandomSource(seed: 7))
    var commands = probeLoadMeshes().map { WorldCommand.registerMesh($0) }
    commands.append(.addBalloon(shape: shape, color: .ice, count: 1))
    var snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeTallObstacles, commands: commands)
    let id = snapshot.balloons.last!.id
    for _ in 0..<180 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeTallObstacles, commands: [])
    }
    let body = world.body(of: id)!
    world.translate(id: id, by: Vector2(x: 1.2, y: 1.25) - body.centroid)
    world.setVelocity(of: id, .zero)
    return (world, id)
}

func probeFrame(_ body: SoftBalloon, _ snapshot: BalloonSnapshot) -> WeightShapeFrame {
    let loops = body.loopRanges.map { r in
        (r.start..<(r.start + r.count)).map { body.positions[$0] }
    }
    let contacts = snapshot.contactNormals.compactMap { c -> Int? in
        guard c.windowID == nil, c.normal.y > 0.5 else { return nil }
        return c.vertex
    }
    return WeightShapeFrame(loops: loops, contactVertices: contacts)
}

func probeArea(_ body: SoftBalloon) -> Double {
    abs(body.loopRanges.reduce(0.0) { sum, r in
        let points = (r.start..<(r.start + r.count)).map { body.positions[$0] }
        return sum + PolygonMath.signedArea(points)
    })
}

/// 主体包含耳朵等非气嘴附肢。气嘴用现有rootA/rootB切开外环，剔除经过lip的那一段弧。
func probeMainBounds(_ body: SoftBalloon) -> (width: Double, height: Double) {
    var mainIndices = Array(0..<body.vertexCount)
    if let nozzle = body.nozzle,
       nozzle.rootA >= 0, nozzle.rootB >= 0,
       nozzle.rootA < body.vertexCount, nozzle.rootB < body.vertexCount,
       body.loopOfVertex[nozzle.rootA] == body.loopOfVertex[nozzle.rootB] {
        func forwardArc(from start: Int, through end: Int) -> [Int] {
            var out = [start]
            var cursor = start
            while cursor != end && out.count <= body.vertexCount {
                cursor = body.nextVertex[cursor]
                out.append(cursor)
            }
            return out
        }
        let arcAB = forwardArc(from: nozzle.rootA, through: nozzle.rootB)
        let arcBA = forwardArc(from: nozzle.rootB, through: nozzle.rootA)
        let nozzleArc = arcAB.contains(nozzle.lipA) || arcAB.contains(nozzle.lipB) ? arcAB : arcBA
        let excluded = Set(nozzleArc.dropFirst().dropLast())
        mainIndices = mainIndices.filter { !excluded.contains($0) }
    }
    let used = mainIndices.map { body.positions[$0] }
    let xs = used.map(\.x), ys = used.map(\.y)
    return ((xs.max() ?? 0) - (xs.min() ?? 0), (ys.max() ?? 0) - (ys.min() ?? 0))
}

func probeMetric(_ body: SoftBalloon, _ gas: GasNetwork, _ snapshot: BalloonSnapshot) -> WeightShapeMetric {
    let bounds = probeMainBounds(body)
    let bottom = snapshot.contactNormals.compactMap { c -> Double? in
        guard c.windowID == nil, c.normal.y > 0.5, c.vertex >= 0, c.vertex < body.vertexCount else { return nil }
        return body.positions[c.vertex].x
    }
    let span = bottom.isEmpty ? 0 : (bottom.max()! - bottom.min()!)
    return WeightShapeMetric(
        liquidML: gas.totalLiquidVolume * 1e6,
        mainWidthMM: bounds.width * 1000,
        mainHeightMM: bounds.height * 1000,
        mainHeightWidthRatio: bounds.height / max(bounds.width, 1e-12),
        silhouetteAreaCM2: probeArea(body) * 1e4,
        bottomContactSpanMM: span * 1000,
        bottomContactVertices: bottom.count,
        centroidYMM: body.centroid.y * 1000)
}

/// 去掉质量加权质心平移及最佳拟合刚体角速度之后的残余速度。
func probeDeformationVelocity(_ body: SoftBalloon) -> (rms: Double, peak: Double) {
    var mass = 0.0
    var center = Vector2.zero
    var meanVelocity = Vector2.zero
    for i in 0..<body.vertexCount {
        let m = body.masses[i]
        mass += m
        center += body.positions[i] * m
        meanVelocity += body.velocities[i] * m
    }
    guard mass > 1e-18 else { return (0, 0) }
    center = center * (1.0 / mass)
    meanVelocity = meanVelocity * (1.0 / mass)
    var inertia = 0.0
    var angularMomentum = 0.0
    for i in 0..<body.vertexCount {
        let r = body.positions[i] - center
        let v = body.velocities[i] - meanVelocity
        inertia += body.masses[i] * r.lengthSquared
        angularMomentum += body.masses[i] * r.cross(v)
    }
    let omega = inertia > 1e-18 ? angularMomentum / inertia : 0
    var weightedSquared = 0.0
    var peak = 0.0
    for i in 0..<body.vertexCount {
        let r = body.positions[i] - center
        let rigid = meanVelocity + Vector2(x: -omega * r.y, y: omega * r.x)
        let residual = (body.velocities[i] - rigid).length
        weightedSquared += body.masses[i] * residual * residual
        peak = max(peak, residual)
    }
    return ((weightedSquared / mass).squareRoot(), peak)
}

struct ProbeTailSample {
    var rms: Double
    var peak: Double
    var area: Double
    var aspect: Double
}

func probeTailMetric(_ samples: [ProbeTailSample]) -> DeformationMetric {
    let rms = samples.map(\.rms)
    let areas = samples.map(\.area)
    let aspects = samples.map(\.aspect)
    func rangePercent(_ values: [Double]) -> Double {
        guard let lo = values.min(), let hi = values.max() else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        return (hi - lo) / max(abs(mean), 1e-12) * 100
    }
    return DeformationMetric(
        meanRMSMPS: rms.reduce(0, +) / Double(max(rms.count, 1)),
        peakRMSMPS: rms.max() ?? 0,
        peakVertexMPS: samples.map(\.peak).max() ?? 0,
        areaRangePercent: rangePercent(areas),
        aspectRangePercent: rangePercent(aspects))
}

func probeSnapshot(_ world: PhysicsWorld, _ id: BalloonID, _ snapshot: WorldSnapshot) -> BalloonSnapshot {
    snapshot.balloons.first(where: { $0.id == id })!
}

func probeRunExperiment(shape: BalloonShape) -> (WeightShapeMetric, WeightShapeMetric, WeightShapeMetric,
                                                       WeightShapeFrame, WeightShapeFrame, WeightShapeFrame,
                                                       Double, DeformationMetric) {
    let (world, id) = probeMakeWorld(shape: shape)
    let body = world.body(of: id)!
    let gas = world.gasNetwork(of: id)!
    var gravitySettings = probeSettings(gravity: PhysicsConstants.standardGravity)
    gravitySettings.majorChangeTransitionDuration = 0.5
    var snapshot = world.step(realElapsed: 0, obstacles: probeObstacles,
                              commands: [.setGas(id: id, species: .liquidWater), .tieNozzle(id: id),
                                         .applySettings(gravitySettings)])
    let initialBalloon = probeSnapshot(world, id, snapshot)
    let initialMetric = probeMetric(body, gas, initialBalloon)
    let initialFrame = probeFrame(body, initialBalloon)
    var touchMetric: WeightShapeMetric? = nil
    var touchFrame: WeightShapeFrame? = nil
    var touchTime = 0.0
    var frame = 0
    while touchMetric == nil && frame < 600 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        frame += 1
        let balloon = probeSnapshot(world, id, snapshot)
        if balloon.contactNormals.contains(where: { $0.windowID == nil && $0.normal.y > 0.5 }) {
            touchTime = Double(frame) / 60.0
            touchMetric = probeMetric(body, gas, balloon)
            touchFrame = probeFrame(body, balloon)
        }
    }
    guard let measuredTouch = touchMetric, let measuredTouchFrame = touchFrame else {
        fatalError("\(shape.rawValue) did not reach the bottom boundary in 10 seconds")
    }
    var tail: [ProbeTailSample] = []
    for postFrame in 1...600 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        if postFrame > 540 {
            let deform = probeDeformationVelocity(body)
            let bounds = probeMainBounds(body)
            tail.append(ProbeTailSample(rms: deform.rms, peak: deform.peak, area: probeArea(body),
                                        aspect: bounds.height / max(bounds.width, 1e-12)))
        }
    }
    let finalBalloon = probeSnapshot(world, id, snapshot)
    return (initialMetric, measuredTouch, probeMetric(body, gas, finalBalloon),
            initialFrame, measuredTouchFrame, probeFrame(body, finalBalloon), touchTime, probeTailMetric(tail))
}

func probeRunZeroGravity(shape: BalloonShape, seconds: Double) -> (WeightShapeMetric, WeightShapeFrame, DeformationMetric) {
    let (world, id) = probeMakeWorld(shape: shape)
    let body = world.body(of: id)!
    let gas = world.gasNetwork(of: id)!
    var snapshot = world.step(realElapsed: 0, obstacles: probeObstacles,
                              commands: [.setGas(id: id, species: .liquidWater), .tieNozzle(id: id)])
    let frames = Int((seconds * 60).rounded())
    var tail: [ProbeTailSample] = []
    for f in 1...frames {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        if f > max(frames - 60, 0) {
            let deform = probeDeformationVelocity(body)
            let bounds = probeMainBounds(body)
            tail.append(ProbeTailSample(rms: deform.rms, peak: deform.peak, area: probeArea(body),
                                        aspect: bounds.height / max(bounds.width, 1e-12)))
        }
    }
    let balloon = probeSnapshot(world, id, snapshot)
    return (probeMetric(body, gas, balloon), probeFrame(body, balloon), probeTailMetric(tail))
}

func probeXML(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
}

func probeSVGPath(_ frame: WeightShapeFrame, panel: Int, scale: Double, center: Vector2) -> String {
    let panelX = Double(panel) * 320
    func map(_ point: Vector2) -> (Double, Double) {
        (panelX + 160 + (point.x - center.x) * scale, 180 - (point.y - center.y) * scale)
    }
    var d = ""
    for loop in frame.loops where !loop.isEmpty {
        let first = map(loop[0])
        d += String(format: "M %.3f %.3f ", first.0, first.1)
        for point in loop.dropFirst() {
            let q = map(point)
            d += String(format: "L %.3f %.3f ", q.0, q.1)
        }
        d += "Z "
    }
    return d
}

func probeWriteSVG(frames: [WeightShapeFrame], labels: [String], path: String) throws {
    let allPoints = frames.flatMap(\.loops).flatMap { $0 }
    let globalWidth = frames.flatMap { frame -> [Double] in
        let points = frame.loops.flatMap { $0 }
        guard !points.isEmpty else { return [] }
        return [(points.map(\.x).max()! - points.map(\.x).min()!)]
    }.max() ?? 1
    let globalHeight = frames.flatMap { frame -> [Double] in
        let points = frame.loops.flatMap { $0 }
        guard !points.isEmpty else { return [] }
        return [(points.map(\.y).max()! - points.map(\.y).min()!)]
    }.max() ?? 1
    _ = allPoints
    let scale = min(260 / max(globalWidth, 1e-9), 260 / max(globalHeight, 1e-9))
    var svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1280\" height=\"400\" viewBox=\"0 0 1280 400\">\n"
    svg += "<rect width=\"1280\" height=\"400\" fill=\"#f7f9fc\"/>\n"
    for (index, frame) in frames.enumerated() {
        let points = frame.loops.flatMap { $0 }
        let center = Vector2(x: 0.5 * ((points.map(\.x).min() ?? 0) + (points.map(\.x).max() ?? 0)),
                             y: 0.5 * ((points.map(\.y).min() ?? 0) + (points.map(\.y).max() ?? 0)))
        svg += "<rect x=\"\(index * 320 + 8)\" y=\"8\" width=\"304\" height=\"384\" rx=\"8\" fill=\"white\" stroke=\"#d8dee9\"/>\n"
        svg += "<text x=\"\(index * 320 + 160)\" y=\"32\" text-anchor=\"middle\" font-family=\"-apple-system,sans-serif\" font-size=\"16\" fill=\"#263241\">\(probeXML(labels[index]))</text>\n"
        let d = probeSVGPath(frame, panel: index, scale: scale, center: center)
        svg += "<path d=\"\(d)\" fill=\"#76b7e5\" fill-opacity=\"0.62\" fill-rule=\"evenodd\" stroke=\"#1e4f73\" stroke-width=\"2\"/>\n"
        for vertex in frame.contactVertices where vertex >= 0 {
            var offset = 0
            var point: Vector2? = nil
            for loop in frame.loops {
                if vertex >= offset && vertex < offset + loop.count { point = loop[vertex - offset]; break }
                offset += loop.count
            }
            if let point {
                let qx = Double(index) * 320 + 160 + (point.x - center.x) * scale
                let qy = 180 - (point.y - center.y) * scale
                svg += String(format: "<circle cx=\"%.3f\" cy=\"%.3f\" r=\"4\" fill=\"#d73a49\"/>\n", qx, qy)
            }
        }
        svg += "<text x=\"\(index * 320 + 160)\" y=\"375\" text-anchor=\"middle\" font-family=\"-apple-system,sans-serif\" font-size=\"12\" fill=\"#667085\">同一比例，红点为底边接触顶点</text>\n"
    }
    svg += "</svg>\n"
    try svg.write(toFile: path, atomically: true, encoding: .utf8)
}

struct ChamberAccountingRow: Codable {
    var name: String
    var kind: String
    var volumeModel: String
    var liquidVolumeM3: Double
    var moles: Double
    var areaM2: Double
    var liquidOnlyAreaM2: Double
    var targetAreaM2: Double?
    var volumeAtAreaM3: Double
    var equilibriumPressurePa: Double
}

struct ChamberAccountingState: Codable {
    var name: String
    var totalLiquidVolumeM3: Double
    var chamberAreaSumM2: Double
    var chamberLiquidOnlyAreaSumM2: Double
    var chamberTargetAreaSumM2: Double
    var chamberVolumeAtAreaSumM3: Double
    var regions: [ChamberAccountingRow]
}

struct ChamberAccountingResult: Codable {
    var shape: String
    var head: String
    var touchTimeSeconds: Double
    var states: [ChamberAccountingState]
}

struct PressureTransferChamber: Codable {
    var index: Int
    var name: String
    var liquidBeforeM3: Double
    var liquidAfterM3: Double
    var deltaLiquidM3: Double
    var liquidLevelM: Double
    var surfaceMeanDepthM: Double
    var surfaceMinimumM: Double
    var surfaceMaximumM: Double
    var cachedChamberPressurePa: Double
    var equilibriumPressurePa: Double
}

struct PressureTransferLink: Codable {
    var index: Int
    var chamberA: Int
    var chamberB: Int
    var chamberAName: String
    var chamberBName: String
    var throatName: String?
    var sharedVertexCount: Int
    var sharedChordM: Double?
    var levelAM: Double
    var levelBM: Double
    var cachedPressureAPa: Double
    var cachedPressureBPa: Double
    var equilibriumPressureAPa: Double
    var equilibriumPressureBPa: Double
    var selectedUpstream: Int
    var selectedDownstream: Int
    var hydraulicWidthM: Double
    var channelDepthM: Double
    var gapAreaM2: Double
    var sillM: Double?
    var headM: Double
    var rawTransferM3: Double
    var upstreamInventoryCapM3: Double
    var downstreamCapacityCapM3: Double
    var predictedAppliedTransferM3: Double
}

struct PressureTransferResult: Codable {
    var shape: String
    var head: String
    var touchTimeSeconds: Double
    var transferDtSeconds: Double
    var gravityMPS2: Double
    var transferReturnedMoved: Bool
    var totalLiquidBeforeM3: Double
    var totalLiquidAfterM3: Double
    var chambers: [PressureTransferChamber]
    var links: [PressureTransferLink]
}

struct CandidatePressureLink: Codable {
    var index: Int
    var chamberA: Int
    var chamberB: Int
    var chamberAName: String
    var chamberBName: String
    var levelAM: Double
    var levelBM: Double
    var equilibriumPressureAPa: Double
    var equilibriumPressureBPa: Double
    var totalHeadAM: Double
    var totalHeadBM: Double
    var driveAToBPa: Double
    var selectedUpstream: Int
    var selectedDownstream: Int
    var predictedTransferM3: Double
}

struct CandidateFrozenResult: Codable {
    var shape: String
    var head: String
    var touchTimeSeconds: Double
    var transferDtSeconds: Double
    var totalLiquidBeforeM3: Double
    var totalLiquidAfterM3: Double
    var transferReturnedMoved: Bool
    var links: [CandidatePressureLink]
    var chamberDeltasM3: [Double]
}

struct CandidateDynamicResult: Codable {
    var shape: String
    var head: String
    var touchTimeSeconds: Double
    var initial: WeightShapeMetric
    var touch: WeightShapeMetric
    var final: WeightShapeMetric
    var zeroGravityFinal: WeightShapeMetric
    var finalLastSecond: DeformationMetric
    var zeroGravityLastSecond: DeformationMetric
    var finalAccounting: ChamberAccountingState
    var image: String
}

func probeChamberState(name: String, world: PhysicsWorld, id: BalloonID) -> ChamberAccountingState {
    let body = world.body(of: id)!
    let gas = world.gasNetwork(of: id)!
    let env = world.currentEnvironment
    let law = probeSettings(gravity: 0).latex.law
    let tensionScale = SoftnessMapping.tensionScale(50)
    let rows = body.regions.map { region in
        ChamberAccountingRow(
            name: region.name,
            kind: region.kind.rawValue,
            volumeModel: region.volumeModel.rawValue,
            liquidVolumeM3: region.liquidVolume,
            moles: region.moles,
            areaM2: region.area,
            liquidOnlyAreaM2: region.liquidOnlyArea,
            targetAreaM2: region.targetArea,
            volumeAtAreaM3: region.volume(),
            equilibriumPressurePa: region.equilibriumPressure(env: env, law: law, tensionScale: tensionScale))
    }
    let chambers = body.regions.filter { !$0.isThroat }
    return ChamberAccountingState(
        name: name,
        totalLiquidVolumeM3: gas.totalLiquidVolume,
        chamberAreaSumM2: chambers.reduce(0) { $0 + $1.area },
        chamberLiquidOnlyAreaSumM2: chambers.reduce(0) { $0 + $1.liquidOnlyArea },
        chamberTargetAreaSumM2: chambers.reduce(0) { $0 + ($1.targetArea ?? 0) },
        chamberVolumeAtAreaSumM3: chambers.reduce(0) { $0 + $1.volume() },
        regions: rows)
}

/// 与主基线完全相同的donut场景，只增加四个时点的逐腔读数。
func probeRunChamberAccounting(head: String) -> ChamberAccountingResult {
    let shape = BalloonShape.donut
    let (world, id) = probeMakeWorld(shape: shape)
    var gravitySettings = probeSettings(gravity: PhysicsConstants.standardGravity)
    gravitySettings.majorChangeTransitionDuration = 0.5
    var snapshot = world.step(realElapsed: 0, obstacles: probeObstacles,
                              commands: [.setGas(id: id, species: .liquidWater), .tieNozzle(id: id),
                                         .applySettings(gravitySettings)])
    var states = [probeChamberState(name: "initial", world: world, id: id)]
    var touchTime = 0.0
    for frame in 1...600 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        let balloon = probeSnapshot(world, id, snapshot)
        if balloon.contactNormals.contains(where: { $0.windowID == nil && $0.normal.y > 0.5 }) {
            touchTime = Double(frame) / 60.0
            states.append(probeChamberState(name: "touch", world: world, id: id))
            break
        }
    }
    for _ in 0..<600 {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
    }
    states.append(probeChamberState(name: "final", world: world, id: id))

    let (control, controlID) = probeMakeWorld(shape: shape)
    _ = control.step(realElapsed: 0, obstacles: probeObstacles,
                     commands: [.setGas(id: controlID, species: .liquidWater), .tieNozzle(id: controlID)])
    for _ in 0..<Int(((touchTime + 10) * 60).rounded()) {
        _ = control.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
    }
    states.append(probeChamberState(name: "zeroGravityFinal", world: control, id: controlID))
    return ChamberAccountingResult(shape: shape.rawValue, head: head, touchTimeSeconds: touchTime, states: states)
}

/// 与主基线完全相同的donut场景。保存final后只调用一次腔间液体转移，
/// 不再推进膜、接触或气嘴，用逐link预测量与逐腔净变化检查现行液面规则的方向。
func probeRunPressureTransfer(head: String) -> PressureTransferResult {
    let shape = BalloonShape.donut
    let (world, id) = probeMakeWorld(shape: shape)
    var gravitySettings = probeSettings(gravity: PhysicsConstants.standardGravity)
    gravitySettings.majorChangeTransitionDuration = 0.5
    var snapshot = world.step(realElapsed: 0, obstacles: probeObstacles,
                              commands: [.setGas(id: id, species: .liquidWater), .tieNozzle(id: id),
                                         .applySettings(gravitySettings)])
    var touchTime = 0.0
    for frame in 1...600 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        let balloon = probeSnapshot(world, id, snapshot)
        if balloon.contactNormals.contains(where: { $0.windowID == nil && $0.normal.y > 0.5 }) {
            touchTime = Double(frame) / 60.0
            break
        }
    }
    for _ in 0..<600 {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
    }

    let body = world.body(of: id)!
    let gas = world.gasNetwork(of: id)!
    let env = world.currentEnvironment
    let gravityMagnitude = env.gravity.length
    let down = env.gravity * (1.0 / gravityMagnitude)
    let law = probeSettings(gravity: 0).latex.law
    let tensionScale = SoftnessMapping.tensionScale(50)
    let dt = 1.0 / 240.0
    let before = gas.mixtures.map(\.liquidVolume)

    var surface = [Int: (level: Double, meanDepth: Double, hMin: Double, hMax: Double)]()
    for ci in gas.chamberIndices {
        let region = body.regions[ci]
        if let value = body.liquidSurface(region: region, down: down) {
            surface[ci] = value
        } else {
            let level = region.vertexIDs.map { -body.positions[$0].dot(down) }.min() ?? 0
            surface[ci] = (level, region.meanDepth(), level, level)
        }
    }
    let equilibrium = body.regions.map {
        $0.equilibriumPressure(env: env, law: law, tensionScale: tensionScale)
    }

    // 逐link复算现行transferLiquid的单步方向和限幅。liquids按link顺序更新，
    // 因而预测值与随后唯一一次真实调用具有相同的顺序语义。
    var predictedLiquids = before
    var linkRows = [PressureTransferLink]()
    for (index, link) in gas.links.enumerated() {
        let ra = body.regions[link.chamberA]
        let rb = body.regions[link.chamberB]
        let la = surface[link.chamberA]!.level
        let lb = surface[link.chamberB]!.level
        let hi = la > lb ? link.chamberA : link.chamberB
        let lo = la > lb ? link.chamberB : link.chamberA
        let shared = Array(Set(ra.vertexIDs).intersection(Set(rb.vertexIDs))).sorted()
        var chord: Double? = nil
        if shared.count >= 2 {
            var maximum = 0.0
            for i in 0..<(shared.count - 1) {
                for j in (i + 1)..<shared.count {
                    maximum = max(maximum, (body.positions[shared[i]] - body.positions[shared[j]]).length)
                }
            }
            chord = maximum
        }

        let width: Double
        let depth: Double
        let gap: Double
        var sill: Double? = nil
        if let ti = link.throat {
            let throat = body.regions[ti]
            width = 2.0 * max(throat.area, 0) / max(throat.perimeter, 1e-9)
            depth = throat.depth()
            gap = Double.pi * width * depth / 4.0
            sill = throat.vertexIDs.map { -body.positions[$0].dot(down) }.min()
        } else {
            let small = ra.area <= rb.area ? ra : rb
            width = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
            depth = min(ra.meanDepth(), rb.meanDepth())
            gap = Double.pi * width * depth / 4.0
        }
        let effectiveLowLevel = max(min(la, lb), sill ?? -Double.infinity)
        let headDifference = max(max(la, lb) - effectiveLowLevel, 0)
        let raw = la == lb || predictedLiquids[hi] <= 0 || gap <= 0 || headDifference <= 0
            ? 0
            : gas.orificeDischargeCoefficient * gap * (2.0 * gravityMagnitude * headDifference).squareRoot() * dt
        let inventoryCap = 0.25 * predictedLiquids[hi]
        let lowRegion = body.regions[lo]
        let maximumArea = lowRegion.deflatedArea * law.lambdaMax * law.lambdaMax
        let capacityCap = max(lowRegion.volume(area: maximumArea) - predictedLiquids[lo], 0)
        let applied = min(raw, inventoryCap, capacityCap)
        if applied > 0 {
            predictedLiquids[hi] -= applied
            predictedLiquids[lo] += applied
        }
        linkRows.append(PressureTransferLink(
            index: index,
            chamberA: link.chamberA,
            chamberB: link.chamberB,
            chamberAName: ra.name,
            chamberBName: rb.name,
            throatName: link.throat.map { body.regions[$0].name },
            sharedVertexCount: shared.count,
            sharedChordM: chord,
            levelAM: la,
            levelBM: lb,
            cachedPressureAPa: gas.chamberPressures[link.chamberA],
            cachedPressureBPa: gas.chamberPressures[link.chamberB],
            equilibriumPressureAPa: equilibrium[link.chamberA],
            equilibriumPressureBPa: equilibrium[link.chamberB],
            selectedUpstream: hi,
            selectedDownstream: lo,
            hydraulicWidthM: width,
            channelDepthM: depth,
            gapAreaM2: gap,
            sillM: sill,
            headM: headDifference,
            rawTransferM3: raw,
            upstreamInventoryCapM3: inventoryCap,
            downstreamCapacityCapM3: capacityCap,
            predictedAppliedTransferM3: applied))
    }

    let moved = gas.transferLiquid(dt: dt, env: env)
    let after = gas.mixtures.map(\.liquidVolume)
    let chamberRows = gas.chamberIndices.map { ci in
        let region = body.regions[ci]
        let s = surface[ci]!
        return PressureTransferChamber(
            index: ci,
            name: region.name,
            liquidBeforeM3: before[ci],
            liquidAfterM3: after[ci],
            deltaLiquidM3: after[ci] - before[ci],
            liquidLevelM: s.level,
            surfaceMeanDepthM: s.meanDepth,
            surfaceMinimumM: s.hMin,
            surfaceMaximumM: s.hMax,
            cachedChamberPressurePa: gas.chamberPressures[ci],
            equilibriumPressurePa: equilibrium[ci])
    }
    return PressureTransferResult(
        shape: shape.rawValue,
        head: head,
        touchTimeSeconds: touchTime,
        transferDtSeconds: dt,
        gravityMPS2: gravityMagnitude,
        transferReturnedMoved: moved,
        totalLiquidBeforeM3: before.reduce(0, +),
        totalLiquidAfterM3: after.reduce(0, +),
        chambers: chamberRows,
        links: linkRows)
}

func probeRunFrozenCandidate(head: String) -> CandidateFrozenResult {
    let (world, id) = probeMakeWorld(shape: .donut)
    var gravitySettings = probeSettings(gravity: PhysicsConstants.standardGravity)
    gravitySettings.majorChangeTransitionDuration = 0.5
    var snapshot = world.step(realElapsed: 0, obstacles: probeObstacles,
                              commands: [.setGas(id: id, species: .liquidWater), .tieNozzle(id: id),
                                         .applySettings(gravitySettings)])
    var touchTime = 0.0
    for frame in 1...600 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        let balloon = probeSnapshot(world, id, snapshot)
        if balloon.contactNormals.contains(where: { $0.windowID == nil && $0.normal.y > 0.5 }) {
            touchTime = Double(frame) / 60.0
            break
        }
    }
    for _ in 0..<600 {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
    }
    let body = world.body(of: id)!
    let gas = world.gasNetwork(of: id)!
    let env = world.currentEnvironment
    let g = env.gravity.length
    let down = env.gravity * (1.0 / g)
    let tensionScale = SoftnessMapping.tensionScale(50)
    let dt = 1.0 / 240.0
    var level = [Int: Double]()
    var pressure = [Int: Double]()
    for ci in gas.chamberIndices {
        let region = body.regions[ci]
        level[ci] = body.liquidSurface(region: region, down: down)?.level
            ?? region.vertexIDs.map { -body.positions[$0].dot(down) }.min() ?? 0
        pressure[ci] = region.equilibriumPressure(env: env, law: gas.law, tensionScale: tensionScale)
    }
    var predicted = gas.mixtures.map(\.liquidVolume)
    var links = [CandidatePressureLink]()
    for (index, link) in gas.links.enumerated() {
        let la = level[link.chamberA]!, lb = level[link.chamberB]!
        let pa = pressure[link.chamberA]!, pb = pressure[link.chamberB]!
        let ha = la + pa / (PhysicsConstants.waterDensity * g)
        let hb = lb + pb / (PhysicsConstants.waterDensity * g)
        let hi = ha > hb ? link.chamberA : link.chamberB
        let lo = ha > hb ? link.chamberB : link.chamberA
        let headDifference = abs(ha - hb)
        let ra = body.regions[link.chamberA], rb = body.regions[link.chamberB]
        let small = ra.area <= rb.area ? ra : rb
        let width = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
        let gap = Double.pi * width * min(ra.meanDepth(), rb.meanDepth()) / 4.0
        var transfer = gas.orificeDischargeCoefficient * gap * (2.0 * g * headDifference).squareRoot() * dt
        transfer = min(transfer, 0.25 * predicted[hi])
        let destination = body.regions[lo]
        let maximumArea = destination.deflatedArea * gas.law.lambdaMax * gas.law.lambdaMax
        transfer = min(transfer, max(destination.volume(area: maximumArea) - predicted[lo], 0))
        if transfer > 0 {
            predicted[hi] -= transfer
            predicted[lo] += transfer
        }
        links.append(CandidatePressureLink(
            index: index, chamberA: link.chamberA, chamberB: link.chamberB,
            chamberAName: ra.name, chamberBName: rb.name,
            levelAM: la, levelBM: lb, equilibriumPressureAPa: pa, equilibriumPressureBPa: pb,
            totalHeadAM: ha, totalHeadBM: hb,
            driveAToBPa: PhysicsConstants.waterDensity * g * (ha - hb),
            selectedUpstream: hi, selectedDownstream: lo, predictedTransferM3: transfer))
    }
    let before = gas.mixtures.map(\.liquidVolume)
    let moved = gas.probePressureDrivenTransferLiquid(dt: dt, env: env)
    let after = gas.mixtures.map(\.liquidVolume)
    return CandidateFrozenResult(
        shape: BalloonShape.donut.rawValue, head: head, touchTimeSeconds: touchTime,
        transferDtSeconds: dt, totalLiquidBeforeM3: before.reduce(0, +),
        totalLiquidAfterM3: after.reduce(0, +), transferReturnedMoved: moved,
        links: links, chamberDeltasM3: zip(after, before).map { $0.0 - $0.1 })
}

/// 动态amalgam把产品更新点的一次调用替换为候选方法。本函数只运行一次落地场景，
/// 同一世界同时保存轮廓、末秒稳定性与逐腔容量账目。
func probeRunDynamicCandidate(head: String, outputDirectory: String) throws -> CandidateDynamicResult {
    let shape = BalloonShape.donut
    let (world, id) = probeMakeWorld(shape: shape)
    let body = world.body(of: id)!
    let gas = world.gasNetwork(of: id)!
    var gravitySettings = probeSettings(gravity: PhysicsConstants.standardGravity)
    gravitySettings.majorChangeTransitionDuration = 0.5
    var snapshot = world.step(realElapsed: 0, obstacles: probeObstacles,
                              commands: [.setGas(id: id, species: .liquidWater), .tieNozzle(id: id),
                                         .applySettings(gravitySettings)])
    let initialBalloon = probeSnapshot(world, id, snapshot)
    let initialMetric = probeMetric(body, gas, initialBalloon)
    let initialFrame = probeFrame(body, initialBalloon)
    var touchMetric: WeightShapeMetric? = nil
    var touchFrame: WeightShapeFrame? = nil
    var touchTime = 0.0
    for frame in 1...600 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        let balloon = probeSnapshot(world, id, snapshot)
        if balloon.contactNormals.contains(where: { $0.windowID == nil && $0.normal.y > 0.5 }) {
            touchTime = Double(frame) / 60.0
            touchMetric = probeMetric(body, gas, balloon)
            touchFrame = probeFrame(body, balloon)
            break
        }
    }
    guard let measuredTouch = touchMetric, let measuredTouchFrame = touchFrame else {
        fatalError("donut did not reach the bottom boundary in 10 seconds")
    }
    var tail = [ProbeTailSample]()
    for postFrame in 1...600 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        if postFrame > 540 {
            let deformation = probeDeformationVelocity(body)
            let bounds = probeMainBounds(body)
            tail.append(ProbeTailSample(rms: deformation.rms, peak: deformation.peak,
                                        area: probeArea(body), aspect: bounds.height / max(bounds.width, 1e-12)))
        }
    }
    let finalBalloon = probeSnapshot(world, id, snapshot)
    let finalMetric = probeMetric(body, gas, finalBalloon)
    let finalFrame = probeFrame(body, finalBalloon)
    let finalAccounting = probeChamberState(name: "final", world: world, id: id)

    // 零重力分支不进入候选转移，只用于第四栏同尺度轮廓与既有对照口径。
    let zeroGravity = probeRunZeroGravity(shape: shape, seconds: touchTime + 10)
    let imageName = "donut-pressure-drive-outlines.svg"
    try probeWriteSVG(frames: [initialFrame, measuredTouchFrame, finalFrame, zeroGravity.1],
                      labels: ["实验初始", String(format: "首次触地 %.3fs", touchTime), "候选触地后10s", "零重力同时间"],
                      path: URL(fileURLWithPath: outputDirectory).appendingPathComponent(imageName).path)
    return CandidateDynamicResult(
        shape: shape.rawValue, head: head, touchTimeSeconds: touchTime,
        initial: initialMetric, touch: measuredTouch, final: finalMetric,
        zeroGravityFinal: zeroGravity.0, finalLastSecond: probeTailMetric(tail),
        zeroGravityLastSecond: zeroGravity.2, finalAccounting: finalAccounting, image: imageName)
}

let arguments = Array(CommandLine.arguments.dropFirst())
let headIndex = arguments.firstIndex(of: "--head")
let head = headIndex.flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unknown"
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
if arguments.contains("--frozen-candidate") {
    FileHandle.standardOutput.write(try encoder.encode(probeRunFrozenCandidate(head: head)))
} else if arguments.contains("--dynamic-candidate") {
    let outputIndex = arguments.firstIndex(of: "--output-dir")
    let outputDirectory = outputIndex.flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "."
    try FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
    FileHandle.standardOutput.write(try encoder.encode(probeRunDynamicCandidate(head: head, outputDirectory: outputDirectory)))
} else if arguments.contains("--pressure-transfer") {
    FileHandle.standardOutput.write(try encoder.encode(probeRunPressureTransfer(head: head)))
} else if arguments.contains("--chamber-accounting") {
    FileHandle.standardOutput.write(try encoder.encode(probeRunChamberAccounting(head: head)))
} else {
    guard let shapeIndex = arguments.firstIndex(of: "--shape"), shapeIndex + 1 < arguments.count,
          let shape = BalloonShape(rawValue: arguments[shapeIndex + 1]) else {
        fatalError("usage: liquid_weight_shape --shape round|donut|bunny --output-dir PATH --head SHA")
    }
    let outputIndex = arguments.firstIndex(of: "--output-dir")
    let outputDirectory = outputIndex.flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "."
    try FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
    let experiment = probeRunExperiment(shape: shape)
    let zeroGravity = probeRunZeroGravity(shape: shape, seconds: experiment.6 + 10)
    let imageName = "\(shape.rawValue)-outlines.svg"
    try probeWriteSVG(frames: [experiment.3, experiment.4, experiment.5, zeroGravity.1],
                      labels: ["实验初始", String(format: "首次触地 %.3fs", experiment.6), "触地后10s", "零重力同时间"],
                      path: URL(fileURLWithPath: outputDirectory).appendingPathComponent(imageName).path)
    let result = WeightShapeResult(
        shape: shape.rawValue,
        head: head,
        boardWidthM: 2.4,
        boardHeightM: 1.6,
        gravityRampSeconds: 0.5,
        touchTimeSeconds: experiment.6,
        postTouchSeconds: 10,
        mainBodyDefinition: "以nozzle.rootA/rootB切开外环，剔除经过lip的气嘴弧；保留bunny耳朵等非气嘴附肢",
        initial: experiment.0,
        touch: experiment.1,
        final: experiment.2,
        zeroGravityFinal: zeroGravity.0,
        finalLastSecond: experiment.7,
        zeroGravityLastSecond: zeroGravity.2,
        image: imageName)
    FileHandle.standardOutput.write(try encoder.encode(result))
}
FileHandle.standardOutput.write(Data("\n".utf8))
