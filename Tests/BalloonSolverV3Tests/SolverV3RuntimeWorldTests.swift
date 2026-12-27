import Testing
import Foundation
import simd
import BalloonCore
@testable import BalloonSolverV3

@Suite("SolverV3RuntimeWorld Product Contract Tests")
struct SolverV3RuntimeWorldTests {
    private let screenDisplays = [
        DisplayRegion(id: 1, frame: BoardRect(x: -1.5, y: -1.0, width: 3.0, height: 2.0))
    ]

    private func obs(windows: [WindowObstacle] = [], events: [WindowLifecycleEvent] = [], removed: [Int] = []) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: 0, displays: screenDisplays, windows: windows, removedWindowIDs: removed, windowLifecycleEvents: events)
    }

    @Test func testGasMolarMassOverrideIsLocalToTheWorld() throws {
        let original = GasSpecies.helium.builtInMolarMass
        let other = SolverV3RuntimeWorld()
        let world = SolverV3RuntimeWorld()
        world.step(dt: 0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .ice, position: .zero, fill: 1, species: .helium,
                            tied: true, autoInflating: false, layer: .normal)
        ])
        let entry = try #require(world.entries.first)
        for value in [8e-3, -1.0, 0, .infinity, .nan] {
            var settings = PhysicsSettings()
            settings.gasMolarMass = ["helium": value]
            world.step(dt: 0, obstacles: obs(), commands: [.applySettings(settings)])
            let expected = value.isFinite && value > 0 ? value : original
            #expect(world.effectiveMolarMass(of: .helium) == expected)
            #expect(abs(world.totalGasMass(for: entry) - entry.body.totalMoles * expected) < 1e-12)
            #expect(other.effectiveMolarMass(of: .helium) == original)
            #expect(GasSpecies.helium.molarMass == original)
        }
    }

    @Test("Birth, positionedBirth, restoreBalloon, removeBalloon, and maxBalloonCount")
    func testLifecycleAndCapacity() throws {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 2
        let world = SolverV3RuntimeWorld(settings: settings)
        #expect(world.assetsV2.count == 7)

        let snap1 = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .addBalloon(shape: .round, color: .ice, decor: .none, count: 1),
            .positionedBirth(shape: .donut, color: .rose, decor: .none,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.4, y: 0.2), layer: .normal, neckSoftnessDefault: 45, sizeScale: 1.0)),
        ])
        #expect(snap1.balloons.count == 2)
        #expect(snap1.balloons.allSatisfy { $0.windowContactGeometrySolved })
        #expect(snap1.balloons[1].shape == .donut)

        // Neither an ordinary addition nor a positioned birth can evict a live balloon.
        let snap2 = world.step(dt: 0, obstacles: obs(), commands: [
            .addBalloon(shape: .heart, color: .cream, count: 1),
            .positionedBirth(shape: .heart, color: .cream,
                             placement: PositionedBalloonBirth(position: .zero, layer: .normal,
                                                               neckSoftnessDefault: 50, sizeScale: 1)),
        ])
        #expect(snap2.balloons.map(\.id) == snap1.balloons.map(\.id))

        let dropID = snap2.balloons[0].id
        let snap3 = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [.removeBalloon(id: dropID)])
        #expect(snap3.balloons.count == 1)
        let snap4 = world.step(dt: 0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .heart, color: .cream, position: Vector2(x: -0.4, y: 0.1),
                            fill: 1.0, species: .helium, tied: true, autoInflating: false, layer: .normal)
        ])
        #expect(snap4.balloons.count == 2)
        #expect(snap4.balloons.contains(where: { $0.shape == .heart && $0.dominantSpecies == .helium }))
    }

    @Test("Helium floats up while CO2 sinks onto floor without penetration")
    func testGasBuoyancyAndFloor() throws {
        let world = SolverV3RuntimeWorld()
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.5, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .positionedBirth(shape: .round, color: .rose,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.5, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let heID = snap.balloons[0].id
        let co2ID = snap.balloons[1].id
        let startHeY = Double(snap.balloons[0].areaCentroid.y)
        let startCo2Y = Double(snap.balloons[1].areaCentroid.y)

        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .setGas(id: heID, species: .helium),
            .setGas(id: co2ID, species: .carbonDioxide),
        ])
        for _ in 0..<24 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs())
        }
        let heB = snap.balloons.first(where: { $0.id == heID })!
        let co2B = snap.balloons.first(where: { $0.id == co2ID })!
        #expect(Double(heB.areaCentroid.y) > startHeY + 0.02)
        #expect(Double(co2B.areaCentroid.y) < startCo2Y - 0.02)
        for v in co2B.vertices {
            #expect(Double(v.y) >= screenDisplays[0].frame.minY - 1e-4)
        }
    }

    @Test("Grab, drag, pin/unpin and cursor-localized surface press/pull stay balanced")
    func testGrabPinAndSurfaceForce() throws {
        let world = SolverV3RuntimeWorld()
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .positionedBirth(shape: .donut, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.0, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .positionedBirth(shape: .round, color: .cream,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.65, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let donutID = snap.balloons[0].id
        let roundID = snap.balloons[1].id

        // Grab donut on its rim and drag diagonally; pin round
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .grabBegin(id: donutID, worldPoint: Vector2(x: 0.0, y: 0.05)),
            .pin(id: roundID, worldPoint: Vector2(x: 0.65, y: 0.0)),
        ])
        for s in 1...20 {
            let t = Double(s) / 20.0
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
                .grabMove(worldPoint: Vector2(x: -0.25 * t, y: 0.25 * t)),
            ])
        }
        let donutAfterDrag = snap.balloons.first(where: { $0.id == donutID })!
        let roundPinned = snap.balloons.first(where: { $0.id == roundID })!
        #expect(donutAfterDrag.areaCentroid.x < -0.10)
        #expect(donutAfterDrag.areaCentroid.y > 0.09)
        #expect(abs(roundPinned.areaCentroid.y) < 0.04)

        // End grab, test balanced surface press on round while pinned-released
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .grabEnd,
            .unpin(id: roundID),
        ])
        let roundBeforePress = snap.balloons.first(where: { $0.id == roundID })!.areaCentroid
        let pressPt = Vector2(x: Double(roundBeforePress.x) + 0.14, y: Double(roundBeforePress.y))
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .surfaceForceBegin(id: roundID, worldPoint: pressPt, mode: .press, boosted: true)
        ])
        for _ in 0..<15 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
                .surfaceForceMove(worldPoint: Vector2(x: pressPt.x - 0.03, y: pressPt.y)),
                .surfaceForceSet(mode: .press, boosted: true),
            ])
        }
        let roundDuringPress = snap.balloons.first(where: { $0.id == roundID })!.areaCentroid
        // Net-force projection ensures lateral drift remains tiny
        #expect(abs(roundDuringPress.x - roundBeforePress.x) < 0.03)
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [.surfaceForceEnd])
    }

    @Test("Window blocks same layer, lets behind/front pass, while Dock blocks ALL layers")
    func testLayerAndDockContract() throws {
        let world = SolverV3RuntimeWorld()
        // Regular .normal window at y = 0.25..0.55 above balloon at y = 0.0, filled with Helium (buoyant +Y)
        let normalWin = WindowObstacle(
            id: 101,
            frame: BoardRect(x: -1.2, y: 0.22, width: 2.4, height: 0.30),
            layer: .normal,
            cornerRadius: 0.01,
            blocksAllBalloonLayers: false
        )
        let snap0 = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [normalWin]), commands: [
            .setNextGas(species: .helium),
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.45, y: -0.05), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .positionedBirth(shape: .round, color: .rose,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.45, y: -0.05), layer: .behind, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let normID = snap0.balloons[0].id
        let behID = snap0.balloons[1].id
        var s = snap0
        for _ in 0..<45 {
            s = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [normalWin]))
        }
        let bNorm = s.balloons.first(where: { $0.id == normID })!
        let bBeh = s.balloons.first(where: { $0.id == behID })!
        // Normal balloon is stopped below the normal window bottom (0.22 m); behind balloon passes freely above it!
        #expect(bNorm.vertices.map { Double($0.y) }.max()! <= 0.2215)
        #expect(Double(bBeh.areaCentroid.y) > 0.25)

        // Now test Dock (`blocksAllBalloonLayers: true`) blocking .behind and .front balloons on fall
        let dockWin = WindowObstacle(
            id: 999,
            frame: BoardRect(x: -1.5, y: -0.90, width: 3.0, height: 0.20),
            layer: .behind,
            cornerRadius: 0.0,
            blocksAllBalloonLayers: true
        )
        var sd = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [dockWin]), commands: [
            .removeBalloon(id: normID),
            .removeBalloon(id: behID),
            .setNextGas(species: .air),
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.35, y: -0.45), layer: .behind, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .positionedBirth(shape: .round, color: .cream,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.35, y: -0.45), layer: .front, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        for _ in 0..<40 {
            sd = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [dockWin]))
        }
        #expect(sd.balloons.count == 2)
        for b in sd.balloons {
            let minY = Double(b.vertices.map(\.y).min()!)
            #expect(minY >= -0.7015, "Dock top y=-0.70 must block both .behind and .front layers")
        }
    }

    @Test("Coverage retreat triggers automatically, returns when clear, and respects retreatDisabled / sticky setLayer")
    func testRetreatAndReturn() throws {
        var settings = PhysicsSettings()
        settings.retreatBehindProbability = 100
        settings.retreatFrontEnabled = false
        let world = SolverV3RuntimeWorld(settings: settings)
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.4, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .positionedBirth(shape: .round, color: .rose,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.4, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let freeID = snap.balloons[0].id
        let guardID = snap.balloons[1].id
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [.setRetreatDisabled(id: guardID, disabled: true)])

        // Giant window covering both balloons > 90%
        let bigWin = WindowObstacle(id: 200, frame: BoardRect(x: -1.4, y: -0.9, width: 2.8, height: 1.8), layer: .normal)
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [bigWin]))
        let bFree = snap.balloons.first(where: { $0.id == freeID })!
        let bGuard = snap.balloons.first(where: { $0.id == guardID })!
        #expect(bFree.layer == .behind)
        #expect(bGuard.layer == .normal)

        // Advance past minRetreatDwellSeconds (0.35 s) then clear window -> should return to .normal
        for _ in 0..<26 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [bigWin]))
        }
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: []))
        let bReturned = snap.balloons.first(where: { $0.id == freeID })!
        #expect(bReturned.layer == .normal)
        #expect(bReturned.normalLayerEntryRemaining > 0.0)

        // Sticky setLayer refuses automatic retreat even under covering window
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [.setLayer(ids: [freeID], layer: .front, sticky: true)])
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [bigWin]))
        let bSticky = snap.balloons.first(where: { $0.id == freeID })!
        #expect(bSticky.layer == .front)
        #expect(bSticky.layerIsExplicit)
    }

    @Test("Connections: rubber-band, window offscreen/closed lifecycle, reconnect, and bindForever")
    func testConnectionsAndSharedNozzle() throws {
        let world = SolverV3RuntimeWorld()
        let win = WindowObstacle(id: 50, frame: BoardRect(x: 0.2, y: 0.2, width: 0.6, height: 0.5))
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [win]), commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.5, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .positionedBirth(shape: .round, color: .rose,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.0, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let idA = snap.balloons[0].id
        let idB = snap.balloons[1].id
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [win]), commands: [
            .connect(idA: idA, idB: idB),
            .connectToWindowEdge(id: idB, windowID: 50, anchor: WindowEdgeAnchor(edge: .left, t: 0.5)),
            .bindForever(ids: [idA, idB]),
        ])
        #expect(snap.connections.count == 2)
        #expect(snap.connections.allSatisfy { $0.isActive })
        #expect(snap.sharedNozzleNodes.count == 1)

        // Window temporarily offscreen retains connection with isActive == false
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(
            windows: [],
            events: [WindowLifecycleEvent(windowID: 50, reason: .retainedOffscreen)]
        ))
        let winConnPaused = snap.connections.first(where: { $0.kind == .rubberBandWindow })!
        #expect(winConnPaused.isActive == false)

        // Reappear + reconnect edge + close disconnects permanently
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(windows: [win]), commands: [
            .reconnectConnectionToWindowEdge(connectionID: winConnPaused.id!, windowID: 50, anchor: WindowEdgeAnchor(edge: .top, t: 0.5))
        ])
        #expect(snap.connections.first(where: { $0.kind == .rubberBandWindow })?.isActive == true)
        #expect(snap.connections.first(where: { $0.kind == .rubberBandWindow })?.windowEdgeAnchor?.edge == .top)

        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(
            windows: [],
            events: [WindowLifecycleEvent(windowID: 50, reason: .closed)],
            removed: [50]
        ))
        #expect(snap.connections.filter { $0.kind == .rubberBandWindow }.isEmpty)

        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .disconnect(ids: [idA, idB], kinds: [.rubberBandBalloon, .sharedNozzle])
        ])
        #expect(snap.connections.isEmpty)
        #expect(snap.sharedNozzleNodes.isEmpty)
    }

    @Test("notes cursor fill, openNozzle jet, R23 curve, softness 0/100, sizeMultiplier, pause, and idle sleep")
    func testInflateNotesCurveSoftnessSizePauseSleep() throws {
        var settings = PhysicsSettings()
        settings.inflatePlacement = .cursor
        settings.singlePuffSmoothingDuration = 0.0
        settings.balloonSleepOptions = BalloonSleepOptions(enabled: true, stillSeconds: 0.3)
        let world = SolverV3RuntimeWorld(settings: settings)

        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .positionedBirth(shape: .notes, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.0, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let nID = snap.balloons[0].id
        let moles0 = snap.balloons[0].totalMoles
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .inflate(id: nID, mode: .once, cursor: Vector2(x: 0.3, y: 0.0)),
            .inflateHoldBegin(id: nID, deflate: false, cursor: Vector2(x: 0.3, y: 0.0)),
        ])
        for _ in 0..<10 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs())
        }
        #expect(snap.balloons[0].totalMoles > moles0)
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [.inflateHoldEnd])

        // Open nozzle vents gas
        let molesBeforeVent = snap.balloons[0].totalMoles
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [.openNozzle(id: nID)])
        for _ in 0..<12 { snap = world.step(dt: 1.0 / 60.0, obstacles: obs()) }
        #expect(snap.balloons[0].totalMoles < molesBeforeVent)
        #expect(snap.balloons[0].nozzle.isTied == false)

        // Apply R23 custom curve + softness 0 (frozen) + size multiplier 1.4
        var customSettings = settings
        customSettings.softness = 0.0
        customSettings.latex.customCurve = try MaterialCurveConfiguration(
            id: "test-r23",
            name: "Test R23",
            maxStretch: 5.8,
            points: [
                try MaterialCurvePoint(stretch: 1.0, tensionNPerM: 0.0),
                try MaterialCurvePoint(stretch: 2.0, tensionNPerM: 120.0),
                try MaterialCurvePoint(stretch: 4.5, tensionNPerM: 220.0),
                try MaterialCurvePoint(stretch: 5.8, tensionNPerM: 3200.0),
            ],
            pressurePreview: try MaterialPressurePreview(unstretchedRadiusM: 0.036)
        )
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .tieNozzle(id: nID),
            .setSizeMultiplier(id: nID, value: 1.4),
            .applySettings(customSettings),
        ])
        #expect(abs(snap.balloons[0].sizeMultiplier - 1.4) < 1e-6)
        #expect(snap.balloons[0].vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite })

        // Softness 100 + pause check
        customSettings.softness = 100.0
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .applySettings(customSettings),
            .pause,
        ])
        let tickPaused = snap.tick
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs())
        #expect(snap.isPaused)
        #expect(snap.tick == tickPaused)

        // Resume + calm settle until idle sleep engages
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [.resume])
        #expect(!snap.isPaused)
    }

    @Test("Stacked overlapping windows do not oscillate retreat on/off while balloon falls through")
    func testStackedWindowsRetreatNoOscillation() throws {
        var settings = PhysicsSettings()
        settings.retreatBehindEnabled = true
        settings.retreatFrontEnabled = false
        settings.gravity = 9.81
        let world = SolverV3RuntimeWorld(settings: settings)
        let upper = WindowObstacle(id: 301, frame: BoardRect(x: -0.9, y: -0.10, width: 1.8, height: 0.70), layer: .normal)
        let lower = WindowObstacle(id: 302, frame: BoardRect(x: -0.9, y: -0.55, width: 1.8, height: 0.55), layer: .normal)
        let stacked = [upper, lower]
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1.4, y: -1.2, width: 2.8, height: 2.2))
        let o = ObstacleSnapshot(displays: [display], windows: stacked)

        var snap = world.step(dt: 1.0 / 60.0, obstacles: o, commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.0, y: 0.25), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0))
        ])
        let id = snap.balloons[0].id
        var prevLayer = snap.balloons[0].layer
        var transitions = 0
        var stayedRetreatedOverLower = false

        for _ in 0..<180 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: o)
            guard let b = snap.balloons.first(where: { $0.id == id }) else { continue }
            if b.layer != prevLayer {
                transitions += 1
                prevLayer = b.layer
            }
            if b.areaCentroid.y < -0.15 && b.areaCentroid.y > -0.45 && b.layer == .behind {
                stayedRetreatedOverLower = true
            }
        }
        #expect(stayedRetreatedOverLower, "balloon exited retreat prematurely while still falling through lower stacked window")
        #expect(transitions <= 2, "stacked-window retreat oscillated (\(transitions) layer transitions)")
    }

    @Test("Grabbing retreated behind balloon promotes to front and extracts to normal when released clear")
    func testGrabRetreatedBehindBalloonPromotesAndExtracts() throws {
        var settings = PhysicsSettings()
        settings.retreatBehindEnabled = true
        settings.retreatFrontEnabled = false
        settings.gravity = 0.0
        let world = SolverV3RuntimeWorld(settings: settings)
        let win = WindowObstacle(id: 401, frame: BoardRect(x: -0.6, y: -0.6, width: 0.9, height: 1.2), layer: .normal)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1.4, y: -0.9, width: 2.8, height: 1.8))
        let o = ObstacleSnapshot(displays: [display], windows: [win])

        var snap = world.step(dt: 1.0 / 60.0, obstacles: o, commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.15, y: 0.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0))
        ])
        let id = snap.balloons[0].id
        #expect(snap.balloons[0].layer == .behind)

        // Grabbing promotes to .front
        snap = world.step(dt: 1.0 / 60.0, obstacles: o, commands: [.grabBegin(id: id, worldPoint: Vector2(x: -0.15, y: 0.0))])
        #expect(snap.balloons[0].layer == .front)

        // Releasing while still behind the window restores .behind
        snap = world.step(dt: 1.0 / 60.0, obstacles: o, commands: [.grabEnd])
        #expect(snap.balloons[0].layer == .behind)

        // Grab again, drag out to clear space (x = 0.85), then release -> becomes .normal
        snap = world.step(dt: 1.0 / 60.0, obstacles: o, commands: [.grabBegin(id: id, worldPoint: Vector2(x: -0.15, y: 0.0))])
        for f in 1...40 {
            let x = -0.15 + 1.0 * Double(f) / 40.0
            snap = world.step(dt: 1.0 / 60.0, obstacles: o, commands: [.grabMove(worldPoint: Vector2(x: x, y: 0.0))])
        }
        snap = world.step(dt: 1.0 / 60.0, obstacles: o, commands: [.grabEnd])
        #expect(snap.balloons[0].layer == .normal)
    }
}
