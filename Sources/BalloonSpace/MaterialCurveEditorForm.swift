import Foundation
import CryptoKit
import BalloonCore

/// Raw text is local to the editor. Invalid or unfinished input never falls back
/// silently to an older numeric value when Preview or Save is pressed.
struct MaterialCurveEditorForm: Equatable {
    struct Row: Identifiable, Equatable {
        let id: UUID
        var stretch: String
        var tension: String
        init(stretch: Double, tension: Double) {
            id = UUID(); self.stretch = String(stretch); self.tension = String(tension)
        }
    }
    enum InputFailure: Error { case invalidNumber, cannotInsertPoint }
    let id: String
    var name: String
    var maximum: String
    var radius: String
    var ambient: String
    var scale: String
    var rows: [Row]
    private enum PointEdit: Equatable {
        case insert(Row, at: Int)
        case remove(at: Int)
    }
    private var undoPointEdits: [PointEdit] = []
    private var redoPointEdits: [PointEdit] = []

    var canUndoPointEdit: Bool { !undoPointEdits.isEmpty }
    var canRedoPointEdit: Bool { !redoPointEdits.isEmpty }

    init(_ curve: MaterialCurveConfiguration) { self.init(MaterialCurveEditorDraft(curve)) }
    init(_ draft: MaterialCurveEditorDraft) {
        id = draft.id; name = draft.name; maximum = String(draft.maxStretch)
        radius = String(draft.unstretchedRadiusM)
        ambient = String(draft.ambientPressurePa)
        scale = String(draft.tensionScale)
        rows = draft.points.map { Row(stretch: $0.stretch, tension: $0.tensionNPerM) }
    }

    static func example(name: String) throws -> MaterialCurveConfiguration {
        // Explicitly labelled uncalibrated example, not an approximation of the
        // shipping law or a mutation of LatexProperties/calibrated defaults.
        try .init(id: UUID().uuidString, name: name, maxStretch: 2,
                  points: [.init(stretch: 1, tensionNPerM: 0), .init(stretch: 2, tensionNPerM: 100)],
                  pressurePreview: .init(unstretchedRadiusM: 0.035))
    }

    private func number(_ text: String) throws -> Double {
        // Values loaded from a curve are already ASCII; normalize only text
        // that may actually contain full-width input.
        let normalized = text.utf8.allSatisfy { $0 < 128 } ? text
            : (text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text)
        // One decimal separator, matching the material editor's dot/comma input. No grouping separators.
        let decimal = normalized.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(decimal), value.isFinite else {
            throw InputFailure.invalidNumber
        }
        return value
    }

    private func configuration() throws -> MaterialCurveConfiguration {
        let max = try number(maximum)
        let points = try rows.enumerated().map { index, row in
            try MaterialCurvePoint(stretch: index == rows.count - 1 ? max : number(row.stretch),
                                   tensionNPerM: number(row.tension))
        }
        return try MaterialCurveConfiguration(id: id, name: name, maxStretch: max, points: points,
            pressurePreview: .init(unstretchedRadiusM: number(radius),
                                   ambientPressurePa: number(ambient), tensionScale: number(scale)))
    }

    func draft() throws -> MaterialCurveEditorDraft {
        MaterialCurveEditorDraft(try configuration())
    }

    struct Preview {
        let tensionKnots: [MaterialCurvePoint]
        let pressure: [MaterialPressureSample]
        let controlPressure: [UUID: Double]
    }

    func preview() throws -> Preview {
        let curve = try configuration()
        let uniform = try MaterialCurveEditorDraft.pressureSamples(for: curve)
        let sampledStretches = Set(uniform.map(\.stretch))
        // Keep every control knot as well as the existing uniform samples.
        // For linear T on each interval, T/λ is monotone there; any peak
        // or trough lies at a knot and must not be skipped by the plot.
        let knots = try curve.points.filter { !sampledStretches.contains($0.stretch) }
            .map { try curve.pressure($0.stretch) }
        let pressure = (uniform + knots).sorted { $0.stretch < $1.stretch }
        let pressureAtStretch = Dictionary(pressure.map { ($0.stretch, $0.absolutePressurePa) },
                                           uniquingKeysWith: { first, _ in first })
        let controlPressure = Dictionary(uniqueKeysWithValues: zip(rows, curve.points).compactMap { row, point in
            pressureAtStretch[point.stretch].map { (row.id, $0) }
        })
        return Preview(tensionKnots: curve.points, pressure: pressure, controlPressure: controlPressure)
    }

