import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

/// Isolated Q82 diagnostic: compare decision 277's endpoint mole-work approximation with the exact
/// fixed-x1 material-potential change for one committed charge frame and one discharge frame.
final class WorldLocalFillGasWorkDiagnosticTests: XCTestCase {
    private struct Supplement: Decodable { let maxNeckDisplacement: [Vector2] }

    private func fixture() throws -> (BalloonMeshAsset, P3LocalFillMap) {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = root.appendingPathComponent("data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets")
        let data = try Data(contentsOf: directory.appendingPathComponent("notes.balloonmesh"))
        let asset = try BalloonMeshAsset.load(data)
        let sidecar = try JSONDecoder().decode(P3LFAssetAdapter.Sidecar.self,
            from: Data(contentsOf: directory.appendingPathComponent("notes.ssf.json")))
        let displacement = try JSONDecoder().decode(Supplement.self, from: data).maxNeckDisplacement
        let mesh = try P3LFAssetAdapter.make(asset: asset, sidecar: sidecar, maxNeckDisplacement: displacement)
        var variant = P3LFVariant()
        variant.q82ConservativeTransport = true
        let map = try P3LocalFillMap(partition: P3LFPartition.make(mesh: mesh),
                                     setting: P3LFSetting(.kappa), variant: variant)
        return (asset, map)
    }

    private func world(asset: BalloonMeshAsset) throws -> World {
        let kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        configuration.diagnostics.ledger = true
        var result = try World(bodies: [kernel], configuration: configuration)
        var gas = WorldGasSettings()
        gas.singlePuffSmoothingDuration = 0
        gas.singleInflateVolume = 1e-6
        gas.singleDeflateVolume = 1e-6
        gas.overInflationRecoverySlider = 0
        result.setGasSettings(gas)
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        result.registerGas(body: 0, registration: try WorldGasRegistration.make(file: file), tied: true, molePath: true)
        return result
    }

    private func kinetic(_ value: World) -> Double {
        value.bodies.reduce(0.0) { total, body in
            let state = body.kernel.state
            return total + state.velocities.indices.reduce(0.0) { sum, i in
                let inverseMass = state.inverseMasses[i]
                return sum + (inverseMass > 0.0 ? 0.5 * state.velocities[i].lengthSquared / inverseMass : 0.0)
            }
        }
    }

    private func recordFrame(label: String, before: World, after: World,
                             piece: WorldSegmentDiagnostic, h: Double) throws {
        let n0 = try XCTUnwrap(before.gas.cell(0)).moles
        let n1 = try XCTUnwrap(after.gas.cell(0)).moles
        let prior = try XCTUnwrap(before.localFills[0])
        let endMap = try XCTUnwrap(after.gas.cell(0)).map
        let x1 = after.bodies[0].kernel.state.positions
        let priorRegions = prior.state.fill
        let phi0 = try XCTUnwrap(before.gas.cell(0)).map.fill(forMoles: n0)
        let offsets = priorRegions.map { $0 - phi0 }
        func fixed(_ moles: Double) -> [Double] {
            let phi = endMap.fill(forMoles: moles)
            return offsets.map { min(max(phi + $0, 0.0), 1.0) }
        }
        let exactStart = try after.localFillPotential(body: 0, moles: n0, regions: fixed(n0), positions: x1, h: h)
        let exactEnd = try after.localFillPotential(body: 0, moles: n1, regions: fixed(n1), positions: x1, h: h)
        let exactChange = exactEnd - exactStart
        let approximationError = exactChange - piece.gasInputWork
        let startStored = before.storedEnergy(positions: before.bodies.map(\.kernel.state.positions))
        let endStored = after.storedEnergy(positions: after.bodies.map(\.kernel.state.positions))
        let deltaKinetic = kinetic(after) - kinetic(before)
        let residual = deltaKinetic + endStored - startStored + piece.ledgerDissipation - piece.ledgerInput
        let magnitude = abs(deltaKinetic) + abs(endStored - startStored)
            + abs(piece.ledgerDissipation) + abs(piece.ledgerInput)
        let explainedShare = abs(residual) > 1e-30 ? approximationError / residual : .nan
        print("Q82_GAS_WORK label=\(label) n0=\(n0) n1=\(n1) deltaN=\(n1-n0) gasInputWork=\(piece.gasInputWork) exactFixedX1Change=\(exactChange) approximationError=\(approximationError) eventWork=\(piece.localFillEventWork) ledgerInput=\(piece.ledgerInput) ledgerResidual=\(residual) residualRatio=\(abs(residual)/max(magnitude,1e-30)) explainedSignedShare=\(explainedShare) residualAfterExactCorrection=\(residual-approximationError)")
    }

    func testOneFrameChargeAndDischargeGasWorkAgainstExactFixedPositionPotential() throws {
        let (asset, map) = try fixture()
        let h = 1.0 / 240.0
        var chargeBase = try world(asset: asset)
        try chargeBase.enableLocalFill(map, body: 0)
        let chargeBefore = chargeBase
        chargeBase.gasInflateOnce(body: 0)
        guard case .committed(let chargePiece) = chargeBase.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("Q82 diagnostic charge frame did not commit")
        }
        XCTAssertGreaterThan(try XCTUnwrap(chargeBase.gas.cell(0)).moles,
                             try XCTUnwrap(chargeBefore.gas.cell(0)).moles)
        try recordFrame(label: "charge", before: chargeBefore, after: chargeBase, piece: chargePiece, h: h)

        let dischargeBefore = chargeBase
        var discharge = dischargeBefore
        discharge.gasDeflateOnce(body: 0)
        guard case .committed(let dischargePiece) = discharge.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("Q82 diagnostic discharge frame did not commit")
        }
        XCTAssertLessThan(try XCTUnwrap(discharge.gas.cell(0)).moles,
                          try XCTUnwrap(dischargeBefore.gas.cell(0)).moles)
        try recordFrame(label: "discharge", before: dischargeBefore, after: discharge,
                        piece: dischargePiece, h: h)
    }
}
