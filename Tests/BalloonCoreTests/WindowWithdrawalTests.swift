import Testing
@testable import BalloonCore

@Suite struct WindowWithdrawalTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    private static let contactTolerance = 0.004

    private struct Response {
        var firstMove = 0.0
        var firstWindowClearance = 0.0
        var continuedWindowContact = false
        var deepestWindowPenetration = 0.0
    }

    private func response(shape: BalloonShape, windowSpeed: Double?) throws -> Response {
        var settings = PhysicsSettings()
        settings.balloonSleepOptions = BalloonSleepOptions(enabled: false)
        let production = try ProductionWorld(settings, seed: 1, display: Self.display)
        let id = try production.spawn(shape, at: Vector2(x: 1.6, y: 0.4))
        let depth = shape == .round ? 0.075 : 0.055
        var time = 0.0
        var interpolator = WindowFrameInterpolator()
        var presentedWindow: WindowObstacle?
        func step(_ windows: [WindowObstacle]) throws -> OwnedWorldFrame {
            time += production.dt
            let input = interpolator.step(raw: production.obstacles(windows, timestamp: time), dt: production.dt)
            presentedWindow = input.windows.first
            return try production.world.stepOwned(realElapsed: production.dt, obstacles: input,
                commands: [], substepsPerFrame: production.substeps)
        }
        func boundary(_ frame: OwnedWorldFrame) throws -> [Vector2] {
            let index = try #require(frame.metadata.balloons.firstIndex { $0.id == id })
            #expect(frame.metadata.balloons[index].layer == .normal)
            return frame.physicalBoundary(index)
        }
        func clearance(_ outline: [Vector2], from window: WindowObstacle) -> Double {
            let obstacle = window.sdf
            return outline.lazy.map { obstacle.evaluate($0).distance }.min() ?? .infinity
        }

        var frame = try step([])
        for _ in 0..<180 { frame = try step([]) }
        let resting = try boundary(frame)
        let x0 = try #require(resting.map(\.x).min())
        let x1 = try #require(resting.map(\.x).max())
        let top = try #require(resting.map(\.y).max())
        func frameAt(_ distance: Double) -> BoardRect {
            BoardRect(x: x0 - 0.05, y: top - depth + distance, width: x1 - x0 + 0.1, height: 0.5)
        }
        let stillWindow = WindowObstacle(id: 31, frame: frameAt(0), layer: .normal, cornerRadius: 10 / 455.4)
        for _ in 0..<60 { frame = try step([stillWindow]) }
        let pressed = try boundary(frame)
        #expect(top - (try #require(pressed.map(\.y).max())) > depth - 0.01)
        #expect(abs(clearance(pressed, from: stillWindow)) < Self.contactTolerance)

        var response = Response()
        for k in 0..<12 {
            if let windowSpeed {
                let distance = windowSpeed * production.dt
                let moving = WindowObstacle(id: stillWindow.id, frame: frameAt(distance * Double(k + 1)),
                    previousFrame: frameAt(distance * Double(k)), velocity: Vector2(x: 0, y: windowSpeed),
                    layer: .normal, cornerRadius: stillWindow.cornerRadius)
                frame = try step([moving])
                let outline = try boundary(frame)
                let obstacle = try #require(presentedWindow)
                let signedGap = clearance(outline, from: obstacle)
                response.deepestWindowPenetration = max(response.deepestWindowPenetration, -signedGap)
                if k == 0 {
                    response.firstMove = zip(pressed, outline).map { $0.0.distance(to: $0.1) }.max() ?? 0
                    response.firstWindowClearance = signedGap
                } else if abs(signedGap) < Self.contactTolerance {
                    response.continuedWindowContact = true
                }
            } else {
                frame = try step([])
                if k == 0 {
                    let outline = try boundary(frame)
                    response.firstMove = zip(pressed, outline).map { $0.0.distance(to: $0.1) }.max() ?? 0
                }
            }
        }
        return response
    }

    @Test(arguments: [BalloonShape.bunny, .round])
    func vanishingWindowLetsDeeplyPressedBalloonRebound(_ shape: BalloonShape) throws {
        let r = try response(shape: shape, windowSpeed: nil)
        #expect(r.firstMove > (shape == .round ? 0.0055 : 0.012), "first motion \(r.firstMove) m")
    }

    @Test(arguments: [BalloonShape.bunny, .round])
    func rapidlyWithdrawnWindowLetsDeeplyPressedBalloonRebound(_ shape: BalloonShape) throws {
        let r = try response(shape: shape, windowSpeed: 1.5)
        #expect(r.firstMove > (shape == .round ? 0.0055 : 0.012), "first motion \(r.firstMove) m")
    }

    @Test(arguments: [BalloonShape.bunny, .round])
    func slowlyWithdrawingWindowStillSupportsThePressedOutline(_ shape: BalloonShape) throws {
        let r = try response(shape: shape, windowSpeed: 0.1)
        // The window constrains the contacting surface. Free membrane can stretch as contact ends.
        #expect(abs(r.firstWindowClearance) < Self.contactTolerance)
        #expect(r.continuedWindowContact)
        #expect(r.deepestWindowPenetration < Self.contactTolerance)
    }
}
