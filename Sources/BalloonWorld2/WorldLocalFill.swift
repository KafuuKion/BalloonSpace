import Foundation

/// Experimental Q82 material allocation for one registered gas body. The map is immutable; the regional state is
/// committed with the World trial so a rejected physical segment cannot advance its local inflation history.
struct WorldLocalFillCell: Sendable {
    var map: P3LocalFillMap
    var state: P3LocalFillState
    let baseNeckMultiplier: Double
    var appliedNeckSlider: Double
    var appliedGlobalSoftness: Double
    var inflatePlacement: WorldLocalFillPlacement = .nozzle
    var deflatePlacement: WorldLocalFillPlacement = .nozzle
    var cursorPoint: Vec2? = nil
}

enum WorldLocalFillPlacement: Sendable {
    case nozzle
    case cursor
    case uniform
}

struct WorldLocalFillStage: Sendable {
    let targetMoles: Double
    let mode: P3LFMode
}

enum WorldLocalFillPlanError: Error, Equatable {
    case mixedSources
    case offsettingSources
    case invalidIntermediateMoles
}

extension WorldLocalFillCell {
    /// Stage spatially uniform loss before the single nozzle or cursor source. This is the P3-D2b prototype's source
    /// grouping, with the later P3-D3 open-nozzle outflow included in the nozzle group.
    func stages(input: WorldGasPieceInput?, cell: WorldGasCell, settings: WorldGasSettings,
                positions: [Vec2]) throws -> [WorldLocalFillStage] {
        guard let input else { return [WorldLocalFillStage(targetMoles: cell.moles, mode: .rest)] }
        var uniform = input.skinLeak + (settings.overInflationRecoveryAtNozzle ? 0 : input.recovery)
        var nozzle = input.nozzleLeak + input.openOutflow
            + (settings.overInflationRecoveryAtNozzle ? input.recovery : 0) + input.automatic
        var cursor = 0.0
        var uniformAbsolute = abs(input.skinLeak) + (settings.overInflationRecoveryAtNozzle ? 0 : abs(input.recovery))
        var nozzleAbsolute = abs(input.nozzleLeak) + abs(input.openOutflow)
            + (settings.overInflationRecoveryAtNozzle ? abs(input.recovery) : 0) + abs(input.automatic)
        var cursorAbsolute = 0.0
        func add(_ amount: Double, placement: WorldLocalFillPlacement) {
            switch placement {
            case .uniform: uniform += amount; uniformAbsolute += abs(amount)
            case .nozzle: nozzle += amount; nozzleAbsolute += abs(amount)
            case .cursor: cursor += amount; cursorAbsolute += abs(amount)
            }
        }
        add(input.scheduled, placement: input.scheduled >= 0 ? inflatePlacement : deflatePlacement)
        add(input.hold, placement: input.hold >= 0 ? inflatePlacement : deflatePlacement)
        let grouped = uniform + nozzle + cursor
        let scale = max(abs(input.total), abs(uniform), abs(nozzle), abs(cursor), 1e-300)
        guard abs(grouped - input.total) <= 8 * Double.ulpOfOne * scale else {
            throw WorldLocalFillPlanError.mixedSources
        }
        guard (uniform != 0 || uniformAbsolute == 0), (nozzle != 0 || nozzleAbsolute == 0),
              (cursor != 0 || cursorAbsolute == 0) else {
            throw WorldLocalFillPlanError.offsettingSources
        }
        if input.total == 0 {
            guard uniformAbsolute == 0, nozzleAbsolute == 0, cursorAbsolute == 0 else {
                throw WorldLocalFillPlanError.offsettingSources
            }
            return [WorldLocalFillStage(targetMoles: cell.moles, mode: .rest)]
        }
        guard nozzle == 0 || cursor == 0 else { throw WorldLocalFillPlanError.mixedSources }
        var stages: [WorldLocalFillStage] = []
        if uniform != 0 {
            let intermediate = cell.moles + uniform
            guard intermediate.isFinite, intermediate >= 0, intermediate <= cell.limitMoles else {
                throw WorldLocalFillPlanError.invalidIntermediateMoles
            }
            stages.append(WorldLocalFillStage(targetMoles: intermediate, mode: .uniform))
        }
        if nozzle != 0 || cursor != 0 {
            let amount = nozzle + cursor
            let source: P3LFSource
            if cursor != 0 {
                if let cursorPoint { source = map.cursor(cursorPoint, in: positions) }
                else {
                    var fallback = map.nozzle
                    fallback.kind = .cursorOutsideFallback
                    source = fallback
                }
            } else { source = map.nozzle }
            stages.append(WorldLocalFillStage(targetMoles: cell.moles + input.total,
                                              mode: amount > 0 ? .inflate(source) : .deflate(source)))
        }
        return stages
    }
}

