import Foundation
import simd
import BalloonCore

/// Product runtime world backed cleanly by `SolverV3World` and `BalloonMeshAssetV2`.
/// Owns all `WorldCommand`s, `WorldSnapshot` publication, `ObstacleSnapshot` layer filtering
/// (including Dock `blocksAllBalloonLayers`), `RetreatStateMachine`, grabs/drags/pins,
/// cursor-localized surface forces, `notes` directional cursor fill, rubber bands + shared nozzles,
/// R23 custom material curves, gas molar-mass buoyancy, softness 0..100, and idle sleep.
public final class SolverV3RuntimeWorld: @unchecked Sendable {
    private static let builtInShapeNames = [
        "round", "heart", "bunny", "notes", "rabbit-cookie", "donut", "treble",
    ]

    private struct SmoothPuff {
        var remainingMoles: Double
        var remainingTime: Double
        var preferredNode: Int?
    }

    private struct RuntimeBalloonEntry {
        var id: BalloonID
        var shape: BalloonShape
        var color: BalloonColor
        var decor: BalloonDecor
        var layer: BalloonLayer
        var layerIsExplicit: Bool
        var retreatDisabled: Bool
        var neckSoftnessOverride: Double?
        var neckSoftnessDefault: Double
        var baseSizeScale: Double
        var sizeMultiplier: Double
        var species: GasSpecies
        var autoInflating: Bool
        var isSelected: Bool
        var isPinned: Bool = false
        var pinTarget: SIMD2<Double>? = nil
        var pinWeights: [Double] = []
        var isAsleep: Bool = false
        var stillSeconds: Double = 0.0
        var squeezeHoldSeconds: Double = 0.0
        var squeezeHoldBlockers: Set<Int> = []
        var retreat: RetreatStateMachine = RetreatStateMachine()
        var normalLayerEntryRemaining: Double = 0.0
        var lastContactNormals: [ContactNormalSnapshot] = []
        var puffs: [SmoothPuff] = []
        var body: SolverV3Balloon

        var effectiveLinearScale: Double {
            (baseSizeScale * sizeMultiplier).clamped(to: 0.25...4.0)
        }
        var effectiveNeckSoftness: Double {
            (neckSoftnessOverride ?? neckSoftnessDefault).clamped(to: 0...100)
        }
    }

    private struct RuntimeConnection {
        var id: Int
        var kind: ConnectionSnapshot.Kind
        var balloonA: BalloonID
        var balloonB: BalloonID?
        var windowID: Int?
        var windowEdgeAnchor: WindowEdgeAnchor?
        var windowLocalPoint: Vector2?
        var restLength: Double
        var isActive: Bool
        var lastWindowWorldPoint: SIMD2<Double>?
    }

    private struct RuntimeSharedNozzleGroup {
        var members: [BalloonID]
    }

    private struct ActiveGrabState {
        var id: BalloonID
        var isDrag: Bool
        var weights: [Double]
        var target: SIMD2<Double>
    }

    private struct ActiveSurfaceForceState {
        var id: BalloonID
        var centerVertex: Int
        var initialDistanceFromCentroid: Double
        var initialCenterPos: SIMD2<Double>
        var targetPoint: SIMD2<Double>
        var mode: SurfaceForceMode
        var boosted: Bool
        var elapsed: Double
    }

    private struct ActiveInflateHoldState {
        var id: BalloonID
        var deflate: Bool
        var cursor: Vector2?
    }

    public private(set) var assetsV2: [String: BalloonMeshAssetV2] = [:]
    public private(set) var settings: PhysicsSettings
    public private(set) var lastObstacles: ObstacleSnapshot = .empty

    private var entries: [RuntimeBalloonEntry] = []
    private var entryIndexByID: [BalloonID: Int] = [:]
    private var connections: [RuntimeConnection] = []
    private var sharedNozzleGroups: [RuntimeSharedNozzleGroup] = []
    private var layerWorlds: [BalloonLayer: SolverV3World] = [
        .behind: SolverV3World(),
        .normal: SolverV3World(),
        .front: SolverV3World(),
    ]

    private var environment: EnvironmentTransition
    private var currentMaterial: LatexMaterialV3
    private var nextBalloonID: BalloonID = 1
    private var nextConnectionID: Int = 1
    private var nextGas: GasSpecies = .air
    private var isPaused: Bool = false
    private var isOverloaded: Bool = false
    private var tick: Int = 0
    private var simTime: Double = 0.0
    private var appliedCommandRevision: UInt64 = 0
    private var publicationCounter: UInt64 = 0
    private var lastStepDuration: Double = 0.0
    private var rng = RandomSource(seed: 0x5633_5254_4D45)

    private var activeGrab: ActiveGrabState? = nil
    private var layerBeforeGrabPromotion: [BalloonID: BalloonLayer] = [:]
    private var activeSurfaceForce: ActiveSurfaceForceState? = nil
    private var activeInflateHold: ActiveInflateHoldState? = nil
    private var birthBatchRemaining: Int = 0
    private var previousWindowFrames: [Int: BoardRect] = [:]
    private var windowRecentlyMovedRemaining: Double = 0.0

    public init(settings: PhysicsSettings = PhysicsSettings(), assetsDirectory: URL? = nil) {
        self.settings = settings
        self.environment = EnvironmentTransition(settings: settings)
        self.currentMaterial = LatexMaterialV3(from: settings.latex.law)
        loadBuiltInAssetsV2(explicitDirectory: assetsDirectory)
    }

    public func registerAssetV2(_ asset: BalloonMeshAssetV2) {
        assetsV2[asset.shape] = asset
    }

    public var registeredAssetsV2: [String: BalloonMeshAssetV2] { assetsV2 }

    public var balloonIDs: [BalloonID] { entries.map(\.id) }

    // MARK: - Asset Loading & Legacy Bridge

