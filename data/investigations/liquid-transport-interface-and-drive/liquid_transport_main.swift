import Foundation

// A2液体输送调查探针：共享界面几何与总驱动力口径。
// 由scripts/dev/amalgamate.py与BalloonCore合并后用swiftc -O编译。stdout写JSON，stderr保留复位日志。

let probeBoard = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
let probeObstacles = ObstacleSnapshot(timestamp: 0, displays: [probeBoard], windows: [])
let probeTallBoard = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 2.6))
let probeTallObstacles = ObstacleSnapshot(timestamp: 0, displays: [probeTallBoard], windows: [])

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

struct ChamberState: Codable {
    var index: Int
    var name: String
    var molesTotal: Double
    var liquidML: Double
    var currentPolygonAreaM2: Double
    var liquidOnlyAreaM2: Double
    var equilibriumAreaM2: Double
    var deflatedAreaM2: Double
    var currentOverLiquidOnly: Double
    var meanDepthMM: Double
    var levelM: Double
    var hMinM: Double
    var hMaxM: Double
    var hasInteriorFreeSurface: Bool
    var membranePressurePa: Double
    var volumeModel: String
}

struct LinkState: Codable {
    var index: Int
    var chamberA: Int
    var chamberB: Int
    var nameA: String
    var nameB: String
    var hasThroat: Bool
    var throatIndex: Int?
    var sharedVertexIDs: [Int]
    var sharedChordM: Double
    var sharedChordStandardM: Double
    var sharedChordClosureRatio: Double
    var currentHydraulicWidthM: Double
    var channelDepthM: Double
    var gapAreaUsedM2: Double
    var openingHeightM: Double
}

struct ConsistencyResult: Codable {
    var head: String
    var shape: String
    var scenario: String
    var gravityMPS2: Double
    var totalLiquidML: Double
    var chambers: [ChamberState]
    var links: [LinkState]
}

