import AppKit
import Metal
import QuartzCore
import ImageIO
import BalloonCore

/// Scheduling policy only: reduced mode slows real scheduling without increasing
/// a physical step or changing the durable user pause saved in the checkpoint.
struct R141OwnedPowerCadence {
    let physicsStepInterval: Double
    let scheduledPhysicsInterval: Double
    let renderInterval: Double
    var renderOnPublication: Bool { renderInterval <= scheduledPhysicsInterval }
    /// `slowDown` (performance alert, Q65) stretches only the timer: the same
    /// step dt runs less often, i.e. slow motion.
    /// `idle` (quiet world or another Space, power-saving-design §1.1/§3) calls the
    /// step at the fixed idle rate with the same dt, as the legacy idle thread did.
    init(level: PowerLevel, physicsHz: Int, maxRenderFPS: Int,
         reducedPhysicsHz: Int, reducedRenderFPS: Int, slowDown: Int = 1) {
        physicsStepInterval = 1 / Double(max(1, physicsHz))
        let scheduledHz: Int
        switch level {
        case .reduced: scheduledHz = min(physicsHz, reducedPhysicsHz)
        case .idle: scheduledHz = min(physicsHz, Int(PowerGovernor.idlePhysicsHz))
        default: scheduledHz = physicsHz
        }
        scheduledPhysicsInterval = Double(max(1, slowDown)) / Double(max(1, scheduledHz))
        renderInterval = 1 / Double(max(1, level == .reduced
            ? min(maxRenderFPS, reducedRenderFPS) : maxRenderFPS))
    }
}

/// Live candidate adapter: App IPC -> ordinary World factory -> stepOwned ->
/// LayerManager.render -> the existing material renderer. No legacy archive is
/// manufactured from an owned frame. All image geometry comes from that frame.
final class R141OwnedAppRuntime {
    static let output: URL = {
        return LiquidReleaseBootstrap.runRoot.appendingPathComponent("product-use", isDirectory: true)
    }()
    private let queue = DispatchQueue(label: "com.balloonspace.r141.owned-world", qos: .userInitiated)
    private let frameLock = NSLock()
    static let checkpoint: URL = {
        return LiquidReleaseBootstrap.checkpoint
    }()
    private static let hasIsolatedCheckpoint: Bool = {
        return true
    }()
    private static func makeRuntimeWorld(settings: PhysicsSettings, rng: RandomSource) throws -> PhysicsWorld {
        return PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: rng,
            birthMaterialPolicies: NC7OrdinaryAppCandidate.preparedWorldSelection.policies,
            selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
    }
    // BEGIN refusal recovery (Workflow 5): the product world keeps a pre-frame snapshot so a refused frame is rolled back
    // and the refused ball retreats instead of pausing the whole world. didSet covers every later swap; init sets it once.
    private var world: PhysicsWorld {
        didSet {
            world.transactionalFrames = true
            restoredRetirementIDs.removeAll()
        }
    }
    private var refusalRecoveries = 0
    private var lastRefusalRecovery: [String: Any]?
    /// Refused frames dropped (rolled back, not recovered): consecutive (reset by an accepted frame) and total.
    private var droppedRefusedFrames = 0, droppedRefusedFramesTotal = 0
    /// Filter a dropped ball's repeated puff commands until its pointer lifetime ends or a new one begins.
    private var droppedHoldID: BalloonID?
    // END refusal recovery
    private let initialSettings: PhysicsSettings
    private let resourceIdentity: [String: String]
    private var ordinaryResourceIdentity: [String:String]
    private var customAssetReferences: [String: CustomShapeWorldAssetReference]
    private var checkpointBytes = 0
    private var openedWorldRecovery: Data?
    // The owned queue selects the save target before publishing the startup frame.
    private var activeCheckpoint = R141OwnedAppRuntime.checkpoint
    private var consumedInputJournal: R141ConsumedInputJournal?
    private var restoreReceipt: [String: Any]?
    var onSnapshot: ((WorldSnapshot) -> Void)?
    /// Main-thread notification to reread the current scheduler pause state.
    var onPauseChanged: (() -> Void)?
    var onEffectiveTimeScaleChanged: (() -> Void)?
    var onBalloonPowerTransition: (() -> Void)?
    private var reportedNoBalloonsForPower = false
    var onProductIPC: ((String, [String: IPCValue]) throws -> [String: IPCValue])?
    var onProductAuthoringIPC: ((String, [String: IPCValue]) throws -> [String: IPCValue])?