    private func loadBuiltInAssetsV2(explicitDirectory: URL?) {
        var searchDirs: [URL] = []
        if let explicitDirectory { searchDirs.append(explicitDirectory) }
        if let bundleRes = Bundle.main.resourceURL {
            searchDirs.append(bundleRes.appendingPathComponent("meshes-v2", isDirectory: true))
            searchDirs.append(bundleRes.appendingPathComponent("Resources/meshes-v2", isDirectory: true))
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        searchDirs.append(cwd.appendingPathComponent("Resources/meshes-v2", isDirectory: true))

        // Walk upward up to 4 levels from test runner binary / Bundle.main if needed
        let bundleDir = Bundle.main.bundleURL.deletingLastPathComponent()
        var probe = bundleDir
        for _ in 0..<4 {
            searchDirs.append(probe.appendingPathComponent("Resources/meshes-v2", isDirectory: true))
            probe.deleteLastPathComponent()
        }

        let decoder = JSONDecoder()
        for fam in Self.builtInShapeNames where assetsV2[fam] == nil {
            for dir in searchDirs {
                let url = dir.appendingPathComponent("\(fam).balloonmesh2")
                if FileManager.default.fileExists(atPath: url.path),
                   let data = try? Data(contentsOf: url),
                   let asset = try? decoder.decode(BalloonMeshAssetV2.self, from: data) {
                    assetsV2[fam] = asset
                    break
                }
            }
        }
    }

    private func convertLegacyAsset(_ legacy: BalloonMeshAsset) -> BalloonMeshAssetV2 {
        let rest = legacy.keyframes.deflated.count == legacy.vertexCount
            ? legacy.keyframes.deflated
            : legacy.keyframes.standard
        let edgeLengths = legacy.unstretchedEdgeLength.count == legacy.vertexCount
            ? legacy.unstretchedEdgeLength
            : BalloonMeshAssetV2.computeEdgeLengths(positions: rest, loops: legacy.loops)
        let (curvature, _) = BalloonMeshAssetV2.computeTurningCurvature(positions: rest, loops: legacy.loops)
        let oc = legacy.loops.first?.count ?? legacy.vertexCount
        var moldW = [Double](repeating: 1.0, count: legacy.vertexCount)
        var thickness = [Double](repeating: 1.0, count: legacy.vertexCount)
        var corners = [Bool](repeating: false, count: legacy.vertexCount)
        let knotIndices = Set(legacy.nozzle.knot + legacy.nozzle.lips + [0, 1, 2, max(0, oc - 3), max(0, oc - 2), max(0, oc - 1)])
        for idx in knotIndices where idx < legacy.vertexCount {
            moldW[idx] = 0.0
            thickness[idx] = 1.65
            corners[idx] = true
        }
        if legacy.loops.count > 1 {
            for lp in legacy.loops.dropFirst() {
                for k in 0..<lp.count {
                    let i = lp.start + k
                    if i < moldW.count { moldW[i] = 0.0 }
                }
            }
        }
        let uvCentroid = legacy.explicitUVCentroid
            ?? BalloonMeshAssetV2.areaWeightedUVCentroid(standardPositions: legacy.keyframes.standard, loops: legacy.loops)

        return BalloonMeshAssetV2(
            shape: legacy.shape,
            vertexCount: legacy.vertexCount,
            loops: legacy.loops,
            restPositions: rest,
            restEdgeLengths: edgeLengths,
            restCurvature: curvature,
            moldWeight: moldW,
            thicknessProfile: thickness,
            designCornerMask: corners,
            nozzle: legacy.nozzle,
            lambdaMax: legacy.lambdaMax,
            uvCentroid: uvCentroid,
            centerlineNodes: [],
            referenceOutlines: legacy.keyframes,
            interior: legacy.interior
        )
    }

    private func resolveAssetV2(for shape: BalloonShape) -> BalloonMeshAssetV2? {
        if let found = assetsV2[shape.rawValue] { return found }
        if case .custom = shape { return assetsV2["round"] }
        return assetsV2["round"] ?? assetsV2.values.first
    }

    // MARK: - Main Simulation Step & Snapshot

    @discardableResult
    public func step(dt: Double, obstacles: ObstacleSnapshot = .empty, commands: [WorldCommand] = []) -> WorldSnapshot {
        let tStart = DispatchTime.now().uptimeNanoseconds
        lastObstacles = obstacles

        // 1. Apply commands in order
        for cmd in commands {
            applyCommand(cmd, obstacles: obstacles)
        }

        // 2. Clean up connections referencing closed or minimized windows; pause retainedOffscreen ones
        syncWindowConnections(obstacles: obstacles)

        // 3. Advance physics if unpaused and dt > 0
        let rawDt = (dt.isFinite && dt > 0.0) ? min(dt, 1.0 / 20.0) : 0.0
        let effScale = settings.effectiveTimeScale
        let effDt = (isPaused || effScale <= 0.0) ? 0.0 : rawDt * effScale

        if effDt > 0.0 && !entries.isEmpty {
            simTime += effDt
            tick += 1
            environment.advance(effDt)
            let curAmbientP = max(1000.0, environment.pressure.value)
            let curGravity = environment.gravity.value
            let curSoftness = environment.softness.value
            let curAmbientRho = max(0.0, environment.density.value)

            // Apply smoothed puffs, hold-to-inflate, auto-inflate, recovery, leaks, and open nozzle venting
            advanceGasInventories(dt: effDt, ambientPressure: curAmbientP)

            // Compute external forces (buoyancy + gravity, rubber bands, shared nozzle, surface force, wide-area pull)
            let maxNewton = isOverloaded && settings.effectiveReduceSolverIterationsWhenOverloaded ? 4 : 6
            prepareBodyForcesAndAnchors(
                dt: effDt,
                gravity: curGravity,
                ambientDensity: curAmbientRho,
                obstacles: obstacles
            )

            // Build per-layer obstacles (respecting Dock blocksAllBalloonLayers) with swept-window interpolation & inferred velocity
            let baseWalls = buildDisplayBoundaryWalls(obstacles: obstacles)
            var wallsByLayer: [BalloonLayer: [WallObstacleV3]] = [
                .behind: baseWalls,
                .normal: baseWalls,
                .front: baseWalls,
            ]
            var nextWindowFrames: [Int: BoardRect] = [:]
            var anyWindowMoved = false
            for win in obstacles.windows {
                nextWindowFrames[win.id] = win.frame
                let prevFrame = previousWindowFrames[win.id]
                var winVel = SIMD2<Double>(win.velocity.x, win.velocity.y)
                let frameChanged = prevFrame.map { $0 != win.frame } ?? false
                if frameChanged { anyWindowMoved = true }
                if (winVel.x * winVel.x + winVel.y * winVel.y) < 1e-6, let prev = prevFrame, frameChanged {
                    let dx = (win.frame.center.x - prev.center.x) / max(effDt, 1e-4)
                    let dy = (win.frame.center.y - prev.center.y) / max(effDt, 1e-4)
                    let spd = sqrt(dx * dx + dy * dy)
                    if spd > 8.0 {
                        winVel = SIMD2<Double>(dx * 8.0 / spd, dy * 8.0 / spd)
                    } else {
                        winVel = SIMD2<Double>(dx, dy)
                    }
                }
                if (winVel.x * winVel.x + winVel.y * winVel.y) > 1e-4 { anyWindowMoved = true }
                let prevSDF = frameChanged ? prevFrame.map { RoundedRectSDF(rect: $0, cornerRadius: win.cornerRadius) } : nil
                let wr = WallObstacleV3.roundedRect(sdf: win.sdf, slack: 0.0, velocity: winVel, previousSDF: prevSDF)
                if win.blocksAllBalloonLayers {
                    wallsByLayer[.behind, default: []].append(wr)
                    wallsByLayer[.normal, default: []].append(wr)
                    wallsByLayer[.front, default: []].append(wr)
                } else {
                    wallsByLayer[win.layer, default: []].append(wr)
                }
            }
            previousWindowFrames = nextWindowFrames
            if anyWindowMoved {
                windowRecentlyMovedRemaining = 0.6
                for idx in entries.indices { wakeBalloon(at: idx) }
            } else if windowRecentlyMovedRemaining > 0.0 {
                windowRecentlyMovedRemaining = max(0.0, windowRecentlyMovedRemaining - effDt)
            }

            // Sync friction settings into layer worlds (already friction coefficients μ)
            let wFric = settings.windowFriction.isFinite ? settings.windowFriction.clamped(to: 0.0...4.0) : 10.0
            let bFric = settings.balloonFriction.isFinite ? settings.balloonFriction.clamped(to: 0.0...4.0) : 10.0
            for layer in BalloonLayer.allCases {
                layerWorlds[layer]?.windowFriction = wFric
                layerWorlds[layer]?.balloonFriction = bFric
            }

            // Sleep / wake arbitration + rigid mode (softness <= 0) + SolverV3 deformable step per layer
            updateIdleSleepAndStepLayers(
                dt: effDt,
                wallsByLayer: wallsByLayer,
                baseWalls: baseWalls,
                obstacles: obstacles,
                curSoftness: curSoftness,
                maxNewton: maxNewton
            )

            // Post-step contact collection, frame speed clamp during transitions, and retreat state machine
            postStepContactsAndRetreat(dt: effDt, obstacles: obstacles, wallsByLayer: wallsByLayer)
        } else if !commands.isEmpty && isPaused {
            // Even while paused, enforce explicit settings & sizes cleanly
            syncActiveParameters(curSoftness: environment.softness.value)
        }

        publicationCounter &+= 1
        let tEnd = DispatchTime.now().uptimeNanoseconds
        lastStepDuration = Double(tEnd - tStart) / 1e9
        return snapshot()
    }

    public func snapshot() -> WorldSnapshot {
        var bSnaps: [BalloonSnapshot] = []
        bSnaps.reserveCapacity(entries.count)
        var speciesSet: [GasSpecies] = []
        var retreatDiags: [RetreatDiagnostic] = []
        retreatDiags.reserveCapacity(entries.count)

        let trackedWindowIDs = Set(lastObstacles.windows.map(\.id))

        for entry in entries {
            let b = entry.body
            let geo = b.buildSnapshotGeometry()
            let mStd = standardMoles(for: b, sizeScale: entry.effectiveLinearScale)
            let fill = mStd > 1e-12 ? b.totalMoles / mStd : 1.0
            let meanDp = b.gas.nodePressures.isEmpty
                ? sphereOverpressure(body: b)
                : (b.gas.nodePressures.reduce(0.0, +) / Double(b.gas.nodePressures.count)) - environment.pressure.value

            let sMin1To1: Float
            if fill < 1.0 {
                sMin1To1 = Float(max(-1.0, min(0.0, fill - 1.0)))
            } else {
                let sMax = max(1.01, pow(b.material.lambdaMax / BalloonCalibration.lambdaStd, 3.0))
                sMin1To1 = Float(min(1.0, max(0.0, (fill - 1.0) / max(sMax - 1.0, 0.2))))
            }

            let isGrabbed = activeGrab?.id == entry.id
            var snap = BalloonSnapshot(
                id: entry.id,
                shape: entry.shape,
                color: entry.color,
                layer: entry.layer,
                vertices: geo.vertices,
                loopSizes: geo.loopSizes,
                lambdaPerVertex: geo.lambdaPerVertex,
                regionShape: [sMin1To1],
                nozzle: geo.nozzle,
                contactNormals: entry.lastContactNormals,
                isSelected: entry.isSelected,
                isGrabbed: isGrabbed,
                isPinned: entry.isPinned,
                isAutoInflating: entry.autoInflating,
                pressureDeltaPa: meanDp,
                totalMoles: b.totalMoles,
                fillRatio: fill,
                dominantSpecies: entry.species,
                centroid: geo.centroid,
                decor: entry.decor,
                retreatDisabled: entry.retreatDisabled,
                neckSoftnessOverride: entry.neckSoftnessOverride,
                neckSoftnessDefault: entry.neckSoftnessDefault,
                sizeScale: entry.effectiveLinearScale,
                sizeMultiplier: entry.sizeMultiplier
            )
            snap.layerIsExplicit = entry.layerIsExplicit
            snap.windowContactGeometrySolved = true
            snap.normalLayerEntryRemaining = entry.normalLayerEntryRemaining
            snap.areaCentroid = geo.areaCentroid
            snap.isAsleep = entry.isAsleep
            if b.waterArea > 1e-9 && b.lastWaterFillFraction > 1e-4 {
                let originF = SIMD2<Float>(Float(b.lastWaterlineOrigin.x), Float(b.lastWaterlineOrigin.y))
                let normalF = SIMD2<Float>(Float(b.lastWaterlineNormal.x), Float(b.lastWaterlineNormal.y))
                let waveLen = Float(2.0 * max(b.lastWaterlineWidth, 0.04))
                let waveAmp = Float(b.sloshWaveAmp)
                let fillFrac = Float(b.lastWaterFillFraction)
                snap.liquidSurfaces = (0..<6).map { reg in
                    LiquidSurfaceSnapshot(
                        region: reg,
                        origin: originF,
                        normal: normalF,
                        waveAmplitude: waveAmp,
                        waveLength: waveLen,
                        fillFraction: fillFrac
                    )
                }
            }
            bSnaps.append(snap)

            if !speciesSet.contains(entry.species) {
                speciesSet.append(entry.species)
            }

            let reasonStr: String
            if entry.retreat.isCrowded { reasonStr = "拥挤" }
            else if entry.retreat.isCovered { reasonStr = "遮盖" }
            else if entry.retreat.isCrushed { reasonStr = "压扁" }
            else if entry.retreat.isSpawnedBehind { reasonStr = "后层出生或存档恢复" }
            else if entry.retreat.isManualOnce { reasonStr = "仅单次移动" }
            else if entry.retreat.isRetreated { reasonStr = "挤压" }
            else { reasonStr = "无" }

            let bbox = boundingRect(of: b.positions)
            let normalWindows = lastObstacles.windows.filter { $0.layer == .normal && !$0.blocksAllBalloonLayers }
            let cov = coverageRatio(box: bbox, windows: normalWindows)
            let allWinOverlap = coverageRatio(box: bbox.expanded(by: RetreatStateMachine.safetyMargin), windows: normalWindows)
            let diag = RetreatDiagnostic(
                id: entry.id,
                shape: entry.shape,
                layer: entry.layer,
                layerIsExplicit: entry.layerIsExplicit,
                isPinned: entry.isPinned,
                isRetreated: entry.retreat.isRetreated,
                reason: reasonStr,
                enteredTick: entry.retreat.isRetreated ? tick : -1,
                retreatedSeconds: entry.retreat.retreatedDuration,
                blockerIDs: Array(entry.retreat.blockerIDs).sorted(),
                blockersStillTracked: Array(entry.retreat.blockerIDs.intersection(trackedWindowIDs)).sorted(),
                coverage: cov,
                coverageReleaseBelow: RetreatStateMachine.coverageReleaseThreshold(
                    threshold: settings.retreatCoverageThreshold,
                    hysteresis: settings.retreatCoverageHysteresis
                ),
                allWindowOverlap: allWinOverlap,
                allWindowOverlapLimit: 0.25,
                blockerOverlap: cov,
                blockerOverlapLimit: RetreatStateMachine.squeezeReleaseMaxOverlap,
                crowding: 0.0,
                crowdingReleaseBelow: 0.85,
                areaDeficit: max(0.0, 1.0 - geo.netArea / max(b.restNetArea * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd, 1e-8)),
                worstSqueeze: entry.retreat.lastSqueeze,
                speedLimitRemaining: entry.retreat.speedLimitRemaining,
                normalLayerEntryRemaining: entry.normalLayerEntryRemaining,
                releaseSatisfied: !entry.retreat.isRetreated,
                verdict: entry.retreat.isRetreated ? "退避中(\(reasonStr))" : "正常(\(entry.layer.rawValue))"
            )
            retreatDiags.append(diag)
        }

        // Connection snapshots with subtle catenary midpoint curve
        var connSnaps: [ConnectionSnapshot] = []
        connSnaps.reserveCapacity(connections.count)
        var connectedWinIDs = Set<Int>()
        for conn in connections {
            guard let idxA = entryIndexByID[conn.balloonA] else { continue }
            let endA = knotMidpoint(of: entries[idxA].body)
            let endB: SIMD2<Double>
            if conn.kind == .rubberBandBalloon, let bID = conn.balloonB, let idxB = entryIndexByID[bID] {
                endB = knotMidpoint(of: entries[idxB].body)
            } else if let wID = conn.windowID {
                connectedWinIDs.insert(wID)
                if let p = resolvedWindowPoint(conn: conn, obstacles: lastObstacles) {
                    endB = p
                } else if let cached = conn.lastWindowWorldPoint {
                    endB = cached
                } else {
                    endB = endA
                }
            } else {
                continue
            }
            let d = simd_length(endB - endA)
            var midPts: [SIMD2<Float>] = []
            if conn.restLength > d + 0.002 {
                let sag = min(0.18, 0.45 * sqrt(max(0.0, conn.restLength * conn.restLength - d * d)))
                let steps = 4
                let gravitySign: Double = environment.gravity.value >= 0 ? -1.0 : 1.0
                for s in 1..<steps {
                    let u = Double(s) / Double(steps)
                    let p = endA * (1.0 - u) + endB * u
                    let arch = 4.0 * u * (1.0 - u) * sag * gravitySign
                    midPts.append(SIMD2<Float>(Float(p.x), Float(p.y + arch)))
                }
            }
            connSnaps.append(ConnectionSnapshot(
                kind: conn.kind,
                balloonA: conn.balloonA,
                balloonB: conn.balloonB,
                windowID: conn.windowID,
                endpointA: SIMD2<Float>(Float(endA.x), Float(endA.y)),
                endpointB: SIMD2<Float>(Float(endB.x), Float(endB.y)),
                isActive: conn.isActive,
                points: midPts,
                windowEdgeAnchor: conn.windowEdgeAnchor,
                id: conn.id
            ))
        }

        // Shared nozzle snapshots
        var snSnaps: [SharedNozzleNodeSnapshot] = []
        for grp in sharedNozzleGroups {
            let live = grp.members.compactMap { entryIndexByID[$0] }
            guard live.count >= 2 else { continue }
            var sum = SIMD2<Double>.zero
            for i in live { sum += knotMidpoint(of: entries[i].body) }
            sum /= Double(live.count)
            snSnaps.append(SharedNozzleNodeSnapshot(
                members: live.map { entries[$0].id },
                position: SIMD2<Float>(Float(sum.x), Float(sum.y))
            ))
        }

        var worldSnap = WorldSnapshot(
            tick: tick,
            simTime: simTime,
            balloons: bSnaps,
            connections: connSnaps,
            sharedNozzleNodes: snSnaps,
            isPaused: isPaused,
            effectiveTimeScale: settings.effectiveTimeScale,
            stepDuration: lastStepDuration,
            frameDisplacementClampCount: 0,
            gasSpeciesInUse: speciesSet
        )
        worldSnap.connectionWindowIDs = Array(connectedWinIDs).sorted()
        worldSnap.ordinaryNextGasSpeciesID = nextGas.rawValue
        worldSnap.retreatDiagnostics = retreatDiags
        return worldSnap
    }

    // MARK: - Command Dispatch

    private func applyCommand(_ cmd: WorldCommand, obstacles: ObstacleSnapshot) {
        switch cmd {
        case let .registerMesh(legacyAsset):
            let v2 = convertLegacyAsset(legacyAsset)
            assetsV2[v2.shape] = v2

        case let .addBalloon(shape, color, decor, count):
            let clampedCount = max(1, count)
            for idx in 0..<clampedCount {
                spawnNewBalloon(
                    shape: shape,
                    color: color,
                    decor: decor,
                    preferredPosition: nil,
                    layer: .normal,
                    neckSoftnessDefault: settings.neckSoftnessDefault(for: shape.rawValue),
                    sizeScale: settings.sizeScale(for: shape.rawValue),
                    initialFill: 1.0,
                    indexHint: idx,
                    obstacles: obstacles
                )
            }

        case let .positionedBirth(shape, color, decor, placement):
            spawnNewBalloon(
                shape: shape,
                color: color,
                decor: decor,
                preferredPosition: placement.position,
                layer: placement.layer,
                neckSoftnessDefault: placement.neckSoftnessDefault,
                sizeScale: placement.sizeScale,
                initialFill: placement.initialFill,
                indexHint: 0,
                obstacles: obstacles
            )

        case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating, layer, decor, layerIsExplicit, retreatDisabled, neckSoftnessOverride, neckSoftnessDefault, sizeScale, sizeMultiplier):
            restoreSavedBalloon(
                shape: shape, color: color, position: position, fill: fill, species: species,
                tied: tied, autoInflating: autoInflating, layer: layer, decor: decor,
                layerIsExplicit: layerIsExplicit, retreatDisabled: retreatDisabled,
                neckSoftnessOverride: neckSoftnessOverride, neckSoftnessDefault: neckSoftnessDefault,
                sizeScale: sizeScale, sizeMultiplier: sizeMultiplier,
                obstacles: obstacles
            )

        case let .removeBalloon(id):
            removeBalloon(id: id)

        case let .selectionChanged(ids):
            let selected = Set(ids)
            for idx in entries.indices {
                entries[idx].isSelected = selected.contains(entries[idx].id)
            }

        case let .setColor(id, color):
            if let idx = entryIndexByID[id] {
                entries[idx].color = color
            }

        case let .setDecor(id, decor):
            if let idx = entryIndexByID[id] {
                entries[idx].decor = decor
            }

        case let .setGas(id, species):
            if let idx = entryIndexByID[id] {
                let wasLiquid = entries[idx].species.isLiquid
                entries[idx].species = species
                if species.isLiquid {
                    if !wasLiquid || entries[idx].body.waterArea <= 1e-9 {
                        let stdArea = entries[idx].body.restNetArea * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd
                        entries[idx].body.waterArea = 0.52 * stdArea
                    }
                    entries[idx].body.updateHydrostaticsAndMasses(dt: 0.0, gravity: environment.gravity.value)
                } else if wasLiquid {
                    entries[idx].body.waterArea = 0.0
                    entries[idx].body.updateHydrostaticsAndMasses(dt: 0.0, gravity: environment.gravity.value)
                }
                wakeBalloon(at: idx)
            }

        case let .setNextGas(species):
            nextGas = species

        case let .inflate(id, mode, cursor):
            guard let idx = entryIndexByID[id] else { break }
            wakeBalloon(at: idx)
            enqueueInflateCommand(entryIndex: idx, mode: mode, cursor: cursor)

        case let .inflateHoldBegin(id, deflate, cursor):
            guard entryIndexByID[id] != nil else { break }
            activeInflateHold = ActiveInflateHoldState(id: id, deflate: deflate, cursor: cursor)
            if !deflate && settings.autoTieOnInflate, let idx = entryIndexByID[id] {
                entries[idx].body.isTied = true
            }
            if let idx = entryIndexByID[id] { wakeBalloon(at: idx) }

        case let .inflateHoldSet(deflate):
            if activeInflateHold != nil {
                activeInflateHold?.deflate = deflate
                if !deflate && settings.autoTieOnInflate, let id = activeInflateHold?.id, let idx = entryIndexByID[id] {
                    entries[idx].body.isTied = true
                }
            }

        case .inflateHoldEnd:
            activeInflateHold = nil

        case let .autoInflate(id, on):
            if let idx = entryIndexByID[id] {
                entries[idx].autoInflating = on
                if on { wakeBalloon(at: idx) }
            }

        case let .openNozzle(id):
            if let idx = entryIndexByID[id] {
                entries[idx].body.isTied = false
                wakeBalloon(at: idx)
            }

        case let .tieNozzle(id):
            if let idx = entryIndexByID[id] {
                entries[idx].body.isTied = true
                wakeBalloon(at: idx)
            }

        case let .grabBegin(id, worldPoint):
            guard let idx = entryIndexByID[id] else { break }
            if entries[idx].layer != .normal && !entries[idx].isPinned {
                layerBeforeGrabPromotion[id] = entries[idx].layer
                entries[idx].layer = .front
            }
            let weights = buildGaussianOuterWeights(body: entries[idx].body, worldPoint: SIMD2(worldPoint.x, worldPoint.y))
            activeGrab = ActiveGrabState(id: id, isDrag: false, weights: weights, target: SIMD2(worldPoint.x, worldPoint.y))
            wakeBalloon(at: idx)

        case let .grabMove(worldPoint):
            if let g = activeGrab, !g.isDrag {
                activeGrab?.target = SIMD2(worldPoint.x, worldPoint.y)
                if let idx = entryIndexByID[g.id] { wakeBalloon(at: idx) }
            }

        case .grabEnd:
            if let g = activeGrab, !g.isDrag {
                if let idx = entryIndexByID[g.id] { restoreAnchor(for: idx) }
                restoreGrabPromotedLayer(g.id, obstacles: obstacles)
                activeGrab = nil
            }

        case let .dragBegin(id, worldPoint):
            guard let idx = entryIndexByID[id] else { break }
            if entries[idx].layer != .normal && !entries[idx].isPinned {
                layerBeforeGrabPromotion[id] = entries[idx].layer
                entries[idx].layer = .front
            }
            let weights = buildGaussianOuterWeights(body: entries[idx].body, worldPoint: SIMD2(worldPoint.x, worldPoint.y))
            activeGrab = ActiveGrabState(id: id, isDrag: true, weights: weights, target: SIMD2(worldPoint.x, worldPoint.y))
            wakeBalloon(at: idx)

        case let .dragMove(worldPoint):
            if let g = activeGrab, g.isDrag {
                activeGrab?.target = SIMD2(worldPoint.x, worldPoint.y)
                if let idx = entryIndexByID[g.id] { wakeBalloon(at: idx) }
            }

        case .dragEnd:
            if let g = activeGrab, g.isDrag {
                if let idx = entryIndexByID[g.id] { restoreAnchor(for: idx) }
                restoreGrabPromotedLayer(g.id, obstacles: obstacles)
                activeGrab = nil
            }

        case let .pin(id, worldPoint):
            guard let idx = entryIndexByID[id] else { break }
            layerBeforeGrabPromotion.removeValue(forKey: id)
            let pt = SIMD2(worldPoint.x, worldPoint.y)
            entries[idx].isPinned = true
            entries[idx].pinTarget = pt
            entries[idx].pinWeights = buildGaussianOuterWeights(body: entries[idx].body, worldPoint: pt)
            wakeBalloon(at: idx)

        case let .unpin(id):
            guard let idx = entryIndexByID[id] else { break }
            entries[idx].isPinned = false
            entries[idx].pinTarget = nil
            entries[idx].pinWeights = []
            restoreAnchor(for: idx)
            wakeBalloon(at: idx)

        case let .surfaceForceBegin(id, worldPoint, mode, boosted):
            guard let idx = entryIndexByID[id] else { break }
            let pt = SIMD2(worldPoint.x, worldPoint.y)
            let body = entries[idx].body
            let vIdx = nearestOuterBodyVertex(body: body, to: pt)
            let cent = body.areaCentroid()
            let initDist = max(0.02, simd_length(body.positions[vIdx] - cent))
            activeSurfaceForce = ActiveSurfaceForceState(
                id: id,
                centerVertex: vIdx,
                initialDistanceFromCentroid: initDist,
                initialCenterPos: body.positions[vIdx],
                targetPoint: pt,
                mode: mode,
                boosted: boosted,
                elapsed: 0.0
            )
            wakeBalloon(at: idx)

        case let .surfaceForceMove(worldPoint):
            guard var sf = activeSurfaceForce else { break }
            let pt = SIMD2(worldPoint.x, worldPoint.y)
            sf.targetPoint = pt
            if settings.surfaceGestureStyle == .normalPress, let idx = entryIndexByID[sf.id] {
                sf.centerVertex = nearestOuterBodyVertex(body: entries[idx].body, to: pt)
            }
            activeSurfaceForce = sf
            if let idx = entryIndexByID[sf.id] { wakeBalloon(at: idx) }

        case let .surfaceForceSet(mode, boosted):
            if activeSurfaceForce != nil {
                activeSurfaceForce?.mode = mode
                activeSurfaceForce?.boosted = boosted
            }

        case .surfaceForceEnd:
            activeSurfaceForce = nil

        case let .connect(idA, idB):
            guard idA != idB,
                  let idxA = entryIndexByID[idA],
                  let idxB = entryIndexByID[idB] else { break }
            let already = connections.contains {
                $0.kind == .rubberBandBalloon &&
                (($0.balloonA == idA && $0.balloonB == idB) || ($0.balloonA == idB && $0.balloonB == idA))
            }
            guard !already else { break }
            let d = simd_length(knotMidpoint(of: entries[idxB].body) - knotMidpoint(of: entries[idxA].body))
            let restLen = max(0.04, d * (1.0 + max(0.0, settings.rubberBandSlack)))
            connections.append(RuntimeConnection(
                id: allocateConnectionID(),
                kind: .rubberBandBalloon,
                balloonA: idA, balloonB: idB,
                windowID: nil, windowEdgeAnchor: nil, windowLocalPoint: nil,
                restLength: restLen, isActive: true, lastWindowWorldPoint: nil
            ))
            wakeBalloon(at: idxA); wakeBalloon(at: idxB)

        case let .connectToWindow(id, windowID, localPoint):
            guard let idxA = entryIndexByID[id] else { break }
            let anchor = WindowEdgeAnchor.nearest(to: Vector2(x: localPoint.x, y: localPoint.y),
                                                in: obstacles.windows.first(where: { $0.id == windowID })?.frame ?? BoardRect(x: 0, y: 0, width: 1, height: 1))
            let wPt = obstacles.windows.first(where: { $0.id == windowID }).map {
                SIMD2<Double>($0.frame.minX + localPoint.x, $0.frame.minY + localPoint.y)
            } ?? knotMidpoint(of: entries[idxA].body)
            let d = simd_length(wPt - knotMidpoint(of: entries[idxA].body))
            connections.append(RuntimeConnection(
                id: allocateConnectionID(),
                kind: .rubberBandWindow,
                balloonA: id, balloonB: nil,
                windowID: windowID, windowEdgeAnchor: anchor, windowLocalPoint: localPoint,
                restLength: max(0.04, d * (1.0 + max(0.0, settings.rubberBandSlack))),
                isActive: obstacles.windows.contains(where: { $0.id == windowID }),
                lastWindowWorldPoint: wPt
            ))
            wakeBalloon(at: idxA)

        case let .connectToWindowEdge(id, windowID, anchor):
            guard let idxA = entryIndexByID[id], anchor.isValid else { break }
            let win = obstacles.windows.first(where: { $0.id == windowID })
            let wPt = win.flatMap { anchor.point(in: $0.frame) }.map { SIMD2<Double>($0.x, $0.y) }
                ?? knotMidpoint(of: entries[idxA].body)
            let d = simd_length(wPt - knotMidpoint(of: entries[idxA].body))
            connections.append(RuntimeConnection(
                id: allocateConnectionID(),
                kind: .rubberBandWindow,
                balloonA: id, balloonB: nil,
                windowID: windowID, windowEdgeAnchor: anchor, windowLocalPoint: nil,
                restLength: max(0.04, d * (1.0 + max(0.0, settings.rubberBandSlack))),
                isActive: win != nil,
                lastWindowWorldPoint: wPt
            ))
            wakeBalloon(at: idxA)

        case let .bindForever(ids):
            let validIDs = ids.filter { entryIndexByID[$0] != nil }
            guard validIDs.count >= 2 else { break }
            // Merge into any intersecting shared nozzle group
            var merged = Set(validIDs)
            sharedNozzleGroups.removeAll { grp in
                if !merged.isDisjoint(with: grp.members) {
                    merged.formUnion(grp.members)
                    return true
                }
                return false
            }
            let sorted = Array(merged).sorted()
            sharedNozzleGroups.append(RuntimeSharedNozzleGroup(members: sorted))
            for id in sorted {
                if let idx = entryIndexByID[id] { wakeBalloon(at: idx) }
            }

        case let .disconnect(ids, kinds):
            let idSet = Set(ids)
            if kinds.contains(.rubberBandBalloon) {
                connections.removeAll { c in
                    c.kind == .rubberBandBalloon && (idSet.contains(c.balloonA) || c.balloonB.map(idSet.contains) == true)
                }
            }
            if kinds.contains(.rubberBandWindow) {
                connections.removeAll { c in
                    c.kind == .rubberBandWindow && idSet.contains(c.balloonA)
                }
            }
            if kinds.contains(.sharedNozzle) {
                sharedNozzleGroups = sharedNozzleGroups.compactMap { grp in
                    let rem = grp.members.filter { !idSet.contains($0) }
                    return rem.count >= 2 ? RuntimeSharedNozzleGroup(members: rem) : nil
                }
            }

        case let .disconnectConnection(connID):
            connections.removeAll { $0.id == connID }

        case let .reconnectConnectionToWindowEdge(connectionID, windowID, anchor):
            guard anchor.isValid,
                  let cIdx = connections.firstIndex(where: { $0.id == connectionID && $0.kind == .rubberBandWindow }),
                  let win = obstacles.windows.first(where: { $0.id == windowID }),
                  let pt = anchor.point(in: win.frame) else { break }
            connections[cIdx].windowID = windowID
            connections[cIdx].windowEdgeAnchor = anchor
            connections[cIdx].windowLocalPoint = nil
            connections[cIdx].lastWindowWorldPoint = SIMD2<Double>(pt.x, pt.y)
            connections[cIdx].isActive = true

        case let .setLayer(ids, targetLayer, sticky):
            for id in ids {
                guard let idx = entryIndexByID[id] else { continue }
                wakeBalloon(at: idx)
                let currentLayer = entries[idx].layer
                if sticky {
                    // Explicit toggle: selecting the same layer returns to `.normal` (no longer locked if normal)
                    layerBeforeGrabPromotion.removeValue(forKey: id)
                    let nextLayer: BalloonLayer = (currentLayer == targetLayer && targetLayer != .normal) ? .normal : targetLayer
                    entries[idx].layer = nextLayer
                    entries[idx].layerIsExplicit = (nextLayer != .normal)
                    entries[idx].retreat.reset()
                    if nextLayer == .normal {
                        entries[idx].normalLayerEntryRemaining = 0.35
                        entries[idx].retreat.beginSpeedLimit(seconds: 0.35)
                    }
                } else {
                    // Temporary manual move -> normal retreat/return logic applies
                    guard !entries[idx].retreatDisabled, targetLayer != .normal else { continue }
                    entries[idx].layer = targetLayer
                    entries[idx].layerIsExplicit = false
                    entries[idx].retreat.forceRetreat(
                        blockers: [],
                        crowded: false,
                        manualOnce: true,
                        speedLimitSeconds: 0.35
                    )
                }
            }

        case let .setRetreatDisabled(id, disabled):
            guard let idx = entryIndexByID[id] else { break }
            entries[idx].retreatDisabled = disabled
            if disabled && entries[idx].retreat.isRetreated {
                entries[idx].layer = .normal
                entries[idx].layerIsExplicit = false
                entries[idx].retreat.reset()
                entries[idx].normalLayerEntryRemaining = 0.35
                entries[idx].retreat.beginSpeedLimit(seconds: 0.35)
            }

        case let .setNeckSoftnessOverride(id, value):
            guard let idx = entryIndexByID[id] else { break }
            entries[idx].neckSoftnessOverride = value.map { $0.clamped(to: 0...100) }
            entries[idx].body.neckSoftness = entries[idx].effectiveNeckSoftness
            wakeBalloon(at: idx)

        case let .setSizeMultiplier(id, value):
            guard let idx = entryIndexByID[id] else { break }
            entries[idx].sizeMultiplier = value.clamped(to: 0.25...4.0)
            entries[idx].body.setLinearSizeScale(entries[idx].effectiveLinearScale)
            wakeBalloon(at: idx)

        case let .applySettings(newSettings):
            let oldSettings = settings
            settings = newSettings
            if newSettings.needsEnvironmentTransition(from: oldSettings) {
                environment.retarget(settings: newSettings)
            }
            let matChanged = newSettings.latex != oldSettings.latex
            if matChanged {
                currentMaterial = LatexMaterialV3(from: newSettings.latex.law)
            }
            for idx in entries.indices {
                if matChanged {
                    entries[idx].body.material = currentMaterial
                }
                entries[idx].body.softness = environment.softness.value
                wakeBalloon(at: idx)
            }
            enforceMaxBalloonCount()

        case let .setOverloaded(overloaded):
            isOverloaded = overloaded

        case .pause:
            isPaused = true

        case .resume:
            isPaused = false
        }
    }