/// A growth target per material triangle. Neighboring triangles share physical vertices, while their rest metrics may
/// differ; this avoids requiring a globally embedded reference at intermediate regional fills.
struct WorldLocalTriangleFill {
    let fills: [Double]
    let delta: Double
    let residualRelative: Double
    let bracketOK: Bool
}

extension P3LocalFillMap {
    func materialTriangleFill(_ regions: [Double], target: Double,
                              diagnosticQuadraticArea: Bool = false) -> WorldLocalTriangleFill {
        let timing = ProcessInfo.processInfo.environment["P3LF_Q82_TIMING"] == "1"
        let started = timing ? ProcessInfo.processInfo.systemUptime : 0
        let vertex = (q82MaterialOmega ?? partition.omega).map { entries in
            entries.reduce(0.0) { $0 + $1.1 * regions[$1.0] }
        }
        let baseline = mesh.triangles.map { ($0.reduce(0.0) { $0 + vertex[$1] }) / 3.0 }
        func bounded(_ f: Double) -> Double { min(max(f, 0.0), 1.0) }
        struct QuadraticArea {
            let low: (Double, Double, Double)
            let high: (Double, Double, Double)
        }
        func coefficients(_ start: [Vec2], _ end: [Vec2], _ t: [Int]) -> (Double, Double, Double) {
            let e1 = start[t[1]] - start[t[0]]
            let e2 = start[t[2]] - start[t[0]]
            let d1 = (end[t[1]] - start[t[1]]) - (end[t[0]] - start[t[0]])
            let d2 = (end[t[2]] - start[t[2]]) - (end[t[0]] - start[t[0]])
            return (0.5 * Vec2.cross(e1, e2),
                    0.5 * (Vec2.cross(d1, e2) + Vec2.cross(e1, d2)),
                    0.5 * Vec2.cross(d1, d2))
        }
        let quadratics: [QuadraticArea] = diagnosticQuadraticArea ? mesh.triangles.map { t in
            QuadraticArea(low: coefficients(mesh.deflated, mesh.normal, t),
                          high: coefficients(mesh.normal, mesh.max, t))
        } : []
        func area(_ shift: Double) -> Double {
            if diagnosticQuadraticArea {
                return baseline.indices.reduce(0.0) { total, i in
                    let fill = bounded(baseline[i] + shift)
                    let coefficient = fill <= 0.5 ? quadratics[i].low : quadratics[i].high
                    let u = fill <= 0.5 ? 2.0 * fill : 2.0 * (fill - 0.5)
                    return total + coefficient.0 + u * (coefficient.1 + u * coefficient.2)
                }
            }
            return mesh.triangles.enumerated().reduce(0.0) { total, pair in
                let fill = bounded(baseline[pair.offset] + shift)
                let t = pair.element
                let a = mesh.rawPosition(t[0], fill: fill)
                let b = mesh.rawPosition(t[1], fill: fill)
                let c = mesh.rawPosition(t[2], fill: fill)
                return total + 0.5 * Vec2.cross(b - a, c - a)
            }
        }
        var lo = -1.0, hi = 1.0
        let lowerArea = area(lo), upperArea = area(hi)
        // The gas and triangle area sums use different summation orders. At an exactly empty chamber their values can
        // differ by a few ulps even though both represent the same deflated mesh. Keep genuine out-of-range targets red.
        let lowerTolerance = 1e-12 * max(abs(target), abs(lowerArea), 1e-300)
        let upperTolerance = 1e-12 * max(abs(target), abs(upperArea), 1e-300)
        let bracketOK = target.isFinite && lowerArea.isFinite && upperArea.isFinite
            && lowerArea <= target + lowerTolerance && upperArea + upperTolerance >= target
        if bracketOK && lowerArea <= target && target <= upperArea {
            for _ in 0..<100 {
                let mid = 0.5 * (lo + hi)
                if mid <= lo || mid >= hi { break }
                if area(mid) < target { lo = mid } else { hi = mid }
            }
        }
        let delta = abs(area(lo) - target) <= abs(area(hi) - target) ? lo : hi
        let fills = baseline.map { bounded($0 + delta) }
        if timing {
            print("Q82_FILL_TIMING stage=triangle_root seconds=\(ProcessInfo.processInfo.systemUptime - started)")
        }
        return WorldLocalTriangleFill(fills: fills, delta: delta,
                                      residualRelative: abs(area(delta) - target) / max(target, 1e-300),
                                      bracketOK: bracketOK)
    }
}

