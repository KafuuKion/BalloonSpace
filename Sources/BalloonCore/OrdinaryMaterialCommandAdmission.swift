import Foundation

/// Expected supported-domain refusal. It precedes frame ownership and all side effects.
public struct OrdinaryMaterialCommandFailure: Error, Equatable, Sendable {
    public let reason: String
    public init(_ reason: String) { self.reason = reason }
}
public enum OrdinaryMaterialCommandAdmission {
    public struct Target {
        public var id: BalloonID
        public var shape: BalloonShape
        public var material: Bool
        public var descriptor: OrdinaryMaterialArchive?
        public var capturedDefault: Double
        public var override: Double?
        public var sizeScale: Double
        public var multiplier: Double
        public var removing: Bool
        public init(id: BalloonID, shape: BalloonShape, material: Bool, capturedDefault: Double,
                    override: Double?, sizeScale: Double, multiplier: Double, removing: Bool = false, descriptor: OrdinaryMaterialArchive? = nil) {
            self.descriptor = descriptor
            self.id=id; self.shape=shape; self.material=material; self.capturedDefault=capturedDefault
            self.override=override; self.sizeScale=sizeScale; self.multiplier=multiplier; self.removing=removing
        }
    }
    public struct Birth {
        public var shape: BalloonShape
        public var material: Bool
        public var descriptor: OrdinaryMaterialArchive?
        public var capturedDefault: Double?
        public var override: Double?
        public var sizeScale: Double?
        public var multiplier: Double
        public init(shape: BalloonShape, material: Bool, capturedDefault: Double?, override: Double?,
                    sizeScale: Double?, multiplier: Double = 1, descriptor: OrdinaryMaterialArchive? = nil) {
            self.descriptor = descriptor
            self.shape=shape; self.material=material; self.capturedDefault=capturedDefault
            self.override=override; self.sizeScale=sizeScale; self.multiplier=multiplier
        }
    }
    public struct State {
        #if BALLOON_DONUT_PRODUCT_PREPARATION
        // Projection policy only; actual World independently derives owner parameters.
        private var donutParameterRecipe: NC7DonutProductBirthRecipe?
        public mutating func admitDonutParameterPolicy(recipe: NC7DonutProductBirthRecipe) throws {
            guard recipe.sourceIdentity == NC7DonutProductPreparationCapabilities.sourceIdentity else {
                throw OrdinaryMaterialCommandFailure("Donut parameter policy source")
            }
            donutParameterRecipe = recipe; materialShapes.insert(.donut)
        }
        fileprivate var hasDonutParameterPolicy: Bool { donutParameterRecipe != nil }
        #endif
        public var settings: PhysicsSettings
        public var currentSoftness: Double
        public var staged: [Birth] = []
        public var stagingBatch: Ordinary1xBirthBatch?
        public var stagingConnectionRevision: UInt64?
        public var stagingInvalid = false
        public var appliedRevision: UInt64 = 0
        public var discardedRevision: UInt64?
        public var targets: [Target]
        public var pending: [Birth]
        public var materialShapes: Set<BalloonShape>
        public var materialDescriptors: [BalloonShape: OrdinaryMaterialArchive]
        public init(settings: PhysicsSettings, targets: [Target], pending: [Birth] = [], materialShapes: Set<BalloonShape>, currentSoftness: Double? = nil, materialDescriptors: [BalloonShape: OrdinaryMaterialArchive] = [:]) {
            self.materialDescriptors = materialDescriptors
            self.settings=settings; self.currentSoftness=currentSoftness ?? settings.softness; self.targets=targets; self.pending=pending; self.materialShapes=materialShapes
        }
    }
    /// Core raw add uses final batch settings. Daily add is normalized in command
    /// order into a positioned request and freezes its explicit birth preferences.
    public static func project(_ commands: [WorldCommand], from original: State,
                               dailyPositionedBirths: Bool = false) throws -> State {
        var state = original
        func settingsAdmitted(_ settings: PhysicsSettings) throws {
            guard settings.softness.isFinite, (0...100).contains(settings.softness), settings.latex.admittedMaterialReferenceInputs, settings.latex.latexDensity.isFinite, settings.latex.latexDensity > 0, settings.latex.latexMass.isFinite, settings.latex.latexMass > 0, settings.latex.law.admittedMaterialParameters else {
                throw OrdinaryMaterialCommandFailure("unsupportedControl: global softness outside ordinary range or initial local material law")
            }
        }
        func neck(_ value: Double, descriptor: OrdinaryMaterialArchive?, shape: BalloonShape, scale: Double, multiplier: Double) throws {
            #if BALLOON_DONUT_PRODUCT_PREPARATION
            if shape == .donut, state.hasDonutParameterPolicy {
                _ = try NC7DonutProductBirthRecipe.Parameters(sizeScale: scale, sizeMultiplier: multiplier, neckDefault: value)
                return
            }
            #endif
            // Boolean-only legacy callers retain neutral admission; never infer v2 from shape.
            guard let descriptor else {
                guard value == 50 else { throw OrdinaryMaterialCommandFailure("unsupportedControl: local neck softness requires an explicit supported policy") }
                return
            }
            #if !BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
            throw OrdinaryMaterialCommandFailure("unsupportedBackend: local material is disabled")
            #else
            do { try descriptor.validate(shape: shape, sizeScale: scale, sizeMultiplier: multiplier, effectiveNeckSoftness: value) }
            catch { throw OrdinaryMaterialCommandFailure("unsupportedIdentity: local neck softness policy or material descriptor") }
            #endif
        }
        for command in commands {
            // Match Core's closed envelope/replay ordering before interpreting controls.
            if let discarded = state.discardedRevision {
                switch command {
                case let .ordinaryCommandFence(revision) where revision == discarded:
                    state.discardedRevision=nil; continue
                case let .ordinaryBeginBirthBatch(batch) where batch.revision > state.appliedRevision
                    && state.stagingBatch == nil && state.stagingConnectionRevision == nil:
                    state.discardedRevision=nil
                case let .ordinaryBeginConnectionBatch(revision, _) where revision > state.appliedRevision
                    && state.stagingBatch == nil && state.stagingConnectionRevision == nil:
                    state.discardedRevision=nil
                case let .ordinaryCommandFence(revision) where revision > state.appliedRevision
                    && state.stagingBatch == nil && state.stagingConnectionRevision == nil:
                    state.discardedRevision=nil
                default: continue
                }
            }
            switch command {
            case let .ordinaryBeginBirthBatch(batch):
                guard batch.revision > state.appliedRevision, state.stagingBatch == nil,
                      state.stagingConnectionRevision == nil else { state.discardedRevision=batch.revision; continue }
                state.stagingBatch=batch; state.staged=[]; state.stagingInvalid=false
            case let .ordinaryBeginConnectionBatch(revision, _):
                guard revision > state.appliedRevision, state.stagingBatch == nil,
                      state.stagingConnectionRevision == nil else { state.discardedRevision=revision; continue }
                state.stagingConnectionRevision=revision
            case let .ordinaryCommandFence(revision):
                guard revision > state.appliedRevision else { continue }
                if let batch=state.stagingBatch, batch.revision != revision { continue }
                if let connection=state.stagingConnectionRevision, connection != revision { continue }
                if let batch=state.stagingBatch {
                    if state.staged.count == batch.requestedCount && !state.stagingInvalid {
                        if batch.replaceAll {
                            state.pending=[]
                            for index in state.targets.indices { state.targets[index].removing=true }
                        }
                        state.pending += state.staged
                    }
                    state.stagingBatch=nil; state.staged=[]; state.stagingInvalid=false
                }
                state.stagingConnectionRevision=nil; state.appliedRevision=revision

            case let .applySettings(value):
                if state.targets.contains(where: { $0.material }) { try settingsAdmitted(value) }
                if value.needsEnvironmentTransition(from: state.settings), value.effectiveTransitionDuration <= 0 {
                    state.currentSoftness=value.softness
                }
                state.settings = value
            case let .setNeckSoftnessOverride(id, value):
                if let value, !value.isFinite { continue } // Core deliberately ignores nonfinite live commands.
                let value = value.map { min(max($0, 0), 100) }
                if let index = state.targets.firstIndex(where: { $0.id == id && !$0.removing }) {
                    if state.targets[index].material { try neck(value ?? state.targets[index].capturedDefault, descriptor: state.targets[index].descriptor, shape: state.targets[index].shape, scale: state.targets[index].sizeScale, multiplier: state.targets[index].multiplier) }
                    state.targets[index].override = value
                }
            case let .setSizeMultiplier(id, value):
                if let index = state.targets.firstIndex(where: { $0.id == id && !$0.removing }), state.targets[index].material {
                    let target = state.targets[index]
                    if !value.isFinite { continue }
                    let value = min(max(value, 0.25), 4)
                    let scale = target.sizeScale / target.multiplier * value
                    try neck(target.override ?? target.capturedDefault, descriptor: target.descriptor, shape: target.shape, scale: scale, multiplier: value)
                    guard Ordinary1xSizeContract.admits(scale: scale, multiplier: value) else {
                        throw OrdinaryMaterialCommandFailure("Unsupported material resize")
                    }
                    state.targets[index].sizeScale=scale; state.targets[index].multiplier=value
                }
            case let .removeBalloon(id):
                if let index=state.targets.firstIndex(where: { $0.id==id }) { state.targets[index].removing=true }
            case let .addBalloon(shape, _, _, count):
                if count > 0 {
                    if state.stagingBatch != nil { state.stagingInvalid=true; continue }
                    state.pending.append(.init(shape: shape, material: state.materialShapes.contains(shape),
                        capturedDefault: dailyPositionedBirths ? state.settings.neckSoftnessDefault(for: shape.rawValue) : nil,
                        override: nil, sizeScale: dailyPositionedBirths ? state.settings.sizeScale(for: shape.rawValue) : nil, descriptor: state.materialDescriptors[shape]))
                }
            case let .positionedBirth(shape, _, _, placement):
                guard placement.position.x.isFinite, placement.position.y.isFinite else {
                    if state.stagingBatch != nil { state.stagingInvalid=true }; continue
                }
                let birth=Birth(shape: shape, material: state.materialShapes.contains(shape),
                    capturedDefault: placement.neckSoftnessDefault, override: nil, sizeScale: placement.sizeScale, descriptor: state.materialDescriptors[shape])
                if state.stagingBatch != nil { state.staged.append(birth) } else { state.pending.append(birth) }
            case let .restoreBalloon(shape, _, _, _, _, _, _, _, _, _, _, override, captured, scale, multiplier, _, descriptor, _):
                if let descriptor {
                    guard let captured, captured.isFinite, (0...100).contains(captured),
                          override.map({ $0.isFinite && (0...100).contains($0) }) ?? true,
                          scale != nil, multiplier != nil else {
                        throw OrdinaryMaterialCommandFailure("unsupportedIdentity: invalid raw material archive controls")
                    }
                    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
                    guard let selected = state.materialDescriptors[shape],
                          descriptor.matchesCurrentRecipe(selected, effectiveSoftness: override ?? captured) else {
                        throw OrdinaryMaterialCommandFailure("unsupportedIdentity: missing or mismatched selected material recipe")
                    }
                    #endif
                }
                let birth=Birth(shape: shape, material: descriptor != nil,
                    capturedDefault: captured, override: override, sizeScale: scale, multiplier: multiplier ?? 1, descriptor: descriptor)
                if state.stagingBatch != nil { state.staged.append(birth) } else { state.pending.append(birth) }
            default: break
            }
        }
        for birth in state.pending + state.staged where birth.material {
            #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
            if let descriptor = birth.descriptor {
                guard let selected = state.materialDescriptors[birth.shape],
                      descriptor.matchesCurrentRecipe(selected, effectiveSoftness: birth.override ?? birth.capturedDefault ?? state.settings.neckSoftnessDefault(for: birth.shape.rawValue)) else {
                    throw OrdinaryMaterialCommandFailure("unsupportedIdentity: missing or mismatched selected material recipe")
                }
            }
            #endif
            for stored in [birth.capturedDefault, birth.override].compactMap({ $0 }) {
                guard stored.isFinite, (0...100).contains(stored) else {
                    throw OrdinaryMaterialCommandFailure("unsupportedIdentity: invalid raw material birth controls")
                }
            }
            try settingsAdmitted(state.settings)
            guard state.currentSoftness.isFinite, (0...100).contains(state.currentSoftness) else {
                throw OrdinaryMaterialCommandFailure("unsupportedControl: current transitioning global softness outside ordinary range")
            }
            try neck(birth.override ?? birth.capturedDefault ?? state.settings.neckSoftnessDefault(for: birth.shape.rawValue), descriptor: birth.descriptor, shape: birth.shape, scale: birth.sizeScale ?? state.settings.sizeScale(for: birth.shape.rawValue) * birth.multiplier, multiplier: birth.multiplier)
            let scale = birth.sizeScale ?? state.settings.sizeScale(for: birth.shape.rawValue) * birth.multiplier
            guard Ordinary1xSizeContract.admits(scale: scale, multiplier: birth.multiplier) else {
                throw OrdinaryMaterialCommandFailure("Unsupported material birth scale")
            }
        }
        return state
    }
}