    // MARK: - Spawning, Restoration & Removal

    private func spawnNewBalloon(
        shape: BalloonShape,
        color: BalloonColor,
        decor: BalloonDecor,
        preferredPosition: Vector2?,
        layer: BalloonLayer,
        neckSoftnessDefault: Double,
        sizeScale: Double,
        initialFill: Double,
        indexHint: Int,
        obstacles: ObstacleSnapshot
    ) {
        enforceMaxBalloonCount(reservingOneSlot: true)
        guard let asset = resolveAssetV2(for: shape) else { return }

        let id = nextBalloonID
        nextBalloonID += 1
        let clampedSize = sizeScale.isFinite ? sizeScale.clamped(to: 0.25...4.0) : 1.0
        let initLinear = BalloonCalibration.lambdaStd * max(0.25, pow(max(initialFill, 0.01), 1.0 / 3.0))
        let body = SolverV3Balloon(
            id: id,
            asset: asset,
            material: currentMaterial,
            initialLinearScale: min(initLinear, asset.lambdaMax * 0.96)
        )
        body.softness = environment.softness.value
        body.neckSoftness = neckSoftnessDefault.clamped(to: 0...100)
        body.setLinearSizeScale(clampedSize)
        if initialFill <= 0.0 {
            body.totalMoles = max(1e-7, emptyMoles(for: body, sizeScale: clampedSize))
        } else {
            let stdM = standardMoles(for: body, sizeScale: clampedSize)
            body.totalMoles = stdM * initialFill
            body.gas.setTotalMoles(body.totalMoles)
        }

        // Initialize directly at exact authored equilibrium outline for the chosen fill (no BDF1 kick hack)
        body.computeAuthoredGoal(into: &body.qGoal)
        body.positions = body.qGoal
        body.xCur = body.qGoal
        body.xTilde = body.qGoal
        body.xTry = body.qGoal
        body.lastFittedGoal = body.qGoal
        body.lastMaxShapeDeviation = 0.0
        for i in 0..<body.vertexCount { body.velocities[i] = .zero }
        body.gravityAccel = environment.gravity.value

        // Choose spawn position inside display bounds if none given
        var spawnLayer = layer
        var spawnedBehindFallback = false
        let centerNow = body.areaCentroid()
        var targetPos = SIMD2<Double>(preferredPosition?.x ?? 0.0, preferredPosition?.y ?? 0.0)
        if preferredPosition == nil {
            let bounds = boundingRect(of: body.positions)
            let centeredBounds = BoardRect(
                x: bounds.minX - centerNow.x,
                y: bounds.minY - centerNow.y,
                width: bounds.width,
                height: bounds.height
            )
            let occupied = entries.map { boundingRect(of: $0.body.positions) }
            if !obstacles.displays.isEmpty {
                let choice = BalloonStartupPlacement.choose(
                    bounds: centeredBounds,
                    preferred: nil,
                    layer: layer,
                    layerIsExplicit: false,
                    retreatDisabled: false,
                    displays: obstacles.displays,
                    windows: obstacles.windows,
                    occupied: occupied,
                    index: indexHint + entries.count
                )
                targetPos = SIMD2(choice.position.x, choice.position.y)
                spawnLayer = choice.layer
                spawnedBehindFallback = (layer == .normal && choice.layer == .behind)
            } else {
                let jitterX = rng.nextDouble(in: -0.15...0.15)
                let jitterY = rng.nextDouble(in: -0.10...0.10)
                targetPos = SIMD2(jitterX, jitterY)
            }
        }
        body.translate(by: targetPos - centerNow)

        var retreat = RetreatStateMachine()
        if spawnedBehindFallback {
            let normalWindows = obstacles.windows.filter { $0.layer == .normal && !$0.blocksAllBalloonLayers }
            let bbox = boundingRect(of: body.positions)
            let blockers = Set(normalWindows.filter { $0.frame.intersects(bbox) }.map(\.id))
            if settings.retreatEnabled {
                let behind = rng.nextUnitDouble() < settings.behindRetreatChance
                spawnLayer = behind ? .behind : .front
                retreat.forceRetreat(blockers: blockers, crowded: false, covered: true, spawnedBehind: behind, speedLimitSeconds: 0.35)
            } else {
                retreat.forceRetreat(blockers: blockers, crowded: false, spawnedBehind: true, speedLimitSeconds: 0.35)
            }
        }

        let entry = RuntimeBalloonEntry(
            id: id,
            shape: shape,
            color: color,
            decor: decor,
            layer: spawnLayer,
            layerIsExplicit: layer != .normal,
            retreatDisabled: false,
            neckSoftnessOverride: nil,
            neckSoftnessDefault: neckSoftnessDefault.clamped(to: 0...100),
            baseSizeScale: clampedSize,
            sizeMultiplier: 1.0,
            species: nextGas,
            autoInflating: false,
            isSelected: false,
            retreat: retreat,
            body: body
        )
        if nextGas.isLiquid {
            let stdArea = body.restNetArea * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd
            body.waterArea = 0.52 * max(0.05, initialFill) * stdArea
            body.updateHydrostaticsAndMasses(dt: 0.0, gravity: environment.gravity.value)
        }
        entries.append(entry)
        entryIndexByID[id] = entries.count - 1
    }

