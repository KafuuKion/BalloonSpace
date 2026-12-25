import AppKit
import QuartzCore
import BalloonCore
import BalloonSolverV3

enum CommandSubmissionResult: Equatable {
    case accepted, ignored, refused, unavailable
}

enum StartupCommandTransfer {
    typealias SubmissionResult = CommandSubmissionResult
}

/// Pure cadence helper shared between runtime scheduling and `OperationalPreferenceTests`.
struct SimulationPowerCadence {
    static func windowGeometryChanged(_ old: [WindowObstacle], _ current: [WindowObstacle]) -> Bool {
        guard old.count == current.count else { return true }
        func sameBoundary(_ a: WindowObstacle, _ b: WindowObstacle) -> Bool {
            a.id == b.id && a.frame == b.frame && a.layer == b.layer
                && a.cornerRadius == b.cornerRadius && a.blocksAllBalloonLayers == b.blocksAllBalloonLayers
        }
        if old.elementsEqual(current, by: sameBoundary) { return false }
        let byID = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { _, newer in newer })
        return current.contains { window in
            guard let previous = byID[window.id] else { return true }
            return !sameBoundary(previous, window)
        }
    }

    static func prepareWindowWake(from previous: ObstacleSnapshot, to next: ObstacleSnapshot,
                                  interpolator: inout WindowFrameInterpolator) -> Bool {
        guard windowGeometryChanged(previous.windows, next.windows) else { return false }
        interpolator.rebase(on: previous)
        return true
    }

    let physicsStepInterval: Double
    let scheduledPhysicsInterval: Double
    let renderInterval: Double
    var renderOnPublication: Bool { renderInterval <= scheduledPhysicsInterval }

    init(level: PowerLevel, physicsHz: Int, maxRenderFPS: Int,
         reducedPhysicsHz: Int, reducedRenderFPS: Int, slowDown: Int = 1) {
        physicsStepInterval = 1.0 / Double(max(1, physicsHz))
        let scheduledHz: Int
        switch level {
        case .reduced: scheduledHz = min(physicsHz, reducedPhysicsHz)
        case .idle: scheduledHz = min(physicsHz, Int(PowerGovernor.idlePhysicsHz))
        default: scheduledHz = physicsHz
        }
        scheduledPhysicsInterval = Double(max(1, slowDown)) / Double(max(1, scheduledHz))
        renderInterval = 1.0 / Double(max(1, level == .reduced
            ? min(maxRenderFPS, reducedRenderFPS) : maxRenderFPS))
    }
}

typealias R141OwnedPowerCadence = SimulationPowerCadence

/// Owns the serial simulation queue, `SolverV3RuntimeWorld`, window-frame interpolation,
/// motion-quiet detection, power cadence timer, and immutable `WorldSnapshot` publication.
final class BalloonSimulationCoordinator: @unchecked Sendable {
    let simQueue = DispatchQueue(label: "dev.kion.balloonspace.simulation", qos: .userInteractive)
    let lock = NSRecursiveLock()

    private let world: SolverV3RuntimeWorld
    private var interpolator = WindowFrameInterpolator()
    private var quietDetector = QuietMotionDetector()
    private var timer: DispatchSourceTimer?

    private var pendingCommands: [WorldCommand] = []
    private var latestPublishedSnapshot: WorldSnapshot?
    private var latestRawObstacles = ObstacleSnapshot.empty
    private var previousStepRawObstacles = ObstacleSnapshot.empty
    private var pendingObstacleDiscontinuity = false
    private(set) var worldGeneration = UUID()

    private var pausedState = false
    private var overloadedState = false
    private var powerLevel: PowerLevel = .full
    private var physicsHz: Int = 60
    private var maxRenderFPS: Int = 60
    private var reducedPhysicsHz: Int = 15
    private var reducedRenderFPS: Int = 20
    private var slowDownFactor: Int = 1
    private var isStopped = false
    private var displayLinkDriven = false
    private var displayLinkStepInFlight = false
    private var tickStartTime: Double = ProcessInfo.processInfo.systemUptime

