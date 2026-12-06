import Foundation
import BalloonCore

/// Durable library adapter for the SettingsTabs editor; does not activate physics.
final class MaterialCurveSettingsEditor {
    private let currentLibrary: () -> MaterialCurveLibrary
    private let commit: (MaterialCurveLibrary) throws -> Void
    private let backupRoot: URL?
    private let libraryUnreadable: () -> Bool
    let original: MaterialCurveLibrary
    var draft: MaterialCurveEditorDraft
    /// Backup of `original` written before a save replaced an existing curve.
    private(set) var lastBackup: String?
    private var closed = false
    convenience init(store: SettingsStore, curve: MaterialCurveConfiguration) {
        self.init(curve: curve, current: { store.settings.materialCurves },
                  commit: { try store.commitMaterialCurves($0) }, backupRoot: LiquidReleaseBootstrap.dataRoot,
                  libraryUnreadable: { NC7StableCheckpoint.hasUnreadableMaterialCurves })
    }
    /// Store-free seam: tests pass an in-memory library and a temporary backup root.
    init(curve: MaterialCurveConfiguration, current: @escaping () -> MaterialCurveLibrary,
         commit: @escaping (MaterialCurveLibrary) throws -> Void, backupRoot: URL?,
         libraryUnreadable: @escaping () -> Bool = { false }) {
        currentLibrary = current; self.commit = commit; self.backupRoot = backupRoot
        self.libraryUnreadable = libraryUnreadable
        original = current()
        draft = .init(curve)
    }
    func preview(count: Int = 101) throws -> [MaterialPressureSample] {
        guard !closed else { throw MaterialCurveFailure.staleEditor }
        return try draft.pressureSamples(count: count)
    }
    func cancel() { closed = true }
    /// `asNewCurve` saves the draft under a fresh ID and leaves the opened curve untouched.
    func save(applyToFutureBirths: Bool = false, asNewCurve: Bool = false) throws {
        // A stored library this build cannot read is never replaced by a save.
        try MaterialCurveLibraryUnreadable.refuseWriteIfUnreadable(libraryUnreadable())
        guard !closed, currentLibrary() == original else { throw MaterialCurveFailure.staleEditor }
        // Dynamic custom-law callers, cold identity and failure propagation are not
        // accepted yet, including in non-daily candidate builds. Library-only editing remains usable.
        guard !applyToFutureBirths else { throw MaterialCurveFailure.candidateDisabled }
        var curve = try draft.validatedCurve()
        if asNewCurve {
            var id = UUID().uuidString
            while original.configurations.contains(where: { $0.id == id }) { id = UUID().uuidString }
            curve = try MaterialCurveConfiguration(id: id, name: curve.name, maxStretch: curve.maxStretch,
                points: curve.points, pressurePreview: curve.pressurePreview)
        }
        let library = try original.replacing(curve, selectedID: original.selectedID)
        // An edit that overwrites a stored curve keeps the previous library on disk first.
        if let replaced = original.configurations.first(where: { $0.id == curve.id }), replaced != curve {
            lastBackup = MaterialCurveLibraryFile.backup(original, root: backupRoot)
        }
        try commit(library)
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