    mutating func insertPoint(after rowID: UUID? = nil) throws -> UUID {
        let curve = try configuration()
        guard rows.count < 4096 else { throw InputFailure.cannotInsertPoint }
        let upper: Int
        if let rowID {
            guard let lower = rows.dropLast().firstIndex(where: { $0.id == rowID }) else {
                throw InputFailure.cannotInsertPoint
            }
            upper = lower + 1
        } else {
            // Keep the toolbar action's default of refining the widest interval.
            upper = (1..<curve.points.count).max {
                curve.points[$0].stretch - curve.points[$0 - 1].stretch <
                curve.points[$1].stretch - curve.points[$1 - 1].stretch
            }!
        }
        let lower = curve.points[upper - 1], higher = curve.points[upper]
        let stretch = lower.stretch + (higher.stretch - lower.stretch) / 2
        guard stretch > lower.stretch, stretch < higher.stretch else { throw InputFailure.cannotInsertPoint }
        let tension = lower.tensionNPerM + (higher.tensionNPerM - lower.tensionNPerM) / 2
        let inserted = Row(stretch: stretch, tension: tension)
        recordPointEdit(.insert(inserted, at: upper))
        return inserted.id
    }

    mutating func removePoint(id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), index > 0, index < rows.count - 1 else { return }
        recordPointEdit(.remove(at: index))
    }

    // Record only row structure, not text edits in the remaining rows.
    private mutating func recordPointEdit(_ edit: PointEdit) {
        let inverse = applyPointEdit(edit).inverse
        undoPointEdits.append(inverse)
        redoPointEdits.removeAll()
    }

    @discardableResult
    mutating func undoPointEdit() -> UUID? {
        guard let edit = undoPointEdits.popLast() else { return nil }
        let applied = applyPointEdit(edit)
        redoPointEdits.append(applied.inverse)
        return applied.insertedID
    }

    @discardableResult
    mutating func redoPointEdit() -> UUID? {
        guard let edit = redoPointEdits.popLast() else { return nil }
        let applied = applyPointEdit(edit)
        undoPointEdits.append(applied.inverse)
        return applied.insertedID
    }

    private mutating func applyPointEdit(_ edit: PointEdit) -> (inverse: PointEdit, insertedID: UUID?) {
        switch edit {
        case .insert(let row, let index):
            rows.insert(row, at: index)
            return (.remove(at: index), row.id)
        case .remove(let index):
            return (.insert(rows.remove(at: index), at: index), nil)
        }
    }
}

/// Bounded before decoding, including a file that grows between stat and read.
enum MaterialCurveLibraryFile {
    static let filenameExtension = "bscurve"
    static let libraryExportFilename = "material-curves.bscurve"

    static func singleExportFilename(for curve: MaterialCurveConfiguration) -> String {
        let invalid = CharacterSet(charactersIn: "/:").union(.controlCharacters)
        let title = String(curve.name.unicodeScalars.prefix(40))
            .components(separatedBy: invalid).joined(separator: "-")
        // Names can repeat, but an individual export follows the saved ID even after editing or reordering.
        let id = SHA256.hash(data: Data(curve.id.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(title)-\(id).\(filenameExtension)"
    }

    /// Copies get new identities so a reference can coexist with an edited
    /// curve from the same source. The local selection does not change.
    static func appendCopies(from imported: MaterialCurveLibrary, to original: MaterialCurveLibrary,
                             selecting copyIDs: Set<String>? = nil) throws -> MaterialCurveLibrary {
        var usedIDs = Set(original.configurations.map(\.id)).union(imported.configurations.map(\.id))
        let selected = imported.configurations.filter { copyIDs?.contains($0.id) ?? true }
        let copies = try selected.map { curve in
            var id = UUID().uuidString
            while !usedIDs.insert(id).inserted { id = UUID().uuidString }
            return try MaterialCurveConfiguration(id: id, name: curve.name, maxStretch: curve.maxStretch,
                points: curve.points, pressurePreview: curve.pressurePreview)
        }
        return try MaterialCurveLibrary(configurations: original.configurations + copies, selectedID: original.selectedID)
    }

    static func read(_ url: URL) throws -> Data {
        let data = try readBytes(url)
        _ = try MaterialCurveLibrary.read(data)
        return data
    }

    static func readLibrary(_ url: URL) throws -> MaterialCurveLibrary {
        try MaterialCurveLibrary.read(readBytes(url))
    }

    private static func readBytes(_ url: URL) throws -> Data {
        let fileURL = try BalloonSpaceDocumentLocation.resolvingFinderAlias(url).resolvingSymlinksInPath()
        guard try fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw MaterialCurveFailure.corruptArchive
        }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= MaterialCurveLibrary.archiveByteLimit {
            guard let chunk = try handle.read(upToCount: MaterialCurveLibrary.archiveByteLimit + 1 - data.count), !chunk.isEmpty else { break }
            data.append(chunk)
        }
        return data
    }
}
