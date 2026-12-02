import AppKit
import Foundation

/// Canonical storage order is the user's order; matching remains case-sensitive.
enum ApplicationEnergyTargets {
    static func normalized(_ identifiers: [String], ownBundleIdentifier: String) -> [String] {
        var seen = Set<String>()
        return identifiers.compactMap {
            let identifier = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !identifier.isEmpty, identifier != ownBundleIdentifier,
                  seen.insert(identifier).inserted else { return nil }
            return identifier
        }
    }

    enum SelectionError: Error, Equatable {
        case notAnApplication, missingIdentifier, ownApplication
    }

    static func identifier(forApplicationAt url: URL, ownBundleIdentifier: String) -> Result<String, SelectionError> {
        guard url.isFileURL, url.pathExtension.lowercased() == "app" else { return .failure(.notAnApplication) }
        guard let bundle = Bundle(url: url),
              bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
              let raw = bundle.bundleIdentifier else { return .failure(.missingIdentifier) }
        let identifier = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty else { return .failure(.missingIdentifier) }
        guard identifier != ownBundleIdentifier else { return .failure(.ownApplication) }
        return .success(identifier)
    }
}

struct ApplicationEnergyProcess: Equatable, Hashable, Sendable {
    let bundleIdentifier: String
    let processIdentifier: pid_t
    let launchDate: Date?
}

/// Pure state machine. The workspace adapter reconciles complete snapshots so an
/// unavailable launchDate never makes PID reuse an unverified process identity.
struct ApplicationEnergySourceMonitor: Equatable {
    private(set) var targetBundleIdentifiers: Set<String>
    private(set) var runningBundleByPID: [pid_t: String] = [:]
    private(set) var runningLaunchDateByPID: [pid_t: Date] = [:]
    private(set) var retainedAfterExit: Bool
    let ownBundleIdentifier: String
    private(set) var autoDeactivateAfterLastTargetExit: Bool

    init(targetBundleIdentifiers: [String] = [], ownBundleIdentifier: String,
         autoDeactivateAfterLastTargetExit: Bool = true, retainedAfterExit: Bool = false) {
        self.ownBundleIdentifier = ownBundleIdentifier
        self.targetBundleIdentifiers = Set(ApplicationEnergyTargets.normalized(targetBundleIdentifiers, ownBundleIdentifier: ownBundleIdentifier))
        self.autoDeactivateAfterLastTargetExit = autoDeactivateAfterLastTargetExit
        self.retainedAfterExit = retainedAfterExit && !autoDeactivateAfterLastTargetExit && !self.targetBundleIdentifiers.isEmpty
    }

    var hasRunningTarget: Bool { !runningBundleByPID.isEmpty }
    var isActive: Bool { hasRunningTarget || retainedAfterExit }
    var runningTargetProcessCount: Int { runningBundleByPID.count }

    mutating func seed(alreadyRunning processes: [ApplicationEnergyProcess]) {
        let wasRunning = hasRunningTarget
        let previousBundles = runningBundleByPID
        let previousLaunchDates = runningLaunchDateByPID
        runningBundleByPID.removeAll(keepingCapacity: true)
        runningLaunchDateByPID.removeAll(keepingCapacity: true)
        for process in processes {
            insert(process)
            let pid = process.processIdentifier
            if process.launchDate == nil, previousBundles[pid] == process.bundleIdentifier,
               runningBundleByPID[pid] == process.bundleIdentifier,
               runningLaunchDateByPID[pid] == nil {
                runningLaunchDateByPID[pid] = previousLaunchDates[pid]
            }
        }
        // An optional launch date appearing or disappearing is not a process
        // transition. A date change between two known values is a new generation.
        if hasRunningTarget, previousBundles == runningBundleByPID,
           !runningLaunchDateByPID.contains(where: { pid, date in
               previousLaunchDates[pid].map { $0 != date } ?? false
           }) { return }
        applyLastTargetExitIfNeeded(wasRunning: wasRunning)
    }

    mutating func receiveLaunch(_ process: ApplicationEnergyProcess) {
        guard process.processIdentifier > 0, !process.bundleIdentifier.isEmpty else { return }
        if let current = runningLaunchDateByPID[process.processIdentifier] {
            if let event = process.launchDate, event < current { return }
            if process.launchDate == nil, runningBundleByPID[process.processIdentifier] == process.bundleIdentifier { return }
        }
        let wasRunning = hasRunningTarget
        insert(process)
        applyLastTargetExitIfNeeded(wasRunning: wasRunning)
    }

