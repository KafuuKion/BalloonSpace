import XCTest
import Foundation
import BalloonCore
@testable import BalloonSpace

final class StartupPlacementTests: XCTestCase {
    private func loadBunny() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/meshes/bunny.balloonmesh"))
        return try BalloonMeshAsset.load(data)
    }

    private func worldBounds(_ bounds: BoardRect, at position: Vector2) -> BoardRect {
        BoardRect(x: bounds.x + position.x, y: bounds.y + position.y,
                  width: bounds.width, height: bounds.height)
    }

    func testAssetBoundsUsesScaledAsymmetricBunnyBoundaryMean() throws {
        let asset = try loadBunny()
        let scale = 1.7
        let points = asset.keyframes.standard.prefix(asset.vertexCount).map { $0 * scale }
        let mean = points.reduce(Vector2.zero, +) / Double(points.count)
        let centered = points.map { $0 - mean }
        let expectedMinX = try XCTUnwrap(centered.map(\.x).min())
        let expectedMaxX = try XCTUnwrap(centered.map(\.x).max())
        let expectedMinY = try XCTUnwrap(centered.map(\.y).min())
        let expectedMaxY = try XCTUnwrap(centered.map(\.y).max())

        let bounds = StartupPlacement.assetBounds(asset: asset, sizeScale: scale)
        XCTAssertEqual(bounds.minX, expectedMinX, accuracy: 1e-12)
        XCTAssertEqual(bounds.maxX, expectedMaxX, accuracy: 1e-12)
        XCTAssertEqual(bounds.minY, expectedMinY, accuracy: 1e-12)
        XCTAssertEqual(bounds.maxY, expectedMaxY, accuracy: 1e-12)
        XCTAssertGreaterThan(abs(bounds.center.x) + abs(bounds.center.y), 1e-5,
                             "非对称形状的AABB中心不应冒充顶点均值")
    }

    func testPlacementUsesOneRealDisplayAtNegativeOriginAndAvoidsConcaveGap() {
        let bounds = BoardRect(x: -0.2, y: -0.2, width: 0.4, height: 0.4)
        let displays = [
            DisplayRegion(id: 7, frame: BoardRect(x: -3.5, y: -2.0, width: 1.0, height: 1.0)),
            DisplayRegion(id: 2, frame: BoardRect(x: -2.4, y: -1.0, width: 1.0, height: 1.0))
        ]
        let inConcaveGap = Vector2(x: -2.5, y: -1.5)
        let result = StartupPlacement.choose(bounds: bounds, preferred: inConcaveGap, layer: .normal,
                                             layerIsExplicit: false, retreatDisabled: false,
                                             displays: displays, windows: [], occupied: [], index: 0)

        XCTAssertTrue(result.fits)
        let placed = worldBounds(bounds, at: result.position)
        XCTAssertTrue(displays.contains { contains($0.frame, rect: placed) }, "\(placed)")
        XCTAssertFalse(displays.contains { contains($0.frame, rect: worldBounds(bounds, at: inConcaveGap)) })
        let display = try! XCTUnwrap(displays.first { contains($0.frame, rect: placed) })
        XCTAssertGreaterThanOrEqual(placed.minX - display.frame.minX, StartupPlacement.clearance - 1e-12)
        XCTAssertGreaterThanOrEqual(placed.minY - display.frame.minY, StartupPlacement.clearance - 1e-12)
    }

    func testLegalPreferredPositionIsPreserved() {
        let bounds = BoardRect(x: -0.3, y: -0.1, width: 0.6, height: 0.2)
        let preferred = Vector2(x: -1.2, y: -0.7)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -2, y: -1, width: 4, height: 3))
        let windows = [WindowObstacle(id: 1, frame: BoardRect(x: 1, y: 1, width: 0.2, height: 0.2))]
        let occupied = [BoardRect(x: 1.2, y: 0.2, width: 0.3, height: 0.3)]

        let result = StartupPlacement.choose(bounds: bounds, preferred: preferred, layer: .normal,
                                             layerIsExplicit: false, retreatDisabled: false,
                                             displays: [display], windows: windows,
                                             occupied: occupied, index: 11)
        XCTAssertTrue(result.fits)
        XCTAssertEqual(result.position, preferred)
        XCTAssertEqual(result.layer, .normal)
    }

    func testNonFinitePreferredPositionIsIgnored() {
        let bounds = BoardRect(x: -0.1, y: -0.1, width: 0.2, height: 0.2)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let result = StartupPlacement.choose(bounds: bounds,
                                             preferred: Vector2(x: .infinity, y: .nan),
                                             layer: .normal, layerIsExplicit: false,
                                             retreatDisabled: false, displays: [display],
                                             windows: [], occupied: [], index: 0)

        XCTAssertTrue(result.fits)
        XCTAssertTrue(result.position.x.isFinite && result.position.y.isFinite)
    }

    func testFullNormalWindowFallsBackBehindWhenRetreatIsAllowed() {
        let bounds = BoardRect(x: -0.1, y: -0.1, width: 0.2, height: 0.2)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1, height: 1))
        let window = WindowObstacle(id: 4, frame: display.frame, layer: .normal)
        let occupiedBehind = [BoardRect(x: 0.001, y: 0.001, width: 0.2, height: 0.2)]

        let result = StartupPlacement.choose(bounds: bounds, preferred: nil, layer: .normal,
                                             layerIsExplicit: false, retreatDisabled: false,
                                             displays: [display], windows: [window],
                                             occupied: occupiedBehind, index: 0)
        XCTAssertTrue(result.fits)
        XCTAssertEqual(result.layer, .behind)
        let placed = worldBounds(bounds, at: result.position)
        XCTAssertTrue(contains(display.frame, rect: placed))
        XCTAssertFalse(placed.expanded(by: StartupPlacement.clearance).intersects(occupiedBehind[0]))
    }

    func testOccupiedAABBsAreAvoidedWithClearance() {
        let bounds = BoardRect(x: -0.15, y: -0.15, width: 0.3, height: 0.3)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let occupied = [BoardRect(x: -0.15, y: -0.15, width: 0.3, height: 0.3)]
        let result = StartupPlacement.choose(bounds: bounds, preferred: .zero, layer: .normal,
                                             layerIsExplicit: false, retreatDisabled: false,
                                             displays: [display], windows: [], occupied: occupied, index: 0)
        let placed = worldBounds(bounds, at: result.position)

        XCTAssertTrue(result.fits)
        XCTAssertFalse(placed.expanded(by: StartupPlacement.clearance).intersects(occupied[0]))
    }

    func testImpossibleBoundsReturnClosestScreenCenterAndFitsFalse() {
        let bounds = BoardRect(x: -0.4, y: -0.3, width: 0.8, height: 0.6)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -4, y: 2, width: 0.5, height: 0.4))
        let result = StartupPlacement.choose(bounds: bounds, preferred: Vector2(x: 20, y: -20), layer: .normal,
                                             layerIsExplicit: false, retreatDisabled: false,
                                             displays: [display], windows: [], occupied: [], index: 0)

        XCTAssertFalse(result.fits)
        let placed = worldBounds(bounds, at: result.position)
        XCTAssertEqual(placed.center.x, display.frame.center.x, accuracy: 1e-12)
        XCTAssertEqual(placed.center.y, display.frame.center.y, accuracy: 1e-12)
    }

    func testExplicitLayersAndRetreatDisabledAreRespected() {
        let bounds = BoardRect(x: -0.1, y: -0.1, width: 0.2, height: 0.2)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1, height: 1))
        let normalWindow = WindowObstacle(id: 4, frame: display.frame, layer: .normal)

        let explicitFront = StartupPlacement.choose(bounds: bounds, preferred: nil, layer: .front,
                                                    layerIsExplicit: true, retreatDisabled: false,
                                                    displays: [display], windows: [normalWindow], occupied: [], index: 0)
        XCTAssertTrue(explicitFront.fits)
        XCTAssertEqual(explicitFront.layer, .front)

        let explicitBehind = StartupPlacement.choose(bounds: bounds, preferred: nil, layer: .behind,
                                                     layerIsExplicit: true, retreatDisabled: false,
                                                     displays: [display], windows: [normalWindow], occupied: [], index: 0)
        XCTAssertTrue(explicitBehind.fits)
        XCTAssertEqual(explicitBehind.layer, .behind)

        let noRetreat = StartupPlacement.choose(bounds: bounds, preferred: nil, layer: .normal,
                                                layerIsExplicit: false, retreatDisabled: true,
                                                displays: [display], windows: [normalWindow], occupied: [], index: 0)
        XCTAssertFalse(noRetreat.fits)
        XCTAssertEqual(noRetreat.layer, .normal)
    }

    func testDockCrossLayerPreferredPositionIsRelocatedButOrdinaryWindowIsExcluded() {
        let bounds = BoardRect(x: -0.1, y: -0.1, width: 0.2, height: 0.2)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let frame = BoardRect(x: -0.2, y: -0.2, width: 0.4, height: 0.4)
        let dock = WindowObstacle(id: 44, frame: frame, blocksAllBalloonLayers: true)
        let ordinary = WindowObstacle(id: 44, frame: frame)
        for layer in [BalloonLayer.behind, .front] {
            let relocated = StartupPlacement.choose(bounds: bounds, preferred: .zero, layer: layer,
                layerIsExplicit: true, retreatDisabled: false, displays: [display], windows: [dock], occupied: [], index: 0)
            XCTAssertTrue(relocated.fits)
            XCTAssertEqual(relocated.layer, layer)
            XCTAssertNotEqual(relocated.position, .zero)
            XCTAssertFalse(worldBounds(bounds, at: relocated.position).expanded(by: StartupPlacement.clearance).intersects(frame))
            let unchanged = StartupPlacement.choose(bounds: bounds, preferred: .zero, layer: layer,
                layerIsExplicit: true, retreatDisabled: false, displays: [display], windows: [ordinary], occupied: [], index: 0)
            XCTAssertTrue(unchanged.fits)
            XCTAssertEqual(unchanged.layer, layer)
            XCTAssertEqual(unchanged.position, .zero)
        }
    }

    func testNormalFallbackBehindStillAvoidsDockAllLayerBounds() {
        let bounds = BoardRect(x: -0.1, y: -0.1, width: 0.2, height: 0.2)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1, height: 1))
        let dockFrame = BoardRect(x: 0, y: 0, width: 1, height: 0.3)
        let windows = [WindowObstacle(id: 4, frame: display.frame), WindowObstacle(id: 44, frame: dockFrame, blocksAllBalloonLayers: true)]
        let result = StartupPlacement.choose(bounds: bounds, preferred: Vector2(x: 0.5, y: 0.15), layer: .normal,
            layerIsExplicit: false, retreatDisabled: false, displays: [display], windows: windows, occupied: [], index: 0)
        XCTAssertTrue(result.fits)
        XCTAssertEqual(result.layer, .behind)
        XCTAssertFalse(worldBounds(bounds, at: result.position).expanded(by: StartupPlacement.clearance).intersects(dockFrame))
    }

    private func contains(_ frame: BoardRect, rect: BoardRect) -> Bool {
        rect.minX >= frame.minX + StartupPlacement.clearance
            && rect.maxX <= frame.maxX - StartupPlacement.clearance
            && rect.minY >= frame.minY + StartupPlacement.clearance
            && rect.maxY <= frame.maxY - StartupPlacement.clearance
    }
}
