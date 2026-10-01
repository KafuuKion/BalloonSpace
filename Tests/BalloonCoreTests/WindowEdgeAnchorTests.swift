import XCTest
@testable import BalloonCore

final class WindowEdgeAnchorTests: XCTestCase {
    private let rect = BoardRect(x: 1, y: 2, width: 4, height: 6)

    func testNearestBoundaryForOutsideAndInsidePoints() throws {
        let cases: [(Vector2, WindowEdge, Double)] = [
            (.init(x: 0, y: 5), .left, 0.5), (.init(x: 6, y: 5), .right, 0.5),
            (.init(x: 3, y: 1), .bottom, 0.5), (.init(x: 3, y: 9), .top, 0.5),
            (.init(x: 1.2, y: 4), .left, 1.0 / 3.0), (.init(x: 3, y: 2.1), .bottom, 0.5)
        ]
        for (point, edge, t) in cases {
            let anchor = try XCTUnwrap(WindowEdgeAnchor.nearest(to: point, in: rect))
            XCTAssertEqual(anchor.edge, edge)
            XCTAssertEqual(anchor.t, t, accuracy: 1e-14)
        }
    }

    func testTieOrderAndCornerChoiceAreStable() {
        let square = BoardRect(x: 0, y: 0, width: 2, height: 2)
        XCTAssertEqual(WindowEdgeAnchor.nearest(to: .init(x: 1, y: 1), in: square), .init(edge: .left, t: 0.5))
        XCTAssertEqual(WindowEdgeAnchor.nearest(to: .init(x: 1.8, y: 0.2), in: square)?.edge, .right)
        for (point, edge, t) in [(Vector2(x: -1, y: -1), WindowEdge.left, 0.0),
                                  (.init(x: -1, y: 3), .left, 1.0),
                                  (.init(x: 3, y: -1), .right, 0.0),
                                  (.init(x: 3, y: 3), .right, 1.0)] {
            XCTAssertEqual(WindowEdgeAnchor.nearest(to: point, in: square), .init(edge: edge, t: t))
        }
    }

    func testEveryEdgeKeepsItsRatioUnderTranslationAndIndependentResize() throws {
        let resized = BoardRect(x: -3, y: 7, width: 12, height: 3)
        for t in [0.0, 0.25, 1.0] {
            let expected = [Vector2(x: -3, y: 7 + 3 * t), .init(x: 9, y: 7 + 3 * t),
                            .init(x: -3 + 12 * t, y: 7), .init(x: -3 + 12 * t, y: 10)]
            for (edge, point) in zip(WindowEdge.allCases, expected) {
                let anchor = WindowEdgeAnchor(edge: edge, t: t)
                XCTAssertEqual(anchor.point(in: resized), point)
                let before = try XCTUnwrap(anchor.point(in: rect))
                let translated = BoardRect(x: rect.x + 10, y: rect.y - 3, width: rect.width, height: rect.height)
                XCTAssertEqual(anchor.point(in: translated), before + Vector2(x: 10, y: -3))
            }
        }
    }

    func testInvalidGeometryAndRatiosCannotProduceAnEndpoint() {
        for invalid in [BoardRect(x: 0, y: 0, width: 0, height: 1), .init(x: 0, y: 0, width: 1, height: -1),
                        .init(x: .nan, y: 0, width: 1, height: 1), .init(x: 0, y: 0, width: .infinity, height: 1),
                        .init(x: Double.greatestFiniteMagnitude, y: 0, width: Double.greatestFiniteMagnitude, height: 1)] {
            XCTAssertNil(WindowEdgeAnchor.nearest(to: .zero, in: invalid))
            XCTAssertNil(WindowEdgeAnchor(edge: .left, t: 0.5).point(in: invalid))
        }
        for t in [Double.nan, .infinity, -.infinity, -0.1, 1.1] {
            XCTAssertNil(WindowEdgeAnchor(edge: .top, t: t).point(in: rect))
        }
        XCTAssertNil(WindowEdgeAnchor.nearest(to: .init(x: .nan, y: 0), in: rect))
    }

    func testCommandAndAnchorCodableRoundTrip() throws {
        let command = WorldCommand.connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .top, t: 0.375))
        XCTAssertEqual(try JSONDecoder().decode(WorldCommand.self, from: JSONEncoder().encode(command)), command)
    }
}