    let cadenceCounter = PhysicsCadenceCounter()
    var quietWakeLatch = QuietWakeLatch()
    private(set) var allQuietFlag = false
    private(set) var gestureCommandActive = false
    private(set) var effectivePhysicsSettings: PhysicsSettings

    /// Synchronous thread-safe hook invoked on `simQueue` as soon as a new `WorldSnapshot` is ready,
    /// eliminating the `DispatchQueue.main.async` hop before `CADisplayLink` renders it.
    var onSnapshotReady: ((WorldSnapshot) -> Void)?
    var onSnapshotPublished: ((WorldSnapshot) -> Void)?
    var onAllQuietChanged: ((Bool) -> Void)?
    var wakeSignalCallback: (() -> Void)?

    init(settings: AppSettings = AppSettings(), assetsDirectory: URL? = nil) {
        let phys = NC7AppliedSettings.physics(settings)
        self.effectivePhysicsSettings = phys
        self.world = SolverV3RuntimeWorld(settings: phys, assetsDirectory: assetsDirectory)
        self.physicsHz = max(1, settings.physicsHz)
        self.maxRenderFPS = max(1, settings.maxRenderFPS)
        self.reducedPhysicsHz = max(1, settings.energySavingReducedPhysicsHz)
        self.reducedRenderFPS = max(1, settings.energySavingReducedRenderFPS)
    }

    var registeredAssetsV2: [String: BalloonMeshAssetV2] {
        simQueue.sync { world.registeredAssetsV2 }
    }

    func productCustomGasSpecies(_ raw: String) -> GasSpecies? {
        if let builtIn = GasSpecies(rawValue: raw) { return builtIn }
        lock.lock()
        let custom = effectivePhysicsSettings.customGases.first(where: { $0.id == raw })
        lock.unlock()
        return custom.map { _ in GasSpecies(rawValue: raw) ?? .air }
    }

    func productCustomGasMenuEntries() -> [(species: GasSpecies, title: String)] {
        lock.lock()
        let customs = effectivePhysicsSettings.customGases
        lock.unlock()
        return customs.compactMap { def in
            guard let sp = GasSpecies(rawValue: def.id) else { return nil }
            return (sp, def.name)
        }
    }

    func permitsCommand(_ command: WorldCommand) -> Bool {
        let snap = currentSnapshot()
        switch command {
        case let .inflate(id, mode, _):
            guard let b = snap?.balloons.first(where: { $0.id == id }) else { return true }
            if b.dominantSpecies == .liquidWater && (mode == .once || mode == .toMax || mode == .fillToStandard) {
                return false
            }
            return true
        case let .autoInflate(id, on) where on:
            guard let b = snap?.balloons.first(where: { $0.id == id }) else { return true }
            return b.dominantSpecies != .liquidWater
        default:
            return true
        }
    }

    func registerRendererAssets(on renderer: BalloonRenderer?) {
        guard let renderer else { return }
        let assets = registeredAssetsV2
        for asset in assets.values {
            renderer.register(assetV2: asset)
        }
    }

