import Foundation

/// Experimental Q82 material allocation for one registered gas body. The map is immutable; the regional state is
/// committed with the World trial so a rejected physical segment cannot advance its local inflation history.
struct WorldLocalFillCell: Sendable {
    let map: P3LocalFillMap
    var state: P3LocalFillState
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
        localFills[body] = WorldLocalFillCell(map: map, state: map.uniformState(fill: fill))
    }
}