    private func restoreSavedBalloon(
        shape: BalloonShape,
        color: BalloonColor,
        position: Vector2,
        fill: Double,
        species: GasSpecies,
        tied: Bool,
        autoInflating: Bool,
        layer: BalloonLayer,
        decor: BalloonDecor,
        layerIsExplicit: Bool,
        retreatDisabled: Bool,
        neckSoftnessOverride: Double?,
        neckSoftnessDefault: Double?,
        sizeScale: Double?,
        sizeMultiplier: Double?,
        obstacles: ObstacleSnapshot
    ) {
        enforceMaxBalloonCount(reservingOneSlot: true)
        guard let asset = resolveAssetV2(for: shape) else { return }

        let id = nextBalloonID
        nextBalloonID += 1
        let baseMult = (sizeMultiplier ?? 1.0).clamped(to: 0.25...4.0)
        let savedEff = (sizeScale ?? settings.sizeScale(for: shape.rawValue)).clamped(to: 0.25...4.0)
        let baseScale = (savedEff / max(baseMult, 1e-6)).clamped(to: 0.25...4.0)

        let safeFill = fill.isFinite ? max(fill, 0.05) : 1.0
        let initLinear = BalloonCalibration.lambdaStd * max(0.25, pow(safeFill, 1.0 / 3.0))
        let body = SolverV3Balloon(
            id: id,
            asset: asset,
            material: currentMaterial,
            initialLinearScale: min(initLinear, asset.lambdaMax * 0.96)
        )
        body.softness = environment.softness.value
        let neckDef = (neckSoftnessDefault ?? settings.neckSoftnessDefault(for: shape.rawValue)).clamped(to: 0...100)
        body.neckSoftness = (neckSoftnessOverride ?? neckDef).clamped(to: 0...100)
        body.isTied = tied
        body.setLinearSizeScale((baseScale * baseMult).clamped(to: 0.25...4.0))
        body.totalMoles = standardMoles(for: body, sizeScale: (baseScale * baseMult).clamped(to: 0.25...4.0)) * safeFill
        body.gas.setTotalMoles(body.totalMoles)

        let curC = body.vertexCentroid()
        body.translate(by: SIMD2(position.x, position.y) - curC)

        var actualLayer = layer
        var retreat = RetreatStateMachine()
        if !layerIsExplicit && !retreatDisabled && layer != .normal {
            retreat.forceRetreat(blockers: [], crowded: false, spawnedBehind: true, speedLimitSeconds: 0.35)
        } else if actualLayer == .normal && !layerIsExplicit && !retreatDisabled {
            let normalWindows = obstacles.windows.filter { $0.layer == .normal && !$0.blocksAllBalloonLayers }
            if !normalWindows.isEmpty {
                let bbox = boundingRect(of: body.positions)
                let cov = coverageRatio(box: bbox, windows: normalWindows)
                let cent = body.areaCentroid()
                let insideWindow = normalWindows.contains { win in
                    win.sdf.evaluate(Vector2(x: cent.x, y: cent.y)).distance < 0.0
                }
                if cov >= min(settings.retreatCoverageThreshold, 0.35) || insideWindow {
                    if settings.retreatEnabled {
                        let behind = rng.nextUnitDouble() < settings.behindRetreatChance
                        actualLayer = behind ? .behind : .front
                        let blockers = Set(normalWindows.filter { $0.frame.intersects(bbox) }.map(\.id))
                        retreat.forceRetreat(blockers: blockers, crowded: false, covered: true, crushed: false, speedLimitSeconds: 0.35)
                    } else if !obstacles.displays.isEmpty {
                        let centeredBounds = BoardRect(
                            x: bbox.minX - cent.x,
                            y: bbox.minY - cent.y,
                            width: bbox.width,
                            height: bbox.height
                        )
                        let occupied = entries.map { boundingRect(of: $0.body.positions) }
                        let choice = BalloonStartupPlacement.choose(
                            bounds: centeredBounds,
                            preferred: nil,
                            layer: actualLayer,
                            layerIsExplicit: false,
                            retreatDisabled: true,
                            displays: obstacles.displays,
                            windows: obstacles.windows,
                            occupied: occupied,
                            index: entries.count
                        )
                        body.translate(by: SIMD2(choice.position.x, choice.position.y) - cent)
                    }
                }
            }
        }

        let entry = RuntimeBalloonEntry(
            id: id,
            shape: shape,
            color: color,
            decor: decor,
            layer: actualLayer,
            layerIsExplicit: layerIsExplicit,
            retreatDisabled: retreatDisabled,
            neckSoftnessOverride: neckSoftnessOverride,
            neckSoftnessDefault: neckDef,
            baseSizeScale: baseScale,
            sizeMultiplier: baseMult,
            species: species,
            autoInflating: autoInflating,
            isSelected: false,
            retreat: retreat,
            body: body
        )
        if species.isLiquid {
            let stdArea = body.restNetArea * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd
            body.waterArea = 0.52 * min(safeFill, 1.5) * stdArea
            body.updateHydrostaticsAndMasses(dt: 0.0, gravity: environment.gravity.value)
        }
        entries.append(entry)
        entryIndexByID[id] = entries.count - 1
    }

    private func removeBalloon(id: BalloonID) {
        guard let idx = entryIndexByID[id] else { return }
        entries.remove(at: idx)
        rebuildEntryIndex()
        connections.removeAll { $0.balloonA == id || $0.balloonB == id }
        sharedNozzleGroups = sharedNozzleGroups.compactMap { grp in
            let rem = grp.members.filter { $0 != id }
            return rem.count >= 2 ? RuntimeSharedNozzleGroup(members: rem) : nil
        }
        if activeGrab?.id == id { activeGrab = nil }
        layerBeforeGrabPromotion.removeValue(forKey: id)
        if activeSurfaceForce?.id == id { activeSurfaceForce = nil }
        if activeInflateHold?.id == id { activeInflateHold = nil }
    }

    private func enforceMaxBalloonCount(reservingOneSlot: Bool = false) {
        let cap = max(1, min(200, settings.maxBalloonCount)) - (reservingOneSlot ? 1 : 0)
        while entries.count > max(0, cap), let oldest = entries.first {
            removeBalloon(id: oldest.id)
        }
    }

    private func rebuildEntryIndex() {
        entryIndexByID.removeAll(keepingCapacity: true)
        for (i, e) in entries.enumerated() {
            entryIndexByID[e.id] = i
        }
    }

    private func allocateConnectionID() -> Int {
        let id = nextConnectionID
        nextConnectionID += 1
        return id
    }

    // MARK: - Gas Inventory & Directional Fill

