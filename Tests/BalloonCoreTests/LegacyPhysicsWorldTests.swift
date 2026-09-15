import XCTest
@testable import BalloonCore

final class LegacyPhysicsWorldTests: XCTestCase {
    func testBalloonBouncesAtBoardEdge() {
        let world = LegacyPhysicsWorld(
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
        let world = LegacyPhysicsWorld(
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

    func testSingleDeepSampleDoesNotImmediatelyRetreat() {
        let world = LegacyPhysicsWorld(
            bounds: BoardRect(x: 0, y: 0, width: 800, height: 600),
            balloon: BalloonState(
                center: Vector2(x: 400, y: 300),
                velocity: .zero,
                radius: 50
            )
        )
        let coveringWindow = WindowObstacle(
            id: 42,
            frame: BoardRect(x: 380, y: 260, width: 80, height: 80),
            velocity: Vector2(x: 1_200, y: 0)
        )

        world.step(deltaTime: 1.0 / 60.0, obstacles: [coveringWindow])

        XCTAssertFalse(world.balloon.isBehindWindows)
    }

    func testWindowCrossingBetweenSamplesProducesCollisionImpulse() {
        let world = LegacyPhysicsWorld(
            bounds: BoardRect(x: 0, y: 0, width: 800, height: 600),
            balloon: BalloonState(
                center: Vector2(x: 400, y: 300),
                velocity: .zero,
                radius: 50
            )
        )
        let crossingWindow = WindowObstacle(
            id: 20,
            frame: BoardRect(x: 500, y: 240, width: 60, height: 120),
            previousFrame: BoardRect(x: 200, y: 240, width: 60, height: 120),
            velocity: Vector2(x: 3_000, y: 0)
        )

        world.step(deltaTime: 1.0 / 60.0, obstacles: [crossingWindow])

        XCTAssertGreaterThan(world.balloon.velocity.x, 0)
        XCTAssertFalse(world.balloon.isBehindWindows)
    }

    func testSustainedCompressionRetreatsThenReturns() {
        let world = LegacyPhysicsWorld(
            bounds: BoardRect(x: 0, y: 0, width: 800, height: 600),
            balloon: BalloonState(
                center: Vector2(x: 400, y: 300),
                velocity: .zero,
                radius: 50
            )
        )
        let leftWindow = WindowObstacle(
            id: 41,
            frame: BoardRect(x: 330, y: 250, width: 70, height: 100)
        )
        let rightWindow = WindowObstacle(
            id: 42,
            frame: BoardRect(x: 400, y: 250, width: 70, height: 100)
        )

        for _ in 0..<12 {
            world.step(deltaTime: 1.0 / 60.0, obstacles: [leftWindow, rightWindow])
        }
        XCTAssertTrue(world.balloon.isBehindWindows)
        XCTAssertEqual(world.balloon.blockerIDs, [41, 42])

        let movedLeft = WindowObstacle(
            id: 41,
            frame: BoardRect(x: 100, y: 450, width: 70, height: 100)
        )
        let movedRight = WindowObstacle(
            id: 42,
            frame: BoardRect(x: 650, y: 450, width: 70, height: 100)
        )
        world.step(deltaTime: 1.0 / 60.0, obstacles: [movedLeft, movedRight])
        XCTAssertFalse(world.balloon.isBehindWindows)
    }
}
