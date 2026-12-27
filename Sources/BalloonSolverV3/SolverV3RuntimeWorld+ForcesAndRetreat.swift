import Foundation
import simd
import BalloonCore

extension SolverV3RuntimeWorld {
    // MARK: - Forces, Buoyancy, Connections, Surface Forces & Anchors

    func effectiveMolarMass(of species: GasSpecies) -> Double {
        if let ov = settings.gasMolarMass[species.rawValue], ov.isFinite, ov > 0.0 {
            return ov
        }
        if let custom = settings.customGases.first(where: { $0.id == species.rawValue }),
           custom.molarMass.isFinite, custom.molarMass > 0.0 {
            return custom.molarMass
        }
        return species.molarMass
    }

    func sphereOverpressure(body: SolverV3Balloon) -> Double {
        let a = max(body.lastArea, body.restNetArea)
        let r = sqrt(a / Double.pi)
        let lam = sqrt(a / max(body.restNetArea, 1e-8))
        let t = body.material.tensionAndSlope(lambda: lam, tensionScale: body.effectiveTensionScale()).tension
        return 2.0 * t / max(r, 1e-4)
    }

    func prepareBodyForcesAndAnchors(
        dt: Double,
        gravity: Double,
        ambientDensity: Double,
        obstacles: ObstacleSnapshot
    ) {
        let ambP = max(1000.0, environment.pressure.value)
        let softVal = environment.softness.value

        // Pre-pass: zero every balloon's externalForces BEFORE applying cross-balloon forces
        // (such as open-nozzle jet blowing), so low-index balloons symmetrically blow high-index balloons.
        for idx in entries.indices {
            let b = entries[idx].body
            b.softness = softVal
            b.neckSoftness = entries[idx].effectiveNeckSoftness
            // Gravity is accounted for explicitly alongside Archimedes buoyancy below.
            b.gravityAccel = 0.0
            for i in 0..<b.vertexCount { b.externalForces[i] = .zero }
        }

        for idx in entries.indices {
            let b = entries[idx].body

            // Compute 3D Archimedes buoyancy + latex/gas weight (+ hydrostatic water pressure when liquid)
            let geo = b.buildSnapshotGeometry()
            let v3D = geo.volume3D
            let mLatex = PhysicsConstants.latexMass * (entries[idx].effectiveLinearScale * entries[idx].effectiveLinearScale)
            let mBuoyant = ambientDensity * v3D
            let mGas = totalGasMass(for: entries[idx])
            if b.waterArea > 1e-9 {
                let shellAndGasNetY = (mBuoyant - (mLatex + mGas)) * gravity
                let baseSum = max(b.baseMasses.reduce(0.0, +), 1e-9)
                for i in 0..<b.vertexCount {
                    b.externalForces[i].y += shellAndGasNetY * (b.baseMasses[i] / baseSum)
                }
                b.updateHydrostaticsAndMasses(dt: dt, gravity: gravity)
            } else {
                if b.lastWaterFillFraction > 0.0 {
                    b.updateHydrostaticsAndMasses(dt: dt, gravity: gravity)
                }
                let mSum = max(b.masses.reduce(0.0, +), 1e-9)
                let netForceY = (mBuoyant - (mLatex + mGas)) * gravity
                for i in 0..<b.vertexCount {
                    b.externalForces[i].y += netForceY * (b.masses[i] / mSum)
                }
            }

            // Open-nozzle jet thrust (pushes self opposite nozzle axis AND blows nearby balloons in forward jet cone!)
            if !b.isTied && b.totalMoles > emptyMoles(for: b, sizeScale: entries[idx].effectiveLinearScale) + 1e-6 {
                let pOver = max(0.0, sphereOverpressure(body: b))
                let thrust = 0.00018 * pOver
                let ax = SIMD2<Double>(Double(geo.nozzle.axis.x), Double(geo.nozzle.axis.y))
                let fJet = -thrust * ax
                let wPer = 1.0 / Double(b.vertexCount)
                for i in 0..<b.vertexCount {
                    b.externalForces[i] += fJet * wPer
                }
                let lip = knotMidpoint(of: b)
                let jetDir = ax
                let myLayer = entries[idx].layer
                for jIdx in entries.indices where jIdx != idx && entries[jIdx].layer == myLayer {
                    let other = entries[jIdx].body
                    let rel = other.areaCentroid() - lip
                    let dist = simd_length(rel)
                    guard dist > 0.02 && dist < 0.90 else { continue }
                    let uRel = rel / dist
                    let cosAng = simd_dot(uRel, jetDir)
                    guard cosAng > 0.45 else { continue }
                    let coneWeight = (cosAng - 0.45) / 0.55
                    let atten = 1.0 / (1.0 + (dist / 0.20) * (dist / 0.20))
                    let blowMag = min(0.45, thrust * 1.15 * coneWeight * atten)
                    let fBlow = blowMag * uRel
                    let invN = 1.0 / Double(max(1, other.vertexCount))
                    for k in 0..<other.vertexCount {
                        other.externalForces[k] += fBlow * invN
                    }
                    if entries[jIdx].isAsleep && blowMag > 0.01 {
                        wakeBalloon(at: jIdx)
                    }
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

        // Apply active trackpad Force Touch localized depth forces (R05-R07)
        for (_, pd) in activePressureDepths {
            guard let idx = entryIndexByID[pd.id] else { continue }
            let body = entries[idx].body
            let vIdx = nearestOuterBodyVertex(body: body, to: pd.worldPoint)
            let cent = body.areaCentroid()
            let sf = ActiveSurfaceForceState(
                id: pd.id,
                centerVertex: vIdx,
                initialDistanceFromCentroid: max(0.02, simd_length(body.positions[vIdx] - cent)),
                initialCenterPos: body.positions[vIdx],
                targetPoint: pd.worldPoint,
                mode: pd.normalizedDepth < 0 ? .pull : .press,
                boosted: false,
                elapsed: 0.25
            )
            applyBalancedSurfaceForce(state: sf, entryIndex: idx, dt: dt, forceOverrideNewtons: pd.forceNewtons)
        }

        // Apply active rubber-band forces with complete XPBD rope midpoint chain + window wrapping (R16)
        let kBand = max(0.0, settings.rubberBandStiffness)
        let normalWindows = obstacles.windows.filter { $0.layer == .normal && !$0.blocksAllBalloonLayers }
        for cIdx in connections.indices {
            guard connections[cIdx].isActive,
                  let idxA = entryIndexByID[connections[cIdx].balloonA] else { continue }
            let bA = entries[idxA].body
            let kA = knotPair(of: bA)
            let pA = knotMidpoint(of: bA)
            let drag = (activeConnectionDrag?.connectionID == connections[cIdx].id) ? activeConnectionDrag : nil

            if connections[cIdx].kind == .rubberBandBalloon,
               let idB = connections[cIdx].balloonB,
               let idxB = entryIndexByID[idB] {
                let bB = entries[idxB].body
                let kB = knotPair(of: bB)
                let pB = knotMidpoint(of: bB)
                let chain = connections[cIdx].chain ?? {
                    let c = V3RopeChain(from: pA, to: pB)
                    connections[cIdx].chain = c
                    return c
                }()
                let routed = chain.step(
                    endpointA: pA, endpointB: pB,
                    restLength: connections[cIdx].restLength,
                    gravityY: gravity, dt: dt,
                    windows: entries[idxA].layer == .normal ? normalWindows : [],
                    gripMaterialS: drag?.materialS, gripTarget: drag?.target
                )
                if routed.routedLength > connections[cIdx].restLength {
                    let ext = routed.routedLength - connections[cIdx].restLength
                    let vA = 0.5 * (bA.velocities[kA.0] + bA.velocities[kA.1])
                    let vB = 0.5 * (bB.velocities[kB.0] + bB.velocities[kB.1])
                    let magA = max(0.0, min(8.0, kBand * ext - 0.06 * simd_dot(vA, routed.dirFromA)))
                    let magB = max(0.0, min(8.0, kBand * ext - 0.06 * simd_dot(vB, routed.dirFromB)))
                    let fA = magA * routed.dirFromA
                    let fB = magB * routed.dirFromB
                    bA.externalForces[kA.0] += 0.5 * fA
                    bA.externalForces[kA.1] += 0.5 * fA
                    bB.externalForces[kB.0] += 0.5 * fB
                    bB.externalForces[kB.1] += 0.5 * fB
                }
            } else if connections[cIdx].kind == .rubberBandWindow,
                      let pB = resolvedWindowPoint(conn: connections[cIdx], obstacles: obstacles) {
                connections[cIdx].lastWindowWorldPoint = pB
                let chain = connections[cIdx].chain ?? {
                    let c = V3RopeChain(from: pA, to: pB)
                    connections[cIdx].chain = c
                    return c
                }()
                let routed = chain.step(
                    endpointA: pA, endpointB: pB,
                    restLength: connections[cIdx].restLength,
                    gravityY: gravity, dt: dt,
                    windows: entries[idxA].layer == .normal ? normalWindows.filter { $0.id != connections[cIdx].windowID } : [],
                    gripMaterialS: drag?.materialS, gripTarget: drag?.target
                )
                if routed.routedLength > connections[cIdx].restLength {
                    let ext = routed.routedLength - connections[cIdx].restLength
                    let vA = 0.5 * (bA.velocities[kA.0] + bA.velocities[kA.1])
                    let mag = max(0.0, min(8.0, kBand * ext - 0.06 * simd_dot(vA, routed.dirFromA)))
                    let f = mag * routed.dirFromA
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

    func applyBalancedSurfaceForce(state sf: ActiveSurfaceForceState, entryIndex idx: Int, dt: Double, forceOverrideNewtons: Double? = nil) {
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
        let rawForce: Double
        if let forceOverrideNewtons {
            rawForce = forceOverrideNewtons
        } else {
            // A Command hold uses the same Force Touch gain for the grab and local force.
            // The command that updates the grab already clamps this gain to 1...4.
            let pressureGain = activeGrab?.id == sf.id && activeGrab?.isDrag == false
                ? b.grabForceMultiplier : 1.0
            rawForce = settings.surfaceForceNewtons.clamped(to: 0...50)
                * (sf.boosted ? settings.surfaceForceBoostMultiplier : 1.0) * pressureGain
        }
        let baseMag = rawForce * ramp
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
            // Only the signed depth channel reverses the cursor vector.
            dir = (forceOverrideNewtons != nil && sf.mode == .pull ? -d : d) / len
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
        // Couple local surface pull resistance directly to the active material curve's extension hardening
        var patchLamSum = 0.0
        for i in 0..<oc where weights[i] > 1e-9 {
            let lNext = simd_length(b.positions[b.edgeNext[i]] - b.positions[i]) / max(b.restEdgeLengths[i], 1e-6)
            patchLamSum += (weights[i] / wSum) * lNext
        }
        let extOver = max(0.0, patchLamSum - BalloonCalibration.lambdaStd)
        let matPullAtten = 1.0 / (1.0 + 2.2 * extOver * extOver)
        let fTotal = baseMag * b.gas.depthEff * 1.25 * depthAttn * matPullAtten * dir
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

    func dampRigidBodyVelocity(body b: SolverV3Balloon, around center: SIMD2<Double>, dt: Double) {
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

    func buildDisplayBoundaryWalls(obstacles: ObstacleSnapshot) -> [WallObstacleV3] {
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

    func updateIdleSleepAndStepLayers(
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

    func stepRigidEntry(idx: Int, dt: Double, walls: [WallObstacleV3]) {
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

    func postStepContactsAndRetreat(dt: Double, obstacles: ObstacleSnapshot, wallsByLayer: [BalloonLayer: [WallObstacleV3]]) {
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

            // Hand rotation & grab spin controls (lightweight O(N) angular velocity damping, zero extra collision cost)
            let rotOpts = settings.effectiveHandRotationOptions
            if (b.grabSpringActive && !rotOpts.allowSpinWhileGrabbed)
                || (!b.grabSpringActive && !rotOpts.allowRotationWhileMoving) {
                dampAngularVelocityOnly(body: b, dt: dt)
            }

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
                } else if settings.squeezeThreshold.isFinite || settings.balloonSqueezeThreshold.isFinite {
                    let (squeezeQ, qBlockers) = oppositeNormalSqueeze(body: b, layerWalls: wallsByLayer[.normal] ?? [], winPairs: winPairs)
                    var peerSqueezeQ = 0.0
                    if settings.balloonSqueezeThreshold.isFinite,
                       let normalWorld = layerWorlds[.normal],
                       let biInWorld = normalWorld.balloons.firstIndex(where: { $0 === b }) {
                        let peerNorms = normalWorld.peerContactNormals(forBodyIndex: biInWorld)
                        if !peerNorms.isEmpty {
                            peerSqueezeQ = oppositeNormalPeerSqueeze(body: b, layerWalls: wallsByLayer[.normal] ?? [], winPairs: winPairs, peerNormals: peerNorms)
                        }
                    }
                    let hitWinSqueeze = settings.squeezeThreshold.isFinite && squeezeQ >= settings.squeezeThreshold && !qBlockers.isEmpty
                    let hitPeerSqueeze = settings.balloonSqueezeThreshold.isFinite && peerSqueezeQ >= settings.balloonSqueezeThreshold
                    if hitWinSqueeze || hitPeerSqueeze {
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

    func restoreGrabPromotedLayer(_ id: BalloonID, obstacles: ObstacleSnapshot) {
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

    func oppositeNormalSqueeze(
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

    func projectionSpan(points: [SIMD2<Double>], along dir: SIMD2<Double>) -> Double {
        var lo = Double.infinity, hi = -Double.infinity
        for p in points {
            let d = simd_dot(p, dir)
            lo = min(lo, d); hi = max(hi, d)
        }
        return max(0.0, hi - lo)
    }

    // MARK: - Window Lifecycle & Helpers

    func syncWindowConnections(obstacles: ObstacleSnapshot) {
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
        if let drag = activeConnectionDrag,
           !connections.contains(where: { $0.id == drag.connectionID && $0.isActive }) {
            activeConnectionDrag = nil
        }
    }

    func resolvedWindowPoint(conn: RuntimeConnection, obstacles: ObstacleSnapshot) -> SIMD2<Double>? {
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

    func wakeBalloon(at index: Int) {
        entries[index].isAsleep = false
        entries[index].stillSeconds = 0.0
    }

    func restoreAnchor(for idx: Int) {
        if entries[idx].isPinned, let pt = entries[idx].pinTarget {
            entries[idx].body.anchorWeights = entries[idx].pinWeights
            entries[idx].body.anchorTarget = pt
            entries[idx].body.anchorStiffness = 2400.0
        } else {
            entries[idx].body.anchorTarget = nil
            entries[idx].body.anchorStiffness = 0.0
        }
    }

    func syncActiveParameters(curSoftness: Double) {
        for idx in entries.indices {
            entries[idx].body.softness = curSoftness
            entries[idx].body.neckSoftness = entries[idx].effectiveNeckSoftness
            entries[idx].body.setLinearSizeScale(entries[idx].effectiveLinearScale)
        }
    }

    func buildGaussianOuterWeights(body: SolverV3Balloon, worldPoint: SIMD2<Double>) -> [Double] {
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

    func nearestOuterBodyVertex(body: SolverV3Balloon, to pt: SIMD2<Double>) -> Int {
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

    func knotPair(of body: SolverV3Balloon) -> (Int, Int) {
        let n = body.vertexCount
        let oc = body.loops.first?.count ?? n
        let kA = body.nozzle.knot.first ?? max(0, oc - 2)
        let kB = body.nozzle.knot.last ?? min(n - 1, 1)
        return (min(kA, n - 1), min(kB, n - 1))
    }

    func knotMidpoint(of body: SolverV3Balloon) -> SIMD2<Double> {
        let (a, b) = knotPair(of: body)
        return 0.5 * (body.positions[a] + body.positions[b])
    }

    func boundingRect(of points: [SIMD2<Double>]) -> BoardRect {
        guard let first = points.first else { return BoardRect(x: 0, y: 0, width: 0, height: 0) }
        var loX = first.x, hiX = first.x, loY = first.y, hiY = first.y
        for p in points {
            loX = min(loX, p.x); hiX = max(hiX, p.x)
            loY = min(loY, p.y); hiY = max(hiY, p.y)
        }
        return BoardRect(x: loX, y: loY, width: max(0.0, hiX - loX), height: max(0.0, hiY - loY))
    }

    func coverageRatio(box: BoardRect, windows: [WindowObstacle]) -> Double {
        let a = max(box.width * box.height, 1e-12)
        let covered = Self.rectUnionArea(windows.map(\.frame), clippedTo: box)
        return (covered / a).clamped(to: 0...1)
    }

    static func lateralAttractionOffset(for body: BoardRect, displays: [DisplayRegion]) -> Double? {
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

    /// Lightweight O(N) angular-velocity damping preserving linear momentum (for `allowRotationWhileMoving` / `allowSpinWhileGrabbed`).
    func dampAngularVelocityOnly(body b: SolverV3Balloon, dt: Double) {
        let n = b.vertexCount
        guard n >= 3, dt > 0.0 else { return }
        var mSum = 0.0
        var cMass = SIMD2<Double>.zero
        var vCom = SIMD2<Double>.zero
        for i in 0..<n {
            let m = b.masses[i]
            mSum += m
            cMass += m * b.positions[i]
            vCom += m * b.velocities[i]
        }
        guard mSum > 1e-12 else { return }
        cMass /= mSum
        vCom /= mSum
        var lZ = 0.0
        var iZ = 0.0
        for i in 0..<n {
            let r = b.positions[i] - cMass
            let dv = b.velocities[i] - vCom
            lZ += b.masses[i] * (r.x * dv.y - r.y * dv.x)
            iZ += b.masses[i] * (r.x * r.x + r.y * r.y)
        }
        guard iZ > 1e-12 else { return }
        let omega = lZ / iZ
        let strip = 1.0 - exp(-22.0 * dt)
        for i in 0..<n {
            let r = b.positions[i] - cMass
            let vRot = SIMD2<Double>(-omega * r.y, omega * r.x)
            b.velocities[i] -= strip * vRot
        }
    }

    /// Evaluates opposite-normal compression ratio involving at least one peer balloon contact normal.
    func oppositeNormalPeerSqueeze(
        body: SolverV3Balloon,
        layerWalls: [WallObstacleV3],
        winPairs: [(winID: Int, normals: [SIMD2<Double>])],
        peerNormals: [SIMD2<Double>]
    ) -> Double {
        var otherNorms: [SIMD2<Double>] = []
        for wp in winPairs {
            var avg = SIMD2<Double>.zero
            for n in wp.normals { avg += n }
            let l = simd_length(avg)
            if l > 1e-6 { otherNorms.append(avg / l) }
        }
        for wall in layerWalls {
            if case .halfPlane(let wn, _) = wall {
                for p in body.positions {
                    if wall.evaluate(p).distance < body.wallDHat * 2.5 {
                        otherNorms.append(wn)
                        break
                    }
                }
            }
        }
        otherNorms.append(contentsOf: peerNormals)
        var bestQ = 0.0
        for pn in peerNormals {
            for on in otherNorms where simd_dot(pn, on) < -0.55 {
                let curSpan = projectionSpan(points: body.positions, along: pn)
                let restSpan = projectionSpan(points: body.restPositions, along: pn)
                let scale = max(1.0, sqrt(max(body.lastArea, body.restNetArea) / max(body.restNetArea, 1e-8)))
                let q = 1.0 - curSpan / max(restSpan * scale, 1e-6)
                if q > bestQ { bestQ = q }
            }
        }
        return bestQ
    }

    /// Smoothly remaps all balloons, pins, grabs, and rope chains by relative normalized coordinates across display topology changes.
    func remapAllBalloons(from oldRect: BoardRect, to newRect: BoardRect) {
        let oldRegions = [DisplayRegion(id: 0, frame: oldRect)]
        let newRegions = [DisplayRegion(id: 0, frame: newRect)]
        remapAllBalloons(fromRegions: oldRegions, toRegions: newRegions)
    }

    /// Per-display topology remapping: maps each balloon from its owning old display ID to the matching new display ID,
    /// falling back to the new main display only when its previous display was disconnected.
    func remapAllBalloons(fromRegions oldRegions: [DisplayRegion], toRegions newRegions: [DisplayRegion]) {
        guard !oldRegions.isEmpty, !newRegions.isEmpty else { return }
        let newByID = Dictionary(newRegions.map { ($0.id, $0.frame) }, uniquingKeysWith: { _, newer in newer })
        let newMain = (newRegions.first { abs($0.frame.minX) < 1e-6 && abs($0.frame.minY) < 1e-6 } ?? newRegions[0]).frame

        func owningOldRegion(for pt: SIMD2<Double>) -> DisplayRegion {
            if let containing = oldRegions.first(where: {
                pt.x >= $0.frame.minX && pt.x <= $0.frame.maxX && pt.y >= $0.frame.minY && pt.y <= $0.frame.maxY
            }) {
                return containing
            }
            var best = oldRegions[0]
            var bestD2 = Double.infinity
            for reg in oldRegions {
                let cx = min(max(pt.x, reg.frame.minX), reg.frame.maxX)
                let cy = min(max(pt.y, reg.frame.minY), reg.frame.maxY)
                let dx = pt.x - cx, dy = pt.y - cy
                let d2 = dx * dx + dy * dy
                if d2 < bestD2 { bestD2 = d2; best = reg }
            }
            return best
        }

        func remapAxis(_ v: Double, _ oldMin: Double, _ oldSize: Double, _ newMin: Double, _ newSize: Double, _ margin: Double) -> Double {
            let ratio = oldSize > 1e-6 ? min(max((v - oldMin) / oldSize, 0.0), 1.0) : 0.5
            let mapped = newMin + ratio * newSize
            let m = newSize > 2.0 * margin ? margin : 0.0
            return min(max(mapped, newMin + m), newMin + newSize - m)
        }

        func remapPoint(_ pt: SIMD2<Double>, marginX: Double, marginY: Double) -> SIMD2<Double> {
            let oldReg = owningOldRegion(for: pt)
            let target = newByID[oldReg.id] ?? newMain
            guard target.width > 1e-4, target.height > 1e-4 else { return pt }
            let nx = remapAxis(pt.x, oldReg.frame.minX, oldReg.frame.width, target.minX, target.width, marginX)
            let ny = remapAxis(pt.y, oldReg.frame.minY, oldReg.frame.height, target.minY, target.height, marginY)
            return SIMD2<Double>(nx, ny)
        }

        for idx in entries.indices {
            let b = entries[idx].body
            let bb = boundingRect(of: b.positions)
            let c = b.areaCentroid()
            let nextC = remapPoint(c, marginX: 0.5 * bb.width, marginY: 0.5 * bb.height)
            let delta = nextC - c
            b.translate(by: delta)
            if let pt = entries[idx].pinTarget {
                entries[idx].pinTarget = pt + delta
            }
            if activeGrab?.id == entries[idx].id, let g = activeGrab {
                activeGrab?.target = g.target + delta
            }
            wakeBalloon(at: idx)
        }
        for cIdx in connections.indices {
            guard let idxA = entryIndexByID[connections[cIdx].balloonA] else { continue }
            let pA = knotMidpoint(of: entries[idxA].body)
            let pB: SIMD2<Double>
            if let bID = connections[cIdx].balloonB, let idxB = entryIndexByID[bID] {
                pB = knotMidpoint(of: entries[idxB].body)
            } else if let cached = connections[cIdx].lastWindowWorldPoint {
                let remappedWin = remapPoint(cached, marginX: 0.0, marginY: 0.0)
                connections[cIdx].lastWindowWorldPoint = remappedWin
                pB = remappedWin
            } else {
                pB = pA
            }
            connections[cIdx].chain?.rebase(from: pA, to: pB)
        }
    }
}
