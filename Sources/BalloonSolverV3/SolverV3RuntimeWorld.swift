import Foundation
import simd
import BalloonCore

/// Product runtime world backed cleanly by `SolverV3World` and `BalloonMeshAssetV2`.
/// Owns all `WorldCommand`s, `WorldSnapshot` publication, `ObstacleSnapshot` layer filtering
/// (including Dock `blocksAllBalloonLayers`), `RetreatStateMachine`, grabs/drags/pins,
/// cursor-localized surface forces, `notes` directional cursor fill, rubber bands + shared nozzles,
/// R23 custom material curves, gas molar-mass buoyancy, softness 0..100, and idle sleep.
public final class SolverV3RuntimeWorld: @unchecked Sendable {
    static let builtInShapeNames = [
        "round", "heart", "bunny", "notes", "rabbit-cookie", "donut", "treble",
    ]

    struct SmoothPuff {
        var remainingMoles: Double
        var remainingTime: Double
        var preferredNode: Int?
    }

    struct RuntimeBalloonEntry {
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
        /// Multi-gas composition moles by non-liquid species (coexists with `body.waterArea` liquid water).
        var gasMoles: [GasSpecies: Double] = [:]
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

    struct RuntimeConnection {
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
        var chain: V3RopeChain? = nil
    }

    struct ActiveConnectionDragState {
        var connectionID: Int
        var materialS: Double
        var target: SIMD2<Double>
    }

    struct ActivePressureDepthState {
        var id: BalloonID
        var worldPoint: SIMD2<Double>
        var normalizedDepth: Double
        var forceNewtons: Double
    }

    struct RuntimeSharedNozzleGroup {
        var members: [BalloonID]
    }

    struct ActiveGrabState {
        var id: BalloonID
        var isDrag: Bool
        var weights: [Double]
        var target: SIMD2<Double>
    }

    struct ActiveSurfaceForceState {
        var id: BalloonID
        var centerVertex: Int
        var initialDistanceFromCentroid: Double
        var initialCenterPos: SIMD2<Double>
        var targetPoint: SIMD2<Double>
        var mode: SurfaceForceMode
        var boosted: Bool
        var elapsed: Double
    }

    struct ActiveInflateHoldState {
        var id: BalloonID
        var deflate: Bool
        var cursor: Vector2?
    }

    public internal(set) var assetsV2: [String: BalloonMeshAssetV2] = [:]
    public internal(set) var settings: PhysicsSettings
    public internal(set) var lastObstacles: ObstacleSnapshot = .empty

    var entries: [RuntimeBalloonEntry] = []
    var entryIndexByID: [BalloonID: Int] = [:]
    var connections: [RuntimeConnection] = []
    var sharedNozzleGroups: [RuntimeSharedNozzleGroup] = []
    var layerWorlds: [BalloonLayer: SolverV3World] = [
        .behind: SolverV3World(),
        .normal: SolverV3World(),
        .front: SolverV3World(),
    ]

    var environment: EnvironmentTransition
    var currentMaterial: LatexMaterialV3
    var nextBalloonID: BalloonID = 1
    var nextConnectionID: Int = 1
    var nextGas: GasSpecies = .air
    var isPaused: Bool = false
    var isOverloaded: Bool = false
    var tick: Int = 0
    var simTime: Double = 0.0
    var appliedCommandRevision: UInt64 = 0
    var publicationCounter: UInt64 = 0
    var lastStepDuration: Double = 0.0
    var rng = RandomSource(seed: 0x5633_5254_4D45)

    var activeGrab: ActiveGrabState? = nil
    var layerBeforeGrabPromotion: [BalloonID: BalloonLayer] = [:]
    var activeSurfaceForce: ActiveSurfaceForceState? = nil
    var activeInflateHold: ActiveInflateHoldState? = nil
    var activeConnectionDrag: ActiveConnectionDragState? = nil
    var activePressureDepths: [BalloonID: ActivePressureDepthState] = [:]
    var birthBatchRemaining: Int = 0
    var previousWindowFrames: [Int: BoardRect] = [:]
    var windowRecentlyMovedRemaining: Double = 0.0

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

    func loadBuiltInAssetsV2(explicitDirectory: URL?) {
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

    func convertLegacyAsset(_ legacy: BalloonMeshAsset) -> BalloonMeshAssetV2 {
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

    func resolveAssetV2(for shape: BalloonShape) -> BalloonMeshAssetV2? {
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
            let maxNewton = 6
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
            // Only a dry single gas matching the fill coordinate can be inferred
            // from the legacy fields. A fully drained water balloon has no gas.
            if entry.gasMoles.count != 1 || b.waterArea > 0 || fill < 0.05
                || entry.gasMoles.first?.value != b.totalMoles {
                snap.contents = BalloonContents(gasMoles: entry.gasMoles, waterArea: b.waterArea,
                                                waterVolumeM3: b.waterVolumeM3, fillMoles: b.totalMoles)
            }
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
            for (gSp, gMol) in entry.gasMoles where gMol > 1e-9 && !speciesSet.contains(gSp) {
                speciesSet.append(gSp)
            }
            if b.waterArea > 1e-9 && !speciesSet.contains(.liquidWater) {
                speciesSet.append(.liquidWater)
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
            var pointMaterialPositions: [Double]?
            if let chain = conn.chain {
                (midPts, pointMaterialPositions) = chain.snapshotRoute(from: endA, to: endB)
            } else if conn.restLength > d + 0.002 {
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
                id: conn.id,
                pointMaterialPositions: pointMaterialPositions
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

}
