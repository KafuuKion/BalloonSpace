import Foundation
import BalloonCore

/// A narrow executable bridge for checking that a product balloonmesh can enter the packaged 2.x World.
/// This exposes only a fixed-topology subset of the PhysicsWorld input and geometry contracts.
/// It must not drive product rendering until the remaining contract is mapped.
public final class World2ProductProbe {
    public enum ProbeError: Error, CustomStringConvertible {
        case invalidAsset(String)
        case invalidStep
        case stepFailed(String)
        case unsupportedCommand(String)
        case unsupportedObstacle(String)
        case unsupportedSettings(String)

        public var description: String {
            switch self {
            case let .invalidAsset(message): return message
            case .invalidStep: return "step duration must be finite and in (0, 1/120] seconds"
            case let .stepFailed(reason): return "2.x World step failed: \(reason)"
            case let .unsupportedCommand(reason): return "2.x World command unsupported: \(reason)"
            case let .unsupportedObstacle(reason): return "2.x World obstacle unsupported: \(reason)"
            case let .unsupportedSettings(reason): return "2.x World settings unsupported: \(reason)"
            }
        }
    }

    public struct Sample: Equatable {
        public struct StaticWindow: Equatable {
            public let id: Int
            public let frame: BoardRect
            public let layer: BalloonLayer
            public let cornerRadius: Double
        }

        public struct Gas: Equatable {
            public let totalMoles: Double
            public let fillRatio: Double
            public let pressureDeltaPa: Double
            public let dominantSpecies: GasSpecies
            public let isTied: Bool
            public let isAutoInflating: Bool
        }

        public let balloonID: BalloonID
        public let worldTime: Double
        public let boundaryVertexCount: Int
        public let materialParticleCount: Int
        public let committedSegments: Int
        /// Product loop order is preserved, including hole roles and offsets.
        public let boundaryLoops: [LoopInfo]
        public let boundaryPositions: [Vector2]
        public let staticWindows: [StaticWindow]
        public let gas: Gas
        public let nozzle: NozzleSnapshot
        public let isPaused: Bool
        public let reduceSolverIterationsWhenOverloaded: Bool
        public let isOverloaded: Bool
    }

    private var world: World
    private let boundaryVertexCount: Int
    private let gravity: Double
    private let balloonID: BalloonID
    private let boundaryLoops: [LoopInfo]
    private let nozzleIndices: NozzleIndices
    private let staticWindowIDs: [Int]
    private var currentSettings: PhysicsSettings
    private var isPaused = false

    public init(asset: BalloonMeshAsset, settings: PhysicsSettings, obstacles: ObstacleSnapshot = .empty,
                balloonID: BalloonID = 1) throws {
        guard settings.gravity.isFinite, settings.balloonFrictionSlider.isFinite,
              settings.windowFrictionSlider.isFinite, balloonID > 0 else {
            throw ProbeError.invalidAsset("non-finite gravity or friction setting, or invalid balloon ID")
        }
        guard settings.softness == 50 else {
            throw ProbeError.unsupportedCommand("single-body probe does not map global softness; use World2FixedScene")
        }
        let gasSettings = try Self.makeGasSettings(settings)
        let gasFile = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        let registration = try WorldGasRegistration.make(file: gasFile)
        let kernel = try Self.makeKernel(asset: asset, latexMass: settings.latex.latexMass)
        var configuration = WorldConfiguration()
        configuration.balloonFriction = FrictionCoefficient.mu(slider: min(max(settings.balloonFrictionSlider, 0), 100))
        configuration.windowFriction = FrictionCoefficient.mu(slider: min(max(settings.windowFrictionSlider, 0), 100))
        let rotation = settings.effectiveHandRotationOptions
        configuration.handRotation = HandRotationSettings(allowRotationWhileMoving: rotation.allowRotationWhileMoving,
                                                          allowSpinWhileGrabbed: rotation.allowSpinWhileGrabbed)
        configuration.reduceSolverIterationsWhenOverloaded = settings.effectiveReduceSolverIterationsWhenOverloaded
        configuration.windows = try Self.staticWindows(from: obstacles)
        var world = try World(bodies: [kernel], configuration: configuration)
        world.setGasSettings(gasSettings)
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        self.world = world
        self.boundaryVertexCount = asset.vertexCount
        self.gravity = settings.gravity
        self.balloonID = balloonID
        self.boundaryLoops = asset.loops
        self.nozzleIndices = asset.nozzle
        self.staticWindowIDs = obstacles.windows.map(\.id)
        self.currentSettings = settings
    }

