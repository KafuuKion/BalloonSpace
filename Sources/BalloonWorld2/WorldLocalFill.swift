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
    func materialTriangleFill(_ regions: [Double], target: Double) -> WorldLocalTriangleFill {
        let vertex = baseVertexFills(regions)
        let baseline = mesh.triangles.map { ($0.reduce(0.0) { $0 + vertex[$1] }) / 3.0 }
        func bounded(_ f: Double) -> Double { min(max(f, 0.0), 1.0) }
        func area(_ shift: Double) -> Double {
            mesh.triangles.enumerated().reduce(0.0) { total, pair in
                let fill = bounded(baseline[pair.offset] + shift)
                let t = pair.element
                let a = mesh.rawPosition(t[0], fill: fill)
                let b = mesh.rawPosition(t[1], fill: fill)
                let c = mesh.rawPosition(t[2], fill: fill)
                return total + 0.5 * Vec2.cross(b - a, c - a)
            }
        }
        var lo = -1.0, hi = 1.0
        let bracketOK = target.isFinite && area(lo) <= target && area(hi) >= target
        if bracketOK {
            for _ in 0..<100 {
                let mid = 0.5 * (lo + hi)
                if mid <= lo || mid >= hi { break }
                if area(mid) < target { lo = mid } else { hi = mid }
            }
        }
        let delta = abs(area(lo) - target) <= abs(area(hi) - target) ? lo : hi
        let fills = baseline.map { bounded($0 + delta) }
        return WorldLocalTriangleFill(fills: fills, delta: delta,
                                      residualRelative: abs(area(delta) - target) / max(target, 1e-300),
                                      bracketOK: bracketOK)
    }
}

enum WorldLocalFillError: Error, Equatable {
    case invalidBody
    case missingGas
    case unsupportedLedger
    case incompatibleMesh
    case incompatibleArea
}

extension World {
    /// Opt-in for the local-fill integration gate. Product scenes do not call this until regional flow, local reference
    /// work and the accepted neck-chain assets have all passed their physical gates.
    mutating func enableLocalFill(_ map: P3LocalFillMap, body: Int) throws {
        guard bodies.indices.contains(body), localFills[body] == nil else { throw WorldLocalFillError.invalidBody }
        guard let cell = gas.cell(body), cell.liquidVolume == 0 else { throw WorldLocalFillError.missingGas }
        guard !configuration.diagnostics.ledger else { throw WorldLocalFillError.unsupportedLedger }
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
        let slider = 50.0
        localFills[body] = WorldLocalFillCell(map: map, state: map.uniformState(fill: fill),
                                              baseNeckMultiplier: map.setting.neckMultiplier,
                                              appliedNeckSlider: slider, appliedGlobalSoftness: softness[body].value)
    }

    /// Apply a per-balloon Q71 timing value to this experimental local-fill law. The operation changes only the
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
