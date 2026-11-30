import AppKit

// FUTURE ONLY: r4b base native typechecked; this r5 publication change is separate.
// Nil host remains the product default.
// Reuses verified r3 coordinator/gate, never instantiate AppKitPressureAdapter.
@MainActor
final class AppKitPressureHost<Target: Equatable> {
    typealias Coordinator = PressureGestureCoordinator<Target>
    private let coordinator: Coordinator
    private let gate = PressureRouterObservationGate<Target>()
    private let epoch: Coordinator.Attachment
    private let sink: (Target, PressureOutput, UUID) -> Void
    struct Demand {
        let lease: Coordinator.Lease
        let routerIdentity: PressureRouterGestureID
        let output: PressureOutput
        let sourceSampleTimestamp: Double?
        let cancellationEpoch: UUID
        var isRetirement = false
    }
    // Optional richer publication, not a consumer/enable switch. Its receiver must
    // bind this exact lease at ordinary pending-command consumption, not by target.
    var demandSink: ((Demand) -> Void)?
    // Live query, owned by InputRouter. No cached ordinary receipt/generation.
    var currentHold: () -> PressureRouterHold<Target>? = { nil }
    // MainActor synchronous handoff to the World queue, before this same router
    // can process another event. false leaves the new pressure lifetime neutral.
    var resumeDemandSink: ((Demand) -> Bool)?
    private var publishedRouterIdentity: PressureRouterGestureID?
    private var publishedLease: Coordinator.Lease?
    private var publishedTarget: Target?
    private var publication = UUID()
    private var valid = true
    var didInvalidate: (() -> Void)?
    private let cancellationClock: PressureHostCancellationClock
    let cancellationEpoch: UUID

