#if BALLOON_DONUT_PRODUCT_PREPARATION
/// Construction choice. No per-body hot switching or implicit fallback exists.
public enum RuntimeBackend: Sendable, Equatable { case reference, ownedProduction }

/// Explicit, immutable construction opt-in. Source-only candidate; no runtime
/// acceptance or automatic promotion from the positive-stock c0 behavior.
public enum OwnedDryCyclePolicy: Sendable, Equatable {
    case positiveStockOnly, elasticEmptyV1
    var allowsEmpty: Bool { self == .elasticEmptyV1 }
}
public enum OwnedDryBirthInventory: Sendable, Equatable { case standard, empty }


public enum OwnedRuntimeFailure: Error {
    case unsupportedLegacyAccess
    case unsupportedCommand(String)
    case unsupportedTransition(String)
    case uninstalledOwner
}

/// This bounded slice rejects unavailable command routes before any frame state
/// changes. Acceptance here only means supported syntax; actual gas, material,
/// geometry and drawable checks still run in their normal numerical phases.
package func preflightOwnedRuntimeCommands(_ commands: [WorldCommand], dryCyclePolicy: OwnedDryCyclePolicy = .positiveStockOnly,
    allowsReferenceBirth: ((BalloonShape)->Bool)? = nil, isOwnedBody: ((BalloonID)->Bool)? = nil,
    allowsReferenceResize: ((BalloonID)->Bool)? = nil, allowsReferenceNeckSoftness: ((BalloonID)->Bool)? = nil, allowsWorldGasCatalog: Bool = false) throws {
    for command in commands {
        switch command {
        case .addBalloon(let shape, _, _, _):
            guard shape == .donut || allowsReferenceBirth?(shape) == true else {
                throw OwnedRuntimeFailure.unsupportedCommand("birth_family")
            }
        case .inflate(let id, let mode, _):
            guard isOwnedBody?(id) == false || mode != .toEmpty || dryCyclePolicy.allowsEmpty else {
                throw OwnedRuntimeFailure.unsupportedCommand("empty_exit")
            }
        case .removeBalloon, .setGas, .setNextGas,
             .inflateHoldBegin, .inflateHoldSet, .inflateHoldEnd, .autoInflate,
             .openNozzle, .tieNozzle, .surfaceForceBegin, .surfaceForceMove,
             .surfaceForceSet, .surfaceForceEnd, .grabBegin, .grabMove, .grabEnd,
             .dragBegin, .dragMove, .dragEnd, .setLayer, .setRetreatDisabled,
             .setColor, .setDecor, .setOverloaded, .pause, .resume,
             .selectionChanged:
            break
        case .positionedBirth(let shape, _, _, _):
            guard shape == .donut || allowsReferenceBirth?(shape) == true else {
                throw OwnedRuntimeFailure.unsupportedCommand("birth_family")
            }
        case .ordinaryBeginBirthBatch, .ordinaryCommandFence,
             .ordinaryBeginConnectionBatch, .restoreBalloon:
            throw OwnedRuntimeFailure.unsupportedCommand("alternate_birth_or_restore")
        case .connect, .connectToWindow, .connectToWindowEdge, .disconnect, .disconnectConnection, .reconnectConnectionToWindowEdge:
            break
        case .pin, .unpin, .bindForever:
            throw OwnedRuntimeFailure.unsupportedCommand("attachment_or_connection")
        case .registerMesh(let asset):
            guard allowsReferenceBirth != nil, asset.shape != "donut" else {
                throw OwnedRuntimeFailure.unsupportedCommand("material_or_reference_rebuild")
            }
        case .applySettings(let settings):
            // Existing World.updateSettings retargets the environment and reads
            // ordinary options for both body backends; it does not rebuild bodies.
            // Rigid conversion remains unavailable in this owned model.
            // Ambient gas uses this World's definitions, independently of stock.
            let catalog = allowsWorldGasCatalog && !settings.customGases.isEmpty
                ? WorldGasCatalog(custom: settings.customGases) : nil
            var admitsMedium = GasSpecies.gasSlots.contains(settings.ambientMedium)
            #if BALLOON_SHARED_WET_REFERENCE_FUTURE
            admitsMedium = admitsMedium || settings.ambientMedium == .liquidWater
                || catalog?.index(of: settings.ambientMedium) != nil
            #endif
            #if BALLOON_SHARED_WET_REFERENCE_FUTURE
            let admitsMass = GasSpecies.admitsFixedSlotMolarMassOverrides(settings.gasMolarMass)
            #else
            let admitsMass = settings.gasMolarMass.isEmpty
            #endif
            guard settings.softness.isFinite, settings.softness > 0, settings.softness <= 100,
                  settings.ambientPressure.isFinite, settings.ambientPressure > 0,
                  admitsMedium,
                  settings.gravity.isFinite, settings.timeScale.isFinite, settings.timeScale >= 0,
                  settings.majorChangeTransitionDuration.isFinite, settings.majorChangeTransitionDuration >= 0.5,
                  settings.latex.admittedMaterialReferenceInputs, settings.latex.latexDensity.isFinite, settings.latex.latexDensity > 0, settings.latex.latexMass.isFinite, settings.latex.latexMass > 0, settings.latex.law.admittedMaterialParameters,
                  Ordinary1xSizeContract.admits(scale: settings.sizeScale(for: "donut"), multiplier: 1),
                  settings.neckSoftnessDefault(for: "donut").isFinite,
                  (0...100).contains(settings.neckSoftnessDefault(for: "donut")),
                  (settings.customGases.isEmpty || catalog != nil), admitsMass else {
                throw OwnedRuntimeFailure.unsupportedCommand("owned_settings_transition")
            }
        case .setSizeMultiplier(let id, _):
            guard isOwnedBody?(id) == false || allowsReferenceResize?(id) == true else {
                throw OwnedRuntimeFailure.unsupportedCommand("material_or_reference_rebuild")
            }
        case .setNeckSoftnessOverride(let id, _):
            guard allowsReferenceNeckSoftness?(id) == true else {
                throw OwnedRuntimeFailure.unsupportedCommand("material_or_reference_rebuild")
            }
        }
    }
}
#endif