enum WorldLocalFillError: Error, Equatable {
    case invalidBody
    case missingGas
    case incompatibleMesh
    case incompatibleArea
    case invalidLedgerReference
}

struct WorldLocalFillWork {
    var gas = 0.0
    var event = 0.0
}

#if BALLOON_PRODUCT_LOCAL_FILL
extension World {
    /// A cheaper fixed-pose regional derivative probe. It omits terms independent of regional fill at fixed moles and
    /// total cavity area, so callers must compare differences, never treat the absolute value as World stored energy.
    func localFillReferenceDependentPotential(body b: Int, moles: Double, regions: [Double],
                                              positions: [Vec2]) throws -> Double {
        guard let local = localFills[b], let gasCell = gas.cell(b), gasCell.onMolePath,
              regions.count == local.map.regionCount else { throw WorldLocalFillError.invalidLedgerReference }
        let fillMap = pieceMap(b)
        let target = fillMap.state(moles: moles).targetArea
        let triangles = local.map.materialTriangleFill(regions, target: target,
            diagnosticQuadraticArea: ProcessInfo.processInfo.environment["P3LF_Q82_FAST_TRIANGLE_ROOT"] == "1")
        guard triangles.bracketOK, triangles.residualRelative <= 1e-12 else {
            throw WorldLocalFillError.invalidLedgerReference
        }
        var probe = bodies[b].kernel
        probe.setFill(fillMap.fill(forMoles: moles))
        let setReferenceStarted = ProcessInfo.processInfo.systemUptime
        try probe.setLocalInflationTriangleFills(triangles.fills, mode: configuration.inflationReferenceMode)
        if ProcessInfo.processInfo.environment["P3LF_Q82_TIMING"] == "1" {
            print("Q82_FILL_TIMING stage=set_local_triangle_fills seconds=\(ProcessInfo.processInfo.systemUptime - setReferenceStarted)")
        }
        probe.configureSoftness(materialScale: softness[b].materialScale, frozenMix: softness[b].frozenMix,
                                snapshot: softness[b].snapshot, gasAreaGoal: target)
        let energyStarted = ProcessInfo.processInfo.systemUptime
        let value = probe.localFillReferenceDependentEnergy(positions: positions,
            areaCoupling: configuration.areaCoupling, shapeEnergy: configuration.shapeEnergy)
        if ProcessInfo.processInfo.environment["P3LF_Q82_TIMING"] == "1" {
            print("Q82_FILL_TIMING stage=energy_evaluation seconds=\(ProcessInfo.processInfo.systemUptime - energyStarted)")
        }
        guard value.isFinite else { throw WorldLocalFillError.invalidLedgerReference }
        return value
    }