    mutating func receiveTerminate(_ process: ApplicationEnergyProcess) {
        guard process.processIdentifier > 0,
              runningBundleByPID[process.processIdentifier] == process.bundleIdentifier else { return }
        // A date-less event cannot disprove the identity of a known generation.
        // Live observers use a fresh snapshot for this case, rather than this helper.
        if let current = runningLaunchDateByPID[process.processIdentifier], current != process.launchDate { return }
        let wasRunning = hasRunningTarget
        runningBundleByPID.removeValue(forKey: process.processIdentifier)
        runningLaunchDateByPID.removeValue(forKey: process.processIdentifier)
        applyLastTargetExitIfNeeded(wasRunning: wasRunning)
    }

    mutating func setTargets(_ identifiers: [String], alreadyRunning processes: [ApplicationEnergyProcess]) {
        let targets = Set(ApplicationEnergyTargets.normalized(identifiers, ownBundleIdentifier: ownBundleIdentifier))
        // Removing a target from Settings is not an application exit. Compare
        // the next snapshot only against processes still selected by this edit.
        runningBundleByPID = runningBundleByPID.filter { targets.contains($0.value) }
        runningLaunchDateByPID = runningLaunchDateByPID.filter { runningBundleByPID[$0.key] != nil }
        targetBundleIdentifiers = targets
        seed(alreadyRunning: processes)
    }

    mutating func setAutoDeactivateAfterLastTargetExit(_ enabled: Bool) {
        let wasEnabled = autoDeactivateAfterLastTargetExit
        autoDeactivateAfterLastTargetExit = enabled
        if enabled { retainedAfterExit = false }
        else if wasEnabled && hasRunningTarget { retainedAfterExit = true }
    }

    mutating func setRetainedAfterExit(_ retained: Bool) {
        retainedAfterExit = retained && !autoDeactivateAfterLastTargetExit && !targetBundleIdentifiers.isEmpty
    }

    mutating func releaseRetainedSourceManually() { retainedAfterExit = false }

    private mutating func insert(_ process: ApplicationEnergyProcess) {
        guard process.processIdentifier > 0, !process.bundleIdentifier.isEmpty else { return }
        if let current = runningLaunchDateByPID[process.processIdentifier], let event = process.launchDate, event < current { return }
        runningBundleByPID.removeValue(forKey: process.processIdentifier)
        runningLaunchDateByPID.removeValue(forKey: process.processIdentifier)
        guard targetBundleIdentifiers.contains(process.bundleIdentifier) else { return }
        runningBundleByPID[process.processIdentifier] = process.bundleIdentifier
        if let date = process.launchDate { runningLaunchDateByPID[process.processIdentifier] = date }
    }

    private mutating func applyLastTargetExitIfNeeded(wasRunning: Bool) {
        if targetBundleIdentifiers.isEmpty || autoDeactivateAfterLastTargetExit { retainedAfterExit = false }
        // Save activation immediately: the target may exit while BalloonSpace
        // itself is offline. Manual release still leaves running targets active.
        else if hasRunningTarget || wasRunning { retainedAfterExit = true }
    }
}

/// Injection boundary for lifecycle tests; the product implementation uses only
/// public NSWorkspace notifications and KVO, with no timer, AX or process control.
@MainActor
protocol ApplicationEnergyProcessSource: AnyObject {
    func start(onChange: @escaping @MainActor () -> Void)
    func snapshot() -> [ApplicationEnergyProcess]
    func stop()
}

/// Nonisolated lifetime owner makes cancellation safe even during owner teardown.
private final class WorkspaceApplicationObservations {
    let center: NotificationCenter
    var tokens: [NSObjectProtocol] = []
    var observation: NSKeyValueObservation?
    init(center: NotificationCenter) { self.center = center }
    deinit {
        observation?.invalidate()
        for token in tokens { center.removeObserver(token) }
    }
}

@MainActor
final class WorkspaceApplicationEnergyProcessSource: ApplicationEnergyProcessSource {
    private let workspace: NSWorkspace
    private var observations: WorkspaceApplicationObservations?
    private var onChange: (@MainActor () -> Void)?
    private var generation = 0

    init(workspace: NSWorkspace = .shared) { self.workspace = workspace }