    var hasPendingCommands: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !pendingCommands.isEmpty
    }

    func start(initialCommands: [WorldCommand] = [], initialObstacles: ObstacleSnapshot = .empty) {
        simQueue.async { [weak self] in
            guard let self else { return }
            self.isStopped = false
            self.lock.lock()
            self.latestRawObstacles = initialObstacles
            self.previousStepRawObstacles = initialObstacles
            self.interpolator.reset()
            self.quietDetector.reset()
            if self.powerLevel >= .frozen { self.powerLevel = .full }
            if !initialCommands.isEmpty {
                self.pendingCommands.insert(contentsOf: initialCommands, at: 0)
            }
            self.lock.unlock()
            self.stepOnQueue(dt: 1.0 / Double(max(1, self.physicsHz)))
            self.rescheduleTimerOnQueue()
        }
    }

    func stop() {
        simQueue.sync {
            isStopped = true
            timer?.cancel()
            timer = nil
        }
    }

    @discardableResult
    func enqueue(_ commands: [WorldCommand]) -> CommandSubmissionResult {
        guard !commands.isEmpty else { return .accepted }
        lock.lock()
        let wasQuiet = allQuietFlag
        let curLevel = powerLevel
        for cmd in commands {
            switch cmd {
            case .grabBegin, .dragBegin, .surfaceForceBegin, .inflateHoldBegin:
                gestureCommandActive = true
            case .grabEnd, .dragEnd, .surfaceForceEnd, .inflateHoldEnd:
                gestureCommandActive = false
            default:
                break
            }
            // Coalesce consecutive high-frequency mouse-drag moves (120-1000 Hz) so a single 60 Hz step
            // never processes 15 redundant move commands or floods wake callbacks.
            switch cmd {
            case .grabMove:
                if case .grabMove = pendingCommands.last {
                    pendingCommands[pendingCommands.count - 1] = cmd
                    continue
                }
            case .dragMove:
                if case .dragMove = pendingCommands.last {
                    pendingCommands[pendingCommands.count - 1] = cmd
                    continue
                }
            case .surfaceForceMove:
                if case .surfaceForceMove = pendingCommands.last {
                    pendingCommands[pendingCommands.count - 1] = cmd
                    continue
                }
            default:
                break
            }
            pendingCommands.append(cmd)
        }
        let latched = quietWakeLatch.request()
        let needsWake = (wasQuiet || curLevel != .full) && (latched || wasQuiet)
        lock.unlock()
        if needsWake { wakeSignalCallback?() }
        return .accepted
    }

    /// Enables vsync-locked double-buffered stepping when running at full 1:1 cadence (`powerLevel == .full`,
    /// `slowDownFactor == 1`, `physicsHz == maxRenderFPS`). Eliminates beat-frequency frame drops between
    /// an unsynchronized `DispatchSourceTimer` and `CADisplayLink`.
    func setDisplayLinkDriven(_ enabled: Bool) {
        simQueue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.displayLinkDriven = enabled
            self.lock.unlock()
            self.rescheduleTimerOnQueue()
        }
    }

    /// Kicks one async simulation step for the next vsync frame while the main thread submits the current frame.
    /// No-op when not in vsync-locked mode or if a step is already in flight on `simQueue`.
    func stepAsyncFromDisplayLink() {
        lock.lock()
        let useLink = displayLinkDriven
            && !isStopped
            && powerLevel == .full
            && slowDownFactor == 1
            && physicsHz == maxRenderFPS
        guard useLink, !displayLinkStepInFlight else {
            lock.unlock()
            return
        }
        displayLinkStepInFlight = true
        let stepDt = 1.0 / Double(max(1, physicsHz))
        lock.unlock()
        simQueue.async { [weak self] in
            guard let self else { return }
            defer {
                self.lock.lock()
                self.displayLinkStepInFlight = false
                self.lock.unlock()
            }
            guard !self.isStopped else { return }
            self.stepOnQueue(dt: stepDt)
        }
    }

    func updateObstacles(_ snapshot: ObstacleSnapshot) {
        lock.lock()
        let changed = SimulationPowerCadence.windowGeometryChanged(latestRawObstacles.windows, snapshot.windows)
        latestRawObstacles = snapshot
        let wasQuiet = allQuietFlag
        let needsWake = changed && (quietWakeLatch.request() || wasQuiet)
        lock.unlock()
        if needsWake {
            wakeSignalCallback?()
        }
    }

    /// Immediately wakes the simulation from idle/quiet cadence back to full 60 Hz.
    func wake() {
        lock.lock()
        allQuietFlag = false
        quietWakeLatch.request()
        let curLevel = powerLevel
        lock.unlock()
        if curLevel == .idle || curLevel >= .frozen {
            simQueue.async { [weak self] in
                guard let self else { return }
                self.quietDetector.wake()
                if self.powerLevel >= .frozen {
                    self.quietDetector.reset()
                    self.interpolator.reset()
                }
                self.powerLevel = .full
                self.rescheduleTimerOnQueue()
            }
        }
        wakeSignalCallback?()
    }

    func markObstacleDiscontinuity() {
        lock.lock()
        pendingObstacleDiscontinuity = true
        lock.unlock()
    }

    func currentSnapshot() -> WorldSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return latestPublishedSnapshot
    }

    func currentObstacles() -> ObstacleSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return latestRawObstacles
    }

    func setPaused(_ paused: Bool) {
        _ = enqueue([paused ? .pause : .resume])
    }

    func togglePaused() {
        let cur = currentSnapshot()?.isPaused ?? pausedState
        setPaused(!cur)
    }

    func setOverloaded(_ overloaded: Bool) {
        _ = enqueue([.setOverloaded(overloaded)])
    }

    func applySettings(_ newSettings: AppSettings, replacing previous: AppSettings? = nil) {
        let phys = BalloonPersistenceCoordinator.applyingPreferenceEdits(newSettings, replacing: previous, to: effectivePhysicsSettings)
        lock.lock()
        effectivePhysicsSettings = phys
        physicsHz = max(1, newSettings.physicsHz)
        maxRenderFPS = max(1, newSettings.maxRenderFPS)
        reducedPhysicsHz = max(1, newSettings.energySavingReducedPhysicsHz)
        reducedRenderFPS = max(1, newSettings.energySavingReducedRenderFPS)
        lock.unlock()
        _ = enqueue([.applySettings(phys)])
        simQueue.async { [weak self] in
            self?.rescheduleTimerOnQueue()
        }
    }

    func applyPower(level: PowerLevel, slowDown: Int = 1) {
        simQueue.async { [weak self] in
            guard let self else { return }
            let prev = self.powerLevel
            let changed = (prev != level || self.slowDownFactor != slowDown)
            self.powerLevel = level
            self.slowDownFactor = max(1, slowDown)
            if prev >= .frozen && level < .frozen {
                self.quietDetector.reset()
                self.interpolator.reset()
            }
            if changed {
                self.rescheduleTimerOnQueue()
            }
        }
    }

    func registerCustomAsset(_ asset: BalloonMeshAsset, renderer: BalloonRenderer? = nil) {
        renderer?.register(asset: asset)
        _ = enqueue([.registerMesh(asset)])
    }

    func registerCustomAssetV2(_ v2: BalloonMeshAssetV2, renderer: BalloonRenderer? = nil) {
        renderer?.register(asset: v2.toLegacyAsset())
        simQueue.async { [weak self] in
            self?.world.registerAssetV2(v2)
        }
    }

    func replaceWorld(with commands: [WorldCommand], obstacles: ObstacleSnapshot = .empty) {
        simQueue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let oldIDs = self.latestPublishedSnapshot?.balloons.map(\.id) ?? []
            self.worldGeneration = UUID()
            self.pendingCommands.removeAll()
            self.interpolator.reset()
            self.quietDetector.reset()
            for id in oldIDs { self.pendingCommands.append(.removeBalloon(id: id)) }
            self.pendingCommands.append(contentsOf: commands)
            if obstacles != .empty { self.latestRawObstacles = obstacles }
            self.lock.unlock()
            self.stepOnQueue(dt: 1.0 / Double(max(1, self.physicsHz)))
        }
    }

    /// Synchronous test helper for headless coordinator integration checks.
    @discardableResult
    func stepOnceForTesting(dt: Double = 1.0 / 60.0, obstacles: ObstacleSnapshot = .empty, commands: [WorldCommand] = []) -> WorldSnapshot {
        simQueue.sync {
            lock.lock()
            latestRawObstacles = obstacles
            pendingCommands.append(contentsOf: commands)
            lock.unlock()
            return stepOnQueue(dt: dt)
        }
    }

    @discardableResult
    private func stepOnQueue(dt: Double) -> WorldSnapshot {
        lock.lock()
        let cmds = pendingCommands
        pendingCommands.removeAll(keepingCapacity: true)
        let rawObs = latestRawObstacles
        let prevObs = previousStepRawObstacles
        let discontinuity = pendingObstacleDiscontinuity
        pendingObstacleDiscontinuity = false
        let wakeRequested = quietWakeLatch.consume()
        let interacting = gestureCommandActive
        let curLevel = powerLevel
        let curSlowDown = slowDownFactor
        lock.unlock()

        if discontinuity {
            interpolator.reset()
        } else if curLevel == .idle {
            _ = SimulationPowerCadence.prepareWindowWake(from: prevObs, to: rawObs, interpolator: &interpolator)
        }
        let steppedObstacles = interpolator.step(raw: rawObs, dt: dt)
        if wakeRequested || !cmds.isEmpty {
            quietDetector.wake()
        }

        let cadence = SimulationPowerCadence(
            level: curLevel,
            physicsHz: physicsHz,
            maxRenderFPS: maxRenderFPS,
            reducedPhysicsHz: reducedPhysicsHz,
            reducedRenderFPS: reducedRenderFPS,
            slowDown: curSlowDown
        )
        cadenceCounter.add(fires: 1, scheduledInterval: cadence.scheduledPhysicsInterval)
        let snap = world.step(dt: dt, obstacles: steppedObstacles, commands: cmds)
        cadenceCounter.addStep()

        let now = ProcessInfo.processInfo.systemUptime
        let winChanged = SimulationPowerCadence.windowGeometryChanged(prevObs.windows, rawObs.windows)
        let quiet = quietDetector.observe(balloons: snap.balloons, now: now,
                                          windowsChanged: winChanged, interactionActive: interacting)

        lock.lock()
        previousStepRawObstacles = rawObs
        latestPublishedSnapshot = snap
        pausedState = snap.isPaused
        let quietChanged = (allQuietFlag != quiet)
        allQuietFlag = quiet
        lock.unlock()

        if let ready = onSnapshotReady {
            ready(snap)
        }
        if quietChanged {
            let notifyQuiet = onAllQuietChanged
            DispatchQueue.main.async { notifyQuiet?(quiet) }
        }
        if let publish = onSnapshotPublished {
            DispatchQueue.main.async { publish(snap) }
        }
        return snap
    }

    private func rescheduleTimerOnQueue() {
        timer?.cancel()
        timer = nil
        guard !isStopped else { return }

        lock.lock()
        let curLevel = powerLevel
        let curHz = physicsHz
        let curMaxFPS = maxRenderFPS
        let curRedHz = reducedPhysicsHz
        let curRedFPS = reducedRenderFPS
        let curSlowDown = slowDownFactor
        let curLinkDriven = displayLinkDriven
        lock.unlock()

        if curLevel >= .frozen { return }
        // In vsync-locked full-speed mode, `CADisplayLink` kicks `stepAsyncFromDisplayLink()` directly
        // so physics and presentation stay phase-locked with zero beat-frequency frame drops.
        if curLinkDriven && curLevel == .full && curSlowDown == 1 && curHz == curMaxFPS {
            return
        }

        let cadence = SimulationPowerCadence(
            level: curLevel,
            physicsHz: curHz,
            maxRenderFPS: curMaxFPS,
            reducedPhysicsHz: curRedHz,
            reducedRenderFPS: curRedFPS,
            slowDown: curSlowDown
        )
        let interval = cadence.scheduledPhysicsInterval
        let stepDt = cadence.physicsStepInterval

        let timerFlags: DispatchSource.TimerFlags = (curLevel == .full) ? [.strict] : []
        let timerLeeway: DispatchTimeInterval = (curLevel == .full) ? .microseconds(500) : .milliseconds(2)
        let src = DispatchSource.makeTimerSource(flags: timerFlags, queue: simQueue)
        src.schedule(deadline: .now() + interval, repeating: interval, leeway: timerLeeway)
        src.setEventHandler { [weak self] in
            guard let self, !self.isStopped else { return }
            self.stepOnQueue(dt: stepDt)
        }
        timer = src
        src.resume()
    }
}