/// 复用重量基线的同一donut场景：零重力静置、等体积换水打结、恢复默认重力落到底边，落地后再推进10秒。
func probeDonutFinalState(head: String) -> ConsistencyResult {
    let shape = BalloonShape.donut
    let (world, id) = probeMakeWorld(shape: shape)
    var gravitySettings = probeSettings(gravity: PhysicsConstants.standardGravity)
    gravitySettings.majorChangeTransitionDuration = 0.5
    var snapshot = world.step(realElapsed: 0, obstacles: probeObstacles,
                              commands: [.setGas(id: id, species: .liquidWater), .tieNozzle(id: id),
                                         .applySettings(gravitySettings)])
    for frame in 1...600 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        let balloon = snapshot.balloons.first { $0.id == id }
        if let b = balloon, b.contactNormals.contains(where: { $0.windowID == nil && $0.normal.y > 0.5 }) {
            _ = frame
            break
        }
    }
    for _ in 0..<600 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: []) }

    let body = world.body(of: id)!
    let gas = world.gasNetwork(of: id)!
    let env = world.currentEnvironment
    let g = env.gravity.length
    let down = env.gravity * (1.0 / g)
    let law = probeSettings(gravity: 0).latex.law
    let tensionScale = SoftnessMapping.tensionScale(50)

    var chambers: [ChamberState] = []
    for ci in gas.chamberIndices {
        let r = body.regions[ci]
        let pts = r.vertexIDs.map { body.positions[$0] }
        let polyArea = PolygonMath.signedArea(pts)
        let aEq = r.equilibriumArea(perimeterNow: max(r.perimeter, 1e-9), areaNow: max(r.area, 1e-9),
                                    env: env, law: law, tensionScale: tensionScale)
        let s = body.liquidSurface(region: r, down: down)
        let heights = pts.map { -$0.dot(down) }
        let hMin = heights.min() ?? 0, hMax = heights.max() ?? 0
        let level = s?.level ?? hMin
        chambers.append(ChamberState(
            index: ci, name: r.name, molesTotal: gas.mixtures[ci].totalMoles,
            liquidML: gas.mixtures[ci].liquidVolume * 1e6,
            currentPolygonAreaM2: polyArea, liquidOnlyAreaM2: r.liquidOnlyArea,
            equilibriumAreaM2: aEq, deflatedAreaM2: r.deflatedArea,
            currentOverLiquidOnly: r.liquidOnlyArea > 0 ? polyArea / r.liquidOnlyArea : .nan,
            meanDepthMM: r.meanDepth() * 1000, levelM: level, hMinM: hMin, hMaxM: hMax,
            hasInteriorFreeSurface: s != nil && level < hMax - 1e-9,
            membranePressurePa: r.liquidMembranePressure(env: env, law: law, tensionScale: tensionScale),
            volumeModel: r.volumeModel == .tube ? "tube" : "blob"))
    }

    var links: [LinkState] = []
    for (li, link) in gas.links.enumerated() {
        let ra = body.regions[link.chamberA], rb = body.regions[link.chamberB]
        let sharedSet = Set(ra.vertexIDs).intersection(rb.vertexIDs)
        let shared = ra.vertexIDs.filter { sharedSet.contains($0) }
        // 当前共享弦：共享顶点之间的最远距离（两点时就是这条边的长度）
        var chord = 0.0
        for i in 0..<shared.count {
            for j in (i + 1)..<shared.count {
                chord = max(chord, body.positions[shared[i]].distance(to: body.positions[shared[j]]))
            }
        }
        var chordStd = 0.0
        for i in 0..<shared.count {
            for j in (i + 1)..<shared.count {
                chordStd = max(chordStd, body.restPositions[shared[i]].distance(to: body.restPositions[shared[j]]))
            }
        }
        let small = ra.area <= rb.area ? ra : rb
        let hydraulic = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
        let depth = min(ra.meanDepth(), rb.meanDepth())
        let openingHeight = shared.isEmpty ? .nan
            : shared.map { -body.positions[$0].dot(down) }.reduce(0, +) / Double(shared.count)
        links.append(LinkState(
            index: li, chamberA: link.chamberA, chamberB: link.chamberB, nameA: ra.name, nameB: rb.name,
            hasThroat: link.throat != nil, throatIndex: link.throat,
            sharedVertexIDs: shared, sharedChordM: chord, sharedChordStandardM: chordStd,
            sharedChordClosureRatio: chordStd > 0 ? chord / chordStd : .nan,
            currentHydraulicWidthM: hydraulic, channelDepthM: depth,
            gapAreaUsedM2: Double.pi * hydraulic * depth / 4.0,
            openingHeightM: openingHeight))
    }

    return ConsistencyResult(head: head, shape: shape.rawValue,
                             scenario: "零重力静置3秒→等体积换水打结→默认重力落地→落地后再10秒",
                             gravityMPS2: g, totalLiquidML: gas.totalLiquidVolume * 1e6,
                             chambers: chambers, links: links)
}

struct DrainSample: Codable {
    var timeSeconds: Double
    var totalLiquidML: Double
    var perChamberML: [Double]
    var sharedChordMM: [Double]
    var membranePressurePa: [Double]
    var levelM: [Double]
    var jetActive: Bool
    var jetSpeedMPS: Double
}

struct DrainResult: Codable {
    var head: String
    var shape: String
    var scenario: String
    var initialLiquidML: Double
    var samples: [DrainSample]
    var secondsToTwoPercent: Double?
    var finalLiquidML: Double
    var finalFractionPercent: Double
}