    init(owner: UUID, surface: UUID, cancellationClock: PressureHostCancellationClock, sink: @escaping (Target, PressureOutput, UUID) -> Void) throws {
        self.cancellationClock = cancellationClock
        self.cancellationEpoch = cancellationClock.current()
        coordinator = try Coordinator()
        epoch = try coordinator.attach(owner: owner, surface: surface)
        self.sink = sink
        gate.ended = { [weak self] lease in
            guard let self else { return }
            _ = self.coordinator.end(lease)
            self.publish()
        }
    }
    // Router hook carries the actual r3 opaque gesture/dispatch identity.
    func observe(_ observation: PressureRouterObservation<Target>) {
        guard admitted() else { return }
        gate.observe(observation, on: epoch)
    }
    func installCalibration(behavior: PressureBehaviorKind, stage: Int = 1) throws -> Coordinator.Calibration {
        defer { publish() }
        return try coordinator.installCalibration(on: epoch, behavior: behavior, stage: stage)
    }
    // Settings draft reads the exact existing calibration binding; no fabricated scope.
    func calibrationProfile(for calibration: Coordinator.Calibration) throws -> PressureProfile {
        guard admitted() else { throw Coordinator.LifecycleError.noAttachment }
        return try coordinator.calibrationProfile(for: calibration)
    }
    func configure(_ value: PressureConfiguration, for calibration: Coordinator.Calibration) throws {
        defer { publish() }
        _ = try coordinator.configure(value, for: calibration, now: ProcessInfo.processInfo.systemUptime)
    }
    func invalidateCalibration(_ captured: Coordinator.Calibration) throws {
        defer { publish() }
        _ = try coordinator.invalidateCalibration(captured)
    }
    func invalidate() {
        let notify = valid ? didInvalidate : nil
        valid = false
        _ = try? coordinator.invalidateAttachment(epoch)
        publish()
        notify?() // once; callbacks cannot resurrect this host or recur forever
    }
    // ALL left/right down routes must be wrapped. The ordinary closure runs ONCE,
    // including rejected clicks. A nil token means disabled/unattached legacy routing.
    func mouseDown(_ event: NSEvent, currentGesture: () -> PressureRouterGestureID?,
                   ordinary: (PressureRouterDispatchID?) -> Void) {
        guard admitted(), event.type == .leftMouseDown || event.type == .rightMouseDown else {
            ordinary(nil); return
        }
        let stamp = event.timestamp
        let flags = event.modifierFlags
        let left = event.type == .leftMouseDown
        let capable = left && event.associatedEventsMask.contains(.pressure)
        let now = ProcessInfo.processInfo.systemUptime
        let accepted = gate.dispatch(on: epoch, currentGesture: currentGesture) { ordinary($0) }
        guard let accepted else { publish(); return }
        // No sink, await or user callback between accept and bind.
        do {
            if let lease = try coordinator.accept(on: epoch, ordinaryGeneration: accepted.generation,
                target: accepted.target, route: .grab, isLeftMouseDown: left,
                hasPressureEvents: capable, timestamp: stamp, now: now,
                shift: flags.contains(.shift), command: flags.contains(.command)) {
                gate.bind(accepted, to: lease)
            }
        } catch { /* identity exhaustion already fails neutral */ }
        publish()
    }
    // Called only by the receiving overlay view, never by a global monitor.
    func pressureChange(_ event: NSEvent) {
        guard admitted(), event.type == .pressure else { return }
        guard let lease = coordinator.activeLease else {
            resumeFromFreshPressure(timestamp:event.timestamp,pressure:Double(event.pressure),
                stage:event.stage,transition:Double(event.stageTransition),behavior:Self.kind(event.pressureBehavior),
                now:ProcessInfo.processInfo.systemUptime,shift:event.modifierFlags.contains(.shift),
                command:event.modifierFlags.contains(.command))
            publish();return
        }
        _ = coordinator.pressure(lease, timestamp: event.timestamp,
            pressure: Double(event.pressure), stage: event.stage,
            transition: Double(event.stageTransition), behavior: Self.kind(event.pressureBehavior),
            now: ProcessInfo.processInfo.systemUptime,
            shift: event.modifierFlags.contains(.shift), command: event.modifierFlags.contains(.command))
        publish()
    }
    private func resumeFromFreshPressure(timestamp:Double,pressure:Double,stage:Int,
        transition:Double,behavior:PressureBehaviorKind,now:Double,shift:Bool,command:Bool) {
        guard admitted(),let hold=currentHold(),let sink=resumeDemandSink else {return}
        do {
            guard let lease=try coordinator.resume(on:epoch,hold:hold,timestamp:timestamp,
                pressure:pressure,stage:stage,transition:transition,behavior:behavior,now:now,
                shift:shift,command:command) else {return}
            guard admitted(),currentHold()==hold else {_ = coordinator.end(lease);return}
            let demand=Demand(lease:lease,routerIdentity:hold.identity,output:output(for: hold.identity),
                sourceSampleTimestamp:coordinator.pressureSampleTimestamp,cancellationEpoch:cancellationEpoch)
            guard sink(demand),admitted(),currentHold()==hold,coordinator.activeLease==lease else {
                _ = coordinator.end(lease);return
            }
            gate.bindCurrent(hold,on:epoch,to:lease)
        } catch { /* exhaustion/invalid epoch remains neutral */ }
    }
    // Capture BEFORE ordinary routing; deliver AFTER it. Never recapture a new lease
    // after an ordinary callback reenters/replaces the target. Original flags timestamp
    // is distinct from delivery uptime. This method does not dispatch ordinary input.
    func captureAuxiliary(_ event: NSEvent) -> (() -> Void)? {
        guard admitted(), let lease = coordinator.activeLease,
              event.type == .flagsChanged || event.type == .leftMouseDragged || event.type == .leftMouseUp else { return nil }
        let type = event.type, stamp = event.timestamp, flags = event.modifierFlags
        return { [weak self] in
            guard let self, self.admitted() else { return }
            let now = ProcessInfo.processInfo.systemUptime
            switch type {
            case .flagsChanged:
                _ = self.coordinator.modifiers(lease, timestamp: stamp, now: now,
                    shift: flags.contains(.shift), command: flags.contains(.command))
            case .leftMouseDragged:
                _ = self.coordinator.drag(lease, timestamp: stamp, now: now,
                    shift: flags.contains(.shift), command: flags.contains(.command))
            case .leftMouseUp: _ = self.coordinator.end(lease)
            default: return
            }
            self.publish()
        }
    }
    func tick() {
        guard admitted(), let lease = coordinator.activeLease else { return }
        _ = coordinator.tick(lease, now: ProcessInfo.processInfo.systemUptime)
        publish()
    }
    private func admitted() -> Bool {
        guard valid else { return false }
        guard cancellationClock.isCurrent(cancellationEpoch) else { invalidate(); return false }
        return true
    }
    private func output(for identity: PressureRouterGestureID?) -> PressureOutput {
        var output = coordinator.output
        let hold = currentHold()
        // The router fixes the action at mouse-down and keeps it until release.
        // Raw Command flags can change while that same surface hold is active.
        let usesSurfaceForce = hold?.identity == identity && hold?.usesSurfaceForce == true
        output.commandPullMultiplier = usesSurfaceForce ? output.grabMultiplier : 1
        return output
    }
    private func publish() {
        if valid && !cancellationClock.isCurrent(cancellationEpoch) { invalidate(); return }

        let revision = UUID(); publication = revision
        let lease = coordinator.activeLease
        let target = lease?.target
        let identity = lease.flatMap { gate.identity(for: $0) }
        let output = output(for: identity)
        let old = publishedTarget
        let oldIdentity = publishedRouterIdentity
        let oldLease = publishedLease
        publishedRouterIdentity = identity
        publishedLease = lease
        publishedTarget = target // mutate ownership BEFORE any external callback
        if let old, old != target {
            sink(old, PressureOutput(), cancellationEpoch)
            guard publication == revision, coordinator.activeLease == lease else { return }
            if let oldLease, let oldIdentity {
                demandSink?(Demand(lease: oldLease, routerIdentity: oldIdentity, output: PressureOutput(),
                    sourceSampleTimestamp: nil, cancellationEpoch: cancellationEpoch, isRetirement: true))
            }
            guard publication == revision, coordinator.activeLease == lease, admitted() else { return }
        }
        if let target, let lease, let identity = gate.identity(for: lease), admitted() {
            let sourceTime = coordinator.pressureSampleTimestamp
            sink(target, output, cancellationEpoch)
            guard publication == revision, coordinator.activeLease == lease, admitted() else { return }
            demandSink?(Demand(lease: lease, routerIdentity: identity, output: output,
                sourceSampleTimestamp: sourceTime, cancellationEpoch: cancellationEpoch))
        }
    }
    private static func kind(_ value: NSEvent.PressureBehavior) -> PressureBehaviorKind {
        switch value {
        case .primaryClick: return .click
        case .primaryGeneric: return .generic
        case .primaryAccelerator: return .accelerator
        case .primaryDeepClick: return .deepClick
        case .primaryDeepDrag: return .deepDrag
        default: return .unavailable
        }
    }
}
