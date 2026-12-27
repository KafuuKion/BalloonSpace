import AppKit
import BalloonCore
import BalloonSolverV3
import Testing
@testable import BalloonSpace

// Supply only the fields consumed by the live host. No events enter the OS queue.
private final class PressureTestEvent: NSEvent {
    var kind: EventType = .pressure
    var flags: ModifierFlags = []
    var value: Float = 0
    private let stamp = ProcessInfo.processInfo.systemUptime
    override var type: EventType { kind }
    override var modifierFlags: ModifierFlags { flags }
    override var timestamp: TimeInterval { stamp }
    override var pressure: Float { value }
    override var stage: Int { 1 }
    override var stageTransition: CGFloat { 0 }
    override var associatedEventsMask: EventTypeMask { .pressure }
    override var pressureBehavior: PressureBehavior { .primaryGeneric }

    static func make(_ kind: EventType, _ flags: ModifierFlags, pressure: Float = 0) -> PressureTestEvent {
        let event = PressureTestEvent()
        event.kind = kind
        event.flags = flags
        event.value = pressure
        return event
    }
}

@Suite @MainActor
struct PressureInputIntegrationTests {
    @Test func rapidShiftChangesRespectDepthSlewWithoutNewPressureSamples() throws {
        let coordinator = try PressureGestureCoordinator<Int>()
        let attachment = try coordinator.attach(owner: UUID(), surface: UUID())
        let calibration = try coordinator.installCalibration(on: attachment, behavior: .generic)
        let range = StageRange(baseline: 0.25, saturation: 0.75, hysteresis: 0.03)
        let config = PressureConfiguration(enabled: true, mode: .depthPress, ranges: [1: range])
        try coordinator.configure(config, for: calibration, now: 0)
        let accepted = try coordinator.accept(on: attachment, ordinaryGeneration: 1, target: 1,
                                              route: .grab, isLeftMouseDown: true, hasPressureEvents: true,
                                              timestamp: 0, now: 0)
        let lease = try #require(accepted)
        var previous = coordinator.pressure(lease, timestamp: 0.05, pressure: 0.75, stage: 1,
                                            behavior: .generic, now: 0.05).depth
        #expect(previous > 0)
        for (index, shift) in [true, false, true, false, true].enumerated() {
            let time = 0.05 + Double(index + 1) * 0.01
            let next = coordinator.modifiers(lease, timestamp: time, now: time, shift: shift, command: false).depth
            #expect(shift ? next < previous : next > previous)
            #expect(abs(next - previous) <= config.slewPerSecond * 0.01 + 1e-12)
            previous = next
        }
        #expect(coordinator.tick(lease, now: 0.2).depth < 0)
        #expect(coordinator.activeLease == lease)
    }

    @Test(arguments: [PressureMode.amplify, .depthPress], [false, true])
    func pressureDuringOneHold(mode: PressureMode, command: Bool) async throws {
        let point = Vector2(x: 0.7, y: 0.45)
        let snapshot = SolverV3RuntimeWorld().step(dt: 0, obstacles: ObstacleSnapshot(timestamp: 0, displays: [
            DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.4, height: 0.9))
        ]), commands: [
            .restoreBalloon(shape: .round, color: .ice, position: point, fill: 1,
                            species: .air, tied: true, autoInflating: false, layer: .normal)
        ])
        let id = try #require(snapshot.balloons.first?.id)
        let router = InputRouter()
        router.snapshot = { snapshot }
        router.toWorld = { _ in point }
        var commands: [WorldCommand] = []
        router.send = { commands += $0 }
        var outputs: [PressureOutput] = []
        let host = try AppKitPressureHost<BalloonID>(owner: UUID(), surface: UUID(),
                                                      cancellationClock: PressureHostCancellationClock()) { target, output, _ in
            #expect(target == id)
            outputs.append(output)
        }
        host.currentHold = { [weak router] in router?.currentPressureHold }
        router.pressureGestureChanged = { [weak host] observation in host?.observe(observation) }
        let calibration = try host.installCalibration(behavior: .generic)
        let range = StageRange(baseline: 0.25, saturation: 0.75, hysteresis: 0.03)
        try host.configure(PressureConfiguration(enabled: true, mode: mode, ranges: [1: range],
                                                 slewPerSecond: 100), for: calibration)
        let initial: NSEvent.ModifierFlags = command ? .command : []
        let down = PressureTestEvent.make(.leftMouseDown, initial)
        host.mouseDown(down, currentGesture: { router.pressureGestureIdentity }) { token in
            router.mouseDown(at: .zero, modifiers: initial, rightButton: false,
                             timestamp: down.timestamp, pressureDispatch: token)
        }
        let hold = try #require(router.currentPressureHold)
        #expect(hold.target == id)
        #expect(hold.usesSurfaceForce == command)
        var expected: [WorldCommand] = [.grabBegin(id: id, worldPoint: point)]
        if command { expected.append(.surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)) }
        #expect(commands == expected)

        // The host uses uptime. At 100 units/s a full +1 to -1 reversal takes 20ms.
        func settled() async throws -> PressureOutput {
            try await Task.sleep(for: .milliseconds(25))
            host.tick()
            return try #require(outputs.last)
        }
        func checkHeavy(_ output: PressureOutput, reversed: Bool) {
            #expect(output.armed)
            #expect(output.appliedMode == mode)
            #expect(output.grabMultiplier == (mode == .amplify ? 2 : 1))
            #expect(output.commandPullMultiplier == (mode == .amplify && command ? 2 : 1))
            #expect(output.depth == (mode == .depthPress ? (reversed ? -1 : 1) : 0))
        }
        host.pressureChange(PressureTestEvent.make(.pressure, initial, pressure: 0.75))
        checkHeavy(try await settled(), reversed: false)

        // Releasing Command does not replace an accepted surface hold.
        for flags: NSEvent.ModifierFlags in [.shift, []] {
            let event = PressureTestEvent.make(.flagsChanged, flags)
            let deliver = try #require(host.captureAuxiliary(event))
            router.flagsChanged(flags, timestamp: event.timestamp)
            deliver()
            let reversed = flags.contains(.shift)
            if command { expected.append(.surfaceForceSet(mode: reversed ? .pull : .press, boosted: false)) }
            checkHeavy(try await settled(), reversed: reversed)
            #expect(commands == expected)
        }

        host.pressureChange(PressureTestEvent.make(.pressure, [], pressure: 0.25))
        let baseline = try #require(outputs.last)
        #expect(!baseline.armed)
        #expect(baseline.grabMultiplier == 1 && baseline.commandPullMultiplier == 1 && baseline.depth == 0)
        #expect(router.currentPressureHold == hold)
        #expect(commands == expected)

        host.pressureChange(PressureTestEvent.make(.pressure, [], pressure: 0.75))
        checkHeavy(try await settled(), reversed: false)
        let release = try #require(host.captureAuxiliary(PressureTestEvent.make(.leftMouseUp, [])))
        router.mouseUp(at: .zero, modifiers: [], rightButton: false)
        release()
        if command { expected.append(.surfaceForceEnd) }
        expected.append(.grabEnd)
        #expect(commands == expected)
        #expect(router.currentPressureHold == nil)
        let ended = try #require(outputs.last)
        #expect(!ended.armed)
        #expect(ended.grabMultiplier == 1 && ended.commandPullMultiplier == 1 && ended.depth == 0)
        let count = outputs.count
        host.pressureChange(PressureTestEvent.make(.pressure, [], pressure: 0.75))
        #expect(outputs.count == count)
    }
}
