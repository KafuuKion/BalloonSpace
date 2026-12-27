import Foundation
import simd
import BalloonCore

extension SolverV3RuntimeWorld {
    // MARK: - Command Dispatch

    func applyCommand(_ cmd: WorldCommand, obstacles: ObstacleSnapshot) {
        switch cmd {
        case let .registerMesh(legacyAsset):
            let v2 = convertLegacyAsset(legacyAsset)
            assetsV2[v2.shape] = v2

        case let .addBalloon(shape, color, decor, count):
            let clampedCount = min(max(1, count), availableBirthSlots)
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

        case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating, layer, decor, layerIsExplicit, retreatDisabled, neckSoftnessOverride, neckSoftnessDefault, sizeScale, sizeMultiplier, contents):
            restoreSavedBalloon(
                shape: shape, color: color, position: position, fill: fill, species: species,
                tied: tied, autoInflating: autoInflating, layer: layer, decor: decor,
                layerIsExplicit: layerIsExplicit, retreatDisabled: retreatDisabled,
                neckSoftnessOverride: neckSoftnessOverride, neckSoftnessDefault: neckSoftnessDefault,
                sizeScale: sizeScale, sizeMultiplier: sizeMultiplier, contents: contents,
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
                let b = entries[idx].body
                if species.isLiquid {
                    guard !b.isPureWater else { break }
                    // Keep the equivalent fill driving the shape, but remove all actual gas.
                    let geometry = b.buildSnapshotGeometry()
                    b.waterArea = geometry.netArea
                    b.waterVolumeM3 = geometry.volume3D
                    entries[idx].gasMoles.removeAll()
                    b.isPureWater = true
                    entries[idx].species = .liquidWater
                    b.updateHydrostaticsAndMasses(dt: 0.0, gravity: environment.gravity.value)
                } else {
                    if b.waterArea > 0 || b.waterVolumeM3 != nil {
                        b.waterArea = 0.0
                        b.waterVolumeM3 = nil
                        b.isPureWater = false
                        b.updateHydrostaticsAndMasses(dt: 0.0, gravity: environment.gravity.value)
                    }
                    entries[idx].species = species
                    entries[idx].gasMoles = [species: max(b.totalMoles, 0.0)]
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
                if on && !entries[idx].autoInflating && settings.autoTieOnInflate && settings.autoInflateRate > 0 {
                    let body = entries[idx].body
                    let reference = body.referenceMoles()
                    let goal = settings.autoInflateToMax && settings.allowOverInflation ? reference.max : reference.standard
                    if body.totalMoles < goal - 1e-9 { body.isTied = true }
                }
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
                if let idx = entryIndexByID[g.id] {
                    entries[idx].body.grabForceMultiplier = 1.0
                    restoreAnchor(for: idx)
                }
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
            if let drag = activeConnectionDrag, !connections.contains(where: { $0.id == drag.connectionID }) {
                activeConnectionDrag = nil
            }

        case let .disconnectConnection(connID):
            connections.removeAll { $0.id == connID }
            if activeConnectionDrag?.connectionID == connID {
                activeConnectionDrag = nil
            }

        case let .reconnectConnectionToWindowEdge(connectionID, windowID, anchor):
            guard anchor.isValid,
                  let cIdx = connections.firstIndex(where: { $0.id == connectionID && $0.kind == .rubberBandWindow }),
                  let win = obstacles.windows.first(where: { $0.id == windowID }),
                  let pt = anchor.point(in: win.frame) else { break }
            connections[cIdx].windowID = windowID
            connections[cIdx].windowEdgeAnchor = anchor
            connections[cIdx].windowLocalPoint = nil
            let newPt = SIMD2<Double>(pt.x, pt.y)
            connections[cIdx].lastWindowWorldPoint = newPt
            connections[cIdx].isActive = true
            if let idxA = entryIndexByID[connections[cIdx].balloonA] {
                connections[cIdx].chain?.rebase(from: knotMidpoint(of: entries[idxA].body), to: newPt)
            }

        case let .connectionDragBegin(connectionID, materialS, worldPoint):
            guard let cIdx = connections.firstIndex(where: { $0.id == connectionID && $0.isActive }) else { break }
            activeConnectionDrag = ActiveConnectionDragState(
                connectionID: connectionID,
                materialS: min(max(materialS, 0.05), 0.95),
                target: SIMD2(worldPoint.x, worldPoint.y)
            )
            if let idxA = entryIndexByID[connections[cIdx].balloonA] { wakeBalloon(at: idxA) }
            if let bID = connections[cIdx].balloonB, let idxB = entryIndexByID[bID] { wakeBalloon(at: idxB) }

        case let .connectionDragMove(worldPoint):
            if activeConnectionDrag != nil {
                activeConnectionDrag?.target = SIMD2(worldPoint.x, worldPoint.y)
            }

        case .connectionDragEnd:
            activeConnectionDrag = nil

        case let .setPressureDepth(id, worldPoint, normalizedDepth, forceNewtons):
            guard let idx = entryIndexByID[id] else { break }
            if !normalizedDepth.isFinite || !forceNewtons.isFinite || abs(normalizedDepth) <= 1e-4 || forceNewtons <= 1e-4 {
                activePressureDepths.removeValue(forKey: id)
            } else {
                activePressureDepths[id] = ActivePressureDepthState(
                    id: id,
                    worldPoint: SIMD2(worldPoint.x, worldPoint.y),
                    normalizedDepth: min(max(normalizedDepth, -1.0), 1.0),
                    forceNewtons: min(max(forceNewtons, 0.0), 120.0)
                )
                wakeBalloon(at: idx)
            }

        case let .clearPressureDepth(id):
            activePressureDepths.removeValue(forKey: id)
            if let idx = entryIndexByID[id] {
                entries[idx].body.grabForceMultiplier = 1.0
            }

        case let .setGrabForceMultiplier(id, multiplier):
            if let idx = entryIndexByID[id] {
                let clamped = multiplier.isFinite ? min(max(multiplier, 1.0), 4.0) : 1.0
                entries[idx].body.grabForceMultiplier = clamped
                wakeBalloon(at: idx)
            }

        case let .remapDisplayCoordinates(oldRect, newRect):
            remapAllBalloons(from: oldRect, to: newRect)

        case let .remapDisplayRegions(oldRegions, newRegions):
            remapAllBalloons(fromRegions: oldRegions, toRegions: newRegions)

        case let .restoreSessionState(balloonCount, pinnedIndices, specs):
            guard balloonCount > 0, entries.count >= balloonCount else { break }
            let base = entries.count - balloonCount
            for relIdx in pinnedIndices where relIdx >= 0 && relIdx < balloonCount {
                let idx = base + relIdx
                entries[idx].isPinned = true
                entries[idx].pinTarget = entries[idx].body.areaCentroid()
                restoreAnchor(for: idx)
            }
            for spec in specs {
                guard spec.indexA >= 0 && spec.indexA < balloonCount else { continue }
                let idA = entries[base + spec.indexA].id
                if spec.kind == ConnectionSnapshot.Kind.rubberBandBalloon.rawValue,
                   let relB = spec.indexB, relB >= 0 && relB < balloonCount, relB != spec.indexA {
                    let idB = entries[base + relB].id
                    applyCommand(.connect(idA: idA, idB: idB), obstacles: obstacles)
                } else if spec.kind == ConnectionSnapshot.Kind.rubberBandWindow.rawValue, let winID = spec.windowID {
                    if let edge = spec.windowEdge, let t = spec.windowEdgeT {
                        let anchor = WindowEdgeAnchor(edge: edge, t: t)
                        if anchor.isValid {
                            applyCommand(.connectToWindowEdge(id: idA, windowID: winID, anchor: anchor), obstacles: obstacles)
                            continue
                        }
                    }
                    if let lx = spec.windowLocalX, let ly = spec.windowLocalY {
                        applyCommand(.connectToWindow(id: idA, windowID: winID, localPoint: Vector2(x: lx, y: ly)), obstacles: obstacles)
                    }
                } else if spec.kind == "sharedNozzle" {
                    let rawIndices = spec.memberIndices ?? ([spec.indexA] + (spec.indexB.map { [$0] } ?? []))
                    let memberIDs = rawIndices.compactMap { ($0 >= 0 && $0 < balloonCount) ? entries[base + $0].id : nil }
                    if memberIDs.count >= 2 {
                        applyCommand(.bindForever(ids: memberIDs), obstacles: obstacles)
                    }
                }
            }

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
            let body = entries[idx].body
            let priorMoles = body.totalMoles
            body.setLinearSizeScale(entries[idx].effectiveLinearScale)
            if priorMoles > 0, priorMoles != body.totalMoles {
                let ratio = body.totalMoles / priorMoles
                entries[idx].gasMoles = entries[idx].gasMoles.mapValues { $0 * ratio }
            }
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

        case let .setOverloaded(overloaded):
            isOverloaded = overloaded

        case .pause:
            isPaused = true

        case .resume:
            isPaused = false
        }
    }

    // MARK: - Spawning, Restoration & Removal

    func spawnNewBalloon(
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
        guard availableBirthSlots > 0, let asset = resolveAssetV2(for: shape) else { return }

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

        var entry = RuntimeBalloonEntry(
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
            gasMoles: nextGas.isLiquid ? [.air: body.totalMoles * 0.25] : [nextGas: body.totalMoles],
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
        entry.species = dominantSpecies(for: entry)
        entries.append(entry)
        entryIndexByID[id] = entries.count - 1
    }

    func restoreSavedBalloon(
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
        contents: BalloonContents?,
        obstacles: ObstacleSnapshot
    ) {
        // Restore existing members irrespective of a subsequently lowered birth limit.
        guard entries.count < PhysicsSettings.maximumSupportedBalloonCount,
              let asset = resolveAssetV2(for: shape) else { return }

        let id = nextBalloonID
        nextBalloonID += 1
        let baseMult = (sizeMultiplier ?? 1.0).clamped(to: 0.25...4.0)
        let savedEff = (sizeScale ?? settings.sizeScale(for: shape.rawValue)).clamped(to: 0.25...4.0)
        let baseScale = (savedEff / max(baseMult, 1e-6)).clamped(to: 0.25...4.0)

        // Keep the old minimum for the initial mesh only. A deflated balloon
        // can legitimately contain much less than 5% of the standard amount.
        let savedFill = Self.isRepresentableMoleCount(fill) ? fill : 1.0
        let safeFill = max(savedFill, 0.05)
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
        let reference = body.referenceMoles()
        let inventory = contents.flatMap { Self.validInventory($0) ? $0 : nil }
        let amount = inventory?.fillMoles ?? (savedFill == 0 ? reference.empty : reference.standard * savedFill)
        body.totalMoles = Self.isRepresentableMoleCount(amount) ? amount : reference.standard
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

        var entry = RuntimeBalloonEntry(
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
        if let inventory {
            entry.gasMoles = inventory.gasMoles
            body.waterArea = inventory.waterArea
            body.waterVolumeM3 = inventory.waterVolumeM3
            body.isPureWater = inventory.waterVolumeM3 != nil && entry.gasMoles.isEmpty
            if body.waterArea > 0 {
                body.updateHydrostaticsAndMasses(dt: 0.0, gravity: environment.gravity.value)
            }
        } else if species.isLiquid {
            let stdArea = body.restNetArea * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd
            body.waterArea = 0.52 * min(safeFill, 1.5) * stdArea
            entry.gasMoles[.air] = max(0.0, body.totalMoles * 0.25)
            body.updateHydrostaticsAndMasses(dt: 0.0, gravity: environment.gravity.value)
        } else {
            entry.gasMoles[species] = max(body.totalMoles, 0.0)
        }
        entries.append(entry)
        entryIndexByID[id] = entries.count - 1
    }

    func removeBalloon(id: BalloonID) {
        guard let idx = entryIndexByID[id] else { return }
        entries.remove(at: idx)
        rebuildEntryIndex()
        connections.removeAll { $0.balloonA == id || $0.balloonB == id }
        if let drag = activeConnectionDrag, !connections.contains(where: { $0.id == drag.connectionID }) {
            activeConnectionDrag = nil
        }
        sharedNozzleGroups = sharedNozzleGroups.compactMap { grp in
            let rem = grp.members.filter { $0 != id }
            return rem.count >= 2 ? RuntimeSharedNozzleGroup(members: rem) : nil
        }
        if activeGrab?.id == id { activeGrab = nil }
        layerBeforeGrabPromotion.removeValue(forKey: id)
        if activeSurfaceForce?.id == id { activeSurfaceForce = nil }
        if activeInflateHold?.id == id { activeInflateHold = nil }
        activePressureDepths.removeValue(forKey: id)
        if let drag = activeConnectionDrag, !connections.contains(where: { $0.id == drag.connectionID }) {
            activeConnectionDrag = nil
        }
    }

    private var availableBirthSlots: Int {
        let limit = min(max(1, settings.maxBalloonCount), PhysicsSettings.maximumSupportedBalloonCount)
        return max(0, limit - entries.count)
    }

    private static func validInventory(_ c: BalloonContents) -> Bool {
        guard c.fillMoles > 0, isRepresentableMoleCount(c.fillMoles),
              isRepresentableMoleCount(c.waterArea) else { return false }
        if let volume = c.waterVolumeM3 {
            guard volume > 0, isRepresentableMoleCount(volume), c.waterArea > 0 else { return false }
        }
        var total = 0.0
        for (species, amount) in c.gasMoles {
            guard !species.isLiquid, !species.rawValue.isEmpty, isRepresentableMoleCount(amount) else { return false }
            total += amount
        }
        return isRepresentableMoleCount(total)
    }

    func rebuildEntryIndex() {
        entryIndexByID.removeAll(keepingCapacity: true)
        for (i, e) in entries.enumerated() {
            entryIndexByID[e.id] = i
        }
    }

    func allocateConnectionID() -> Int {
        let id = nextConnectionID
        nextConnectionID += 1
        return id
    }

    // MARK: - Gas Inventory & Directional Fill

    func standardMoles(for body: SolverV3Balloon, sizeScale: Double) -> Double {
        _ = sizeScale
        return body.referenceMoles().standard
    }

    func emptyMoles(for body: SolverV3Balloon, sizeScale: Double) -> Double {
        _ = sizeScale
        return body.referenceMoles().empty
    }

    func maxMoles(for body: SolverV3Balloon, sizeScale: Double) -> Double {
        _ = sizeScale
        return body.referenceMoles().max
    }

    func preferredNode(for body: SolverV3Balloon, placement: GasPlacement, cursor: Vector2?) -> Int? {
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

    func preferredDeflateNode(for body: SolverV3Balloon, placement: DeflatePlacement, cursor: Vector2?) -> Int? {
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

    func nearestCenterlineNode(in body: SolverV3Balloon, to pt: SIMD2<Double>) -> Int {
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

    func volumeToMoles(_ volumeM3: Double, ambientPressure: Double) -> Double {
        let rt = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
        return max(ambientPressure, 1000.0) * volumeM3 / rt
    }

    func enqueueInflateCommand(entryIndex idx: Int, mode: InflateMode, cursor: Vector2?) {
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
            guard Self.isRepresentableMoleCount(b.totalMoles + deltaM), deltaM >= 0 else { return }
            if !settings.allowOverInflation {
                let headroom = max(0.0, mStd - b.totalMoles)
                deltaM = min(deltaM, headroom)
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

    func dominantSpecies(for entry: RuntimeBalloonEntry) -> GasSpecies {
        let stdArea = max(entry.body.restNetArea * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd, 1e-6)
        let refArea = max(entry.body.lastArea, stdArea)
        if entry.body.waterArea > 0.35 * refArea {
            return .liquidWater
        }
        if let best = entry.gasMoles.max(by: { $0.value < $1.value }), best.value > 1e-9 {
            return best.key
        }
        if entry.body.waterArea > 1e-9 { return .liquidWater }
        return entry.species
    }

    func totalGasMass(for entry: RuntimeBalloonEntry) -> Double {
        if entry.gasMoles.isEmpty {
            return entry.species.isLiquid ? 0.0 : entry.body.totalMoles * effectiveMolarMass(of: entry.species)
        }
        var sum = 0.0
        for (sp, moles) in entry.gasMoles where !sp.isLiquid && moles > 0.0 {
            sum += moles * effectiveMolarMass(of: sp)
        }
        return sum
    }

    /// Reserve room for squared loads at the smallest diagnostic node volume
    /// used by setInflationScale. This depends on Double precision, not the MAX preset.
    static func isRepresentableMoleCount(_ moles: Double) -> Bool {
        let rt = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
        return moles >= 0 && moles <= Double.greatestFiniteMagnitude.squareRoot() * 1e-11 / rt
    }

    func applyMoleDelta(entryIndex idx: Int, delta: Double, preferredNode: Int?, injectSpecies: GasSpecies? = nil) {
        let b = entries[idx].body
        let s = entries[idx].effectiveLinearScale
        let oldMoles = b.totalMoles
        guard Self.isRepresentableMoleCount(abs(delta)), Self.isRepresentableMoleCount(oldMoles) else { return }
        let mMin = max(1e-7, emptyMoles(for: b, sizeScale: s) * 0.25)
        let nextMoles = max(mMin, oldMoles + delta)
        guard Self.isRepresentableMoleCount(nextMoles) else { return }
        let actualDelta = nextMoles - oldMoles
        b.totalMoles = nextMoles
        b.gas.setTotalMoles(nextMoles, aroundNode: preferredNode)

        let mStd = standardMoles(for: b, sizeScale: s)
        let mEmpty = emptyMoles(for: b, sizeScale: s)
        let stdArea = b.restNetArea * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd
        let spToAdd = injectSpecies ?? nextGas

        if actualDelta > 0.0 {
            if spToAdd.isLiquid {
                if let volume = b.waterVolumeM3 {
                    // Recover the pump's measured volume. A full balloon must not lose water to the partial-fill cap.
                    let added = actualDelta / volumeToMoles(1.0, ambientPressure: environment.pressure.value)
                    b.waterArea *= pow((volume + added) / volume, 2.0 / 3.0)
                    b.waterVolumeM3 = volume + added
                } else {
                    let frac = actualDelta / max(mStd - mEmpty, 1e-9)
                    let maxWater = 0.85 * max(b.lastArea, stdArea)
                    b.waterArea = min(maxWater, b.waterArea + frac * 0.52 * stdArea)
                }
            } else {
                if entries[idx].gasMoles.isEmpty && !entries[idx].species.isLiquid && oldMoles > 0.0 {
                    entries[idx].gasMoles[entries[idx].species] = oldMoles
                }
                entries[idx].gasMoles[spToAdd, default: 0.0] += actualDelta
                b.isPureWater = false
            }
        } else if actualDelta < 0.0 {
            let gasSum = entries[idx].gasMoles.values.reduce(0.0, +)
            if gasSum > 1e-9 {
                let keep = max(0.0, (gasSum + actualDelta) / gasSum)
                for key in Array(entries[idx].gasMoles.keys) {
                    let nextV = (entries[idx].gasMoles[key] ?? 0.0) * keep
                    if nextV > 1e-10 { entries[idx].gasMoles[key] = nextV } else { entries[idx].gasMoles.removeValue(forKey: key) }
                }
            }
            if b.waterArea > 1e-9 {
                if let volume = b.waterVolumeM3 {
                    // Vent the real gas first. Only the excess withdrawal drains liquid.
                    let drained = max(0.0, -actualDelta - gasSum)
                    if drained > 1e-12 {
                        let available = oldMoles - gasSum - mEmpty
                        if available <= drained + 1e-12 {
                            b.waterArea = 0.0
                            b.waterVolumeM3 = nil
                        } else {
                            let keep = 1.0 - drained / available
                            b.waterArea *= pow(keep, 2.0 / 3.0)
                            b.waterVolumeM3 = volume * keep
                        }
                    }
                    b.isPureWater = b.waterVolumeM3 != nil && entries[idx].gasMoles.isEmpty
                } else if nextMoles <= mEmpty + 0.01 * max(1e-7, mStd - mEmpty) {
                    b.waterArea = 0.0
                } else {
                    let fillFrac = max(0.0, (nextMoles - mEmpty) / max(mStd - mEmpty, 1e-9))
                    let fracKeep = oldMoles > 1e-9 ? max(0.0, nextMoles / oldMoles) : 0.0
                    b.waterArea = min(b.waterArea * fracKeep, fillFrac * 0.52 * stdArea)
                }
                b.updateHydrostaticsAndMasses(dt: 0.0, gravity: environment.gravity.value)
            }
        }
        entries[idx].species = dominantSpecies(for: entries[idx])
        // A first trickle can still be within the empty tolerance. Only a
        // withdrawal should undo the knot, never the first positive pump step.
        if actualDelta < 0 && nextMoles <= mEmpty + 0.01 * max(1e-7, mStd - mEmpty) {
            b.isTied = false
        }
    }

    func advanceGasInventories(dt: Double, ambientPressure: Double) {
        for idx in entries.indices {
            let s = entries[idx].effectiveLinearScale
            let reference = entries[idx].body.referenceMoles()
            let mStd = reference.standard
            let mMax = reference.max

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
                if !hold.deflate {
                    let b = entries[idx].body
                    dm *= settings.continuousInflationMultiplier(moles: b.totalMoles, empty: reference.empty, maximum: mMax)
                }
                if !hold.deflate && !settings.allowOverInflation && Self.isRepresentableMoleCount(dm) {
                    dm = min(dm, max(0.0, mStd - entries[idx].body.totalMoles))
                }
                let node = hold.deflate
                    ? preferredDeflateNode(for: entries[idx].body, placement: settings.deflatePlacement, cursor: hold.cursor)
                    : preferredNode(for: entries[idx].body, placement: settings.inflatePlacement, cursor: hold.cursor)
                applyMoleDelta(entryIndex: idx, delta: dm, preferredNode: node)
            }

            // 3. Auto-inflate (respects `autoInflateToMax`: stops cleanly at MAX when enabled, or standard when disabled)
            let activelyPumpingOverStandard =
                (entries[idx].autoInflating && settings.autoInflateToMax && settings.allowOverInflation)
                || (activeInflateHold?.id == entries[idx].id && activeInflateHold?.deflate == false)
            if entries[idx].autoInflating {
                let limit = (settings.autoInflateToMax && settings.allowOverInflation) ? mMax : mStd
                let b = entries[idx].body
                let multiplier = settings.continuousInflationMultiplier(moles: b.totalMoles, empty: reference.empty, maximum: mMax)
                let dm = volumeToMoles(settings.autoInflateRate * dt, ambientPressure: ambientPressure) * (s * s * s) * multiplier
                let remaining = max(0.0, limit - entries[idx].body.totalMoles)
                let bounded = min(dm, remaining)
                if bounded > 0.0 {
                    let node = preferredNode(for: entries[idx].body, placement: settings.autoInflatePlacement, cursor: nil)
                    applyMoleDelta(entryIndex: idx, delta: bounded, preferredNode: node)
                }
                if entries[idx].body.totalMoles >= limit - 1e-9 {
                    entries[idx].autoInflating = false
                }
            }

            // 4. Over-inflation recovery (paused while actively pumping past standard)
            if !activelyPumpingOverStandard && settings.overInflationRecoverySlider > 0.0 && entries[idx].body.totalMoles > mStd {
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
        // Transfers actual donor non-liquid gas composition (never references global `nextGas` or creates water).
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

            // Collect real non-liquid gas composition from all donating members
            var donorPool: [GasSpecies: Double] = [:]
            var requestedTotal = 0.0
            var blends: [(idx: Int, delta: Double)] = []
            blends.reserveCapacity(idxs.count)
            for i in idxs {
                let b = entries[i].body
                let mStd = standardMoles(for: b, sizeScale: entries[i].effectiveLinearScale)
                let desired = mStd * targetFill
                let blend = (desired - b.totalMoles) * min(1.0, dt * 8.0)
                if blend < -1e-10 {
                    let gSum = entries[i].gasMoles.values.reduce(0.0, +)
                    // Equivalent liquid fill drives the shape, but cannot supply gas through a shared nozzle.
                    guard gSum > 1e-9 else { continue }
                    let outAmt = min(-blend, gSum)
                    for (sp, v) in entries[i].gasMoles where !sp.isLiquid && v > 0.0 {
                        donorPool[sp, default: 0.0] += outAmt * (v / gSum)
                    }
                    blends.append((i, -outAmt))
                } else if blend > 1e-10 {
                    requestedTotal += blend
                    blends.append((i, blend))
                }
            }
            guard requestedTotal > 0, !donorPool.isEmpty else { continue }
            for item in blends {
                let i = item.idx
                let node = entries[i].body.gas.centerline.isEmpty ? nil : 0
                if item.delta < 0.0 {
                    applyMoleDelta(entryIndex: i, delta: item.delta, preferredNode: node)
                } else {
                    let share = item.delta / requestedTotal
                    for (sp, amt) in donorPool {
                        applyMoleDelta(entryIndex: i, delta: share * amt, preferredNode: node, injectSpecies: sp)
                    }
                }
            }
        }
    }

}
