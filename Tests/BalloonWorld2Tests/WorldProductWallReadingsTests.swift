import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class WorldProductWallReadingsTests: XCTestCase {
    func testAdmittedDisplayWallNormalSurvivesDisabledDiagnostics() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh"))
        let asset = try BalloonMeshAsset.load(data)
        let kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let outline = kernel.state.positions.prefix(asset.vertexCount)
        let left = outline.map(\.x).min()!
        let right = outline.map(\.x).max()!
        let gap = SelfContactBarrier.activationDistance * 0.5
        var settings = PhysicsSettings()
        settings.gravity = 0
        let unbounded = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        let sceneOutline = unbounded.snapshot().bodies[0].boundaryPositions
        let sceneLeft = sceneOutline.map(\.x).min()!
        let sceneRight = sceneOutline.map(\.x).max()!
        let sceneBottom = sceneOutline.map(\.y).min()!
        let sceneTop = sceneOutline.map(\.y).max()!
        let display = DisplayRegion(id: 7, frame: BoardRect(x: sceneLeft - gap, y: sceneBottom - 0.1,
                                                              width: sceneRight - sceneLeft + gap + 0.1,
                                                              height: sceneTop - sceneBottom + 0.2))
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings,
                                         obstacles: ObstacleSnapshot(displays: [display]))
        // Runtime display walls start deferred; the first legal physical step admits them.
        XCTAssertTrue(scene.snapshot().bodies[0].contactNormals.isEmpty)
        let normals = try scene.step(realElapsed: 1.0 / 240.0).bodies[0].contactNormals
        XCTAssertFalse(normals.isEmpty)
        XCTAssertTrue(normals.allSatisfy { $0.windowID == nil && $0.normal.x > 0.99 })

        var config = WorldConfiguration()
        config.wallPlanes = [WorldHalfPlane(normal: Vec2(x: 1, y: 0), offset: left - gap)]
        var withDiagnostics = try World(bodies: [kernel], configuration: config)
        config.diagnostics = .none
        var withoutDiagnostics = try World(bodies: [kernel], configuration: config)
        XCTAssertEqual(withDiagnostics.productBodyReadings(windowIDs: []),
                       withoutDiagnostics.productBodyReadings(windowIDs: []))
        XCTAssertEqual(normals.map(\.windowID),
                       withoutDiagnostics.productBodyReadings(windowIDs: [])[0].contactNormals.map(\.windowID))
        let first = withDiagnostics.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
        let second = withoutDiagnostics.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
        XCTAssertNil(first.failure)
        XCTAssertNil(second.failure)
        XCTAssertEqual(withDiagnostics.bodies[0].kernel.state.positions,
                       withoutDiagnostics.bodies[0].kernel.state.positions)
        XCTAssertEqual(withDiagnostics.productBodyReadings(windowIDs: []),
                       withoutDiagnostics.productBodyReadings(windowIDs: []))
    }
}
