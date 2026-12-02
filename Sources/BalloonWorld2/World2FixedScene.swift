import Foundation
import BalloonCore

/// An offscreen 2.x product scene for frame timing, layers, N1 body mutation, N2 windows and N3 display walls.
/// Drag state and rendering still require the product facade.
public final class World2FixedScene {
    /// Eligibility of the last successful physical segment. Speeds are captured before any sleep-entry zeroing.
    public struct BalloonSleepDiagnostic: Sendable, Equatable {
        public let bodyID: BalloonID
        public let blockedReasonMask: UInt64
        public let componentBlockedReasonMask: UInt64
        public let componentIDs: [BalloonID]
        public let quietSeconds: Double
        public let maximumParticleSpeed: Double
        public let maximumDisplacementSpeed: Double
        public let converged: Bool
        public let pendingWakeApplied: Bool
        public let sleeping: Bool
    }

    /// Explicit G parameters until the product defaults have been chosen from the requested comparison.
    public struct ConnectionTuning {
        public let stiffness: Double
        public let dampingRatio: Double
        public let activationLength: Double
        public let bindDuration: Double
        public let pinDampingRatio: Double?

        public init(stiffness: Double, dampingRatio: Double, activationLength: Double, bindDuration: Double,
                    pinDampingRatio: Double? = nil) {
            self.stiffness = stiffness
            self.dampingRatio = dampingRatio
            self.activationLength = activationLength
            self.bindDuration = bindDuration
            self.pinDampingRatio = pinDampingRatio
        }

        var isValid: Bool {
            stiffness.isFinite && stiffness > 0 && dampingRatio.isFinite && dampingRatio >= 0
                && activationLength.isFinite && activationLength > 0 && bindDuration.isFinite && bindDuration > 0
                && (pinDampingRatio.map { $0.isFinite && $0 >= 0 } ?? true)
        }
    }

    public enum SceneError: Error, CustomStringConvertible {
        case invalidBodies
        case invalidFrame
        case unsupportedCommand(String)
        case stepFailed(String)

        public var description: String {
            switch self {
            case .invalidBodies: return "scene requires unique positive body IDs, valid assets and finite inputs"
            case .invalidFrame: return "realElapsed must be finite and nonnegative; maxSubsteps must be in 1...32"
            case let .unsupportedCommand(reason): return "fixed scene command unsupported: \(reason)"
            case let .stepFailed(reason): return "fixed scene step failed: \(reason)"
            }
        }
    }

    public struct InitialBody {
        public struct RestoredGas {
            public struct Component: Equatable {
                public let speciesID: String
                public let moleFraction: Double

                public init(speciesID: String, moleFraction: Double) {
                    self.speciesID = speciesID
                    self.moleFraction = moleFraction
                }
            }

            public let fillRatio: Double
            public let components: [Component]
            public let tied: Bool
            public let autoInflating: Bool
            public let autoInflateSpeciesID: String
            public let birthScale: Double
            public let sizeMultiplier: Double

            public init(fillRatio: Double, components: [Component], tied: Bool, autoInflating: Bool,
                        autoInflateSpeciesID: String, birthScale: Double, sizeMultiplier: Double) {
                self.fillRatio = fillRatio
                self.components = components
                self.tied = tied
                self.autoInflating = autoInflating
                self.autoInflateSpeciesID = autoInflateSpeciesID
                self.birthScale = birthScale
                self.sizeMultiplier = sizeMultiplier
            }
        }

        public let id: BalloonID
        public let asset: BalloonMeshAsset
        /// Translation of the asset's standard frame in world metres.
        public let offset: Vector2
        public let layer: BalloonLayer
        public var color: BalloonColor
        public var decor: BalloonDecor
        public var layerIsExplicit: Bool
        public let restoredGas: RestoredGas?
        /// Target boundary centroid when restoring an archive; offsets apply only to new probe bodies.
        public let restoredCentroid: Vector2?
        public let retreatDisabled: Bool
        public let isRemoving: Bool
        /// Stored Q71 preferences only. Local neck inflation timing is not mapped by the default model.
        public var neckSoftnessOverride: Double?
        /// Nil only until scene construction copies the shape default for a newly created body.
        public var neckSoftnessDefault: Double?

        public init(id: BalloonID, asset: BalloonMeshAsset, offset: Vector2 = .zero,
                    layer: BalloonLayer = .normal, color: BalloonColor = .ice,
                    decor: BalloonDecor = .none, layerIsExplicit: Bool = false,
                    restoredGas: RestoredGas? = nil, restoredCentroid: Vector2? = nil,
                    retreatDisabled: Bool = false, isRemoving: Bool = false,
                    neckSoftnessOverride: Double? = nil, neckSoftnessDefault: Double? = nil) {
            self.id = id
            self.asset = asset
            self.offset = offset
            self.layer = layer
            self.color = color
            self.decor = decor
            self.layerIsExplicit = layerIsExplicit
            self.restoredGas = restoredGas
            self.restoredCentroid = restoredCentroid
            self.retreatDisabled = retreatDisabled
            self.isRemoving = isRemoving
            self.neckSoftnessOverride = neckSoftnessOverride
            self.neckSoftnessDefault = neckSoftnessDefault
        }
    }

    public struct Frame: Equatable {
        public struct BoundedCommit: Equatable {
            public let splitDepth: Int
            public let finalCorrection: Double
            public let positiveEnergyResidual: Double
            public let energyAllowance: Double
        }

        public struct GasComponent: Equatable {
            public let speciesID: String
            public let moles: Double
        }

        public struct Body: Equatable {
            public let id: BalloonID
            public let shape: BalloonShape
            public let color: BalloonColor
            public let decor: BalloonDecor
            public let isSelected: Bool
            public let layer: BalloonLayer
            public let layerIsExplicit: Bool
            public let isRemoving: Bool
            public let loopSizes: [Int]
            public let boundaryPositions: [Vector2]
            public let boundaryVelocities: [Vector2]
            public let contactNormals: [ContactNormalSnapshot]
            public let isGrabbed: Bool
            public let isPinned: Bool
            public let areaResidual: Double
            public let massCentroid: Vector2
            public let totalMoles: Double
            public let standardMoles: Double
            public let gasSpeciesID: String
            public let gasMolarMass: Double
            public let gasComposition: [GasComponent]
            public let autoInflateSpeciesID: String
            public let isAutoInflating: Bool
            public let isNozzleTied: Bool
            public let sizeScale: Double
            public let sizeMultiplier: Double
        }

        public struct Pair: Equatable {
            public enum State: String {
                case excluded
                case deferred
                case admitted
            }

            public let idA: BalloonID
            public let idB: BalloonID
            public let state: State
        }

        public struct Window: Equatable {
            public let id: Int
            public let frame: BoardRect
            public let layer: BalloonLayer
            public let cornerRadius: Double
            public let blocksAllBalloonLayers: Bool
            public let keyframeCount: Int
        }

        public let tick: Int
        public let worldTime: Double
        public let advancedTime: Double
        public let effectiveTimeScale: Double
        public let achievedTimeScale: Double
        public let timeRemainder: Double
        public let substeps: Int
        public let committedSegments: Int
        /// Read-only counters copied from the successful WorldStepResult. Zero when no physical step ran.
        public let splitCount: Int
        public let extraF1Segments: Int
        public let seedDeferralRetries: Int
        public let frozenIslandCount: Int
        /// Q65 policy state at the committed frame boundary; identities are in scene order.
        public let sleepingBalloonIDs: [BalloonID]
        public var sleepingBodyCount: Int { sleepingBalloonIDs.count }
        /// Actual solve records and final awake groups across accepted pieces, independent of configured worker count.
        public let islandSolveCount: Int
        public let maximumSolvedIslandBodyCount: Int
        public let maximumFinalAwakeIslandCount: Int
        public let recoveryCount: Int
        /// Highest consecutive frozen-segment count among bodies at the last committed segment of this frame.
        public let finalConsecutiveFreezeCount: Int
        /// Real windows whose pair with body 0 is admitted at the committed end of this frame.
        public let admittedWindowCount: Int
        /// End-of-frame pair state and pairBlock for each real window of body 0, in window order.
        public let windowPairReading: String
        /// Committed window-pair admitted -> deferred transitions; this does not distinguish Q79 from F3.
        public let windowAdmittedToDeferredTransitions: Int
        /// Empty unless the experimental Q77 fallback committed a capped, nonconverged segment.
        public let boundedCommits: [BoundedCommit]
        public let activeCrossContactRows: Int
        public let isPaused: Bool
        public let bodies: [Body]
        public let pairs: [Pair]
        public let windows: [Window]
        public let nextGasSpeciesID: String
    }

    private var world: World
    private var sceneBodies: [InitialBody]
    private var indexByID: [BalloonID: Int]
    private var nextID: BalloonID
    private let assetsByShape: [BalloonShape: BalloonMeshAsset]
    private let connectionTuning: ConnectionTuning?
    private struct RestoreRequest {
        let position: Vector2
        let fill: Double
        let species: GasSpecies
        let tied: Bool
        let autoInflating: Bool
        let layer: BalloonLayer
        let layerIsExplicit: Bool
        let retreatDisabled: Bool
        let sizeScale: Double
        let sizeMultiplier: Double
        let neckSoftnessOverride: Double?
        let neckSoftnessDefault: Double
    }
    private struct SpawnRequest {
        let shape: BalloonShape
        let color: BalloonColor
        let decor: BalloonDecor
        let restore: RestoreRequest?
    }
    private var spawnQueue: [SpawnRequest] = []
    /// Read only on the scene-owning thread, then publish under the App lock.
    public var hasPendingBirths: Bool { !spawnQueue.isEmpty }
    private var removingIDs: Set<BalloonID> = []
    private var birthScaleByID: [BalloonID: Double]
    private var sizeMultiplierByID: [BalloonID: Double]
    private var selectedIDs: Set<BalloonID> = []
    private struct PendingExplicitLayer {
        let layer: BalloonLayer
        let value: Bool
    }
    /// A layer command changes the World only at the next accepted piece start; its metadata follows that same commit.
    private var pendingExplicitLayerByID: [BalloonID: PendingExplicitLayer] = [:]
    /// Ordered like World.configuration.windows; removeWindow compacts both arrays together.
    private var windowIDs: [Int]
    private var pendingObstacles: ObstacleSnapshot?
    private var committedDisplays: [DisplayRegion]
    private var committedWindows: [WindowObstacle]
    private var rng: RandomSource
    private struct DragGesture {
        let id: BalloonID
        let cursorOffset: Vec2
    }
    private var dragGesture: DragGesture?
    private var grabID: BalloonID?
    private struct SurfaceGesture {
        let id: BalloonID
        var mode: SurfaceForceMode
        var boosted: Bool
    }
    /// Deferred surface gestures reuse the existing cursor-pull grab anchor; mode and boost are retained tags.
    private var surfaceGesture: SurfaceGesture?
    /// Temporary grab promotion preserves the retreat cause and never becomes an explicit layer choice.
    private var layerBeforeGrabPromotion: [BalloonID: WorldLayer] = [:]
    /// IF-3 has one active hold gesture; WorldGasCell owns its current direction and rate.
    private var inflateHoldID: BalloonID?
    private var pendingObstacleDiscontinuity = false
    /// A birth with no clear span needs the 1.x post-birth self-intersection watch before it can drive the App.
    /// The offscreen scene still records that birth for Q22 evidence; the App candidate stops at this boundary.
    public private(set) var requiresPostBirthSelfIntersectionWatch = false
    /// Retained settings include Codable-compatible legacy preferences that have no 2.x physical mapping.
    private(set) var settings: PhysicsSettings
    /// Visual bead chains are advanced once per committed frame and never feed forces back to World.
    private var ropeChains: [Int: RopeChain] = [:]
    private var activeRopeIDs: Set<Int> = []
    /// Q79 and N4/F1-F4 share this experimental opt-in until sustained product dynamics are accepted.
    private let automaticSeedDeferralEnabled: Bool
    private var isPaused = false
    private var tick = 0
    private var timeRemainder = 0.0
    /// Product tick before the increment of the frame that committed the current retreat, and the stable window IDs
    /// captured at that commit. Window compaction does not rewrite this record.
    private struct RetreatEpisode {
        var enteredTick: Int
        var blockerIDs: [Int]
    }
    private var retreatEpisodes: [BalloonID: RetreatEpisode] = [:]
    /// A retreated balloon whose entry tick or blocker IDs could not be taken from the committed event.
    private var retreatEpisodeUnreadable: Set<BalloonID> = []
    /// Wall time of the last successful `step`, same clock as the 1.x snapshot. Nil until a step has returned.
    private var measuredStepDuration: Double?
    private static let fixedSubstep = 1.0 / 240.0

