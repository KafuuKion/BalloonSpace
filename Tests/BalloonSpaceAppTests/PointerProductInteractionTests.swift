import AppKit
import Testing
import BalloonCore
@testable import BalloonSpace

@Suite struct PointerProductInteractionTests {
    private final class Scene {
        static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        static let display = DisplayRegion(id: 1, frame: .init(x: 0, y: 0, width: 2.4, height: 1.6))
        static let metersPerPoint = 0.001

        let world: PhysicsWorld
        let settings: PhysicsSettings
        let router = InputRouter()
        let scope = NSObject()
        var snapshot: WorldSnapshot?
        var sent: [WorldCommand] = []

        init(style: SurfaceGestureStyle = .cursorPull, roundScale: Double = 1) throws {
            var preferences = NC7StableValidation.defaults()
            preferences.surfaceGestureStyle = style
            preferences.gravity = 0
            preferences.skinLeakEnabled = false
            preferences.nozzleLeakEnabled = false
            preferences.shapeSizeScale["round"] = roundScale
            settings = NC7AppliedSettings(settings: preferences).physics
            let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: Self.resources)
            world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 7),
                birthMaterialPolicies: selection.policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
                selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
            world.transactionalFrames = true
            world.numericalContactMetersPerPixel = Self.metersPerPoint / 2
            world.setMaterialTailRowCandidateEnabled(true)
            sent = selection.familyAssets.map { .registerMesh($0) }
            try step(elapsed: 0)
            router.snapshot = { [weak self] in self?.snapshot }
            router.toWorld = { point in
                .init(x: Double(point.x) * Self.metersPerPoint, y: Double(point.y) * Self.metersPerPoint)
            }
            router.send = { [weak self] in self?.sent.append(contentsOf: $0) }
            router.pointsToMeters = Self.metersPerPoint
        }

        func birth(at position: Vector2) -> WorldCommand {
            .positionedBirth(shape: .round, color: .ice, decor: .none,
                placement: .init(position: position, layer: .normal,
                    neckSoftnessDefault: settings.neckSoftnessDefault(for: "round"), sizeScale: settings.sizeScale(for: "round")))
        }

        func step(_ commands: [WorldCommand] = [], elapsed: Double = 1.0 / 60) throws {
            snapshot = try world.stepOwned(realElapsed: elapsed,
                obstacles: .init(timestamp: (snapshot?.simTime ?? 0) + elapsed, displays: [Self.display], windows: []),
                commands: sent + commands, substepsPerFrame: 4).metadata
            sent.removeAll()
        }

        static func screen(_ point: Vector2) -> NSPoint {
            .init(x: point.x / metersPerPoint, y: point.y / metersPerPoint)
        }

        static func rightSideClick(_ balloon: BalloonSnapshot) throws -> Vector2 {
            let edge = try #require(balloon.vertices.max(by: { $0.x < $1.x }))
            let p = Vector2(x: Double(edge.x), y: Double(edge.y))
            let center = Vector2(x: Double(balloon.centroid.x), y: Double(balloon.centroid.y))
            return p + (center - p).normalized(or: .zero) * 0.004
        }
    }

    @Test(arguments: [1.0, 0.5, 0.25])
    func defaultCommandDragFollowsTheTangentWhilePressedDeeply(roundScale: Double) throws {
        let scene = try Scene(roundScale: roundScale)
        try scene.step([scene.birth(at: .init(x: 1.2, y: 0.8))])
        for _ in 0..<12 { try scene.step() }
        let balloon = try #require(scene.snapshot?.balloons.first)
        let click = try Scene.rightSideClick(balloon)
        try #require(scene.router.balloon(at: Scene.screen(click)) == balloon.id)
        scene.router.mouseDown(at: Scene.screen(click), modifiers: [.command], rightButton: false)
        try scene.step(elapsed: 0)
        let initialPatch = scene.world.surfaceForcePatchForDiagnostics().map { $0.0 }
        let first = try #require(initialPatch.first)
        let last = try #require(initialPatch.last)
        let tangent = (Self.vector(balloon.vertices[last]) - Self.vector(balloon.vertices[first])).normalized()
        let outward = Vector2(x: tangent.y, y: -tangent.x)
        // Move through the original skin, then along it while still deep inside.
        // A point across the whole balloon must never retarget the opposite side.
        let deep = outward * (-0.38 * roundScale)
        let sideways = tangent * (0.075 * roundScale)
        func move(_ offset: Vector2) throws -> [Int] {
            scene.router.mouseDragged(to: Scene.screen(click + offset), modifiers: [.command],
                rightButton: false)
            try scene.step(elapsed: 0)
            return scene.world.surfaceForcePatchForDiagnostics().map { $0.0 }
        }
        let inward = try move(deep)
        let fartherInward = try move(deep * 1.4)
        #expect(fartherInward == inward)
        let alongSkin = try move(deep + sideways)
        #expect(!Set(initialPatch).isDisjoint(with: inward))
        #expect(inward != alongSkin)
        let returned = try move(deep)
        #expect(returned == inward)
        let boundary = try move(outward * -0.015)
        #expect(boundary == inward)

        scene.router.mouseUp(at: Scene.screen(click + deep), modifiers: [], rightButton: true)
        #expect(scene.router.isActive)
        scene.router.mouseUp(at: Scene.screen(click + deep), modifiers: [], rightButton: false)
        #expect(scene.sent == [.surfaceForceEnd, .grabEnd])
        try scene.step(elapsed: 0)
        #expect(scene.world.surfaceForcePatchForDiagnostics().isEmpty)
        #expect(scene.snapshot?.balloons.first?.isGrabbed == false)
        #expect(!scene.router.isActive)
    }

    @Test func normalCommandHoldChangesDirectionAndReleasesWithoutAffectingOrdinaryDrag() throws {
        let scene = try Scene(style: .normalPress)
        try scene.step([scene.birth(at: .init(x: 1.2, y: 0.8))])
        for _ in 0..<12 { try scene.step() }
        let balloon = try #require(scene.snapshot?.balloons.first)
        let click = Scene.screen(try Scene.rightSideClick(balloon))
        try #require(scene.router.balloon(at: click) == balloon.id)
        scene.router.mouseDown(at: click, modifiers: [.command], rightButton: false, timestamp: 10)
        try #require(scene.sent.count == 2)
        guard case .grabBegin = scene.sent[0], case .surfaceForceBegin(_, _, .press, false) = scene.sent[1] else {
            Issue.record("Command press did not establish the body and skin holds together")
            return
        }
        try scene.step(elapsed: 0)
        let initial = scene.world.surfaceForcePatchForDiagnostics().map { $0.0 }
        let moved = NSPoint(x: click.x - 55, y: click.y + 45)
        scene.router.mouseDragged(to: moved, modifiers: [.command, .shift, .option], rightButton: false, timestamp: 12)
        scene.router.flagsChanged([.command], timestamp: 11)
        scene.router.flagsChanged([], timestamp: 13)
        #expect(scene.sent.first == .surfaceForceSet(mode: .pull, boosted: true))
        #expect(scene.sent.last == .surfaceForceSet(mode: .press, boosted: false))
        #expect(scene.sent.count == 4)
        try scene.step(elapsed: 0)
        #expect(scene.world.surfaceForcePatchForDiagnostics().map { $0.0 } == initial)

        #expect(!scene.router.endHoldFromOtherApp(at: 9, rightButton: false))
        #expect(scene.router.endHoldFromOtherApp(at: 14, rightButton: false))
        #expect(scene.sent == [.surfaceForceEnd, .grabEnd])
        try scene.step(elapsed: 0)
        scene.router.mouseDown(at: click, modifiers: [], rightButton: false, timestamp: 15)
        scene.router.flagsChanged([.command, .shift], timestamp: 16)
        scene.router.mouseDragged(to: moved, modifiers: [.command, .shift], rightButton: false, timestamp: 17)
        scene.router.mouseUp(at: moved, modifiers: [], rightButton: false)
        try #require(scene.sent.count == 3)
        guard case .grabBegin = scene.sent[0], case .grabMove = scene.sent[1] else {
            Issue.record("Ordinary drag was converted to a Command hold")
            return
        }
        #expect(scene.sent.last == .grabEnd)
    }

    @Test func commandHoldActsOnDonutsInnerRimAndTheHoleRemainsTransparent() throws {
        let scene = try Scene(style: .normalPress)
        let resources = Scene.resources.appendingPathComponent("R141Owned")
        let prepared = try PreparedApprovedHoleGeometry.prepare(
            indexData: Data(contentsOf: resources.appendingPathComponent("accepted-index.json")),
            resourceData: Data(contentsOf: resources.appendingPathComponent("donut.nc7geometry.json")), family: .donut)
        let data = try #require(JSONSerialization.jsonObject(with: prepared.content.rawResource) as? [String: Any])
        let payload = try #require(data["geometry_payload"])
        let mesh = try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: payload))
        let asset = try #require(mesh.singleCavity())
        let birth = WorldCommand.positionedBirth(shape: .donut, color: .ice, decor: .none,
            placement: .init(position: .init(x: 1.2, y: 0.8), layer: .normal,
                             neckSoftnessDefault: scene.settings.neckSoftnessDefault(for: "donut"),
                             sizeScale: scene.settings.sizeScale(for: "donut")))
        // Owned command admission validates all births before applying a batch.
        try scene.step([.registerMesh(asset)], elapsed: 0)
        try scene.step([birth])
        for _ in 0..<12 { try scene.step() }
        let balloon = try #require(scene.snapshot?.balloons.first)
        try #require(balloon.loopSizes.count == 2)
        let holeStart = balloon.loopSizes[0]
        let hole = holeStart..<(holeStart + balloon.loopSizes[1])
        let holeCenter = hole.reduce(Vector2.zero) { center, i in
            center + Self.vector(balloon.vertices[i])
        } / Double(hole.count)
        let rim = try #require(hole.max { balloon.vertices[$0].x < balloon.vertices[$1].x })
        let rimPoint = Self.vector(balloon.vertices[rim])
        let towardRubber = (rimPoint - holeCenter).normalized(or: .zero)
        let click = Scene.screen(rimPoint + towardRubber * 0.004)

        #expect(!scene.router.shouldCapture(at: Scene.screen(holeCenter)))
        scene.router.mouseDown(at: Scene.screen(holeCenter), modifiers: [.command], rightButton: false)
        #expect(scene.sent.isEmpty)
        try #require(scene.router.balloon(at: click) == balloon.id)
        scene.router.mouseDown(at: click, modifiers: [.command], rightButton: false)
        try scene.step(elapsed: 0)
        let patch = scene.world.surfaceForcePatchForDiagnostics()
        try #require(!patch.isEmpty && patch.allSatisfy { hole.contains($0.0) })
        let probe = try #require(patch.max { $0.1 < $1.1 }?.0)
        func probePosition() throws -> Vector2 {
            let frame = try #require(scene.snapshot?.balloons.first)
            return Self.vector(frame.vertices[probe]) - Self.vector(frame.centroid)
        }
        let before = try probePosition()
        for _ in 0..<25 { try scene.step() }
        let dent = try probePosition()
        #expect((dent - before).dot(towardRubber) > 0)
        scene.router.flagsChanged([.command, .shift])
        for _ in 0..<25 { try scene.step() }
        let pulled = try probePosition()
        #expect((pulled - dent).dot(towardRubber) < 0)
        scene.router.cancelCurrentInteraction()
        try scene.step(elapsed: 0)
        #expect(scene.world.surfaceForcePatchForDiagnostics().isEmpty)
    }

    @MainActor @Test func ropePressGrabsTheVisibleSegmentAndKeepsTheContextMenuSeparate() throws {
        let scene = try Scene()
        try scene.step([scene.birth(at: .init(x: 0.3, y: 0.65))])
        var snapshot = try #require(scene.snapshot)
        snapshot.balloons[0].layer = .behind
        let connection = ConnectionSnapshot(kind: .rubberBandWindow, balloonA: snapshot.balloons[0].id,
            balloonB: nil, windowID: 1, endpointA: .init(0.3, 0.503), endpointB: .init(0.4, 0.499),
            isActive: true, points: [.init(0.6, 0.503), .init(0.6, 0.499)], id: 1)
        snapshot.connections = [connection]
        scene.snapshot = snapshot
        // The closest folded segment is just inside the covering window. The next-closest
        // segment is visible and must supply its own material coordinate to the drag.
        let pointerWindow = NSRect(x: 490, y: 496, width: 20, height: 3.5)
        routeRopeHit(in: scene, pointerWindows: [pointerWindow])
        let point = NSPoint(x: 500, y: 500)
        var requests: [ConnectionDragRequest] = []
        var opened: [ConnectionSnapshot] = []
        var endings: [Bool] = []
        var moves: [Vector2] = []
        scene.router.beginConnectionDrag = { requests.append($0); return true }
        scene.router.moveConnectionDrag = { point, _ in moves.append(point) }
        scene.router.endConnectionDrag = { _, cancelled in endings.append(cancelled) }
        scene.router.openConnectionMenu = { connection, _, _, done in opened.append(connection); done() }

        #expect(!scene.router.shouldCapture(at: .init(x: 500, y: 499)))
        #expect(scene.router.shouldCapture(at: point))
        scene.router.mouseDown(at: point, modifiers: [], rightButton: false)
        #expect(requests.map(\.segmentIndex) == [0])
        let releasePoint = NSPoint(x: 501, y: 503)
        scene.router.mouseUp(at: releasePoint, modifiers: [], rightButton: false)
        #expect(moves == [scene.router.toWorld(releasePoint)])
        #expect(endings == [false])
        #expect(opened.isEmpty)
        scene.router.mouseDown(at: point, modifiers: [.control], rightButton: false)
        scene.router.mouseUp(at: point, modifiers: [], rightButton: false)
        #expect(opened == [connection])
        #expect(requests.count == 1)
        #expect(scene.sent.isEmpty)

        let controller = ContextMenuController()
        controller.connectionState = scene.router.connectionState
        let middleMenu = controller.buildConnection(for: connection, scope: scene.scope,
            worldPoint: scene.router.toWorld(point), endpointTolerance: 0.006)
        let endpointMenu = controller.buildConnection(for: connection, scope: scene.scope,
            worldPoint: Self.vector(connection.endpointB), endpointTolerance: 0.006)
        #expect(middleMenu.items.count == 1)
        #expect(endpointMenu.items.count == 2)
    }

    @Test func ropePointerMotionMovesBothBalloonEndsAndReleaseRebounds() throws {
        let scene = try Scene()
        try scene.step([scene.birth(at: .init(x: 0.9, y: 0.8)), scene.birth(at: .init(x: 1.6, y: 0.8))])
        for _ in 0..<30 { try scene.step() }
        let ids = try #require(scene.snapshot?.balloons.map(\.id))
        try #require(ids.count == 2)
        try scene.step([.connect(idA: ids[0], idB: ids[1])])
        for _ in 0..<60 { try scene.step() }

        let rope = try #require(scene.snapshot?.connections.first)
        try #require(!rope.points.isEmpty)
        let midpoint = Self.vector(rope.points[rope.points.count / 2])
        let centroids = try #require(scene.snapshot?.balloons.map { Self.vector($0.centroid) })
        routeRopeHit(in: scene)
        var activeLease: UUID?
        var sequence: UInt64 = 0
        var release: Bool?
        let world = scene.world
        scene.router.beginConnectionDrag = { request in
            guard let id = request.connection.id else { return false }
            activeLease = world.beginRopeMidpointDrag(connectionID: id,
                materialS: request.materialPosition, pointer: request.worldPoint)
            return activeLease != nil
        }
        scene.router.moveConnectionDrag = { point, _ in
            guard let activeLease else { return }
            sequence += 1
            #expect(world.moveRopeMidpointDrag(activeLease, pointer: point, sequence: sequence))
        }
        scene.router.endConnectionDrag = { _, cancelled in
            guard let lease = activeLease else { return }
            #expect(world.endRopeMidpointDrag(lease))
            activeLease = nil
            release = cancelled
        }
        let down = Scene.screen(midpoint)
        try #require(scene.router.shouldCapture(at: down))
        scene.router.mouseDown(at: down, modifiers: [], rightButton: false)
        try #require(activeLease != nil)
        let target = Scene.screen(midpoint + Vector2(x: 0, y: 0.25))
        for frame in 1...60 {
            let point = NSPoint(x: target.x, y: down.y + (target.y - down.y) * min(CGFloat(frame) / 30.0, 1))
            scene.router.mouseDragged(to: point, modifiers: [], rightButton: false)
            try scene.step()
        }
        let heldCentroids = try #require(scene.snapshot?.balloons.map { Self.vector($0.centroid) })
        #expect(zip(heldCentroids, centroids).allSatisfy { pair in pair.0.y - pair.1.y > 0.05 })
        func bend() throws -> Double {
            let connection = try #require(scene.snapshot?.connections.first)
            let a = Self.vector(connection.endpointA)
            let ab = (Self.vector(connection.endpointB) - a).normalized()
            let am = Self.vector(connection.points[connection.points.count / 2]) - a
            return abs(am.x * ab.y - am.y * ab.x)
        }
        let held = try bend()
        #expect(held > 0.05)
        scene.router.mouseUp(at: target, modifiers: [], rightButton: false)
        #expect(release == false)
        #expect(!scene.router.capturesRegardlessOfHit)
        var recovered = held
        for _ in 0..<60 {
            try scene.step()
            recovered = min(recovered, try bend())
        }
        #expect(recovered < held * 0.5)
        #expect(scene.sent.isEmpty)
        print("[pointer rope] held bend \(held * 1000) mm, smallest after release \(recovered * 1000) mm")
    }

    private func routeRopeHit(in scene: Scene, pointerWindows: [NSRect] = []) {
        let rawWindows = PointerWindowSnapshot.sampled(at: 10, interval: 1.0 / 60, regions: pointerWindows)
        let surfaces = BalloonLayer.allCases.map {
            SurfaceProbe(displayID: 1, layer: $0, screenFrame: .init(x: 0, y: 0, width: 2400, height: 1600))
        }
        scene.router.connectionState = { [weak scene] in
            .init(snapshot: scene?.snapshot, scope: scene?.scope)
        }
        scene.router.visibleScopedConnectionAt = { [weak scene] point in
            guard let scene, let snapshot = scene.snapshot,
                  let hit = LayerManager.visibleConnectionProjection(snapshot: snapshot, surfaces: surfaces, screenPoint: point,
                    worldPoint: scene.router.toWorld(point), pointsToMeters: Scene.metersPerPoint,
                    windows: [], pointerWindows: rawWindows, now: 10.1) else { return nil }
            return .init(connection: hit.connection, scope: scene.scope, projection: hit.projection)
        }
        scene.router.visibleConnectionAt = { [weak scene] point in
            scene?.router.visibleScopedConnectionAt?(point)?.connection
        }
    }

    private static func vector(_ point: SIMD2<Float>) -> Vector2 {
        .init(x: Double(point.x), y: Double(point.y))
    }
}