    /// Evaluate only the conservative body terms that move with the local material reference at fixed accepted x.
    func localFillPotential(body b: Int, moles: Double, regions: [Double],
                            positions: [Vec2], h: Double) throws -> Double {
        guard let local = localFills[b], let gasCell = gas.cell(b),
              regions.count == local.map.regionCount else { throw WorldLocalFillError.invalidLedgerReference }
        let fillMap = pieceMap(b)
        let target = fillMap.state(moles: moles).targetArea
        let triangles = local.map.materialTriangleFill(regions, target: target)
        guard triangles.bracketOK, triangles.residualRelative <= 1e-12 else {
            throw WorldLocalFillError.invalidLedgerReference
        }
        var probe = bodies[b].kernel
        probe.setGrab(nil)
        probe.setFill(fillMap.fill(forMoles: moles))
        try probe.setLocalInflationTriangleFills(triangles.fills, mode: configuration.inflationReferenceMode)
        probe.configureSoftness(materialScale: softness[b].materialScale, frozenMix: softness[b].frozenMix,
                                snapshot: softness[b].snapshot, gasAreaGoal: target)
        var dofByParticle = Array(repeating: -1, count: probe.state.positions.count)
        var dofCount = 0
        for particle in dofByParticle.indices where probe.state.inverseMasses[particle] > 0.0 {
            dofByParticle[particle] = dofCount
            dofCount += 2
        }
        let energy = probe.makeGlobalEnergySystem(
            positions: positions, inertialTarget: positions, substepStart: positions, h: h,
            dofByParticle: dofByParticle, dofCount: dofCount,
            areaCoupling: configuration.areaCoupling, selfContact: .disabled, selfContactKappas: nil,
            shapeEnergy: configuration.shapeEnergy, includeDrag: false
        ).energy
        guard gasCell.onMolePath, energy.isFinite else { throw WorldLocalFillError.invalidLedgerReference }
        return energy
    }

    /// Decision 277's end-point mole derivative follows (n0,d0)->(n1,d0), where d=f-Phi(n).
    /// The remaining (n1,d0)->(n1,d1) material-reference jump is booked exactly at the accepted x1.
    func localFillInputWork(from start: World, x1: [[Vec2]], h: Double,
                            inputs: [WorldGasPieceInput?], bodyIndices: [Int]? = nil) throws -> WorldLocalFillWork {
        var result = WorldLocalFillWork()
        for b in bodyIndices ?? Array(bodies.indices) {
            guard let prior = start.localFills[b], let current = localFills[b],
                  let priorGas = start.gas.cell(b) else { continue }
            let n0 = priorGas.moles
            let n1 = n0 + (inputs[b]?.total ?? 0.0)
            // An empty cell is a valid endpoint of toEmpty and a valid start for later inflation. The
            // finite-difference stencil below stays nonnegative because its step is at most half |n1-n0|.
            guard n0.isFinite, n1.isFinite, n0 >= 0.0, n1 >= 0.0,
                  prior.state.fill.count == current.map.regionCount,
                  current.state.fill.count == current.map.regionCount else {
                throw WorldLocalFillError.invalidLedgerReference
            }
            let phi0 = priorGas.map.fill(forMoles: n0)
            let offset = prior.state.fill.map { $0 - phi0 }
            func fixedRegions(_ n: Double) -> [Double] {
                let phi = pieceMap(b).fill(forMoles: n)
                return offset.map { min(max(phi + $0, 0.0), 1.0) }
            }
            let fixedAtEnd = fixedRegions(n1)
            let endEnergy = try localFillPotential(body: b, moles: n1, regions: fixedAtEnd,
                                                   positions: x1[b], h: h)
            if n1 != n0 {
                let d = (n1 > n0 ? 1.0 : -1.0)
                    * min(World.moleDerivativeStep * priorGas.standardMoles, 0.5 * abs(n1 - n0))
                let e2 = try localFillPotential(body: b, moles: n1 - d, regions: fixedRegions(n1 - d),
                                                positions: x1[b], h: h)
                let e3 = try localFillPotential(body: b, moles: n1 - 2.0 * d, regions: fixedRegions(n1 - 2.0 * d),
                                                positions: x1[b], h: h)
                result.gas += (3.0 * (endEnergy - e2) - (e2 - e3)) / (2.0 * d) * (n1 - n0)
            }
            if current.state.fill != fixedAtEnd {
                let committedEnergy = try localFillPotential(body: b, moles: n1, regions: current.state.fill,
                                                               positions: x1[b], h: h)
                result.event += committedEnergy - endEnergy
            }
        }
        return result
    }
}
#endif