    private func standardMoles(for body: SolverV3Balloon, sizeScale: Double) -> Double {
        let effRestA = body.gas.centerline.count >= 2
            ? body.restNetArea
            : max(body.restOuterArea - body.gas.holePressureCoupling * body.restHoleAreas.reduce(0.0, +), 1e-6)
        let aEq = effRestA * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd
        let vEq = body.gas.cV * aEq * sqrt(aEq)
        let rEq = sqrt(aEq / Double.pi)
        let tEq = body.material.tensionAndSlope(lambda: BalloonCalibration.lambdaStd, tensionScale: body.effectiveTensionScale()).tension
        let dp = 2.0 * tEq / max(rEq, 1e-4)
        _ = sizeScale
        return (body.gas.pEnv + dp) * vEq / body.gas.rt
    }

    private func emptyMoles(for body: SolverV3Balloon, sizeScale: Double) -> Double {
        let _ = sizeScale
        let aEq = max(body.restNetArea, 1e-6)
        let vEq = body.gas.cV * aEq * sqrt(aEq)
        return body.gas.pEnv * vEq / body.gas.rt
    }

    private func maxMoles(for body: SolverV3Balloon, sizeScale: Double) -> Double {
        let _ = sizeScale
        let lamMax = body.material.lambdaMax * 0.96
        let effRestA = body.gas.centerline.count >= 2
            ? body.restNetArea
            : max(body.restOuterArea - body.gas.holePressureCoupling * body.restHoleAreas.reduce(0.0, +), 1e-6)
        let aEq = effRestA * lamMax * lamMax
        let vEq = body.gas.cV * aEq * sqrt(aEq)
        let rEq = sqrt(aEq / Double.pi)
        let tEq = body.material.tensionAndSlope(lambda: lamMax, tensionScale: body.effectiveTensionScale()).tension
        let dp = 2.0 * tEq / max(rEq, 1e-4)
        return (body.gas.pEnv + dp) * vEq / body.gas.rt
    }

    private func preferredNode(for body: SolverV3Balloon, placement: GasPlacement, cursor: Vector2?) -> Int? {
        guard !body.gas.centerline.isEmpty else { return nil }
        switch placement {
        case .nozzle:
            return 0
        case .uniform:
            return nil
        case .cursor:
            guard let cursor else { return nil }
            return nearestCenterlineNode(in: body, to: SIMD2(cursor.x, cursor.y))
        }
    }

    private func preferredDeflateNode(for body: SolverV3Balloon, placement: DeflatePlacement, cursor: Vector2?) -> Int? {
        guard !body.gas.centerline.isEmpty else { return nil }
        switch placement {
        case .nozzleRemove, .nozzleVent:
            return 0
        case .uniform:
            return nil
        case .cursor:
            guard let cursor else { return nil }
            return nearestCenterlineNode(in: body, to: SIMD2(cursor.x, cursor.y))
        }
    }

    private func nearestCenterlineNode(in body: SolverV3Balloon, to pt: SIMD2<Double>) -> Int {
        var bestNode = 0
        var bestDist = Double.infinity
        for (k, node) in body.gas.centerline.enumerated() {
            var c = SIMD2<Double>.zero
            if node.vertexIndices.isEmpty {
                c = SIMD2(node.position.x, node.position.y) * body.linearSizeScale
            } else {
                for vi in node.vertexIndices { c += body.positions[vi] }
                c /= Double(node.vertexIndices.count)
            }
            let d = simd_length_squared(c - pt)
            if d < bestDist {
                bestDist = d
                bestNode = k
            }
        }
        return bestNode
    }

    private func volumeToMoles(_ volumeM3: Double, ambientPressure: Double) -> Double {
        let rt = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
        return max(ambientPressure, 1000.0) * volumeM3 / rt
    }

    private func enqueueInflateCommand(entryIndex idx: Int, mode: InflateMode, cursor: Vector2?) {
        let b = entries[idx].body
        let s = entries[idx].effectiveLinearScale
        let mStd = standardMoles(for: b, sizeScale: s)
        let mMax = maxMoles(for: b, sizeScale: s)
        let mEmpty = emptyMoles(for: b, sizeScale: s)
        let ambP = environment.pressure.value

        var targetDelta = 0.0
        var duration = settings.singlePuffSmoothingDuration
        var node: Int? = nil

        switch mode {
        case .once:
            var deltaM = volumeToMoles(settings.singleInflateVolume, ambientPressure: ambP) * (s * s * s)
            if !settings.allowOverInflation {
                let headroom = max(0.0, mStd - b.totalMoles)
                deltaM = min(deltaM, headroom)
            } else {
                deltaM = min(deltaM, max(0.0, mMax - b.totalMoles))
            }
            targetDelta = deltaM
            node = preferredNode(for: b, placement: settings.inflatePlacement, cursor: cursor)
            if deltaM > 0 && settings.autoTieOnInflate { entries[idx].body.isTied = true }

        case .toStandard:
            targetDelta = mStd - b.totalMoles
            duration = settings.effectiveTransitionDuration
            node = targetDelta >= 0
                ? preferredNode(for: b, placement: settings.inflatePlacement, cursor: cursor)
                : preferredDeflateNode(for: b, placement: settings.deflatePlacement, cursor: cursor)
            if targetDelta > 0 && settings.autoTieOnInflate { entries[idx].body.isTied = true }

        case .fillToStandard:
            targetDelta = max(0.0, mStd - b.totalMoles)
            duration = settings.effectiveTransitionDuration
            node = preferredNode(for: b, placement: settings.inflatePlacement, cursor: cursor)
            if targetDelta > 0 && settings.autoTieOnInflate { entries[idx].body.isTied = true }

        case .toMax:
            guard entries[idx].body.softness > 0.0, settings.allowOverInflation else { return }
            targetDelta = max(0.0, mMax - b.totalMoles)
            duration = settings.effectiveTransitionDuration
            node = preferredNode(for: b, placement: settings.inflatePlacement, cursor: cursor)
            if targetDelta > 0 && settings.autoTieOnInflate { entries[idx].body.isTied = true }

        case .deflateOnce:
            let deltaM = volumeToMoles(settings.singleDeflateVolume, ambientPressure: ambP) * (s * s * s)
            targetDelta = -min(deltaM, max(0.0, b.totalMoles - mEmpty))
            node = preferredDeflateNode(for: b, placement: settings.deflatePlacement, cursor: cursor)

        case .toEmpty:
            targetDelta = min(0.0, mEmpty - b.totalMoles)
            duration = settings.effectiveTransitionDuration
            node = preferredDeflateNode(for: b, placement: settings.deflatePlacement, cursor: cursor)
        }

        guard abs(targetDelta) > 1e-9 else { return }
        if duration <= 1e-6 {
            applyMoleDelta(entryIndex: idx, delta: targetDelta, preferredNode: node)
        } else {
            entries[idx].puffs.append(SmoothPuff(remainingMoles: targetDelta, remainingTime: duration, preferredNode: node))
        }
    }

    private func applyMoleDelta(entryIndex idx: Int, delta: Double, preferredNode: Int?) {
        let b = entries[idx].body
        let s = entries[idx].effectiveLinearScale
        let mMin = max(1e-7, emptyMoles(for: b, sizeScale: s) * 0.25)
        let mMax = maxMoles(for: b, sizeScale: s)
        let nextMoles = min(mMax, max(mMin, b.totalMoles + delta))
        b.totalMoles = nextMoles
        b.gas.setTotalMoles(nextMoles, aroundNode: preferredNode)
        // Untie automatically when emptied below 1% above empty rest threshold
        let mStd = standardMoles(for: b, sizeScale: s)
        let mEmpty = emptyMoles(for: b, sizeScale: s)
        if entries[idx].species.isLiquid {
            let fillFrac = (nextMoles - mEmpty) / max(mStd - mEmpty, 1e-9)
            let stdArea = b.restNetArea * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd
            b.waterArea = max(0.0, min(1.5, fillFrac)) * 0.52 * stdArea
        }
        if nextMoles <= mEmpty + 0.01 * max(1e-7, mStd - mEmpty) {
            b.isTied = false
        }
    }

    private func advanceGasInventories(dt: Double, ambientPressure: Double) {
        for idx in entries.indices {
            let s = entries[idx].effectiveLinearScale
            let mStd = standardMoles(for: entries[idx].body, sizeScale: s)
            let mMax = maxMoles(for: entries[idx].body, sizeScale: s)

            // 1. Queued smooth puffs/transitions
            var iPuff = entries[idx].puffs.count - 1
            while iPuff >= 0 {
                var puff = entries[idx].puffs[iPuff]
                let stepFrac = puff.remainingTime <= dt ? 1.0 : (dt / puff.remainingTime)
                let delta = puff.remainingMoles * stepFrac
                applyMoleDelta(entryIndex: idx, delta: delta, preferredNode: puff.preferredNode)
                puff.remainingMoles -= delta
                puff.remainingTime = max(0.0, puff.remainingTime - dt)
                if puff.remainingTime <= 1e-9 || abs(puff.remainingMoles) <= 1e-12 {
                    entries[idx].puffs.remove(at: iPuff)
                } else {
                    entries[idx].puffs[iPuff] = puff
                }
                iPuff -= 1
            }

            // 2. Continuous hold-to-inflate/deflate (1 puff per 0.5 s)
            if let hold = activeInflateHold, hold.id == entries[idx].id {
                let volRate = hold.deflate ? -(settings.singleDeflateVolume / 0.5) : (settings.singleInflateVolume / 0.5)
                var dm = volumeToMoles(volRate * dt, ambientPressure: ambientPressure) * (s * s * s)
                let limit = settings.allowOverInflation ? mMax : mStd
                if !hold.deflate && entries[idx].body.totalMoles + dm > limit {
                    dm = max(0.0, limit - entries[idx].body.totalMoles)
                }
                let node = hold.deflate
                    ? preferredDeflateNode(for: entries[idx].body, placement: settings.deflatePlacement, cursor: hold.cursor)
                    : preferredNode(for: entries[idx].body, placement: settings.inflatePlacement, cursor: hold.cursor)
                applyMoleDelta(entryIndex: idx, delta: dm, preferredNode: node)
            }

            // 3. Auto-inflate
            if entries[idx].autoInflating {
                let limit = settings.allowOverInflation ? mMax : mStd
                let dm = volumeToMoles(settings.autoInflateRate * dt, ambientPressure: ambientPressure) * (s * s * s)
                let bounded = min(dm, max(0.0, limit - entries[idx].body.totalMoles))
                if bounded > 0.0 {
                    let node = preferredNode(for: entries[idx].body, placement: settings.autoInflatePlacement, cursor: nil)
                    applyMoleDelta(entryIndex: idx, delta: bounded, preferredNode: node)
                }
            }

            // 4. Over-inflation recovery
            if settings.overInflationRecoverySlider > 0.0 && entries[idx].body.totalMoles > mStd {
                let recoverSeconds = (20.0 / max(settings.overInflationRecoverySlider, 1e-4)).clamped(to: 0.2...3600.0)
                let rate = max(0.0, mMax - mStd) / recoverSeconds
                let dm = -min(entries[idx].body.totalMoles - mStd, rate * dt)
                let node = (settings.overInflationRecoveryLocation == .nozzle && !entries[idx].body.gas.centerline.isEmpty) ? 0 : nil
                applyMoleDelta(entryIndex: idx, delta: dm, preferredNode: node)
            }

            // 5. Skin / nozzle leaks
            if settings.skinLeakEnabled && settings.skinLeakRate > 0.0 {
                let dm = -volumeToMoles(settings.skinLeakRate * dt, ambientPressure: ambientPressure)
                applyMoleDelta(entryIndex: idx, delta: dm, preferredNode: nil)
            }
            if settings.nozzleLeakEnabled && settings.nozzleLeakRate > 0.0 {
                let dm = -volumeToMoles(settings.nozzleLeakRate * dt, ambientPressure: ambientPressure)
                applyMoleDelta(entryIndex: idx, delta: dm, preferredNode: entries[idx].body.gas.centerline.isEmpty ? nil : 0)
            }

            // 6. Untied nozzle spontaneous orifice discharge -> removes moles from nozzle
            if !entries[idx].body.isTied {
                let b = entries[idx].body
                let mEmpty = emptyMoles(for: b, sizeScale: s)
                if b.totalMoles > mEmpty + 1e-6 {
                    let pOver = max(0.0, sphereOverpressure(body: b))
                    let dm = -min(b.totalMoles - mEmpty, 0.0028 * sqrt(max(pOver, 1.0)) * dt * (s * s))
                    applyMoleDelta(entryIndex: idx, delta: dm, preferredNode: b.gas.centerline.isEmpty ? nil : 0)
                }
            }
        }

        // Shared nozzle pressure equalization across permanently bound members
        for grp in sharedNozzleGroups {
            let idxs = grp.members.compactMap { entryIndexByID[$0] }
            guard idxs.count >= 2 else { continue }
            var totalStd = 0.0
            var totalMoles = 0.0
            for i in idxs {
                let b = entries[i].body
                totalStd += standardMoles(for: b, sizeScale: entries[i].effectiveLinearScale)
                totalMoles += b.totalMoles
            }
            let targetFill = totalMoles / max(totalStd, 1e-9)
            for i in idxs {
                let b = entries[i].body
                let mStd = standardMoles(for: b, sizeScale: entries[i].effectiveLinearScale)
                let desired = mStd * targetFill
                let blend = (desired - b.totalMoles) * min(1.0, dt * 8.0)
                applyMoleDelta(entryIndex: i, delta: blend, preferredNode: b.gas.centerline.isEmpty ? nil : 0)
            }
        }
    }

    // MARK: - Forces, Buoyancy, Connections, Surface Forces & Anchors

    private func effectiveMolarMass(of species: GasSpecies) -> Double {
        if let ov = settings.gasMolarMass[species.rawValue], ov.isFinite, ov > 0.0 {
            return ov
        }
        if let custom = settings.customGases.first(where: { $0.id == species.rawValue }),
           custom.molarMass.isFinite, custom.molarMass > 0.0 {
            return custom.molarMass
        }
        return species.molarMass
    }

