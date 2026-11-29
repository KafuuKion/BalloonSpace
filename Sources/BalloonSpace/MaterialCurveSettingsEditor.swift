import Foundation
import BalloonCore

/// Durable library adapter for the SettingsTabs editor; does not activate physics.
final class MaterialCurveSettingsEditor {
    private let store: SettingsStore
    private let original: MaterialCurveLibrary
    var draft: MaterialCurveEditorDraft
    private var closed = false
    init(store: SettingsStore, curve: MaterialCurveConfiguration) {
        self.store = store; original = store.settings.materialCurves
        draft = .init(curve)
    }
    func preview(count: Int = 101) throws -> [MaterialPressureSample] {
        guard !closed else { throw MaterialCurveFailure.staleEditor }
        return try draft.pressureSamples(count: count)
    }
    func cancel() { closed = true }
    func save(applyToFutureBirths: Bool = false) throws {
        guard !closed, store.settings.materialCurves == original else { throw MaterialCurveFailure.staleEditor }
        // Dynamic custom-law callers, cold identity and failure propagation are not
        // accepted yet, including in non-daily candidate builds. Library-only editing remains usable.
        guard !applyToFutureBirths else { throw MaterialCurveFailure.candidateDisabled }
        let curve = try draft.validatedCurve()
        let library = try original.replacing(curve, selectedID: original.selectedID)
        try store.commitMaterialCurves(library)
        closed = true
    }
    static func select(_ id: String?, in store: SettingsStore) throws {
        let current = store.settings.materialCurves
        guard current.selectedID != id else { return }
        let library = try MaterialCurveLibrary(configurations: current.configurations, selectedID: id)
        try store.commitMaterialCurves(library)
    }

    static func restore(_ data: Data, into store: SettingsStore) throws {
        let library = try MaterialCurveLibrary.read(data)
        // Import preserves stored configurations; selection does not activate physics.
        try store.commitMaterialCurves(library)
    }
}
