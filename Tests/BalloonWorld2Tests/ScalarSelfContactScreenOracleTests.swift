import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class ScalarSelfContactScreenOracleTests: XCTestCase {
    private func exact(_ a: Any, _ b: Any, path: String = "root", file: StaticString = #filePath, line: UInt = #line) {
        if let x = a as? Double, let y = b as? Double { XCTAssertEqual(x.bitPattern, y.bitPattern, path, file: file, line: line); return }
        if let x = a as? Int, let y = b as? Int { XCTAssertEqual(x, y, path, file: file, line: line); return }
        if let x = a as? Bool, let y = b as? Bool { XCTAssertEqual(x, y, path, file: file, line: line); return }
        let x = Mirror(reflecting: a), y = Mirror(reflecting: b)
        XCTAssertEqual(String(reflecting: x.subjectType), String(reflecting: y.subjectType), path, file: file, line: line)
        XCTAssertEqual(x.children.count, y.children.count, path, file: file, line: line)
        if x.children.isEmpty && y.children.isEmpty { XCTAssertEqual(String(reflecting: a), String(reflecting: b), path, file: file, line: line); return }
        for (i, pair) in zip(x.children, y.children).enumerated() { XCTAssertEqual(pair.0.label, pair.1.label, path, file: file, line: line); exact(pair.0.value, pair.1.value, path: "\(path).\(i)", file: file, line: line) }
    }
    func testDistanceScalarAgainstUnmodifiedPublicMethod() {
        let values: [Double] = [0, -0.0, 1, -1, Double.leastNonzeroMagnitude, Double.leastNormalMagnitude, 1e-150, 1e150, Double.greatestFiniteMagnitude, .infinity, -.infinity, .nan]
        let fixed = [(Vec2(x: 0, y: 1), Vec2(x: -1, y: 0), Vec2(x: 1, y: 0)), (Vec2(x: -2, y: 1), Vec2(x: -1, y: 0), Vec2(x: 1, y: 0)), (Vec2(x: 2, y: 1), Vec2(x: -1, y: 0), Vec2(x: 1, y: 0)), (Vec2.zero, Vec2.zero, Vec2.zero)]
        var cases = fixed
        let h = SelfContactBarrier.activationDistance
        for gap in [h.nextDown, h, h.nextUp, Double.leastNonzeroMagnitude, 0.0, -0.0] { cases.append((Vec2(x: 0.5, y: gap), Vec2.zero, Vec2(x: 1, y: 0))) }
        cases.append((Vec2.zero, Vec2.zero, Vec2(x: 1, y: 0)))
        cases.append((Vec2(x: 1, y: 0), Vec2.zero, Vec2(x: 1, y: 0)))
        cases.append((Vec2(x: 5, y: 5), Vec2(x: 10, y: 10), Vec2(x: 10, y: 10)))
        for x in values { for y in values { cases.append((Vec2(x: x, y: y), Vec2(x: 0, y: 0), Vec2(x: 1, y: 0))); cases.append((Vec2(x: 0.5, y: 1e-5), Vec2(x: x, y: y), Vec2(x: 1, y: 0))) } }
        for (q, a, b) in cases {
            let full = SelfContactBarrier.pointEdgeDistance(vertex: q, edge0: a, edge1: b)
            let scalar = SelfContactBarrier.pointEdgeDistanceScalar(vertex: q, edge0: a, edge1: b)
            XCTAssertEqual(full == nil, scalar == nil)
            if let full, let scalar { exact(full.distance, scalar.distance); exact(full.edgeParameter, scalar.edgeParameter) }
        }
    }
    func testFullContactFieldsEveryProductMeshAndTrial() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for shape in ["round", "heart", "bunny", "donut", "notes", "treble", "rabbit-cookie"] {
            let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape).balloonmesh")))
            let kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
            let start = kernel.state.positions
            let maps = [Array(start.indices).map { 2 * $0 }, Array(start.indices).map { $0 % 3 == 0 ? -1 : 2 * $0 }]
            for scale in [0.0, 0.00001, 0.001] { for dofs in maps { for scalarOnly in [false, true] {
                var positions = start
                for i in positions.indices { positions[i] += Vec2(x: scale * sin(Double(i)), y: scale * cos(Double(i))) }
                let a = BoundaryIntegratedContact.evaluate(positions: positions, restPositions: kernel.reference.restPositions, rings: kernel.reference.rings, shearModulusMu2D: kernel.reference.triangleConstraints[0].shearModulusMu2D, dofByParticle: dofs, dofCount: 2 * start.count, energyOnly: scalarOnly, distanceScreening: false)
                let b = BoundaryIntegratedContact.evaluate(positions: positions, restPositions: kernel.reference.restPositions, rings: kernel.reference.rings, shearModulusMu2D: kernel.reference.triangleConstraints[0].shearModulusMu2D, dofByParticle: dofs, dofCount: 2 * start.count, energyOnly: scalarOnly, distanceScreening: true)
                exact(a, b)
            } } }
        }
    }
    func testActivePEAndPPFixturesHaveNonemptyExactContactFields() {
        // These are method-level graph fixtures, not claims of valid material/world geometry.
        let h = SelfContactBarrier.activationDistance
        let corners = [Vec2(x: 0, y: 0), Vec2(x: 1, y: 0), Vec2(x: 1, y: 1), Vec2(x: 0, y: 1)]
        let target = BoundaryIntegratedContact.TargetGraph(rings: [Ring(indices: [0, 1, 2, 3], role: .outer)], particleCount: 5)
        for (name, q) in [("PE", Vec2(x: 0.5, y: -0.5 * h)), ("PE_PP", Vec2(x: 0.3 * h, y: 0.3 * h))] {
            let positions = corners + [q]
            let dofs = Array(positions.indices).map { 2 * $0 }
            let active = target.edges.filter { edge in
                SelfContactBarrier.pointEdgeDistance(vertex: q, edge0: positions[edge.a], edge1: positions[edge.b])!.distance < h
            }
            XCTAssertEqual(active.count, name == "PE" ? 1 : 2)
            if name == "PE_PP" { XCTAssertGreaterThan((q - positions[0]).length, 0); XCTAssertLessThan((q - positions[0]).length, h) }
            func evaluate(screen: Bool, scalar: Bool) -> BoundaryIntegratedContribution {
                BoundaryIntegratedContact.evaluate(positions: positions, sources: [4], kappas: [1.0], target: target, dofByParticle: dofs, dofCount: 10, energyOnly: scalar, distanceScreening: screen)
            }
            let baseline = evaluate(screen: false, scalar: false)
            let optimized = evaluate(screen: true, scalar: false)
            XCTAssertTrue(baseline.energy.isFinite, name)
            XCTAssertGreaterThan(baseline.energy, 0, name)
            XCTAssertFalse(baseline.rows.isEmpty, name)
            exact(baseline, optimized, path: name)
            let scalarBaseline = evaluate(screen: false, scalar: true)
            let scalarOptimized = evaluate(screen: true, scalar: true)
            exact(scalarBaseline, scalarOptimized, path: name + ".scalar")
            exact(baseline.energy, scalarBaseline.energy, path: name + ".fullScalar")
        }
    }

}