    /// Validates the whole batch before changing the probe. A rejected batch changes neither inputs nor pause state.
    public func applyCommands(_ commands: [WorldCommand]) throws {
        var nextSettings = currentSettings
        var nextPaused = isPaused
        for command in commands {
            switch command {
            case .pause: nextPaused = true
            case .resume: nextPaused = false
            case let .applySettings(settings):
                var supportedBaseline = nextSettings
                supportedBaseline.handRotationOptions = settings.handRotationOptions
                supportedBaseline.reduceSolverIterationsWhenOverloaded = settings.reduceSolverIterationsWhenOverloaded
                guard supportedBaseline == settings else {
                    throw ProbeError.unsupportedCommand("applySettings currently accepts only Q62 rotation and Q65 overload options")
                }
                nextSettings = settings
            case .setOverloaded: break
            case let .inflate(id, _, cursor) where id == balloonID:
                guard cursor == nil else {
                    throw ProbeError.unsupportedCommand("cursor inflation placement is not mapped")
                }
            case let .autoInflate(id, _) where id == balloonID: break
            case let .openNozzle(id) where id == balloonID: break
            case let .tieNozzle(id) where id == balloonID: break
            default:
                throw ProbeError.unsupportedCommand("command or balloon ID is not mapped by the single-body probe")
            }
        }
        var nextWorld = world
        if nextSettings.effectiveHandRotationOptions != currentSettings.effectiveHandRotationOptions {
            let rotation = nextSettings.effectiveHandRotationOptions
            nextWorld.setHandRotation(HandRotationSettings(allowRotationWhileMoving: rotation.allowRotationWhileMoving,
                                                           allowSpinWhileGrabbed: rotation.allowSpinWhileGrabbed))
        }
        if nextSettings.effectiveReduceSolverIterationsWhenOverloaded != currentSettings.effectiveReduceSolverIterationsWhenOverloaded {
            nextWorld.setReduceSolverIterationsWhenOverloaded(nextSettings.effectiveReduceSolverIterationsWhenOverloaded)
        }
        for command in commands {
            switch command {
            case let .setOverloaded(overloaded): nextWorld.setOverloaded(overloaded)
            case let .inflate(_, mode, _):
                switch mode {
                case .once: nextWorld.gasInflateOnce(body: 0)
                case .deflateOnce: nextWorld.gasDeflateOnce(body: 0)
                case .toStandard: nextWorld.gasRamp(body: 0, to: .standard)
                case .fillToStandard: nextWorld.gasRamp(body: 0, to: .standard, increasingOnly: true)
                case .toMax: nextWorld.gasRamp(body: 0, to: .maximum)
                case .toEmpty: nextWorld.gasRamp(body: 0, to: .empty)
                }
            case let .autoInflate(_, on): nextWorld.gasAutoInflate(on, body: 0)
            case .openNozzle: nextWorld.setNozzleTied(false, body: 0)
            case .tieNozzle: nextWorld.setNozzleTied(true, body: 0)
            default: break
            }
        }
        world = nextWorld
        currentSettings = nextSettings
        isPaused = nextPaused
    }

    /// A truthful partial snapshot; contact, connection and rendering fields are not mapped here.
    public func snapshot() -> Sample { makeSample(committedSegments: 0) }

    /// One short diagnostic frame. The product loop still uses the 1.x PhysicsWorld.
    public func step(dt: Double = 1.0 / 240.0) throws -> Sample {
        guard dt.isFinite, dt > 0, dt <= 1.0 / 120.0 else { throw ProbeError.invalidStep }
        if isPaused { return snapshot() }
        let substeps = max(1, Int(ceil(dt * 240)))
        let result = world.step(dt: dt, substeps: substeps, gravity: Vec2(x: 0, y: -gravity))
        guard result.failure == nil else { throw ProbeError.stepFailed(String(describing: result.stopReason)) }
        return makeSample(committedSegments: result.segments.count)
    }

