import Foundation
import BalloonCore

/// AppDelegate owns this value under its existing lock. Asynchronous producers
/// capture this identity at origin; reset/release cancel it before new admission.
struct StartupCommandTransfer {
    enum Phase: Equatable { case ready, released, starting }
    enum SubmissionResult: Equatable {
        case accepted, scheduled, deferredConfiguration, canceled, unavailable, rejectedBusy, ignored
        case rejectedUnsupportedControl(String)
    }
    private(set) var phase: Phase
    private var releasedConfiguration: [WorldCommand] = []
    private var deferredStartupConfiguration: [WorldCommand] = []
    private var deferredStartupScheduled = false
    init(released: Bool = false) { phase = released ? .released : .ready }

    private func isConfiguration(_ command: WorldCommand) -> Bool {
        switch command {
        case .registerMesh, .applySettings, .setNextGas, .pause, .resume, .selectionChanged: return true
        default: return false
        }
    }
    /// Checked before normalization and again under the App publication lock.
    /// Released configuration remains raw intent, without a batch or revision.
    func admission(_ value: [WorldCommand], sourceGeneration: Int,
                   startupGeneration: Int? = nil, reset: Bool = false) -> SubmissionResult {
        guard isCurrent(sourceGeneration),
              startupGeneration.map({ matches($0) }) ?? true else { return .canceled }
        switch phase {
        case .released:
            return !value.isEmpty && value.allSatisfy(isConfiguration) ? .deferredConfiguration : .unavailable
        case .starting:
            if startupGeneration != nil || reset { return .accepted }
            let safe = value.allSatisfy { command in
                if case .removeBalloon = command { return true }
                return isConfiguration(command)
            }
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            // Pause/selection/environment retargets cannot enter the setup envelope.
            return !value.isEmpty && value.allSatisfy(isConfiguration) ? .deferredConfiguration : .unavailable
            #else
            return safe ? .accepted : .unavailable
            #endif
        case .ready: return .accepted
        }
    }
    @discardableResult
    mutating func deferReleasedConfiguration(_ value: [WorldCommand], sourceGeneration: Int) -> SubmissionResult {
        let result = admission(value, sourceGeneration: sourceGeneration)
        guard result == .deferredConfiguration else { return result }
        if phase == .starting { deferredStartupConfiguration.append(contentsOf: value) }
        else { releasedConfiguration.append(contentsOf: value) }
        return result
    }
    /// Run after the startup archive factory, before assigning its batch.
    /// Latest user configuration takes precedence over captured archive defaults.
    @discardableResult
    mutating func appendReleasedConfiguration(pendingCommands: inout [WorldCommand]) -> GasSpecies? {
        precondition(phase == .starting)
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        // Final settings and the catalog already initialize the new World. Fold
        // those released intents; retain later pause/selection/gas intent for ready.
        for command in releasedConfiguration {
            switch command {
            case .applySettings, .registerMesh: break
            case .selectionChanged: deferredStartupConfiguration.append(.selectionChanged(ids: []))
            default: deferredStartupConfiguration.append(command)
            }
        }
        releasedConfiguration.removeAll()
        return nil
        #else
        pendingCommands.append(contentsOf: releasedConfiguration)
        var nextGas: GasSpecies?
        for command in releasedConfiguration {
            if case let .setNextGas(species) = command { nextGas = species }
        }
        releasedConfiguration.removeAll()
        return nextGas
        #endif
    }
    /// Ownership stays here until the main-queue enqueue actually accepts it.
    mutating func scheduleDeferredConfiguration() -> Ticket? {
        guard phase == .ready, !deferredStartupScheduled, !deferredStartupConfiguration.isEmpty else { return nil }
        deferredStartupScheduled = true
        return Ticket(commands: deferredStartupConfiguration, generation: generation)
    }
    @discardableResult
    mutating func acknowledgeDeferredConfiguration(_ ticket: Ticket) -> Bool {
        guard isCurrent(ticket.generation), deferredStartupScheduled,
              ticket.commands.count <= deferredStartupConfiguration.count else { return false }
        deferredStartupConfiguration.removeFirst(ticket.commands.count)
        deferredStartupScheduled = false
        return true
    }
    /// No old assigned batch/fence survives a new startup admission.
    mutating func beginStartup(pendingCommands: inout [WorldCommand]) {
        cancelForReset(pendingCommands: &pendingCommands)
        phase = .starting
    }
    mutating func completeStartup(admitted: Bool) {
        if phase == .starting && admitted && !hasPending { phase = .ready }
    }

    #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE
    var lifecycleConfigurationOwnership: (released: Int, deferred: Int, scheduled: Bool) {
        (releasedConfiguration.count, deferredStartupConfiguration.count, deferredStartupScheduled)
    }
    #endif
    struct Ticket {
        let commands: [WorldCommand]
        let generation: Int
    }
    private(set) var generation = 0
    private(set) var connectionScope: AnyObject = NSObject()
    private var commands: [WorldCommand]?
    private(set) var isScheduled = false
    var isDeferred: Bool { commands != nil }
    var hasPending: Bool { isDeferred || isScheduled }

    private mutating func advance() {
        precondition(generation < Int.max, "Startup transfer generation exhausted")
        generation += 1
        connectionScope = NSObject()
    }
    @discardableResult mutating func deferCommands(_ value: [WorldCommand]) -> Int {
        advance()
        commands = value
        isScheduled = false
        phase = .starting
        return generation
    }
    mutating func cancel() {
        advance()
        commands = nil
        isScheduled = false
    }
    mutating func cancelForReset(pendingCommands: inout [WorldCommand]) {
        cancel()
        deferredStartupScheduled = false
        // Keep mesh/settings/next-gas ownership already accepted by this world;
        // discard superseded body/connection operations and their old fences.
        pendingCommands = pendingCommands.filter { command in
            switch command {
            case .registerMesh, .applySettings, .setNextGas, .pause, .resume, .selectionChanged: return true
            default: return false
            }
        }
    }
    mutating func cancelForWorldReplacement(pendingCommands: inout [WorldCommand]) {
        cancel()
        pendingCommands.removeAll()
        releasedConfiguration.removeAll()
        deferredStartupConfiguration.removeAll()
        deferredStartupScheduled = false
        phase = .released
    }
    func isCurrent(_ sourceGeneration: Int) -> Bool { sourceGeneration == generation }
    mutating func schedule(ready: Bool, expectedGeneration: Int? = nil) -> Ticket? {
        guard expectedGeneration == nil || expectedGeneration == generation,
              ready, let commands, !isScheduled else { return nil }
        isScheduled = true
        return Ticket(commands: commands, generation: generation)
    }
    func matches(_ value: Int) -> Bool {
        isCurrent(value) && commands != nil && isScheduled
    }
    mutating func consume(generation value: Int) -> Bool {
        guard matches(value) else { return false }
        commands = nil
        isScheduled = false
        return true
    }
}
