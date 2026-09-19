import Foundation

struct TargetMeasurement: Codable {
    var command: String
    var initialLiquidM3: Double
    var finalLiquidM3: Double
    var finalMoles: Double
    var targetGeometryAreaM2: Double
    var targetGeometryVolumeM3: Double
    var molesAmbientEquivalentTargetM3: Double
    var finalToGeometryVolumeRatio: Double
    var ambientEquivalentToGeometryVolumeRatio: Double
}

struct PendingThenEmptyMeasurement: Codable {
    var smoothingSeconds: Double
    var transitionSeconds: Double
    var requestedWaterPuffM3: Double
    var liquidImmediatelyAfterCommandBatchM3: Double
    var pendingLiquidImmediatelyAfterCommandBatchM3: Double
    var finalLiquidM3: Double
    var finalMoles: Double
    var standardVolumeM3: Double
    var finalLiquidToStandardVolumeRatio: Double
}

struct IntegrationReviewResult: Codable {
    var head: String
    var pendingThenEmpty: PendingThenEmptyMeasurement
    var targets: [TargetMeasurement]
}

let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
let frame = 1.0 / 60.0

func loadMeshes() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
    return names.sorted().compactMap { name in
        guard name.hasSuffix(".balloonmesh"),
              let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? BalloonMeshAsset.load(data)
    }
}

func settings(puffSmoothing: Double = 0.1) -> PhysicsSettings {
    var value = PhysicsSettings()
    value.gravity = 0
    value.skinLeakEnabled = false
    value.nozzleLeakEnabled = false
    value.overInflationRecoverySlider = 0
    value.singlePuffSmoothingDuration = puffSmoothing
    value.majorChangeTransitionDuration = 0.5
    value.maxBalloonCount = 1
    return value
}

func makeRound(puffSmoothing: Double = 0.1) -> (PhysicsWorld, BalloonID) {
    let world = PhysicsWorld(settings: settings(puffSmoothing: puffSmoothing), rng: RandomSource(seed: 20260919))
    var commands = loadMeshes().map { WorldCommand.registerMesh($0) }
    commands.append(.addBalloon(shape: .round, color: .ice, count: 1))
    var snapshot = world.step(realElapsed: frame, obstacles: obstacles, commands: commands)
    while snapshot.balloons.isEmpty {
        snapshot = world.step(realElapsed: frame, obstacles: obstacles, commands: [])
    }
    let id = snapshot.balloons.last!.id
    _ = world.step(realElapsed: frame, obstacles: obstacles, commands: [.tieNozzle(id: id)])
    for _ in 0..<60 { _ = world.step(realElapsed: frame, obstacles: obstacles, commands: []) }
    return (world, id)
}

func advance(_ world: PhysicsWorld, seconds: Double) {
    for _ in 0..<Int((seconds / frame).rounded()) {
        _ = world.step(realElapsed: frame, obstacles: obstacles, commands: [])
    }
}

func measureTarget(_ mode: InflateMode, name: String) -> TargetMeasurement {
    let (world, id) = makeRound()
    _ = world.step(realElapsed: 0, obstacles: obstacles, commands: [.setGas(id: id, species: .liquidWater)])
    let gas = world.gasNetwork(of: id)!
    let body = world.body(of: id)!
    let chamber = gas.chamberIndices[0]
    let region = body.regions[chamber]
    let initial = gas.totalLiquidVolume
    _ = world.step(realElapsed: 0, obstacles: obstacles,
                   commands: [.setNextGas(species: .liquidWater), .inflate(id: id, mode: mode, cursor: nil)])
    advance(world, seconds: 1.5)
    let targetArea: Double
    let targetMoles: Double
    switch mode {
    case .toStandard:
        targetArea = region.standardArea
        targetMoles = gas.standardMolesPerChamber[chamber]
    case .toMax:
        let lambda = region.maxLambdaFraction * gas.law.lambdaMax
        targetArea = region.deflatedArea * lambda * lambda
        targetMoles = gas.maxMolesPerChamber[chamber]
    default:
        fatalError("target probe only accepts toStandard or toMax")
    }
    let geometryVolume = region.volume(area: targetArea)
    let ambientEquivalent = targetMoles * world.currentEnvironment.rt / world.currentEnvironment.pressure
    return TargetMeasurement(
        command: name,
        initialLiquidM3: initial,
        finalLiquidM3: gas.totalLiquidVolume,
        finalMoles: gas.totalMoles,
        targetGeometryAreaM2: targetArea,
        targetGeometryVolumeM3: geometryVolume,
        molesAmbientEquivalentTargetM3: ambientEquivalent,
        finalToGeometryVolumeRatio: gas.totalLiquidVolume / geometryVolume,
        ambientEquivalentToGeometryVolumeRatio: ambientEquivalent / geometryVolume)
}

func measurePendingThenEmpty() -> PendingThenEmptyMeasurement {
    let smoothing = 2.0
    let (world, id) = makeRound(puffSmoothing: smoothing)
    let gas = world.gasNetwork(of: id)!
    let puff = world.settings.singleInflateVolume
    _ = world.step(realElapsed: frame, obstacles: obstacles,
                   commands: [.setNextGas(species: .liquidWater),
                              .inflate(id: id, mode: .once, cursor: nil),
                              .inflate(id: id, mode: .toEmpty, cursor: nil)])
    let immediate = gas.totalLiquidVolume
    let pending = gas.pendingLiquidVolume
    advance(world, seconds: 3.0)
    return PendingThenEmptyMeasurement(
        smoothingSeconds: smoothing,
        transitionSeconds: world.settings.effectiveTransitionDuration,
        requestedWaterPuffM3: puff,
        liquidImmediatelyAfterCommandBatchM3: immediate,
        pendingLiquidImmediatelyAfterCommandBatchM3: pending,
        finalLiquidM3: gas.totalLiquidVolume,
        finalMoles: gas.totalMoles,
        standardVolumeM3: gas.standardVolume,
        finalLiquidToStandardVolumeRatio: gas.totalLiquidVolume / gas.standardVolume)
}

let args = Array(CommandLine.arguments.dropFirst())
let headIndex = args.firstIndex(of: "--head")
let head = headIndex.flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "unknown"
let result = IntegrationReviewResult(
    head: head,
    pendingThenEmpty: measurePendingThenEmpty(),
    targets: [measureTarget(.toStandard, name: "toStandard"), measureTarget(.toMax, name: "toMax")])
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
FileHandle.standardOutput.write(try encoder.encode(result))