    private func makeSample(committedSegments: Int) -> Sample {
        let positions = world.bodies[0].kernel.state.positions
        let cell = world.gas.cell(0)!
        let gasState = cell.map.state(moles: cell.moles)
        let gas = Sample.Gas(totalMoles: cell.moles, fillRatio: cell.moles / cell.standardMoles,
                             pressureDeltaPa: gasState.pressure - world.gas.settings.ambientPressure,
                             dominantSpecies: .air, isTied: cell.tied, isAutoInflating: cell.autoInflating)
        let knot = nozzleIndices.knot, lips = nozzleIndices.lips
        let knotMid = (positions[knot[0]] + positions[knot[1]]) * 0.5
        let lipMid = (positions[lips[0]] + positions[lips[1]]) * 0.5
        let axis = lipMid - knotMid
        let unit = axis.length > 0 ? axis / axis.length : Vec2(x: 0, y: -1)
        let nozzle = NozzleSnapshot(base: SIMD2(Float(knotMid.x), Float(knotMid.y)),
                                    axis: SIMD2(Float(unit.x), Float(unit.y)), isTied: cell.tied,
                                    lipWidth: Float((positions[lips[0]] - positions[lips[1]]).length))
        let windows = zip(staticWindowIDs, world.configuration.windows).map { id, window in
            let rect = window.rectangle(at: world.time)
            let layer: BalloonLayer
            switch window.layer {
            case .back: layer = .behind
            case .normal: layer = .normal
            case .front: layer = .front
            }
            return Sample.StaticWindow(id: id,
                                       frame: BoardRect(x: rect.left, y: rect.bottom,
                                                        width: rect.right - rect.left, height: rect.top - rect.bottom),
                                       layer: layer, cornerRadius: window.radius)
        }
        return Sample(balloonID: balloonID, worldTime: world.time, boundaryVertexCount: boundaryVertexCount,
                      materialParticleCount: positions.count, committedSegments: committedSegments,
                      boundaryLoops: boundaryLoops,
                      boundaryPositions: positions.prefix(boundaryVertexCount).map { Vector2(x: $0.x, y: $0.y) },
                      staticWindows: windows, gas: gas, nozzle: nozzle, isPaused: isPaused,
                      reduceSolverIterationsWhenOverloaded: world.configuration.reduceSolverIterationsWhenOverloaded,
                      isOverloaded: world.isOverloaded)
    }