    public init(bodies: [InitialBody], settings: PhysicsSettings, obstacles: ObstacleSnapshot = .empty,
                assets: [BalloonMeshAsset] = [], rng: RandomSource = RandomSource(seed: 0),
                nextGas: GasSpecies = .air, connectionTuning: ConnectionTuning? = nil,
                automaticSeedDeferralEnabled: Bool = false, ground: Ground? = nil,
                islandParallelism: Int = 1, cohortAssemblyParallelism: Bool = false,
                sparseBaseValuesBuffered: Bool = false) throws {
        let ids = bodies.map(\.id)
        guard ids.allSatisfy({ $0 > 0 && $0 < Int.max }), Set(ids).count == ids.count,
              bodies.allSatisfy({ $0.offset.x.isFinite && $0.offset.y.isFinite
                  && ($0.restoredCentroid.map { $0.x.isFinite && $0.y.isFinite } ?? true)
                  && ($0.restoredCentroid == nil || $0.restoredGas != nil)
                  && Self.validNeckSoftness($0.neckSoftnessOverride)
                  && Self.validNeckSoftness($0.neckSoftnessDefault) }),
              settings.gravity.isFinite, settings.balloonFrictionSlider.isFinite,
              settings.windowFrictionSlider.isFinite, settings.timeScale.isFinite,
              Self.validObstacles(obstacles), connectionTuning?.isValid ?? true else {
            throw SceneError.invalidBodies
        }
        var catalog: [BalloonShape: BalloonMeshAsset] = [:]
        for asset in assets + bodies.map(\.asset) {
            guard let shape = BalloonShape(rawValue: asset.shape) else { throw SceneError.invalidBodies }
            catalog[shape] = asset
        }
        let gasSettings = try World2ProductProbe.makeGasSettings(settings, allowContentSpecies: true)
        var kernels: [Kernel] = []
        var registrations: [WorldGasRegistration] = []
        for body in bodies {
            let size = body.restoredGas.map { $0.birthScale * $0.sizeMultiplier }
                ?? settings.sizeScale(for: body.asset.shape)
            guard size.isFinite, size > 0 else { throw SceneError.invalidBodies }
            let scaled = try World2ProductProbe.scaledAsset(body.asset, by: size)
            var kernel = try World2ProductProbe.makeKernel(asset: scaled, latexMass: settings.latex.latexMass)
            let translation: Vec2
            if let target = body.restoredCentroid {
                let current = kernel.state.positions.prefix(body.asset.vertexCount).reduce(Vec2.zero, +)
                    / Double(body.asset.vertexCount)
                translation = Vec2(x: target.x, y: target.y) - current
            } else {
                translation = Vec2(x: body.offset.x, y: body.offset.y)
            }
            kernel.state.positions = kernel.state.positions.map { $0 + translation }
            kernels.append(kernel)
            let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(scaled))
            registrations.append(try WorldGasRegistration.make(file: file))
        }
        var configuration = WorldConfiguration()
        configuration.islandParallelism = islandParallelism
        configuration.cohortAssemblyParallelism = cohortAssemblyParallelism && (2...4).contains(islandParallelism)
        configuration.sparseBaseValuesBuffered = sparseBaseValuesBuffered
        configuration.balloonSleepEnabled = settings.effectiveBalloonSleepOptions.enabled
        configuration.balloonSleepAfterSeconds = settings.effectiveBalloonSleepOptions.stillSeconds
        configuration.diagnostics = .none
        configuration.productIslandSeed = automaticSeedDeferralEnabled
        configuration.productIslandCommit = automaticSeedDeferralEnabled
        configuration.productBoundedCommit = automaticSeedDeferralEnabled ? .standard : nil
        var retreat = WorldRetreatConfiguration()
        retreat.settings = Self.retreatSettings(settings)
        configuration.retreat = retreat
        configuration.windowSeparation = true
        configuration.balloonFriction = FrictionCoefficient.mu(slider: min(max(settings.balloonFrictionSlider, 0), 100))
        configuration.windowFriction = FrictionCoefficient.mu(slider: min(max(settings.windowFrictionSlider, 0), 100))
        let rotation = settings.effectiveHandRotationOptions
        configuration.handRotation = HandRotationSettings(allowRotationWhileMoving: rotation.allowRotationWhileMoving,
                                                          allowSpinWhileGrabbed: rotation.allowSpinWhileGrabbed)
        configuration.reduceSolverIterationsWhenOverloaded = settings.effectiveReduceSolverIterationsWhenOverloaded
        configuration.ground = ground
        configuration.windows = obstacles.windows.map { Self.window($0, at: 0) }
        var world = try World(bodies: kernels, configuration: configuration,
                              layers: bodies.map { Self.worldLayer($0.layer) })
        if !obstacles.displays.isEmpty {
            try world.setBoundaryScene(Self.boundaryScene(displays: obstacles.displays, mode: settings.boundaryMode))
        }
        world.setGasSettings(gasSettings)
        try world.setNextGas(Self.contentSpecies(.air, settings: settings))
        for index in bodies.indices {
            let restored = bodies[index].restoredGas
            if let restored {
                guard restored.fillRatio.isFinite, restored.fillRatio > 0,
                      restored.birthScale.isFinite, restored.birthScale > 0,
                      restored.sizeMultiplier.isFinite, (0.25...4.0).contains(restored.sizeMultiplier) else {
                    throw SceneError.invalidBodies
                }
            }
            world.registerGas(body: index, registration: registrations[index], tied: restored?.tied ?? true,
                              molePath: true, standardRatio: restored?.fillRatio)
            if let restored {
                let mixture = try restored.components.map { component in
                    (species: try Self.contentSpecies(id: component.speciesID, settings: settings),
                     fraction: component.moleFraction)
                }
                try world.restoreGasMixture(mixture, body: index)
                if restored.autoInflating {
                    try world.setNextGas(Self.contentSpecies(id: restored.autoInflateSpeciesID, settings: settings))
                    world.gasAutoInflate(true, body: index)
                }
            }
            if restored != nil && bodies[index].layer != .normal && !bodies[index].layerIsExplicit {
                world.registerSpawnedBehind(body: index)
            }
            if bodies[index].retreatDisabled { world.setRetreatDisabled(true, body: index) }
            if bodies[index].isRemoving { world.setRemoving(true, body: index) }
        }
        try world.setNextGas(Self.contentSpecies(nextGas, settings: settings))
        if bodies.contains(where: { $0.restoredGas != nil }) { _ = world.applyGasMassUpdate() }
        if settings.softness != 50 {
            for index in bodies.indices { world.setSoftness(settings.softness, body: index) }
        }
        self.world = world
        self.sceneBodies = bodies.map { input in
            var body = input
            body.neckSoftnessDefault = input.neckSoftnessDefault ?? settings.neckSoftnessDefault(for: input.asset.shape)
            return body
        }
        self.removingIDs = Set(bodies.filter(\.isRemoving).map(\.id))
        self.indexByID = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
        self.nextID = (ids.max() ?? 0) + 1
        self.assetsByShape = catalog
        self.connectionTuning = connectionTuning
        self.birthScaleByID = Dictionary(uniqueKeysWithValues: bodies.map {
            ($0.id, $0.restoredGas?.birthScale ?? settings.sizeScale(for: $0.asset.shape))
        })
        self.sizeMultiplierByID = Dictionary(uniqueKeysWithValues: bodies.map { ($0.id, $0.restoredGas?.sizeMultiplier ?? 1.0) })
        self.windowIDs = obstacles.windows.map(\.id)
        self.committedDisplays = obstacles.displays
        self.committedWindows = obstacles.windows
        self.rng = rng
        self.settings = settings
        self.automaticSeedDeferralEnabled = automaticSeedDeferralEnabled
    }

    public func snapshot() -> Frame {
        makeFrame(advancedTime: 0, substeps: 0, committedSegments: 0)
    }

    /// Include minority gases with nonzero moles, in the same registry order used by the App's settings guard.
    public func renderGasSpeciesInUse() throws -> [GasSpecies] {
        let used = Set(world.gas.cells.compactMap { $0 }.flatMap { cell in
            cell.mixture.components.filter { $0.moles > 0 }.map { $0.species.id }
        })
        let ordered = GasSpecies.gasSlots.filter { used.contains($0.rawValue) }
        guard Set(ordered.map(\.rawValue)) == used else {
            throw SceneError.unsupportedCommand("gas usage readback contains an unregistered species")
        }
        return ordered
    }

    /// Physically sourced geometry and gas values for the existing renderer. Assemble `renderWorldSnapshot()` for the
    /// full product snapshot; this call does not include connections or retreat diagnostics.
    public func renderSnapshotBalloons() throws -> [BalloonSnapshot] {
        let readings = world.productBodyReadings(windowIDs: windowIDs)
        return try sceneBodies.enumerated().map { index, input in
            let asset = input.asset
            let state = world.bodies[index].kernel.state
            let boundary = Array(state.positions.prefix(asset.vertexCount))
            let n = asset.vertexCount
            guard n > 0, boundary.count == n, asset.unstretchedEdgeLength.count == n,
                  let baseScale = birthScaleByID[input.id], let multiplier = sizeMultiplierByID[input.id],
                  let cell = world.gas.cell(index), cell.liquidVolume == 0,
                  let shape = BalloonShape(rawValue: asset.shape),
                  let species = GasSpecies(rawValue: cell.speciesID) else {
                throw SceneError.unsupportedCommand("render snapshot lacks asset, size or supported gas-only state")
            }
            let scale = baseScale * multiplier
            guard scale.isFinite, scale > 0 else {
                throw SceneError.unsupportedCommand("render snapshot has invalid physical size")
            }
            var lambda = [Float](repeating: 1, count: n)
            for loop in asset.loops {
                guard loop.count >= 3, loop.start >= 0, loop.start + loop.count <= n else {
                    throw SceneError.unsupportedCommand("render snapshot has invalid boundary loops")
                }
                for i in loop.start..<(loop.start + loop.count) {
                    let prev = i == loop.start ? loop.start + loop.count - 1 : i - 1
                    let next = i + 1 == loop.start + loop.count ? loop.start : i + 1
                    let firstRest = asset.unstretchedEdgeLength[prev] * scale
                    let secondRest = asset.unstretchedEdgeLength[i] * scale
                    guard firstRest.isFinite, firstRest > 0, secondRest.isFinite, secondRest > 0 else {
                        throw SceneError.unsupportedCommand("render snapshot has invalid unstretched boundary lengths")
                    }
                    let first = (boundary[i] - boundary[prev]).length / firstRest
                    let second = (boundary[next] - boundary[i]).length / secondRest
                    guard first.isFinite, second.isFinite else {
                        throw SceneError.unsupportedCommand("render snapshot has nonfinite boundary stretch")
                    }
                    lambda[i] = Float(min(max((first + second) * 0.5, 0), asset.lambdaMax))
                }
            }
            let regions: [(String, [Int])] = asset.chambers.map { ($0.name, $0.vertexIDs) }
                + asset.throats.map { ($0.name, $0.vertexIDs) }
            var regionShape: [Float] = []
            regionShape.reserveCapacity(regions.count)
            for (name, vertices) in regions {
                guard vertices.count >= 3, vertices.allSatisfy({ boundary.indices.contains($0) }),
                      let table = asset.areaTables.first(where: { $0.regionName == name }) else {
                    throw SceneError.unsupportedCommand("render snapshot lacks region area table")
                }
                var twiceArea = 0.0
                for edge in vertices.indices {
                    let a = boundary[vertices[edge]]
                    let b = boundary[vertices[(edge + 1) % vertices.count]]
                    twiceArea += a.x * b.y - a.y * b.x
                }
                let area = abs(twiceArea) * 0.5 / (scale * scale)
                guard area.isFinite, area > 0 else {
                    throw SceneError.unsupportedCommand("render snapshot has invalid physical region area")
                }
                regionShape.append(Float(table.shapeParameter(forArea: area)))
            }
            let knot = asset.nozzle.knot
            let lips = asset.nozzle.lips
            guard knot.count == 2, lips.count == 2,
                  (knot + lips).allSatisfy({ boundary.indices.contains($0) }) else {
                throw SceneError.unsupportedCommand("render snapshot lacks nozzle vertices")
            }
            let knotMid = (boundary[knot[0]] + boundary[knot[1]]) * 0.5
            let lipMid = (boundary[lips[0]] + boundary[lips[1]]) * 0.5
            let axis = lipMid - knotMid
            guard axis.length.isFinite, axis.length > 0 else {
                throw SceneError.unsupportedCommand("render snapshot has degenerate nozzle axis")
            }
            let nozzle = NozzleSnapshot(base: SIMD2(Float(knotMid.x), Float(knotMid.y)),
                                        axis: SIMD2(Float(axis.x / axis.length), Float(axis.y / axis.length)),
                                        isTied: cell.tied,
                                        lipWidth: Float((boundary[lips[0]] - boundary[lips[1]]).length))
            let pressure = cell.map.state(moles: cell.moles).pressure - cell.map.ambientPressure
            guard pressure.isFinite, cell.standardMoles > 0 else {
                throw SceneError.unsupportedCommand("render snapshot has invalid gas pressure or standard amount")
            }
            let centroid = boundary.reduce(Vec2.zero, +) / Double(n)
            var snapshot = BalloonSnapshot(id: input.id, shape: shape, color: input.color,
                                           layer: Self.productLayer(world.layers[index]),
                                           vertices: boundary.map { SIMD2(Float($0.x), Float($0.y)) },
                                           loopSizes: asset.loops.map(\.count), lambdaPerVertex: lambda,
                                           regionShape: regionShape, nozzle: nozzle,
                                           contactNormals: readings[index].contactNormals,
                                           isSelected: selectedIDs.contains(input.id),
                                           isGrabbed: readings[index].isGrabbed, isPinned: readings[index].isPinned,
                                           isAutoInflating: cell.autoInflating,
                                           pressureDeltaPa: pressure, totalMoles: cell.moles,
                                           fillRatio: cell.moles / cell.standardMoles, dominantSpecies: species,
                                           centroid: SIMD2(Float(centroid.x), Float(centroid.y)), decor: input.decor,
                                           retreatDisabled: world.retreat.disabled[index],
                                           neckSoftnessOverride: input.neckSoftnessOverride,
                                           neckSoftnessDefault: input.neckSoftnessDefault!,
                                           sizeScale: scale, sizeMultiplier: multiplier)
            snapshot.layerIsExplicit = input.layerIsExplicit
            snapshot.windowContactGeometrySolved = true
            return snapshot
        }
    }

    /// Endpoints and shared nodes from the committed 2.x connection state. Bead simulation is a separate visual input.
    public func renderSnapshotConnections() throws -> (connections: [ConnectionSnapshot],
                                                       sharedNozzleNodes: [SharedNozzleNodeSnapshot]) {
        let readings = world.productConnectionReadings()
        func point(_ value: Vec2) -> SIMD2<Float> { SIMD2(Float(value.x), Float(value.y)) }
        var bands: [ConnectionSnapshot] = []
        for band in readings.bands {
            guard sceneBodies.indices.contains(band.sourceBody), band.source.isFinite, band.target.isFinite else {
                throw SceneError.unsupportedCommand("connection readback has an invalid source or endpoint")
            }
            let sourceID = sceneBodies[band.sourceBody].id
            let points: [SIMD2<Float>]
            if band.isActive {
                guard let chain = ropeChains[band.id] else {
                    throw SceneError.unsupportedCommand("active connection has no committed bead chain")
                }
                points = chain.beads.map { SIMD2(Float($0.x), Float($0.y)) }
                guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
                    throw SceneError.unsupportedCommand("connection bead chain has a nonfinite point")
                }
            } else {
                // Design I: a window that is absent draws no beads. This empty list is that state, not a missing chain.
                points = []
            }
            if let target = band.targetBody {
                guard sceneBodies.indices.contains(target) else {
                    throw SceneError.unsupportedCommand("connection readback has an invalid body target")
                }
                bands.append(ConnectionSnapshot(kind: .rubberBandBalloon, balloonA: sourceID,
                                                balloonB: sceneBodies[target].id, windowID: nil,
                                                endpointA: point(band.source), endpointB: point(band.target),
                                                isActive: band.isActive, points: points, id: band.id))
            } else if let stableID = band.stableWindowID
                ?? band.windowIndex.flatMap({ windowIDs.indices.contains($0) ? windowIDs[$0] : nil }) {
                bands.append(ConnectionSnapshot(kind: .rubberBandWindow, balloonA: sourceID,
                                                balloonB: nil, windowID: stableID,
                                                endpointA: point(band.source), endpointB: point(band.target),
                                                isActive: band.isActive, points: points,
                                                windowEdgeAnchor: band.windowEdgeAnchor, id: band.id))
            } else {
                throw SceneError.unsupportedCommand("connection readback lost its stable window ID")
            }
        }
        let nodes = try readings.nodes.map { node -> SharedNozzleNodeSnapshot in
            guard let position = node.position, position.isFinite,
                  node.members.allSatisfy({ sceneBodies.indices.contains($0) }) else {
                throw SceneError.unsupportedCommand("shared nozzle readback lacks a physical knot position")
            }
            return SharedNozzleNodeSnapshot(members: node.members.map { sceneBodies[$0].id },
                                            position: point(position))
        }
        return (bands, nodes)
    }

    /// Per-balloon retreat diagnostics from the committed controller state and the current committed readings.
    /// Blocker identity is the stable window ID captured at entry. Later removal or reinsertion changes indices only;
    /// an absent blocker stays in `blockerIDs` and drops out of `blockersStillTracked` and the overlap sum.
    public func renderRetreatDiagnostics() throws -> [RetreatDiagnostic] {
        if sceneBodies.isEmpty { return [] }
        guard let retreatSettings = world.configuration.retreat?.settings else {
            throw SceneError.unsupportedCommand("retreat diagnostic has no committed controller settings")
        }
        let readings = world.productRetreatReadings()
        guard readings.count == sceneBodies.count, world.retreat.states.count == sceneBodies.count else {
            throw SceneError.unsupportedCommand("retreat readings do not match the committed balloons")
        }
        let crowding = try Self.crowding(world: world, displays: committedDisplays, at: world.obstacleTime)
        let coverLine = RetreatStateMachine.coverageReleaseThreshold(
            threshold: retreatSettings.coverageThreshold, hysteresis: retreatSettings.coverageHysteresis)
        var diagnostics: [RetreatDiagnostic] = []
        diagnostics.reserveCapacity(sceneBodies.count)
        for (index, input) in sceneBodies.enumerated() {
            let state = world.retreat.states[index]
            let reading = readings[index]
            guard let shape = BalloonShape(rawValue: input.asset.shape) else {
                throw SceneError.unsupportedCommand("retreat diagnostic has an unregistered shape")
            }
            guard !reading.boundary.isEmpty, !reading.freeShape.isEmpty else {
                throw SceneError.unsupportedCommand("retreat diagnostic has no committed outline for balloon \(input.id)")
            }
            let box = P3RetreatRect.bounding(reading.boundary)
            let allOverlap = P3RetreatController.overlapRatio(reading.windows, box: box) { $0.blocksNormalLayer }
            let squeeze = worstSqueeze(boundary: reading.boundary, free: reading.freeShape)
            let enteredTick: Int
            let blockerIDs: [Int]
            let blockerOverlap: Double
            let released: Bool
            if state.isRetreated {
                guard let episode = retreatEpisodes[input.id], !retreatEpisodeUnreadable.contains(input.id),
                      let reason = state.reason else {
                    throw SceneError.unsupportedCommand("retreated balloon \(input.id) has no committed entry tick")
                }
                var stableReading = try readingsTaggedWithStableWindowIDs(reading)
                // A body may be removed after the last controller step. The diagnostic reports current committed
                // free area, while the next controller step will consume it; do not use the prior frame's crowd flag.
                stableReading.crowded = crowding > 1
                var stableState = state
                stableState.blockers = episode.blockerIDs
                enteredTick = episode.enteredTick
                blockerIDs = episode.blockerIDs
                blockerOverlap = P3RetreatController.overlapRatio(stableReading.windows, box: box) {
                    episode.blockerIDs.contains($0.id)
                }
                released = P3RetreatController.returns(stableState, reason: reason, readings: stableReading,
                                                      box: box, settings: retreatSettings)
            } else if !state.blockers.isEmpty || retreatEpisodeUnreadable.contains(input.id) {
                throw SceneError.unsupportedCommand(
                    "balloon \(input.id) is not retreated but still has blocker or entry state")
            } else {
                enteredTick = -1
                blockerIDs = []
                blockerOverlap = P3RetreatController.overlapRatio(reading.windows, box: box) { state.blockers.contains($0.id) }
                released = false
            }
            guard allOverlap.isFinite, blockerOverlap.isFinite, reading.areaDeficit.isFinite, reading.coverage.isFinite,
                  squeeze.isFinite else {
                throw SceneError.unsupportedCommand("retreat diagnostic has a nonfinite reading for balloon \(input.id)")
            }
            let layer = Self.productLayer(world.layers[index])
            let pinned = reading.isPinned
            let verdict: String
            if layer == .normal {
                verdict = "普通层，正常"
            } else if pinned {
                verdict = "贴住中：层级由贴住决定，不参与退避归还"
            } else if input.layerIsExplicit {
                verdict = "用户显式摆的层级：按设计永不自动归还（右键菜单选「跟随普通窗口」即可放开）"
            } else if !state.isRetreated {
                verdict = "**异常**：在非普通层却没有任何退避状态，四条返回判据都不会跑，它永远回不来"
            } else if released {
                verdict = "返回判据已成立，下一帧应当回普通层；仍停在这里就是缺陷"
            } else {
                verdict = "窗口还压着，按设计继续留在后层"
            }
            let tracked = blockerIDs.filter { windowIDs.contains($0) }.sorted()
            diagnostics.append(RetreatDiagnostic(
                id: input.id, shape: shape, layer: layer, layerIsExplicit: input.layerIsExplicit,
                isPinned: pinned, isRetreated: state.isRetreated, reason: Self.retreatReasonText(state.reason),
                enteredTick: enteredTick, retreatedSeconds: state.retreatedDuration,
                blockerIDs: blockerIDs, blockersStillTracked: tracked,
                coverage: reading.coverage, coverageReleaseBelow: coverLine,
                allWindowOverlap: allOverlap, allWindowOverlapLimit: P3RetreatTiming.crushReleaseMaxOverlap,
                blockerOverlap: blockerOverlap, blockerOverlapLimit: P3RetreatTiming.squeezeReleaseMaxOverlap,
                crowding: crowding, crowdingReleaseBelow: 1,
                areaDeficit: reading.areaDeficit, worstSqueeze: squeeze,
                // Design I and the P3-H controller: 2.x has no retreat speed limit. Both remaining timers are that
                // defined constant, not a measured duration and not a placeholder for an unknown value.
                speedLimitRemaining: 0, normalLayerEntryRemaining: 0,
                releaseSatisfied: released, verdict: verdict))
        }
        return diagnostics
    }

    /// One `WorldSnapshot` whose every field is a committed 2.x value or a design constant. A missing measurement,
    /// an unreadable retreat entry, or an active connection without its bead chain throws and returns nothing.
    public func renderWorldSnapshot() throws -> WorldSnapshot {
        guard let stepDuration = measuredStepDuration, stepDuration.isFinite, stepDuration >= 0 else {
            throw SceneError.unsupportedCommand("world snapshot has no measured step duration")
        }
        let balloons = try renderSnapshotBalloons()
        let links = try renderSnapshotConnections()
        let species = try renderGasSpeciesInUse()
        let diagnostics = try renderRetreatDiagnostics()
        guard diagnostics.count == balloons.count,
              diagnostics.map(\.id) == balloons.map(\.id) else {
            throw SceneError.unsupportedCommand("retreat diagnostics do not cover the committed balloons")
        }
        var snapshot = WorldSnapshot(tick: tick, simTime: world.time, balloons: balloons,
                                     connections: links.connections, sharedNozzleNodes: links.sharedNozzleNodes,
                                     isPaused: isPaused,
                                     effectiveTimeScale: isPaused ? 0 : settings.effectiveTimeScale,
                                     stepDuration: stepDuration,
                                     // Design I: 2.x has no frame displacement clamp. The count is the defined constant 0.
                                     frameDisplacementClampCount: 0, gasSpeciesInUse: species)
        snapshot.retreatDiagnostics = diagnostics
        snapshot.connectionWindowIDs = windowIDs
        return snapshot
    }

    /// Test and integration evidence for the installed planes and their admission states.
    func boundaryPairs(for id: BalloonID) -> [(WorldHalfPlane, WorldPairState)]? {
        guard let index = indexByID[id] else { return nil }
        return world.wallPlanes[index].indices.map { wall in
            (world.wallPlanes[index][wall], world.wallPairState(body: index, wall: wall))
        }
    }

    /// One product-sized frame. The caller supplies the same real elapsed time and substep cap used by the App loop.
    /// World receives fixed 1/240 s substeps; an over-cap frame drops whole excess steps instead of enlarging dt.
    /// The optional obstacle sample is held until a physical substep; `obstacleDiscontinuity` restarts its window pairs.
    /// Commands and the physical frame are committed together; a failed solve keeps the prior World and tick.
    public func step(realElapsed: Double, maxSubsteps: Int? = nil,
                     commands: [WorldCommand] = [], obstacles: ObstacleSnapshot? = nil,
                     obstacleDiscontinuity: Bool = false) throws -> Frame {
        try step(realElapsed: realElapsed, maxSubsteps: maxSubsteps, commands: commands, obstacles: obstacles,
                 obstacleDiscontinuity: obstacleDiscontinuity, terminationOnly: false)
    }

    /// Release-only recovery after a rejected product frame. No births, geometry changes or physical time can run.
    /// Snapshot/archive validation participates in this bounded transaction; a failed validator restores all touched state.
    public func endGesturesAfterRejectedFrame(_ commands: [WorldCommand],
                                              validate: (Frame, WorldSnapshot) throws -> Void = { _, _ in }) throws -> (Frame, WorldSnapshot) {
        guard !commands.isEmpty, commands.allSatisfy({ command in
            switch command {
            case .grabEnd, .dragEnd, .inflateHoldEnd, .surfaceForceEnd: return true
            default: return false
            }
        }) else { throw SceneError.unsupportedCommand("termination recovery accepts only gesture ends") }
        let priorWorld = world
        let priorDrag = dragGesture
        let priorGrab = grabID
        let priorSurface = surfaceGesture
        let priorHold = inflateHoldID
        let priorPromotions = layerBeforeGrabPromotion
        let priorExplicitLayers = pendingExplicitLayerByID
        let priorTick = tick
        let priorDuration = measuredStepDuration
        var accepted = false
        defer {
            if !accepted {
                world = priorWorld
                dragGesture = priorDrag
                grabID = priorGrab
                surfaceGesture = priorSurface
                inflateHoldID = priorHold
                layerBeforeGrabPromotion = priorPromotions
                pendingExplicitLayerByID = priorExplicitLayers
                tick = priorTick
                measuredStepDuration = priorDuration
            }
        }
        let frame = try step(realElapsed: 0, maxSubsteps: nil, commands: commands, obstacles: nil,
                             obstacleDiscontinuity: false, terminationOnly: true)
        let snapshot = try renderWorldSnapshot()
        try validate(frame, snapshot)
        accepted = true
        return (frame, snapshot)
    }

    private func step(realElapsed: Double, maxSubsteps: Int?, commands: [WorldCommand],
                      obstacles: ObstacleSnapshot?, obstacleDiscontinuity: Bool,
                      terminationOnly: Bool) throws -> Frame {
        guard realElapsed.isFinite, realElapsed >= 0,
              maxSubsteps.map({ (1...32).contains($0) }) ?? true else { throw SceneError.invalidFrame }
        let stepStarted = DispatchTime.now().uptimeNanoseconds
        if let obstacles, !Self.validObstacles(obstacles) {
            throw SceneError.unsupportedCommand("invalid display or window snapshot")
        }
        var nextSettings = settings
        var nextPaused = isPaused
        var checkedDragID = dragGesture?.id
        var checkedGrabID = grabID
        var checkedSurfaceID = surfaceGesture?.id
        var checkedHoldID = inflateHoldID
        var checkedRemovingIDs = removingIDs
        for command in commands {
            switch command {
            case .pause: nextPaused = true
            case .resume: nextPaused = false
            case let .applySettings(value):
                var baseline = nextSettings
                baseline.timeScale = value.timeScale
                baseline.gravity = value.gravity
                baseline.softness = value.softness
                baseline.ambientPressure = value.ambientPressure
                baseline.ambientMedium = value.ambientMedium
                baseline.maxBalloonCount = value.maxBalloonCount
                baseline.singleInflateVolume = value.singleInflateVolume
                baseline.singleDeflateVolume = value.singleDeflateVolume
                baseline.singlePuffSmoothingDuration = value.singlePuffSmoothingDuration
                baseline.majorChangeTransitionDuration = value.majorChangeTransitionDuration
                baseline.allowOverInflation = value.allowOverInflation
                baseline.overInflationRecoverySlider = value.overInflationRecoverySlider
                baseline.overInflationRecoveryLocation = value.overInflationRecoveryLocation
                baseline.skinLeakEnabled = value.skinLeakEnabled
                baseline.skinLeakRate = value.skinLeakRate
                baseline.nozzleLeakEnabled = value.nozzleLeakEnabled
                baseline.nozzleLeakRate = value.nozzleLeakRate
                baseline.autoInflateRate = value.autoInflateRate
                baseline.autoTieOnInflate = value.autoTieOnInflate
                baseline.deflatePlacement = value.deflatePlacement
                baseline.handRotationOptions = value.handRotationOptions
                baseline.reduceSolverIterationsWhenOverloaded = value.reduceSolverIterationsWhenOverloaded
                baseline.balloonSleepOptions = value.balloonSleepOptions
                baseline.globalSizeScale = value.globalSizeScale
                baseline.shapeSizeScale = value.shapeSizeScale
                baseline.shapeNeckSoftnessDefault = value.shapeNeckSoftnessDefault
                baseline.boundaryMode = value.boundaryMode
                baseline.maxSqueezeSlider = value.maxSqueezeSlider
                baseline.maxBalloonSqueezeSlider = value.maxBalloonSqueezeSlider
                baseline.maxAreaDeficitSlider = value.maxAreaDeficitSlider
                // Legacy displacement clamp is retained as metadata; the 2.x solver never applies it.
                baseline.maxFrameDisplacement = value.maxFrameDisplacement
                baseline.retreatCoverageThreshold = value.retreatCoverageThreshold
                baseline.retreatCoverageHysteresis = value.retreatCoverageHysteresis
                baseline.retreatFrontEnabled = value.retreatFrontEnabled
                baseline.retreatBehindEnabled = value.retreatBehindEnabled
                baseline.retreatBehindProbability = value.retreatBehindProbability
                guard value.timeScale.isFinite, value.gravity.isFinite, value.maxBalloonCount > 0,
                      value.effectiveBalloonSleepOptions.stillSeconds.isFinite,
                      (0.5...60.0).contains(value.effectiveBalloonSleepOptions.stillSeconds),
                      value.maxFrameDisplacement.isFinite, (0.001...1.0).contains(value.maxFrameDisplacement),
                      baseline == value else {
                    throw SceneError.unsupportedCommand("settings change includes an unmapped physical parameter")
                }
                _ = try World2ProductProbe.makeGasSettings(value, allowContentSpecies: true)
                nextSettings = value
            case .setOverloaded: break
            case .setLayer(let ids, _, _):
                guard ids.allSatisfy({ indexByID[$0] != nil }) else {
                    throw SceneError.unsupportedCommand("layer change requires known IDs")
                }
            case let .setRetreatDisabled(id, _):
                guard indexByID[id] != nil, !checkedRemovingIDs.contains(id) else {
                    throw SceneError.unsupportedCommand("retreat switch requires an active ID")
                }
            case let .addBalloon(shape, _, _, count):
                guard count >= 0, assetsByShape[shape] != nil else {
                    throw SceneError.unsupportedCommand("birth requires a registered mesh and nonnegative count")
                }
            case let .restoreBalloon(shape, _, position, fill, species, _, _, _, _, _, _,
                                     neckOverride, neckDefault, sizeScale, multiplier, _, materialArchive, fluidArchive):
                guard materialArchive == nil && fluidArchive == nil else {
                    throw SceneError.unsupportedCommand("ordinary material archive is not a World2 recipe")
                }
                let effectiveMultiplier = multiplier ?? 1
                let effectiveScale = sizeScale ?? nextSettings.sizeScale(for: shape.rawValue) * effectiveMultiplier
                guard assetsByShape[shape] != nil, position.x.isFinite, position.y.isFinite,
                      fill.isFinite, fill > 0, effectiveMultiplier.isFinite,
                      (0.25...4).contains(effectiveMultiplier), effectiveScale.isFinite, effectiveScale > 0,
                      Self.validNeckSoftness(neckOverride), Self.validNeckSoftness(neckDefault) else {
                    throw SceneError.unsupportedCommand("restore requires a supported mesh, finite state and valid stored neck preferences")
                }
                _ = try Self.contentSpecies(species, settings: nextSettings)
            case let .setNeckSoftnessOverride(id, value):
                guard indexByID[id] != nil, !checkedRemovingIDs.contains(id),
                      value.map({ $0.isFinite }) ?? true else {
                    throw SceneError.unsupportedCommand("neck preference requires an active ID and finite value")
                }
            case let .removeBalloon(id):
                guard indexByID[id] != nil else { throw SceneError.unsupportedCommand("unknown removal ID") }
                checkedRemovingIDs.insert(id)
                if checkedDragID == id { checkedDragID = nil }
                if checkedGrabID == id { checkedGrabID = nil }
                if checkedSurfaceID == id { checkedSurfaceID = nil }
                if checkedHoldID == id { checkedHoldID = nil }
            case let .grabBegin(id, point):
                guard point.x.isFinite, point.y.isFinite, indexByID[id] != nil,
                      !checkedRemovingIDs.contains(id) else {
                    throw SceneError.unsupportedCommand("grab requires a finite point on an active body")
                }
                checkedGrabID = id
                checkedSurfaceID = nil
            case let .grabMove(point):
                guard point.x.isFinite, point.y.isFinite, checkedGrabID != nil else {
                    throw SceneError.unsupportedCommand("grab move requires an active gesture and finite point")
                }
            case .grabEnd:
                checkedGrabID = nil
                checkedSurfaceID = nil
            case let .surfaceForceBegin(id, point, _, _):
                guard point.x.isFinite, point.y.isFinite, indexByID[id] != nil,
                      !checkedRemovingIDs.contains(id), checkedGrabID == id else {
                    throw SceneError.unsupportedCommand("surface cursor pull requires a finite point and its active grab ID")
                }
                checkedSurfaceID = id
            case let .surfaceForceMove(point):
                guard point.x.isFinite, point.y.isFinite, let id = checkedSurfaceID, checkedGrabID == id else {
                    throw SceneError.unsupportedCommand("surface cursor move requires its active grab and a finite point")
                }
            case .surfaceForceSet:
                guard let id = checkedSurfaceID, checkedGrabID == id else {
                    throw SceneError.unsupportedCommand("surface cursor setting requires its active grab")
                }
            case .surfaceForceEnd:
                checkedSurfaceID = nil
            case let .dragBegin(id, point):
                guard point.x.isFinite, point.y.isFinite, indexByID[id] != nil,
                      !checkedRemovingIDs.contains(id) else {
                    throw SceneError.unsupportedCommand("drag requires a finite point and an active body")
                }
                checkedDragID = id
            case let .dragMove(point):
                guard point.x.isFinite, point.y.isFinite, checkedDragID != nil else {
                    throw SceneError.unsupportedCommand("drag move requires an active gesture and finite point")
                }
            case .dragEnd:
                checkedDragID = nil
            case let .setSizeMultiplier(id, value):
                guard value.isFinite, indexByID[id] != nil, !removingIDs.contains(id) else {
                    throw SceneError.unsupportedCommand("size change requires a finite multiplier and an existing active ID")
                }
            case let .setColor(id, _), let .setDecor(id, _):
                guard indexByID[id] != nil else { throw SceneError.unsupportedCommand("unknown metadata ID") }
            case let .inflate(id, _, cursor):
                guard indexByID[id] != nil, !checkedRemovingIDs.contains(id),
                      cursor.map({ $0.x.isFinite && $0.y.isFinite }) ?? true else {
                    throw SceneError.unsupportedCommand("uniform inflation requires an active ID and an optional finite cursor")
                }
            case let .setGas(id, species):
                guard indexByID[id] != nil, !checkedRemovingIDs.contains(id) else {
                    throw SceneError.unsupportedCommand("gas replacement requires an active ID")
                }
                _ = try Self.contentSpecies(species, settings: nextSettings)
            case let .setNextGas(species):
                _ = try Self.contentSpecies(species, settings: nextSettings)
            case let .inflateHoldBegin(id, _, cursor):
                guard indexByID[id] != nil, !checkedRemovingIDs.contains(id),
                      cursor.map({ $0.x.isFinite && $0.y.isFinite }) ?? true else {
                    throw SceneError.unsupportedCommand("uniform inflation hold requires an active ID and an optional finite cursor")
                }
                checkedHoldID = id
            case .inflateHoldSet:
                break // Like 1.x, changing direction without an active hold is a no-op.
            case .inflateHoldEnd:
                checkedHoldID = nil
            case let .autoInflate(id, _), let .openNozzle(id), let .tieNozzle(id):
                guard indexByID[id] != nil, !removingIDs.contains(id) else {
                    throw SceneError.unsupportedCommand("gas command requires an active ID")
                }
            case let .selectionChanged(ids):
                guard ids.allSatisfy({ indexByID[$0] != nil }) else {
                    throw SceneError.unsupportedCommand("selection contains an unknown ID")
                }
            case let .connect(a, b):
                guard connectionTuning != nil, a != b, indexByID[a] != nil, indexByID[b] != nil,
                      !checkedRemovingIDs.contains(a), !checkedRemovingIDs.contains(b) else {
                    throw SceneError.unsupportedCommand("balloon connection needs explicit G parameters and active distinct IDs")
                }
            case let .connectToWindow(id, windowID, point):
                guard connectionTuning != nil, indexByID[id] != nil, !checkedRemovingIDs.contains(id),
                      windowIDs.contains(windowID), point.x.isFinite, point.y.isFinite else {
                    throw SceneError.unsupportedCommand("window connection needs explicit G parameters and a tracked window")
                }
            case let .connectToWindowEdge(id, windowID, anchor):
                guard connectionTuning != nil, indexByID[id] != nil, !checkedRemovingIDs.contains(id),
                      windowIDs.contains(windowID), anchor.isValid else {
                    throw SceneError.unsupportedCommand("window edge connection needs explicit G parameters, a tracked window and a valid anchor")
                }
            case let .bindForever(ids):
                guard connectionTuning != nil, ids.count >= 2, Set(ids).count == ids.count,
                      ids.allSatisfy({ indexByID[$0] != nil && !checkedRemovingIDs.contains($0) }) else {
                    throw SceneError.unsupportedCommand("shared nozzle needs explicit G parameters and distinct active IDs")
                }
            case let .disconnect(ids, _):
                guard ids.allSatisfy({ indexByID[$0] != nil }) else {
                    throw SceneError.unsupportedCommand("disconnect contains an unknown ID")
                }
            case .disconnectConnection:
                break // Stale menus or repeated deletion are no-ops, not a failed physical frame.
            case .reconnectConnectionToWindowEdge:
                break // Validate against the current candidate below; a stale replacement never deletes the old rope.
            case let .pin(id, point):
                guard connectionTuning?.pinDampingRatio != nil, indexByID[id] != nil,
                      !checkedRemovingIDs.contains(id), point.x.isFinite, point.y.isFinite else {
                    throw SceneError.unsupportedCommand("pin needs explicit damping and a finite point on an active ID")
                }
            case let .unpin(id):
                guard indexByID[id] != nil else { throw SceneError.unsupportedCommand("unpin contains an unknown ID") }
            default: throw SceneError.unsupportedCommand("command is not mapped by the fixed scene")
            }
        }
        let retreatEventBaseline = world.retreat.events.count
        var nextRetreatEpisodes = retreatEpisodes
        var nextRetreatUnreadable = retreatEpisodeUnreadable
        var candidate = world
        if nextSettings != settings {
            var gasSettings = try World2ProductProbe.makeGasSettings(nextSettings, allowContentSpecies: true)
            gasSettings.ambientPressure = candidate.gas.settings.ambientPressure
            gasSettings.ambientDensity = candidate.gas.settings.ambientDensity
            candidate.setGasSettings(gasSettings)
            if nextSettings.ambientPressure != settings.ambientPressure ||
                nextSettings.ambientMedium != settings.ambientMedium || nextSettings.gravity != settings.gravity {
                if candidate.environment == nil {
                    candidate.enableEnvironment(gravity: Vec2(x: 0, y: -settings.gravity))
                }
                let density = try World2ProductProbe.environmentSpecies(nextSettings)
                    .environmentDensity(pressure: nextSettings.ambientPressure)
                try candidate.setEnvironment(density: density, pressure: nextSettings.ambientPressure,
                                             gravity: Vec2(x: 0, y: -nextSettings.gravity))
            }
        }
        if nextSettings.softness != settings.softness {
            for body in candidate.bodies.indices {
                candidate.setSoftness(nextSettings.softness, body: body)
            }
        }
        var nextBodies = sceneBodies
        var nextIndex = indexByID
        var candidateNextID = nextID
        var nextSpawnQueue = spawnQueue
        var nextRemovingIDs = removingIDs
        var nextBirthScales = birthScaleByID
        var nextMultipliers = sizeMultiplierByID
        var nextSelectedIDs = selectedIDs
        var nextPendingExplicitLayer = pendingExplicitLayerByID
        var nextWindowIDs = windowIDs
        var nextRNG = rng
        var nextRequiresSpawnWatch = requiresPostBirthSelfIntersectionWatch
        var nextDrag = dragGesture
        var nextGrabID = grabID
        var nextSurface = surfaceGesture
        var nextGrabPromotions = layerBeforeGrabPromotion
        var nextHoldID = inflateHoldID
        let nextObstacles = obstacles ?? pendingObstacles
        let nextDisplays = nextObstacles?.displays ?? committedDisplays
        let birthWindows = nextObstacles?.windows ?? committedWindows
        let nextDiscontinuity = pendingObstacleDiscontinuity || obstacleDiscontinuity || (isPaused && !nextPaused)
        if nextSettings.effectiveHandRotationOptions != settings.effectiveHandRotationOptions {
            let options = nextSettings.effectiveHandRotationOptions
            candidate.setHandRotation(HandRotationSettings(allowRotationWhileMoving: options.allowRotationWhileMoving,
                                                           allowSpinWhileGrabbed: options.allowSpinWhileGrabbed))
        }
        if nextSettings.effectiveReduceSolverIterationsWhenOverloaded != settings.effectiveReduceSolverIterationsWhenOverloaded {
            candidate.setReduceSolverIterationsWhenOverloaded(nextSettings.effectiveReduceSolverIterationsWhenOverloaded)
        }
        if nextSettings.effectiveBalloonSleepOptions != settings.effectiveBalloonSleepOptions {
            let options = nextSettings.effectiveBalloonSleepOptions
            candidate.setBalloonSleep(enabled: options.enabled, after: options.stillSeconds)
        }
        if Self.retreatInputsChanged(from: settings, to: nextSettings) {
            candidate.setRetreatSettings(Self.retreatSettings(nextSettings))
        }
        func effectiveLayer(_ index: Int) -> WorldLayer {
            candidate.pairFilter.pendingLayers[index] ?? candidate.layers[index]
        }
        func restoreGrabPromotion(_ id: BalloonID) {
            guard let original = nextGrabPromotions.removeValue(forKey: id), let index = nextIndex[id],
                  !candidate.hands.pinned[index], effectiveLayer(index) == .front else { return }
            var retreated = candidate.retreat.states[index].isRetreated
            // Zero-time command batches can precede the first controller piece. Read its queued causes in order.
            for command in candidate.retreat.commands[index] {
                switch command {
                case .reset, .disable: retreated = false
                case .registerSpawnedBehind(let layer), .registerManualOnce(let layer): retreated = layer != .normal
                }
            }
            if retreated {
                candidate.setGrabPromotedLayer(original, body: index)
                if let pending = nextPendingExplicitLayer[id] {
                    nextPendingExplicitLayer[id] = PendingExplicitLayer(layer: Self.productLayer(original), value: pending.value)
                }
            }
        }
        for command in commands {
            switch command {
            case let .setOverloaded(value): candidate.setOverloaded(value)
            case let .setLayer(ids, layer, sticky):
                for id in ids {
                    let index = nextIndex[id]!
                    nextGrabPromotions.removeValue(forKey: id)
                    candidate.commandLayer(Self.worldLayer(layer), body: index, sticky: sticky)
                    nextPendingExplicitLayer[id] = PendingExplicitLayer(layer: layer, value: sticky && layer != .normal)
                }
            case let .setRetreatDisabled(id, disabled):
                candidate.setRetreatDisabled(disabled, body: nextIndex[id]!)
            case let .removeBalloon(id):
                nextGrabPromotions.removeValue(forKey: id)
                if nextSurface?.id == id { nextSurface = nil }
                if nextGrabID == id {
                    candidate.endHand(.grab, body: nextIndex[id]!)
                    nextGrabID = nil
                }
                if nextDrag?.id == id {
                    candidate.endHand(.move, body: nextIndex[id]!)
                    nextDrag = nil
                }
                if nextHoldID == id {
                    candidate.gasHold(nil, body: nextIndex[id]!)
                    nextHoldID = nil
                }
                candidate.setRemoving(true, body: nextIndex[id]!)
                nextRemovingIDs.insert(id)
            case let .grabBegin(id, point):
                nextSurface = nil
                if let previous = nextGrabID {
                    candidate.endHand(.grab, body: nextIndex[previous]!)
                    restoreGrabPromotion(previous)
                }
                let index = nextIndex[id]!
                if effectiveLayer(index) != .normal && !candidate.hands.pinned[index] {
                    nextGrabPromotions[id] = effectiveLayer(index)
                    candidate.setGrabPromotedLayer(.front, body: index)
                    if let pending = nextPendingExplicitLayer[id] {
                        nextPendingExplicitLayer[id] = PendingExplicitLayer(layer: .front, value: pending.value)
                    }
                }
                let anchor = HandAnchor.grab(kernel: candidate.bodies[index].kernel,
                                             point: Vec2(x: point.x, y: point.y), gravity: nextSettings.gravity)
                candidate.beginHand(.grab, anchor, body: index)
                nextGrabID = id
            case let .grabMove(point):
                candidate.moveHand(.grab, to: Vec2(x: point.x, y: point.y), body: nextIndex[nextGrabID!]!)
            case .grabEnd:
                if let id = nextGrabID {
                    candidate.endHand(.grab, body: nextIndex[id]!)
                    restoreGrabPromotion(id)
                }
                nextGrabID = nil
                nextSurface = nil
            case let .surfaceForceBegin(id, point, mode, boosted):
                nextSurface = SurfaceGesture(id: id, mode: mode, boosted: boosted)
                candidate.moveHand(.grab, to: Vec2(x: point.x, y: point.y), body: nextIndex[id]!)
            case let .surfaceForceMove(point):
                candidate.moveHand(.grab, to: Vec2(x: point.x, y: point.y), body: nextIndex[nextSurface!.id]!)
            case let .surfaceForceSet(mode, boosted):
                nextSurface?.mode = mode
                nextSurface?.boosted = boosted
            case .surfaceForceEnd:
                nextSurface = nil
            case let .dragBegin(id, point):
                if let previous = nextDrag { candidate.endHand(.move, body: nextIndex[previous.id]!) }
                let index = nextIndex[id]!
                let anchor = HandAnchor.move(kernel: candidate.bodies[index].kernel, gravity: nextSettings.gravity)
                let cursor = Vec2(x: point.x, y: point.y)
                candidate.beginHand(.move, anchor, body: index)
                nextDrag = DragGesture(id: id, cursorOffset: cursor - anchor.target)
            case let .dragMove(point):
                let gesture = nextDrag!
                candidate.moveHand(.move, to: Vec2(x: point.x, y: point.y) - gesture.cursorOffset,
                                   body: nextIndex[gesture.id]!)
            case .dragEnd:
                if let gesture = nextDrag { candidate.endHand(.move, body: nextIndex[gesture.id]!) }
                nextDrag = nil
            case let .addBalloon(shape, color, decor, count):
                let free = max(0, nextSettings.maxBalloonCount - nextBodies.count - nextSpawnQueue.count)
                let accepted = min(count, free)
                if accepted > 0 {
                    nextSpawnQueue.append(contentsOf: repeatElement(SpawnRequest(shape: shape, color: color,
                                                                                 decor: decor, restore: nil), count: accepted))
                }
            case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating,
                                     layer, decor, explicit, retreatDisabled, neckOverride, neckDefault, sizeScale, multiplier, _, materialArchive, fluidArchive):
                guard materialArchive == nil && fluidArchive == nil else {
                    throw SceneError.unsupportedCommand("ordinary material archive is not a World2 recipe")
                }
                guard nextBodies.count + nextSpawnQueue.count < nextSettings.maxBalloonCount else { break }
                let effectiveMultiplier = multiplier ?? 1
                let effectiveScale = sizeScale ?? nextSettings.sizeScale(for: shape.rawValue) * effectiveMultiplier
                nextSpawnQueue.append(SpawnRequest(shape: shape, color: color, decor: decor,
                    restore: RestoreRequest(position: position, fill: fill, species: species,
                                            tied: tied, autoInflating: autoInflating, layer: layer,
                                            layerIsExplicit: explicit && layer != .normal,
                                            retreatDisabled: retreatDisabled, sizeScale: effectiveScale,
                                            sizeMultiplier: effectiveMultiplier,
                                            neckSoftnessOverride: neckOverride,
                                            neckSoftnessDefault: neckDefault ?? nextSettings.neckSoftnessDefault(for: shape.rawValue))))
            case let .setSizeMultiplier(id, rawValue):
                guard !nextRemovingIDs.contains(id), let index = nextIndex[id],
                      let base = nextBirthScales[id], let oldMultiplier = nextMultipliers[id] else {
                    throw SceneError.unsupportedCommand("cannot resize a removing or missing body")
                }
                let multiplier = min(max(rawValue, 0.25), 4.0)
                if multiplier == oldMultiplier { break }
                let oldSize = base * oldMultiplier
                let newSize = base * multiplier
                let factor = newSize / oldSize
                let asset = nextBodies[index].asset
                let scaled = try World2ProductProbe.scaledAsset(asset, by: newSize)
                var kernel = try World2ProductProbe.makeKernel(asset: scaled, latexMass: nextSettings.latex.latexMass)
                let prior = candidate.bodies[index].kernel.state
                guard kernel.state.positions.count == prior.positions.count else {
                    throw SceneError.unsupportedCommand("resized asset topology differs from the committed body")
                }
                let center = prior.positions.prefix(asset.vertexCount).reduce(Vec2.zero, +) / Double(asset.vertexCount)
                kernel.state.positions = prior.positions.map { center + ($0 - center) * factor }
                kernel.state.velocities = prior.velocities
                let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(scaled))
                let registration = try WorldGasRegistration.make(file: file)
                try candidate.replaceBodySize(at: index, kernel: kernel, registration: registration)
                nextMultipliers[id] = multiplier
            case let .setNeckSoftnessOverride(id, value):
                // Preserve the preference without inventing a physical mapping or resetting the gas/shape.
                nextBodies[nextIndex[id]!].neckSoftnessOverride = value.map { min(max($0, 0), 100) }
            case let .setColor(id, color): nextBodies[nextIndex[id]!].color = color
            case let .setDecor(id, decor): nextBodies[nextIndex[id]!].decor = decor
            // A finite cursor is accepted for command compatibility; the default gas model remains uniform.
            case let .inflate(id, mode, _):
                guard !nextRemovingIDs.contains(id), let index = nextIndex[id] else {
                    throw SceneError.unsupportedCommand("cannot inflate a removing or missing body")
                }
                switch mode {
                case .once: candidate.gasInflateOnce(body: index)
                case .deflateOnce: candidate.gasDeflateOnce(body: index)
                case .toStandard: candidate.gasRamp(body: index, to: .standard)
                case .fillToStandard: candidate.gasRamp(body: index, to: .standard, increasingOnly: true)
                case .toMax: candidate.gasRamp(body: index, to: .maximum)
                case .toEmpty: candidate.gasRamp(body: index, to: .empty)
                }
            case let .setGas(id, species):
                guard !nextRemovingIDs.contains(id), let index = nextIndex[id] else {
                    throw SceneError.unsupportedCommand("cannot replace gas of a removing or missing body")
                }
                try candidate.setGas(Self.contentSpecies(species, settings: nextSettings), body: index)
            case let .setNextGas(species):
                try candidate.setNextGas(Self.contentSpecies(species, settings: nextSettings))
            case let .inflateHoldBegin(id, deflate, _):
                guard !nextRemovingIDs.contains(id), let index = nextIndex[id] else {
                    throw SceneError.unsupportedCommand("cannot hold-inflate a removing or missing body")
                }
                if let previous = nextHoldID { candidate.gasHold(nil, body: nextIndex[previous]!) }
                candidate.gasHold(deflate ? -1 : 1, body: index)
                nextHoldID = id
            case let .inflateHoldSet(deflate):
                if let id = nextHoldID { candidate.gasHold(deflate ? -1 : 1, body: nextIndex[id]!) }
            case .inflateHoldEnd:
                if let id = nextHoldID { candidate.gasHold(nil, body: nextIndex[id]!) }
                nextHoldID = nil
            case let .autoInflate(id, on):
                guard !nextRemovingIDs.contains(id), let index = nextIndex[id] else {
                    throw SceneError.unsupportedCommand("cannot auto-inflate a removing or missing body")
                }
                candidate.gasAutoInflate(on, body: index)
            case let .openNozzle(id):
                guard !nextRemovingIDs.contains(id), let index = nextIndex[id] else {
                    throw SceneError.unsupportedCommand("cannot open the nozzle of a removing or missing body")
                }
                candidate.setNozzleTied(false, body: index)
            case let .tieNozzle(id):
                guard !nextRemovingIDs.contains(id), let index = nextIndex[id] else {
                    throw SceneError.unsupportedCommand("cannot tie the nozzle of a removing or missing body")
                }
                candidate.setNozzleTied(true, body: index)
            case let .selectionChanged(ids): nextSelectedIDs = Set(ids)
            case let .connect(a, b):
                let tuning = connectionTuning!
                try candidate.connectBalloons(Self.nozzleAnchor(body: nextIndex[a]!, asset: nextBodies[nextIndex[a]!].asset),
                                              Self.nozzleAnchor(body: nextIndex[b]!, asset: nextBodies[nextIndex[b]!].asset),
                                              stiffness: tuning.stiffness, dampingRatio: tuning.dampingRatio,
                                              activationLength: tuning.activationLength)
            case let .connectToWindow(id, windowID, point):
                let tuning = connectionTuning!
                let index = nextIndex[id]!
                try candidate.connectToWindow(Self.nozzleAnchor(body: index, asset: nextBodies[index].asset),
                                              window: nextWindowIDs.firstIndex(of: windowID)!,
                                              clickLocal: Vec2(x: point.x, y: point.y),
                                              stiffness: tuning.stiffness, dampingRatio: tuning.dampingRatio,
                                              activationLength: tuning.activationLength,
                                              stableWindowID: windowID)
            case let .connectToWindowEdge(id, windowID, anchor):
                let tuning = connectionTuning!
                let index = nextIndex[id]!
                try candidate.connectToWindowEdge(Self.nozzleAnchor(body: index, asset: nextBodies[index].asset),
                                                  window: nextWindowIDs.firstIndex(of: windowID)!,
                                                  anchor: WorldWindowEdgeAnchor(edge: .init(rawValue: anchor.edge.rawValue)!, t: anchor.t),
                                                  stiffness: tuning.stiffness, dampingRatio: tuning.dampingRatio,
                                                  activationLength: tuning.activationLength,
                                                  stableWindowID: windowID)
            case let .bindForever(ids):
                let members = try ids.map { id -> WorldSharedNozzleMember in
                    let index = nextIndex[id]!
                    let asset = nextBodies[index].asset
                    guard let throat = asset.throats.first(where: { $0.isNozzle && $0.name == asset.nozzle.regionName }),
                          asset.nozzle.lips.count == 2 else {
                        throw SceneError.unsupportedCommand("shared nozzle asset lacks ordered nozzle geometry")
                    }
                    return WorldSharedNozzleMember(body: index, nozzleVertices: throat.vertexIDs,
                                                   lips: (asset.nozzle.lips[0], asset.nozzle.lips[1]))
                }
                let anchors = ids.map { id in
                    let index = nextIndex[id]!
                    return Self.nozzleAnchor(body: index, asset: nextBodies[index].asset)
                }
                try candidate.bindForever(anchors, nozzleMembers: members, duration: connectionTuning!.bindDuration)
            case let .disconnect(ids, kinds):
                candidate.disconnect(ids.compactMap { nextIndex[$0] },
                                     kinds: WorldConnectionKinds(rawValue: kinds.rawValue))
            case let .disconnectConnection(id):
                candidate.disconnectConnection(id: id)
            case let .reconnectConnectionToWindowEdge(connectionID, windowID, anchor):
                guard anchor.isValid, let window = nextWindowIDs.firstIndex(of: windowID),
                      let target = (nextObstacles?.windows ?? committedWindows).first(where: { $0.id == windowID }),
                      !target.blocksAllBalloonLayers, anchor.point(in: target.frame) != nil,
                      let band = candidate.connections.bands.first(where: { $0.id == connectionID }),
                      band.isActive, case let .window(oldWindow, _) = band.endpoint,
                      nextWindowIDs.indices.contains(oldWindow),
                      (nextObstacles?.windows ?? committedWindows).contains(where: {
                          $0.id == (band.stableWindowID ?? nextWindowIDs[oldWindow])
                      }),
                      nextBodies.indices.contains(band.source.body),
                      !nextRemovingIDs.contains(nextBodies[band.source.body].id) else { break }
                candidate.reconnectConnectionToWindowEdge(id: connectionID, window: window,
                    anchor: WorldWindowEdgeAnchor(edge: .init(rawValue: anchor.edge.rawValue)!, t: anchor.t),
                    stableWindowID: windowID)
            case let .pin(id, point):
                nextGrabPromotions.removeValue(forKey: id)
                try candidate.pin(body: nextIndex[id]!, at: Vec2(x: point.x, y: point.y),
                                  dampingRatio: connectionTuning!.pinDampingRatio!)
            case let .unpin(id):
                nextGrabPromotions.removeValue(forKey: id)
                candidate.unpin(body: nextIndex[id]!)
            default: break
            }
        }
        for _ in 0..<(terminationOnly ? 0 : min(PhysicsWorld.maxSpawnsPerTick, nextSpawnQueue.count)) {
            guard nextBodies.count < nextSettings.maxBalloonCount else {
                nextSpawnQueue.removeAll()
                break
            }
            guard candidateNextID < Int.max else { throw SceneError.unsupportedCommand("BalloonID exhausted") }
            let birth = nextSpawnQueue.removeFirst()
            let asset = assetsByShape[birth.shape]!
            let multiplier = birth.restore?.sizeMultiplier ?? 1
            let baseSize = birth.restore.map { $0.sizeScale / $0.sizeMultiplier }
                ?? nextSettings.sizeScale(for: birth.shape.rawValue)
            let scaled = try World2ProductProbe.scaledAsset(asset, by: baseSize * multiplier)
            var kernel = try World2ProductProbe.makeKernel(asset: scaled, latexMass: nextSettings.latex.latexMass)
            if let restore = birth.restore {
                let current = kernel.state.positions.prefix(asset.vertexCount).reduce(Vec2.zero, +)
                    / Double(asset.vertexCount)
                let offset = Vec2(x: restore.position.x, y: restore.position.y) - current
                kernel.state.positions = kernel.state.positions.map { $0 + offset }
            } else if !nextDisplays.isEmpty {
                let box = Self.bounds(of: kernel.state.positions.prefix(asset.vertexCount))
                let otherBoxes = nextBodies.indices.compactMap { index -> BoardRect? in
                    guard candidate.layers[index] == .normal,
                          !nextRemovingIDs.contains(nextBodies[index].id) else { return nil }
                    return Self.bounds(of: candidate.bodies[index].kernel.state.positions.prefix(nextBodies[index].asset.vertexCount))
                }
                let placement = Self.spawnPosition(halfWidth: box.width / 2, halfHeight: box.height / 2,
                                                   displays: nextDisplays, windows: birthWindows,
                                                   others: otherBoxes, rng: &nextRNG)
                if !placement.fits { nextRequiresSpawnWatch = true }
                // The placement search treats `placement.center` as the center of the boundary AABB.
                // A shape's vertex mean can differ from its box center (notably bunny). Translating by
                // the mean can put the boundary through a display wall even when the searched box fits.
                let boxCenter = Vec2(x: (box.minX + box.maxX) * 0.5,
                                     y: (box.minY + box.maxY) * 0.5)
                let offset = Vec2(x: placement.center.x, y: placement.center.y) - boxCenter
                kernel.state.positions = kernel.state.positions.map { $0 + offset }
            }
            let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(scaled))
            let registration = try WorldGasRegistration.make(file: file)
            let index = try candidate.insertBody(kernel, layer: Self.worldLayer(birth.restore?.layer ?? .normal))
            if let restore = birth.restore {
                let priorNextGas = candidate.gas.nextSpecies
                try candidate.setNextGas(Self.contentSpecies(restore.species, settings: nextSettings))
                candidate.registerGas(body: index, registration: registration, tied: restore.tied,
                                      molePath: true, standardRatio: restore.fill)
                if restore.autoInflating { candidate.gasAutoInflate(true, body: index) }
                try candidate.setNextGas(priorNextGas)
                if restore.layer != .normal && !restore.layerIsExplicit {
                    candidate.registerSpawnedBehind(body: index)
                }
                if restore.retreatDisabled { candidate.setRetreatDisabled(true, body: index) }
                _ = candidate.applyGasMassUpdate()
            } else {
                candidate.registerGas(body: index, registration: registration, tied: true, molePath: true)
            }
            if nextSettings.softness != 50 {
                candidate.setSoftness(nextSettings.softness, body: index)
            }
            let body = InitialBody(id: candidateNextID, asset: asset, layer: birth.restore?.layer ?? .normal,
                                   color: birth.color, decor: birth.decor,
                                   layerIsExplicit: birth.restore?.layerIsExplicit ?? false,
                                   retreatDisabled: birth.restore?.retreatDisabled ?? false,
                                   neckSoftnessOverride: birth.restore?.neckSoftnessOverride,
                                   neckSoftnessDefault: birth.restore?.neckSoftnessDefault
                                       ?? nextSettings.neckSoftnessDefault(for: birth.shape.rawValue))
            nextBodies.append(body)
            nextIndex[candidateNextID] = index
            nextBirthScales[candidateNextID] = baseSize
            nextMultipliers[candidateNextID] = multiplier
            candidateNextID += 1
        }
        let requested = nextPaused ? 0 : realElapsed * nextSettings.effectiveTimeScale
        let accumulated = (nextPaused ? 0 : timeRemainder) + requested
        guard accumulated.isFinite else { throw SceneError.invalidFrame }
        let h = Self.fixedSubstep
        let ratio = accumulated / h
        let rounded = ratio.rounded()
        let snapToWhole = rounded >= 1 && abs(accumulated - rounded * h) <= 0.5 * h
            && abs(accumulated - rounded * h) <= 0.1 * accumulated
        let available = snapToWhole ? rounded : floor(ratio)
        // Resume begins with one fixed step; paused window travel has already become a new insertion.
        let cap = isPaused && !nextPaused ? 1 : (maxSubsteps ?? 32)
        let substeps = terminationOnly ? 0 : (available >= Double(cap) ? cap : Int(available))
        let advanced = Double(substeps) * h
        let nextRemainder = terminationOnly ? timeRemainder
            : (nextPaused || snapToWhole ? 0 : max(0, accumulated.truncatingRemainder(dividingBy: h)))
        var committedSegments = 0
        var islandSolveCount = 0
        var maximumSolvedIslandBodyCount = 0
        var maximumFinalAwakeIslandCount = 0
        var boundedCommits: [Frame.BoundedCommit] = []
        var splitCount = 0
        var extraF1Segments = 0
        var seedDeferralRetries = 0
        var frozenIslandCount = 0
        var recoveryCount = 0
        var finalConsecutiveFreezeCount = 0
        var admittedWindowCount = 0
        var windowPairReading = ""
        var windowAdmittedToDeferredTransitions = 0
        if substeps > 0 {
            if !nextDisplays.isEmpty || !committedDisplays.isEmpty {
                var dragged = nextDrag.map { Set([nextIndex[$0.id]!]) } ?? Set<Int>()
                if let nextGrabID { dragged.insert(nextIndex[nextGrabID]!) }
                try candidate.setBoundaryScene(Self.boundaryScene(displays: nextDisplays, mode: nextSettings.boundaryMode),
                                               draggedBodies: dragged)
            }
            if let nextObstacles {
                let disconnecting = Self.disconnectingWindowIDs(incoming: obstacles, deferred: pendingObstacles)
                for id in disconnecting { candidate.disconnectWindow(stableID: id) }
                try Self.updateWindows(in: &candidate, ids: &nextWindowIDs, from: nextObstacles,
                                       until: candidate.obstacleTime + advanced, discontinuity: nextDiscontinuity)
            }
            try Self.rebindRetreatBlockers(in: &candidate, bodies: nextBodies, windowIDs: nextWindowIDs,
                                           episodes: nextRetreatEpisodes)
            let crowding = try Self.crowding(world: candidate, displays: nextDisplays,
                                              at: candidate.obstacleTime + advanced)
            candidate.setRetreatCrowded(crowding > 1)
            let outcome = World2SeedDeferralRetry.run(
                world: &candidate, dt: advanced, substeps: substeps,
                gravity: Vec2(x: 0, y: -nextSettings.gravity), settings: nextSettings,
                bodyIDs: nextBodies.map(\.id), windowIDs: nextWindowIDs,
                enabled: automaticSeedDeferralEnabled
            )
            if let failure = outcome.result.failure {
                let suggestion = outcome.selection.map {
                    outcome.attempted
                        ? "; window deferral retry failed balloon=\($0.bodyID) window=\($0.windowID) source=\($0.source.rawValue)"
                        : "; unapplied window deferral candidate balloon=\($0.bodyID) window=\($0.windowID) source=\($0.source.rawValue)"
                } ?? ""
                throw SceneError.stepFailed(String(describing: failure.reason) + suggestion)
            }
            committedSegments = outcome.result.segments.count
            splitCount = outcome.result.splits
            extraF1Segments = outcome.result.productExtraSegments
            seedDeferralRetries = outcome.result.seedDeferralRetries
            frozenIslandCount = outcome.result.segments.reduce(0) { $0 + $1.frozenIslands.count }
            recoveryCount = outcome.result.segments.reduce(0) { $0 + $1.recoveryCount }
            islandSolveCount = outcome.result.segments.reduce(0) { $0 + $1.islandSolves.count }
            maximumSolvedIslandBodyCount = outcome.result.segments.flatMap(\.islandSolves).map { $0.bodies.count }.max() ?? 0
            maximumFinalAwakeIslandCount = outcome.result.segments.map { segment in
                segment.islands.filter { !segment.sleepingIslands.contains($0) }.count
            }.max() ?? 0
            finalConsecutiveFreezeCount = outcome.result.segments.last?.consecutiveFreezeCounts.max() ?? 0
            let firstWindow = candidate.configuration.obstacles.count
            if candidate.bodies.indices.contains(0) {
                let positions = candidate.bodies.map(\.kernel.state.positions)
                let frames = candidate.committedExternal
                windowPairReading = candidate.configuration.windows.indices.map { window in
                    let external = firstWindow + window
                    let state = candidate.pairState(body: 0, external: external).rawValue
                    let block = candidate.pairBlock(body: 0, external: external,
                                                    positions: positions, frames: frames).block?.rawValue ?? "clear"
                    return "\(state):\(block)"
                }.joined(separator: ",")
                admittedWindowCount = candidate.configuration.windows.indices.filter { window in
                    candidate.pairAdmitted[0][firstWindow + window]
                }.count
            }
            let firstWindowExternal = candidate.configuration.obstacles.count
            let endWindowExternal = firstWindowExternal + candidate.configuration.windows.count
            windowAdmittedToDeferredTransitions = outcome.result.segments.reduce(0) { count, segment in
                count + segment.pairTransitions.filter { transition in
                    guard transition.from == .admitted, transition.to == .deferred,
                          case let .external(_, external) = transition.pair else { return false }
                    return (firstWindowExternal..<endWindowExternal).contains(external)
                }.count
            }
            boundedCommits = outcome.result.segments.compactMap { segment in
                guard segment.boundedUnconvergedCommit else { return nil }
                return Frame.BoundedCommit(splitDepth: segment.splitDepth,
                                           finalCorrection: segment.boundedMaximumCorrection,
                                           positiveEnergyResidual: segment.boundedEnergyResidual,
                                           energyAllowance: segment.boundedEnergyAllowance)
            }
            for (id, pending) in nextPendingExplicitLayer {
                guard let index = nextIndex[id], Self.productLayer(candidate.layers[index]) == pending.layer else { continue }
                nextBodies[index].layerIsExplicit = pending.value
                nextPendingExplicitLayer.removeValue(forKey: id)
            }
            noteRetreatCommits(candidate: candidate, eventBaseline: retreatEventBaseline, bodies: nextBodies,
                               windowIDs: nextWindowIDs, enteredTick: tick, episodes: &nextRetreatEpisodes,
                               unreadable: &nextRetreatUnreadable)
            // A removing body no longer has screen-wall pairs; keep it until its material AABB leaves every display.
            for index in nextBodies.indices.reversed() where nextRemovingIDs.contains(nextBodies[index].id) {
                if !nextDisplays.isEmpty {
                    let boundary = candidate.bodies[index].kernel.state.positions.prefix(nextBodies[index].asset.vertexCount)
                    let box = Self.bounds(of: boundary)
                    if nextDisplays.contains(where: { Self.rectanglesIntersect($0.frame, box) }) { continue }
                }
                nextBirthScales.removeValue(forKey: nextBodies[index].id)
                nextMultipliers.removeValue(forKey: nextBodies[index].id)
                nextSelectedIDs.remove(nextBodies[index].id)
                try candidate.removeBody(at: index)
                nextBodies.remove(at: index)
            }
            nextIndex = Dictionary(uniqueKeysWithValues: nextBodies.enumerated().map { ($0.element.id, $0.offset) })
            nextRemovingIDs = nextRemovingIDs.filter { nextIndex[$0] != nil }
            nextPendingExplicitLayer = nextPendingExplicitLayer.filter { nextIndex[$0.key] != nil }
        }
        let liveIDs = Set(nextBodies.map(\.id))
        nextRetreatEpisodes = nextRetreatEpisodes.filter { liveIDs.contains($0.key) }
        nextRetreatUnreadable.formIntersection(liveIDs)
        world = candidate
        sceneBodies = nextBodies
        indexByID = nextIndex
        nextID = candidateNextID
        spawnQueue = nextSpawnQueue
        removingIDs = nextRemovingIDs
        birthScaleByID = nextBirthScales
        sizeMultiplierByID = nextMultipliers
        selectedIDs = nextSelectedIDs
        pendingExplicitLayerByID = nextPendingExplicitLayer
        windowIDs = nextWindowIDs
        if substeps > 0 {
            committedDisplays = nextDisplays
            if let nextObstacles { committedWindows = nextObstacles.windows }
        }
        rng = nextRNG
        requiresPostBirthSelfIntersectionWatch = nextRequiresSpawnWatch
        dragGesture = nextDrag
        grabID = nextGrabID
        surfaceGesture = nextSurface
        layerBeforeGrabPromotion = nextGrabPromotions.filter { id, _ in
            guard let index = nextIndex[id] else { return false }
            return (candidate.pairFilter.pendingLayers[index] ?? candidate.layers[index]) == .front
        }
        inflateHoldID = nextHoldID
        pendingObstacles = substeps > 0 ? nil : nextObstacles
        pendingObstacleDiscontinuity = substeps > 0 && nextObstacles != nil ? false : nextDiscontinuity
        settings = nextSettings
        isPaused = nextPaused
        timeRemainder = nextRemainder
        retreatEpisodes = nextRetreatEpisodes
        retreatEpisodeUnreadable = nextRetreatUnreadable
        tick += 1
        if !terminationOnly { advanceRopes(frameDt: advanced) }
        measuredStepDuration = Double(DispatchTime.now().uptimeNanoseconds - stepStarted) / 1e9
        return makeFrame(advancedTime: advanced, realElapsed: realElapsed, substeps: substeps,
                         committedSegments: committedSegments, boundedCommits: boundedCommits,
                         splitCount: splitCount, extraF1Segments: extraF1Segments,
                         seedDeferralRetries: seedDeferralRetries, frozenIslandCount: frozenIslandCount,
                         recoveryCount: recoveryCount, finalConsecutiveFreezeCount: finalConsecutiveFreezeCount,
                         islandSolveCount: islandSolveCount, maximumSolvedIslandBodyCount: maximumSolvedIslandBodyCount,
                         maximumFinalAwakeIslandCount: maximumFinalAwakeIslandCount,
                         admittedWindowCount: admittedWindowCount, windowPairReading: windowPairReading,
                         windowAdmittedToDeferredTransitions: windowAdmittedToDeferredTransitions)
    }

    private func advanceRopes(frameDt: Double) {
        let readings = world.productConnectionReadings().bands
        let liveIDs = Set(readings.map(\.id))
        ropeChains = ropeChains.filter { liveIDs.contains($0.key) }
        var nowActive: Set<Int> = []
        for band in readings where band.isActive {
            let a = Vector2(x: band.source.x, y: band.source.y)
            let b = Vector2(x: band.target.x, y: band.target.y)
            if ropeChains[band.id] == nil || !activeRopeIDs.contains(band.id) {
                ropeChains[band.id] = RopeChain(count: 8, from: a, to: b)
            }
            if frameDt > 0 {
                ropeChains[band.id]!.step(anchorA: a, anchorB: b, restLength: band.restLength,
                                          slack: settings.rubberBandSlack,
                                          gravity: Vector2(x: 0, y: -settings.gravity), dt: frameDt,
                                          retentionPerSecond: 0.4, iterations: 12)
            }
            nowActive.insert(band.id)
        }
        activeRopeIDs = nowActive
    }

    private func makeFrame(advancedTime: Double, realElapsed: Double = 0,
                           substeps: Int, committedSegments: Int,
                           boundedCommits: [Frame.BoundedCommit] = [],
                           splitCount: Int = 0, extraF1Segments: Int = 0,
                           seedDeferralRetries: Int = 0, frozenIslandCount: Int = 0,
                           recoveryCount: Int = 0, finalConsecutiveFreezeCount: Int = 0,
                           islandSolveCount: Int = 0, maximumSolvedIslandBodyCount: Int = 0,
                           maximumFinalAwakeIslandCount: Int = 0,
                           admittedWindowCount: Int = 0, windowPairReading: String = "",
                           windowAdmittedToDeferredTransitions: Int = 0) -> Frame {
        let productReadings = world.productBodyReadings(windowIDs: windowIDs)
        let bodies = sceneBodies.enumerated().map { index, input in
            let state = world.bodies[index].kernel.state
            let positions = state.positions
            let layer = Self.productLayer(world.layers[index])
            let cell = world.gas.cell(index)!
            return Frame.Body(id: input.id, shape: BalloonShape(rawValue: input.asset.shape)!,
                              color: input.color, decor: input.decor, isSelected: selectedIDs.contains(input.id), layer: layer,
                              layerIsExplicit: input.layerIsExplicit,
                              isRemoving: removingIDs.contains(input.id), loopSizes: input.asset.loops.map(\.count),
                              boundaryPositions: positions.prefix(input.asset.vertexCount).map { Vector2(x: $0.x, y: $0.y) },
                              boundaryVelocities: state.velocities.prefix(input.asset.vertexCount).map { Vector2(x: $0.x, y: $0.y) },
                              contactNormals: productReadings[index].contactNormals,
                              isGrabbed: productReadings[index].isGrabbed, isPinned: productReadings[index].isPinned,
                              areaResidual: productReadings[index].areaResidual,
                              massCentroid: Vector2(x: productReadings[index].massCentroid.x,
                                                    y: productReadings[index].massCentroid.y),
                              totalMoles: cell.moles, standardMoles: cell.standardMoles,
                              gasSpeciesID: cell.speciesID, gasMolarMass: cell.molarMass,
                              gasComposition: cell.mixture.components.filter { $0.moles > 0 }.map {
                                  Frame.GasComponent(speciesID: $0.species.id, moles: $0.moles)
                              },
                              autoInflateSpeciesID: cell.autoInflateSpecies.id,
                              isAutoInflating: cell.autoInflating, isNozzleTied: cell.tied,
                              sizeScale: birthScaleByID[input.id]! * sizeMultiplierByID[input.id]!,
                              sizeMultiplier: sizeMultiplierByID[input.id]!)
        }
        var pairs: [Frame.Pair] = []
        for a in sceneBodies.indices {
            for b in sceneBodies.indices where b > a {
                let state: Frame.Pair.State
                switch world.pairState(a, b) {
                case .excluded: state = .excluded
                case .deferred: state = .deferred
                case .admitted: state = .admitted
                }
                pairs.append(Frame.Pair(idA: sceneBodies[a].id, idB: sceneBodies[b].id, state: state))
            }
        }
        let contactRows = world.crossContactRowCount(positions: world.bodies.map { $0.kernel.state.positions })
        let windows = zip(windowIDs, world.configuration.windows).map { id, window in
            let rect = window.rectangle(at: world.obstacleTime)
            return Frame.Window(id: id,
                                frame: BoardRect(x: rect.left, y: rect.bottom,
                                                 width: rect.right - rect.left, height: rect.top - rect.bottom),
                                layer: Self.productLayer(window.layer), cornerRadius: window.radius,
                                blocksAllBalloonLayers: window.blocksAllBalloonLayers,
                                keyframeCount: window.keyframes.count)
        }
        return Frame(tick: tick, worldTime: world.time, advancedTime: advancedTime,
                     effectiveTimeScale: isPaused ? 0 : settings.effectiveTimeScale,
                     achievedTimeScale: realElapsed > 0 ? advancedTime / realElapsed : 0,
                     timeRemainder: timeRemainder,
                     substeps: substeps, committedSegments: committedSegments,
                     splitCount: splitCount, extraF1Segments: extraF1Segments,
                     seedDeferralRetries: seedDeferralRetries, frozenIslandCount: frozenIslandCount,
                     sleepingBalloonIDs: sleepingBalloonIDs(),
                     islandSolveCount: islandSolveCount, maximumSolvedIslandBodyCount: maximumSolvedIslandBodyCount,
                     maximumFinalAwakeIslandCount: maximumFinalAwakeIslandCount,
                     recoveryCount: recoveryCount, finalConsecutiveFreezeCount: finalConsecutiveFreezeCount,
                     admittedWindowCount: admittedWindowCount, windowPairReading: windowPairReading,
                     windowAdmittedToDeferredTransitions: windowAdmittedToDeferredTransitions,
                     boundedCommits: boundedCommits, activeCrossContactRows: contactRows,
                     isPaused: isPaused,
                     bodies: bodies, pairs: pairs, windows: windows,
                     nextGasSpeciesID: world.gas.nextSpecies.id)
    }

    private static func validObstacles(_ snapshot: ObstacleSnapshot) -> Bool {
        guard snapshot.timestamp.isFinite,
              Set(snapshot.displays.map(\.id)).count == snapshot.displays.count,
              Set(snapshot.windows.map(\.id)).count == snapshot.windows.count else { return false }
        let displaysValid = snapshot.displays.allSatisfy { display in
            let rect = display.frame
            return [rect.minX, rect.maxX, rect.minY, rect.maxY].allSatisfy(\.isFinite)
                && rect.width > 0 && rect.height > 0
        }
        return displaysValid && snapshot.windows.allSatisfy { obstacle in
            let rect = obstacle.frame
            let radius = obstacle.cornerRadius
            let currentValid = [rect.minX, rect.maxX, rect.minY, rect.maxY, radius,
                                obstacle.velocity.x, obstacle.velocity.y].allSatisfy(\.isFinite)
                && radius >= 0 && rect.width > 0 && rect.height > 0
                && rect.width >= 2 * radius && rect.height >= 2 * radius
            let previousValid = obstacle.previousFrame.map { previous in
                [previous.minX, previous.maxX, previous.minY, previous.maxY].allSatisfy(\.isFinite)
                    && previous.width > 0 && previous.height > 0
            } ?? true
            return currentValid && previousValid
        }
    }

    private static func rectangle(_ frame: BoardRect) -> WindowRectangle {
        WindowRectangle(left: frame.minX, right: frame.maxX, bottom: frame.minY, top: frame.maxY)
    }

    private static func bounds<C: Collection>(of positions: C) -> BoardRect where C.Element == Vec2 {
        let minX = positions.map(\.x).min() ?? 0
        let maxX = positions.map(\.x).max() ?? 0
        let minY = positions.map(\.y).min() ?? 0
        let maxY = positions.map(\.y).max() ?? 0
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func rectanglesIntersect(_ a: BoardRect, _ b: BoardRect) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }

    struct SpawnPlacement {
        let center: Vector2
        let fits: Bool
    }

    /// Q22 follows the 1.x order: 64 random positions, a random-phase half-box grid, then
    /// a 48-step minimum-overlap grid when no position avoids normal-layer windows.
    static func spawnPosition(halfWidth: Double, halfHeight: Double,
                              displays: [DisplayRegion], windows: [WindowObstacle], others: [BoardRect],
                              rng: inout RandomSource) -> SpawnPlacement {
        guard let bounds = ObstacleSnapshot(displays: displays).allowedBounds else {
            return SpawnPlacement(center: .zero, fits: true)
        }
        let minX = bounds.minX + halfWidth, maxX = Swift.max(bounds.maxX - halfWidth, minX)
        let minY = bounds.minY + halfHeight, maxY = Swift.max(bounds.maxY - halfHeight, minY)
        let blockers = windows.filter { $0.layer == .normal }
        func box(at center: Vector2) -> BoardRect {
            BoardRect(x: center.x - halfWidth, y: center.y - halfHeight,
                      width: 2 * halfWidth, height: 2 * halfHeight)
        }
        var fallback = Vector2(x: minX, y: minY)
        var windowClear: Vector2?
        for attempt in 0..<64 {
            let targetFrame = displays.isEmpty ? bounds : displays[rng.nextInt(below: displays.count)].frame
            let rMinX = targetFrame.minX + halfWidth, rMaxX = Swift.max(targetFrame.maxX - halfWidth, rMinX)
            let rMinY = targetFrame.minY + halfHeight, rMaxY = Swift.max(targetFrame.maxY - halfHeight, rMinY)
            let center = Vector2(x: rng.nextDouble(in: rMinX...rMaxX),
                                 y: rng.nextDouble(in: rMinY...rMaxY))
            if attempt == 0 { fallback = center }
            let candidate = box(at: center)
            if blockers.contains(where: { rectanglesIntersect($0.frame, candidate) }) { continue }
            if windowClear == nil { windowClear = center }
            if others.contains(where: { rectanglesIntersect($0, candidate) }) { continue }
            return SpawnPlacement(center: center, fits: true)
        }
        let stepX = halfWidth + 0.005, stepY = halfHeight + 0.005
        let estimateX = (maxX - minX) / stepX + 1
        let estimateY = (maxY - minY) / stepY + 1
        // Product screen geometry is small. Bound malformed giant rectangles before converting to Int.
        if estimateX.isFinite && estimateY.isFinite && estimateX >= 1 && estimateY >= 1
            && estimateX * estimateY <= 100_000 {
            let nx = Swift.max(Int(estimateX), 1), ny = Swift.max(Int(estimateY), 1)
            let count = nx * ny
            let phase = rng.nextInt(below: count)
            for k in 0..<count {
                let index = (k + phase) % count
                let center = Vector2(x: Swift.min(minX + Double(index % nx) * stepX, maxX),
                                     y: Swift.min(minY + Double(index / nx) * stepY, maxY))
                let candidate = box(at: center)
                if blockers.contains(where: { rectanglesIntersect($0.frame, candidate) }) { continue }
                if windowClear == nil { windowClear = center }
                if others.contains(where: { rectanglesIntersect($0, candidate) }) { continue }
                return SpawnPlacement(center: center, fits: true)
            }
        }
        if let windowClear { return SpawnPlacement(center: windowClear, fits: true) }
        guard !blockers.isEmpty else { return SpawnPlacement(center: fallback, fits: true) }
        let steps = 48
        func gridPoint(_ x: Int, _ y: Int) -> Vector2 {
            Vector2(x: maxX > minX ? minX + (maxX - minX) * Double(x) / Double(steps) : minX,
                    y: maxY > minY ? minY + (maxY - minY) * Double(y) / Double(steps) : minY)
        }
        func overlapArea(_ a: BoardRect, _ b: BoardRect) -> Double {
            let width = Swift.min(a.maxX, b.maxX) - Swift.max(a.minX, b.minX)
            let height = Swift.min(a.maxY, b.maxY) - Swift.max(a.minY, b.minY)
            return width > 0 && height > 0 ? width * height : 0
        }
        for y in 0...steps {
            for x in 0...steps {
                let center = gridPoint(x, y)
                let candidate = box(at: center)
                if blockers.reduce(0.0, { $0 + overlapArea($1.frame, candidate) }) <= 0 {
                    return SpawnPlacement(center: center, fits: true)
                }
            }
        }
        let width = 2 * halfWidth, height = 2 * halfHeight
        let area = Swift.max(width * height, 1e-12)
        let diagonal = Swift.max((width * width + height * height).squareRoot(), 1e-12)
        var best = fallback
        var bestScore = Double.infinity
        var bestPenalty = Double.infinity
        for y in 0...steps {
            for x in 0...steps {
                let center = gridPoint(x, y)
                let candidate = box(at: center)
                let overlap = blockers.reduce(0.0, { $0 + overlapArea($1.frame, candidate) })
                let free = spawnFreeSpans(at: candidate, bounds: bounds, windows: blockers)
                let penalty = Swift.max(0, height - free.y) + Swift.max(0, width - free.x)
                let score = overlap / area + 16 * penalty / diagonal
                if score < bestScore {
                    bestScore = score
                    bestPenalty = penalty
                    best = center
                }
            }
        }
        return SpawnPlacement(center: best, fits: bestPenalty <= 0)
    }

    private static func spawnFreeSpans(at box: BoardRect, bounds: BoardRect,
                                       windows: [WindowObstacle]) -> (x: Double, y: Double) {
        func freeSpan(_ low: Double, _ high: Double, _ point: Double,
                      _ blocked: [(Double, Double)]) -> Double {
            var lower = low, upper = high
            for (a, b) in blocked {
                if b <= point { lower = Swift.max(lower, b) }
                else if a >= point { upper = Swift.min(upper, a) }
                else { return 0 }
            }
            return Swift.max(0, upper - lower)
        }
        let center = box.center
        var blockedY: [(Double, Double)] = []
        var blockedX: [(Double, Double)] = []
        for window in windows {
            let frame = window.frame
            if frame.minX < box.maxX && box.minX < frame.maxX { blockedY.append((frame.minY, frame.maxY)) }
            if frame.minY < box.maxY && box.minY < frame.maxY { blockedX.append((frame.minX, frame.maxX)) }
        }
        return (freeSpan(bounds.minX, bounds.maxX, center.x, blockedX),
                freeSpan(bounds.minY, bounds.maxY, center.y, blockedY))
    }

    private static func boundaryScene(displays: [DisplayRegion], mode: BoundaryMode) -> WorldBoundaryScene {
        let worldMode: WorldBoundaryMode
        switch mode {
        case .hard: worldMode = .hard
        case .soft: worldMode = .soft
        case .connected: worldMode = .connected
        case .wideArea: worldMode = .wideArea
        case .selectedDisplays: worldMode = .selectedDisplays
        }
        return WorldBoundaryScene(displays: displays.map { rectangle($0.frame) }, mode: worldMode)
    }

    /// 1.x diagnostic vocabulary, plus the committed `manualOnce` reason that 1.x's else-branch collapsed into 「挤压」.
    private static func retreatReasonText(_ reason: P3RetreatReason?) -> String {
        switch reason {
        case nil: return "无"
        case .crowd: return "拥挤"
        case .cover: return "遮盖"
        case .crush: return "压扁"
        case .squeeze: return "挤压"
        case .spawnedBehind: return "后层出生或存档恢复"
        case .manualOnce: return "仅单次移动"
        }
    }

    /// Largest committed standard area, with the product safety factor, over the free area of the committed displays.
    /// No committed display uses the same defined result as 1.x: 0. The numerator is `World.standardArea`, the 2.x
    /// normal-reference net area, not a sum of 1.x region tables.
    private static func crowding(world: World, displays: [DisplayRegion], at windowTime: Double) throws -> Double {
        guard let bounds = ObstacleSnapshot(displays: displays).allowedBounds else { return 0 }
        let regionArea = bounds.width * bounds.height
        guard regionArea > 1e-9 else { return 0 }
        let rects = world.configuration.windows.filter { $0.layer == .normal }.map {
            let frame = $0.rectangle(at: windowTime)
            return BoardRect(x: frame.left, y: frame.bottom, width: frame.right - frame.left,
                             height: frame.top - frame.bottom)
        }
        let covered = PhysicsWorld.rectUnionArea(rects, clippedTo: bounds)
        let free = max(regionArea - min(covered, regionArea), 0)
        var largest = 0.0
        for index in world.bodies.indices {
            if world.pairFilter.removing[index] || world.hands.pinned[index] { continue }
            let counts = world.layers[index] == .normal || world.retreat.states[index].reason == .crowd
            if !counts { continue }
            let area = world.standardArea(body: index)
            guard area.isFinite, area >= 0 else {
                throw SceneError.unsupportedCommand("retreat crowding has a nonfinite standard area")
            }
            if area > largest { largest = area }
        }
        let needed = largest * PhysicsWorld.crowdingSafetyFactor
        if needed <= 0 { return 0 }
        if free <= 1e-9 { return .infinity }
        let crowding = needed / free
        guard crowding.isFinite || crowding == .infinity else {
            throw SceneError.unsupportedCommand("retreat crowding is not a finite committed value")
        }
        return crowding
    }

    private func worstSqueeze(boundary: [Vec2], free: [Vec2]) -> Double {
        func squeeze(along axis: Vec2) -> Double {
            let goal = P3RetreatController.projectedWidth(free, along: axis)
            guard goal > 1e-9 else { return 0 }
            return max(0, 1 - P3RetreatController.projectedWidth(boundary, along: axis) / goal)
        }
        return max(squeeze(along: Vec2(x: 1, y: 0)), squeeze(along: Vec2(x: 0, y: 1)))
    }

    /// Controller readings label each window by its current table index. Replace that index with the stable ID stored
    /// beside the same row. Windows already removed are not in this list, so an old index cannot select a survivor.
    private func readingsTaggedWithStableWindowIDs(_ reading: P3RetreatReadings) throws -> P3RetreatReadings {
        guard reading.windows.count == windowIDs.count else {
            throw SceneError.unsupportedCommand("retreat window table does not match the committed stable IDs")
        }
        var tagged = reading
        tagged.windows = try reading.windows.map { window in
            guard windowIDs.indices.contains(window.id) else {
                throw SceneError.unsupportedCommand(
                    "retreat window index \(window.id) is outside the committed window table")
            }
            var stable = window
            stable.id = windowIDs[window.id]
            return stable
        }
        if let cover = reading.coveringWindowID {
            guard windowIDs.indices.contains(cover) else {
                throw SceneError.unsupportedCommand(
                    "covering window index \(cover) is outside the committed window table")
            }
            tagged.coveringWindowID = windowIDs[cover]
        }
        return tagged
    }

    /// The controller consumes current World indices. Product retreat episodes retain stable window IDs, so restore
    /// their current indices before each physical step, including after a missing window is tracked again.
    private static func rebindRetreatBlockers(in world: inout World, bodies: [InitialBody], windowIDs: [Int],
                                              episodes: [BalloonID: RetreatEpisode]) throws {
        guard world.retreat.states.count == bodies.count else {
            throw SceneError.unsupportedCommand("retreat state does not match the committed balloons")
        }
        let currentIndex = Dictionary(uniqueKeysWithValues: windowIDs.enumerated().map { ($0.element, $0.offset) })
        for (index, body) in bodies.enumerated() where world.retreat.states[index].isRetreated {
            guard let episode = episodes[body.id] else { continue }
            guard world.setRetreatBlockers(episode.blockerIDs.compactMap { currentIndex[$0] }, body: index) else {
                throw SceneError.unsupportedCommand("retreat blockers cannot be rebound to the current window table")
            }
        }
    }

    /// Internal Q65 inspection uses the same committed identities as the public Frame.
    func sleepingBalloonIDs() -> [BalloonID] {
        sceneBodies.indices.filter { world.sleepingBodies[$0] }.map { sceneBodies[$0].id }
    }

    /// Internal short-gate readings of committed sleep eligibility, without changing solver diagnostics.
    func balloonSleepReadings() -> [(id: BalloonID, quietSeconds: Double, maximumSpeed: Double)] {
        sceneBodies.indices.map { index in
            (sceneBodies[index].id, world.sleepQuietSeconds[index],
             world.bodies[index].kernel.state.velocities.map(\.length).max() ?? 0.0)
        }
    }

    public func balloonSleepDiagnostics() -> [BalloonSleepDiagnostic] {
        world.balloonSleepDiagnostics.compactMap { reading in
            guard sceneBodies.indices.contains(reading.body), reading.componentBodies.allSatisfy({ sceneBodies.indices.contains($0) }) else { return nil }
            return BalloonSleepDiagnostic(bodyID: sceneBodies[reading.body].id,
                blockedReasonMask: reading.blockedReasonMask, componentBlockedReasonMask: reading.componentBlockedReasonMask,
                componentIDs: reading.componentBodies.map { sceneBodies[$0].id }, quietSeconds: reading.quietSeconds,
                maximumParticleSpeed: reading.maximumParticleSpeed, maximumDisplacementSpeed: reading.maximumDisplacementSpeed,
                converged: reading.converged, pendingWakeApplied: reading.pendingWakeApplied, sleeping: reading.sleeping)
        }
    }

    /// Read-only short-gate inspection of the controller's actual current indices, separate from product snapshot IDs.
    func retreatControllerBlockerIndices(for id: BalloonID) -> [Int]? {
        guard let index = indexByID[id], world.retreat.states.indices.contains(index) else { return nil }
        return world.retreat.states[index].blockers
    }

    /// Record entry ticks from retreat events committed by this frame, then drop records whose end state is not retreated.
    private func noteRetreatCommits(candidate: World, eventBaseline: Int, bodies: [InitialBody], windowIDs: [Int],
                                    enteredTick: Int, episodes: inout [BalloonID: RetreatEpisode],
                                    unreadable: inout Set<BalloonID>) {
        for record in candidate.retreat.events.dropFirst(eventBaseline) {
            guard bodies.indices.contains(record.body) else { continue }
            let id = bodies[record.body].id
            switch record.event {
            case let .retreat(_, _, blockers):
                var stable: [Int] = []
                var mapped = true
                for index in blockers {
                    guard windowIDs.indices.contains(index) else { mapped = false; break }
                    stable.append(windowIDs[index])
                }
                if mapped {
                    episodes[id] = RetreatEpisode(enteredTick: enteredTick, blockerIDs: stable.sorted())
                    unreadable.remove(id)
                } else {
                    episodes.removeValue(forKey: id)
                    unreadable.insert(id)
                }
            case .returnToNormal, .disabledReturn:
                episodes.removeValue(forKey: id)
                unreadable.remove(id)
            }
        }
        for (index, body) in bodies.enumerated() {
            guard candidate.retreat.states.indices.contains(index) else {
                episodes.removeValue(forKey: body.id)
                unreadable.insert(body.id)
                continue
            }
            if candidate.retreat.states[index].reason == nil {
                episodes.removeValue(forKey: body.id)
                unreadable.remove(body.id)
            } else if episodes[body.id] == nil {
                // manualOnce and spawnedBehind change the committed reason without emitting `.retreat`.
                // Their blocker list is empty. A nonempty list with no event cannot be mapped to stable IDs.
                if candidate.retreat.states[index].blockers.isEmpty {
                    episodes[body.id] = RetreatEpisode(enteredTick: enteredTick, blockerIDs: [])
                    unreadable.remove(body.id)
                } else {
                    unreadable.insert(body.id)
                }
            }
        }
    }

    private static func retreatSettings(_ settings: PhysicsSettings) -> P3RetreatSettings {
        P3RetreatSettings(maxSqueezeSlider: settings.maxSqueezeSlider,
                          maxBalloonSqueezeSlider: settings.maxBalloonSqueezeSlider,
                          maxAreaDeficitSlider: settings.maxAreaDeficitSlider,
                          coverageThreshold: settings.retreatCoverageThreshold,
                          coverageHysteresis: settings.retreatCoverageHysteresis,
                          frontEnabled: settings.retreatFrontEnabled,
                          behindEnabled: settings.retreatBehindEnabled,
                          behindProbability: settings.retreatBehindProbability)
    }

    private static func retreatInputsChanged(from old: PhysicsSettings, to new: PhysicsSettings) -> Bool {
        old.maxSqueezeSlider != new.maxSqueezeSlider
            || old.maxBalloonSqueezeSlider != new.maxBalloonSqueezeSlider
            || old.maxAreaDeficitSlider != new.maxAreaDeficitSlider
            || old.retreatCoverageThreshold != new.retreatCoverageThreshold
            || old.retreatCoverageHysteresis != new.retreatCoverageHysteresis
            || old.retreatFrontEnabled != new.retreatFrontEnabled
            || old.retreatBehindEnabled != new.retreatBehindEnabled
            || old.retreatBehindProbability != new.retreatBehindProbability
    }

    /// 延迟到下一个已提交子步的生命周期事件，和当前快照的事件放在一起裁决。
    /// 解除连接使用返回值，窗口几何仍用当前快照，所以压紧索引发生在解除之后。
    private static func disconnectingWindowIDs(incoming: ObstacleSnapshot?, deferred: ObstacleSnapshot?) -> [Int] {
        guard let base = incoming ?? deferred else { return [] }
        let earlier = incoming == nil ? nil : deferred
        return ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: Set(base.windows.map(\.id)),
            events: base.windowLifecycleEvents + (earlier?.windowLifecycleEvents ?? []),
            removedWindowIDs: base.removedWindowIDs + (earlier?.removedWindowIDs ?? []))
    }

    private static func window(_ obstacle: WindowObstacle, at time: Double) -> KinematicWindow {
        KinematicWindow(radius: obstacle.cornerRadius,
                        keyframes: [WindowKeyframe(time: time, rectangle: rectangle(obstacle.frame))],
                        layer: worldLayer(obstacle.layer), blocksAllBalloonLayers: obstacle.blocksAllBalloonLayers)
    }

    private static func updateWindows(in world: inout World, ids: inout [Int], from snapshot: ObstacleSnapshot,
                                      until endTime: Double, discontinuity: Bool) throws {
        let incoming = Dictionary(uniqueKeysWithValues: snapshot.windows.map { ($0.id, $0) })
        for index in ids.indices.reversed() {
            let existing = world.configuration.windows[index]
            let replacement = incoming[ids[index]]
            let restart: Bool
            if let replacement {
                restart = discontinuity || replacement.previousFrame == nil
                    || existing.radius != replacement.cornerRadius
                    || existing.layer != worldLayer(replacement.layer)
                    || existing.blocksAllBalloonLayers != replacement.blocksAllBalloonLayers
            } else {
                restart = true
            }
            if restart {
                try world.removeWindow(at: index)
                ids.remove(at: index)
            }
        }
        for obstacle in snapshot.windows {
            if let index = ids.firstIndex(of: obstacle.id) {
                try world.streamWindow(at: index, rectangle: rectangle(obstacle.frame), until: endTime)
            } else {
                let index = try world.insertWindow(window(obstacle, at: world.obstacleTime))
                world.restoreConnectionWindow(stableID: obstacle.id, at: index)
                ids.append(obstacle.id)
            }
        }
    }

    private static func validNeckSoftness(_ value: Double?) -> Bool {
        value.map { $0.isFinite && (0...100).contains($0) } ?? true
    }

    private static func worldLayer(_ layer: BalloonLayer) -> WorldLayer {
        switch layer {
        case .behind: return .back
        case .normal: return .normal
        case .front: return .front
        }
    }

    private static func nozzleAnchor(body: Int, asset: BalloonMeshAsset) -> WorldNozzleAnchor {
        WorldNozzleAnchor(body: body, knot: (asset.nozzle.knot[0], asset.nozzle.knot[1]))
    }

    private static func productLayer(_ layer: WorldLayer) -> BalloonLayer {
        switch layer {
        case .back: return .behind
        case .normal: return .normal
        case .front: return .front
        }
    }

    /// Resolve against this scene's settings instead of the process-global 1.x registry. A decoded
    /// GasSpecies may carry a name that was removed from settings; accepting it would silently use air mass.
    private static func contentSpecies(_ species: GasSpecies, settings: PhysicsSettings) throws -> WorldGasSpecies {
        try contentSpecies(id: species.rawValue, settings: settings)
    }

    private static func contentSpecies(id: String, settings: PhysicsSettings) throws -> WorldGasSpecies {
        let definition: GasDefinition?
        if let builtIn = GasSpecies.builtInDefinitions.first(where: { $0.id == id }) {
            definition = builtIn
        } else {
            var seen = Set(GasSpecies.builtInDefinitions.map(\.id))
            var accepted: GasDefinition?
            for candidate in settings.customGases {
                let name = candidate.id.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, !seen.contains(name), candidate.molarMass.isFinite,
                      candidate.molarMass > 0 else { continue }
                seen.insert(name)
                if name == id {
                    var normalized = candidate
                    normalized.id = name
                    normalized.isLiquid = false // The 1.x registry treats every custom definition as a gas.
                    accepted = normalized
                    break
                }
            }
            definition = accepted
        }
        guard let definition else { throw SceneError.unsupportedCommand("gas species is not registered") }
        guard !definition.isLiquid else { throw SceneError.unsupportedCommand("liquid water content is outside 2.0.0") }
        let override = settings.gasMolarMass[id]
        let molarMass = override.map({ $0.isFinite && $0 > 0 ? $0 : definition.molarMass }) ?? definition.molarMass
        guard molarMass.isFinite, molarMass > 0 else {
            throw SceneError.unsupportedCommand("gas species requires a positive finite molar mass")
        }
        return WorldGasSpecies(id: id, molarMass: molarMass)
    }
}

