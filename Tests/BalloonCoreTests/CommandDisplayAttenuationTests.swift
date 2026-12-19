import Testing
@testable import BalloonCore

@Suite struct CommandDisplayAttenuationTests {
    @Test func outwardLoadTapersAtEachEdgeAndInwardLoadCanReturn() {
        let edges: [(normal: Vector2, point: Vector2)] = [
            (.init(x: 1, y: 0), .init(x: 0, y: 0.5)),
            (.init(x: -1, y: 0), .init(x: 1, y: 0.5)),
            (.init(x: 0, y: 1), .init(x: 0.5, y: 0)),
            (.init(x: 0, y: -1), .init(x: 0.5, y: 1))
        ]
        let reach = 0.1
        for edge in edges {
            let normal = edge.normal
            let wall = HalfPlaneWall(normal: normal, offset: edge.point.dot(normal))
            let tangent = Vector2(x: -normal.y, y: normal.x)
            let outward = tangent - normal
            for (clearance, expected) in [(0.15, outward), (0.05, tangent - normal * 0.5),
                                          (0, tangent), (-0.05, tangent)] {
                let load = PhysicsWorld.commandDisplayBoundaryLoad(outward, at: edge.point + normal * clearance,
                    walls: [wall], responseLength: reach)
                #expect((load - expected).length < 1e-12)
            }
            let returning = tangent + normal
            #expect(PhysicsWorld.commandDisplayBoundaryLoad(returning, at: edge.point - normal * 0.05,
                walls: [wall], responseLength: reach) == returning)
        }
    }

    @Test func cornerStopsBothOutwardComponentsAndRealSeamOpensOnlyAlongItsSpan() {
        let corner = Vector2(x: 1, y: 1)
        let right = HalfPlaneWall(normal: .init(x: -1, y: 0), offset: -1)
        let top = HalfPlaneWall(normal: .init(x: 0, y: -1), offset: -1)
        #expect(PhysicsWorld.commandDisplayBoundaryLoad(.init(x: 1, y: 1), at: corner,
            walls: [right, top], responseLength: 0.1) == .zero)

        let displays = [
            DisplayRegion(id: 1, frame: .init(x: 0, y: 0, width: 1, height: 1)),
            DisplayRegion(id: 2, frame: .init(x: 1, y: 0.3, width: 1, height: 0.4))
        ]
        let openings = PhysicsWorld.commandDisplayEdgeOpenings(displayIndex: 0, displays: displays)
        let force = Vector2(x: 1, y: 0)
        for (y, expected) in [(0.25, 0.0), (0.30, 0.0), (0.35, 0.5), (0.50, 1.0), (0.75, 0.0)] {
            let load = PhysicsWorld.commandDisplayBoundaryLoad(force, at: .init(x: 1, y: y),
                walls: [top], responseLength: 0.1, openings: openings)
            #expect(abs(load.x - expected) < 1e-12)
            #expect(load.y == 0)
        }
    }
}