    private func sphereOverpressure(body: SolverV3Balloon) -> Double {
        let a = max(body.lastArea, body.restNetArea)
        let r = sqrt(a / Double.pi)
        let lam = sqrt(a / max(body.restNetArea, 1e-8))
        let t = body.material.tensionAndSlope(lambda: lam, tensionScale: body.effectiveTensionScale()).tension
        return 2.0 * t / max(r, 1e-4)
    }

    private func prepareBodyForcesAndAnchors(
        dt: Double,
        gravity: Double,
        ambientDensity: Double,
        obstacles: ObstacleSnapshot
    ) {
        let ambP = max(1000.0, environment.pressure.value)
        let softVal = environment.softness.value

        for idx in entries.indices {
            let b = entries[idx].body
            b.softness = softVal
            b.neckSoftness = entries[idx].effectiveNeckSoftness
            // Gravity is accounted for explicitly alongside Archimedes buoyancy below.
            b.gravityAccel = 0.0
            for i in 0..<b.vertexCount { b.externalForces[i] = .zero }

            // Compute 3D Archimedes buoyancy + latex/gas weight (+ hydrostatic water pressure when liquid)
            let geo = b.buildSnapshotGeometry()
            let v3D = geo.volume3D
            let mLatex = PhysicsConstants.latexMass * (entries[idx].effectiveLinearScale * entries[idx].effectiveLinearScale)
            let mBuoyant = ambientDensity * v3D
            if entries[idx].species.isLiquid && b.waterArea > 1e-9 {
                let shellNetY = (mBuoyant - mLatex) * gravity
                let baseSum = max(b.baseMasses.reduce(0.0, +), 1e-9)
                for i in 0..<b.vertexCount {
                    b.externalForces[i].y += shellNetY * (b.baseMasses[i] / baseSum)
                }
                b.updateHydrostaticsAndMasses(dt: dt, gravity: gravity)
            } else {
                if b.waterArea > 0.0 {
                    b.waterArea = 0.0
                    b.updateHydrostaticsAndMasses(dt: dt, gravity: gravity)
                }
                let mGas = entries[idx].species.isLiquid
                    ? 0.0
                    : b.totalMoles * effectiveMolarMass(of: entries[idx].species)
                // Base masses already represent realistic effective inertial mass (~24 g * scale^2),
                // so apply net Archimedes buoyancy vs total latex + gas weight directly.
                let mSum = max(b.masses.reduce(0.0, +), 1e-9)
                let netForceY = (mBuoyant - (mLatex + mGas)) * gravity
                for i in 0..<b.vertexCount {
                    b.externalForces[i].y += netForceY * (b.masses[i] / mSum)
                }
            }

            // Open-nozzle jet thrust (pushes away from nozzle outward lip axis)
            if !b.isTied && b.totalMoles > emptyMoles(for: b, sizeScale: entries[idx].effectiveLinearScale) + 1e-6 {
                let pOver = max(0.0, sphereOverpressure(body: b))
                let thrust = 0.00018 * pOver
                let ax = SIMD2<Double>(Double(geo.nozzle.axis.x), Double(geo.nozzle.axis.y))
                let fJet = -thrust * ax
                let wPer = 1.0 / Double(b.vertexCount)
                for i in 0..<b.vertexCount {
                    b.externalForces[i] += fJet * wPer
                }
            }

            // Wide-area lateral display attraction when outside display rects
            if settings.boundaryMode == .wideArea && !obstacles.displays.isEmpty {
                let bb = boundingRect(of: b.positions)
                if let latOff = Self.lateralAttractionOffset(for: bb, displays: obstacles.displays) {
                    let fLat = (latOff.clamped(to: -1.0...1.0)) * 0.25
                    let wPer = 1.0 / Double(b.vertexCount)
                    for i in 0..<b.vertexCount { b.externalForces[i].x += fLat * wPer }
                }
            }

            // Update grabbed (soft critically-damped spring) or pinned multi-vertex anchor target
            if let g = activeGrab, g.id == entries[idx].id {
                b.grabSpringActive = true
                b.grabSpringTarget = g.target
                b.grabSpringWeights = g.weights
                b.anchorTarget = nil
                b.anchorStiffness = 0.0
            } else if entries[idx].isPinned, let pt = entries[idx].pinTarget {
                b.grabSpringActive = false
                b.grabSpringTarget = nil
                b.anchorWeights = entries[idx].pinWeights
                b.anchorTarget = pt
                b.anchorStiffness = 2400.0
            } else {
                b.grabSpringActive = false
                b.grabSpringTarget = nil
                b.anchorTarget = nil
                b.anchorStiffness = 0.0
            }
        }

        // Apply active cursor-localized surface force (balanced zero net force & zero net torque)
        if var sf = activeSurfaceForce, let idx = entryIndexByID[sf.id] {
            sf.elapsed += dt
            activeSurfaceForce = sf
            applyBalancedSurfaceForce(state: sf, entryIndex: idx, dt: dt)
        }

        // Apply active rubber-band forces
        let kBand = max(0.0, settings.rubberBandStiffness)
        for cIdx in connections.indices {
            guard connections[cIdx].isActive,
                  let idxA = entryIndexByID[connections[cIdx].balloonA] else { continue }
            let bA = entries[idxA].body
            let kA = knotPair(of: bA)
            let pA = knotMidpoint(of: bA)

            if connections[cIdx].kind == .rubberBandBalloon,
               let idB = connections[cIdx].balloonB,
               let idxB = entryIndexByID[idB] {
                let bB = entries[idxB].body
                let kB = knotPair(of: bB)
                let pB = knotMidpoint(of: bB)
                let diff = pB - pA
                let dist = simd_length(diff)
                if dist > connections[cIdx].restLength && dist > 1e-8 {
                    let u = diff / dist
                    let ext = dist - connections[cIdx].restLength
                    let vA = 0.5 * (bA.velocities[kA.0] + bA.velocities[kA.1])
                    let vB = 0.5 * (bB.velocities[kB.0] + bB.velocities[kB.1])
                    let vRel = simd_dot(vB - vA, u)
                    let mag = max(0.0, kBand * ext + 0.06 * vRel)
                    let f = mag * u
                    bA.externalForces[kA.0] += 0.5 * f
                    bA.externalForces[kA.1] += 0.5 * f
                    bB.externalForces[kB.0] -= 0.5 * f
                    bB.externalForces[kB.1] -= 0.5 * f
                }
            } else if connections[cIdx].kind == .rubberBandWindow,
                      let pB = resolvedWindowPoint(conn: connections[cIdx], obstacles: obstacles) {
                connections[cIdx].lastWindowWorldPoint = pB
                let diff = pB - pA
                let dist = simd_length(diff)
                if dist > connections[cIdx].restLength && dist > 1e-8 {
                    let u = diff / dist
                    let ext = dist - connections[cIdx].restLength
                    let vA = 0.5 * (bA.velocities[kA.0] + bA.velocities[kA.1])
                    let mag = max(0.0, kBand * ext - 0.06 * simd_dot(vA, u))
                    let f = mag * u
                    bA.externalForces[kA.0] += 0.5 * f
                    bA.externalForces[kA.1] += 0.5 * f
                }
            }
        }

        // Apply permanent shared-nozzle stiff coupling
        for grp in sharedNozzleGroups {
            let idxs = grp.members.compactMap { entryIndexByID[$0] }
            guard idxs.count >= 2 else { continue }
            var meanP = SIMD2<Double>.zero
            for i in idxs { meanP += knotMidpoint(of: entries[i].body) }
            meanP /= Double(idxs.count)
            for i in idxs {
                let b = entries[i].body
                let kp = knotPair(of: b)
                let pos = knotMidpoint(of: b)
                let vel = 0.5 * (b.velocities[kp.0] + b.velocities[kp.1])
                let f = 60.0 * (meanP - pos) - 1.2 * vel
                b.externalForces[kp.0] += 0.5 * f
                b.externalForces[kp.1] += 0.5 * f
            }
        }

        _ = ambP
    }

    private func applyBalancedSurfaceForce(state sf: ActiveSurfaceForceState, entryIndex idx: Int, dt: Double) {
        let b = entries[idx].body
        let n = b.vertexCount
        let oc = b.loops.first?.count ?? n
        guard oc >= 6, sf.centerVertex < oc else { return }

        // Damp rigid-body translation & spin during surface pressing so only local indentation deforms
        let cent = b.areaCentroid()
        dampRigidBodyVelocity(body: b, around: cent, dt: dt)

        let ramp = settings.surfaceForceRampSeconds > 1e-6
            ? min(1.0, sf.elapsed / settings.surfaceForceRampSeconds)
            : 1.0
        let baseMag = settings.surfaceForceNewtons.clamped(to: 0...50)
            * (sf.boosted ? settings.surfaceForceBoostMultiplier : 1.0)
            * ramp
        guard baseMag > 1e-6 else { return }

        let pCenter = b.positions[sf.centerVertex]
        let curDist = simd_length(pCenter - cent)
        let maxDepth = settings.surfaceForceMaxDepthFraction * max(sf.initialDistanceFromCentroid, 0.03)
        let dispFromRest = abs(curDist - sf.initialDistanceFromCentroid)
        let depthAttn = max(0.0, 1.0 - (dispFromRest / max(maxDepth, 0.005)) * (dispFromRest / max(maxDepth, 0.005)))

        let dir: SIMD2<Double>
        switch settings.surfaceGestureStyle {
        case .cursorPull:
            let d = sf.targetPoint - pCenter
            let len = simd_length(d)
            guard len > 1e-6 else { return }
            dir = d / len
        case .normalPress:
            let prev = b.edgePrev[sf.centerVertex]
            let next = b.edgeNext[sf.centerVertex]
            let tangent = b.positions[next] - b.positions[prev]
            let outward = SIMD2<Double>(tangent.y, -tangent.x)
            let len = max(simd_length(outward), 1e-9)
            let uOut = outward / len
            dir = sf.mode == .press ? -uOut : uOut
        }

        // Arc-length Gaussian kernel with smooth knot exclusion (0.048..0.082 m from knot midpoint)
        let knotPos = knotMidpoint(of: b)
        let sigma = max(0.012, 0.5 * settings.surfaceForcePatchWidth)
        var fRaw = [SIMD2<Double>](repeating: .zero, count: oc)
        var wSum = 0.0
        var weights = [Double](repeating: 0.0, count: oc)

        for i in 0..<oc {
            let dPatch = simd_length(b.positions[i] - pCenter)
            var w = exp(-0.5 * (dPatch * dPatch) / (sigma * sigma))
            let dKnot = simd_length(b.positions[i] - knotPos)
            if dKnot <= 0.048 {
                w = 0.0
            } else if dKnot < 0.082 {
                let u = (dKnot - 0.048) / 0.034
                w *= u * u * (3.0 - 2.0 * u)
            }
            weights[i] = w
            wSum += w
        }
        guard wSum > 1e-9 else { return }
        let fTotal = baseMag * b.gas.depthEff * 1.25 * depthAttn * dir
        for i in 0..<oc {
            fRaw[i] = fTotal * (weights[i] / wSum)
        }

        // Project out mass-weighted net force & torque around mass-weighted COM cMass (`sum(m_i * r_i) == 0`),
        // guaranteeing exact zero net force AND zero net torque without knot-weight drift.
        var netF = SIMD2<Double>.zero
        var mOcSum = 0.0
        var cMass = SIMD2<Double>.zero
        for i in 0..<oc {
            netF += fRaw[i]
            mOcSum += b.masses[i]
            cMass += b.masses[i] * b.positions[i]
        }
        guard mOcSum > 1e-12 else { return }
        cMass /= mOcSum
        for i in 0..<oc { fRaw[i] -= netF * (b.masses[i] / mOcSum) }

        var corrTorque = 0.0
        var inertiaSum = 0.0
        for i in 0..<oc {
            let r = b.positions[i] - cMass
            corrTorque += r.x * fRaw[i].y - r.y * fRaw[i].x
            inertiaSum += b.masses[i] * (r.x * r.x + r.y * r.y)
        }
        if inertiaSum > 1e-12 {
            let alpha = corrTorque / inertiaSum
            for i in 0..<oc {
                let r = b.positions[i] - cMass
                fRaw[i] -= b.masses[i] * SIMD2<Double>(-alpha * r.y, alpha * r.x)
            }
        }
        for i in 0..<oc { b.externalForces[i] += fRaw[i] }
    }

    private func dampRigidBodyVelocity(body b: SolverV3Balloon, around center: SIMD2<Double>, dt: Double) {
        guard dt > 0.0, settings.surfaceForceBodyDamping > 0.0 else { return }
        let n = b.vertexCount
        let damp = exp(-settings.surfaceForceBodyDamping * dt)
        var mAll = 0.0
        var vCom = SIMD2<Double>.zero
        for i in 0..<n {
            mAll += b.masses[i]
            vCom += b.masses[i] * b.velocities[i]
        }
        guard mAll > 1e-12 else { return }
        vCom /= mAll
        var lZ = 0.0
        var iZ = 0.0
        for i in 0..<n {
            let r = b.positions[i] - center
            let dv = b.velocities[i] - vCom
            lZ += b.masses[i] * (r.x * dv.y - r.y * dv.x)
            iZ += b.masses[i] * (r.x * r.x + r.y * r.y)
        }
        let omega = iZ > 1e-12 ? lZ / iZ : 0.0
        let factor = 1.0 - damp
        for i in 0..<n {
            let r = b.positions[i] - center
            let vRigid = vCom + SIMD2<Double>(-omega * r.y, omega * r.x)
            b.velocities[i] -= factor * vRigid
        }
    }