    static func makeGasSettings(_ settings: PhysicsSettings, allowContentSpecies: Bool = false) throws -> WorldGasSettings {
        guard settings.softness.isFinite, (0.0...100.0).contains(settings.softness),
              settings.latex == LatexProperties(),
              (allowContentSpecies || (settings.gasMolarMass.isEmpty && settings.customGases.isEmpty)),
              settings.inflatePlacement == .nozzle,
              settings.autoInflatePlacement == .nozzle,
              settings.deflatePlacement == .nozzleRemove || settings.deflatePlacement == .nozzleVent else {
            throw ProbeError.unsupportedSettings("single-chamber calibrated air and nozzle placement only")
        }
        let values = [settings.ambientPressure, settings.singleInflateVolume, settings.singleDeflateVolume,
                      settings.singlePuffSmoothingDuration, settings.majorChangeTransitionDuration,
                      settings.overInflationRecoverySlider, settings.skinLeakRate, settings.nozzleLeakRate,
                      settings.autoInflateRate]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw ProbeError.unsupportedSettings("gas values must be finite and nonnegative")
        }
        var gas = WorldGasSettings()
        gas.ambientPressure = settings.ambientPressure
        gas.ambientDensity = try environmentSpecies(settings).environmentDensity(pressure: settings.ambientPressure)
        gas.singleInflateVolume = settings.singleInflateVolume
        gas.singleDeflateVolume = settings.singleDeflateVolume
        gas.singlePuffSmoothingDuration = settings.singlePuffSmoothingDuration
        gas.majorChangeTransitionDuration = settings.majorChangeTransitionDuration
        gas.allowOverInflation = settings.allowOverInflation
        gas.overInflationRecoverySlider = settings.overInflationRecoverySlider
        gas.overInflationRecoveryAtNozzle = settings.overInflationRecoveryLocation == .nozzle
        gas.skinLeakEnabled = settings.skinLeakEnabled
        gas.skinLeakRate = settings.skinLeakRate
        gas.nozzleLeakEnabled = settings.nozzleLeakEnabled
        gas.nozzleLeakRate = settings.nozzleLeakRate
        gas.autoInflateRate = settings.autoInflateRate
        gas.autoTieOnInflate = settings.autoTieOnInflate
        gas.deflateThroughNozzle = settings.deflatePlacement == .nozzleVent
        return gas
    }

    static func environmentSpecies(_ settings: PhysicsSettings) throws -> WorldGasSpecies {
        let id = settings.ambientMedium.rawValue
        let builtIn = GasSpecies.builtInDefinitions.first(where: { $0.id == id })
        let definition = builtIn
            ?? settings.customGases.first(where: { $0.id.trimmingCharacters(in: .whitespacesAndNewlines) == id })
        guard let definition else { throw ProbeError.unsupportedSettings("environment species is not registered") }
        let mass = settings.gasMolarMass[id] ?? definition.molarMass
        guard mass.isFinite, mass > 0 else {
            throw ProbeError.unsupportedSettings("environment species requires positive finite molar mass")
        }
        return WorldGasSpecies(id: id, molarMass: mass, isLiquid: builtIn?.isLiquid ?? false)
    }

    static func staticWindows(from obstacles: ObstacleSnapshot) throws -> [KinematicWindow] {
        guard obstacles.displays.isEmpty else {
            throw ProbeError.unsupportedObstacle("display allowed regions are not mapped")
        }
        guard Set(obstacles.windows.map(\.id)).count == obstacles.windows.count else {
            throw ProbeError.unsupportedObstacle("duplicate window IDs")
        }
        return try obstacles.windows.map { obstacle in
            guard obstacle.previousFrame == nil, obstacle.velocity == .zero else {
                throw ProbeError.unsupportedObstacle("moving or previously sampled window \(obstacle.id)")
            }
            let rect = obstacle.frame
            let layer: WorldLayer
            switch obstacle.layer {
            case .behind: layer = .back
            case .normal: layer = .normal
            case .front: layer = .front
            }
            return KinematicWindow(radius: obstacle.cornerRadius,
                                   keyframes: [WindowKeyframe(time: 0,
                                                              rectangle: WindowRectangle(left: rect.minX, right: rect.maxX,
                                                                                         bottom: rect.minY, top: rect.maxY))],
                                   layer: layer)
        }
    }

    /// Q73: scale physical reference geometry and area baselines before constructing Kernel and gas registration.
    static func scaledAsset(_ original: BalloonMeshAsset, by scale: Double) throws -> BalloonMeshAsset {
        guard scale.isFinite, scale > 0 else { throw ProbeError.invalidAsset("invalid physical size scale") }
        if scale == 1 { return original }
        var asset = original
        asset.keyframes.deflated = original.keyframes.deflated.map { $0 * scale }
        asset.keyframes.standard = original.keyframes.standard.map { $0 * scale }
        asset.keyframes.max = original.keyframes.max.map { $0 * scale }
        asset.unstretchedEdgeLength = original.unstretchedEdgeLength.map { $0 * scale }
        asset.interior.interiorPoints = original.interior.interiorPoints.map { $0 * scale }
        asset.areaTables = original.areaTables.map { table in
            var scaled = table
            scaled.values = table.values.map { $0 * scale * scale }
            return scaled
        }
        if let length = original.nozzle.transitionLength { asset.nozzle.transitionLength = length * scale }
        return asset
    }

    static func makeKernel(asset: BalloonMeshAsset, latexMass: Double) throws -> Kernel {
        let count = asset.vertexCount
        guard count >= 3, asset.loops.first?.kind == .outer,
              asset.keyframes.deflated.count == count, asset.keyframes.standard.count == count,
              asset.keyframes.max.count == count, asset.unstretchedEdgeLength.count == count,
              latexMass.isFinite, latexMass > 0 else {
            throw ProbeError.invalidAsset("invalid boundary keyframes, rest lengths, or latex mass")
        }
        var covered = Set<Int>()
        for loop in asset.loops {
            guard loop.count >= 3, loop.start >= 0, loop.start + loop.count <= count else {
                throw ProbeError.invalidAsset("invalid loop range")
            }
            for index in loop.start..<(loop.start + loop.count) {
                guard covered.insert(index).inserted else { throw ProbeError.invalidAsset("overlapping loops") }
            }
        }
        guard covered.count == count else { throw ProbeError.invalidAsset("loops do not cover the boundary") }
        let rings = asset.loops.map { Ring(indices: Array($0.start..<($0.start + $0.count)),
                                            role: $0.kind == .outer ? .outer : .hole) }
        guard asset.interior.interiorPoints.count == asset.interior.meanValueWeights.count else {
            throw ProbeError.invalidAsset("interior weights count mismatch")
        }
        func materialPositions(_ boundary: [Vector2]) throws -> [Vec2] {
            var positions = boundary.map { Vec2(x: $0.x, y: $0.y) }
            for weights in asset.interior.meanValueWeights {
                guard !weights.indices.isEmpty, weights.indices.count == weights.weights.count,
                      weights.indices.allSatisfy({ (0..<count).contains($0) }),
                      weights.weights.allSatisfy(\.isFinite) else {
                    throw ProbeError.invalidAsset("invalid interior mean-value weights")
                }
                var point = Vec2.zero
                for (index, weight) in zip(weights.indices, weights.weights) {
                    point = point + positions[index] * weight
                }
                positions.append(point)
            }
            return positions
        }
        let deflated = try materialPositions(asset.keyframes.deflated)
        let normal = try materialPositions(asset.keyframes.standard)
        let maximum = try materialPositions(asset.keyframes.max)
        let boundaryDeflated = Array(deflated.prefix(count))
        let boundaryNormal = Array(normal.prefix(count))
        let boundaryMaximum = Array(maximum.prefix(count))
        let netAreas = [boundaryDeflated, boundaryNormal, boundaryMaximum].map {
            Geometry.netArea(positions: $0, rings: rings)
        }
        guard netAreas.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw ProbeError.invalidAsset("invalid three-state net area")
        }
        let triangles = asset.interior.triangles
        var masses = Array(repeating: 0.0, count: normal.count)
        var normalTriangleArea = 0.0
        for triangle in triangles {
            guard triangle.count == 3, Set(triangle).count == 3,
                  triangle.allSatisfy({ normal.indices.contains($0) }) else {
                throw ProbeError.invalidAsset("invalid material triangle")
            }
            let area = abs(Geometry.signedArea(positions: normal, indices: triangle))
            guard area.isFinite, area > 1e-12 else { throw ProbeError.invalidAsset("degenerate material triangle") }
            normalTriangleArea += area
        }
        guard abs(normalTriangleArea - netAreas[1]) <= 1e-10 else {
            throw ProbeError.invalidAsset("material triangles do not reproduce standard net area")
        }
        for triangle in triangles {
            let share = latexMass * abs(Geometry.signedArea(positions: normal, indices: triangle)) / (3 * normalTriangleArea)
            for index in triangle { masses[index] += share }
        }
        guard masses.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw ProbeError.invalidAsset("material mass distribution has zero or invalid entries")
        }
        let shearModulus = 20.0 / sqrt(netAreas[1])
        let shapeRows = try triangles.map {
            try TriangleShapeConstraint(i0: $0[0], i1: $0[1], i2: $0[2],
                                        referencePositions: normal, shearModulusMu2D: shearModulus)
        }
        let areaRows = try triangles.map { triangle in
            try TriangleAreaConstraint(i0: triangle[0], i1: triangle[1], i2: triangle[2],
                                       deflatedArea: Geometry.signedArea(positions: deflated, indices: triangle),
                                       normalArea: Geometry.signedArea(positions: normal, indices: triangle),
                                       maxArea: Geometry.signedArea(positions: maximum, indices: triangle))
        }
        guard zip([deflated, normal, maximum], netAreas).allSatisfy({ positions, expected in
            abs(triangles.reduce(0.0) { $0 + Geometry.signedArea(positions: positions, indices: $1) } - expected) <= 1e-10
        }) else {
            throw ProbeError.invalidAsset("material triangles do not reproduce three-state area targets")
        }
        guard asset.nozzle.knot.count == 2, asset.nozzle.lips.count == 2,
              let nozzle = asset.throats.first(where: { $0.isNozzle && $0.name == asset.nozzle.regionName }),
              nozzle.vertexIDs.count >= 4,
              (asset.nozzle.knot + asset.nozzle.lips + nozzle.vertexIDs).allSatisfy({ (0..<count).contains($0) }) else {
            throw ProbeError.invalidAsset("invalid nozzle mapping")
        }
        let knot = asset.nozzle.knot
        let knotRow = DistanceConstraint(i: knot[0], j: knot[1],
                                         restLength: (deflated[knot[0]] - deflated[knot[1]]).length,
                                         extensionalRigidityEA: 100, region: .knot)
        let neck = NeckSpec(root: NeckSection(left: nozzle.vertexIDs[0], right: nozzle.vertexIDs[nozzle.vertexIDs.count - 1]),
                            tip: NeckSection(left: asset.nozzle.lips[0], right: asset.nozzle.lips[1]),
                            knotPairs: [IndexPair(knot[0], knot[1])])
        let reference = ReferenceShape(restPositions: normal, rings: rings,
                                       distanceConstraints: [knotRow], angleConstraints: [],
                                       fillCurve: FillCurve(deflatedArea: netAreas[0], normalArea: netAreas[1], maxArea: netAreas[2]),
                                       neck: neck, triangleConstraints: shapeRows, triangleAreaConstraints: areaRows,
                                       inflationReferenceGeometry: InflationReferenceGeometry(deflatedPositions: deflated,
                                                                                             normalPositions: normal,
                                                                                             maxPositions: maximum))
        let state = ParticleState(positions: normal, velocities: Array(repeating: .zero, count: normal.count),
                                  inverseMasses: masses.map { 1.0 / $0 })
        return try Kernel(state: state, reference: reference,
                          parameters: KernelParameters(dampingRate: 0, materialRelaxationTime: 0.04))
    }
}