    func start(onChange: @escaping @MainActor () -> Void) {
        stop()
        self.onChange = onChange
        let generation = self.generation
        let lifetime = WorkspaceApplicationObservations(center: workspace.notificationCenter)
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            lifetime.tokens.append(workspace.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // Reconcile after the run loop updates its runningApplications cache.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == generation else { return }
                    self.onChange?()
                }
            })
        }
        // Apple documents runningApplications as observable. Reconcile its complete
        // list, including apps with no windows, before/after lifecycle events.
        lifetime.observation = workspace.observe(\.runningApplications, options: []) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == generation else { return }
                self.onChange?()
            }
        }
        observations = lifetime
    }

    func snapshot() -> [ApplicationEnergyProcess] {
        workspace.runningApplications.compactMap { app in
            guard !app.isTerminated, let identifier = app.bundleIdentifier else { return nil }
            return ApplicationEnergyProcess(bundleIdentifier: identifier, processIdentifier: app.processIdentifier, launchDate: app.launchDate)
        }
    }

    func stop() {
        generation += 1
        onChange = nil
        observations = nil
    }
}

/// All mutable live state, including start/stop/configuration and callbacks,
/// belongs to the main actor. Persistence is performed by the AppDelegate callback.
@MainActor
final class ApplicationEnergySourceController {
    private let source: any ApplicationEnergyProcessSource
    private(set) var monitor: ApplicationEnergySourceMonitor
    private var started = false
    var onChange: (@MainActor (_ active: Bool, _ retained: Bool) -> Void)?
    var isActive: Bool { monitor.isActive }
    var retainedAfterExit: Bool { monitor.retainedAfterExit }

    init(ownBundleIdentifier: String, source: (any ApplicationEnergyProcessSource)? = nil) {
        self.source = source ?? WorkspaceApplicationEnergyProcessSource()
        monitor = ApplicationEnergySourceMonitor(ownBundleIdentifier: ownBundleIdentifier)
    }

    func start(settings: AppSettings) {
        guard !started else { configure(settings: settings); return }
        started = true
        monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: settings.applicationEnergySavingTargetBundleIdentifiers,
            ownBundleIdentifier: monitor.ownBundleIdentifier, autoDeactivateAfterLastTargetExit: settings.applicationEnergySourceAutoDeactivate,
            retainedAfterExit: settings.applicationEnergySourceRetained)
        if !monitor.targetBundleIdentifiers.isEmpty {
            observeSource()
            monitor.seed(alreadyRunning: source.snapshot())
        }
        onChange?(isActive, retainedAfterExit)
    }

    func configure(settings: AppSettings) {
        guard started else { return }
        let before = monitor
        let switchedToRetaining = monitor.autoDeactivateAfterLastTargetExit && !settings.applicationEnergySourceAutoDeactivate
        monitor.setAutoDeactivateAfterLastTargetExit(settings.applicationEnergySourceAutoDeactivate)
        monitor.setRetainedAfterExit(settings.applicationEnergySourceRetained)
        let targets = Set(ApplicationEnergyTargets.normalized(settings.applicationEnergySavingTargetBundleIdentifiers, ownBundleIdentifier: monitor.ownBundleIdentifier))
        if targets != monitor.targetBundleIdentifiers {
            if targets.isEmpty {
                source.stop()
                monitor.setTargets([], alreadyRunning: [])
            } else {
                if monitor.targetBundleIdentifiers.isEmpty { observeSource() }
                monitor.setTargets(Array(targets), alreadyRunning: source.snapshot())
            }
            // Imported configuration may supply both a new nonempty target list
            // and a saved latch. Validate the latch against the final targets.
            if settings.applicationEnergySourceRetained { monitor.setRetainedAfterExit(true) }
        }
        if switchedToRetaining && monitor.hasRunningTarget { monitor.setRetainedAfterExit(true) }
        publishChange(from: before)
    }

    func releaseRetainedSourceManually() {
        let before = monitor
        monitor.releaseRetainedSourceManually()
        publishChange(from: before)
    }

    func stop() {
        guard started else { return }
        started = false
        if !monitor.targetBundleIdentifiers.isEmpty { source.stop() }
    }

    private func observeSource() {
        source.start { [weak self] in self?.reconcile() }
    }

    private func reconcile() {
        guard started, !monitor.targetBundleIdentifiers.isEmpty else { return }
        let before = monitor
        monitor.seed(alreadyRunning: source.snapshot())
        publishChange(from: before)
    }

    private func publishChange(from before: ApplicationEnergySourceMonitor) {
        guard before.isActive != isActive || before.retainedAfterExit != retainedAfterExit else { return }
        onChange?(isActive, retainedAfterExit)
    }
}