extension World {
    /// Opt-in for the local-fill integration gate. Product scenes do not call this until regional flow, local reference
    /// work and the accepted neck-chain assets have all passed their physical gates.
    mutating func enableLocalFill(_ map: P3LocalFillMap, body: Int,
                                  objectiveMaterialDamping: Bool = false) throws {
        guard bodies.indices.contains(body), localFills[body] == nil else { throw WorldLocalFillError.invalidBody }
        guard let cell = gas.cell(body), cell.liquidVolume == 0 else { throw WorldLocalFillError.missingGas }
        let kernel = bodies[body].kernel
        guard let geometry = kernel.reference.inflationReferenceGeometry,
              map.mesh.vertexCount == kernel.state.positions.count,
              geometry.normalPositions.count == map.mesh.vertexCount,
              map.mesh.triangles.count == kernel.reference.triangleConstraints.count,
              zip(map.mesh.normal, geometry.normalPositions).allSatisfy({ ($0.0 - $0.1).length <= 1e-8 }),
              zip(map.mesh.triangles, kernel.reference.triangleConstraints).allSatisfy({ pair in
                  Set(pair.0) == Set([pair.1.i0, pair.1.i1, pair.1.i2])
              }) else { throw WorldLocalFillError.incompatibleMesh }
        let fill = kernel.fill
        let target = cell.map.state(moles: cell.moles).targetArea
        let area = map.totalArea.area(at: fill)
        guard target.isFinite, target > 0, abs(area - target) <= target * 1e-6 else {
            throw WorldLocalFillError.incompatibleArea
        }
        let initialState = map.uniformState(fill: fill)
        let initialTriangles = map.materialTriangleFill(initialState.fill, target: target)
        guard initialTriangles.bracketOK, initialTriangles.residualRelative <= 1e-12 else {
            throw WorldLocalFillError.invalidLedgerReference
        }
        var localKernel = bodies[body].kernel
        localKernel.objectiveLocalMaterialDamping = objectiveMaterialDamping
        try localKernel.setLocalInflationTriangleFills(initialTriangles.fills,
                                                        mode: configuration.inflationReferenceMode)
        localKernel.configureSoftness(materialScale: softness[body].materialScale,
                                      frozenMix: softness[body].frozenMix,
                                      snapshot: softness[body].snapshot, gasAreaGoal: target)
        localKernel.updateActiveInflationReference(mode: configuration.inflationReferenceMode)
        setLocalFillInitialKernel(localKernel, body: body)
        let slider = 50.0
        localFills[body] = WorldLocalFillCell(map: map, state: initialState,
                                              baseNeckMultiplier: map.setting.neckMultiplier,
                                              appliedNeckSlider: slider, appliedGlobalSoftness: softness[body].value)
    }

    /// Apply the historical per-balloon Q71 timing value to this experimental law, not the current product
    /// load-response neck-softness contract. The operation changes only the
    /// neck law; endpoint geometry and committed regional history remain intact. Product scenes must call this only
    /// for a registered local-fill body. The scalar-fill production path has no Q71 physical effect.
    mutating func setLocalFillNeckSoftness(_ slider: Double, body: Int) throws {
        guard localFills.indices.contains(body), slider.isFinite, (0.0...100.0).contains(slider),
              var cell = localFills[body] else { throw WorldLocalFillError.invalidBody }
        let globalSoftness = softness[body].value
        guard slider != cell.appliedNeckSlider || globalSoftness != cell.appliedGlobalSoftness else { return }
        var setting = cell.map.setting
        setting.neckMultiplier = cell.baseNeckMultiplier * P3NeckSoftness.timingMultiplier(
            slider: slider, globalSoftness: globalSoftness)
        let map = try P3LocalFillMap(partition: cell.map.partition, setting: setting,
                                     parameters: cell.map.parameters, variant: cell.map.variant)
        cell.map = map
        cell.appliedNeckSlider = slider
        cell.appliedGlobalSoftness = globalSoftness
        localFills[body] = cell
    }

    /// Experimental source selector. A product scene may change this only on its copied candidate World so a failed
    /// physical frame cannot publish the selector ahead of its gas and regional state.
    mutating func setLocalFillPlacement(inflate: WorldLocalFillPlacement, deflate: WorldLocalFillPlacement,
                                        cursorPoint: Vec2?, body: Int) throws {
        guard localFills.indices.contains(body), var cell = localFills[body],
              cursorPoint?.isFinite ?? true else { throw WorldLocalFillError.invalidBody }
        cell.inflatePlacement = inflate
        cell.deflatePlacement = deflate
        cell.cursorPoint = cursorPoint
        localFills[body] = cell
    }
}
