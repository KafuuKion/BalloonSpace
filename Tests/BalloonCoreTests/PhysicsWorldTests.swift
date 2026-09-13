import XCTest
@testable import BalloonCore

final class PhysicsWorldTests: XCTestCase {
    func testBalloonBouncesAtBoardEdge() {
        let world = PhysicsWorld(
            bounds: BoardRect(x: 0, y: 0, width: 500, height: 400),
            balloon: BalloonState(
                center: Vector2(x: 55, y: 200),
                velocity: Vector2(x: -200, y: 0),
                radius: 50
            )
        )

        world.step(deltaTime: 1.0 / 30.0, obstacles: [])

        XCTAssertGreaterThanOrEqual(world.balloon.center.x, 50)
        XCTAssertGreaterThan(world.balloon.velocity.x, 0)
    }

    func testWindowCollisionPushesBalloonAway() {
        let world = PhysicsWorld(
            bounds: BoardRect(x: 0, y: 0, width: 800, height: 600),
            balloon: BalloonState(
                center: Vector2(x: 245, y: 300),
                velocity: Vector2(x: 180, y: 0),
                radius: 50
            )
        )
        let window = WindowObstacle(
            id: 10,
            frame: BoardRect(x: 280, y: 200, width: 200, height: 200)
        )

        world.step(deltaTime: 1.0 / 60.0, obstacles: [window])

        XCTAssertLessThan(world.balloon.velocity.x, 0)
        XCTAssertFalse(world.balloon.isBehindWindows)
    }

    func testSevereCompressionRetreatsThenReturns() {
        let world = PhysicsWorld(
            bounds: BoardRect(x: 0, y: 0, width: 800, height: 600),
            balloon: BalloonState(
                center: Vector2(x: 400, y: 300),
                velocity: .zero,
                radius: 50
            )
        )
        let coveringWindow = WindowObstacle(
            id: 42,
            frame: BoardRect(x: 380, y: 260, width: 80, height: 80)
        )

        world.step(deltaTime: 1.0 / 60.0, obstacles: [coveringWindow])
        XCTAssertTrue(world.balloon.isBehindWindows)
        XCTAssertEqual(world.balloon.blockerIDs, [42])

        let movedWindow = WindowObstacle(
            id: 42,
            frame: BoardRect(x: 650, y: 450, width: 80, height: 80)
        )
        world.step(deltaTime: 1.0 / 60.0, obstacles: [movedWindow])
        XCTAssertFalse(world.balloon.isBehindWindows)
    }
}