    // MARK: - Walls, Layer Stepping & Rigid Mode

    private func buildDisplayBoundaryWalls(obstacles: ObstacleSnapshot) -> [WallObstacleV3] {
        guard !obstacles.displays.isEmpty else { return [] }
        switch settings.boundaryMode {
        case .hard, .soft, .selectedDisplays:
            guard let b = obstacles.allowedBounds else { return [] }
            return [
                WallObstacleV3.leftWall(x: b.minX),
                WallObstacleV3.rightWall(x: b.maxX),
                WallObstacleV3.floor(y: b.minY),
                WallObstacleV3.ceiling(y: b.maxY),
            ]
        case .connected:
            if obstacles.displays.count == 1, let r = obstacles.displays.first?.frame {
                return [
                    WallObstacleV3.leftWall(x: r.minX),
                    WallObstacleV3.rightWall(x: r.maxX),
                    WallObstacleV3.floor(y: r.minY),
                    WallObstacleV3.ceiling(y: r.maxY),
                ]
            }
            return [.displayUnion(rects: obstacles.displays.map(\.frame))]
        case .wideArea:
            guard let b = obstacles.allowedBounds else { return [] }
            return [
                WallObstacleV3.floor(y: b.minY),
                WallObstacleV3.ceiling(y: b.maxY),
            ]
        }
    }

    private func updateIdleSleepAndStepLayers(
        dt: Double,
        wallsByLayer: [BalloonLayer: [WallObstacleV3]],
        baseWalls: [WallObstacleV3],
        obstacles: ObstacleSnapshot,
        curSoftness: Double,
        maxNewton: Int
    ) {
        let sleepOpts = settings.effectiveBalloonSleepOptions
        let movingWindowExists = obstacles.windows.contains { abs($0.velocity.x) + abs($0.velocity.y) > 1e-4 }

        // Evaluate wake/sleep state
        for idx in entries.indices {
            let b = entries[idx].body
            let isDeformed = b.lastMaxShapeDeviation > 0.055
            let isInteracting = (activeGrab?.id == entries[idx].id)
                || (activeSurfaceForce?.id == entries[idx].id)
                || (activeInflateHold?.id == entries[idx].id)
                || entries[idx].autoInflating
                || !entries[idx].puffs.isEmpty
                || !b.isTied
                || movingWindowExists
                || windowRecentlyMovedRemaining > 0.0
                || isDeformed
                || !environment.softness.isFinished
                || !environment.gravity.isFinished

            if !sleepOpts.enabled || isInteracting {
                entries[idx].isAsleep = false
                entries[idx].stillSeconds = 0.0
            }

            if sleepOpts.enabled && !isInteracting {
                var maxV2 = 0.0
                var sumV2 = 0.0
                var vCom = SIMD2<Double>.zero
                var mSum = 0.0
                let vc = b.velocities.count
                for i in 0..<vc {
                    let v = b.velocities[i]
                    let v2 = v.x * v.x + v.y * v.y
                    if v2 > maxV2 { maxV2 = v2 }
                    sumV2 += v2
                    let mi = b.masses[i]
                    vCom += mi * v
                    mSum += mi
                }
                let rmsV = sqrt(sumV2 / Double(max(1, vc)))
                let comSpeed = mSum > 1e-12 ? simd_length(vCom / mSum) : 0.0
                if rmsV < 0.010 && comSpeed < 0.008 && sqrt(maxV2) < 0.032 {
                    entries[idx].stillSeconds += dt
                    if entries[idx].stillSeconds >= max(0.2, sleepOpts.stillSeconds) {
                        entries[idx].isAsleep = true
                    }
                } else {
                    entries[idx].stillSeconds = 0.0
                    entries[idx].isAsleep = false
                }
            }
        }

        // Neighbor-proximity wake: if an awake balloon approaches a sleeping peer on the same layer, wake it
        if sleepOpts.enabled && entries.count >= 2 {
            var aabbs = [BoardRect](repeating: BoardRect(x: 0, y: 0, width: 0, height: 0), count: entries.count)
            var hasAwake = false
            var hasAsleep = false
            for idx in entries.indices {
                aabbs[idx] = boundingRect(of: entries[idx].body.positions)
                if entries[idx].isAsleep { hasAsleep = true } else { hasAwake = true }
            }
            if hasAwake && hasAsleep {
                let pad = 0.02
                var wokeAny = true
                while wokeAny {
                    wokeAny = false
                    for i in entries.indices where entries[i].isAsleep {
                        let a = aabbs[i]
                        for j in entries.indices where !entries[j].isAsleep && entries[j].layer == entries[i].layer {
                            let bRect = aabbs[j]
                            if a.minX - pad <= bRect.maxX && a.maxX + pad >= bRect.minX &&
                               a.minY - pad <= bRect.maxY && a.maxY + pad >= bRect.minY {
                                entries[i].isAsleep = false
                                entries[i].stillSeconds = 0.0
                                wokeAny = true
                                break
                            }
                        }
                    }
                }
            }
        }

        // Rigid-shape integration when softness <= 0
        if curSoftness <= 0.0 {
            for idx in entries.indices where !entries[idx].isAsleep {
                stepRigidEntry(idx: idx, dt: dt, walls: wallsByLayer[entries[idx].layer] ?? [])
            }
            return
        }

        // Step active balloons grouped by BalloonLayer
        for layer in BalloonLayer.allCases {
            var layerEntries: [Int] = []
            for idx in entries.indices where entries[idx].layer == layer && !entries[idx].isAsleep {
                layerEntries.append(idx)
            }
            guard !layerEntries.isEmpty else { continue }

            // In soft-boundary mode, a dragged balloon omits display edge walls
            let isSoftDragHere = settings.boundaryMode == .soft && activeGrab?.isDrag == true &&
                layerEntries.contains(where: { entries[$0].id == activeGrab?.id })

            if isSoftDragHere && layerEntries.count > 1, let dragID = activeGrab?.id {
                let normalLayerWalls = wallsByLayer[layer] ?? []
                let windowOnlyWalls = obstacles.windows.compactMap { win -> WallObstacleV3? in
                    (win.blocksAllBalloonLayers || win.layer == layer) ? .roundedRect(sdf: win.sdf) : nil
                }
                let others = layerEntries.filter { entries[$0].id != dragID }.map { entries[$0].body }
                if !others.isEmpty {
                    let world = layerWorlds[layer]!
                    world.balloons = others
                    world.step(dt: dt, walls: normalLayerWalls, maxNewton: maxNewton)
                }
                if let dragIdx = layerEntries.first(where: { entries[$0].id == dragID }) {
                    let world = SolverV3World(balloons: [entries[dragIdx].body])
                    world.step(dt: dt, walls: windowOnlyWalls, maxNewton: maxNewton)
                }
            } else {
                let walls: [WallObstacleV3]
                if isSoftDragHere {
                    walls = obstacles.windows.compactMap { win -> WallObstacleV3? in
                        (win.blocksAllBalloonLayers || win.layer == layer) ? .roundedRect(sdf: win.sdf) : nil
                    }
                } else {
                    walls = wallsByLayer[layer] ?? baseWalls
                }
                let world = layerWorlds[layer]!
                world.balloons = layerEntries.map { entries[$0].body }
                world.step(dt: dt, walls: walls, maxNewton: maxNewton)
            }
        }
    }

    private func stepRigidEntry(idx: Int, dt: Double, walls: [WallObstacleV3]) {
        let b = entries[idx].body
        let totalM = max(b.masses.reduce(0.0, +), 1e-6)
        var fNet = SIMD2<Double>.zero
        for f in b.externalForces { fNet += f }
        if b.grabSpringActive, let tgt = b.grabSpringTarget, b.grabSpringWeights.count == b.vertexCount {
            var pA = SIMD2<Double>.zero
            for i in 0..<b.vertexCount { pA += b.grabSpringWeights[i] * b.positions[i] }
            let k = 24.0 * 24.0 * totalM
            let c = 2.0 * 0.92 * 24.0 * totalM
            fNet += k * (tgt - pA) - c * (b.velocities.first ?? .zero)
        } else if let tgt = b.anchorTarget, b.anchorStiffness > 0.0, b.anchorWeights.count == b.vertexCount {
            var pA = SIMD2<Double>.zero
            for i in 0..<b.vertexCount { pA += b.anchorWeights[i] * b.positions[i] }
            fNet += b.anchorStiffness * (tgt - pA) - 45.0 * (b.velocities.first ?? .zero)
        }
        var vRigid = b.velocities.first ?? .zero
        vRigid = (vRigid + (fNet / totalM) * dt) * exp(-b.airDrag * dt)
        var disp = vRigid * dt
        b.translate(by: disp)

        // Exact rigid collision projection against walls & Dock/layer windows (preserves shape identically)
        for wall in walls {
            var minDist = 0.0
            var pushNormal = SIMD2<Double>.zero
            for p in b.positions {
                let (d, n) = wall.evaluate(p)
                if d < minDist {
                    minDist = d
                    pushNormal = n
                }
            }
            if minDist < 0.0 {
                let corr = (-minDist + 2e-5) * pushNormal
                b.translate(by: corr)
                disp += corr
                let vn = simd_dot(vRigid, pushNormal)
                if vn < 0.0 { vRigid -= 1.2 * vn * pushNormal }
            }
        }
        for i in 0..<b.vertexCount { b.velocities[i] = vRigid }
        _ = disp
    }

    // MARK: - Post-Step Contacts & Retreat / Return State Machine

    private func postStepContactsAndRetreat(dt: Double, obstacles: ObstacleSnapshot, wallsByLayer: [BalloonLayer: [WallObstacleV3]]) {
        let normalWindows = obstacles.windows.filter { $0.layer == .normal && !$0.blocksAllBalloonLayers }

        for idx in entries.indices {
            let b = entries[idx].body
            if entries[idx].normalLayerEntryRemaining > 0.0 {
                entries[idx].normalLayerEntryRemaining = max(0.0, entries[idx].normalLayerEntryRemaining - dt)
            }
            entries[idx].retreat.tickSpeedLimit(dt)

            // Record contact normals against walls and windows
            var cNormals: [ContactNormalSnapshot] = []
            let thresh = b.wallDHat * 2.5
            let layerWindows = obstacles.windows.filter { $0.blocksAllBalloonLayers || $0.layer == entries[idx].layer }
            var winPairs: [(winID: Int, normals: [SIMD2<Double>])] = []
            for win in layerWindows {
                let sdf = win.sdf
                var wNorms: [SIMD2<Double>] = []
                for i in 0..<b.vertexCount {
                    let p = b.positions[i]
                    let res = sdf.evaluate(Vector2(x: p.x, y: p.y))
                    if res.distance < thresh {
                        let n = SIMD2<Float>(Float(res.normal.x), Float(res.normal.y))
                        cNormals.append(ContactNormalSnapshot(vertex: i, normal: n, windowID: win.id))
                        wNorms.append(SIMD2<Double>(res.normal.x, res.normal.y))
                    }
                }
                if !wNorms.isEmpty { winPairs.append((win.id, wNorms)) }
            }
            entries[idx].lastContactNormals = cNormals

            // Frame displacement speed clamp during transition cooldown windows
            if activeSurfaceForce?.id == entries[idx].id {
                dampRigidBodyVelocity(body: b, around: b.areaCentroid(), dt: dt)
            }
            if entries[idx].retreat.speedLimitRemaining > 0.0 || entries[idx].normalLayerEntryRemaining > 0.0 {
                let cap = min(settings.retreatMaxSpeed, settings.maxFrameDisplacement / max(dt, 1e-4))
                for i in 0..<b.vertexCount {
                    let s = simd_length(b.velocities[i])
                    if s > cap { b.velocities[i] *= (cap / s) }
                }
            }

            // Retreat & return state machine
            guard !entries[idx].retreatDisabled,
                  !entries[idx].layerIsExplicit,
                  !entries[idx].isPinned,
                  activeGrab?.id != entries[idx].id else { continue }

            let bbox = boundingRect(of: b.positions)
            let areaDeficit = max(0.0, 1.0 - max(b.lastArea, 0.0) / max(b.restNetArea * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd, 1e-8))
            let cov = coverageRatio(box: bbox, windows: normalWindows)

            if entries[idx].layer == .normal {
                var triggersRetreat = false
                var isCovered = false
                var isCrushed = false
                var blockers = Set<Int>()

                if cov >= settings.retreatCoverageThreshold {
                    triggersRetreat = true
                    isCovered = true
                    for w in normalWindows where w.frame.intersects(bbox) { blockers.insert(w.id) }
                } else if settings.areaDeficitThreshold.isFinite && areaDeficit >= settings.areaDeficitThreshold {
                    let hasHoldingWindow = coverageRatio(box: bbox.expanded(by: RetreatStateMachine.safetyMargin), windows: normalWindows) > 0.0
                    if hasHoldingWindow {
                        triggersRetreat = true
                        isCrushed = true
                        for w in normalWindows where w.frame.intersects(bbox) { blockers.insert(w.id) }
                    }
                } else if settings.squeezeThreshold.isFinite {
                    let (squeezeQ, qBlockers) = oppositeNormalSqueeze(body: b, layerWalls: wallsByLayer[.normal] ?? [], winPairs: winPairs)
                    if squeezeQ >= settings.squeezeThreshold && !qBlockers.isEmpty {
                        entries[idx].squeezeHoldSeconds += dt
                        entries[idx].squeezeHoldBlockers.formUnion(qBlockers)
                        if entries[idx].squeezeHoldSeconds >= RetreatStateMachine.retreatDelay {
                            triggersRetreat = true
                            blockers = entries[idx].squeezeHoldBlockers
                        }
                    } else {
                        entries[idx].squeezeHoldSeconds = max(0.0, entries[idx].squeezeHoldSeconds - dt * 2.0)
                        if entries[idx].squeezeHoldSeconds == 0.0 { entries[idx].squeezeHoldBlockers.removeAll() }
                    }
                }

                if triggersRetreat && settings.retreatEnabled {
                    let behind = rng.nextUnitDouble() < settings.behindRetreatChance
                    entries[idx].layer = behind ? .behind : .front
                    entries[idx].retreat.forceRetreat(
                        blockers: blockers,
                        crowded: false,
                        covered: isCovered,
                        crushed: isCrushed,
                        speedLimitSeconds: 0.35
                    )
                    entries[idx].squeezeHoldSeconds = 0.0
                    entries[idx].squeezeHoldBlockers.removeAll()
                    wakeBalloon(at: idx)
                }
            } else if entries[idx].retreat.isRetreated {
                entries[idx].retreat.tickRetreated(dt)
                let allWinOverlap = coverageRatio(box: bbox.expanded(by: RetreatStateMachine.safetyMargin), windows: normalWindows)
                let c = b.areaCentroid()
                let centroidInsideAnyWindow = normalWindows.contains { $0.frame.contains(Vector2(x: c.x, y: c.y)) }
                var returned = false
                if allWinOverlap <= 0.25 && !centroidInsideAnyWindow {
                    if entries[idx].retreat.isCovered {
                        returned = entries[idx].retreat.observeCoverageRelease(
                            coverage: cov,
                            threshold: settings.retreatCoverageThreshold,
                            hysteresis: settings.retreatCoverageHysteresis
                        )
                    } else if entries[idx].retreat.isCrushed {
                        returned = entries[idx].retreat.observeCrushRelease(windows: normalWindows, boundingBox: bbox, maxOverlap: 0.25)
                    } else if entries[idx].retreat.isSpawnedBehind {
                        returned = entries[idx].retreat.observeSpawnBehindRelease(windows: normalWindows, boundingBox: bbox, maxOverlap: 0.25)
                    } else if entries[idx].retreat.isManualOnce {
                        returned = entries[idx].retreat.observeManualMoveRelease(windows: normalWindows, boundingBox: bbox, maxOverlap: 0.25)
                    } else {
                        returned = entries[idx].retreat.observeRetreated(windows: normalWindows, boundingBox: bbox)
                    }
                }
                if returned {
                    entries[idx].layer = .normal
                    entries[idx].normalLayerEntryRemaining = 0.35
                    entries[idx].retreat.beginSpeedLimit(seconds: 0.35)
                    wakeBalloon(at: idx)
                }
            }
        }
    }

