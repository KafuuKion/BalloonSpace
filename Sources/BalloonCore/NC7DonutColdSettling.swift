#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Construction-only one-shot authority. No archive or World can mint it.
final class NC7DonutColdSettlingPermit {
    enum Failure: Error { case binding, reentry, stopped, incomplete, physical, observationHook }
    struct Epoch: Equatable {
        let root: ObjectIdentifier
        let generation: UInt64, revision: UInt64
        let incarnation: UUID
        let reference: String
    }
    private let owner: ObjectIdentifier, incarnation: UUID, reference: String, source: String
    private let thread = Thread.current
    private var armed: Epoch?
    private var consumed = false
    fileprivate init(owner: SoftBalloon, source: String) throws {
        let epoch = try owner.donutColdSettlingEpoch()
        guard source == NC7DonutProductPreparationCapabilities.sourceIdentity else { throw Failure.binding }
        self.owner = ObjectIdentifier(owner); incarnation = epoch.incarnation
        reference = epoch.reference; self.source = source
    }
    func validate(owner: SoftBalloon, epoch: Epoch) throws {
        guard thread === Thread.current, self.owner == ObjectIdentifier(owner),
              incarnation == epoch.incarnation, reference == epoch.reference,
              source == NC7DonutProductPreparationCapabilities.sourceIdentity else { throw Failure.binding }
    }
    fileprivate func arm(owner: SoftBalloon, epoch: Epoch, dt: Double) throws {
        try validate(owner: owner, epoch: epoch)
        guard armed == nil else { throw Failure.reentry }
        guard dt.isFinite, dt.bitPattern == PhysicsWorld.substepDuration.bitPattern else { throw Failure.binding }
        armed = epoch; consumed = false
    }
    func consume(owner: SoftBalloon, epoch: Epoch, dt: Double) throws {
        try validate(owner: owner, epoch: epoch)
        guard armed == epoch, !consumed, dt.bitPattern == PhysicsWorld.substepDuration.bitPattern else { throw Failure.binding }
        consumed = true
    }
    fileprivate func close() { armed = nil; consumed = false }
}

/// Owns all tentative state until four existing quiet cold-settling steps succeed.
/// Refused preflight cannot mutate stock/epoch; solver failure permanently closes
/// the session and never returns its possibly changed unpublished pair.
final class NC7DonutColdSettlingSession {
    struct Observation {
        let generation: UInt64
        let positions: [Vector2]
        let inventories: [[UInt64]]
        let completedSteps: Int
    }
    private let body: SoftBalloon, gas: GasNetwork
    private let permit: NC7DonutColdSettlingPermit
    private let recipe: NC7DonutProductBirthRecipe
    private let environment: GasEnvironment, options: SolverOptions
    private let thread = Thread.current
    private let stocks: [[UInt64]]
    private var stopped = false, inProgress = false
    private var completed = 0
    init(recipe: NC7DonutProductBirthRecipe, archive: NC7DonutColdInventoryDraft,
         environment: GasEnvironment, options: SolverOptions, installChart: Bool = false,
         conductanceScale: Double = 1) throws {
        guard SoftBalloon.diagnosticStageHook == nil, SoftBalloon.diagnosticTerminalReplayHook == nil else { throw NC7DonutColdSettlingPermit.Failure.observationHook }
        let pair = try recipe.makeColdSeededUnpublishedPair(archive, environment: environment, options: options,
            installChart: installChart, conductanceScale: conductanceScale)
        try pair.0.sealColdProvenance(reason: "donut-cold-construction-settling")
        let authority = try NC7DonutColdSettlingPermit(owner: pair.0, source: recipe.sourceIdentity)
        try pair.0.installDonutColdSettlingPermit(authority)
        body = pair.0; gas = pair.1; permit = authority; self.recipe = recipe
        self.environment = environment
        var quiet = options; quiet.gravityEnabled = false; quiet.buoyancyEnabled = false
        self.options = quiet; stocks = pair.1.mixtures.map { $0.moles.map(\.bitPattern) }
    }
    private func terminate() {
        stopped = true; permit.close()
        try? body.revokeDonutColdSettlingPermit(permit)
    }
    func observation() throws -> Observation {
        guard thread === Thread.current, !stopped, !inProgress else { throw NC7DonutColdSettlingPermit.Failure.stopped }
        return .init(generation: body.provenanceCommittedGeneration, positions: body.positions,
            inventories: gas.mixtures.map { $0.moles.map(\.bitPattern) }, completedSteps: completed)
    }
    func advance(expectedGeneration: UInt64, dt: Double = PhysicsWorld.substepDuration) throws {
        guard thread === Thread.current, !stopped, !inProgress, completed < 4 else { throw NC7DonutColdSettlingPermit.Failure.stopped }
        guard SoftBalloon.diagnosticStageHook == nil, SoftBalloon.diagnosticTerminalReplayHook == nil else { throw NC7DonutColdSettlingPermit.Failure.observationHook }
        let epoch: NC7DonutColdSettlingPermit.Epoch
        do { epoch = try body.donutColdSettlingEpoch() } catch { terminate(); throw error }
        guard epoch.generation == expectedGeneration else { throw NC7DonutColdSettlingPermit.Failure.binding }
        try permit.arm(owner: body, epoch: epoch, dt: dt)
        inProgress = true
        defer { permit.close(); inProgress = false }
        do {
            try body.substep(dt: dt, env: environment, options: options)
            try body.checkSelectedGasReference(); try gas.checkSelectedDryAdmission()
            _ = try body.donutColdSettlingEpoch()
            guard gas.mixtures.map({ $0.moles.map(\.bitPattern) }) == stocks,
                  body.positions.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
                  body.velocities.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), gas.totalLiquidVolume == 0,
                  body.positions.indices.allSatisfy({ i in
                      body.positions[i].distance(to: body.positions[body.nextVertex[i]]) <= body.law.lambdaMax * body.restEdgeLengths[i] * 0.999
                  }) else { throw NC7DonutColdSettlingPermit.Failure.physical }
            guard case .geometry = recipe.geometry.validateFinalBoundary(body.positions) else { throw NC7DonutColdSettlingPermit.Failure.physical }
            completed += 1
        } catch { terminate(); throw error }
    }
    func finish() throws -> (SoftBalloon, GasNetwork) {
        guard thread === Thread.current, !stopped, !inProgress, completed == 4 else { throw NC7DonutColdSettlingPermit.Failure.incomplete }
        do {
        _ = try body.donutColdSettlingEpoch()
        try body.checkSelectedGasReference(); try gas.checkSelectedDryAdmission()
        guard gas.mixtures.map({ $0.moles.map(\.bitPattern) }) == stocks else { throw NC7DonutColdSettlingPermit.Failure.physical }
        try body.completeDonutFrozenConstruction(rigid: options.localNeckRigidMode)
        try body.revokeDonutColdSettlingPermit(permit)
        body.setUniformVelocity(.zero)
        stopped = true
        return (body, gas)
        } catch { terminate(); throw error }
    }
}
#endif