    var onProductHotkey: ((HotkeyAction) -> Void)?
    var onProductMenu: ((String) throws -> [String: IPCValue])?
    private var acceptedProductBatches = 0
    func productBatchCount() -> Int { queue.sync { acceptedProductBatches } }
    var onProductSave: (() throws -> Void)?
    var onOwnedOverlayFixture: (() throws -> [String: IPCValue])?
    var onProductUI: ((Bool) -> Void)?
    /// Initial/restored checkpoint is now available; the App can safely release it.
    var onPowerReady: (() -> Void)?
    var onStartupCheckpointRefused: ((URL) -> Void)?
    var onRecoveredFailedWorld: (() -> Void)?
    private var nativePowerReady = false
    private var nativePresentationPending = true
    private var powerLevel: PowerLevel = .full
    private var schedulerStarted = false
    private var scheduledPhysicsInterval = 1.0 / 60.0
    // Product startup preferences arrive before start() hands World ownership
    // to the serial queue; restoring keeps the saved scheduler pause intact.
    var nativeStartupBirths: [WorldCommand] = []
    private var deferredStartupBirths: NC7DefaultStartupBirths?
    var nativeResetCountOnLaunch = true
    private let pressureCancellationClock: PressureHostCancellationClock
    private let layers: LayerManager
    private let displays: DisplayManager
    private let ipc: IPCServer
    private let asset: BalloonMeshAsset
    private var ordinaryAssets: [BalloonMeshAsset]
    private let usesTripleMixedScene = ProcessInfo.processInfo.environment["BALLOON_R141_MIXED_SCENE"] == "donut-round-round"
    let usesMixedScene = ["donut-round", "donut-round-round"].contains(ProcessInfo.processInfo.environment["BALLOON_R141_MIXED_SCENE"] ?? "")
    private let runPhase = ProcessInfo.processInfo.environment["BALLOON_R141_RUN_PHASE"] ?? "initial-fill"
    // Product cadence; explicit 1/2/4 overrides remain available for diagnostics.
    private let physicsSubstepsPerFrame: Int = {
        let requested = Int(ProcessInfo.processInfo.environment["BALLOON_R141_PHYSICS_SUBSTEPS"] ?? "") ?? 4
        return [1, 2, 4].contains(requested) ? requested : 4
    }()
    // Fixture persistence requires an explicit independent path; the default
    // checkpoint stays protected. Restart without the fixture to load that file.
    var canWriteCheckpoint: Bool { (!usesMixedScene || Self.hasIsolatedCheckpoint) && current() != nil }
    private var texture: MTLTexture
    private var timer: DispatchSourceTimer?
    private var renderTimer: Timer?
    private var physicsFrameInterval = 1.0 / 60.0
    private var renderFrameInterval = 1.0 / 60.0
    private var nativeLoopObservationStarted: Double?
    private var nativeLoopObservationArmed = false
    private struct NativeLoopWorldCompletion: Codable {
        let tick: Int; let simTime: Double; let completed: Double
    }
    private var nativeLoopWorldCompletions: [NativeLoopWorldCompletion] = []
    // Published under the same lock as the frame; never sampled from a newer UI demand.
    private var publishedPressureDepth: [BalloonID: PressureVisualHeightRequest] = [:]
    private var publishedPressureDepthEpoch: UUID?
    private func clearPublishedPressureDepth() {
        frameLock.lock(); publishedPressureDepth.removeAll(); publishedPressureDepthEpoch=nil; frameLock.unlock()
    }
    private var publishedSharedWetSurfaces: [BalloonID: [LiquidSurfaceSnapshot]] = [:]
    private var publishedSharedWetSeals: [BalloonID: [Int]] = [:]
    private typealias WetCaptureObservation = SharedWetAcceptedFrame
    private var publishedSharedWetObservation: WetCaptureObservation?
    private var restoredRetirementIDs: Set<BalloonID> = []
    private var publishedRestoredRetirementIDs: Set<BalloonID> = []
    private var sharedWetPresentationError: String?
    // Queue-owned admitted pointer lifetime; never inferred from global UI selection.
    private var admittedWaterHold: (id: BalloonID, deflate: Bool)?
    private var latest: OwnedWorldFrame?
    // Commands and persistence follow actual accepted World state. Rendering
    // separately follows the matching frame whose wet values are ready.
    private var latestAccepted: OwnedWorldFrame?
    private var pending: [WorldCommand] = []
    /// Pointer and menu input sent without waiting for the World queue, in send order.
    /// Guarded by frameLock so input reads can include it; only the queue admits it.
    private enum InputBatch {
        enum Move: Equatable { case grab, surfaceForce, puff(id: BalloonID, deflate: Bool) }
        case commands([WorldCommand], gesture: PressureRouterGestureID?, worldGeneration: UUID?,
                      coalescingPairConnection: Bool, accepted: [() -> Void])
        /// Consecutive moves of one held gesture: the latest point wins, keeping the final delta.
        case move(Move, gesture: PressureRouterGestureID, worldGeneration: UUID?, previous: Vector2?, latest: Vector2)
    }
    private var inputMailbox: [InputBatch] = []
    /// The head is being admitted on the queue: a newer move must not coalesce into it.
    private var inputMailboxHeadBusy = false
    private var inputDrainScheduled = false
    private var inputDrainActive = false
    /// Published with the accepted frame for main-thread input reads (frameLock).
    private var publishedPointerHoldAllowed = false
    private var publishedPaused = true
    private var publishedPendingSelection: [BalloonID]?
    private var admittedPointerHold: (identity: PressureRouterGestureID, target: BalloonID)?
    var onPointerHoldRetired: ((PressureRouterGestureID) -> Void)?
    private var pressureFixtureActive = false, pressureFixtureRan = false
    private var pressureFixtureCamera: (Vector2,Vector2)?
    // Isolated hidden capture only; never changes World state or visible UI.
    private var fixedCaptureCamera: (Vector2,Vector2)?
    private var pressureFixtureAdmission: [String: Any]?
    private var pendingPressureBegins: [Int: PressureRouterGestureID] = [:]
    private var consumedPressure: (identity: PressureRouterGestureID, target: BalloonID, lease: PhysicsWorld.PressureForceLease)?
    private var latestPressureDemand: AppKitPressureHost<BalloonID>.Demand?
    private var depthMapping: PressureDepthMapping?
    private var depthTuning: PressureDepthTuning?
    private var gestureDepthMapping: PressureDepthMapping?
    private var configuredPressureMode: PressureMode = .depthPress
    private var consumingPressureMode: PressureMode = .depthPress
    private var futurePressureConfiguration = PressureConfiguration()
    private var pressureSettingsCalibration: PressureGestureCoordinator<BalloonID>.Calibration?
    func configureFuturePressure(_ config: PressureConfiguration,
        calibration: PressureGestureCoordinator<BalloonID>.Calibration? = nil,
        depthMapping: PressureDepthMapping? = nil, depthTuning: PressureDepthTuning? = nil) throws {
        try config.validate()
        try queue.sync {
            if let calibration, pressureSettingsCalibration != calibration { throw IPCError("Pressure settings context retired") }
            guard !config.enabled || config.mode != .depthPress || depthMapping != nil || depthTuning != nil else {
                throw IPCError("Depth requires explicit engineering mapping; product depth UI remains unavailable")
            }
            // Retain only a consumed, still-owned ordinary hold in this exact
            // calibration. A settings edit must not synthesize another grab.
            let retained = config.enabled && calibration != nil &&
                !paused && !systemSuspended && !terminationPending
                ? consumedPressure.flatMap { current in
                    world.pressureForceLease(for: current.target) == current.lease ? current : nil
                } : nil
            if retained == nil {
                latestPressureDemand = nil; consumedPressure = nil; pendingPressureBegins.removeAll()
                clearPublishedPressureDepth(); gestureDepthMapping = nil
            }
            // Resolve a newly enabled depth mapping from this already consumed
            // target, not a synthetic grab callback or global selection.
            if let current = retained, config.mode == .depthPress, depthMapping == nil,
               let tuning = depthTuning, let body = world.body(of:current.target),
               let resolved = tuning.resolve(positions:body.positions.map {SIMD2($0.x,$0.y)}) {
                gestureDepthMapping = PressureDepthMapping(radiusMeters:resolved.radiusMeters,
                    depthMetersPerRelativeUnit:resolved.depthMetersPerRelativeUnit)
            }
            // The outgoing depth must keep its original spatial mapping while
            // its mapper demand decays; the next mode's nil mapping is not OFF.
            if retained != nil, consumingPressureMode == .depthPress, config.mode == .amplify {
                gestureDepthMapping = self.depthMapping ?? gestureDepthMapping
            }
            self.depthMapping=depthMapping;self.depthTuning=depthTuning;configuredPressureMode=config.mode
            futurePressureConfiguration = config
            if retained == nil { consumingPressureMode = config.mode }
            if config.enabled && consumingPressureMode == .depthPress {
                _ = world.configurePressureDepth(enabled:true,maxSampleAge:config.maxSampleAge,
                    preservingLease:retained?.lease)
            } else {
                _ = world.configurePressureAmplification(enabled: config.enabled && consumingPressureMode == .amplify,
                    maxSampleAge: config.maxSampleAge, maximumMultiplier: 1 + config.outputCeiling,
                    preservingLease:retained?.lease)
            }
        }
    }
    // Called synchronously on the MainActor by the admitted host while its live
    // InputRouter snapshot is unchanged. Never resurrect an older held sample.
    private func resumeFuturePressure(_ demand: AppKitPressureHost<BalloonID>.Demand,
        calibration: PressureGestureCoordinator<BalloonID>.Calibration) -> Bool {
        queue.sync {
            guard pressureSettingsCalibration==calibration,futurePressureConfiguration.enabled,
                  !paused,!systemSuspended,!terminationPending,consumedPressure==nil,
                  pressureCancellationClock.isCurrent(demand.cancellationEpoch),
                  demand.output.requestedMode==configuredPressureMode,
                  demand.output.appliedMode==configuredPressureMode,
                  let sampledAt=demand.sourceSampleTimestamp else {return false}
            let target=demand.lease.target
            var resolvedMapping=gestureDepthMapping
            if configuredPressureMode == .depthPress,depthMapping==nil {
                guard let tuning=depthTuning,let body=world.body(of:target),
                      let resolved=tuning.resolve(positions:body.positions.map{SIMD2($0.x,$0.y)}),
                      let mapping=PressureDepthMapping(radiusMeters:resolved.radiusMeters,
                        depthMetersPerRelativeUnit:resolved.depthMetersPerRelativeUnit) else {return false}
                resolvedMapping=mapping
            }
            guard let lease=world.beginPressureForCurrentGrab(target:target,sampledAt:sampledAt) else {return false}
            gestureDepthMapping=resolvedMapping
            consumedPressure=(demand.routerIdentity,target,lease)
            latestPressureDemand=demand;consumingPressureMode=configuredPressureMode
            applyFuturePressureOnQueue()
            return true
        }
    }
    // Bind the calibrated desktop session to both existing consumers. Opening
    // the pane still leaves pressure off until the user enables a mode.
    @MainActor
    func makeFuturePressureSettings(host: AppKitPressureHost<BalloonID>,
        calibration: AppKitPressureHost<BalloonID>.Coordinator.Calibration,
        preferredMode: PressureMode, saveModePreference: @escaping (PressureMode) throws -> Void,
        depthTuning: PressureDepthTuning = .initialVisual) throws -> PressureCalibrationViewController {
        _ = try host.calibrationProfile(for: calibration)
        queue.sync { pressureSettingsCalibration = calibration }
        host.demandSink = { [weak self] demand in self?.receiveFuturePressure(demand) }
        host.resumeDemandSink = { [weak self, weak host] demand in
            guard let self,let host,(try? host.calibrationProfile(for:calibration)) != nil else {return false}
            return self.resumeFuturePressure(demand,calibration:calibration)
        }
        let controller = try PressureCalibrationViewController(profile: host.calibrationProfile(for: calibration),
            consumerAvailable: true, supportedModes: [.depthPress,.amplify],
            preferredMode: preferredMode, saveModePreference: saveModePreference,
            apply: { [weak self, weak host] config in
                guard let self, let host else { throw IPCError("Pressure owner unavailable") }
                _ = try host.calibrationProfile(for: calibration)
                try self.configureFuturePressure(config, calibration: calibration, depthTuning:depthTuning)
                try host.configure(config, for: calibration)
            }, revoke: { [weak self, weak host] in
                if let host { try host.invalidateCalibration(calibration) }
                if let self { self.queue.sync {
                    guard self.pressureSettingsCalibration == calibration else { return }
                    self.pressureSettingsCalibration = nil
                    _ = self.world.configurePressureAmplification(enabled:false,maxSampleAge:0.15,maximumMultiplier:1)
                    self.latestPressureDemand = nil; self.consumedPressure = nil
                } }
            })
        host.didInvalidate = { [weak controller] in controller?.invalidate() }
        return controller
    }
    func receiveFuturePressure(_ demand: AppKitPressureHost<BalloonID>.Demand) {
        queue.async { [weak self] in
            guard let self else { return }
            // Neutral from a retired epoch may retire its own current binding only.
            if demand.sourceSampleTimestamp == nil {
                if self.latestPressureDemand?.lease == demand.lease { self.latestPressureDemand = nil }
                guard let current = self.consumedPressure, current.identity == demand.routerIdentity else { return }
                self.world.neutralizePressureAmplification(current.lease, target: current.target)
                self.clearPublishedPressureDepth()
                // An active binding can finish its mode switch at zero without a new sample.
                guard !demand.isRetirement else { return }
            }
            guard !self.paused, !self.systemSuspended, !self.terminationPending,
                  self.pressureCancellationClock.isCurrent(demand.cancellationEpoch) else { return }
            self.latestPressureDemand = demand
            self.applyFuturePressureOnQueue()
        }
    }
    private func applyFuturePressureOnQueue() {
        guard let demand = latestPressureDemand, var current = consumedPressure,
              demand.routerIdentity == current.identity, demand.lease.target == current.target,
              pressureCancellationClock.isCurrent(demand.cancellationEpoch),
              demand.output.requestedMode == configuredPressureMode else { return }
        if demand.output.appliedMode != consumingPressureMode {
            // The mapper changes appliedMode only after both outgoing outputs
            // reach neutral. No crossfade or stale output can switch the consumer.
            guard demand.output.appliedMode == configuredPressureMode,
                  demand.output.depth == 0, demand.output.grabMultiplier == 1,
                  demand.output.commandPullMultiplier == 1,
                  let lease = world.transitionPressureMode(current.lease,target:current.target,
                    depth:configuredPressureMode == .depthPress,
                    maxSampleAge:futurePressureConfiguration.maxSampleAge,
                    maximumMultiplier:1 + futurePressureConfiguration.outputCeiling) else { return }
            current.lease = lease; consumedPressure = current
            consumingPressureMode = configuredPressureMode
            clearPublishedPressureDepth()
        }
        guard let sampledAt = demand.sourceSampleTimestamp else { return }
        let accepted: Bool
        if consumingPressureMode == .depthPress {
            if let mapping=depthMapping ?? gestureDepthMapping,
               let point=world.pressureDepthGrabPoint(current.lease,target:current.target),
               let field=mapping.field(center:point,relativeDepth:demand.output.depth) {
                accepted=world.acceptPressureDepth(current.lease,target:current.target,field:field,sampledAt:sampledAt)
            } else { accepted=false }
        } else {
            accepted = world.acceptPressureAmplification(current.lease, target: current.target,
                grab: demand.output.grabMultiplier, command: demand.output.commandPullMultiplier,
                sampledAt: sampledAt)
        }
        if pressureFixtureActive { pressureFixtureAdmission = ["accepted":accepted,"sourceAgeSeconds":ProcessInfo.processInfo.systemUptime-sampledAt] }
    }
    private var paused = true {
        didSet {
            publishPointerHoldAdmission()
            if paused != oldValue {
                reschedulePhysicsTimerOnQueue()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.reschedulePowerTimers(physicsCadenceChanged: false, renderCadenceChanged: false)
                    self.onPauseChanged?()
                }
                // Retiring pressure on pause can change the last held image.
                if paused && !terminationPending { requestPublishedRender() }
            }
        }
    }
    private var systemSuspended = false {
        didSet { publishPointerHoldAdmission() }
    }
    /// The AppKit thread asks this before every press; it must not wait for a World step.
    private func publishPointerHoldAdmission() {
        frameLock.lock()
        publishedPointerHoldAllowed = !paused && !systemSuspended
        publishedPaused = paused
        frameLock.unlock()
    }
    /// The scheduler's pause for menus and toggles, without waiting for a World step.
    func productPublishedPaused() -> Bool {
        frameLock.lock(); defer { frameLock.unlock() }
        return publishedPaused
    }
    private var terminationPending = false
    private var presentationSuspended = false
    private var waitingForTrackerSnapshot = false {
        didSet {
            if oldValue != waitingForTrackerSnapshot {
                publishPointerWindowStateOnQueue()
            }
        }
    }
    private var minimumTrackerSnapshotTime = 0.0
    /// Close and minimize events from tracker tables too old to install.
    private var droppedLifecycleEvents: [WindowLifecycleEvent] = []
    private var displayMappingInProgress = false
    private var failure: String?
    private var failureRecoveries = 0
    private var lastRecoveredFailure: String?
    private var durations: [Double] = []
    private var camera: (Vector2, Vector2)?
    private var fixedScreenViewport: R141FixedScreenViewport?
    private var renderDiagnostic = "baseline"
    private var lastRenderedPressureUniforms: [BalloonID: SIMD4<Float>] = [:]
    private var lastRenderedTick = -1
    private var lastRenderedFrame: OwnedWorldFrame?
    private var lastRenderedPublicationGeneration: UUID?
    private var drawnConnectionState = ConnectionInteractionState()
    private var lastDesktopPublication: RenderPublication?
    private var renderedFrames = 0
    // Main draws fresh published frames; only one main request may be pending.
    private var renderOnPublication = true
    private let publicationRenderLock = NSLock()
    private var publicationRenderPending = false
    private func requestPublishedRender() {
        publicationRenderLock.lock()
        if publicationRenderPending { publicationRenderLock.unlock(); return }
        publicationRenderPending = true
        publicationRenderLock.unlock()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            var succeeded = true
            do { try self.renderLatest(requireOffscreen: false) }
            catch { succeeded = false; self.log(["event": "renderer-error", "error": String(describing: error)]) }
            self.publicationRenderLock.lock(); self.publicationRenderPending = false; self.publicationRenderLock.unlock()
            let drawsOnPublication = self.renderOnPublication || self.renderTimer == nil
            if succeeded, drawsOnPublication, !self.presentationSuspended,
               let pair = self.currentForRender(),
               (pair.0.metadata.tick != self.lastRenderedTick || pair.7 != self.lastRenderedPublicationGeneration) {
                self.requestPublishedRender()
            }
        }
    }

    // Optional same-App observation only. No per-frame disk/JSON work.
    private let pipelineEnabled = ProcessInfo.processInfo.environment["BALLOON_R141_PIPELINE_OBSERVATION"] == "1"
    private var automaticFrameDiagnosticsEnabled: Bool {
        // Full state includes render-data encoding and SHA256. Keep it at
        // explicit metrics/save/restore boundaries, off the live input queue.
        return false
    }
    private struct PipelineWorldStamp {
        let callback: Double; let begin: Double; let end: Double; let phase: String
        var wetCaptured: Double? = nil
        var wetPrepared: Double? = nil
        var published: Double? = nil
    }
    private struct PipelineCompletedFrame: Codable {
        let tick: Int; let phase: String; let layers: [String]
        let worldCallback: Double; let worldBegin: Double; let worldEnd: Double
        let renderCallback: Double; let renderBegin: Double; let drawBegin: Double
        let gpuVerified: Double; let complete: Double
        let wetCaptured: Double?; let wetPrepared: Double?; let published: Double?
    }
    private struct PreparedWetPublication {
        let surfaces: [BalloonID: [LiquidSurfaceSnapshot]]
        let seals: [BalloonID: [Int]]
        let observation: WetCaptureObservation?
        static let empty = PreparedWetPublication(surfaces: [:], seals: [:], observation: nil)
    }
    private final class WetPublicationResult: @unchecked Sendable {
        private let lock = NSLock()
        private var value: (Result<PreparedWetPublication, Error>, Double)?
        func install(_ result: Result<PreparedWetPublication, Error>, finished: Double) {
            lock.lock(); defer { lock.unlock() }
            value = (result, finished)
        }
        func take() -> (Result<PreparedWetPublication, Error>, Double)? {
            lock.lock(); defer { lock.unlock() }
            let result = value; value = nil; return result
        }
    }
    private struct PendingWetPublication {
        let generation: UUID
        let frame: OwnedWorldFrame
        let pipeline: PipelineWorldStamp?
        let pressure: [BalloonID: PressureVisualHeightRequest]
        let pressureEpoch: UUID?
        let result: WetPublicationResult
    }
    // The World queue owns this bounded list. Pure workers only install into
    // their result box; they never need the World or main queue to finish.
    private let wetPublicationLimit = 3
    private let wetPublicationGroup = DispatchGroup()
    private var wetPublications: [PendingWetPublication] = []
    private var wetRequestsCaptured = 0, wetRequestsFinished = 0
    private var wetObservedCaptured = 0, wetObservedFinished = 0
    private var wetPublicationFailures = 0, wetRetiredCompletions = 0
    private var wetCapacityDeferrals = 0, wetPendingHighWater = 0
    private var publicationGeneration = UUID()
    private var publishedGeneration: UUID?
    private var renderConnectionScope: NSObject?
    private var latestPipelineStamp: PipelineWorldStamp?
    // World queue owns the fixture label; main thread owns completion records.
    private var pipelineFixturePhase = "covered"
    private var pipelineArmed = false
    private var pipelineClosed = false
    private var pipelineStartTick = -1
    private var pipelineFrames: [PipelineCompletedFrame] = []
    private var pipelineRenderCalls = 0
    private var pipelineSameTickSkips = 0
    private var pipelineSuspendedSkips = 0
    private var pipelineGPURejected = 0
    private typealias RenderPublication = (
        OwnedWorldFrame, PipelineWorldStamp?, [BalloonID: PressureVisualHeightRequest], UUID?,
        [BalloonID: [LiquidSurfaceSnapshot]], [BalloonID: [Int]], observation: WetCaptureObservation?, UUID,
        hiddenRetirements: Set<BalloonID>, connectionScope: NSObject?
    )
    private func currentForRender() -> RenderPublication? {
        frameLock.lock(); defer { frameLock.unlock() }
        guard let frame = latest, let generation = publishedGeneration else { return nil }
        return (frame, latestPipelineStamp, publishedPressureDepth, publishedPressureDepthEpoch,
                publishedSharedWetSurfaces, publishedSharedWetSeals, publishedSharedWetObservation, generation,
                publishedRestoredRetirementIDs, renderConnectionScope)
    }
    private func recordPipeline(frame: OwnedWorldFrame, stamp: PipelineWorldStamp?, callback: Double,
                                begin: Double, draw: Double, renderer: BalloonRenderer) {
        guard pipelineEnabled, pipelineArmed, !pipelineClosed,
              frame.metadata.tick > pipelineStartTick, let stamp else { return }
        guard let proof = renderer.pipelineOffscreenCompletion, proof.success else {
            pipelineGPURejected += 1; return
        }
        if let prior = pipelineFrames.last, frame.metadata.tick <= prior.tick { return }
        let completed = CACurrentMediaTime()
        pipelineFrames.append(PipelineCompletedFrame(tick: frame.metadata.tick, phase: stamp.phase,
            layers: frame.metadata.balloons.map { $0.layer.rawValue },
            worldCallback: stamp.callback, worldBegin: stamp.begin, worldEnd: stamp.end,
            renderCallback: callback, renderBegin: begin, drawBegin: draw,
            gpuVerified: proof.hostTime, complete: completed,
            wetCaptured: stamp.wetCaptured, wetPrepared: stamp.wetPrepared, published: stamp.published))
        if let first = pipelineFrames.first, completed - first.complete >= 6.0 { pipelineClosed = true }
    }
    private func pipelineReport(full: Bool) throws -> [String: Any] {
        let first = pipelineFrames.first, last = pipelineFrames.last
        let seconds = (first != nil && last != nil) ? last!.complete - first!.complete : 0
        let intervals = max(0, pipelineFrames.count - 1)
        var report: [String: Any] = ["enabled": pipelineEnabled, "armed": pipelineArmed,
            "closed": pipelineClosed, "targetWindowSeconds": 6.0,
            "successfulCompletedFrames": pipelineFrames.count, "completedIntervals": intervals,
            "closedWindowSeconds": seconds, "completedRatePerSecond": seconds > 0 ? Double(intervals) / seconds : 0,
            "firstCompletedTick": first?.tick as Any? ?? NSNull(),
            "lastCompletedTick": last?.tick as Any? ?? NSNull(),
            "firstCompletionHostTime": first?.complete as Any? ?? NSNull(),
            "lastCompletionHostTime": last?.complete as Any? ?? NSNull(),
            "visibleFPSMeasured": false,
            "renderOnPublication": renderOnPublication, "renderLatestCalls": pipelineRenderCalls, "sameTickSkips": pipelineSameTickSkips,
            "presentationSuspendedSkips": pipelineSuspendedSkips, "gpuRejected": pipelineGPURejected,
            "clock": "CACurrentMediaTime for all timestamps",
            "completionStage": "unique advancing World frame; renderer returned true; offscreen command buffer waited and status completed; host completion after LayerManager return",
            "scope": "closed first-to-last successful full App offscreen pipeline completions, not screen presented fps"]
        let worldFrames = queue.sync { nativeLoopWorldCompletions }
        let worldSeconds = worldFrames.count > 1 ? worldFrames.last!.completed - worldFrames.first!.completed : 0
        let simSeconds = worldFrames.count > 1 ? worldFrames.last!.simTime - worldFrames.first!.simTime : 0
        report["simulationCompletions"] = worldFrames.count
        report["simulationWindowSeconds"] = worldSeconds
        report["simulationCompletionRatePerSecond"] = worldSeconds > 0 ? Double(worldFrames.count - 1) / worldSeconds : 0
        report["simulationSecondsAdvanced"] = simSeconds
        report["simulationTimePerWallSecond"] = worldSeconds > 0 ? simSeconds / worldSeconds : 0
        report["simulationCompletionStage"] = "World accepted step and immutable wet request captured on the product timer queue; wet-ready publication counted separately"
        report["wetPublication"] = queue.sync { wetPublicationReportOnQueue() }
        if full { report["worldFrames"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(worldFrames)) }
        if full { report["frames"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(pipelineFrames)) }
        return report
    }
    private var geometryMS: [Double] = []
    private var renderMS: [Double] = []
    private var gpuMS: [Double] = []
    private var autosaveTimer: Timer?
    private var pointerWindows: [WindowObstacle] = []
    private var pointerMappingReady = true
    private var windowInterpolator = WindowFrameInterpolator()
    private var obstacles: ObstacleSnapshot {
        didSet { publishPointerWindowStateOnQueue() }
    }
    private func publishPointerWindowStateOnQueue() {
        // Publish the table and readiness together. Mapping changes and a
        // tracker restart make the previous table unusable until a fresh sample arrives.
        frameLock.lock()
        pointerWindows = obstacles.windows
        pointerMappingReady = !waitingForTrackerSnapshot
        frameLock.unlock()
        DispatchQueue.main.async { [weak self] in self?.refreshOwnedPointerCapture() }
    }
    private var receivedTrackerSnapshot = false
    private var obstacleReplayIdentity: [String:Any]?
    private var startupRequested = false
    private var initialized = false
    private var nativeStartupTrackerSource = "pending"
    private struct MixedGesture {
        var donut: BalloonID
        var round: BalloonID
        var direction: Vector2
        var initialSeparation: Double
        var startTime: Double
        var releasedAt: Double?
    }
    private struct TripleMixedGesture {
        var donut: BalloonID
        var innerRound: BalloonID
        var outerRound: BalloonID
        var direction: Vector2
        var initialSeparation: Double
        var startTime: Double
        var lastCursor: Vector2
        var contactAt: Double? = nil
        var holdAt: Double? = nil
        var holdCursor: Vector2? = nil
        var releasedAt: Double? = nil
    }
    private var tripleMixedGesture: TripleMixedGesture?
    private var mixedGesture: MixedGesture?
    private var mixedGesturePhase = "idle"

    init(layers: LayerManager, displays: DisplayManager, ipc: IPCServer, settings userSettings: PhysicsSettings, assets: [BalloonMeshAsset], customReferences: [String: CustomShapeWorldAssetReference] = [:]) throws {
        self.customAssetReferences = customReferences
        pressureCancellationClock = layers.futurePressureCancellation
        self.layers = layers; self.displays = displays; self.ipc = ipc
        let referenceAssets=assets.filter {$0.shape != "donut"}
        self.ordinaryAssets=referenceAssets
        let assetEncoder=JSONEncoder();assetEncoder.outputFormatting=[.sortedKeys]
        ordinaryResourceIdentity=try Dictionary(uniqueKeysWithValues:referenceAssets.map {
            ($0.shape,R141OwnedSession.digest(try assetEncoder.encode($0)))
        })
        self.obstacles = ObstacleSnapshot(timestamp: ProcessInfo.processInfo.systemUptime, displays: displays.regions, windows: [])
        let recordedPath = LiquidReleaseBootstrap.recordedObstacles?.path
        if let path = recordedPath {
            let data=try Data(contentsOf:URL(fileURLWithPath:path))
            self.obstacles=try Self.readRecordedObstacles(data)
            self.receivedTrackerSnapshot=true
            self.obstacleReplayIdentity=["path":path,"sha256":R141OwnedSession.digest(data),
                "mode":"recorded real WindowTracker geometry; not current live desktop"]
            nativeStartupTrackerSource = "recorded-obstacles"
        }
        guard let resources = Bundle.main.resourceURL?.appendingPathComponent("R141Owned"), let renderer = layers.renderer else {
            throw IPCError("R141 renderer unavailable (Metal device required)")
        }
        let settings = userSettings
        let preparedDonut = try PreparedApprovedHoleGeometry.prepare(
            indexData: Data(contentsOf: resources.appendingPathComponent("accepted-index.json")),
            resourceData: Data(contentsOf: resources.appendingPathComponent("donut.nc7geometry.json")),
            family: .donut)
        initialSettings = settings
        resourceIdentity = try Dictionary(uniqueKeysWithValues: ["settings.json", "accepted-index.json"].map {
            ($0, R141OwnedSession.digest(try Data(contentsOf: resources.appendingPathComponent($0))))
        })
        world = try Self.makeRuntimeWorld(settings: settings, rng: RandomSource(seed: 917))
        world.transactionalFrames = true   // Workflow 5
        let backing=displays.selectedScreens.map{Double($0.backingScaleFactor)}.max() ?? 1
        let pixelSize=1/(displays.pointsPerMeter*backing)
        world.numericalContactMetersPerPixel=pixelSize
        let raw = try JSONSerialization.jsonObject(with: preparedDonut.content.rawResource) as! [String: Any]
        asset = try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: raw["geometry_payload"]!))
        layers.register(asset: asset)
        // Every Donut takes the same general single-cavity route as every other
        // family; one saved on the retired dedicated recipe restores as a general Donut.
        if let general = asset.singleCavity() {
            ordinaryAssets.append(general)
            ordinaryResourceIdentity["donut"] = R141OwnedSession.digest(try assetEncoder.encode(general))
        }
        let trebleURL = resources.appendingPathComponent("treble.nc7geometry.json")
        if FileManager.default.fileExists(atPath: trebleURL.path) {
            let preparedTreble = try PreparedApprovedHoleGeometry.prepare(
                indexData: Data(contentsOf: resources.appendingPathComponent("accepted-index.json")),
                resourceData: Data(contentsOf: trebleURL),
                family: .treble)
            let trebleRaw = try JSONSerialization.jsonObject(with: preparedTreble.content.rawResource) as! [String: Any]
            let trebleAsset = try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: trebleRaw["geometry_payload"]!))
            self.ordinaryAssets = self.ordinaryAssets.filter { $0.shape != "treble" } + [trebleAsset]
            let trebleEncoder = JSONEncoder(); trebleEncoder.outputFormatting = [.sortedKeys]
            ordinaryResourceIdentity["treble"] = R141OwnedSession.digest(try trebleEncoder.encode(trebleAsset))
            layers.register(asset: trebleAsset)
        }
        BalloonRenderer.antialiasSampleCount = 1
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 640, height: 640, mipmapped: false)
        descriptor.storageMode = .shared; descriptor.usage = [.renderTarget, .shaderRead]
        guard let target = renderer.device.makeTexture(descriptor: descriptor) else { throw IPCError("R141 offscreen texture allocation") }
        texture = target
        try FileManager.default.createDirectory(at: Self.output, withIntermediateDirectories: true)
        // Default off: no journal object, numeric copies, file or callback.
        let captureRoot = LiquidReleaseBootstrap.capturesConsumedInput ? Self.output : nil
        if captureRoot != nil || ProcessInfo.processInfo.environment["BALLOON_R141_CONSUMED_INPUT_JOURNAL"] == "1" {
            let root = try captureRoot ?? R141ConsumedInputJournal.investigationRoot(containing: Self.output)
            let requested=ProcessInfo.processInfo.environment["BALLOON_R141_CONSUMED_INPUT_JOURNAL_DIR"]
                .map{URL(fileURLWithPath:$0,isDirectory:true)} ?? Self.output.appendingPathComponent("consumed-input-journal",isDirectory:true)
            let journal=try R141ConsumedInputJournal(directory:requested,allowedRoot:root)
            try journal.bindUnreplayable(to:world,reason:"cold-or-legacy-start-without-supported-fresh-v3-header")
            consumedInputJournal=journal
        }
    }

    /// Same verified snapshot selected in the existing authoring UI. Queue owns asset admission.
    func registerCustomAsset(_ asset: BalloonMeshAsset, reference: CustomShapeWorldAssetReference) throws {
        try queue.sync {
            guard failure == nil, asset.shape.hasPrefix("custom:"), reference.shapeID == asset.shape else {
                throw IPCError("Custom asset registration unavailable")
            }
            if let prior = customAssetReferences[asset.shape], !prior.hasSameContent(as: reference) {
                throw CustomShapeWorldRestoreError.changedAssetContent(asset.shape)
            }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let digest = R141OwnedSession.digest(try encoder.encode(asset))
            if let prior = ordinaryResourceIdentity[asset.shape], prior != digest {
                throw CustomShapeWorldRestoreError.changedAssetContent(asset.shape)
            }
            // Owned command preflight consults the current World mesh catalog before
            // executing a batch. Commit registration separately before any birth.
            // No time advances, and existing pending product commands remain queued.
            let registered = try world.stepOwned(realElapsed: 0, obstacles: obstacles,
                commands: [.registerMesh(asset)], substepsPerFrame: physicsSubstepsPerFrame)
            if !ordinaryAssets.contains(where: { $0.shape == asset.shape }) { ordinaryAssets.append(asset) }
            ordinaryResourceIdentity[asset.shape] = digest
            customAssetReferences[asset.shape] = reference
            publish(registered)
        }
    }

    func start() {
        layers.onWindowLightColorsChanged = { [weak self] in
            guard let self, !self.presentationSuspended, self.layers.nativeDesktopVisible else { return }
            // This is newly rendered lighting, not a new physics publication.
            self.lastRenderedTick = -1
            self.requestPublishedRender()
        }
        log(["event":"r141-contact-display-mapping","pointsPerMeter":displays.pointsPerMeter,
             "metresPerPixel":world.numericalContactMetersPerPixel,"softBallPixels":2])
        ipc.handle = { [weak self] command, args in
            guard let self else { throw IPCError("R141 runtime unavailable") }
            return try self.handle(command, args)
        }
        ipc.start()
        do {
            try JSONSerialization.data(withJSONObject:["socket":ipc.socketURL.path],options:[.sortedKeys])
                .write(to:Self.output.appendingPathComponent("current-control.json"),options:.atomic)
        } catch { log(["event":"control-path-write-error","error":String(describing:error)]) }
        log(["event": "start", "socket": ipc.socketURL.path, "backend": String(describing: world.runtimeBackend), "geometryPolicy": world.gasGeometryPolicy.rawValue, "factory": "NC7OrdinaryWorldConstruction.makeRoutedWorld -> makeDryZeroStockOwned", "paused": true])
        queue.async { [self] in
            startupRequested = true
            if let source=obstacleReplayIdentity {
                log(["event":"recorded-tracker-snapshot","source":source,"obstacles":obstacleValues()])
            }
            initializeAfterTrackerSnapshot()
        }
        // Match the product's bounded wait for its first window table. An actual
        // tracker update wins; the fallback explicitly contains display geometry
        // and no windows, rather than claiming to be a live desktop snapshot.
        queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.startupRequested, !self.receivedTrackerSnapshot,
                  !self.initialized, !self.terminationPending, self.failure == nil,
                  !self.obstacles.displays.isEmpty else { return }
            self.obstacles = ObstacleSnapshot(timestamp: ProcessInfo.processInfo.systemUptime,
                displays: self.obstacles.displays, windows: [])
            self.receivedTrackerSnapshot = true
            self.nativeStartupTrackerSource = "display-only-timeout-fallback"
            self.log(["event": "native-startup-window-table-timeout", "seconds": 1.5,
                "liveTrackerSnapshot": false, "windows": 0])
            self.initializeAfterTrackerSnapshot()
        }
        queue.sync { schedulerStarted = true }
        reschedulePowerTimers()
        // Periodic autosave, as in 1.2.2 (every 60 s): the same atomic checkpoint
        // write, run on the world queue so the main thread never waits for it.
        autosaveTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.queue.async { self?.autosaveOnQueue() }
        }
    }

    /// The offscreen fragment can explicitly replay a recent real tracker input.
    /// Live product startup keeps using WindowTracker when this option is absent.
    private static func readRecordedObstacles(_ data:Data)throws->ObstacleSnapshot {
        guard let value=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let displayRows=value["displays"] as? [[String:Any]],
              let windowRows=value["windows"] as? [[String:Any]] else {throw IPCError("Recorded obstacle input missing")}
        func rect(_ value:Any?)throws->BoardRect {
            guard let a=value as? [Double],a.count==4 else {throw IPCError("Recorded obstacle rectangle missing")}
            return BoardRect(x:a[0],y:a[1],width:a[2],height:a[3])
        }
        let displays=try displayRows.map {row -> DisplayRegion in
            guard let id=row["id"] as? Int else {throw IPCError("Recorded display id missing")}
            return DisplayRegion(id:id,frame:try rect(row["frame"]))
        }
        let windows=try windowRows.map {row -> WindowObstacle in
            guard let id=row["id"] as? Int,let raw=row["layer"] as? String,
                  let layer=BalloonLayer(rawValue:raw) else {throw IPCError("Recorded window identity missing")}
            let velocity=row["velocity"] as? [Double] ?? [0,0]
            return WindowObstacle(id:id,frame:try rect(row["frame"]),
                previousFrame:row["previousFrame"] is NSNull ? nil:try rect(row["previousFrame"]),
                velocity:Vector2(x:velocity[0],y:velocity[1]),layer:layer,
                cornerRadius:row["cornerRadius"] as? Double ?? 0,
                blocksAllBalloonLayers:row["blocksAllBalloonLayers"] as? Bool ?? false)
        }
        guard !displays.isEmpty else {throw IPCError("Recorded display list empty")}
        return ObstacleSnapshot(timestamp:value["timestamp"] as? Double ?? 0,displays:displays,windows:windows)
    }

    func updateObstacles(_ value: ObstacleSnapshot) {
        queue.async { [weak self] in
            guard let self, self.obstacleReplayIdentity == nil else { return }
            guard !value.displays.isEmpty, value.timestamp >= self.minimumTrackerSnapshotTime else {
                // The table's geometry predates a thaw or display remapping, but the
                // tracker reports each close or minimize only once. Keep those for the next table.
                self.droppedLifecycleEvents += ObstacleSnapshot.resolvedWindowLifecycleEvents(presentWindowIDs: [],
                    events: value.windowLifecycleEvents, removedWindowIDs: value.removedWindowIDs)
                    .filter { $0.reason.disconnectsConnection }
                return
            }
            var next = value
            // A newer tracker sample can arrive before the World consumes a confirmed removal.
            let pending = self.obstacles.windowLifecycleEvents.filter { $0.reason.disconnectsConnection }
                + self.droppedLifecycleEvents
            self.droppedLifecycleEvents.removeAll()
            let removed = self.obstacles.removedWindowIDs
            if !pending.isEmpty || !removed.isEmpty {
                next.windowLifecycleEvents = ObstacleSnapshot.resolvedWindowLifecycleEvents(
                    presentWindowIDs: Set(value.windows.map(\.id)),
                    events: pending + value.windowLifecycleEvents,
                    removedWindowIDs: removed + value.removedWindowIDs)
                next.removedWindowIDs = next.windowLifecycleEvents.filter { $0.reason.disconnectsConnection }.map(\.windowID)
            }
            let previous = self.obstacles
            self.obstacles = next
            let resumedTracker = self.waitingForTrackerSnapshot
            self.waitingForTrackerSnapshot = false
            if !self.initialized { self.nativeStartupTrackerSource = "live-tracker" }
            if !self.receivedTrackerSnapshot {
                self.receivedTrackerSnapshot = true
                self.log(["event":"first-real-tracker-snapshot","obstacles":self.obstacleValues()])
            }
            self.initializeAfterTrackerSnapshot()
            if self.paused {
                // The logical connection changes even when the physical frame is held.
                let selection = resumedTracker ? Self.latestSelection(in: self.pending) : nil
                let lostDisplay = self.world.didLoseDisplay(in: next.displays)
                if lostDisplay || selection != nil || self.pausedWindowConnectionsChanged(from: previous, to: next) {
                    _ = self.applyPausedWorldUpdateOnQueue(selection: selection)
                }
            }
        }
    }

    private func initializeAfterTrackerSnapshot() {
        guard !terminationPending else { return }
        guard startupRequested, receivedTrackerSnapshot, !displayMappingInProgress, !waitingForTrackerSnapshot,
              !initialized, failure == nil else { return }
        initialized = true
        syncProductConnectionStateOnQueue()
        do {
            let startup: (url: URL, restored: Bool)
            var refusedCheckpoint: URL?
            if LiquidReleaseBootstrap.capturesConsumedInput {
                try restoreCheckpoint(at: Self.checkpoint)
                startup = (Self.checkpoint, true)
            } else {
                startup = try R141OwnedCheckpointStartup.select(primary: Self.checkpoint,
                    reset: nativeResetCountOnLaunch, restore: { url in
                        try restoreCheckpoint(at: url, reconcileCurrentSettings: true)
                    }, onRefused: { error, preserved, recovery in
                        refusedCheckpoint = preserved
                        log(["event": "checkpoint-restore-fallback-fresh", "error": String(describing: error),
                             "preservedCheckpoint": preserved.path, "checkpoint": recovery.path])
                    })
            }
            activeCheckpoint = startup.url
            if !startup.restored {
                // Prime the registered catalog before default births. The
                // accepted empty frame can be presented while waiting for space.
                let empty = try world.stepOwned(realElapsed: 0, obstacles: obstacles,
                    commands: ordinaryAssets.map { WorldCommand.registerMesh($0) })
                var births = NC7DefaultStartupBirths(nativeStartupBirths)
                let frame = try births.attempt(world: world, assets: ordinaryAssets, obstacles: obstacles, accepted: empty)
                if births.hasPendingRequests { deferredStartupBirths = births }
                world.setMaterialTailRowCandidateEnabled(true)
                publish(frame)
            }
            // Publish the accepted initial/restored frame after tracker setup,
            // then bind the native presentation on the AppKit thread.
            DispatchQueue.main.async { [weak self, refusedCheckpoint] in
                self?.finishNativeStartup(reporting: refusedCheckpoint)
            }
        } catch { fail(error) }
    }

    private func finishNativeStartup(reporting refusedCheckpoint: URL? = nil) {
        precondition(Thread.isMainThread)
        guard queue.sync(execute: { !terminationPending }) else { return }
        defer {
            if let refusedCheckpoint, !LiquidReleaseBootstrap.isHeadless {
                onStartupCheckpointRefused?(refusedCheckpoint)
            }
        }
        if !nativePowerReady {
            // Initialize the durable user choice even if an energy source freezes
            // startup. A source must never turn a fresh session into user-paused.
            if !LiquidReleaseBootstrap.isHeadless {
                queue.sync { if restoreReceipt == nil { setPausedOnQueue(false) } }
            }
            onPowerReady?()
            nativePowerReady = true
        }
        guard powerLevel < .frozenHidden, queue.sync(execute: { !terminationPending }) else { return }
        nativePresentationPending = false
        do {
            if LiquidReleaseBootstrap.isHeadless {
                // Initialization verification renders the real accepted frame
                // without showing overlay surfaces or installing input monitors.
                lastRenderedTick = -1
                try renderLatest(requireOffscreen: true, allowSuspendedInitialFrame: true)
            } else {
                layers.nativeShowDesktop(displays: displays)
                onProductUI?(true)
                lastRenderedTick = -1
                // Freeze-current-state at launch still displays its accepted
                // initial frame. It does not enable recurring render/World work.
                try renderLatest(requireOffscreen: false, allowSuspendedInitialFrame: true)
            }
            var ready = queue.sync { () -> [String: Any] in
                var value = state(event: "native-ready")
                value["startupTrackerSource"] = nativeStartupTrackerSource
                value["startupResetCountOnLaunch"] = nativeResetCountOnLaunch
                value["startupRequestedBirthCount"] = nativeStartupBirths.count
                value["startupPendingBirths"] = world.hasPendingBirths || deferredStartupBirths != nil
                return value
            }
            ready["nativeRelease"] = true
            ready["headless"] = LiquidReleaseBootstrap.isHeadless
            ready["visible"] = layers.nativeDesktopVisible
            ready["nativeDesktop"] = layers.nativeDesktopDiagnostics()
            ready["externalLauncherRequired"] = false
            ready["storageLocation"] = LiquidReleaseBootstrap.storageLocation
            ready["headlessSchedulingSuppressed"] = LiquidReleaseBootstrap.isHeadless
            ready["headlessNaturalLoopAvailable"] = LiquidReleaseBootstrap.observesProductLoop
            try JSONSerialization.data(withJSONObject: ready, options: [.prettyPrinted, .sortedKeys])
                .write(to: Self.output.appendingPathComponent("native-ready.json"), options: .atomic)
        } catch {
            log(["event": "native-startup-error", "error": String(describing: error)])
            if !LiquidReleaseBootstrap.isHeadless { NSAlert(error: error).runModal() }
            NSApp.terminate(nil)
        }
    }

    /// Use the existing legal-AABB placement query, at authored birth sizes and
    /// the real normal layer. A group rectangle also leaves a clear approach corridor.
    private func mixedBirthCommands() throws -> [WorldCommand] {
        guard let round = ordinaryAssets.first(where:{$0.shape == "round"}) else { throw IPCError("Round asset missing") }
        func bounds(_ points:[Vector2],_ count:Int,_ scale:Double)->BoardRect {
            let p=Array(points.prefix(count)).map{$0*scale}
            let mean=p.reduce(Vector2.zero,+)/Double(p.count)
            let xs=p.map{$0.x-mean.x},ys=p.map{$0.y-mean.y}
            return BoardRect(x:xs.min()!,y:ys.min()!,width:xs.max()!-xs.min()!,height:ys.max()!-ys.min()!)
        }
        let ds=initialSettings.sizeScale(for:"donut"),rs=initialSettings.sizeScale(for:"round")
        let db=bounds(asset.keyframes.deflated,asset.vertexCount,ds)
        let rb=bounds(round.keyframes.deflated,round.vertexCount,rs)
        if usesTripleMixedScene { return try tripleMixedBirthCommands(donutBounds:db,roundBounds:rb,donutScale:ds,roundScale:rs) }
        for horizontal in [true,false] {
            let offset = horizontal
                ? Vector2(x:db.maxX-rb.minX+0.020,y:db.center.y-rb.center.y)
                : Vector2(x:db.center.x-rb.center.x,y:db.maxY-rb.minY+0.020)
            let x=min(db.minX,rb.minX+offset.x),y=min(db.minY,rb.minY+offset.y)
            let group=BoardRect(x:x,y:y,width:max(db.maxX,rb.maxX+offset.x)-x,height:max(db.maxY,rb.maxY+offset.y)-y)
            let preferred=obstacles.displays.first.map { Vector2(x:$0.frame.maxX-group.maxX-BalloonStartupPlacement.clearance, y:$0.frame.center.y-group.center.y) }
            let chosen=BalloonStartupPlacement.choose(bounds:group,preferred:preferred,layer:.normal,
                layerIsExplicit:true,retreatDisabled:true,displays:obstacles.displays,
                windows:obstacles.windows,occupied:[],index:0)
            guard chosen.fits else { continue }
            log(["event":"mixed-real-placement","axis":horizontal ? "horizontal" : "vertical",
                "donutPosition":[chosen.position.x,chosen.position.y],
                "roundPosition":[chosen.position.x+offset.x,chosen.position.y+offset.y],
                "donutSizeM":[db.width,db.height],"roundSizeM":[rb.width,rb.height],"roundInitialFill":0,"initialGapM":0.020])
            return [(BalloonShape.donut,chosen.position,ds,1.0),(BalloonShape.round,chosen.position+offset,rs,0.0)].map { shape,position,scale,fill in
                .positionedBirth(shape:shape,color:.ice,decor:.none,placement:.init(position:position,layer:.normal,
                    neckSoftnessDefault:initialSettings.neckSoftnessDefault(for:shape.rawValue),sizeScale:scale,initialFill:fill))
            }
        }
        log(["event":"mixed-no-free-space","donutSizeM":[db.width,db.height],"roundSizeM":[rb.width,rb.height],"obstacles":obstacleValues()])
        throw IPCError("No real normal-layer free space for actual Donut and Round birth sizes and approach corridor; no bodies created")
    }

    /// Explicit three-body direction only; reuse the existing authored dry bounds and legal group placement.
    private func tripleMixedBirthCommands(donutBounds db:BoardRect,roundBounds rb:BoardRect,
                                          donutScale ds:Double,roundScale rs:Double) throws -> [WorldCommand] {
        for horizontal in [true,false] {
            let first = horizontal
                ? Vector2(x:db.maxX-rb.minX+0.020,y:db.center.y-rb.center.y)
                : Vector2(x:db.center.x-rb.center.x,y:db.maxY-rb.minY+0.020)
            let second=first+(horizontal ? Vector2(x:rb.width+0.020,y:0):Vector2(x:0,y:rb.height+0.020))
            let x=min(db.minX,min(rb.minX+first.x,rb.minX+second.x))
            let y=min(db.minY,min(rb.minY+first.y,rb.minY+second.y))
            let group=BoardRect(x:x,y:y,width:max(db.maxX,max(rb.maxX+first.x,rb.maxX+second.x))-x,
                height:max(db.maxY,max(rb.maxY+first.y,rb.maxY+second.y))-y)
            let preferred=obstacles.displays.first.map { Vector2(x:$0.frame.maxX-group.maxX-BalloonStartupPlacement.clearance,y:$0.frame.center.y-group.center.y) }
            let chosen=BalloonStartupPlacement.choose(bounds:group,preferred:preferred,layer:.normal,
                layerIsExplicit:true,retreatDisabled:true,displays:obstacles.displays,
                windows:obstacles.windows,occupied:[],index:0)
            guard chosen.fits else { continue }
            log(["event":"mixed-triple-real-placement","axis":horizontal ? "horizontal":"vertical",
                "positions":[chosen.position,chosen.position+first,chosen.position+second].map{[$0.x,$0.y]},
                "donutSizeM":[db.width,db.height],"roundSizeM":[rb.width,rb.height],"roundInitialFill":0,"initialGapM":0.020])
            return [(BalloonShape.donut,chosen.position,ds,1.0),
                    (BalloonShape.round,chosen.position+first,rs,0.0),
                    (BalloonShape.round,chosen.position+second,rs,0.0)].map { shape,position,scale,fill in
                .positionedBirth(shape:shape,color:.ice,decor:.none,placement:.init(position:position,layer:.normal,
                    neckSoftnessDefault:initialSettings.neckSoftnessDefault(for:shape.rawValue),sizeScale:scale,initialFill:fill))
            }
        }
        log(["event":"mixed-triple-no-free-space","donutSizeM":[db.width,db.height],
            "roundSizeM":[rb.width,rb.height],"bodyCount":3,"obstacles":obstacleValues()])
        throw IPCError("No real normal-layer free space for actual Donut and two Round birth sizes and approach corridor; no bodies created")
    }

    private func obstacleValues()->[String:Any] {
        func rect(_ r:BoardRect)->[Double] {[r.x,r.y,r.width,r.height]}
        return ["timestamp":obstacles.timestamp,
            "displays":obstacles.displays.map {["id":$0.id,"frame":rect($0.frame)] as [String:Any]},
            "windows":obstacles.windows.map { w -> [String:Any] in
                ["id":w.id,"frame":rect(w.frame),"previousFrame":w.previousFrame.map(rect) as Any? ?? NSNull(),
                 "velocity":[w.velocity.x,w.velocity.y],"layer":w.layer.rawValue,
                 "blocksAllBalloonLayers":w.blocksAllBalloonLayers,"cornerRadius":w.cornerRadius]
            }]
    }
    private func revokePressureOnQueue() {
        clearPublishedPressureDepth()
        pressureSettingsCalibration = nil
        world.revokePressureAmplification()
        pendingPressureBegins.removeAll(); consumedPressure = nil; latestPressureDemand = nil
        let retired = pressureCancellationClock.revoke()
        // Never main.sync from the World queue: main may be waiting in queue.sync.
        DispatchQueue.main.async { [weak self] in
            self?.layers.retireFuturePressure(cancelledEpoch: retired)
        }
    }
    private static func isPointerHoldCommand(_ command: WorldCommand) -> Bool {
        switch command {
        case .grabBegin, .grabMove, .grabEnd, .dragBegin, .dragMove, .dragEnd,
             .surfaceForceBegin, .surfaceForceMove, .surfaceForceSet, .surfaceForceEnd,
             .inflateHoldBegin, .inflateHoldSet, .inflateHoldEnd: return true
        default: return false
        }
    }

    func allowsNewPointerHold() -> Bool {
        frameLock.lock(); defer { frameLock.unlock() }
        return publishedPointerHoldAllowed
    }

    private func retireAdmittedPointerHoldOnQueue() {
        guard let retired = admittedPointerHold?.identity else { return }
        admittedPointerHold = nil
        DispatchQueue.main.async { [weak self] in self?.onPointerHoldRetired?(retired) }
    }

    /// The Core already released attachments on this body. Discard only
    /// its admitted App lifetime; another body may have been grabbed in the same step.
    private func retireRemovedPointerHoldOnQueue(_ frame: OwnedWorldFrame) {
        guard let hold = admittedPointerHold,
              world.retiringBalloonIDs.contains(hold.target) ||
                !frame.metadata.balloons.contains(where: { $0.id == hold.target }) else { return }
        if consumedPressure?.identity == hold.identity {
            consumedPressure = nil
            gestureDepthMapping = nil
            clearPublishedPressureDepth()
        }
        if latestPressureDemand?.routerIdentity == hold.identity { latestPressureDemand = nil }
        retireAdmittedPointerHoldOnQueue()
    }

    private func retirePointerHoldOnQueue() {
        retireAdmittedPointerHoldOnQueue()
        discardQueuedPointerMovesOnQueue()
        // End consumed lifetimes before the next advancing frame can use them.
        // Preserve discrete commands in their original order and leave scheduling alone.
        pending.removeAll(where: Self.isPointerHoldCommand)
        pending.insert(contentsOf: [.inflateHoldEnd, .surfaceForceEnd, .grabEnd, .dragEnd], at: 0)
        pendingPressureBegins.removeAll()
        droppedHoldID = nil
        admittedWaterHold = nil
    }

    private func setSystemSuspendedOnQueue(_ value: Bool) {
        if value && !systemSuspended && !paused { retirePointerHoldOnQueue() }
        if value != systemSuspended {
            windowInterpolator.reset()
            if !value && initialized && obstacleReplayIdentity == nil {
                // Power arbitration restarts the tracker after resuming this
                // timer. A closed or moved window must not survive that gap.
                minimumTrackerSnapshotTime = ProcessInfo.processInfo.systemUptime
                waitingForTrackerSnapshot = true
            }
        }
        systemSuspended = value
    }

    private func admittingPointerInput(_ commands: [WorldCommand], gesture: PressureRouterGestureID?) -> [WorldCommand] {
        if paused || systemSuspended { return commands.filter { !Self.isPointerHoldCommand($0) } }
        if let gesture, gesture != admittedPointerHold?.identity,
           !commands.contains(where: { if case .grabBegin = $0 { return true }; return false }) {
            return commands.filter { !Self.isPointerHoldCommand($0) }
        }
        return commands
    }

    private func setPausedOnQueue(_ requested: Bool) {
        let value = requested || submittedSettings().effectiveTimeScale == 0
        if value && !paused && !systemSuspended { retirePointerHoldOnQueue() }
        if value != paused {
            if value { windowInterpolator.reset() }
            else { windowInterpolator.rebase(on: obstacles) }
        }
        clearPublishedPressureDepth()
        world.revokePressureAmplification()
        pendingPressureBegins.removeAll(); consumedPressure = nil; latestPressureDemand = nil
        if value { revokePressureOnQueue(); cancelProductConnectionDragOnQueue() }
        paused = value
        pending.removeAll {
            switch $0 { case .pause, .resume: return true; default: return false }
        }
        // The scheduler owns the user's pause. Resume also clears any Core pause
        // restored from an older session, before the next real advancing step.
        if !value { pending.append(.resume) }
    }
    /// User pause and resume. A failed World never steps again, so resuming it
    /// first rebuilds the World from the last good checkpoint.
    private func requestPausedOnQueue(_ value: Bool) {
        if !value, failure != nil, !recoverFailedWorldOnQueue() { return }
        setPausedOnQueue(value)
        // A selection admitted just before pausing must reach the paused frame.
        if value, let ids = Self.latestSelection(in: pending) {
            _ = applyPausedSelectionOnQueue(ids)
        }
        // Pause at the last accepted frame, including wet rendering work that
        // was already captured before the scheduler stopped.
        if value, !wetPublications.isEmpty { drainWetPublicationsOnQueue() }
    }
    /// Rebuilds the World from the checkpoint this session last saved or restored,
    /// the same replacement a world-file open uses. The failed World is never
    /// written; input accepted after that checkpoint is lost, as on a failed quit.
    private func recoverFailedWorldOnQueue() -> Bool {
        guard let failed = failure else { return true }
        var row: [String: Any] = ["error": failed, "checkpoint": activeCheckpoint.path,
                                  "failedTick": current()?.metadata.tick ?? -1, "checkpointOverwritten": false]
        do {
            guard initialized, !terminationPending else {
                throw IPCError("No checkpoint from this session yet")
            }
            if let openedWorldRecovery {
                row.removeValue(forKey: "checkpoint")
                row["recoverySource"] = "explicit-world"
                try restoreCheckpoint(reconcileCurrentSettings: true, external: openedWorldRecovery,
                                      currentSettings: submittedSettings(), recoveringFailedWorld: true)
            } else {
                // Only this session's save or restore sets checkpointBytes.
                guard checkpointBytes > 0 else { throw IPCError("No checkpoint from this session yet") }
                try restoreCheckpoint(at: activeCheckpoint, reconcileCurrentSettings: true,
                                      currentSettings: submittedSettings(), recoveringFailedWorld: true)
            }
        } catch {
            row["event"] = "world-failure-recovery-refused"; row["recoveryError"] = String(describing: error)
            log(row)
            if !LiquidReleaseBootstrap.isHeadless {
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = L("物理模拟已停止，无法从存档恢复")
                    alert.informativeText = L("现有存档未被改动。请退出后重新打开 BalloonSpace。")
                    alert.runModal()
                }
            }
            return false
        }
        failure = nil
        syncProductConnectionStateOnQueue()
        failureRecoveries += 1; lastRecoveredFailure = failed
        row["event"] = "world-failure-recovered"; row["restoredTick"] = current()?.metadata.tick ?? -1
        row["recoveries"] = failureRecoveries
        log(row)
        return true
    }
    /// Core replaces the whole selected set, so the last selection in a batch wins.
    static func latestSelection(in commands: [WorldCommand]) -> [BalloonID]? {
        for command in commands.reversed() { if case let .selectionChanged(ids) = command { return ids } }
        return nil
    }
    private func pausedWindowConnectionsChanged(from previous: ObstacleSnapshot, to next: ObstacleSnapshot) -> Bool {
        guard let attached = current()?.metadata.connections.compactMap(\.windowID), !attached.isEmpty else { return false }
        let present = Set(next.windows.map(\.id))
        let disconnected = Set(ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: present, events: next.windowLifecycleEvents, removedWindowIDs: next.removedWindowIDs))
        let visibilityChanges = present.symmetricDifference(previous.windows.map(\.id))
        return attached.contains { disconnected.contains($0) || visibilityChanges.contains($0) }
    }

    private func applyPausedSelectionOnQueue(_ ids: [BalloonID]) -> Bool {
        applyPausedWorldUpdateOnQueue(selection: ids)
    }

    /// Commit paused selection and connection lifecycle without advancing the physical frame.
    /// A zero-elapsed step can admit queued Core births, so keep the existing birth guard.
    private func applyPausedWorldUpdateOnQueue(selection: [BalloonID]?) -> Bool {
        guard paused, initialized, !terminationPending, failure == nil, !pressureFixtureActive,
              !displayMappingInProgress, !waitingForTrackerSnapshot, !world.hasPendingBirths else { return false }
        do {
            let commands: [WorldCommand] = selection.map { [.selectionChanged(ids: $0)] } ?? []
            let frame = try world.stepOwned(realElapsed: 0, obstacles: obstacles,
                commands: commands, substepsPerFrame: physicsSubstepsPerFrame)
            if selection != nil {
                // An older queued selection would overwrite this one at resume.
                pending.removeAll { if case .selectionChanged = $0 { return true }; return false }
            }
            publish(frame)
        } catch { fail(error) }
        return true
    }
    func togglePaused() { queue.sync { requestPausedOnQueue(!paused) } }
    func productMenuState() -> (paused: Bool, windows: [WindowObstacle], maxBalloonCount: Int) {
        queue.sync { (paused, obstacles.windows, submittedSettings().maxBalloonCount) }
    }
    func productLayerMoveAllState() -> ([BalloonSnapshot], [WindowObstacle]) {
        queue.sync { (current()?.metadata.balloons ?? [], obstacles.windows) }
    }
    func setProductPaused(_ value: Bool) { queue.sync { requestPausedOnQueue(value) } }

    func resumeProductFromUserPause() throws {
        try queue.sync {
            if failure != nil, !recoverFailedWorldOnQueue() { return }
            var settings = submittedSettings()
            if settings.effectiveTimeScale == 0 {
                // A loaded World keeps its own speed without replacing app preferences.
                settings.timeScale = PhysicsSettings().timeScale
                try appendProductSettingsOnQueue(settings)
            }
            requestPausedOnQueue(false)
        }
    }
    /// The window table the World queue last received, published without waiting for a step.
    func productPublishedWindows() -> [WindowObstacle] {
        frameLock.lock(); defer { frameLock.unlock() }
        return pointerWindows
    }

    /// Everything a context menu reads when it opens, from one visit to the World queue.
    struct ProductMenuReads {
        var paused: Bool
        var maxBalloonCount: Int
        /// Accepted balloons and the admitted commands not yet stepped, for "submitted" values.
        var balloons: [BalloonSnapshot]
        var pending: [WorldCommand]
        var gates: [(command: WorldCommand, permitted: Bool)]

        func permits(_ command: WorldCommand) -> Bool? {
            gates.first { $0.command == command }?.permitted
        }
        func autoInflate(_ id: BalloonID) -> Bool? { R141OwnedAppRuntime.submittedAutoInflate(id, balloons, pending) }
        func sizeMultiplier(_ id: BalloonID) -> Double? { R141OwnedAppRuntime.submittedSizeMultiplier(id, balloons, pending) }
        func decor(_ id: BalloonID) -> BalloonDecor? { R141OwnedAppRuntime.submittedDecor(id, balloons, pending) }
        func retreatDisabled(_ ids: [BalloonID]) -> Bool? { R141OwnedAppRuntime.submittedRetreatDisabled(ids, balloons, pending) }
    }

    /// One queue.sync for a menu: it follows input sent before it (FIFO), and gates `commands`
    /// exactly as `permitsProductMenuCommand` would.
    func productMenuReads(gating commands: [WorldCommand]) -> ProductMenuReads {
        queue.sync {
            drainInputMailboxOnQueue()
            let frame = current()
            return ProductMenuReads(paused: paused, maxBalloonCount: submittedSettings().maxBalloonCount,
                                    balloons: frame?.metadata.balloons ?? [], pending: pending,
                                    gates: commands.map { ($0, permitsProductMenuCommandOnQueue($0)) })
        }
    }

    /// Consult the same command preflight and actual target backend as stepOwned.
    func permitsProductMenuCommand(_ command: WorldCommand) -> Bool {
        queue.sync { permitsProductMenuCommandOnQueue(command) }
    }

    private func permitsProductMenuCommandOnQueue(_ command: WorldCommand) -> Bool {
        do {
            guard failure == nil, let frame = current() else { return false }
            if case .inflate(_, .toMax, _) = command, !submittedSettings().allowOverInflation { return false }
            do {
                try preflightOwnedRuntimeCommands([command], dryCyclePolicy: world.ownedDryCyclePolicy,
                    allowsReferenceBirth: { shape in self.ordinaryAssets.contains { $0.shape == shape.rawValue } },
                    isOwnedBody: { id in
                        guard let index = frame.metadata.balloons.firstIndex(where: { $0.id == id }) else { return false }
                        return frame.isOwnedDrawable(index)
                    }, allowsReferenceNeckSoftness: world.canAdjustReferenceNeckSoftness,
                    allowsWorldGasCatalog: R141OwnedSession.admitsWorldGasCatalog)
                guard try admitWaterCommands([command], commitHold:false).refusals.isEmpty else { return false }
                return true
            } catch { return false }
        }
    }
    private func captureTexture(width: Int, height: Int) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
            width: width, height: height, mipmapped: false)
        descriptor.storageMode = .shared; descriptor.usage = [.renderTarget, .shaderRead]
        guard let target = texture.device.makeTexture(descriptor: descriptor) else {
            throw IPCError("Screen capture texture allocation failed")
        }
        return target
    }
    func setPreviewVisible(_ visible: Bool, view: String = "preview", displayID: Int? = nil) throws {
        precondition(Thread.isMainThread)
        if LiquidReleaseBootstrap.isHeadless {
            guard !visible else { throw IPCError("Headless release verification cannot display UI") }
        } else {
            if visible {
                layers.nativeShowDesktop(displays: displays)
                onProductUI?(true)
                lastRenderedTick = -1
                try renderLatest(requireOffscreen: false)
            } else { layers.nativeHideDesktop(); onProductUI?(false) }
            return
        }
        if visible {
            guard view == "preview" || view == "fixed-screen" else { throw IPCError("Unknown visible view; use preview or fixed-screen") }
            if view == "fixed-screen" {
                let preferred = displayID ?? Int(CGMainDisplayID())
                guard let info = displays.displays.first(where: { $0.id == preferred }) ?? (displayID == nil ? displays.displays.first : nil),
                      let screen = displays.selectedScreens.first(where: { Int(displays.displayID(of: $0)) == info.id }),
                      let viewport = R141FixedScreenViewport(displayID: info.id, screenFrame: screen.frame,
                          worldRect: info.region.frame, backingScale: Double(screen.backingScaleFactor)) else {
                    throw IPCError("Selected physical display is unavailable")
                }
                let actual = queue.sync { obstacles.displays.first { $0.id == info.id }?.frame }
                guard DisplayManager.regionsEquivalent(actual, info.region.frame) else {
                    throw IPCError("Fixed-screen view requires this display's current World mapping; recorded display geometry differs")
                }
                let target = try captureTexture(width: viewport.pixelWidth, height: viewport.pixelHeight)
                // End input in the old coordinates before replacing its visible surface.
                layers.r141HidePreview(); onProductUI?(false)
                fixedScreenViewport = viewport; texture = target
                camera = (viewport.origin, viewport.size)
            } else if fixedScreenViewport != nil {
                let target = try captureTexture(width: 640, height: 640)
                layers.r141HidePreview(); onProductUI?(false)
                fixedScreenViewport = nil; camera = nil; texture = target
            }
            lastRenderedTick = -1
            try renderLatest()
            guard let (origin, size) = camera else { throw IPCError("No current render camera") }
            if let fixed = fixedScreenViewport {
                guard let screen = displays.selectedScreens.first(where: { Int(displays.displayID(of: $0)) == fixed.displayID }) else {
                    throw IPCError("Fixed screen disconnected before showing")
                }
                try layers.r141ShowPreview(origin: origin, size: size, screen: screen,
                    frame: fixed.screenFrame, displayID: fixed.displayID)
            } else { try layers.r141ShowPreview(origin: origin, size: size) }
            onProductUI?(true)
            lastRenderedTick = -1
            try renderLatest()
        } else { layers.r141HidePreview(); onProductUI?(false) }
    }
    /// Match pointer coordinates and hit tolerance to the camera used to draw.
    /// Adding a body may widen that camera without resizing physical geometry.
    func previewPointsToMeters() -> Double? {
        precondition(Thread.isMainThread)
        if layers.nativeDesktopVisible { return 1 / displays.pointsPerMeter }
        guard let camera, let frame = layers.r141PreviewDiagnostics()["windowFramePoints"] as? [CGFloat],
              frame.count == 4, frame[2] > 0 else { return nil }
        return camera.1.x / Double(frame[2])
    }
    func previewWorldPoint(_ point: NSPoint) -> Vector2 {
        precondition(Thread.isMainThread)
        if layers.nativeDesktopVisible { return displays.toWorld(point) }
        if let fixed = fixedScreenViewport { return fixed.worldPoint(point) }
        guard let camera, let frame = layers.r141PreviewDiagnostics()["windowFramePoints"] as? [CGFloat],
              frame.count == 4, frame[2] > 0, frame[3] > 0 else { return .zero }
        return Vector2(x: camera.0.x + Double((point.x-frame[0])/frame[2])*camera.1.x,
                       y: camera.0.y + Double((point.y-frame[1])/frame[3])*camera.1.y)
    }
    // This token identifies the actual owned World generation, not a render or list index.
    private var ropeInteractionScope = NSObject()
    private var ropeInteractionLease: UUID?
    private var lastAppliedRopePointer: Vector2?
    private var releaseRopeAfterStep = false
    private var ropeInteractionSequence: UInt64 = 0
    private let ropeMoveLock = NSLock()
    private var pendingRopeMove: (point: Vector2, scope: AnyObject)?
    private var publishedConnectionScope = NSObject()
    private var acceptsProductConnectionState = false

    private func syncProductConnectionStateOnQueue() {
        frameLock.lock()
        publishedConnectionScope = ropeInteractionScope
        acceptsProductConnectionState = initialized && !terminationPending && failure == nil
        frameLock.unlock()
    }

    func productConnectionState() -> ConnectionInteractionState {
        frameLock.lock()
        let available = acceptsProductConnectionState
        let frame = latestAccepted
        let scope = publishedConnectionScope
        frameLock.unlock()
        guard available else { return .init(snapshot: nil, scope: nil) }
        return .init(snapshot: frame?.metadata, scope: scope)
    }

    func productConnectionHitState() -> ConnectionInteractionState {
        precondition(Thread.isMainThread)
        guard drawnConnectionState.snapshot?.connections.isEmpty == false else { return .init() }
        return productConnectionState().presentedHitState(drawnConnectionState)
    }

    func beginProductConnectionDrag(_ request: ConnectionDragRequest) -> Bool {
        queue.sync {
            guard initialized, !paused, !systemSuspended, !terminationPending, failure == nil,
                  request.scope === ropeInteractionScope,
                  let id = request.connection.id,
                  let connection = current()?.metadata.connections.first(where: { $0.id == id }),
                  connection.isActive, connection.kind == request.connection.kind,
                  connection.balloonA == request.connection.balloonA,
                  connection.balloonB == request.connection.balloonB,
                  connection.windowID == request.connection.windowID,
                  request.segmentIndex >= 0, request.segmentIndex <= request.connection.points.count,
                  request.segmentFraction.isFinite, (0...1).contains(request.segmentFraction) else { return false }
            // Published rope vertices are material nodes. Arc-length normalization would
            // silently slide the grip to different material as the chain stretches.
            let materialS = (Double(request.segmentIndex) + request.segmentFraction) /
                Double(request.connection.points.count + 1)
            cancelProductConnectionDragOnQueue()
            guard let lease = world.beginRopeMidpointDrag(connectionID: id,
                materialS: materialS, pointer: request.worldPoint) else { return false }
            ropeInteractionLease = lease; ropeInteractionSequence = 0
            lastAppliedRopePointer = request.worldPoint
            return true
        }
    }

    func moveProductConnectionDrag(_ point: Vector2, scope: AnyObject) {
        // The solver evaluates one absolute target per frame. Keep the newest
        // event without making the window thread wait for the current solve.
        ropeMoveLock.lock()
        pendingRopeMove = (point, scope)
        ropeMoveLock.unlock()
    }

    @discardableResult
    private func applyLatestRopeMoveOnQueue() -> Bool {
        ropeMoveLock.lock()
        let move = pendingRopeMove
        pendingRopeMove = nil
        ropeMoveLock.unlock()
        guard let (point, scope) = move, scope === ropeInteractionScope,
              let lease = ropeInteractionLease, point != lastAppliedRopePointer else { return false }
        guard !paused, !systemSuspended, !terminationPending, failure == nil,
              ropeInteractionSequence < UInt64.max else { cancelProductConnectionDragOnQueue(); return false }
        ropeInteractionSequence += 1
        guard world.moveRopeMidpointDrag(lease, pointer: point, sequence: ropeInteractionSequence) else {
            cancelProductConnectionDragOnQueue(); return false
        }
        lastAppliedRopePointer = point
        return true
    }

    func endProductConnectionDrag(scope: AnyObject, cancelled: Bool) {
        // Mouse-up needs no result. A later begin is a queue.sync and stays ordered after this.
        queue.async { [self] in
            guard scope === ropeInteractionScope else { return }
            // Mouse-up can carry the newest drag point. Use it in the next
            // scheduled step before letting the rope rebound. No extra step.
            if !cancelled, applyLatestRopeMoveOnQueue() {
                releaseRopeAfterStep = true
            } else {
                cancelProductConnectionDragOnQueue()
            }
        }
    }

    private func cancelProductConnectionDragOnQueue() {
        ropeMoveLock.lock()
        pendingRopeMove = nil
        ropeMoveLock.unlock()
        if let lease = ropeInteractionLease { _ = world.endRopeMidpointDrag(lease) }
        ropeInteractionLease = nil; ropeInteractionSequence = 0
        lastAppliedRopePointer = nil
        releaseRopeAfterStep = false
    }

    func stop() {
        // Pending publications must not recreate surfaces after quit/release.
        presentationSuspended = true
        layers.nativeHideDesktop()
        queue.sync {
            cancelProductConnectionDragOnQueue()
            terminationPending = true
            schedulerStarted = false
            reschedulePhysicsTimerOnQueue()
            syncProductConnectionStateOnQueue()
            drainWetPublicationsOnQueue()
            publicationGeneration = UUID()
        }
        layers.r141HidePreview(); renderTimer?.invalidate(); renderTimer = nil; autosaveTimer?.invalidate(); autosaveTimer = nil; ipc.stop()
    }
    /// Pointer and menu input whose sender needs no result. The AppKit thread never waits
    /// for a World solve: batches keep their send order (begin before move before end) and
    /// are admitted on the queue by the next step or sooner. A move of the held gesture
    /// coalesces into an immediately preceding move of the same gesture (latest value wins);
    /// discrete commands, including every end, are never coalesced or dropped here.
    /// `accepted` runs on the main thread after the whole batch was admitted.
    func submitAsync(_ commands: [WorldCommand], pressureGesture: PressureRouterGestureID? = nil,
                     coalescingPairConnection: Bool = false, worldGeneration: UUID? = nil,
                     accepted: (() -> Void)? = nil) {
        guard !commands.isEmpty else { return }
        var discrete = commands
        var move: (kind: InputBatch.Move, point: Vector2)?
        if pressureGesture != nil, let split = Self.trailingPointerMove(commands) {
            discrete = Array(commands.dropLast(split.count))
            move = (split.kind, split.point)
        }
        var schedule = false
        frameLock.lock()
        if !discrete.isEmpty {
            // Core replaces the whole selected set: a newer box selection supersedes an unadmitted one.
            if Self.isSelectionOnly(discrete), let last = inputMailbox.indices.last,
               !(last == 0 && inputMailboxHeadBusy),
               case let .commands(previous, gesture, generation, coalescing, callbacks) = inputMailbox[last],
               Self.isSelectionOnly(previous), generation == worldGeneration {
                inputMailbox[last] = .commands(discrete, gesture: gesture, worldGeneration: generation,
                    coalescingPairConnection: coalescing, accepted: callbacks + (accepted.map { [$0] } ?? []))
            } else {
                inputMailbox.append(.commands(discrete, gesture: pressureGesture, worldGeneration: worldGeneration,
                    coalescingPairConnection: coalescingPairConnection, accepted: accepted.map { [$0] } ?? []))
            }
            // Discrete input is admitted at once; moves alone wait for the next step's drain.
            if !inputDrainScheduled { inputDrainScheduled = true; schedule = true }
        }
        if let move, let gesture = pressureGesture {
            if let last = inputMailbox.indices.last, !(last == 0 && inputMailboxHeadBusy),
               case let .move(kind, held, generation, _, latest) = inputMailbox[last],
               held == gesture, generation == worldGeneration, Self.coalesces(kind, move.kind) {
                inputMailbox[last] = .move(move.kind, gesture: gesture, worldGeneration: generation,
                                           previous: latest, latest: move.point)
            } else {
                inputMailbox.append(.move(move.kind, gesture: gesture, worldGeneration: worldGeneration,
                                          previous: nil, latest: move.point))
            }
        }
        frameLock.unlock()
        if schedule { queue.async { [weak self] in self?.drainInputMailboxOnQueue() } }
    }

    /// The router's per-drag moves: a lone grab move, a pressed/pulled skin move, or a held puff.
    private static func trailingPointerMove(_ commands: [WorldCommand])
        -> (kind: InputBatch.Move, point: Vector2, count: Int)? {
        if commands.count >= 2, case let .grabMove(point) = commands[commands.count - 2] {
            switch commands[commands.count - 1] {
            case let .surfaceForceMove(target) where target == point: return (.surfaceForce, point, 2)
            case let .inflateHoldBegin(id, deflate, cursor) where cursor == point && commands.count == 2:
                return (.puff(id: id, deflate: deflate), point, 2)
            default: break
            }
        }
        if commands.count == 1, case let .grabMove(point) = commands[0] { return (.grab, point, 1) }
        return nil
    }

    private static func coalesces(_ held: InputBatch.Move, _ next: InputBatch.Move) -> Bool {
        switch (held, next) {
        case (.grab, .grab), (.surfaceForce, .surfaceForce): return true
        case let (.puff(a, _), .puff(b, _)): return a == b
        default: return false
        }
    }

    private static func isSelectionOnly(_ commands: [WorldCommand]) -> Bool {
        guard commands.count == 1, case .selectionChanged = commands[0] else { return false }
        return true
    }

    /// Admit everything sent so far, in order. Called by the drain block, before each step,
    /// before a synchronous submit, and before a save.
    private func drainInputMailboxOnQueue() {
        guard !inputDrainActive else { return }
        inputDrainActive = true
        defer { inputDrainActive = false }
        while true {
            frameLock.lock()
            inputDrainScheduled = false
            guard let batch = inputMailbox.first else { frameLock.unlock(); return }
            inputMailboxHeadBusy = true
            frameLock.unlock()
            admitInputBatchOnQueue(batch)
            // Remove only after admission published its effect, so input reads never miss it.
            frameLock.lock()
            if inputMailboxHeadBusy, !inputMailbox.isEmpty { inputMailbox.removeFirst() }
            inputMailboxHeadBusy = false
            frameLock.unlock()
        }
    }

    private func admitInputBatchOnQueue(_ batch: InputBatch) {
        switch batch {
        case let .move(kind, gesture, generation, previous, latest):
            // Keep the final delta used by Core at release, within the same admitted gesture.
            var commands: [WorldCommand] = []
            if let previous { commands.append(.grabMove(worldPoint: previous)) }
            commands.append(.grabMove(worldPoint: latest))
            switch kind {
            case .grab:
                pending += admittingPointerInput(commands, gesture: gesture)
                return
            case .surfaceForce: commands.append(.surfaceForceMove(worldPoint: latest))
            case let .puff(id, deflate): commands.append(.inflateHoldBegin(id: id, deflate: deflate, cursor: latest))
            }
            do { try submitOnQueue(commands, pressureGesture: gesture, worldGeneration: generation) }
            catch { FileHandle.standardError.write(Data(("R141 product input refused: \(error)\n").utf8)) }
        case let .commands(commands, gesture, generation, coalescing, accepted):
            do {
                try submitOnQueue(commands, pressureGesture: gesture, coalescingPairConnection: coalescing,
                                  worldGeneration: generation)
                if !accepted.isEmpty { DispatchQueue.main.async { accepted.forEach { $0() } } }
            } catch { FileHandle.standardError.write(Data(("R141 product input refused: \(error)\n").utf8)) }
        }
    }

    /// A retired hold or replaced World discards its unadmitted motion, never a discrete command.
    private func discardQueuedPointerMovesOnQueue() {
        frameLock.lock()
        let keepHead = inputMailboxHeadBusy && !inputMailbox.isEmpty
        let head = keepHead ? Array(inputMailbox.prefix(1)) : []
        inputMailbox = head + inputMailbox.dropFirst(keepHead ? 1 : 0).filter {
            if case .move = $0 { return false }
            return true
        }
        frameLock.unlock()
    }

    private func hasPendingPairConnection(_ commands: [WorldCommand]) -> Bool {
        guard commands.count == 1, case let .connect(a, b) = commands[0] else { return false }
        for command in pending.reversed() {
            switch command {
            case let .connect(x, y) where (a == x && b == y) || (a == y && b == x):
                return true
            case let .disconnect(ids, kinds) where kinds.contains(.rubberBandBalloon)
                && (ids.contains(a) || ids.contains(b)):
                return false
            default: break
            }
        }
        return false
    }

    func submit(_ commands: [WorldCommand], pressureGesture: PressureRouterGestureID? = nil,
                connectionScope: AnyObject? = nil, coalescingPairConnection: Bool = false,
                worldGeneration: UUID? = nil) throws {
        try queue.sync {
            // Input sent earlier without waiting precedes this command.
            drainInputMailboxOnQueue()
            try submitOnQueue(commands, pressureGesture: pressureGesture, connectionScope: connectionScope,
                              coalescingPairConnection: coalescingPairConnection, worldGeneration: worldGeneration)
        }
    }

    private func submitOnQueue(_ commands: [WorldCommand], pressureGesture: PressureRouterGestureID? = nil,
                               connectionScope: AnyObject? = nil, coalescingPairConnection: Bool = false,
                               worldGeneration: UUID? = nil) throws {
        do {
            if let worldGeneration, worldGeneration != publicationGeneration {
                throw IPCError(L("当前世界已切换，请重试此命令。"))
            }
            guard failure == nil else { throw IPCError(failure!) }
            // Menu and shortcut can both ask for the same knot pair before the first
            // accepted rope is visible, especially while the World is paused.
            if coalescingPairConnection && hasPendingPairConnection(commands) { return }
            if let connectionScope {
                guard connectionScope === ropeInteractionScope, !terminationPending else {
                    throw IPCError("Stale connection interaction scope")
                }
                for command in commands {
                    let id: Int
                    switch command {
                    case let .disconnectConnection(value): id = value
                    case let .reconnectConnectionToWindowEdge(value, _, _): id = value
                    default: throw IPCError("Unsupported scoped connection command")
                    }
                    guard current()?.metadata.connections.contains(where: { $0.id == id && $0.isActive }) == true else {
                        throw IPCError("Connection is no longer active")
                    }
                }
            }
            // Match ordinary product placement using this queue's actual inputs.
            // Product menus/IPC already resolved decoration on the main thread.
            var acceptedSettings = world.settings
            for command in pending {
                if case let .applySettings(value) = command { acceptedSettings = value }
            }
            let pointerInput = admittingPointerInput(commands, gesture: pressureGesture)
            if pointerInput.isEmpty && !commands.isEmpty {
                if pressureGesture == nil { throw IPCError("Pointer hold is unavailable while paused") }
                return
            }
            var effective = try NC7BirthCommandNormalizer.normalize(withoutStaleHold(pointerInput), assets: ordinaryAssets,
                settings: acceptedSettings, obstacles: obstacles,
                existing: current()?.metadata.balloons ?? [], resolveDecor: { _ in .none },
                preservingRawBirths: [.donut])
            let waterAdmission = try admitWaterCommands(effective, commitHold: false)
            effective = waterAdmission.commands
            if effective.contains(where: {
                switch $0 {
                case .applySettings, .setNeckSoftnessOverride: return true
                default: return false
                }
            }) {
                try preflightOwnedRuntimeCommands(effective, dryCyclePolicy: world.ownedDryCyclePolicy,
                    allowsReferenceBirth: { shape in self.ordinaryAssets.contains { $0.shape == shape.rawValue } },
                    isOwnedBody: { id in
                        guard let frame = self.current(), let i = frame.metadata.balloons.firstIndex(where: { $0.id == id }) else { return false }
                        return frame.isOwnedDrawable(i)
                    }, allowsReferenceNeckSoftness: world.canAdjustReferenceNeckSoftness,
                    allowsWorldGasCatalog: R141OwnedSession.admitsWorldGasCatalog)
                _ = try OrdinaryMaterialCommandAdmission.project(pending + effective,
                    from: world.ordinaryMaterialCommandState)
            }
            let accepted = effective.filter {
                switch $0 { case .pause, .resume: return false; default: return true }
            }
            // A paused World does not step, but a selection must show at once.
            // Only the latest selection is applied now; every other command stays queued in order.
            var queued = accepted
            if let ids = Self.latestSelection(in: accepted), applyPausedSelectionOnQueue(ids) {
                queued.removeAll { if case .selectionChanged = $0 { return true }; return false }
            }
            if let identity = pressureGesture {
                for (offset, command) in queued.enumerated() {
                    switch command {
                    case let .grabBegin(target, _):
                        admittedPointerHold = (identity, target)
                        pendingPressureBegins[pending.count + offset] = identity
                    case .grabEnd where admittedPointerHold?.identity == identity:
                        admittedPointerHold = nil
                    default: break
                    }
                }
            }
            admittedWaterHold = waterAdmission.hold
            pending += queued
            // Input reads follow admitted selections and removals without waiting for this queue.
            if queued.contains(where: {
                switch $0 { case .removeBalloon, .selectionChanged: return true; default: return false }
            }) {
                refreshInputBalloonIDs()
            }
            publishBalloonPowerTransitionOnQueue()
            for command in effective {
                switch command {
                case .pause: requestPausedOnQueue(true)
                case .resume: setPausedOnQueue(false)
                default: break
                }
            }
            if !commands.isEmpty { acceptedProductBatches += 1 }
            log(["event": "product-enqueue", "commands": commands.count, "tick": current()?.metadata.tick ?? -1])
            if !waterAdmission.refusals.isEmpty {
                log(["event":"water-input-local-refusal", "acceptedCommands":effective.count,
                     "refusals":waterAdmission.refusals])
                throw IPCError("Accepted \(effective.count) commands; rejected only unsupported water actions: " + waterAdmission.refusals.joined(separator:"; "))
            }
        }
    }
    private func admitWaterCommands(_ commands: [WorldCommand], commitHold: Bool)
        throws -> (commands: [WorldCommand], refusals: [String], hold: (id: BalloonID, deflate: Bool)?) {
        let relevant = commands.contains { command in
            switch command {
            case .inflate, .inflateHoldBegin, .inflateHoldSet, .inflateHoldEnd, .autoInflate, .setNextGas, .setGas, .openNozzle: return true
            default: return false
            }
        }
        guard relevant else { return (commands, [], admittedWaterHold) }
        guard let frame = current() else { throw IPCError("No accepted frame for water input admission") }
        var next = frame.metadata.ordinaryNextGasSpeciesID
        // Only enabling an automatic pump consults existing wet bodies.
        let enablesAutomaticInflation = commands.contains {
            if case .autoInflate(_, true) = $0 { return true }
            return false
        }
        var wet: Set<BalloonID> = enablesAutomaticInflation
            ? Set(try world.sharedWetAcceptedFrame().bodies.map(\.balloonID)) : []
        for command in pending {
            if case let .setNextGas(species) = command { next = species.rawValue }
            if next == GasSpecies.liquidWater.rawValue {
                if case let .inflate(id, mode, _) = command, (mode == .once || mode == .toStandard || mode == .fillToStandard || mode == .toMax) { wet.insert(id) }
                if case let .inflateHoldBegin(id, deflate, _) = command, !deflate { wet.insert(id) }
            }
        }
        var hold = admittedWaterHold
        var accepted: [WorldCommand] = [], refusals: [String] = []
        for command in commands {
            do {
                switch command {
                case let .setNextGas(species):
                    // Changing global contents is independent of unsupported bodies.
                    // An active hold would consume that species immediately: end only
                    // that pointer action if its target cannot accept water.
                    if species == .liquidWater, let active = hold, !active.deflate {
                        do { try world.validateSharedWaterInput(balloonID: active.id) }
                        catch { accepted.append(.inflateHoldEnd); hold = nil
                            refusals.append("Stopped hold on \(active.id): \(error)") }
                    }
                    next = species.rawValue
                case let .inflate(id, mode, _):
                    if next == GasSpecies.liquidWater.rawValue && (mode == .once || mode == .toStandard || mode == .fillToStandard || mode == .toMax) {
                        try world.validateSharedWaterInput(balloonID:id); wet.insert(id)
                    }
                case let .inflateHoldBegin(id, deflate, _):
                    if !deflate && next == GasSpecies.liquidWater.rawValue {
                        try world.validateSharedWaterInput(balloonID:id); wet.insert(id)
                    }
                    hold = (id, deflate)
                case let .inflateHoldSet(deflate):
                    if let active = hold {
                        if !deflate && next == GasSpecies.liquidWater.rawValue {
                            try world.validateSharedWaterInput(balloonID:active.id); wet.insert(active.id)
                        }
                        hold = (active.id, deflate)
                    }
                case .inflateHoldEnd: hold = nil
                case let .autoInflate(id, on):
                    if on && (wet.contains(id) || next == GasSpecies.liquidWater.rawValue) {
                        throw IPCError("Target \(id): automatic wet fill is not implemented")
                    }
                case let .setGas(id, species):
                    if species == .liquidWater {
                        throw IPCError("Target \(id): replacing existing contents with water is not implemented")
                    }
                    // The Core can replace the current liquid with gas. It
                    // keeps the verified cavity for history and later fills,
                    // so automatic wet-reference filling stays unsupported.
                default: break
                }
                accepted.append(command)
            } catch {
                if case .inflateHoldSet = command { accepted.append(.inflateHoldEnd); hold = nil }
                refusals.append(String(describing:error))
            }
        }
        if commitHold { admittedWaterHold = hold }
        return (accepted, refusals, hold)
    }
    /// Queue order is also the session settings order: actual World state plus
    /// discrete admitted commands that have not run while paused.
    private func submittedSettings() -> PhysicsSettings {
        pending.reduce(world.settings) { settings, command in
            if case let .applySettings(value) = command { return value }
            return settings
        }
    }
    func productCustomGasMenuEntries() -> [(species: GasSpecies, title: String)] {
        queue.sync {
            let settings = submittedSettings()
            return settings.customGases.compactMap { definition in
                R141OwnedSession.productCustomGasSpecies(definition.id, in: settings).map { ($0, definition.name) }
            }
        }
    }

    func productCustomGasSpecies(_ raw: String) -> GasSpecies? {
        queue.sync { R141OwnedSession.productCustomGasSpecies(raw, in: submittedSettings()) }
    }

    func validateSettingsUpdate(_ preferences: AppSettings, replacing previous: AppSettings) throws {
        try queue.sync {
            guard failure == nil else { throw IPCError(failure!) }
            let submitted = submittedSettings()
            let settings = R141OwnedSession.applyingPreferenceEdits(preferences, replacing: previous, to: submitted)
            guard settings != submitted else { return }
            try preflightOwnedRuntimeCommands([.applySettings(settings)],
                allowsWorldGasCatalog: R141OwnedSession.admitsWorldGasCatalog)
            _ = try OrdinaryMaterialCommandAdmission.project(pending + [.applySettings(settings)],
                from: world.ordinaryMaterialCommandState)
        }
    }
    func commitProductSettings(_ settings: AppSettings) throws {
        try queue.sync {
            guard let frame = current() else {
                throw IPCError(failure ?? "No accepted owned publication for settings")
            }
            let prior = try NC7StableCheckpoint.readSettings()
            let submitted = submittedSettings()
            let physics = R141OwnedSession.applyingPreferenceEdits(settings, replacing: prior, to: submitted)
            if physics != submitted {
                // A failed simulation cannot accept new physics. Unrelated UI/
                // power settings still use the normal durable settings validator
                // and the last accepted publication, without touching the World.
                if let failure { throw IPCError(failure) }
                try preflightOwnedRuntimeCommands([.applySettings(physics)],
                    allowsWorldGasCatalog: R141OwnedSession.admitsWorldGasCatalog)
                _ = try OrdinaryMaterialCommandAdmission.project(pending + [.applySettings(physics)],
                    from: world.ordinaryMaterialCommandState)
            }
            let remap = try NC7StableCheckpoint.prepareOwnedSettings(settings, frame: frame, pending: pending)
            let slotIdentityChanged = R141OwnedSession.overlayReferences(prior) !=
                R141OwnedSession.overlayReferences(settings)
            // These edits require an actual World mutation or a new numerical
            // checkpoint. Keep their failure fence; never clear a geometry error.
            if let failure, !remap.isEmpty || slotIdentityChanged { throw IPCError(failure) }
            guard !remap.isEmpty else {
                if slotIdentityChanged { try saveCheckpointOnQueue() }
                try NC7StableCheckpoint.saveOwnedSettings(settings, frame: frame, pending: pending)
                return
            }
            // A crash after this point can recover old numeric offsets by their
            // saved UUIDs under either old or newly committed settings.
            try saveCheckpointOnQueue()
            let commands = remap.keys.sorted().map { WorldCommand.setDecor(id: $0, decor: remap[$0]!) }
            try preflightOwnedRuntimeCommands(commands)
            let applied: OwnedWorldFrame
            do {
                applied = try world.stepOwned(realElapsed: 0, obstacles: obstacles,
                    commands: commands, substepsPerFrame: physicsSubstepsPerFrame)
            } catch {
                fail(error) // No new settings committed; recoverable UUID-bound checkpoint remains.
                throw error
            }
            do {
                try NC7StableCheckpoint.saveOwnedSettings(settings, frame: frame,
                    pending: pending, appliedFrame: applied)
            } catch {
                // Settings rejection is not success. Restore live numeric offsets;
                // the checkpoint already retains the old UUID-bound state. A lease
                // integrity failure remains fail-closed in the existing registry.
                let rollback = frame.metadata.balloons.filter { remap[$0.id] != nil }
                    .map { WorldCommand.setDecor(id: $0.id, decor: $0.decor) }
                do {
                    let restored = try world.stepOwned(realElapsed: 0, obstacles: obstacles,
                        commands: rollback, substepsPerFrame: physicsSubstepsPerFrame)
                    publish(restored)
                } catch { fail(error) }
                throw error
            }
            publish(applied)
        }
    }
    @MainActor
    func exerciseOwnedOverlayEdit(store: SettingsStore) throws -> [String: IPCValue] {
        guard Self.hasIsolatedCheckpoint,
              ProcessInfo.processInfo.environment["BALLOON_R141_OWNED_OVERLAY_FIXTURE"] == "1",
              let body = current()?.metadata.balloons.first(where: { $0.shape.rawValue.hasPrefix("custom:") }),
              body.decor.slots.isEmpty else { throw IPCError("Isolated undecorated custom body required") }
        let imageID = UUID()
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4////fwAJ+wP9KobjigAAAABJRU5ErkJggg==")!
        let hash = try NC7StableCheckpoint.savePattern(id: imageID, png: png)
        let slots = (0..<3).map { OverlaySlot(name: "owned-fixture-\($0)", imageID: imageID) }
        try store.updateAdmitted { settings in
            settings.patternImages.append(PatternImage(id: imageID, name: "owned-fixture", pixelWidth: 1,
                pixelHeight: 1, sha256: hash, isMonochrome: true, hasAlpha: true))
            var config = ShapeOverlayConfig(enabled: true); config.slots = slots
            settings.shapeOverlays[body.shape.rawValue] = config
        }
        let original = BalloonDecor(slots: [0,2], tints: [1,2], seed: 77)
        try queue.sync {
            guard pending.isEmpty else { throw IPCError("Fixture waits for actual pending commands") }
            let frame = try world.stepOwned(realElapsed: 0, obstacles: obstacles,
                commands: [.setDecor(id: body.id, decor: original)], substepsPerFrame: physicsSubstepsPerFrame)
            publish(frame); try saveCheckpointOnQueue()
        }
        try store.updateAdmitted { settings in
            var config = settings.shapeOverlays[body.shape.rawValue]!
            OverlaySlotEditor.moveToBack(&config, id: slots[2].id)
            settings.shapeOverlays[body.shape.rawValue] = config
        }
        guard current()?.metadata.balloons.first(where: { $0.id == body.id })?.decor ==
            BalloonDecor(slots: [1,0], tints: [1,2], seed: 77) else { throw IPCError("Live reorder identity mismatch") }
        let checkpoint = queue.sync { activeCheckpoint }
        let beforeDeleteCheckpoint = try Data(contentsOf: checkpoint)
        try store.updateAdmitted { settings in
            var config = settings.shapeOverlays[body.shape.rawValue]!
            OverlaySlotEditor.removeSlot(&config, id: slots[0].id)
            settings.shapeOverlays[body.shape.rawValue] = config
        }
        let expected = BalloonDecor(slots: [0], tints: [2], seed: 77)
        guard current()?.metadata.balloons.first(where: { $0.id == body.id })?.decor == expected else {
            throw IPCError("Live deletion identity mismatch")
        }
        // Restore the checkpoint saved BEFORE the last settings commit. Its old
        // numeric offsets must resolve by UUID, not silently select another image.
        let afterDeleteCheckpoint = try Data(contentsOf: checkpoint)
        try afterDeleteCheckpoint.write(to: Self.output.appendingPathComponent("overlay-post-delete-checkpoint.json"), options: .atomic)
        try beforeDeleteCheckpoint.write(to: checkpoint, options: .atomic)
        try queue.sync { try restoreCheckpoint() }
        guard current()?.metadata.balloons.first(where: { $0.id == body.id })?.decor == expected,
              try NC7StableCheckpoint.readSettings() == store.settings else { throw IPCError("Durable UUID remap mismatch") }
        return ["status": .string("PASS_owned_overlay_reorder_delete_restore"),
                "bodyID": .number(Double(body.id)), "shape": .string(body.shape.rawValue),
                "liveReorder": .bool(true), "liveDelete": .bool(true),
                "oldCheckpointNewSettingsRestore": .bool(true), "tintSeedPreserved": .bool(true)]
    }
    func submitSettings(_ preferences: AppSettings, replacing previousPreferences: AppSettings?) throws {
        try queue.sync {
            guard failure == nil else { throw IPCError(failure!) }
            let submitted = submittedSettings()
            let settings = R141OwnedSession.applyingPreferenceEdits(preferences, replacing: previousPreferences, to: submitted)
            guard settings != submitted else { return }
            try appendProductSettingsOnQueue(settings)
            if settings.effectiveTimeScale == 0, !paused { requestPausedOnQueue(true) }
        }
    }

    private func appendProductSettingsOnQueue(_ settings: PhysicsSettings) throws {
        let command = WorldCommand.applySettings(settings)
        try preflightOwnedRuntimeCommands([command], allowsWorldGasCatalog: R141OwnedSession.admitsWorldGasCatalog)
        _ = try OrdinaryMaterialCommandAdmission.project(pending + [command], from: world.ordinaryMaterialCommandState)
        pending.append(command)
    }
    /// User appearance changes redraw the accepted frame without a World step,
    /// pause change or reinstallation of visible input monitors.
    func refreshPresentation(rebuildDesktop: Bool = false) throws {
        precondition(Thread.isMainThread)
        let rebuiltDesktop = rebuildDesktop && layers.nativeDesktopRequested
        if rebuiltDesktop { layers.nativeShowDesktop(displays: displays) }
        layers.invalidateFrameCache()
        lastRenderedTick = -1
        if rebuiltDesktop && powerLevel == .frozen {
            guard layers.nativeDesktopVisible else { return }
            // A pending wet completion may have published since the last desktop draw.
            try renderLatest(requireOffscreen: false, allowSuspendedInitialFrame: true,
                             retainedDesktopPublication: lastDesktopPublication)
        } else {
            try renderLatest(requireOffscreen: !layers.nativeDesktopVisible)
        }
    }
    /// Revealing an existing frozen desktop does not restart rendering. If the
    /// user opened another World while it was hidden, present that World once.
    func refreshRevealedFrozenWorld() {
        guard let frame = currentForRender(), frame.7 != lastDesktopPublication?.7 else { return }
        do {
            try renderLatest(requireOffscreen: false, allowSuspendedInitialFrame: true,
                             retainedDesktopPublication: frame)
        } catch { log(["event": "renderer-error", "error": String(describing: error)]) }
    }

    /// System reasons suspend scheduling independently of the user's pause.
    /// Clearing one reason never changes that durable user choice.
    func setSystemSuspended(_ value: Bool) {
        precondition(Thread.isMainThread)
        if value { layers.invalidateFuturePressure() }
        queue.sync { setSystemSuspendedOnQueue(value) }
        presentationSuspended = value
    }
    func applyCadence(physicsHz: Int, maxRenderFPS: Int) {
        applyPower(level: powerLevel, physicsHz: physicsHz, maxRenderFPS: maxRenderFPS,
                   reducedPhysicsHz: physicsHz, reducedRenderFPS: maxRenderFPS)
    }
    /// Performance-alert slow-motion factor, kept across later cadence changes.
    private var slowDownFactor = 1

    /// The governor owns transient suspension, never the saved user pause. Lower
    /// cadence keeps the normal step dt (slow motion), rather than doing a larger
    /// catch-up step after every sleep or source exit.
    func applyPower(level: PowerLevel, physicsHz: Int, maxRenderFPS: Int,
                    reducedPhysicsHz: Int, reducedRenderFPS: Int, slowDown: Int? = nil) {
        precondition(Thread.isMainThread)
        let previous = powerLevel
        powerLevel = level
        if let slowDown { slowDownFactor = max(1, slowDown) }
        if level >= .frozen { layers.invalidateFuturePressure() }
        let cadence = R141OwnedPowerCadence(level: level, physicsHz: physicsHz,
            maxRenderFPS: maxRenderFPS, reducedPhysicsHz: reducedPhysicsHz,
            reducedRenderFPS: reducedRenderFPS, slowDown: slowDownFactor)
        let changes = queue.sync { () -> (physics: Bool, render: Bool) in
            if level >= .frozen { cancelProductConnectionDragOnQueue() }
            // Frozen time is discarded; quiet is judged afresh after a thaw (§7).
            if level < .frozen && previous >= .frozen { resetQuietMotionOnQueue() }
            setSystemSuspendedOnQueue(level >= .frozen)
            let changes = (physics: scheduledPhysicsInterval != cadence.scheduledPhysicsInterval,
                           render: renderFrameInterval != cadence.renderInterval)
            physicsFrameInterval = cadence.physicsStepInterval
            scheduledPhysicsInterval = cadence.scheduledPhysicsInterval
            renderFrameInterval = cadence.renderInterval
            renderOnPublication = cadence.renderOnPublication
            return changes
        }
        presentationSuspended = level >= .frozen
        reschedulePowerTimers(physicsCadenceChanged: changes.physics, renderCadenceChanged: changes.render)
        if level < .frozenHidden && nativePowerReady && nativePresentationPending {
            finishNativeStartup()
        } else if level < .frozen && previous >= .frozen {
            layers.invalidateFrameCache(); lastRenderedTick = -1
            try? renderLatest(requireOffscreen: false)
        }
    }

    private func reschedulePhysicsTimerOnQueue(cadenceChanged: Bool = false) {
        guard schedulerStarted, !paused, !systemSuspended, !terminationPending else {
            timer?.cancel(); timer = nil
            return
        }
        // Do not postpone a pending tick just because power was reevaluated.
        guard cadenceChanged || timer == nil else { return }
        timer?.cancel()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + scheduledPhysicsInterval, repeating: scheduledPhysicsInterval)
        source.setEventHandler { [weak self] in self?.advance() }
        timer = source; source.resume()
    }

    private func reschedulePowerTimers(physicsCadenceChanged: Bool = true, renderCadenceChanged: Bool = true) {
        precondition(Thread.isMainThread)
        let activeCappedRendering = queue.sync {
            reschedulePhysicsTimerOnQueue(cadenceChanged: physicsCadenceChanged)
            return schedulerStarted && !paused && !terminationPending && !renderOnPublication
        }
        let needsRenderTimer = activeCappedRendering && !presentationSuspended
        if renderCadenceChanged || !needsRenderTimer {
            renderTimer?.invalidate(); renderTimer = nil
        }
        if needsRenderTimer && renderTimer == nil {
            renderTimer = Timer.scheduledTimer(withTimeInterval: renderFrameInterval, repeats: true) { [weak self] _ in
                do { try self?.renderLatest(requireOffscreen: false) }
                catch { self?.log(["event": "renderer-error", "error": String(describing: error)]) }
            }
        }
    }
    func beginDisplayMappingChange() {
        precondition(Thread.isMainThread)
        queue.sync {
            guard obstacleReplayIdentity == nil else { return }
            // Tracker can publish while the main thread updates its mapping.
            // Keep accepting lifecycle events, but wait to advance geometry.
            displayMappingInProgress = true
        }
    }

    func refreshDisplayMapping() throws {
        precondition(Thread.isMainThread)
        let regions = displays.regions
        let backing = displays.selectedScreens.map { Double($0.backingScaleFactor) }.max() ?? 1
        let pixelSize = 1 / (displays.pointsPerMeter * backing)
        try queue.sync {
            defer { displayMappingInProgress = false }
            guard obstacleReplayIdentity == nil else { throw IPCError("Recorded obstacle replay has a fixed display mapping") }
            minimumTrackerSnapshotTime = ProcessInfo.processInfo.systemUptime
            waitingForTrackerSnapshot = true
            windowInterpolator.reset()
            obstacles.displays = regions
            world.numericalContactMetersPerPixel = pixelSize
        }
        // Close capture before callers rebuild surfaces or refresh presentation.
        // Do not wait for a queued main refresh, even while presentation is suspended.
        layers.pointerMappingReady = false
        if layers.nativeDesktopRequested {
            // A paused World need not publish again before the new mapping accepts input.
            layers.router?.pointsToMeters = 1 / displays.pointsPerMeter
        }
        layers.updatePointerWindows(.unavailable(at: ProcessInfo.processInfo.systemUptime))
        layers.r141UpdatePointerCapture()
        // The following fresh tracker snapshot replaces window coordinates and
        // starts with reset velocity history. Do not reinterpret old window deltas.
        if let fixed = fixedScreenViewport,
           let info = displays.displays.first(where: { $0.id == fixed.displayID }),
           let screen = displays.selectedScreens.first(where: { Int(displays.displayID(of: $0)) == info.id }),
           let viewport = R141FixedScreenViewport(displayID: info.id, screenFrame: screen.frame,
                worldRect: info.region.frame, backingScale: Double(screen.backingScaleFactor)) {
            fixedScreenViewport = viewport
            camera = (viewport.origin, viewport.size)
            if layers.r141PreviewDiagnostics()["visible"] as? Bool == true {
                texture = try captureTexture(width: viewport.pixelWidth, height: viewport.pixelHeight)
                try layers.r141ShowPreview(origin: viewport.origin, size: viewport.size,
                    screen: screen, frame: viewport.screenFrame, displayID: viewport.displayID)
            }
        } else if fixedScreenViewport != nil {
            layers.r141HidePreview(); onProductUI?(false)
        }
    }
    func beginTermination() { layers.invalidateFuturePressure(); queue.sync { cancelProductConnectionDragOnQueue(); terminationPending = true; syncProductConnectionStateOnQueue() } }
    func cancelTermination() {
        queue.sync {
            terminationPending = false
            syncProductConnectionStateOnQueue()
            if renderOnPublication { requestPublishedRender() }
        }
    }
    /// A terminal simulation failure must not trap the user inside a modal Quit loop.
    /// Never serialize the failed World over the last checkpoint. Storage failures
    /// on the healthy save/drain path still propagate and remain cancelable.
    func saveForTermination() throws -> String? {
        try queue.sync {
            if let failure {
                let warning = "Simulation failed (\(failure)); existing checkpoint left untouched at \(activeCheckpoint.path). Current failed state and uncommitted input were not saved."
                log(["event": "quit-with-unsaved-failed-state", "error": failure,
                     "checkpoint": activeCheckpoint.path, "checkpointOverwritten": false])
                return warning
            }
            if canWriteCheckpoint { try saveCheckpointOnQueue() }
            return nil
        }
    }
    func saveCheckpoint() throws { try queue.sync { try saveCheckpointOnQueue() } }
    func worldFileCaptureGeneration() -> UUID { queue.sync { publicationGeneration } }

    func captureWorldFile(generation: UUID) throws -> Data {
        try queue.sync {
            guard generation == publicationGeneration else { throw IPCError(L("当前世界已切换，请重新执行另存。")) }
            guard !terminationPending else { throw IPCError("World is stopping") }
            return try encodeCheckpointOnQueue().data
        }
    }

    func openWorldFile(_ data: Data, recovering catalog: CustomShapeStartupAssetCollection.Loaded? = nil,
                       persistRecovery: () throws -> Void = {}) throws {
        try queue.sync {
            guard initialized, !terminationPending, current() != nil else {
                throw IPCError("No active accepted World to replace")
            }
            let recovery: WorldCatalogRecovery?
            if let catalog {
                let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
                var digests = ordinaryResourceIdentity
                var references = customAssetReferences
                for asset in catalog.assets {
                    guard digests[asset.shape] == nil, references[asset.shape] == nil,
                          let reference = catalog.references[asset.shape] else {
                        throw CustomShapeWorldRestoreError.changedAssetContent(asset.shape)
                    }
                    digests[asset.shape] = R141OwnedSession.digest(try encoder.encode(asset))
                    references[asset.shape] = reference
                }
                recovery = WorldCatalogRecovery(assets: ordinaryAssets + catalog.assets,
                    digests: digests, references: references)
            } else { recovery = nil }
            try restoreCheckpoint(external: data, recovery: recovery, persistRecovery: persistRecovery)
            openedWorldRecovery = data
            // A user-chosen save can recover a stopped simulation without
            // retrying the failed World. Keep the failure latched if opening fails.
            if failure != nil {
                failure = nil
                syncProductConnectionStateOnQueue()
            }
        }
    }

    private func encodeCheckpointOnQueue() throws -> (data: Data, session: R141OwnedSession) {
        drainWetPublicationsOnQueue()
        guard canWriteCheckpoint else {
            throw IPCError("Mixed fixtures require an absolute independent BALLOON_R141_CHECKPOINT_PATH to save; the default checkpoint is protected")
        }
        guard failure == nil, let frame = current() else { throw IPCError("No accepted owned state to save") }
        drainInputMailboxOnQueue()
        var saved = R141OwnedSession(version: 3, resources: resourceIdentity, settings: submittedSettings(),
            steps: [], worldState: try world.captureOwnedCheckpoint(), pending: pending,
            frameDigest: try R141OwnedSession.frameDigest(frame), tick: frame.metadata.tick,
            simTime: frame.metadata.simTime, paused: paused, ordinaryResources: ordinaryResourceIdentity)
        saved.customAssetReferences = try CustomShapeWorldReferences.capture(
            shapeIDs: Array(ordinaryResourceIdentity.keys), loaded: customAssetReferences)
        saved.overlaySlotReferences = R141OwnedSession.overlayReferences(try NC7StableCheckpoint.readSettings())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try encoder.encode(saved), saved)
    }

    /// Last bytes written to which checkpoint, so autosave can skip an unchanged world.
    private var lastWrittenCheckpoint: (url: URL, digest: String)?
    private func autosaveOnQueue() {
        guard initialized, !terminationPending, failure == nil, canWriteCheckpoint else { return }
        do { try saveCheckpointOnQueue(skippingUnchanged: true) }
        catch { log(["event": "autosave-error", "error": String(describing: error)]) }
    }
    private func saveCheckpointOnQueue(skippingUnchanged: Bool = false) throws {
        let (data, saved) = try encodeCheckpointOnQueue()
        let digest = R141OwnedSession.digest(data)
        if skippingUnchanged, let last = lastWrittenCheckpoint, last.url == activeCheckpoint, last.digest == digest,
           FileManager.default.fileExists(atPath: activeCheckpoint.path) { return }
        try FileManager.default.createDirectory(at: activeCheckpoint.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: activeCheckpoint, options: .atomic)
        lastWrittenCheckpoint = (activeCheckpoint, digest)
        checkpointBytes = data.count
        openedWorldRecovery = nil
        log(["event": "saved", "checkpoint": activeCheckpoint.path, "bytes": data.count, "steps": 0, "format": "direct-mixed-v3", "tick": saved.tick, "frameDigest": saved.frameDigest])
        if let journal=consumedInputJournal {journal.flush(reason:"product-save");log(["event":"consumed-input-journal","status":journal.status])}
    }
    private struct WorldCatalogRecovery {
        let assets: [BalloonMeshAsset]
        let digests: [String: String]
        let references: [String: CustomShapeWorldAssetReference]
    }

    private func restoreCheckpoint(at url: URL? = nil, reconcileCurrentSettings: Bool = false,
                                   external externalData: Data? = nil,
                                   currentSettings: PhysicsSettings? = nil,
                                   recovery: WorldCatalogRecovery? = nil,
                                   recoveringFailedWorld: Bool = false,
                                   persistRecovery: () throws -> Void = {}) throws {
        drainWetPublicationsOnQueue()
        if externalData == nil { publicationGeneration = UUID() }
        let start = ProcessInfo.processInfo.systemUptime
        let checkpoint = url ?? activeCheckpoint
        let data = try externalData ?? Data(contentsOf: checkpoint)
        let saved = try JSONDecoder().decode(R141OwnedSession.self, from: data)
        if LiquidReleaseBootstrap.capturesConsumedInput, saved.version != 3 || saved.worldState == nil {
            throw IPCError("Development input capture requires a version 3 World checkpoint")
        }
        let expectedSettings = try currentSettings ?? (externalData == nil ? initialSettings
            : NC7AppliedSettings(settings: NC7StableCheckpoint.readSettings()).physics)
        let reconcileSettings = reconcileCurrentSettings || externalData != nil
        guard saved.matchesConfiguration(resources: resourceIdentity, settings: expectedSettings,
                                         reconcileCurrentSettings: reconcileSettings) else {
            throw IPCError("Owned session configuration mismatch; saved file retained")
        }
        let restoreAssets = recovery?.assets ?? ordinaryAssets
        let restoreDigests = recovery?.digests ?? ordinaryResourceIdentity
        let meshShapes = try saved.admittedMeshShapes(ordinary: restoreDigests,
            custom: recovery?.references ?? customAssetReferences)
        if externalData != nil {
            // Mesh registration comes from the current verified catalog, never the file.
            func usesEmbeddedMesh(_ commands: [WorldCommand]) -> Bool {
                commands.contains { if case .registerMesh = $0 { return true }; return false }
            }
            guard (1..<Int.max).contains(saved.tick), saved.simTime.isFinite, saved.simTime >= 0,
                  !usesEmbeddedMesh(saved.pending),
                  saved.steps.allSatisfy({ $0.elapsed.isFinite && $0.elapsed >= 0 && !usesEmbeddedMesh($0.commands) }) else {
                throw IPCError("Invalid commands in world file")
            }
        }
        let replacement = try Self.makeRuntimeWorld(settings: saved.settings, rng: RandomSource(seed: 917))
        replacement.numericalContactMetersPerPixel=world.numericalContactMetersPerPixel
        if let journal=consumedInputJournal {
            if saved.version==3,let state=saved.worldState {
                try journal.bindFreshRestore(to:replacement,state:state,settings:saved.settings,
                    ordinaryResources:restoreDigests,
                    donutResources:resourceIdentity.filter{$0.key != "settings.json"},obstacles:obstacles,
                    metersPerPixel:replacement.numericalContactMetersPerPixel,frameDigest:saved.frameDigest)
            } else {
                try journal.bindUnreplayable(to:replacement,reason:"legacy-restore-v"+String(saved.version))
            }
        }
        let remapDecor: ((BalloonShape, BalloonDecor) throws -> BalloonDecor)?
        if let references = saved.overlaySlotReferences {
            let settings = try NC7StableCheckpoint.readSettings()
            remapDecor = { shape, decor in
                try R141OwnedSession.remapDecor(decor, shape: shape.rawValue, references: references, settings: settings)
            }
        } else {
            remapDecor = nil
        }
        var userPaused = saved.paused ?? true
        for command in saved.pending {
            switch command { case .pause: userPaused = true; case .resume: userPaused = false; default: break }
        }
        // Keep a selection deferred by display reconfiguration without stepping the restored World.
        let pausedSelection = (saved.version == 3 && userPaused)
            ? Self.latestSelection(in: saved.pending).map { Set($0) } : nil
        var final: OwnedWorldFrame?
        if saved.version==3, let state=saved.worldState {
            let fileBinding = externalData.map { _ in
                PhysicsWorld.OwnedCheckpointFileBinding(settings: saved.settings,
                    pending: saved.pending, shapes: meshShapes,
                    tick: saved.tick, simTime: saved.simTime)
            }
            // Remap while installing the saved state. Stepping just to repaint
            // saved bodies also processes queued births, before the user resumes.
            final=try replacement.restoreOwnedCheckpoint(state,obstacles:obstacles,assets:restoreAssets,
                fileBinding: fileBinding, remapDecor: remapDecor, pausedSelection: pausedSelection)
        } else if saved.version == 2, let state = saved.worldState {
            // v2 saves hold one Donut of the retired dedicated recipe: build a
            // general Donut, then Core installs its saved pose and gas.
            let commands = restoreAssets.map { WorldCommand.registerMesh($0) }
                + [.addBalloon(shape: .donut, color: .ice, decor: .none, count: 1)]
            _ = try replacement.stepOwned(realElapsed: 0, obstacles: obstacles, commands: commands)
            replacement.setMaterialTailRowCandidateEnabled(true)
            final = try replacement.restoreOwnedCheckpoint(state, obstacles: obstacles)
        } else if saved.version == 1 {
            // Existing saved input journal is migrated once, never extended.
            for (index, step) in saved.steps.enumerated() {
                let registrations = index == 0 ? restoreAssets.map { WorldCommand.registerMesh($0) } : []
                final = try replacement.stepOwned(realElapsed: step.elapsed, obstacles: obstacles,
                    commands: registrations + step.commands)
                if index == 0 { replacement.setMaterialTailRowCandidateEnabled(true) }
            }
        }
        if externalData != nil {
            guard let frame = final, frame.metadata.tick == saved.tick, frame.metadata.simTime == saved.simTime else {
                throw IPCError("World file and restored frame do not match")
            }
        }
        if saved.version != 3, let remapDecor, let restored = final {
            let commands = try restored.metadata.balloons.compactMap { body -> WorldCommand? in
                let decor = try remapDecor(body.shape, body.decor)
                return decor == body.decor ? nil : .setDecor(id: body.id, decor: decor)
            }
            if !commands.isEmpty {
                final = try replacement.stepOwned(realElapsed: 0, obstacles: obstacles,
                    commands: commands, substepsPerFrame: physicsSubstepsPerFrame)
            }
        }
        guard let frame = final else { throw IPCError("Owned checkpoint has no state; saved file retained") }
        // Pointer lifetimes belong to the old process. Preserve discrete work
        // other than a selection already installed in the paused frame.
        var restoredCommands = saved.version == 3 ? saved.pending.filter { !Self.isPointerHoldCommand($0) } : saved.pending
        if saved.version == 3, let remapDecor {
            restoredCommands = try R141OwnedSession.remapPendingDecor(restoredCommands, frame: frame, using: remapDecor)
        }
        if pausedSelection != nil {
            restoredCommands.removeAll { if case .selectionChanged = $0 { return true }; return false }
        }
        if reconcileSettings {
            // Reopen the archived World first, then apply the current settings in
            // queue order. An explicit file open does not replace user preferences.
            restoredCommands = try saved.reconcilingSettings(expectedSettings, after: restoredCommands, in: replacement)
        }
        let restoredDigest = try R141OwnedSession.frameDigest(frame)
        let exactStateMatch = restoredDigest == saved.frameDigest
        consumedInputJournal?.confirmRestoreDigest(restoredDigest)
        if LiquidReleaseBootstrap.capturesConsumedInput, !exactStateMatch {
            throw IPCError("Development input capture restore digest differs")
        }
        if saved.version == 1 && !exactStateMatch {
            throw IPCError("Owned legacy replay state differs; saved file retained")
        }
        // A direct checkpoint validates real boundary/gas state on installation.
        // Its freshly generated interior mesh need not reproduce a historical
        // adaptive grid's indices; retain that observation without a false gate.
        if let recovery {
            // Commit selection only after a complete replacement has been admitted.
            try persistRecovery()
            ordinaryAssets = recovery.assets
            ordinaryResourceIdentity = recovery.digests
            customAssetReferences = recovery.references
        }
        if externalData != nil { publicationGeneration = UUID() }
        revokePressureOnQueue()
        cancelProductConnectionDragOnQueue(); ropeInteractionScope = NSObject(); syncProductConnectionStateOnQueue()
        discardQueuedPointerMovesOnQueue()
        world = replacement
        installRestoredRetirements(for: replacement)
        if externalData == nil {
            activeCheckpoint = checkpoint
            checkpointBytes = data.count
        }
        windowInterpolator.reset()
        refusalRecoveries = 0; lastRefusalRecovery = nil; droppedHoldID = nil   // Workflow 5: the replacement world carries fresh Core recovery state
        admittedWaterHold = nil
        pending = restoredCommands
        deferredStartupBirths = nil
        setPausedOnQueue(userPaused)
        if recoveringFailedWorld {
            retireAdmittedPointerHoldOnQueue()
            // Clear App input from the abandoned World before scheduling its replacement's first draw.
            DispatchQueue.main.async { [weak self] in self?.onRecoveredFailedWorld?() }
        }
        publish(frame)
        if externalData != nil {
            log(["event": "world-file-opened", "bytes": data.count, "version": saved.version, "tick": saved.tick])
            return
        }
        restoreReceipt = ["event": "restored", "checkpoint": checkpoint.path, "bytes": data.count,
            "steps": saved.version == 1 ? saved.steps.count : 0, "format": saved.version == 1 ? "legacy-inputs-v1" : (saved.version == 2 ? "direct-owned-v2" : "direct-mixed-v3"), "tick": saved.tick, "frameDigest": restoredDigest,
            "restoreMS": (ProcessInfo.processInfo.systemUptime - start) * 1000, "exactStateMatch": exactStateMatch]
        log(restoreReceipt!)
        if let receipt = restoreReceipt {
            do {
                try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
                    .write(to: Self.output.appendingPathComponent("restore-receipt.json"))
            } catch {
                // A diagnostic write cannot turn an installed World into a restore refusal.
                log(["event": "restore-receipt-write-error", "error": String(describing: error)])
            }
        }
    }
    private func publish(_ frame: OwnedWorldFrame, pipeline: PipelineWorldStamp? = nil) {
        // Zero-step edits, initialization and restoration are explicit fences.
        // The advancing product path will enqueue closed pure work instead.
        drainWetPublicationsOnQueue()
        var wetSurfaces: [BalloonID: [LiquidSurfaceSnapshot]] = [:]
        var wetSeals: [BalloonID: [Int]] = [:]
        var observation: WetCaptureObservation?
        do {
            let wet = try world.sharedWetAcceptedFrame()
            let accepted = try SharedWetFrameConsumer.consume(wet, with: frame)
            observation = wet
            wetSurfaces = Dictionary(uniqueKeysWithValues: accepted.bodies.map { ($0.balloonID,$0.surfaces) })
            wetSeals = Dictionary(uniqueKeysWithValues: accepted.bodies.map { ($0.balloonID,$0.sealVertexIndices) })
            sharedWetPresentationError = nil
        } catch {
            // Do not silently publish an old plane against a new physical frame.
            let message = String(describing:error)
            if sharedWetPresentationError != message {
                log(["event":"shared-wet-presentation-unavailable","error":message,"tick":frame.metadata.tick])
            }
            sharedWetPresentationError = message
            // Only this presentation is unavailable. Keep the valid physical
            // frame and unrelated interactions progressing; never retain old water.
            wetSurfaces.removeAll();wetSeals.removeAll()
        }
        let pressure = capturePressurePublication()
        retainAcceptedFrame(frame)
        applyReadyPublication(frame, pipeline: pipeline, pressure: pressure.0, pressureEpoch: pressure.1,
            wetSurfaces: wetSurfaces, wetSeals: wetSeals, observation: observation)
    }
    /// Normal publication retains typed observations. Only an explicit capture needs JSON-ready rows.
    private static func wetCaptureRows(_ observation: WetCaptureObservation?) -> [[String: Any]] {
        guard let wet = observation else { return [] }
        return wet.bodies.map { body in
            ["tick":wet.tick,"bodyID":body.balloonID,"absoluteLevelM":body.absoluteLevelM,
             "up":[body.up.x,body.up.y],"waterVolumeM3":body.waterVolumeM3,
             "gasMoles":body.gasMoles,"cavityVolumeM3":body.cavityVolumeM3,
             "materialRegionIndices":body.materialRegionIndices,"sealVertexIndices":body.sealVertexIndices]
        }
    }

    private func capturePressurePublication() -> ([BalloonID: PressureVisualHeightRequest], UUID?) {
        var visual: [BalloonID: PressureVisualHeightRequest] = [:]
        var epoch: UUID?
        if let current=consumedPressure, let demand=latestPressureDemand,
           current.identity==demand.routerIdentity,
           pressureCancellationClock.isCurrent(demand.cancellationEpoch),
           let consumed=world.consumedPressureDepth(current.lease,target:current.target),
           let request=PressureVisualHeightRequest(
               center:SIMD2(Float(consumed.field.center.x),Float(consumed.field.center.y)),
               radius:Float(consumed.field.radius),signedDepth:Float(consumed.field.signedDepth),
               sampledAt:consumed.sampledAt,maximumAge:consumed.maximumAge,acceptedHeldState:true) {
            visual[current.target]=request;epoch=demand.cancellationEpoch
        }
        return (visual, epoch)
    }
    private var inputBalloonIDs: Set<BalloonID>?

    private func installRestoredRetirements(for world: PhysicsWorld) {
        // A saved retirement is already an accepted deletion. Keep the restored
        // numerical state, but do not bring its departing bodies back on screen.
        restoredRetirementIDs = world.retiringBalloonIDs
    }

    private func interactiveBalloonIDs(in frame: OwnedWorldFrame) -> Set<BalloonID> {
        var ids = Set(frame.metadata.balloons.lazy.map(\.id)).subtracting(world.retiringBalloonIDs)
        // A paused frame can still show a queued deletion. It is no longer an input target.
        for case let .removeBalloon(id) in pending { ids.remove(id) }
        return ids
    }

    private func refreshInputBalloonIDs() {
        guard let frame = current() else { return }
        let interactive = interactiveBalloonIDs(in: frame)
        let selection = Self.latestSelection(in: pending)
        frameLock.lock()
        inputBalloonIDs = interactive
        publishedPendingSelection = selection
        frameLock.unlock()
    }

    private func retainAcceptedFrame(_ frame: OwnedWorldFrame) {
        let interactive = interactiveBalloonIDs(in: frame)
        let selection = Self.latestSelection(in: pending)
        frameLock.lock()
        let scaleChanged = latestAccepted?.metadata.effectiveTimeScale != frame.metadata.effectiveTimeScale
        latestAccepted = frame
        inputBalloonIDs = interactive
        publishedPendingSelection = selection
        frameLock.unlock()
        if scaleChanged {
            DispatchQueue.main.async { [weak self] in self?.onEffectiveTimeScaleChanged?() }
        }
        publishBalloonPowerTransitionOnQueue()
    }
    func noBalloonsForPower() -> Bool {
        precondition(Thread.isMainThread)
        // Let a visible desktop clear the final retiring image before stopping rendering.
        if layers.nativeDesktopVisible, lastDesktopPublication?.0.metadata.balloons.isEmpty != true { return false }
        return queue.sync { noBalloonsForPowerOnQueue() }
    }

    private func noBalloonsForPowerOnQueue() -> Bool {
        guard current()?.metadata.balloons.isEmpty == true else { return false }
        return deferredStartupBirths == nil && !world.hasPendingBirths &&
            !pending.contains(where: PowerGovernor.isSpawnCommand)
    }

    private func publishBalloonPowerTransitionOnQueue() {
        let empty = noBalloonsForPowerOnQueue()
        guard empty != reportedNoBalloonsForPower else { return }
        reportedNoBalloonsForPower = empty
        DispatchQueue.main.async { [weak self] in self?.onBalloonPowerTransition?() }
    }

    // MARK: Quiet-motion power saving (R22; power-saving-design §3)
    // The queue judges each accepted frame with the existing QuietMotionDetector criteria;
    // main reads the result for PowerGovernor.State.allQuiet. Input wakes through
    // QuietWakeLatch, so a new command is never judged against a quiet result computed
    // before it arrived and the level returns to full before the next idle tick.
    private var quietDetector = QuietMotionDetector()   // queue
    private var quietPreviousWindows: [WindowObstacle]?   // queue
    private var quietGestureActive = false                // queue
    private var quietReported = false                     // queue
    private let quietLock = NSLock()
    private var quietWakeLatch = QuietWakeLatch()         // quietLock
    private var quietConclusion = false                   // quietLock
    private var quietObservationEnabled = false           // quietLock
    private var quietPersistenceSeconds = 2.0             // quietLock
    /// Main-thread notification that the quiet conclusion flipped.
    var onQuietMotionChanged: (() -> Void)?

    /// Main thread: global idle switch AND the quiet sub-switch, and the persistence setting.
    func configureQuietMotion(enabled: Bool, persistenceSeconds: Double) {
        quietLock.lock()
        quietObservationEnabled = enabled
        quietPersistenceSeconds = persistenceSeconds
        if !enabled { quietConclusion = false }
        quietLock.unlock()
    }

    /// `PowerGovernor.State.allQuiet`: false while an input wake is not yet consumed.
    func quietForPower() -> Bool {
        quietLock.lock(); defer { quietLock.unlock() }
        return quietObservationEnabled && quietWakeLatch.effectiveQuiet(physicsThreadQuiet: quietConclusion)
    }

    /// Any pointer press or command leaves quiet at once. Returns true when the current
    /// level may rest on quiet, so the caller re-evaluates power now instead of after a tick.
    @discardableResult
    func wakeFromQuiet() -> Bool {
        quietLock.lock()
        let wasQuiet = quietObservationEnabled && quietWakeLatch.effectiveQuiet(physicsThreadQuiet: quietConclusion)
        quietConclusion = false
        quietWakeLatch.request()
        quietLock.unlock()
        return wasQuiet
    }

    private func resetQuietMotionOnQueue() {
        quietDetector.reset()
        quietPreviousWindows = nil
    }

    private func observeQuietMotionOnQueue(_ snapshot: WorldSnapshot, commands: [WorldCommand]) {
        quietLock.lock()
        let enabled = quietObservationEnabled
        let persistence = quietPersistenceSeconds
        let forcedWake = quietWakeLatch.consume()
        quietLock.unlock()
        for command in commands {
            if PowerGovernor.isInteractionBeginCommand(command) { quietGestureActive = true }
            if PowerGovernor.isInteractionEndCommand(command) { quietGestureActive = false }
        }
        let quiet: Bool
        if enabled {
            // §3 wake: any command consumed by this step, or an input that arrived since the last one.
            if forcedWake || !commands.isEmpty { quietDetector.wake() }
            // Raw tracker table, before interpolation: changed rectangles or tracked velocity.
            let windows = obstacles.windows
            let windowsChanged = quietPreviousWindows.map { $0 != windows } ?? true
                || WindowFrameInterpolator.anyWindowMoving(windows)
            quietPreviousWindows = windows
            let interactionActive = quietGestureActive || admittedPointerHold != nil
                || admittedWaterHold != nil || consumedPressure != nil
                || snapshot.balloons.contains { $0.isGrabbed }
            quietDetector.persistenceSeconds = persistence
            quiet = quietDetector.observe(balloons: snapshot.balloons, now: ProcessInfo.processInfo.systemUptime,
                                          windowsChanged: windowsChanged, interactionActive: interactionActive)
        } else {
            resetQuietMotionOnQueue()
            quiet = false
        }
        quietLock.lock(); quietConclusion = quiet; quietLock.unlock()
        // Edge-triggered: no per-tick main-thread work while the result is unchanged.
        guard quiet != quietReported else { return }
        quietReported = quiet
        DispatchQueue.main.async { [weak self] in self?.onQuietMotionChanged?() }
    }

    /// Balloon centroids and layers of the latest accepted frame, for the §2 fullscreen criterion.
    func balloonsForFullscreenPower() -> [FullscreenPauseEvaluator.BalloonOnScreen] {
        (current()?.metadata.balloons ?? []).map {
            FullscreenPauseEvaluator.BalloonOnScreen(centroid: Vector2(x: Double($0.centroid.x), y: Double($0.centroid.y)),
                                                     layer: $0.layer)
        }
    }
    private func applyReadyPublication(_ frame: OwnedWorldFrame, pipeline: PipelineWorldStamp?,
        pressure: [BalloonID: PressureVisualHeightRequest], pressureEpoch: UUID?,
        wetSurfaces: [BalloonID: [LiquidSurfaceSnapshot]], wetSeals: [BalloonID: [Int]],
        observation: WetCaptureObservation?) {
        frameLock.lock(); latest = frame; latestPipelineStamp = pipeline
        publishedGeneration = publicationGeneration
        renderConnectionScope = ropeInteractionScope
        publishedPressureDepth=pressure;publishedPressureDepthEpoch=pressureEpoch
        publishedSharedWetSurfaces=wetSurfaces;publishedSharedWetSeals=wetSeals
        publishedSharedWetObservation=observation
        publishedRestoredRetirementIDs = restoredRetirementIDs
        frameLock.unlock()
        // A paused selection, old-save restore, or connection update still
        // publishes one accepted frame without a periodic presentation timer.
        if (renderOnPublication || paused) && !terminationPending { requestPublishedRender() }
    }
    private static func prepareWetPublication(_ wet: SharedWetAcceptedFrame, frame: OwnedWorldFrame,
        expectedBodyIDs: [BalloonID]) throws -> PreparedWetPublication {
        let wetIDs = wet.bodies.map(\.balloonID)
        guard wet.tick == frame.metadata.tick, frame.metadata.balloons.map(\.id) == expectedBodyIDs,
              wetIDs == expectedBodyIDs.filter(Set(wetIDs).contains) else {
            throw IPCError("Captured wet request identity differs from its accepted frame")
        }
        let accepted = try SharedWetFrameConsumer.consume(wet, with: frame)
        return PreparedWetPublication(
            surfaces: Dictionary(uniqueKeysWithValues: accepted.bodies.map { ($0.balloonID,$0.surfaces) }),
            seals: Dictionary(uniqueKeysWithValues: accepted.bodies.map { ($0.balloonID,$0.sealVertexIndices) }),
            observation: wet)
    }
    /// The caller has already retained this accepted frame before preparing the request.
    private func enqueueAcceptedWetPublication(_ frame: OwnedWorldFrame, pipeline: PipelineWorldStamp?,
        expectedBodyIDs: [BalloonID], workerRequired: Bool = true,
        pureWork: @escaping @Sendable () throws -> SharedWetAcceptedFrame) {
        // Capacity is checked before accepting a real step, never by dropping
        // an accepted frame, an error, or its water preparation afterwards.
        precondition(wetPublications.count < wetPublicationLimit)
        let pressure = capturePressurePublication(), box = WetPublicationResult()
        wetPublications.append(PendingWetPublication(generation: publicationGeneration,
            frame: frame, pipeline: pipeline, pressure: pressure.0, pressureEpoch: pressure.1, result: box))
        wetRequestsCaptured += 1
        if pipeline != nil { wetObservedCaptured += 1 }
        wetPendingHighWater = max(wetPendingHighWater, wetPublications.count)
        let prepare: @Sendable () -> Result<PreparedWetPublication, Error> = {
            Result {
                try R141OwnedAppRuntime.prepareWetPublication(pureWork(), frame: frame, expectedBodyIDs: expectedBodyIDs)
            }
        }
        if !workerRequired {
            // An empty request uses the same completion order behind any in-flight wet work.
            box.install(prepare(), finished: CACurrentMediaTime())
            finishWetPublicationsOnQueue()
            return
        }
        let group = wetPublicationGroup, ownerQueue = queue
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            box.install(prepare(), finished: CACurrentMediaTime())
            group.leave()
            ownerQueue.async { [weak self] in self?.finishWetPublicationsOnQueue() }
        }
    }
    private func finishWetPublicationsOnQueue() {
        // Completion order is the captured frame order, even if pure workers
        // return in a different order. Each result/error is consumed once.
        while let first = wetPublications.first, let completed = first.result.take() {
            wetPublications.removeFirst(); wetRequestsFinished += 1
            if first.pipeline != nil { wetObservedFinished += 1 }
            var values = PreparedWetPublication.empty
            switch completed.0 {
            case .success(let value):
                values = value
                if first.generation == publicationGeneration { sharedWetPresentationError = nil }
            case .failure(let error):
                wetPublicationFailures += 1
                let message = String(describing: error)
                if first.generation == publicationGeneration { sharedWetPresentationError = message }
                log(["event":"shared-wet-presentation-unavailable", "error":message,
                    "tick":first.frame.metadata.tick, "asynchronous":true])
            }
            guard first.generation == publicationGeneration else {
                wetRetiredCompletions += 1
                continue
            }
            var stamp = first.pipeline
            stamp?.wetPrepared = completed.1
            stamp?.published = CACurrentMediaTime()
            applyReadyPublication(first.frame, pipeline: stamp, pressure: first.pressure,
                pressureEpoch: first.pressureEpoch, wetSurfaces: values.surfaces, wetSeals: values.seals, observation: values.observation)
        }
    }
    private func drainWetPublicationsOnQueue() {
        // Lifecycle boundaries only. Workers require neither this queue nor
        // main to complete; their boxes are visible before group.leave().
        wetPublicationGroup.wait()
        finishWetPublicationsOnQueue()
        precondition(wetPublications.isEmpty)
    }
    private func wetPublicationReportOnQueue() -> [String: Any] {
        ["captured":wetRequestsCaptured, "finished":wetRequestsFinished,
         "observedCaptured":wetObservedCaptured, "observedFinished":wetObservedFinished,
         "pending":wetPublications.count, "limit":wetPublicationLimit,
         "highWater":wetPendingHighWater, "capacityDeferrals":wetCapacityDeferrals,
         "failures":wetPublicationFailures, "retiredCompletions":wetRetiredCompletions,
         "publishedTick":currentForRender()?.0.metadata.tick as Any? ?? NSNull(),
         "acceptedTick":current()?.metadata.tick as Any? ?? NSNull()]
    }
    private func verifyWetSaveRestoreFenceOnQueue() throws -> [String: IPCValue] {
        guard LiquidReleaseBootstrap.isHeadless, paused, failure == nil,
              let frame = current(), nativeLoopObservationStarted == nil else {
            throw IPCError("Wet lifecycle fence requires a hidden paused accepted frame before observation")
        }
        drainWetPublicationsOnQueue()
        let steps = durations.count, tick = frame.metadata.tick
        let digest = try R141OwnedSession.frameDigest(frame)
        // Capture the real immutable request, while this owner callback keeps
        // its completion callback queued. Save must drain the result directly.
        let request = try world.captureSharedWetAcceptedFrame()
        guard request.tick == tick, request.bodyIDs == frame.metadata.balloons.map(\.id) else {
            throw IPCError("Wet lifecycle capture differs from accepted frame")
        }
        enqueueAcceptedWetPublication(frame, pipeline: nil, expectedBodyIDs: request.bodyIDs) { try request.evaluate() }
        let pendingBeforeSave = wetPublications.count
        guard pendingBeforeSave == 1 else { throw IPCError("Wet fence did not retain its pending result") }
        try saveCheckpointOnQueue()
        let pendingAfterSave = wetPublications.count, generation = publicationGeneration
        try restoreCheckpoint()
        guard let restored = current(), restored.metadata.tick == tick,
              durations.count == steps, wetPublications.isEmpty,
              try R141OwnedSession.frameDigest(restored) == digest,
              generation != publicationGeneration else {
            throw IPCError("Wet save/restore fence changed accepted state or retained old work")
        }
        return ["pendingBeforeSave":.number(Double(pendingBeforeSave)),
                "pendingAfterSave":.number(Double(pendingAfterSave)), "tick":.number(Double(tick)),
                "zeroAdvancingSteps":.bool(true), "exactStateMatch":.bool(true),
                "generationChanged":.bool(true)]
    }
    private func current() -> OwnedWorldFrame? { frameLock.lock(); defer { frameLock.unlock() }; return latestAccepted }
    /// Product targets follow accepted World state, independently of rendering.
    func currentCommandMetadata() -> WorldSnapshot? { current()?.metadata }

    func productSubmittedAutoInflate(_ id: BalloonID) -> Bool? {
        queue.sync { Self.submittedAutoInflate(id, current()?.metadata.balloons ?? [], pending) }
    }

    func productSubmittedBalloonSizeMultiplier(_ id: BalloonID) -> Double? {
        queue.sync { Self.submittedSizeMultiplier(id, current()?.metadata.balloons ?? [], pending) }
    }

    /// The picker follows edits already submitted for this balloon, including while paused.
    func productSubmittedBalloonColor(_ id: BalloonID) -> BalloonColor? {
        queue.sync {
            guard let color = current()?.metadata.balloons.first(where: { $0.id == id })?.color else { return nil }
            for command in pending.reversed() {
                if case let .setColor(target, submitted) = command, target == id { return submitted }
            }
            return color
        }
    }

    /// The print menu follows edits submitted for the target, even before its next accepted frame.
    func productSubmittedBalloonDecor(_ id: BalloonID) -> BalloonDecor? {
        queue.sync { Self.submittedDecor(id, current()?.metadata.balloons ?? [], pending) }
    }

    func productSubmittedRetreatDisabled(_ ids: [BalloonID]) -> Bool? {
        queue.sync {
            guard let balloons = current()?.metadata.balloons else { return nil }
            return Self.submittedRetreatDisabled(ids, balloons, pending)
        }
    }

    // Submitted values: the accepted balloon state with admitted, not yet stepped edits applied.
    fileprivate static func submittedAutoInflate(_ id: BalloonID, _ balloons: [BalloonSnapshot],
                                                 _ pending: [WorldCommand]) -> Bool? {
        guard let active = balloons.first(where: { $0.id == id })?.isAutoInflating else { return nil }
        for command in pending.reversed() {
            if case let .autoInflate(target, on) = command, target == id { return on }
        }
        return active
    }

    fileprivate static func submittedSizeMultiplier(_ id: BalloonID, _ balloons: [BalloonSnapshot],
                                                    _ pending: [WorldCommand]) -> Double? {
        guard let size = balloons.first(where: { $0.id == id })?.sizeMultiplier else { return nil }
        for case let .setSizeMultiplier(target, submitted) in pending.reversed() where target == id {
            return submitted
        }
        return size
    }

    fileprivate static func submittedDecor(_ id: BalloonID, _ balloons: [BalloonSnapshot],
                                           _ pending: [WorldCommand]) -> BalloonDecor? {
        guard let decor = balloons.first(where: { $0.id == id })?.decor else { return nil }
        for command in pending.reversed() {
            if case let .setDecor(target, submitted) = command, target == id { return submitted }
        }
        return decor
    }

    fileprivate static func submittedRetreatDisabled(_ ids: [BalloonID], _ balloons: [BalloonSnapshot],
                                                     _ pending: [WorldCommand]) -> Bool? {
        guard !ids.isEmpty else { return nil }
        let targets = Set(ids)
        var flags = Dictionary(uniqueKeysWithValues: balloons.lazy.filter { targets.contains($0.id) }
            .map { ($0.id, $0.retreatDisabled) })
        guard flags.count == targets.count else { return nil }
        for case let .setRetreatDisabled(id, disabled) in pending where flags[id] != nil {
            flags[id] = disabled
        }
        return flags.values.allSatisfy { $0 }
    }

    /// Accepted simulation pace at its scheduled cadence, not measured FPS.
    func productEffectiveTimeScale() -> Double? {
        queue.sync {
            guard let scale = current()?.metadata.effectiveTimeScale else { return nil }
            if paused || systemSuspended { return 0 }
            return scale * physicsFrameInterval / scheduledPhysicsInterval
        }
    }

    /// A desktop snapshot's numeric IDs are meaningful only in its own World.
    /// This compares scene identity, not tick; normal asynchronous input is unchanged.
    func isCurrentWorldPresented() -> Bool {
        if layers.nativeDesktopVisible {
            guard let displayed = lastDesktopPublication?.7 else { return false }
            frameLock.lock(); defer { frameLock.unlock() }
            return displayed == publishedGeneration
        }
        return true
    }

    /// The World whose numeric IDs the desktop shows, for binding input to it at submit
    /// (`submit(worldGeneration:)`). nil when no desktop World is presented.
    func presentedWorldGeneration() -> UUID? {
        layers.nativeDesktopVisible ? lastDesktopPublication?.7 : nil
    }

    /// Retiring bodies can still be drawn. Input uses drawn geometry for the
    /// bodies that are still interactive in the latest accepted World.
    func productInputSnapshot(_ displayed: WorldSnapshot?) -> WorldSnapshot? {
        guard var displayed else { return nil }
        frameLock.lock()
        let interactive = inputBalloonIDs
        let unadmitted = unadmittedInputLocked()
        frameLock.unlock()
        if let interactive {
            displayed.balloons.removeAll { !interactive.contains($0.id) }
        }
        if !unadmitted.removed.isEmpty {
            displayed.balloons.removeAll { unadmitted.removed.contains($0.id) }
        }
        return displayed
    }

    /// Selection and removals sent but not yet admitted by the World queue (frameLock held).
    private func unadmittedInputLocked() -> (selection: [BalloonID]?, removed: Set<BalloonID>) {
        var selection: [BalloonID]?
        var removed = Set<BalloonID>()
        for case let .commands(commands, _, _, _, _) in inputMailbox {
            for command in commands {
                switch command {
                case let .selectionChanged(ids): selection = ids
                case let .removeBalloon(id): removed.insert(id)
                default: break
                }
            }
        }
        return (selection, removed)
    }

    /// `productBalloonIDs()` without waiting for a World step: the accepted frame, admitted
    /// selection and removals, and input already sent ahead of this read.
    func productInputTargets(selectedOnly: Bool) -> [BalloonID] {
        frameLock.lock()
        let balloons = latestAccepted?.metadata.balloons
        let interactive = inputBalloonIDs
        let admittedSelection = publishedPendingSelection
        let unadmitted = unadmittedInputLocked()
        frameLock.unlock()
        guard let balloons else { return [] }
        let available = balloons.filter {
            (interactive?.contains($0.id) ?? true) && !unadmitted.removed.contains($0.id)
        }
        if !selectedOnly { return available.map(\.id) }
        let selection = (unadmitted.selection ?? admittedSelection).map(Set.init)
        return available.filter { selection?.contains($0.id) ?? $0.isSelected }.map(\.id)
    }

    /// Action targets follow input already admitted ahead of the next gesture or shortcut.
    func productBalloonIDs(selectedOnly: Bool = true, fallingBackTo lastSelectedID: BalloonID? = nil) -> [BalloonID] {
        let available = productInputTargets(selectedOnly: false)
        if !selectedOnly { return available }
        let selected = productInputTargets(selectedOnly: true)
        if !selected.isEmpty { return selected }
        if let lastSelectedID, available.contains(lastSelectedID) { return [lastSelectedID] }
        return []
    }
    private func fail(_ error: Error) {
        cancelProductConnectionDragOnQueue()
        revokePressureOnQueue()
        failure = String(describing: error); paused = true
        refreshInputBalloonIDs()
        syncProductConnectionStateOnQueue()
        world.emitRefusalDiagnostic()   // Workflow 5: the full refusal JSON is kept in memory while recovery is possible
        if let journal=consumedInputJournal {journal.flush(reason:"Runtime-failure");log(["event":"consumed-input-journal","status":journal.status])}
        ContactSolver.emitCapturedNumericalContactSystem()
        log(["event": "world-error", "error": failure!])
    }
    // BEGIN refusal recovery (Workflow 5)
    /// Calls the Core policy for the refused frame with the same inputs. Non-nil frame: the re-stepped accepted frame.
    /// Nil: not recoverable or out of options. With `event.rolledBack` the world is back at the last accepted state,
    /// unlatched, so the caller can drop the frame; otherwise it pauses through `fail()` as before.
    private func recoverRefusal(commands: [WorldCommand], obstacles: ObstacleSnapshot) -> (frame: OwnedWorldFrame?, event: PhysicsWorld.RefusalRecoveryEvent) {
        let result = world.recoverRefusedFrame(realElapsed: physicsFrameInterval, obstacles: obstacles,
                                               commands: commands, substepsPerFrame: physicsSubstepsPerFrame)
        let event = result.event
        if event.outcome == "not_recoverable" { return (nil, event) }
        var row = (try? JSONSerialization.jsonObject(with: Data(event.jsonLine.utf8))) as? [String: Any] ?? ["event": "r141-refusal-recovery"]
        row["pauseAvoided"] = result.frame != nil
        // A dropped frame is logged by `dropRefusedFrame` (first and occasionally), not every tick.
        if result.frame != nil || !event.rolledBack { FileHandle.standardError.write(Data((event.jsonLine + "\n").utf8)) }
        guard let frame = result.frame else { return (nil, event) }
        refusalRecoveries += 1
        lastRefusalRecovery = row
        // The forced retreat is a state change without a command: a numerical replay of the input journal cannot cover it.
        consumedInputJournal?.noteRefusalRecovery(frame: event.frame, tick: event.tick, bodyID: event.firstBodyID,
                                                  forced: event.forced.map { "\($0.id):\($0.layer.rawValue):\($0.how)" })
        if let dropped = event.droppedGrab { endHoldOnQueue(dropped) }
        return (frame, event)
    }
    /// About 3 s of consecutive dropped frames: the refusal persists, so pause through `fail()` as before.
    private var droppedRefusedFrameLimit: Int { max(1, Int((3 / physicsFrameInterval).rounded())) }
    /// A refused frame that was rolled back but not recovered: drop it instead of pausing every balloon until
    /// restart. Its hold ends, settings, pause/resume and removals go to the next tick (before newer input); an
    /// ended rope drag and a pressure grab admitted by the refused attempt are released now.
    private func dropRefusedFrame(_ commands: [WorldCommand], error: Error, event: PhysicsWorld.RefusalRecoveryEvent,
                                  pressureApplied: Bool) {
        droppedRefusedFrames += 1; droppedRefusedFramesTotal += 1
        pending.insert(contentsOf: commands.filter(\.survivesDroppedFrame), at: 0)
        // A dropped selection is no longer the input target.
        refreshInputBalloonIDs()
        if releaseRopeAfterStep { cancelProductConnectionDragOnQueue() }
        if pressureApplied { revokePressureOnQueue() }
        guard droppedRefusedFramesTotal == 1 || droppedRefusedFramesTotal % 600 == 0 else { return }
        world.emitRefusalDiagnostic()
        var row = (try? JSONSerialization.jsonObject(with: Data(event.jsonLine.utf8))) as? [String: Any] ?? [:]
        row["event"] = "refused-frame-dropped"; row["error"] = String(describing: error)
        row["consecutive"] = droppedRefusedFrames; row["total"] = droppedRefusedFramesTotal
        log(row)
    }
    /// Retire this balloon's old hold after a successful re-step. A rope drag
    /// has its own lease and may already belong to a different interaction.
    private func endHoldOnQueue(_ id: BalloonID) {
        if consumedPressure?.target == id { revokePressureOnQueue() }
        if admittedWaterHold?.id == id { admittedWaterHold = nil }
        let now = current()?.metadata.simTime ?? 0
        if var g = mixedGesture, g.releasedAt == nil, g.round == id {
            g.releasedAt = now; mixedGesture = g; mixedGesturePhase = "dropped-by-refusal-recovery"
        }
        if var g = tripleMixedGesture, g.releasedAt == nil, g.outerRound == id {
            g.releasedAt = now; tripleMixedGesture = g; mixedGesturePhase = "dropped-by-refusal-recovery"
        }
        droppedHoldID = id
        // A different target may already have a begin in the successful re-step.
        if admittedPointerHold?.target == id { retireAdmittedPointerHoldOnQueue() }
    }
    /// Removes the dropped ball's `inflateHoldBegin` until its gesture ends (in order, so `grabBegin` of a new gesture
    /// clears it before that gesture's own `inflateHoldBegin`). Moves of the dropped grab are no-ops in Core.
    private func withoutStaleHold(_ commands: [WorldCommand]) -> [WorldCommand] {
        guard droppedHoldID != nil else { return commands }
        return commands.filter { command in
            switch command {
            case .inflateHoldBegin(let other, _, _): return other != droppedHoldID
            case .grabBegin, .grabEnd, .inflateHoldEnd, .surfaceForceEnd: droppedHoldID = nil; return true
            default: return true
            }
        }
    }
    // END refusal recovery
    private func advance(pressureFixtureStep: Bool = false) {
        // Ordinary headless verification remains zero-step even for a saved
        // running scheduler. The explicit loop observer uses the product timer.
        if LiquidReleaseBootstrap.isHeadless && !nativeLoopObservationArmed && !pressureFixtureStep { return }
        guard !pressureFixtureActive || pressureFixtureStep else { return }
        let pipelineCallback = pipelineEnabled ? CACurrentMediaTime() : 0
        guard initialized, !paused, !systemSuspended, !terminationPending,
              !displayMappingInProgress, !waitingForTrackerSnapshot, failure == nil else { return }
        finishWetPublicationsOnQueue()
        guard wetPublications.count < wetPublicationLimit else {
            wetCapacityDeferrals += 1
            return // Keep commands and fixed dt; no accepted step is invented.
        }
        ContactSolver.clearCapturedNumericalContactSystem()
        // Input sent without waiting is admitted in send order before this step consumes it.
        drainInputMailboxOnQueue()
        // An admitted batch can pause; the step must not run past that.
        guard !paused, !systemSuspended, !terminationPending, failure == nil else { return }
        applyLatestRopeMoveOnQueue()
        var commands = pending; pending.removeAll(keepingCapacity: true)
        let pressureBegins = pendingPressureBegins; pendingPressureBegins.removeAll()
        var pressureApplied = false
        world.pressureGrabDidApply = { [weak self] index, target, lease in
            guard let self else { return }
            pressureApplied = true
            self.consumedPressure = nil;self.gestureDepthMapping=nil
            if let identity = pressureBegins[index], let lease {
                if self.depthMapping == nil,let tuning=self.depthTuning,
                   let body=self.world.body(of:target),
                   let resolved=tuning.resolve(positions:body.positions.map {SIMD2($0.x,$0.y)}) {
                    self.gestureDepthMapping=PressureDepthMapping(radiusMeters:resolved.radiusMeters,
                        depthMetersPerRelativeUnit:resolved.depthMetersPerRelativeUnit)
                }
                self.consumedPressure = (identity, target, lease)
                self.applyFuturePressureOnQueue()
            }
        }
        defer { world.pressureGrabDidApply = nil }
        if let gesture=mixedGesture,gesture.releasedAt == nil,let frame=current(),
           let d=frame.metadata.balloons.first(where:{$0.id == gesture.donut}) {
            let elapsed=frame.metadata.simTime-gesture.startTime
            let separation=max(0,gesture.initialSeparation-0.10*(elapsed+1.0/60.0))
            let target=Vector2(x:Double(d.centroid.x),y:Double(d.centroid.y))+gesture.direction*separation
            commands.append(.dragMove(worldPoint:target))
        }
        if var gesture=tripleMixedGesture,gesture.releasedAt == nil,let frame=current(),
           let d=frame.metadata.balloons.first(where:{$0.id == gesture.donut}) {
            let elapsed=frame.metadata.simTime-gesture.startTime
            let separation=max(0,gesture.initialSeparation-0.10*(elapsed+1.0/60.0))
            let target=gesture.holdCursor ?? (Vector2(x:Double(d.centroid.x),y:Double(d.centroid.y))+gesture.direction*separation)
            commands.append(.dragMove(worldPoint:target))
            gesture.lastCursor=target;tripleMixedGesture=gesture
        }
        let start = ProcessInfo.processInfo.systemUptime
        // Pace live samples at the scheduled physics step. Retry with the
        // same presented rectangles, without advancing the interpolation again.
        let stepObstacles = obstacleReplayIdentity == nil && !pressureFixtureStep
            ? windowInterpolator.step(raw: obstacles, dt: physicsFrameInterval)
            : obstacles
        do {
            let pipelineBegin = pipelineEnabled ? CACurrentMediaTime() : 0
            var frame: OwnedWorldFrame
            do {
                frame = try world.stepOwned(realElapsed: physicsFrameInterval, obstacles: stepObstacles, commands: commands, substepsPerFrame: physicsSubstepsPerFrame)
            } catch {
                // Workflow 5: roll back, retreat the refused ball, re-step. Not recovered but rolled back: drop this
                // frame. No rollback, or ~3 s of consecutive drops (a persistent refusal): pause as before.
                let recovery = recoverRefusal(commands: commands, obstacles: stepObstacles)
                guard let recovered = recovery.frame else {
                    guard recovery.event.rolledBack, droppedRefusedFrames < droppedRefusedFrameLimit else {
                        if recovery.event.rolledBack { FileHandle.standardError.write(Data((recovery.event.jsonLine + "\n").utf8)) }
                        throw error
                    }
                    dropRefusedFrame(commands, error: error, event: recovery.event, pressureApplied: pressureApplied)
                    return
                }
                frame = recovered
            }
            droppedRefusedFrames = 0
            if var births = deferredStartupBirths {
                frame = try births.attempt(world: world, assets: ordinaryAssets, obstacles: stepObstacles, accepted: frame)
                deferredStartupBirths = births.hasPendingRequests ? births : nil
            }
            if releaseRopeAfterStep { cancelProductConnectionDragOnQueue() }
            retireRemovedPointerHoldOnQueue(frame)
            if obstacleReplayIdentity == nil,
               !obstacles.removedWindowIDs.isEmpty || obstacles.windowLifecycleEvents.contains(where: { $0.reason.disconnectsConnection }) {
                var consumed = obstacles
                consumed.removedWindowIDs.removeAll()
                consumed.windowLifecycleEvents.removeAll { $0.reason.disconnectsConnection }
                obstacles = consumed
            }
            let pipelineEnd = pipelineEnabled ? CACurrentMediaTime() : 0
            durations.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            if durations.count > 2048 { durations.removeFirst(1024) }
            retainAcceptedFrame(frame)
            observeQuietMotionOnQueue(frame.metadata, commands: commands)
            let request = try world.captureSharedWetAcceptedFrame()
            guard request.tick == frame.metadata.tick, request.bodyIDs == frame.metadata.balloons.map(\.id) else {
                throw IPCError("Wet capture differs from same-queue accepted frame")
            }
            var stamp = pipelineEnabled ? PipelineWorldStamp(callback: pipelineCallback, begin: pipelineBegin, end: pipelineEnd, phase: pipelineFixturePhase) : nil
            stamp?.wetCaptured = CACurrentMediaTime()
            enqueueAcceptedWetPublication(frame, pipeline: stamp, expectedBodyIDs: request.bodyIDs,
                workerRequired: request.requiresEvaluation) { try request.evaluate() }
            if LiquidReleaseBootstrap.observesProductLoop && nativeLoopObservationArmed {
                let now = CACurrentMediaTime()
                nativeLoopWorldCompletions.append(NativeLoopWorldCompletion(tick: frame.metadata.tick,
                    simTime: frame.metadata.simTime, completed: now))
                // A bounded observation cannot leave the private test World
                // running if its controller disappears. Fixed dt is unchanged.
                if let began = nativeLoopObservationStarted, now - began >= 6.5 { setPausedOnQueue(true) }
            }
            if var gesture=mixedGesture {
                if gesture.releasedAt == nil {
                    let counts=world.currentBalloonContactCounts()
                    if (counts[gesture.donut] ?? 0)>0 && (counts[gesture.round] ?? 0)>0 {
                        pending.append(.dragEnd);gesture.releasedAt=frame.metadata.simTime
                        mixedGesturePhase="released-at-first-contact"
                        log(["event":"mixed-first-contact-release","tick":frame.metadata.tick,"simTime":frame.metadata.simTime,
                            "contactCounts":counts.reduce(into:[String:Int]()){$0[String($1.key)]=$1.value},"obstacles":obstacleValues()])
                    } else if frame.metadata.simTime-gesture.startTime>=4 {
                        pending.append(.dragEnd);gesture.releasedAt=frame.metadata.simTime
                        mixedGesturePhase="released-without-contact"
                    }
                } else if frame.metadata.simTime-gesture.releasedAt!>=0.20 {
                    mixedGesturePhase="finished";paused=true;revokePressureOnQueue()
                    log(state(event:"mixed-free-motion-finished",frame:frame))
                }
                mixedGesture=gesture
            }
            if var gesture=tripleMixedGesture {
                if gesture.releasedAt == nil {
                    if let holdAt=gesture.holdAt {
                        if frame.metadata.simTime-holdAt>=0.10-1e-9 {
                            pending.append(.dragEnd);gesture.releasedAt=frame.metadata.simTime
                            mixedGesturePhase="triple-released"
                        }
                    } else if let contactAt=gesture.contactAt {
                        if frame.metadata.simTime-contactAt>=0.05-1e-9 {
                            gesture.holdCursor=gesture.lastCursor;gesture.holdAt=frame.metadata.simTime
                            mixedGesturePhase="triple-holding"
                        }
                    } else {
                        let counts=world.currentBalloonContactCounts()
                        if [gesture.donut,gesture.innerRound,gesture.outerRound].allSatisfy({(counts[$0] ?? 0)>0}) {
                            gesture.contactAt=frame.metadata.simTime;mixedGesturePhase="triple-compressing"
                            log(["event":"mixed-triple-all-body-contact-counts","tick":frame.metadata.tick,
                                "simTime":frame.metadata.simTime,"contactCounts":counts.reduce(into:[String:Int]()){$0[String($1.key)]=$1.value}])
                        } else if frame.metadata.simTime-gesture.startTime>=2.0-1e-9 {
                            pending.append(.dragEnd);gesture.releasedAt=frame.metadata.simTime
                            mixedGesturePhase="triple-released-without-all-body-contact"
                        }
                    }
                } else if frame.metadata.simTime-gesture.releasedAt!>=0.20-1e-9 {
                    mixedGesturePhase="triple-finished";paused=true;revokePressureOnQueue()
                    log(state(event:"mixed-triple-free-motion-finished",frame:frame))
                }
                tripleMixedGesture=gesture
            }
            if automaticFrameDiagnosticsEnabled && (!commands.isEmpty || frame.metadata.tick % 30 == 0) {
                log(state(event: "frame", frame: frame))
            }
        } catch { fail(error) }
    }

    private func state(event: String, frame: OwnedWorldFrame? = nil) -> [String: Any] {
        let f = frame ?? current()
        let ordered = durations.sorted()
        var value: [String: Any] = ["event": event, "backend": "ownedProduction", "geometryPolicy": world.gasGeometryPolicy.rawValue,
            "tick": f?.metadata.tick ?? -1, "simTime": f?.metadata.simTime ?? 0, "paused": paused,
            "failure": failure as Any? ?? NSNull(), "failureRecoveries": failureRecoveries,
            "lastRecoveredFailure": lastRecoveredFailure as Any? ?? NSNull(), "worldStepSamples": durations.count,
            "worldMedianMS": ordered.isEmpty ? 0 : ordered[ordered.count / 2],
            "worldP95MS": ordered.isEmpty ? 0 : ordered[min(ordered.count - 1, Int(Double(ordered.count) * 0.95))],
            "worldMaxMS": ordered.last ?? 0, "worldCallsOver300MS": ordered.filter { $0 > 300 }.count]
        if let f {
            value["balloons"] = f.metadata.balloons.enumerated().map { i,b -> [String:Any] in
                let p=f.physicalBoundary(i),xs=p.map(\.x),ys=p.map(\.y)
                var report: [String: Any] = ["id":b.id,"shape":b.shape.rawValue,"fill":b.fillRatio,"moles":b.totalMoles,
                    "backend":f.isOwnedDrawable(i) ? "ownedProduction" : "reference",
                    "widthM":(xs.max() ?? 0)-(xs.min() ?? 0),"heightM":(ys.max() ?? 0)-(ys.min() ?? 0),
                    "centroid":[Double(b.centroid.x),Double(b.centroid.y)],"boundaryCount":p.count,
                    "contactNormals":b.contactNormals.count]
                report["tied"] = b.nozzle.isTied
                return report
            }
        } else {value["balloons"]=[]}
        if let published=currentForRender(),published.0.metadata.tick == f?.metadata.tick {
            value["sharedWetSealVertexIndices"] = Dictionary(uniqueKeysWithValues:published.5.map{(String($0.key),$0.value)})
        }
        value["balloonContactCounts"] = world.currentBalloonContactCounts().reduce(into:[String:Int]()) { $0[String($1.key)]=$1.value }
        value["mixedScene"] = usesMixedScene
        if usesTripleMixedScene {
            value["mixedSceneName"]="donut-round-round"
            if let gesture=tripleMixedGesture {
                value["tripleContactAt"]=gesture.contactAt as Any? ?? NSNull()
                value["tripleHoldAt"]=gesture.holdAt as Any? ?? NSNull()
                value["tripleReleaseQueuedAt"]=gesture.releasedAt as Any? ?? NSNull()
            }
        }
        value["receivedTrackerSnapshot"] = receivedTrackerSnapshot
        value["obstacleSource"] = obstacleReplayIdentity == nil ? "live WindowTracker":"recorded real WindowTracker snapshot"
        value["initialized"] = initialized
        value["grabSpringObservation"] = ["forceN":PhysicsWorld.diagnosticGrabForce,"deformationBrake":PhysicsWorld.diagnosticGrabDeformBrake,"penetrationFade":PhysicsWorld.diagnosticGrabPenFade]
        value["mixedGesturePhase"] = mixedGesturePhase
        value["checkpointWriteEnabled"] = canWriteCheckpoint
        value["obstacleDisplays"] = obstacles.displays.map { ["id":$0.id,"x":$0.frame.minX,"y":$0.frame.minY,"width":$0.frame.width,"height":$0.frame.height] }
        value["obstacleWindows"] = obstacles.windows.count
        value["checkpoint"] = activeCheckpoint.path
        value["journalSteps"] = 0
        value["checkpointFormat"] = "direct-mixed-v3"
        value["checkpointBytes"] = checkpointBytes
        value["renderTargetHz"] = 1 / renderFrameInterval
        value["physicsSubstepsPerFrame"] = physicsSubstepsPerFrame
        value["physicsTargetHz"] = Double(physicsSubstepsPerFrame) / physicsFrameInterval
        value["systemSuspended"] = systemSuspended
        value["physicsSchedulingHz"] = systemSuspended ? 0 : 1 / scheduledPhysicsInterval
        value["restore"] = restoreReceipt as Any? ?? NSNull()
        value["refusalRecoveries"] = refusalRecoveries   // Workflow 5
        value["droppedRefusedFrames"] = droppedRefusedFramesTotal
        value["lastRefusalRecovery"] = lastRefusalRecovery as Any? ?? NSNull()
        value["transactionalFrames"] = world.transactionalFrames
        value["wetPublication"] = wetPublicationReportOnQueue()
        if let f { value["frameDigest"] = try? R141OwnedSession.frameDigest(f) }
        return value
    }
    private func values(_ object: [String: Any]) throws -> [String: IPCValue] {
        try JSONDecoder().decode([String: IPCValue].self, from: JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
    }
    // One bounded, opt-in same-App correctness fixture. No NSEvent synthesis,
    // hardware capability claim, window activation or new background scheduler.
    @MainActor
    private func runPressureIntegrationFixture() throws -> [String:IPCValue] {
        let baseline = try queue.sync { () throws -> (Data, OwnedWorldFrame) in
            guard initialized, paused, !pressureFixtureRan, failure == nil,
                  let frame = current(), !frame.metadata.balloons.isEmpty else {
                throw IPCError("Fixture requires initialized paused fresh isolated candidate")
            }
            pressureFixtureRan = true; pressureFixtureActive = true
            return (try world.captureOwnedCheckpoint(), frame)
        }
        let depthFixture=ProcessInfo.processInfo.environment["BALLOON_R141_PRESSURE_DEPTH_FIXTURE"] == "1"
        let commandDepthFixture = depthFixture && ProcessInfo.processInfo.environment["BALLOON_R141_PRESSURE_COMMAND_DEPTH_FIXTURE"] == "1"
        var rows: [[String:Any]] = []
        defer { queue.sync {
            world.revokePressureAmplification(); latestPressureDemand = nil; consumedPressure = nil
            pendingPressureBegins.removeAll(); pending.removeAll(); paused = true; pressureFixtureActive = false
            pressureFixtureCamera=nil
            consumedInputJournal?.flush(reason:"pressure-integration-fixture")
        } }
        // r3 selected a behind/retreated covered Donut whose existing rawBrake=0.
        // Keep that protection. A force-amplification positive control needs an
        // uncovered normal-layer body, not merely an unpinned inflated one.
        guard let bodyIndex = baseline.1.metadata.balloons.firstIndex(where: { body in
            guard (!depthFixture || body.shape != .donut), !body.isPinned, body.fillRatio > 0.1, body.layer == .normal,
                  let retreat = baseline.1.metadata.retreatDiagnostics.first(where: { $0.id == body.id }) else { return false }
            return !retreat.isRetreated && retreat.coverage == 0
        }), let point = baseline.1.physicalBoundary(bodyIndex).first else {
            throw IPCError("INCONCLUSIVE: no uncovered normal-layer inflated body for nonzero-force positive control")
        }
        let id = baseline.1.metadata.balloons[bodyIndex].id
        let chosenCenter=baseline.1.metadata.balloons[bodyIndex].centroid
        let anchor = depthFixture && !commandDepthFixture ? Vector2(x:Double(chosenCenter.x),y:Double(chosenCenter.y)) : Vector2(x: Double(point.x), y: Double(point.y))
        let target = anchor + Vector2(x: 0.0001, y: 0)
        var configuration = PressureConfiguration(); configuration.mode = .amplify
        configuration.enabled = true; configuration.outputCeiling = 1; configuration.slewPerSecond = 100
        configuration.ranges = [1: StageRange(baseline:0.2,saturation:0.8,hysteresis:0.02)]
        func restore() throws {
            try queue.sync {
                let next = try Self.makeRuntimeWorld(settings: initialSettings,rng:RandomSource(seed:917))
                next.numericalContactMetersPerPixel=world.numericalContactMetersPerPixel
                if let journal=consumedInputJournal {
                    try journal.bindFreshRestore(to:next,state:baseline.0,settings:initialSettings,
                        ordinaryResources:ordinaryResourceIdentity,
                        donutResources:resourceIdentity.filter{$0.key != "settings.json"},obstacles:obstacles,
                        metersPerPixel:next.numericalContactMetersPerPixel,
                        frameDigest:try R141OwnedSession.frameDigest(baseline.1))
                }
                let frame = try next.restoreOwnedCheckpoint(baseline.0,obstacles:obstacles,assets:ordinaryAssets)
                world=next; publish(frame); pending=[.resume]; pendingPressureBegins.removeAll()
                latestPressureDemand=nil;consumedPressure=nil;pressureFixtureAdmission=nil;paused=false
            }
        }
        // Real coordinator APIs mint opaque attachment/calibration/lease. This is
        // explicit test input, not physical event/host-capability validation.
        func demand(_ identity: PressureRouterGestureID) throws -> AppKitPressureHost<BalloonID>.Demand {
            let owner=try PressureGestureCoordinator<BalloonID>()
            let attachment=try owner.attach(owner:UUID(),surface:UUID())
            let calibration=try owner.installCalibration(on:attachment,behavior:.generic)
            let now=ProcessInfo.processInfo.systemUptime
            _ = try owner.configure(configuration,for:calibration,now:now-0.02)
            guard let lease=try owner.accept(on:attachment,ordinaryGeneration:1,target:id,route:.grab,
                isLeftMouseDown:true,hasPressureEvents:true,timestamp:now-0.02,now:now-0.02) else { throw IPCError("Fixture coordinator refused") }
            _ = owner.pressure(lease,timestamp:now,pressure:0.8,stage:1,transition:0,behavior:.generic,now:now,shift:false,command:true)
            return .init(lease:lease,routerIdentity:identity,output:owner.output,
                sourceSampleTimestamp:now,cancellationEpoch:pressureCancellationClock.current())
        }
        // Fresh signal under intentionally retained OLD authority isolates identity
        // rejection from merely exceeding maxSampleAge. No fabricated lease/UUID.
        func refreshed(_ old: AppKitPressureHost<BalloonID>.Demand) -> AppKitPressureHost<BalloonID>.Demand {
            .init(lease:old.lease,routerIdentity:old.routerIdentity,output:old.output,
                sourceSampleTimestamp:ProcessInfo.processInfo.systemUptime,cancellationEpoch:old.cancellationEpoch)
        }
        func deliver(_ value: AppKitPressureHost<BalloonID>.Demand) {
            receiveFuturePressure(value); queue.sync {} // order fence, not a sleep
        }
        func begin(_ identity: PressureRouterGestureID) throws {
            if commandDepthFixture {
                // Same existing InputRouter command order, no synthesized NSEvent.
                try submit([.grabBegin(id:id,worldPoint:anchor),
                    .surfaceForceBegin(id:id,worldPoint:anchor,mode:.press,boosted:false),
                    .grabMove(worldPoint:target),.surfaceForceMove(worldPoint:target)],pressureGesture:identity)
            } else {
                try submit([.grabBegin(id:id,worldPoint:anchor),.grabMove(worldPoint:target)],pressureGesture:identity)
            }
        }
        func step(_ label: String) throws -> [String:Any] {
            try queue.sync {
                let beforeTick = current()?.metadata.tick ?? -1
                advance(pressureFixtureStep:true)
                guard failure == nil, let frame=current() else { throw IPCError(failure ?? "Fixture step did not produce state") }
                guard frame.metadata.tick > beforeTick else { throw IPCError("INCONCLUSIVE: actual World tick did not advance") }
                let row:[String:Any] = ["label":label,"beforeTick":beforeTick,"tick":frame.metadata.tick,
                    "gainAtActualGrabForce":world.diagnosticPressureGrabGain,
                    "forceN":PhysicsWorld.diagnosticGrabForce,
                    "deformationBrake":PhysicsWorld.diagnosticGrabDeformBrake,
                    "penetrationFade":PhysicsWorld.diagnosticGrabPenFade,
                    "grabAnchor":world.grabDiagnostics().map { [$0.anchor.x,$0.anchor.y] } as Any? ?? NSNull(),
                    "grabTarget":world.grabDiagnostics().map { [$0.target.x,$0.target.y] } as Any? ?? NSNull(),
                    "frameDigest":try R141OwnedSession.frameDigest(frame),
                    "coreLeasePresent":world.pressureForceLease(for:id) != nil,
                    "admission":pressureFixtureAdmission as Any? ?? NSNull()]
                rows.append(row);log(["event":"pressure-integration-step","result":row]);return row
            }
        }
        func require(_ value: Bool, _ label: String) throws { if !value { throw IPCError("Pressure integration failed: "+label) } }
        func gain(_ row:[String:Any])->Double { row["gainAtActualGrabForce"] as? Double ?? -1 }
        func positive(_ row:[String:Any]) throws {
            if let admission=row["admission"] as? [String:Any], let age=admission["sourceAgeSeconds"] as? Double, age>configuration.maxSampleAge {
                throw IPCError("INCONCLUSIVE: fresh fixture source expired before actual admission")
            }
            try require(gain(row)>1 && (row["forceN"] as? Double ?? 0)>0,"fresh demand must reach actual nonzero grab force")
        }
        if depthFixture {
            try restore()
            configuration.mode = .depthPress
            let mapping=PressureDepthMapping(radiusMeters:0.04,depthMetersPerRelativeUnit:0.005)!
            if ProcessInfo.processInfo.environment["BALLOON_R141_PRESSURE_DEPTH_TUNING_FIXTURE"] == "1" {
                try configureFuturePressure(configuration,depthTuning:.initialVisual)
            } else { try configureFuturePressure(configuration,depthMapping:mapping) }
            let beforeMoles=queue.sync { current()!.metadata.balloons.map(\.totalMoles) }
            _ = try capture("pressure-depth-off")
            pressureFixtureCamera=camera // same viewport for this bounded evidence set only
            let identity=PressureRouterGestureID();let input=try demand(identity)
            let admittedInput=refreshed(input)
            try begin(identity);deliver(admittedInput)
            _ = try step("depth-press")
            var expectedCommandCenter: SIMD2<Double>?
            var commandLease: PhysicsWorld.PressureForceLease?
            if commandDepthFixture {
                try require(admittedInput.output.grabMultiplier == 1 && admittedInput.output.commandPullMultiplier == 1,
                    "depth must not amplify either Command force")
                try queue.sync {
                    guard let body=world.body(of:id),let lease=world.pressureForceLease(for:id),
                          let grab=world.grabDiagnostics() else { throw IPCError("No consumed Command binding") }
                    let patch=world.surfaceForcePatchForDiagnostics()
                    var center=Vector2.zero,weight=0.0
                    for (index,w) in patch {
                        guard body.positions.indices.contains(index),w.isFinite,w>=0 else { throw IPCError("Invalid consumed material patch") }
                        center += body.positions[index]*w;weight += w
                    }
                    guard weight>0 else { throw IPCError("INCONCLUSIVE: no Command material patch") }
                    center *= 1/weight
                    let expected=SIMD2<Double>(center.x,center.y)
                    guard let getter=world.pressureDepthGrabPoint(lease,target:id) else { throw IPCError("No Command depth point") }
                    try require(abs(getter.x-expected.x)<1e-10 && abs(getter.y-expected.y)<1e-10,
                        "Command depth getter must use consumed material patch, independently reconstructed")
                    try require((center-grab.target).length>1e-6,"INCONCLUSIVE: patch and fixed body anchor are not distinguishable")
                    expectedCommandCenter=expected;commandLease=lease
                }
            }
            let heldFrom=ProcessInfo.processInfo.systemUptime
            Thread.sleep(forTimeInterval:0.25) // no injected pressure or timestamp renewal
            let heldElapsed=ProcessInfo.processInfo.systemUptime-heldFrom
            try require(heldElapsed>configuration.maxSampleAge,"actual hold must cross old age threshold")
            _ = try step("depth-held-no-new-pressure-event")
            let physical = try queue.sync { () throws -> [String:Any] in
                guard let lease=world.pressureForceLease(for:id),
                      let used=world.consumedPressureDepth(lease,target:id),
                      let frame=current(),let body=world.body(of:id),
                      let chamber=try body.legacyRegionReferences().first(where:{!$0.isThroat}) else {
                    throw IPCError("INCONCLUSIVE: no supported current depth consumption: \(world.pressureDepthLastRefusal ?? "none")")
                }
                if commandDepthFixture,let expected=expectedCommandCenter {
                    try require(lease==commandLease,"Command hold retains the same Core lease")
                    guard let grab=world.grabDiagnostics() else { throw IPCError("Command body hold disappeared") }
                    let dx=used.field.center.x-grab.target.x,dy=used.field.center.y-grab.target.y
                    try require(dx*dx+dy*dy>1e-12,"held depth center must not collapse to the fixed body anchor")
                    // Material coordinates may advance across several real substeps.
                    // Core fixture independently checks exact weighted patch mapping;
                    // App checks the consumed center is published unchanged below.
                    _ = expected
                    try require(world.diagnosticPressureGrabGain==1,"depth must leave actual grab multiplier at one")
                    try require(!world.surfaceForcePatchForDiagnostics().isEmpty,"depth must not end Command route")
                }
                try require(used.sampledAt==admittedInput.sourceSampleTimestamp,"hold must retain the original accepted source timestamp")
                try require(frame.metadata.balloons.map(\.totalMoles)==beforeMoles,"depth must preserve gas stock")
                try require(chamber.pressureDepthDisplacedVolume>0,"actual gas capacity must be displaced")
                let capacity=chamber.volume(),unpressed=chamber.unpressedVolume()
                try require(abs(unpressed-capacity-chamber.pressureDepthDisplacedVolume)<1e-14,"same actual chamber capacity offset")
                guard let published=currentForRender(),let visual=published.2[id] else {throw IPCError("No same-frame visual sample")}
                try require(published.0.metadata.tick==frame.metadata.tick && visual.sampledAt==used.sampledAt,"visual and physics same frame/source sample")
                if commandDepthFixture {
                    try require(visual.center == SIMD2<Float>(Float(used.field.center.x),Float(used.field.center.y)),
                        "same-frame renderer must receive the exact consumed Command material center")
                }
                try require(visual.uniform(now:ProcessInfo.processInfo.systemUptime) != .zero,"INCONCLUSIVE: consumed sample expired before render")
                return ["tick":frame.metadata.tick,"sampledAt":used.sampledAt,"maximumAge":used.maximumAge,
                    "heldSecondsWithoutNewEvent":heldElapsed,"sourceAgeSeconds":ProcessInfo.processInfo.systemUptime-used.sampledAt,
                    "signedDepthMeters":used.field.signedDepth,"radiusMeters":used.field.radius,
                    "consumedCenterMeters":[used.field.center.x,used.field.center.y],
                    "displacedVolumeM3":chamber.pressureDepthDisplacedVolume,"gasCapacityM3":capacity,
                    "unpressedCapacityM3":unpressed,"stock":beforeMoles]
            }
            _ = try capture("pressure-depth-held")
            guard let renderer=layers.renderer else {throw IPCError("No renderer")}
            try require(renderer.pressureVisualHeightRequests[id] != nil,"fresh same-frame depth reaches renderer")
            let neutral=AppKitPressureHost<BalloonID>.Demand(lease:input.lease,routerIdentity:identity,
                output:PressureOutput(),sourceSampleTimestamp:nil,cancellationEpoch:input.cancellationEpoch)
            deliver(neutral)
            // No new physics tick: this must still redraw once to clear old optics.
            let beforeNeutralTick=lastRenderedTick, beforeNeutralDraw=renderedFrames
            try renderLatest(requireOffscreen:true)
            try require(renderer.pressureVisualHeightRequests.isEmpty && lastRenderedTick==beforeNeutralTick && renderedFrames==beforeNeutralDraw+1,"same-tick neutral redraw")
            _ = try writeCaptureTexture("pressure-depth-neutral")
            configuration.enabled=false
            try configureFuturePressure(configuration) // OFF must retain only cleanup, never the old field
            try submit(commandDepthFixture ? [.surfaceForceEnd,.grabEnd] : [.grabEnd]);_ = try step("depth-release-after-OFF")
            try queue.sync {
                guard let body=world.body(of:id),let chamber=try body.legacyRegionReferences().first(where:{!$0.isThroat}) else {throw IPCError("missing release chamber")}
                if commandDepthFixture { try require(world.surfaceForcePatchForDiagnostics().isEmpty,"Command release clears material patch") }
                try require(chamber.pressureDepthDisplacedVolume==0 && world.pressureForceLease(for:id)==nil,"release clears depth capacity/lease")
                try require(current()!.metadata.balloons.map(\.totalMoles)==beforeMoles,"release preserves gas stock")
            }
            _ = try capture("pressure-depth-released")
            let report:[String:Any]=["passed":true,"event":"pressure-depth-app-result","commandDepthCombination":commandDepthFixture,"physical":physical,"rows":rows,
                "offscreenImages":["pressure-depth-off.png","pressure-depth-held.png","pressure-depth-neutral.png","pressure-depth-released.png"],
                "scope":"actual pending/World capacity/same-frame renderer/neutral redraw; no NSEvent, hardware or visual-quality acceptance; fixture mapping is replaceable"]
            log(report);return try values(report)
        }
        do {
            try restore(); let offID=PressureRouterGestureID();try begin(offID);let control=try step("OFF-control")
            guard (control["forceN"] as? Double ?? 0)>0 else {
                throw IPCError("INCONCLUSIVE: ordinary OFF force is zero; positive-control precondition not met")
            }
            try restore();let offID2=PressureRouterGestureID();deliver(try demand(offID2));try begin(offID2);let ignored=try step("OFF-with-demand")
            try require(gain(control)==1 && gain(ignored)==1,"OFF gains")
            try require((ignored["coreLeasePresent"] as? Bool)==false,"OFF no pressure lease")
            try require(control["frameDigest"] as? String == ignored["frameDigest"] as? String && control["forceN"] as? Double == ignored["forceN"] as? Double,"OFF force and state unchanged")
            try restore();try configureFuturePressure(configuration)
            let a=PressureRouterGestureID();let da=try demand(a);try begin(a);deliver(refreshed(da))
            let amplifiedA = try step("A-positive");try positive(amplifiedA)
            try require((amplifiedA["forceN"] as? Double ?? 0) > (control["forceN"] as? Double ?? 0),"fresh A must increase actual force from identical unsaturated OFF start")
            let oldLease=queue.sync {world.pressureForceLease(for:id)}
            try submit([.grabEnd]);let b=PressureRouterGestureID();let db=try demand(b);try begin(b)
            deliver(refreshed(da));let before=try step("old-A-before-B-consume")
            try require(gain(before)==1,"old A cannot amplify B at pending consumption")
            let newLease=queue.sync {world.pressureForceLease(for:id)}
            try require(oldLease != nil && newLease != nil && oldLease != newLease,"same target minted new Core lease")
            deliver(refreshed(da));let after=try step("old-A-after-B-consume");try require(gain(after)==1,"old A cannot amplify consumed B")
            deliver(refreshed(db));try positive(step("B-positive"))
            _ = try handle("pause",[:]);_ = try handle("resume",[:])
            deliver(refreshed(db));let retired=try step("retired-B-after-resume")
            try require(gain(retired)==1 && (retired["coreLeasePresent"] as? Bool)==false,"pause/resume must retire binding")
            let c=PressureRouterGestureID();let dc=try demand(c);try begin(c);deliver(refreshed(dc));try positive(step("C-after-resume-positive"))
            queue.sync { pending.append(.grabEnd) };_ = try step("release")
            let report:[String:Any]=["event":"pressure-integration-result","passed":true,"cases":3,"rows":rows,
                "scope":"actual Runtime pending / World force; not NSEvent, hit-test, hardware, visible UI or depth"]
            log(report);return try values(report)
        } catch {
            log(["event":"pressure-integration-result","passed":false,"error":String(describing:error),"rows":rows])
            throw error
        }
    }

    private var sharedWetFixtureRan = false
    @MainActor
    private func runSharedWetFixture() throws -> [String: IPCValue] {
        // One explicit initial-inventory fixture, not a refill/pump product API.
        let water = 0.0017170931292878864 // same existing Core Round reference input
        let first = try queue.sync { () throws -> SharedWetFrameConsumer.Frame in
            guard initialized, paused, failure == nil, !sharedWetFixtureRan,
                  ordinaryAssets.contains(where: { $0.shape == "round" }) else {
                throw IPCError("Wet fixture requires paused initialized isolated Round resources")
            }
            sharedWetFixtureRan = true
            let fresh = try Self.makeRuntimeWorld(settings: initialSettings, rng: RandomSource(seed:19))
            _ = try fresh.stepOwned(realElapsed:0,obstacles:obstacles,
                commands:ordinaryAssets.map { .registerMesh($0) },substepsPerFrame:1)
            let born = try fresh.stepOwned(realElapsed:1.0/60,obstacles:obstacles,
                commands:[.addBalloon(shape:.round,color:.rose,count:1)],substepsPerFrame:1)
            guard born.metadata.balloons.count == 1 else { throw IPCError("Wet Round birth missing") }
            let id = born.metadata.balloons[0].id
            try fresh.installSharedWetReference(balloonID:id,waterVolumeM3:water)
            let frame = try fresh.stepOwned(realElapsed:1.0/60,obstacles:obstacles,commands:[],substepsPerFrame:1)
            let accepted = try SharedWetFrameConsumer.consume(fresh.sharedWetAcceptedFrame(),with:frame)
            guard accepted.bodies.count == 1,accepted.bodies[0].waterVolumeM3 == water,
                  Set(accepted.bodies[0].surfaces.map(\.region)) == Set([0,1]) else {
                throw IPCError("Wet shared body/neck publication mismatch")
            }
            revokePressureOnQueue(); pending.removeAll();world=fresh;camera=nil
            publish(frame)
            guard failure == nil else { throw IPCError("Wet publication failed") }
            try saveCheckpointOnQueue()
            return accepted
        }
        _ = try capture("liquid-shared-initial")
        let restored = try queue.sync { () throws -> SharedWetFrameConsumer.Frame in
            try restoreCheckpoint()
            guard let frame=current() else { throw IPCError("Wet saved frame unavailable") }
            let accepted = try SharedWetFrameConsumer.consume(world.sharedWetAcceptedFrame(),with:frame)
            guard accepted.bodies.count == 1,
                  accepted.bodies[0].waterVolumeM3 == first.bodies[0].waterVolumeM3,
                  accepted.bodies[0].gasMoles == first.bodies[0].gasMoles,
                  accepted.bodies[0].surfaces == first.bodies[0].surfaces else {
                throw IPCError("Wet full checkpoint restore changed inventory or plane")
            }
            return accepted
        }
        _ = try capture("liquid-shared-restored")
        let report:[String:Any] = ["event":"shared-wet-app-result","passed":true,
            "tick":first.tick,"restoredTick":restored.tick,"waterVolumeM3":water,
            "gasMoles":first.bodies[0].gasMoles,"materialRegions":[0,1],
            "scope":"initial future wet reference World; same-frame existing renderer; full App checkpoint fresh World restore; not pump/transfer/UI or visual acceptance"]
        log(report);return try values(report)
    }

    @MainActor
    private func runExistingHeartFirstWaterFixture() throws -> [String: IPCValue] {
        let initial = try queue.sync { () throws -> (BalloonID, Int, [BalloonID:Double], [BalloonID:BalloonShape]) in
            guard initialized, paused, failure == nil, !sharedWetFixtureRan,
                  let frame=current(), frame.metadata.tick == 16911,
                  frame.metadata.balloons.count == 6,
                  let heart=frame.metadata.balloons.first(where:{$0.id == 5 && $0.shape == .heart}),
                  try world.sharedWetAcceptedFrame().bodies.isEmpty else {
                throw IPCError("Existing-heart first water requires original six-body dry saved session")
            }
            sharedWetFixtureRan=true;pressureFixtureActive=true
            let gas=Dictionary(uniqueKeysWithValues:frame.metadata.balloons.map{($0.id,$0.totalMoles)})
            let shapes=Dictionary(uniqueKeysWithValues:frame.metadata.balloons.map{($0.id,$0.shape)})
            return (heart.id,frame.metadata.tick,gas,shapes)
        }
        defer {queue.sync {paused=true;pressureFixtureActive=false}}
        // Existing real command admission; no fresh World, diagnostic install or stock edit.
        try submit([.setNextGas(species:.liquidWater),.inflate(id:initial.0,mode:.once,cursor:nil)])
        let filled = try queue.sync { () throws -> SharedWetFrameConsumer.Frame in
            paused=false;advance(pressureFixtureStep:true);paused=true
            guard failure == nil, let frame=current(), frame.metadata.tick > initial.1,
                  Dictionary(uniqueKeysWithValues:frame.metadata.balloons.map{($0.id,$0.shape)}) == initial.3,
                  Dictionary(uniqueKeysWithValues:frame.metadata.balloons.map{($0.id,$0.totalMoles)}) == initial.2 else {
                throw IPCError(failure ?? "Existing-heart first water changed identity or gas stock")
            }
            let accepted=try SharedWetFrameConsumer.consume(world.sharedWetAcceptedFrame(),with:frame)
            guard accepted.bodies.count == 1, accepted.bodies[0].balloonID == initial.0,
                  accepted.bodies[0].waterVolumeM3 > 0,
                  accepted.bodies[0].gasMoles == initial.2[initial.0] else {
                throw IPCError("Existing-heart targeted water admission failed")
            }
            try saveCheckpointOnQueue();return accepted
        }
        _ = try capture("liquid-existing-heart-first-water")
        let restored = try queue.sync { () throws -> SharedWetFrameConsumer.Frame in
            try restoreCheckpoint()
            guard let frame=current(),frame.metadata.tick == filled.tick,
                  Dictionary(uniqueKeysWithValues:frame.metadata.balloons.map{($0.id,$0.shape)}) == initial.3,
                  Dictionary(uniqueKeysWithValues:frame.metadata.balloons.map{($0.id,$0.totalMoles)}) == initial.2 else {
                throw IPCError("Existing-heart saved session restore changed identity or gas stock")
            }
            let accepted=try SharedWetFrameConsumer.consume(world.sharedWetAcceptedFrame(),with:frame)
            guard accepted.bodies.count == 1, accepted.bodies[0].balloonID == initial.0,
                  accepted.bodies[0].waterVolumeM3 == filled.bodies[0].waterVolumeM3,
                  accepted.bodies[0].surfaces == filled.bodies[0].surfaces else {
                throw IPCError("Existing-heart saved water/plane changed")
            }
            return accepted
        }
        _ = try capture("liquid-existing-heart-first-water-restored")
        let report:[String:Any] = ["event":"shared-wet-existing-heart-first-water-result","passed":true,
            "targetID":initial.0,"inputTick":initial.1,"filledTick":filled.tick,"restoredTick":restored.tick,
            "waterM3":filled.bodies[0].waterVolumeM3,"gasMoles":filled.bodies[0].gasMoles,
            "bodyCount":6,"diagnosticInstallCalled":false,"freshBirthCalled":false,
            "scope":"actual existing dry Heart in original six-body App session -> submit next-water/once -> one actual frame -> save/fresh World restore; no zero-time App binding check, UI or other-shape first-water acceptance"]
        log(report);return try values(report)
    }

    @MainActor
    private func runSharedWetFirstFillFixture() throws -> [String: IPCValue] {
        if ProcessInfo.processInfo.environment["BALLOON_SHARED_WET_EXISTING_HEART_FIXTURE"] == "1" {
            return try runExistingHeartFirstWaterFixture()
        }
        let initial = try queue.sync { () throws -> (BalloonID, Double) in
            guard initialized,paused,failure == nil,!sharedWetFixtureRan else {
                throw IPCError("First-water fixture requires initialized paused isolated candidate")
            }
            sharedWetFixtureRan=true;pressureFixtureActive=true
            let fresh=try Self.makeRuntimeWorld(settings:initialSettings,rng:RandomSource(seed:19))
            _ = try fresh.stepOwned(realElapsed:0,obstacles:obstacles,
                commands:ordinaryAssets.map{.registerMesh($0)},substepsPerFrame:1)
            let born=try fresh.stepOwned(realElapsed:1.0/60,obstacles:obstacles,
                commands:[.addBalloon(shape:.round,color:.rose,count:1)],substepsPerFrame:1)
            guard born.metadata.balloons.count==1,try fresh.sharedWetAcceptedFrame().bodies.isEmpty else {
                throw IPCError("Expected dry fresh Round without diagnostic wet install")
            }
            revokePressureOnQueue();pending.removeAll();world=fresh;camera=nil;publish(born)
            paused=false
            return (born.metadata.balloons[0].id,born.metadata.balloons[0].totalMoles)
        }
        defer {queue.sync{paused=true;pressureFixtureActive=false}}
        // Real App command normalization/pending admission, exactly the existing
        // next-content picker and inflate action. No install or direct stock edit.
        try submit([.setNextGas(species:.liquidWater),.inflate(id:initial.0,mode:.once,cursor:nil)])
        let filled = try queue.sync { () throws -> SharedWetFrameConsumer.Frame in
            let before=current()?.metadata.tick ?? -1
            advance(pressureFixtureStep:true)
            guard failure == nil,let frame=current(),frame.metadata.tick>before else {
                throw IPCError(failure ?? "First-water input did not advance actual World")
            }
            let accepted=try SharedWetFrameConsumer.consume(world.sharedWetAcceptedFrame(),with:frame)
            guard accepted.bodies.count==1,accepted.bodies[0].waterVolumeM3>0,
                  accepted.bodies[0].gasMoles==initial.1 else {throw IPCError("First-water inventory mismatch")}
            paused=true;try saveCheckpointOnQueue();return accepted
        }
        _ = try capture("liquid-first-water-filled")
        let continued = try queue.sync { () throws -> SharedWetFrameConsumer.Frame in
            try restoreCheckpoint()
            guard let restoredFrame=current() else {throw IPCError("First-water restore unavailable")}
            let restored=try SharedWetFrameConsumer.consume(world.sharedWetAcceptedFrame(),with:restoredFrame)
            guard restored.bodies.count==1,
                  restored.bodies[0].waterVolumeM3==filled.bodies[0].waterVolumeM3,
                  restored.bodies[0].gasMoles==filled.bodies[0].gasMoles,
                  restored.bodies[0].surfaces==filled.bodies[0].surfaces else {
                throw IPCError("First-water saved inventory/plane changed")
            }
            paused=false;let tick=restoredFrame.metadata.tick;advance(pressureFixtureStep:true)
            guard failure == nil,let frame=current(),frame.metadata.tick>tick else {
                throw IPCError(failure ?? "Restored water ramp did not advance")
            }
            let result=try SharedWetFrameConsumer.consume(world.sharedWetAcceptedFrame(),with:frame)
            guard result.bodies.count==1,result.bodies[0].waterVolumeM3>filled.bodies[0].waterVolumeM3,
                  result.bodies[0].gasMoles==initial.1 else {throw IPCError("Restored water ramp inventory mismatch")}
            paused=true;try saveCheckpointOnQueue();return result
        }
        _ = try capture("liquid-first-water-restored-continuation")
        let report:[String:Any]=["event":"shared-wet-first-fill-result","passed":true,
            "firstTick":filled.tick,"continuedTick":continued.tick,
            "firstWaterM3":filled.bodies[0].waterVolumeM3,"continuedWaterM3":continued.bodies[0].waterVolumeM3,
            "gasMoles":initial.1,"diagnosticInstallCalled":false,
            "scope":"real App next-content/inflate pending -> first dry-to-wet transition -> App checkpoint fresh World restore and continuing ramp; not UI click/process restart/drain/transfer"]
        log(report);return try values(report)
    }

    @MainActor
    private func runSharedWetOutflowFixture() throws -> [String: IPCValue] {
        let id = try queue.sync { () throws -> BalloonID in
            guard initialized, paused, failure == nil, !sharedWetFixtureRan else {
                throw IPCError("Outflow fixture requires isolated accepted filled session")
            }
            let accepted = try world.sharedWetAcceptedFrame()
            guard accepted.bodies.count == 1, accepted.bodies[0].waterVolumeM3 > 0 else {
                throw IPCError("Use the actual first-water saved session; no fixture installation")
            }
            sharedWetFixtureRan = true; pressureFixtureActive = true
            return accepted.bodies[0].balloonID
        }
        defer { queue.sync { paused = true; pressureFixtureActive = false } }
        func step(_ count: Int = 1) throws -> SharedWetFrameConsumer.Frame {
            try queue.sync {
                paused = false
                for _ in 0..<count {
                    let tick = current()?.metadata.tick ?? -1
                    advance(pressureFixtureStep:true)
                    guard failure == nil, let frame=current(), frame.metadata.tick>tick else {
                        throw IPCError(failure ?? "Outflow fixture did not advance")
                    }
                }
                paused = true
                guard let frame=current() else { throw IPCError("No outflow publication") }
                return try SharedWetFrameConsumer.consume(world.sharedWetAcceptedFrame(),with:frame)
            }
        }
        // Finish the existing saved inflow ramp before attributing later changes
        // to outflow. No stock edit or diagnostic installation.
        let rampSteps = queue.sync { max(1, Int(ceil(world.settings.singlePuffSmoothingDuration / physicsFrameInterval))+2) }
        let before = try step(rampSteps)
        try submit([.inflate(id:id,mode:.deflateOnce,cursor:nil)])
        let manual = try step(rampSteps)
        guard manual.bodies[0].waterVolumeM3 < before.bodies[0].waterVolumeM3 else {
            throw IPCError("Actual manual outflow did not reduce water")
        }
        try queue.sync { try saveCheckpointOnQueue(); try restoreCheckpoint() }
        let restored = try queue.sync { () throws -> SharedWetFrameConsumer.Frame in
            guard let frame=current() else { throw IPCError("No restored outflow publication") }
            return try SharedWetFrameConsumer.consume(world.sharedWetAcceptedFrame(),with:frame)
        }
        guard restored.bodies[0].waterVolumeM3 == manual.bodies[0].waterVolumeM3,
              restored.bodies[0].gasMoles == manual.bodies[0].gasMoles else {
            throw IPCError("Outflow restore changed contents")
        }
        _ = try capture("liquid-outflow-manual-restored")
        try submit([.openNozzle(id:id)])
        let open = try step()
        guard open.bodies[0].waterVolumeM3 < restored.bodies[0].waterVolumeM3 else {
            throw IPCError("Actual open nozzle did not discharge water in this scene")
        }
        try submit([.tieNozzle(id:id)])
        let tied = try step()
        guard tied.bodies[0].waterVolumeM3 == open.bodies[0].waterVolumeM3 else {
            throw IPCError("Tied nozzle continued discharging water")
        }
        try queue.sync { try saveCheckpointOnQueue() }
        _ = try capture("liquid-outflow-open-then-tied")
        let report:[String:Any] = ["event":"shared-wet-outflow-result","passed":true,
            "beforeWaterM3":before.bodies[0].waterVolumeM3,"manualWaterM3":manual.bodies[0].waterVolumeM3,
            "openWaterM3":open.bodies[0].waterVolumeM3,"tiedWaterM3":tied.bodies[0].waterVolumeM3,
            "beforeGasMoles":before.bodies[0].gasMoles,"manualGasMoles":manual.bodies[0].gasMoles,
            "openGasMoles":open.bodies[0].gasMoles,"manualTick":manual.tick,"openTick":open.tick,"tiedTick":tied.tick,
            "scope":"actual saved first-water session, real submit manual discharge/save/fresh World restore/open nozzle/tie, shared accepted inventory; not UI click or general liquid acceptance"]
        log(report);return try values(report)
    }

    private func handle(_ command: String, _ args: [String: IPCValue]) throws -> [String: IPCValue] {
        if command == "diagnostic.sharedWetOutflow" {
            guard Self.hasIsolatedCheckpoint,
                  ProcessInfo.processInfo.environment["BALLOON_SHARED_WET_OUTFLOW_FIXTURE"] == "1" else {
                throw IPCError("Outflow fixture requires explicit isolated state and flag")
            }
            var result:Result<[String:IPCValue],Error>!
            let run={MainActor.assumeIsolated {result=Result {try self.runSharedWetOutflowFixture()}}}
            if Thread.isMainThread {run()} else {DispatchQueue.main.sync(execute:run)}
            return try result.get()
        }
        if command == "diagnostic.sharedWetFirstFill" {
            guard Self.hasIsolatedCheckpoint,
                  ProcessInfo.processInfo.environment["BALLOON_SHARED_WET_FIRST_FILL_FIXTURE"] == "1" else {
                throw IPCError("First-water fixture requires explicit isolated checkpoint and flag")
            }
            var result:Result<[String:IPCValue],Error>!
            let run={MainActor.assumeIsolated {result=Result {try self.runSharedWetFirstFillFixture()}}}
            if Thread.isMainThread {run()} else {DispatchQueue.main.sync(execute:run)}
            return try result.get()
        }
        if command == "diagnostic.sharedWetInitial" {
            guard Self.hasIsolatedCheckpoint,
                  ProcessInfo.processInfo.environment["BALLOON_SHARED_WET_INITIAL_FIXTURE"] == "1" else {
                throw IPCError("Wet fixture requires explicit isolated checkpoint and flag")
            }
            var result: Result<[String:IPCValue],Error>!
            let run = { MainActor.assumeIsolated { result = Result { try self.runSharedWetFixture() } } }
            if Thread.isMainThread { run() } else { DispatchQueue.main.sync(execute:run) }
            return try result.get()
        }
        if command == "diagnostic.ownedOverlayEdit" {
            guard Self.hasIsolatedCheckpoint,
                  ProcessInfo.processInfo.environment["BALLOON_R141_OWNED_OVERLAY_FIXTURE"] == "1" else {
                throw IPCError("Overlay fixture requires explicit isolated output")
            }
            var result: Result<[String: IPCValue], Error>!
            let run = { result = Result { guard let action = self.onOwnedOverlayFixture else { throw IPCError("Product fixture unavailable") }; return try action() } }
            if Thread.isMainThread { run() } else { DispatchQueue.main.sync(execute: run) }
            return try result.get()
        }
        if command == "diagnostic.pressureIntegration" {
            guard ProcessInfo.processInfo.environment["BALLOON_R141_PRESSURE_INTEGRATION"] == "1",
                  Self.hasIsolatedCheckpoint else { throw IPCError("Pressure fixture not explicitly isolated/enabled") }
            var result: Result<[String:IPCValue],Error>!
            let run = { MainActor.assumeIsolated { result = Result { try self.runPressureIntegrationFixture() } } }
            if Thread.isMainThread { run() } else { DispatchQueue.main.sync(execute: run) }
            return try result.get()
        }


        if command.hasPrefix("authoring.") {
            let authoringEnabled = LiquidReleaseBootstrap.isHeadless
            guard authoringEnabled, canWriteCheckpoint,
                  queue.sync(execute: { paused && failure == nil }), let handler = onProductAuthoringIPC else {
                throw IPCError("Authoring adapter requires explicit private paused future run")
            }
            var result: Result<[String: IPCValue], Error>!
            DispatchQueue.main.sync { result = Result { try handler(command, args) } }
            return try result.get()
        }
        if command == "ui.show" || command == "ui.hide" {
            var result: Result<[String: IPCValue], Error>!
            DispatchQueue.main.sync {
                result = Result {
                    let view = args["view"]?.stringValue ?? "preview"
                    let displayID = args["displayID"]?.intValue
                    try self.setPreviewVisible(command == "ui.show", view: view, displayID: displayID)
                    return try self.values(self.layers.r141PreviewDiagnostics())
                }
            }
            return try result.get()
        }
        let extraProductIPC = command == "nozzle" || command == "retreat" || command == "autoinflate" || command == "decor"
        if extraProductIPC || ["add", "remove", "inflate", "deflate", "color", "pointer.grab", "pointer.drag"].contains(command) {
            guard let onProductIPC else { throw IPCError("Product IPC not connected") }
            return try onProductIPC(command, args)
        }
        if command == "gas" || command == "settings.set" || command == "settings.reset" || command == "settings.open" {
            var result: Result<[String: IPCValue], Error>!
            DispatchQueue.main.sync {
                result = Result {
                    guard let update = self.onProductIPC else { throw IPCError("Product settings updater not connected") }
                    return try update(command, args)
                }
            }
            return try result.get()
        }
        if command == "hotkey" || command == "menu" || command == "save" || command == "settings.get" {
            var result: Result<[String: IPCValue], Error>!
            DispatchQueue.main.sync {
                result = Result {
                    if command == "settings.get" {
                        guard let read = self.onProductIPC else { throw IPCError("Product settings reader not connected") }
                        return try read(command, args)
                    }
                    if command == "menu" {
                        guard let action = args["action"]?.stringValue, let menu = self.onProductMenu else { throw IPCError("Product menu action missing") }
                        return try menu(action)
                    }
                    if command == "hotkey" {
                        guard let name = args["action"]?.stringValue, let action = HotkeyAction(rawValue: name), let onProductHotkey = self.onProductHotkey else { throw IPCError("Unknown product hotkey action") }
                        onProductHotkey(action)
                        return ["action": .string(name), "handler": .string("AppDelegate.runHotkey -> enqueue -> owned queue")]
                    }
                    guard let save = self.onProductSave else { throw IPCError("Product save not connected") }
                    try save()
                    return ["saved": .bool(true), "checkpoint": .string(self.queue.sync { self.activeCheckpoint.path })]
                }
            }
            return try result.get()
        }
        if command == "metrics", args["pipeline"]?.boolValue == true {
            var result: Result<[String: IPCValue], Error>!
            DispatchQueue.main.sync { result = Result { try self.values(self.pipelineReport(full: args["frames"]?.boolValue == true)) } }
            return try result.get()
        }
        if command == "metrics" {
            var report = queue.sync { state(event: command) }
            DispatchQueue.main.sync { report.merge(self.timingFields()) { _, b in b } }
            return try values(report)
        }
        if command == "capture-render-replay" {
            guard queue.sync(execute: { paused }) else { throw IPCError("Render replay requires paused World") }
            guard let path=args["mesh"]?.stringValue else { throw IPCError("Recorded mesh path required") }
            let name=args["name"]?.stringValue ?? "render-replay",columns=args["columns"]?.intValue ?? 2
            let diagnostic=args["diagnostic"]?.stringValue ?? "baseline"
            guard !name.isEmpty,name.allSatisfy({$0.isLetter || $0.isNumber || $0=="-" || $0=="_"}),
                  columns==1 || columns==2,["baseline","unlit","zero-normal"].contains(diagnostic)
            else { throw IPCError("Invalid render replay selection") }
            var result:Result<[String:IPCValue],Error>!
            DispatchQueue.main.sync { result=Result {try self.captureRenderReplay(name,meshPath:path,columns:columns,diagnostic:diagnostic)} }
            return try result.get()
        }
        if command == "capture" {
            let name = args["name"]?.stringValue ?? "capture"
            guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { throw IPCError("Invalid capture name") }
            var result: Result<[String: IPCValue], Error>!
            let diagnostic = args["diagnostic"]?.stringValue
            let modes = ["baseline", "unlit", "uniform-optical", "uniform-distance", "zero-normal", "coherent-normal", "legacy-normal", "legacy-wet-regions"]
            guard diagnostic == nil || modes.contains(diagnostic!) else { throw IPCError("Unknown render diagnostic") }
            if diagnostic != nil, !queue.sync(execute: { paused }) { throw IPCError("Render diagnostic requires paused World") }
            let lockCamera = args["lockCamera"]?.boolValue ?? false
            if lockCamera {
                guard Self.hasIsolatedCheckpoint,
                      ProcessInfo.processInfo.environment["BALLOON_R141_FIXED_CAPTURE_CAMERA"] == "1",
                      queue.sync(execute: { paused }) else { throw IPCError("Fixed capture camera requires isolated paused diagnostic") }
            }
            let hasCamera = ["cameraX", "cameraY", "cameraWidth", "cameraHeight"].contains { args[$0] != nil }
            let restoredCamera: (Vector2,Vector2)?
            if hasCamera {
                guard lockCamera, let x=args["cameraX"]?.doubleValue, let y=args["cameraY"]?.doubleValue,
                      let w=args["cameraWidth"]?.doubleValue, let h=args["cameraHeight"]?.doubleValue,
                      x.isFinite, y.isFinite, w.isFinite, h.isFinite, w>0, h>0 else { throw IPCError("Complete finite locked camera required") }
                restoredCamera=(Vector2(x:x,y:y),Vector2(x:w,y:h))
            } else { restoredCamera=nil }
            DispatchQueue.main.sync { result = Result {
                if lockCamera {
                    guard self.fixedScreenViewport == nil, self.pressureFixtureCamera == nil,
                          self.layers.r141PreviewDiagnostics()["visible"] as? Bool != true else {
                        throw IPCError("Fixed capture camera requires hidden preview without other camera fixture")
                    }
                    if let restoredCamera {
                        if let locked=self.fixedCaptureCamera {
                            guard locked.0.x==restoredCamera.0.x, locked.0.y==restoredCamera.0.y,
                                  locked.1.x==restoredCamera.1.x, locked.1.y==restoredCamera.1.y else { throw IPCError("Locked camera cannot be retargeted") }
                        } else { self.fixedCaptureCamera=restoredCamera }
                    } else if self.fixedCaptureCamera == nil {
                        try self.renderLatest(requireOffscreen: true)
                        guard let initial = self.camera else { throw IPCError("Preview camera unavailable") }
                        self.fixedCaptureCamera = initial
                    }
                }
                return try self.capture(name, diagnostic: diagnostic)
            } }
            return try result.get()
        }
        return try queue.sync {
            switch command {
            case "diagnostic.wetSaveRestoreFence": return try verifyWetSaveRestoreFenceOnQueue()
            case "ping", "list", "metrics": return try values(state(event: command))
            case "diagnostic.emitContactCapture":
                guard paused else { throw IPCError("Contact capture emit requires paused candidate") }
                ContactSolver.emitCapturedNumericalContactSystem()
                var report = state(event: command)
                report["captureEmissionInvoked"] = true
                report["worldAdvanced"] = false
                report["captureOutput"] = "stderr"
                return try values(report)
            case "diagnostic.releaseWindows":
                guard pipelineEnabled, obstacleReplayIdentity != nil,
                      let path = ProcessInfo.processInfo.environment["BALLOON_R141_PIPELINE_RELEASE_OBSTACLES"] else {
                    throw IPCError("Release-map observation input not configured")
                }
                let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
                obstacles = try Self.readRecordedObstacles(bytes)
                pipelineFixturePhase = "released"
                let receipt: [String: Any] = ["event": "pipeline-recorded-window-release",
                    "hostTime": CACurrentMediaTime(), "tick": current()?.metadata.tick ?? -1,
                    "path": path, "sha256": R141OwnedSession.digest(bytes)]
                log(receipt)
                return try values(receipt)
            // Workflow 5 fixture: headless only (a Finder launch has no headless argument), compiled into the same binary.
            case "txnFixtureRefusal":
                guard LiquidReleaseBootstrap.isHeadless else { throw IPCError("Fixture is headless only") }
                guard let f = current(), !f.metadata.balloons.isEmpty else { throw IPCError("No balloon to refuse") }
                let wanted = args["bodyID"]?.intValue
                guard let target = wanted ?? f.metadata.balloons.first?.id,
                      f.metadata.balloons.contains(where: { $0.id == target }) else { throw IPCError("Unknown bodyID") }
                world.txnFixtureRefusal = (bodyID: target, reason: "workflow5-headless-fixture")
                return ["armed": .bool(true), "bodyID": .number(Double(target))]
            case "diagnosticStep":
                guard paused else { throw IPCError("Diagnostic step requires paused candidate") }
                paused=false
                advance(pressureFixtureStep: true)
                paused=true;revokePressureOnQueue()
                return try values(state(event:command))
            case "mixedContact":
                guard usesMixedScene, paused, let f=current(), f.metadata.balloons.count==2,
                      let di=f.metadata.balloons.firstIndex(where:{$0.shape == .donut}),
                      let ri=f.metadata.balloons.firstIndex(where:{$0.shape == .round}) else { throw IPCError("Mixed scene not ready") }
                let d=f.metadata.balloons[di],r=f.metadata.balloons[ri]
                let cursor=Vector2(x:Double(r.centroid.x),y:Double(r.centroid.y))
                let delta=cursor-Vector2(x:Double(d.centroid.x),y:Double(d.centroid.y))
                guard delta.length>0 else {throw IPCError("Mixed bodies have coincident centers")}
                mixedGesture=MixedGesture(donut:d.id,round:r.id,direction:delta/delta.length,
                    initialSeparation:delta.length,startTime:f.metadata.simTime,releasedAt:nil)
                mixedGesturePhase="approaching"
                pending.append(.dragBegin(id:r.id,worldPoint:cursor))
                return ["queued":.bool(true),"roundID":.number(Double(r.id)),"donutID":.number(Double(d.id)),
                    "cursorSpeedMPS":.number(0.10),"release":.string("first actual mutual balloon contact"),
                    "inflation":.string("unchanged; input/contact fragment")]
            case "mixedTripleContact":
                guard usesTripleMixedScene,paused,let f=current(),f.metadata.balloons.count==3,
                      let d=f.metadata.balloons.first(where:{$0.shape == .donut}) else {throw IPCError("Explicit three-body scene not ready")}
                let center=Vector2(x:Double(d.centroid.x),y:Double(d.centroid.y))
                let rounds=f.metadata.balloons.filter{$0.shape == .round}.sorted {
                    Vector2(x:Double($0.centroid.x),y:Double($0.centroid.y)).distance(to:center)
                        < Vector2(x:Double($1.centroid.x),y:Double($1.centroid.y)).distance(to:center)
                }
                guard rounds.count==2 else {throw IPCError("Explicit three-body scene requires two Round bodies")}
                let inner=rounds[0],outer=rounds[1]
                let cursor=Vector2(x:Double(outer.centroid.x),y:Double(outer.centroid.y)),delta=cursor-center
                guard delta.length>0 else {throw IPCError("Mixed bodies have coincident centers")}
                mixedGesture=nil
                tripleMixedGesture=TripleMixedGesture(donut:d.id,innerRound:inner.id,outerRound:outer.id,
                    direction:delta/delta.length,initialSeparation:delta.length,startTime:f.metadata.simTime,lastCursor:cursor)
                mixedGesturePhase="triple-approaching"
                pending.append(.dragBegin(id:outer.id,worldPoint:cursor))
                return ["queued":.bool(true),"donutID":.number(Double(d.id)),"innerRoundID":.number(Double(inner.id)),
                    "outerRoundID":.number(Double(outer.id)),"cursorSpeedMPS":.number(0.10),
                    "maximumApproachSimSeconds":.number(2.0),"compressionSimSeconds":.number(0.05),
                    "holdSimSeconds":.number(0.10),"releaseSimSeconds":.number(0.20),
                    "contactCondition":.string("all three current body contact counts positive; not an exact pair-identity certificate")]
            case "mixedRelease": pending.append(.dragEnd);mixedGesture=nil;tripleMixedGesture=nil;mixedGesturePhase="manual-release";return ["queued":.bool(true)]
            case "pause":
                requestPausedOnQueue(true)
                return ["paused": .bool(true)]
            case "resume":
                if LiquidReleaseBootstrap.observesProductLoop {
                    guard nativeLoopObservationStarted == nil else { throw IPCError("Hidden loop observation is one-shot per process") }
                    nativeLoopObservationArmed = true
                    nativeLoopObservationStarted = CACurrentMediaTime()
                }
                if pipelineEnabled {
                    let startTick = current()?.metadata.tick ?? -1
                    DispatchQueue.main.async {
                        if !self.pipelineArmed {
                            self.pipelineStartTick = startTick
                            self.pipelineFrames.reserveCapacity(512)
                            self.pipelineArmed = true
                        }
                    }
                }
                requestPausedOnQueue(false); return ["paused": .bool(paused)]
            case "quit": DispatchQueue.main.async { NSApp.terminate(nil) }; return ["quitting": .bool(true)]
            default: throw IPCError("R141 candidate supports ping/list/metrics/add/remove/inflate/deflate/hotkey/menu/save/pause/resume/capture/quit")
            }
        }
    }

    func updatePointerWindows(_ value: PointerWindowSnapshot) {
        precondition(Thread.isMainThread)
        guard !presentationSuspended, layers.updatePointerWindows(value) else { return }
        // Raw point geometry reaches input without waiting behind a World step.
        refreshOwnedPointerCapture()
    }

    private func refreshOwnedPointerCapture() {
        guard !presentationSuspended else { return }
        // The owned runtime bypasses AppDelegate.frameTick. Refresh this state
        // without waiting on the physics queue (IPC may synchronously call main).
        frameLock.lock()
        let currentPointerWindows = pointerWindows
        let currentMappingReady = pointerMappingReady
        frameLock.unlock()
        layers.windows = currentPointerWindows
        layers.pointerMappingReady = currentMappingReady
        layers.r141UpdatePointerCapture()
    }

    private static var defaultRenderRequiresOffscreen: Bool {
        return LiquidReleaseBootstrap.isHeadless
    }
    private static func presentationIndices(_ frame: OwnedWorldFrame,
                                            hiding restoredRetirements: Set<BalloonID>) -> [Int] {
        (0..<frame.drawableCount).filter { !restoredRetirements.contains(frame.metadata.balloons[$0].id) }
    }

    private func renderLatest(requireOffscreen: Bool = R141OwnedAppRuntime.defaultRenderRequiresOffscreen,
                              allowSuspendedInitialFrame: Bool = false,
                              retainedDesktopPublication: RenderPublication? = nil) throws {
        layers.tickFuturePressure() // before unchanged-frame returns
        let pipelineCallback = pipelineEnabled ? CACurrentMediaTime() : 0
        if pipelineEnabled && pipelineArmed && !pipelineClosed { pipelineRenderCalls += 1 }
        guard !presentationSuspended || allowSuspendedInitialFrame else {
            if pipelineEnabled && pipelineArmed && !pipelineClosed { pipelineSuspendedSkips += 1 }
            return
        }
        if let fixed = fixedScreenViewport,
           layers.r141PreviewDiagnostics()["visible"] as? Bool == true {
            let screen = NSScreen.screens.first { Int(displays.displayID(of: $0)) == fixed.displayID }
            if screen?.frame != fixed.screenFrame || screen.map({ Double($0.backingScaleFactor) }) != fixed.backingScale {
                layers.r141HidePreview(); onProductUI?(false)
                log(["event": "fixed-screen-hidden", "reason": "physical display geometry changed; show again after mapping is current"])
            }
        }
        refreshOwnedPointerCapture()
        guard let pair = retainedDesktopPublication ?? currentForRender(), let renderer = layers.renderer else { return }
        // Expiry and host invalidation are checked even if the physics tick did
        // not advance. No render-time refresh of the source sample timestamp.
        let now=ProcessInfo.processInfo.systemUptime
        renderer.pressureVisualHeightRequests = pair.3.map { pressureCancellationClock.isCurrent($0) } == true
            ? pair.2.filter { $0.value.uniform(now:now) != .zero } : [:]
        let pressureUniforms=renderer.pressureVisualHeightRequests.mapValues { $0.uniform(now:now) }
        renderer.sharedWetSealVertexIndices = pair.5
        let frame = pair.0
        let nativeDesktopRendering = layers.nativeDesktopVisible && !requireOffscreen
        let newDesktopGeneration = nativeDesktopRendering && lastDesktopPublication?.7 != pair.7
        // An offscreen capture may already have recorded this tick without presenting it.
        let newDesktopTick = nativeDesktopRendering && lastDesktopPublication?.0.metadata.tick != frame.metadata.tick
        let ropeOwnerChanged = pair.connectionScope !== drawnConnectionState.scope
            && (!frame.metadata.connections.isEmpty || drawnConnectionState.snapshot?.connections.isEmpty == false)
        guard newDesktopGeneration || newDesktopTick || frame.metadata.tick != lastRenderedTick || ropeOwnerChanged ||
              pair.7 != lastRenderedPublicationGeneration || pressureUniforms != lastRenderedPressureUniforms else {
            if pipelineEnabled && pipelineArmed && !pipelineClosed { pipelineSameTickSkips += 1 }
            return
        }
        let pipelineBegin = pipelineEnabled ? CACurrentMediaTime() : 0
        let preparationStarted = ProcessInfo.processInfo.systemUptime
        let visibleIndices = Self.presentationIndices(frame, hiding: pair.hiddenRetirements)
        var balloons: [BalloonSnapshot] = [], geometry: [BalloonID: R141OwnedRenderGeometry] = [:]
        for i in visibleIndices {
            var raw = frame.metadata.balloons[i]
            // The dictionary was captured under the same publication lock as frame.
            // Missing rows clear the future wet surface, never infer regional stock.
            raw.liquidSurfaces = pair.4[raw.id]
            if !frame.isOwnedDrawable(i) { balloons.append(raw); continue }
            let data = try frame.renderData(at: i)
            let boundary = data.physicalBoundary.map { SIMD2(Float($0.x), Float($0.y)) }
            var b = BalloonSnapshot(id: raw.id, shape: raw.shape, color: raw.color, layer: raw.layer,
                vertices: boundary, loopSizes: data.loopSizes, lambdaPerVertex: Array(data.logicalLambda.prefix(boundary.count)), regionShape: raw.regionShape,
                nozzle: raw.nozzle, contactNormals: raw.contactNormals, isSelected: raw.isSelected, isGrabbed: raw.isGrabbed,
                isPinned: raw.isPinned, isAutoInflating: raw.isAutoInflating, pressureDeltaPa: raw.pressureDeltaPa,
                totalMoles: raw.totalMoles, fillRatio: raw.fillRatio, dominantSpecies: raw.dominantSpecies, centroid: raw.centroid, decor: raw.decor)
            b.layerIsExplicit = raw.layerIsExplicit
            b.liquidSurfaces = raw.liquidSurfaces
            geometry[b.id] = try R141OwnedRenderGeometry(data: data, snapshot: b, asset: asset, device: renderer.device, diagnostic: renderDiagnostic)
            balloons.append(b)
        }
        if !nativeDesktopRendering {
        if let locked=fixedCaptureCamera { camera=locked }
        else if let locked=pressureFixtureCamera { camera=locked }
        else if let fixed = fixedScreenViewport { camera = (fixed.origin, fixed.size) }
        if fixedCaptureCamera == nil, pressureFixtureCamera == nil, fixedScreenViewport == nil, camera == nil, balloons.count > 1 {
            let p = visibleIndices.flatMap { frame.physicalBoundary($0) }
            if !p.isEmpty {
                let x=p.map(\.x),y=p.map(\.y),side=max(x.max()!-x.min()!,y.max()!-y.min()!)*1.5
                camera=(Vector2(x:(x.min()!+x.max()!)/2-side/2,y:(y.min()!+y.max()!)/2-side/2),Vector2(x:side,y:side))
            }
        }
        if fixedCaptureCamera == nil, pressureFixtureCamera == nil, fixedScreenViewport == nil, camera == nil, let b = balloons.first {
            let maxPoints = asset.keyframes.max
            let span = max((maxPoints.map(\.x).max() ?? 0) - (maxPoints.map(\.x).min() ?? 0), (maxPoints.map(\.y).max() ?? 0) - (maxPoints.map(\.y).min() ?? 0)) * 1.35
            camera = (Vector2(x: Double(b.centroid.x) - span / 2, y: Double(b.centroid.y) - span / 2), Vector2(x: span, y: span))
        }
        // An empty product state is valid. Offscreen verification still clears
        // and renders it using the selected display's real World bounds.
        if camera == nil, let region = displays.regions.first?.frame {
            camera = (Vector2(x: region.minX, y: region.minY),
                      Vector2(x: region.width, y: region.height))
        }
        // Keep bodies created through the product entry visible in world units.
        if fixedCaptureCamera == nil, pressureFixtureCamera == nil, fixedScreenViewport == nil, balloons.count > 1, let fixed=camera {
            let p = visibleIndices.flatMap { frame.physicalBoundary($0) }
            if !p.isEmpty {
                let x=p.map(\.x),y=p.map(\.y)
                // View only: keep both actual bodies visible as one inflates.
                // Grow the common world-unit span, never resize a physical body.
                let side=max(max(fixed.1.x,fixed.1.y),max(x.max()!-x.min()!,y.max()!-y.min()!)*1.12)
                camera=(Vector2(x:(x.min()!+x.max()!)/2-side/2,
                    y:(y.min()!+y.max()!)/2-side/2),Vector2(x:side,y:side))
            }
        }
        guard let camera else { return }
        layers.r141OffscreenTarget = (texture, camera.0, camera.1)
        } else { layers.r141OffscreenTarget = nil }
        renderer.r141OwnedGeometry = geometry
        let m = frame.metadata
        let snapshot = WorldSnapshot(tick: m.tick, simTime: m.simTime, balloons: balloons, connections: m.connections, sharedNozzleNodes: m.sharedNozzleNodes,
            isPaused: m.isPaused, effectiveTimeScale: m.effectiveTimeScale, stepDuration: m.stepDuration)
        onSnapshot?(snapshot)
        let drawStarted = ProcessInfo.processInfo.systemUptime
        let pipelineDrawBegin = pipelineEnabled ? CACurrentMediaTime() : 0
        // Desktop frame equality does not include the shader's pressure field.
        if nativeDesktopRendering && pressureUniforms != lastRenderedPressureUniforms {
            layers.invalidateFrameCache()
        }
        layers.render(snapshot, displays: displays, requireOffscreen: requireOffscreen)
        geometryMS.append((drawStarted - preparationStarted) * 1000)
        renderMS.append((ProcessInfo.processInfo.systemUptime - drawStarted) * 1000)
        if renderer.lastGPUSeconds > 0 { gpuMS.append(renderer.lastGPUSeconds * 1000) }
        if renderMS.count > 2048 { geometryMS.removeFirst(1024); renderMS.removeFirst(1024); gpuMS = Array(gpuMS.suffix(1024)) }
        guard layers.r141LastRenderSucceeded else { throw IPCError("Live LayerManager/renderer draw failed") }
        let ropeCaptureChanged = nativeDesktopRendering
            && (drawnConnectionState.snapshot?.connections ?? []) != snapshot.connections
        if nativeDesktopRendering || !layers.nativeDesktopVisible {
            drawnConnectionState = .init(snapshot: snapshot, scope: pair.connectionScope)
        }
        lastRenderedTick = m.tick; lastRenderedPressureUniforms=pressureUniforms; renderedFrames += 1
        lastRenderedFrame = frame; lastRenderedPublicationGeneration = pair.7
        if nativeDesktopRendering {
            let becameEmpty = frame.metadata.balloons.isEmpty && lastDesktopPublication?.0.metadata.balloons.isEmpty != true
            lastDesktopPublication = pair
            if newDesktopGeneration || ropeOwnerChanged || ropeCaptureChanged { refreshOwnedPointerCapture() }
            if becameEmpty { DispatchQueue.main.async { [weak self] in self?.onBalloonPowerTransition?() } }
        }
        recordPipeline(frame: frame, stamp: pair.1, callback: pipelineCallback,
            begin: pipelineBegin, draw: pipelineDrawBegin, renderer: renderer)
    }
    private func timingFields() -> [String: Any] {
        func summary(_ values: [Double]) -> [String: Any] {
            let v = values.sorted()
            return ["samples": v.count, "medianMS": v.isEmpty ? 0 : v[v.count / 2], "p95MS": v.isEmpty ? 0 : v[min(v.count - 1, Int(Double(v.count) * 0.95))]]
        }
        let presentation = layers.nativeDesktopDiagnostics()
        var report: [String: Any] = ["ownedGeometryPreparation": summary(geometryMS), "nativeRenderIncludingGPUWait": summary(renderMS), "nativeGPU": summary(gpuMS), "visibleOverlay": presentation,
                "renderSubmissionPolicy": "timerVisibleOnly_captureSynchronousOffscreen",
                "nativeRenderTimingScope": "CPU render call duration; GPU completion wait only on offscreen path",
                "nativeGPUTimingScope": "latest completed command buffer; not necessarily this visible submission"]
        // The owned metrics route bypasses AppDelegate.runIPC(metrics). Export
        // its existing per-surface presentation meters, not legacy World2 rates.
        // This only reads meters; it never enables diagnostics or renders a frame.
        let now = CACurrentMediaTime()
        let cadence = FrameCadenceDiagnosticsSnapshot(enabled: FrameCadenceDiagnostics.enabled,
            sampledHostTime: now, environmentVariable: FrameCadenceDiagnostics.environmentVariable,
            surfaces: FrameCadenceDiagnostics.enabled ? layers.presentationCadenceDiagnostics(now: now) : [],
            physics: nil)
        do {
            report["frameCadence"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(cadence))
        } catch {
            report["frameCadenceReadError"] = String(describing: error)
        }
        report["frameCadenceScope"] = "Independent native surface presentedTime windows; never sum surface rates. No owned physics cadence or whole-App acceptance implied."
        return report
    }
    private func writeCaptureTexture(_ name:String) throws -> URL {
        let width = texture.width, height = texture.height
        var bgra = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bgra, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        var rgba = bgra
        for i in stride(from: 0, to: bgra.count, by: 4) {
            let a = Int(bgra[i + 3]); rgba[i] = a == 0 ? 0 : UInt8(min(255, Int(bgra[i + 2]) * 255 / a)); rgba[i + 2] = a == 0 ? 0 : UInt8(min(255, Int(bgra[i]) * 255 / a)); rgba[i + 1] = a == 0 ? 0 : UInt8(min(255, Int(bgra[i + 1]) * 255 / a))
        }
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let url = Self.output.appendingPathComponent(name + ".png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw IPCError("PNG write failed") }
        return url
    }
    /// Render a saved Donut physical/material frame through the native renderer.
    /// This is a one-body drawing fixture, not a World restore or advancement.
    private func captureRenderReplay(_ name:String,meshPath:String,columns:Int,diagnostic:String) throws -> [String:IPCValue] {
        guard let renderer=layers.renderer,
              let row=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:meshPath))) as? [String:Any],
              row["shape"] as? String == "donut",let sourceTick=row["tick"] as? Int,
              let rawBoundary=row["physicalPositions"] as? [[Double]],
              let rawLambda=row["logicalMechanicalLambda"] as? [Double],
              let rawOptical=row["logicalOpticalMembraneStretch"] as? [Double],
              let rawShape=row["regionShape"] as? [Double],
              let origin=row["cameraOrigin"] as? [Double],let size=row["cameraSize"] as? [Double],
              origin.count==2,size.count==2,size.allSatisfy({$0.isFinite && $0>0}),
              origin.allSatisfy({$0.isFinite}),rawBoundary.count==asset.vertexCount,
              rawBoundary.allSatisfy({$0.count==2 && $0.allSatisfy(\.isFinite)}),
              rawLambda.count>=rawBoundary.count,rawOptical.count>=rawBoundary.count,rawShape.count>=rawBoundary.count
        else {throw IPCError("Recorded Donut render fields missing")}
        let n=rawBoundary.count,boundary=rawBoundary.map {Vector2(x:$0[0],y:$0[1])}
        let rebuilt=try CurrentContourRenderData.rebuildingRecordedBoundary(boundary:boundary,asset:asset,
            boundaryLambda:rawLambda.prefix(n).map(Float.init),boundaryOptical:rawOptical.prefix(n).map(Float.init),
            boundaryShape:rawShape.prefix(n).map(Float.init),horizontalSubdivisions:columns)
        var vertices=rebuilt.renderVertices
        if diagnostic=="zero-normal" {for i in vertices.indices {vertices[i].inPlaneNormal = .zero}}
        let geometry=try R141OwnedRenderGeometry(replayVertices:vertices,triangles:rebuilt.triangles,
            physicalBoundary:boundary.map {SIMD2(Float($0.x),Float($0.y))},loopSizes:asset.loops.map(\.count),device:renderer.device)
        let center=boundary.reduce(Vector2.zero,+)/Double(n),id=(row["bodyID"] as? Int) ?? 1
        let snapshot=BalloonSnapshot(id:id,shape:.donut,color:.ice,layer:.normal,
            vertices:boundary.map {SIMD2(Float($0.x),Float($0.y))},loopSizes:asset.loops.map(\.count),
            lambdaPerVertex:rawLambda.prefix(n).map(Float.init),regionShape:[],
            nozzle:NozzleSnapshot(base:.zero,axis:SIMD2(0,1),isTied:false,lipWidth:0),contactNormals:[],
            isSelected:false,isGrabbed:false,isPinned:false,isAutoInflating:false,
            pressureDeltaPa:0,totalMoles:0,fillRatio:0,dominantSpecies:.air,
            centroid:SIMD2(Float(center.x),Float(center.y)))
        let savedGeometry=renderer.r141OwnedGeometry,savedLighting=renderer.lightingGain,savedSpecular=renderer.specularGain
        defer {
            renderer.r141OwnedGeometry=savedGeometry
            renderer.lightingGain=savedLighting;renderer.specularGain=savedSpecular
            lastRenderedTick = -1
            try? renderLatest()
        }
        renderer.r141OwnedGeometry=[id:geometry]
        if diagnostic=="unlit" {renderer.lightingGain=0;renderer.specularGain=0}
        let before=queue.sync {state(event:"render-replay-before")}
        let started=ProcessInfo.processInfo.systemUptime
        guard renderer.render(texture:texture,balloons:[snapshot],windows:[],
            origin:Vector2(x:origin[0],y:origin[1]),sizeMeters:Vector2(x:size[0],y:size[1]))
        else {throw IPCError("Native render replay failed")}
        let duration=(ProcessInfo.processInfo.systemUptime-started)*1000,url=try writeCaptureTexture(name)
        var report=queue.sync {state(event:"capture-render-replay")}
        report["image"]=url.path;report["sourceMesh"]=meshPath;report["sourceTick"]=sourceTick
        report["renderOnlyReconstruction"]=true;report["horizontalSubdivisions"]=columns
        report["sourceFields"]="recorded physical boundary and boundary material fields + accepted asset MVC/UV/distance; source atlas reconstructed"
        report["scope"]="single Donut native drawing; ice material; no neighbor lights/nozzle decorations; not World restore"
        report["worldTickBefore"]=before["tick"];report["worldStepSamplesBefore"]=before["worldStepSamples"]
        report["diagnostic"]=diagnostic;report["replayNativeIncludingGPUWaitMS"]=duration
        report["replayNativeGPUMS"]=renderer.lastGPUSeconds*1000
        report["replayVertexCount"]=vertices.count;report["replayTriangleCount"]=rebuilt.triangles.count
        report["cameraOrigin"]=origin;report["cameraSize"]=size
        let mesh:[String:Any]=["sourceTick":sourceTick,"renderOnlyReconstruction":true,
            "positions":vertices.map {[Double($0.position.x),Double($0.position.y)]},
            "triangles":rebuilt.triangles,"uv":vertices.map {[Double($0.uv.x),Double($0.uv.y)]},
            "optical":vertices.map {Double($0.lambda)},"boundaryDistance":vertices.map {Double($0.boundaryDistance)},
            "inPlaneNormal":vertices.map {[Double($0.inPlaneNormal.x),Double($0.inPlaneNormal.y)]},
            "loopSizes":asset.loops.map(\.count),"cameraOrigin":origin,"cameraSize":size]
        let meshURL=Self.output.appendingPathComponent(name+"-mesh.json")
        try JSONSerialization.data(withJSONObject:mesh,options:[.sortedKeys]).write(to:meshURL)
        report["mesh"]=meshURL.path
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys])
            .write(to:Self.output.appendingPathComponent(name+".json"))
        return try values(report)
    }

    private func capture(_ name: String, diagnostic: String? = nil) throws -> [String: IPCValue] {
        queue.sync { drainWetPublicationsOnQueue() }
        guard let renderer = layers.renderer else { throw IPCError("Renderer unavailable") }
        let savedLighting = renderer.lightingGain, savedSpecular = renderer.specularGain
        let savedSharedWetPlane = renderer.sharedWetPlaneEnabled
        if diagnostic == "legacy-wet-regions" { renderer.sharedWetPlaneEnabled = false }
        if let diagnostic {
            renderDiagnostic = diagnostic
            if diagnostic == "unlit" { renderer.lightingGain = 0; renderer.specularGain = 0 }
            lastRenderedTick = -1
        }
        defer {
            renderDiagnostic = "baseline"
            renderer.lightingGain = savedLighting; renderer.specularGain = savedSpecular
            renderer.sharedWetPlaneEnabled = savedSharedWetPlane
            // Diagnostic capture is offscreen/paused. Restore production buffers;
            // no World step or persistent material setting is changed.
            if diagnostic != nil { lastRenderedTick = -1; try? renderLatest() }
        }
        // A visible-only Timer frame may have this tick without updating the
        // capture texture. Always produce a fresh synchronous offscreen frame
        // for this explicit request, including repeated captures of one tick.
        lastRenderedTick = -1
        try renderLatest(requireOffscreen: true)
        guard lastRenderedTick >= 0 else { throw IPCError("No rendered frame") }
        let url = try writeCaptureTexture(name)
        var report = queue.sync { state(event: "capture") }
        report.merge(timingFields()) { _, b in b }
        report["image"] = url.path; report["renderedTick"] = lastRenderedTick; report["renderedFrames"] = renderedFrames
        if let diagnostic {
            report["diagnostic"] = diagnostic
            if diagnostic == "baseline", let frame = lastRenderedFrame {
                // Export the actual owned GPU fields in a mixed frame too.
                // Reference bodies keep their own renderer; never claim their
                // physical boundary alone is a complete rendered mesh.
                var meshReports: [[String: Any]] = []
                for i in 0..<frame.drawableCount where frame.isOwnedDrawable(i) {
                    let data = try frame.renderData(at: i), body = frame.metadata.balloons[i], id = body.id
                    guard let vertices = renderer.r141OwnedGeometry[id]?.geometry.vertices else { throw IPCError("Current renderer data unavailable") }
                    let mesh: [String: Any] = ["tick": frame.metadata.tick, "bodyID": id,
                        "shape": body.shape.rawValue, "backend": "ownedProduction", "diagnostic": "baseline",
                        "triangles": data.triangles, "drawToLogical": data.drawToLogical, "loopSizes": data.loopSizes,
                        "physicalPositions": frame.physicalBoundary(i).map { [$0.x, $0.y] },
                        "rawPositions": data.worldVertices.map { [$0.x, $0.y] },
                        "positions": vertices.map { [Double($0.position.x), Double($0.position.y)] },
                        "uv": vertices.map { [Double($0.uv.x), Double($0.uv.y)] },
                        "optical": vertices.map { Double($0.lambda) },
                        "boundaryDistance": vertices.map { Double($0.boundaryDistance) },
                        "inPlaneNormal": vertices.map { [Double($0.inPlaneNormal.x), Double($0.inPlaneNormal.y)] },
                        "regionShape": vertices.map { Double($0.regionShape) },
                        "logicalMechanicalLambda": data.logicalLambda,
                        "logicalOpticalMembraneStretch": data.logicalOpticalMembraneStretch,
                        "cameraOrigin": camera.map { [$0.0.x, $0.0.y] } ?? [],
                        "cameraSize": camera.map { [$0.1.x, $0.1.y] } ?? []]
                    let suffix = frame.drawableCount == 1 ? "-mesh.json" : "-body-" + String(id) + "-mesh.json"
                    let meshURL = Self.output.appendingPathComponent(name + suffix)
                    try JSONSerialization.data(withJSONObject: mesh, options: [.sortedKeys]).write(to: meshURL)
                    meshReports.append(["bodyID": id, "shape": body.shape.rawValue, "mesh": meshURL.path])
                    if frame.drawableCount == 1 { report["mesh"] = meshURL.path }
                }
                if !meshReports.isEmpty { report["meshes"] = meshReports }
            }
        }
        if let frame=current(), usesMixedScene {
            report["obstacles"] = queue.sync {obstacleValues()}
            let bodies=frame.metadata.balloons.indices.map { i -> [String:Any] in
                ["id":frame.metadata.balloons[i].id,"shape":frame.metadata.balloons[i].shape.rawValue,
                 "backend":frame.isOwnedDrawable(i) ? "ownedProduction" : "reference",
                 "positions":frame.physicalBoundary(i).map{[$0.x,$0.y]},
                 "contactNormals":frame.metadata.balloons[i].contactNormals.map { c in
                     ["vertex":c.vertex,"normal":[Double(c.normal.x),Double(c.normal.y)],"windowID":c.windowID as Any? ?? NSNull()] as [String:Any]
                 }]
            }
            let url=Self.output.appendingPathComponent(name+"-bodies.json")
            try JSONSerialization.data(withJSONObject:bodies,options:[.sortedKeys]).write(to:url)
            report["bodyData"]=url.path
        }
        if let pair=currentForRender(), pair.0.metadata.tick == lastRenderedTick {
            report["sharedWetSurfaceTick"] = pair.0.metadata.tick
            report["sharedWetExactAccepted"] = Self.wetCaptureRows(pair.observation)
            report["sharedWetPlaneEnabled"] = renderer.sharedWetPlaneEnabled
            report["sharedWetSurfaces"] = Dictionary(uniqueKeysWithValues: pair.4.map { id,surfaces in
                (String(id),surfaces.map { surface -> [String:Any] in
                    ["region":surface.region,"origin":[surface.origin.x,surface.origin.y],
                     "normal":[surface.normal.x,surface.normal.y],"waveAmplitude":surface.waveAmplitude,
                     "waveLength":surface.waveLength,"fillFraction":surface.fillFraction]
                })
            })
        }
        report["cameraOrigin"] = camera.map { [$0.0.x, $0.0.y] }; report["cameraSize"] = camera.map { [$0.1.x, $0.1.y] }
        report["viewMode"] = fixedScreenViewport == nil ? "preview" : "fixed-screen"
        report["capturePixels"] = [texture.width, texture.height]
        report["fixedCameraLocked"] = fixedCaptureCamera != nil
        if let fixed = fixedScreenViewport { report["fixedDisplayID"] = fixed.displayID }
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: Self.output.appendingPathComponent(name + ".json"))
        return try values(report)
    }
    private func log(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        FileHandle.standardError.write(data); FileHandle.standardError.write(Data("\n".utf8))
    }
}

