import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class LocalFillMaterialReferenceTests: XCTestCase {
    private func roundKernel() throws -> Kernel {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        return try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
    }

    func testUniformLocalReferenceAndClearPreserveScalarReference() throws {
        var baseline = try roundKernel()
        baseline.setFill(0.63)
        baseline.updateActiveInflationReference()
        let ordinaryArea = baseline.areaGoal
        let ordinaryStrain = baseline.materialStrainEnergyDensity(shapeEnergy: .scaleInvariantShear)
        var local = baseline
        let geometry = try XCTUnwrap(local.reference.inflationReferenceGeometry)
        try local.setLocalInflationReferencePositions(geometry.positions(at: local.fill))
        XCTAssertEqual(local.areaGoal, ordinaryArea)
        XCTAssertEqual(local.materialStrainEnergyDensity(shapeEnergy: .scaleInvariantShear), ordinaryStrain)
        try local.setLocalInflationReferencePositions(nil)
        XCTAssertEqual(local.areaGoal, ordinaryArea)
        XCTAssertEqual(local.materialStrainEnergyDensity(shapeEnergy: .scaleInvariantShear), ordinaryStrain)
    }

    func testEmbeddedLocalReferenceChangesAreaAndRejectsInversionAtomically() throws {
        var kernel = try roundKernel()
        kernel.setFill(0.5)
        kernel.updateActiveInflationReference()
        let ordinaryArea = kernel.areaGoal
        let ordinaryStrain = kernel.materialStrainEnergyDensity(shapeEnergy: .scaleInvariantShear)
        let geometry = try XCTUnwrap(kernel.reference.inflationReferenceGeometry)
        let stretched = geometry.positions(at: 0.5).map { Vec2(x: $0.x * 1.01, y: $0.y) }
        try kernel.setLocalInflationReferencePositions(stretched)
        let changedArea = kernel.areaGoal
        let changedStrain = kernel.materialStrainEnergyDensity(shapeEnergy: .scaleInvariantShear)
        XCTAssertEqual(changedArea / ordinaryArea, 1.01, accuracy: 1e-10)
        XCTAssertGreaterThan(changedStrain, ordinaryStrain)

        var collapsed = stretched
        let firstTriangle = try XCTUnwrap(kernel.reference.triangleConstraints.first)
        collapsed[firstTriangle.i1] = collapsed[firstTriangle.i0]
        XCTAssertThrowsError(try kernel.setLocalInflationReferencePositions(collapsed))
        XCTAssertEqual(kernel.areaGoal, changedArea)
        XCTAssertEqual(kernel.materialStrainEnergyDensity(shapeEnergy: .scaleInvariantShear), changedStrain)
        kernel.setFill(0.6)
        kernel.updateActiveInflationReference()
        XCTAssertEqual(kernel.areaGoal,
                       kernel.reference.triangleAreaConstraints.reduce(0.0) {
                           $0 + $1.evaluate(positions: geometry.positions(at: 0.6)).signedArea
                       })
        kernel.setFill(0.5)
        kernel.updateActiveInflationReference()
        try kernel.setLocalInflationReferencePositions(nil)
        XCTAssertEqual(kernel.areaGoal, ordinaryArea)
        XCTAssertEqual(kernel.materialStrainEnergyDensity(shapeEnergy: .scaleInvariantShear), ordinaryStrain)
    }
}