/// 默认重力下的完整donut排水：换水打结落地后解开气嘴，按秒记录液量、共享弦、局部压强与液面。
func probeDonutDrain(head: String, seconds: Double) -> DrainResult {
    let shape = BalloonShape.donut
    let (world, id) = probeMakeWorld(shape: shape)
    var gravitySettings = probeSettings(gravity: PhysicsConstants.standardGravity)
    gravitySettings.majorChangeTransitionDuration = 0.5
    var snapshot = world.step(realElapsed: 0, obstacles: probeObstacles,
                              commands: [.setGas(id: id, species: .liquidWater), .tieNozzle(id: id),
                                         .applySettings(gravitySettings)])
    for _ in 1...600 {
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [])
        if let b = snapshot.balloons.first(where: { $0.id == id }),
           b.contactNormals.contains(where: { $0.windowID == nil && $0.normal.y > 0.5 }) { break }
    }
    for _ in 0..<300 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: []) }

    let gas = world.gasNetwork(of: id)!
    let initial = gas.totalLiquidVolume
    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: [.openNozzle(id: id)])

    let law = probeSettings(gravity: 0).latex.law
    let tensionScale = SoftnessMapping.tensionScale(50)
    var samples: [DrainSample] = []
    var twoPercent: Double? = nil
    let frames = Int((seconds * 60).rounded())
    for frame in 0...frames {
        if frame > 0 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: probeObstacles, commands: []) }
        let body = world.body(of: id)!
        let env = world.currentEnvironment
        let down = env.gravity * (1.0 / env.gravity.length)
        let total = gas.totalLiquidVolume
        if twoPercent == nil && total < initial * 0.02 { twoPercent = Double(frame) / 60.0 }
        if frame % 60 == 0 {
            var chords: [Double] = []
            for link in gas.links where link.throat == nil {
                let sharedSet = Set(body.regions[link.chamberB].vertexIDs)
                let shared = body.regions[link.chamberA].vertexIDs.filter { sharedSet.contains($0) }
                var w = 0.0
                for i in 0..<shared.count {
                    for j in (i + 1)..<shared.count {
                        w = max(w, body.positions[shared[i]].distance(to: body.positions[shared[j]]))
                    }
                }
                chords.append(w * 1000)
            }
            samples.append(DrainSample(
                timeSeconds: Double(frame) / 60.0, totalLiquidML: total * 1e6,
                perChamberML: gas.chamberIndices.map { gas.mixtures[$0].liquidVolume * 1e6 },
                sharedChordMM: chords,
                membranePressurePa: gas.chamberIndices.map {
                    body.regions[$0].liquidMembranePressure(env: env, law: law, tensionScale: tensionScale) },
                levelM: gas.chamberIndices.map { ci in
                    body.liquidSurface(region: body.regions[ci], down: down)?.level ?? .nan },
                jetActive: gas.jet.isActive, jetSpeedMPS: gas.jet.speed))
        }
    }
    let final = gas.totalLiquidVolume
    return DrainResult(head: head, shape: shape.rawValue,
                       scenario: "换水打结落地静置5秒后解开气嘴，默认重力、产品时间尺度",
                       initialLiquidML: initial * 1e6, samples: samples,
                       secondsToTwoPercent: twoPercent, finalLiquidML: final * 1e6,
                       finalFractionPercent: initial > 0 ? final / initial * 100 : .nan)
}

var head = "unknown"
var args = Array(CommandLine.arguments.dropFirst())
while let i = args.firstIndex(of: "--head"), i + 1 < args.count {
    head = args[i + 1]; args.removeSubrange(i...(i + 1))
}
var mode = "consistency"
if let i = args.firstIndex(of: "--mode"), i + 1 < args.count { mode = args[i + 1] }
var drainSeconds = 60.0
if let i = args.firstIndex(of: "--seconds"), i + 1 < args.count { drainSeconds = Double(args[i + 1]) ?? 60 }
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
if mode == "drain" {
    FileHandle.standardOutput.write(try! encoder.encode(probeDonutDrain(head: head, seconds: drainSeconds)))
} else {
    FileHandle.standardOutput.write(try! encoder.encode(probeDonutFinalState(head: head)))
}