// BEGIN R141_FIXED_SCREEN_VIEWPORT
/// One physical display mapped to the same World region, with an anchored camera.
/// Body bounds never affect this mapping or the rectangular capture dimensions.
struct R141FixedScreenViewport {
    let displayID: Int
    let screenFrame: NSRect
    let origin: Vector2
    let size: Vector2
    let pixelWidth: Int
    let pixelHeight: Int
    let backingScale: Double

    init?(displayID: Int, screenFrame: NSRect, worldRect: BoardRect, backingScale: Double) {
        let values = [Double(screenFrame.minX), Double(screenFrame.minY), Double(screenFrame.width),
                      Double(screenFrame.height), worldRect.minX, worldRect.minY, worldRect.width,
                      worldRect.height, backingScale]
        guard values.allSatisfy({ $0.isFinite }), screenFrame.width > 0, screenFrame.height > 0,
              worldRect.width > 0, worldRect.height > 0, backingScale > 0 else { return nil }
        let width = (Double(screenFrame.width) * backingScale).rounded()
        let height = (Double(screenFrame.height) * backingScale).rounded()
        guard width >= 1, height >= 1, width < Double(Int.max), height < Double(Int.max) else { return nil }
        self.displayID = displayID; self.screenFrame = screenFrame
        self.backingScale = backingScale
        origin = Vector2(x: worldRect.minX, y: worldRect.minY)
        size = Vector2(x: worldRect.width, y: worldRect.height)
        pixelWidth = Int(width); pixelHeight = Int(height)
    }