/// Q79 product selection before N4/F1-F4 can commit a failed piece. The result alone changes no pair; the opt-in retry
/// below must still pass a complete World step before it can commit. Indices before `firstWindowExternal` are obstacles.
enum World2SeedDeferralPolicy {
    enum Source: String {
        case certificate
        case lastEvent
    }

    struct Selection: Equatable {
        let bodyIndex: Int
        let externalIndex: Int
        let bodyID: BalloonID
        let windowID: Int
        let source: Source
    }

    static func select(reason: WorldStopReason, certificate: WorldSeedInfeasibilityCertificate?,
                       failingEvent: WorldSeedConstraint?, settings: PhysicsSettings,
                       bodyIDs: [BalloonID], windowIDs: [Int], firstWindowExternal: Int) -> Selection? {
        guard reason == .seedInfeasible, settings.maxSqueezeSlider == 100,
              !settings.retreatEnabled else { return nil }

        func selection(_ pair: (body: Int, external: Int), source: Source) -> Selection? {
            let window = pair.external - firstWindowExternal
            guard bodyIDs.indices.contains(pair.body), windowIDs.indices.contains(window) else { return nil }
            return Selection(bodyIndex: pair.body, externalIndex: pair.external,
                             bodyID: bodyIDs[pair.body], windowID: windowIDs[window], source: source)
        }

        if let certificate, certificate.kind == .nnls {
            let windowRows = certificate.rows.filter { row in
                guard let pair = row.bodyWindowPair else { return false }
                return bodyIDs.indices.contains(pair.body)
                    && windowIDs.indices.contains(pair.external - firstWindowExternal)
            }
            guard !windowRows.isEmpty else { return nil }
            let windowsOnly = WorldSeedInfeasibilityCertificate(kind: .nnls, rows: windowRows)
            guard let pair = windowsOnly.dominantBodyWindowPair(
                bodyID: { bodyIDs[$0] }, windowID: { windowIDs[$0 - firstWindowExternal] }
            ) else { return nil }
            return selection(pair, source: .certificate)
        }

        // A zero-norm row has no NNLS weight; a missing certificate has no support set. The last event is the design's
        // fallback only when it itself names a real window, never a static obstacle, ground, wall or body-body pair.
        guard let failingEvent,
              let pair = WorldSeedCertificateRow(rowIndex: 0, weight: nil, constraint: failingEvent).bodyWindowPair
        else { return nil }
        return selection(pair, source: .lastEvent)
    }
}