    private func restoreGrabPromotedLayer(_ id: BalloonID, obstacles: ObstacleSnapshot) {
        guard let original = layerBeforeGrabPromotion.removeValue(forKey: id) else { return }
        guard let idx = entryIndexByID[id], !entries[idx].isPinned, entries[idx].layer == .front else { return }
        if entries[idx].layerIsExplicit {
            entries[idx].layer = original
            return
        }
        if entries[idx].retreat.isRetreated {
            let normalWindows = obstacles.windows.filter { $0.layer == .normal && !$0.blocksAllBalloonLayers }
            let bbox = boundingRect(of: entries[idx].body.positions)
            let allWinOverlap = coverageRatio(box: bbox.expanded(by: RetreatStateMachine.safetyMargin), windows: normalWindows)
            let c = entries[idx].body.areaCentroid()
            let centroidInside = normalWindows.contains { $0.frame.contains(Vector2(x: c.x, y: c.y)) }
            if allWinOverlap <= 0.25 && !centroidInside {
                entries[idx].retreat.reset()
                entries[idx].layer = .normal
                entries[idx].normalLayerEntryRemaining = 0.35
                entries[idx].retreat.beginSpeedLimit(seconds: 0.35)
            } else {
                entries[idx].layer = original
            }
            wakeBalloon(at: idx)
        }
    }

    private func oppositeNormalSqueeze(
        body: SolverV3Balloon,
        layerWalls: [WallObstacleV3],
        winPairs: [(winID: Int, normals: [SIMD2<Double>])]
    ) -> (Double, Set<Int>) {
        guard winPairs.count >= 1 else { return (0.0, []) }
        var allNorms: [(n: SIMD2<Double>, winID: Int?)] = []
        for wp in winPairs {
            var avg = SIMD2<Double>.zero
            for n in wp.normals { avg += n }
            let l = simd_length(avg)
            if l > 1e-6 { allNorms.append((avg / l, wp.winID)) }
        }
        for wall in layerWalls {
            if case .halfPlane(let wn, _) = wall {
                for p in body.positions {
                    if wall.evaluate(p).distance < body.wallDHat * 2.5 {
                        allNorms.append((wn, nil))
                        break
                    }
                }
            }
        }
        var bestQ = 0.0
        var blockers = Set<Int>()
        for i in 0..<allNorms.count {
            for j in (i + 1)..<allNorms.count {
                if simd_dot(allNorms[i].n, allNorms[j].n) < -0.55 && (allNorms[i].winID != nil || allNorms[j].winID != nil) {
                    let dir = allNorms[i].n
                    let curSpan = projectionSpan(points: body.positions, along: dir)
                    let restSpan = projectionSpan(points: body.restPositions, along: dir)
                    let scale = max(1.0, sqrt(max(body.lastArea, body.restNetArea) / max(body.restNetArea, 1e-8)))
                    let q = 1.0 - curSpan / max(restSpan * scale, 1e-6)
                    if q > bestQ { bestQ = q }
                    if let wid = allNorms[i].winID { blockers.insert(wid) }
                    if let wid = allNorms[j].winID { blockers.insert(wid) }
                }
            }
        }
        return (bestQ, blockers)
    }

    private func projectionSpan(points: [SIMD2<Double>], along dir: SIMD2<Double>) -> Double {
        var lo = Double.infinity, hi = -Double.infinity
        for p in points {
            let d = simd_dot(p, dir)
            lo = min(lo, d); hi = max(hi, d)
        }
        return max(0.0, hi - lo)
    }

    // MARK: - Window Lifecycle & Helpers

    private func syncWindowConnections(obstacles: ObstacleSnapshot) {
        let presentIDs = Set(obstacles.windows.map(\.id))
        let disconnectIDs = Set(ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: presentIDs,
            events: obstacles.windowLifecycleEvents,
            removedWindowIDs: obstacles.removedWindowIDs
        ))
        if !disconnectIDs.isEmpty {
            connections.removeAll { c in
                c.kind == .rubberBandWindow && c.windowID.map(disconnectIDs.contains) == true
            }
        }
        for i in connections.indices where connections[i].kind == .rubberBandWindow {
            if let wid = connections[i].windowID {
                connections[i].isActive = presentIDs.contains(wid)
                if let p = resolvedWindowPoint(conn: connections[i], obstacles: obstacles) {
                    connections[i].lastWindowWorldPoint = p
                }
            }
        }
    }

    private func resolvedWindowPoint(conn: RuntimeConnection, obstacles: ObstacleSnapshot) -> SIMD2<Double>? {
        guard let wid = conn.windowID,
              let win = obstacles.windows.first(where: { $0.id == wid }) else { return nil }
        if let anchor = conn.windowEdgeAnchor, let pt = anchor.point(in: win.frame) {
            return SIMD2<Double>(pt.x, pt.y)
        }
        if let lp = conn.windowLocalPoint {
            return SIMD2<Double>(win.frame.minX + lp.x, win.frame.minY + lp.y)
        }
        return SIMD2<Double>(win.frame.center.x, win.frame.center.y)
    }

    private func wakeBalloon(at index: Int) {
        entries[index].isAsleep = false
        entries[index].stillSeconds = 0.0
    }

    private func restoreAnchor(for idx: Int) {
        if entries[idx].isPinned, let pt = entries[idx].pinTarget {
            entries[idx].body.anchorWeights = entries[idx].pinWeights
            entries[idx].body.anchorTarget = pt
            entries[idx].body.anchorStiffness = 2400.0
        } else {
            entries[idx].body.anchorTarget = nil
            entries[idx].body.anchorStiffness = 0.0
        }
    }

    private func syncActiveParameters(curSoftness: Double) {
        for idx in entries.indices {
            entries[idx].body.softness = curSoftness
            entries[idx].body.neckSoftness = entries[idx].effectiveNeckSoftness
            entries[idx].body.setLinearSizeScale(entries[idx].effectiveLinearScale)
        }
    }

    private func buildGaussianOuterWeights(body: SolverV3Balloon, worldPoint: SIMD2<Double>) -> [Double] {
        let n = body.vertexCount
        let oc = body.loops.first?.count ?? n
        let area = max(body.lastArea, body.restNetArea)
        let rEq = max(sqrt(area / Double.pi), 1e-3)
        let sigma = max((body.waterArea > 1e-9 ? 0.45 : 0.30) * rEq, 1e-3)
        var w = [Double](repeating: 0.0, count: n)
        var wSum = 0.0
        for i in 0..<oc {
            let d = simd_length(body.positions[i] - worldPoint)
            let v = exp(-0.5 * (d * d) / (sigma * sigma)) * body.dualRestLength[i]
            w[i] = v
            wSum += v
        }
        if wSum <= 1e-18 {
            for i in 0..<oc { w[i] = 1.0 / Double(max(1, oc)) }
        } else {
            for i in 0..<oc { w[i] /= wSum }
        }
        return w
    }

    private func nearestOuterBodyVertex(body: SolverV3Balloon, to pt: SIMD2<Double>) -> Int {
        let oc = body.loops.first?.count ?? body.vertexCount
        var best = min(3, max(0, oc - 1))
        var bestD = Double.infinity
        for i in 0..<oc {
            let d = simd_length_squared(body.positions[i] - pt)
            if d < bestD {
                bestD = d
                best = i
            }
        }
        return best
    }

    private func knotPair(of body: SolverV3Balloon) -> (Int, Int) {
        let n = body.vertexCount
        let oc = body.loops.first?.count ?? n
        let kA = body.nozzle.knot.first ?? max(0, oc - 2)
        let kB = body.nozzle.knot.last ?? min(n - 1, 1)
        return (min(kA, n - 1), min(kB, n - 1))
    }

    private func knotMidpoint(of body: SolverV3Balloon) -> SIMD2<Double> {
        let (a, b) = knotPair(of: body)
        return 0.5 * (body.positions[a] + body.positions[b])
    }

    private func boundingRect(of points: [SIMD2<Double>]) -> BoardRect {
        guard let first = points.first else { return BoardRect(x: 0, y: 0, width: 0, height: 0) }
        var loX = first.x, hiX = first.x, loY = first.y, hiY = first.y
        for p in points {
            loX = min(loX, p.x); hiX = max(hiX, p.x)
            loY = min(loY, p.y); hiY = max(hiY, p.y)
        }
        return BoardRect(x: loX, y: loY, width: max(0.0, hiX - loX), height: max(0.0, hiY - loY))
    }

    private func coverageRatio(box: BoardRect, windows: [WindowObstacle]) -> Double {
        let a = max(box.width * box.height, 1e-12)
        let covered = Self.rectUnionArea(windows.map(\.frame), clippedTo: box)
        return (covered / a).clamped(to: 0...1)
    }

    private static func lateralAttractionOffset(for body: BoardRect, displays: [DisplayRegion]) -> Double? {
        let center = body.center
        var closest: (offset: Double, screenWidth: Double)?
        for display in displays where center.y >= display.frame.minY && center.y <= display.frame.maxY {
            let offset = min(max(center.x, display.frame.minX), display.frame.maxX) - center.x
            if offset == 0.0 { return nil }
            if closest.map({ abs(offset) < abs($0.offset) }) ?? true {
                closest = (offset, display.frame.width)
            }
        }
        guard let closest else { return nil }
        let inset = min(body.width, closest.screenWidth) * 0.5
        return closest.offset + (closest.offset > 0.0 ? inset : -inset)
    }

    public static func rectUnionArea(_ rects: [BoardRect], clippedTo bounds: BoardRect) -> Double {
        var clipped: [BoardRect] = []
        clipped.reserveCapacity(rects.count)
        for r in rects {
            let x0 = max(r.minX, bounds.minX), x1 = min(r.maxX, bounds.maxX)
            let y0 = max(r.minY, bounds.minY), y1 = min(r.maxY, bounds.maxY)
            if x1 > x0 && y1 > y0 { clipped.append(BoardRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)) }
        }
        if clipped.isEmpty { return 0.0 }
        if clipped.count == 1 { return clipped[0].width * clipped[0].height }
        var xs: [Double] = []
        xs.reserveCapacity(clipped.count * 2)
        for r in clipped { xs.append(r.minX); xs.append(r.maxX) }
        xs.sort()
        var total = 0.0
        var spans: [(Double, Double)] = []
        for i in 0..<(xs.count - 1) {
            let xa = xs[i], xb = xs[i + 1]
            let w = xb - xa
            if w <= 0.0 { continue }
            let mid = 0.5 * (xa + xb)
            spans.removeAll(keepingCapacity: true)
            for r in clipped where r.minX <= mid && r.maxX >= mid { spans.append((r.minY, r.maxY)) }
            if spans.isEmpty { continue }
            spans.sort { $0.0 < $1.0 }
            var h = 0.0
            var lo = spans[0].0, hi = spans[0].1
            for s in spans.dropFirst() {
                if s.0 > hi { h += hi - lo; lo = s.0; hi = s.1 }
                else { hi = max(hi, s.1) }
            }
            h += hi - lo
            total += w * h
        }
        return total
    }
}