    func worldPoint(_ point: NSPoint) -> Vector2 {
        Vector2(x: origin.x + Double((point.x - screenFrame.minX) / screenFrame.width) * size.x,
                y: origin.y + Double((point.y - screenFrame.minY) / screenFrame.height) * size.y)
    }
}
// END R141_FIXED_SCREEN_VIEWPORT

struct R141OwnedRenderGeometry {
    let geometry: BalloonRenderer.PreparedGeometry
    let indexBuffer: MTLBuffer
    let indexCount: Int
    init(replayVertices:[BalloonMeshBuffers.Vertex],triangles:[[Int]],physicalBoundary:[SIMD2<Float>],loopSizes:[Int],device:MTLDevice) throws {
        let indices=triangles.flatMap {$0.map(UInt32.init)}
        guard let buffer=device.makeBuffer(bytes:indices,length:indices.count*MemoryLayout<UInt32>.stride,options:.storageModeShared)
        else {throw IPCError("Replay index buffer allocation")}
        indexBuffer=buffer;indexCount=indices.count
        geometry = .init(vertices:replayVertices,physicalBoundary:physicalBoundary,
            outlineVertices:physicalBoundary,outlineLoopSizes:loopSizes)
    }
    init(data: OwnedDrawableRenderData, snapshot: BalloonSnapshot, asset: BalloonMeshAsset, device: MTLDevice, diagnostic: String = "baseline") throws {
        let positions = R140MouthEdgeRendererAdjustment.positions(shapeName: asset.shape, loopSizes: data.loopSizes,
            drawToLogical: data.drawToLogical, localVertices: data.localVertices, triangles: data.triangles, source: data.worldVertices)
        let constantOptical: Float = diagnostic == "uniform-optical"
            ? data.logicalOpticalMembraneStretch.sorted()[data.logicalOpticalMembraneStretch.count / 2] : 1
        // A distance-field medial axis has opposing incident gradients. Do not
        // amplify their nearly-cancelled sum into an arbitrary unit vector.
        // This optional render-only candidate keeps magnitude as coherence.
        // Field diagnostics retain production normals; only the explicit
        // legacy mode changes their source. zero-normal is applied below.
        let usesCoherentNormals = diagnostic != "legacy-normal"
        let transportedNormals: [SIMD2<Float>]? = data.logicalInPlaneNormals?.count == data.logicalUV.count
            ? data.logicalInPlaneNormals : nil
        // The transported baseline field makes the old asset buffer unnecessary.
        // Keep the original buffer and estimator for legacy/diagnostic payloads.
        let baseline: [BalloonMeshBuffers.Vertex] = usesCoherentNormals && transportedNormals != nil
            ? [] : BalloonMeshBuffers.build(snapshot: snapshot, asset: asset, windows: [], indices: []).vertices
        var coherentNormals: [SIMD2<Float>]? = nil
        if transportedNormals == nil && (usesCoherentNormals || data.drawToLogical.contains(where: { !baseline.indices.contains($0) })) {
            var sum = [Vector2](repeating: .zero, count: positions.count)
            var magnitude = [Double](repeating: 0, count: positions.count)
            for t in data.triangles {
                let a = t[0], b = t[1], c = t[2]
                let e1 = positions[b] - positions[a], e2 = positions[c] - positions[a]
                let det = e1.cross(e2)
                guard abs(det) >= 1e-12 else { continue }
                let d1 = Double(data.logicalBoundaryDistance[data.drawToLogical[b]] - data.logicalBoundaryDistance[data.drawToLogical[a]])
                let d2 = Double(data.logicalBoundaryDistance[data.drawToLogical[c]] - data.logicalBoundaryDistance[data.drawToLogical[a]])
                let weight = abs(det) * 0.5
                let contribution = Vector2(x: (d1 * e2.y - d2 * e1.y) / det * weight,
                                           y: (d2 * e1.x - d1 * e2.x) / det * weight)
                for i in t { sum[i] += contribution; magnitude[i] += contribution.length }
            }
            coherentNormals = positions.indices.map { i in
                guard magnitude[i] > 0 else { return .zero }
                return SIMD2(Float(-sum[i].x / magnitude[i]), Float(-sum[i].y / magnitude[i]))
            }
        }
        let vertices = positions.indices.map { i -> BalloonMeshBuffers.Vertex in
            let logical = data.drawToLogical[i], uv = data.logicalUV[logical]
            // Rebuilt owned materials can add logical vertices beyond the old
            // asset buffer. Keep legal legacy reads; new vertices use the same
            // current-geometry normal as baseline instead of indexing past it.
            let legacyNormal = baseline.indices.contains(logical)
                ? baseline[logical].inPlaneNormal : (transportedNormals?[logical] ?? coherentNormals?[i] ?? .zero)
            let normal = usesCoherentNormals
                ? (transportedNormals?[logical] ?? coherentNormals?[i] ?? legacyNormal) : legacyNormal
            return .init(position: SIMD2(Float(positions[i].x), Float(positions[i].y)), uv: SIMD2(Float(uv.x), Float(uv.y)),
                lambda: min(diagnostic == "uniform-optical" ? constantOptical : data.logicalOpticalMembraneStretch[logical], Float(asset.lambdaMax)),
                boundaryDistance: diagnostic == "uniform-distance" ? 0.5 : data.logicalBoundaryDistance[logical],
                regionShape: data.logicalShape[logical], inPlaneNormal: diagnostic == "zero-normal" ? .zero : normal)
        }
        var indices: [UInt32] = []
        indices.reserveCapacity(data.triangles.count * 3)
        for triangle in data.triangles {
            for index in triangle {
                indices.append(UInt32(index))
            }
        }
        guard let buffer = device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt32>.stride, options: .storageModeShared) else { throw IPCError("Owned index buffer allocation") }
        indexBuffer = buffer; indexCount = indices.count
        geometry = .init(vertices: vertices, physicalBoundary: snapshot.vertices, outlineVertices: snapshot.vertices, outlineLoopSizes: data.loopSizes)
    }
}
private func r141Physics(_ s:[String:Any])throws -> PhysicsSettings {
 func d(_ k:String)->Double{(s[k] as! NSNumber).doubleValue};func b(_ k:String)->Bool{s[k] as! Bool}
 var p=PhysicsSettings()
 p.ambientPressure=d("ambientPressure");p.ambientMedium=GasSpecies(rawValue:s["ambientMedium"] as! String)!
 p.gravity=d("gravity");p.softness=d("softness");p.timeScale=d("timeScalePercent")/100
 p.majorChangeTransitionDuration=d("majorChangeTransitionSeconds");p.singlePuffSmoothingDuration=d("singlePuffSmoothingSeconds")
 p.allowOverInflation=b("allowOverInflation");let recovery=d("overInflationRecoverySeconds")
 p.overInflationRecoverySlider=b("overInflationRecoveryEnabled") && recovery>0 ? min(100*0.2/recovery,100):0
 p.overInflationRecoveryLocation=RecoveryLocation(rawValue:s["overInflationRecoveryLocation"] as! String)!
 p.singleInflateVolume=d("singleInflateVolumeML")*1e-6;p.singleDeflateVolume=d("singleDeflateVolumeML")*1e-6
 p.inflatePlacement=GasPlacement(rawValue:s["inflatePlacement"] as! String)!
 p.deflatePlacement=DeflatePlacement(rawValue:s["deflatePlacement"] as! String)!
 p.skinLeakEnabled=b("skinLeakEnabled");p.skinLeakRate=d("skinLeakRateML")*1e-6
 p.nozzleLeakEnabled=b("nozzleLeakEnabled");p.nozzleLeakRate=d("nozzleLeakRateML")*1e-6
 p.autoInflatePlacement=GasPlacement(rawValue:s["autoInflatePlacement"] as! String)!;p.autoInflateRate=d("autoInflateRateML")*1e-6
 p.maxSqueezeSlider=d("maxSqueeze");p.maxAreaDeficitSlider=d("maxAreaDeficit");p.maxBalloonSqueezeSlider=d("maxBalloonSqueeze")
 p.retreatCoverageThreshold=d("retreatCoverage")/100;p.maxFrameDisplacement=d("maxFrameDisplacementMM")*1e-3
 p.retreatBehindEnabled=b("retreatBehindEnabled");p.retreatBehindProbability=d("retreatBehindProbability")
 p.retreatFrontEnabled=b("retreatFrontEnabled");p.retreatFrontProbability=d("retreatFrontProbability")
 p.maxBalloonCount=Int(d("maxBalloonCount"));p.boundaryMode=b("mainDisplayOnly") ? .hard:BoundaryMode(rawValue:s["multiDisplayMode"] as! String)!
 p.balloonFrictionSlider=d("balloonFriction");p.windowFrictionSlider=d("windowFriction")
 p.handRotationOptions=HandRotationOptions(allowRotationWhileMoving:b("allowRotationWhileMoving"),allowSpinWhileGrabbed:b("allowSpinWhileGrabbed"))
 p.balloonSleepOptions=BalloonSleepOptions(enabled:b("balloonSleepEnabled"),stillSeconds:d("balloonSleepAfterSeconds"))
 p.reduceSolverIterationsWhenOverloaded=b("reduceSolverIterationsWhenOverloaded");p.autoTieOnInflate=b("autoTieOnInflate")
 p.shapeSizeScale=s["shapeSizeScale"] as! [String:Double];p.shapeNeckSoftnessDefault=s["shapeNeckSoftnessDefault"] as! [String:Double];p.globalSizeScale=d("globalSizeScale")
 p.latex=try JSONDecoder().decode(LatexProperties.self,from:JSONSerialization.data(withJSONObject:s["latex"]!))
 guard (s["customGases"] as! [Any]).isEmpty,(s["gasMolarMassGramsPerMole"] as! [String:Any]).isEmpty else{throw NSError(domain:"unsupported-nonempty-gas-overrides",code:1)}
 p.surfaceForceNewtons=d("surfaceForceNewtons");p.surfaceForceBoostMultiplier=d("surfaceForceBoostMultiplier")
 p.surfaceForcePatchWidth=d("surfaceForcePatchWidthMM")*1e-3;p.surfaceForceRampSeconds=d("surfaceForceRampSeconds")
 p.surfaceForceMaxDepthFraction=d("surfaceForceMaxDepthFraction");p.surfaceGestureStyle=SurfaceGestureStyle(rawValue:s["surfaceGestureStyle"] as! String)!
 return p
}