/// Q79's failed-segment retry. A seed certificate is consumed at the exact committed start of the shortest failing
/// piece. World retries only that piece with one real window pair deferred; no earlier piece is replayed. The product
/// transaction still restores the pre-frame World on any final failure. N4/F1-F4 run only under the same opt-in.
enum World2SeedDeferralRetry {
    struct Outcome {
        let result: WorldStepResult
        let selection: World2SeedDeferralPolicy.Selection?
        let attempted: Bool
    }

    static func run(world: inout World, dt: Double, substeps: Int, gravity: Vec2,
                    settings: PhysicsSettings, bodyIDs: [BalloonID], windowIDs: [Int],
                    enabled: Bool) -> Outcome {
        let before = world
        let firstWindowExternal = before.configuration.obstacles.count
        func select(_ failure: WorldFrozenSegment) -> World2SeedDeferralPolicy.Selection? {
            World2SeedDeferralPolicy.select(
                reason: failure.reason, certificate: failure.seedCertificate,
                failingEvent: failure.failingEvent, settings: settings,
                bodyIDs: bodyIDs, windowIDs: windowIDs, firstWindowExternal: firstWindowExternal
            )
        }
        var selected: World2SeedDeferralPolicy.Selection?
        let result: WorldStepResult
        if enabled {
            result = world.step(dt: dt, substeps: substeps, gravity: gravity,
                                onSeedInfeasible: { failure in
                // The callback is invoked only at depth three. The certificate is tied to this piece's input and
                // obstacle positions, not to the frame's initial positions.
                guard selected == nil, let choice = select(failure) else { return nil }
                selected = choice
                return (body: choice.bodyIndex, window: choice.externalIndex - firstWindowExternal)
            }, productExtraSegmentBudget: 64)
        } else {
            result = world.step(dt: dt, substeps: substeps, gravity: gravity)
        }
        if let failure = result.failure {
            if selected == nil { selected = select(failure) }
            world = before
        }
        return Outcome(result: result, selection: selected, attempted: result.seedDeferralRetries > 0)
    }
}
