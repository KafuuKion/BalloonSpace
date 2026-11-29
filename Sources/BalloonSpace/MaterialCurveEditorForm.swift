import Foundation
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
        let normalized = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        guard let value = Double(normalized.trimmingCharacters(in: .whitespacesAndNewlines)), value.isFinite else {
            throw InputFailure.invalidNumber
        }
        return value
    }

    func draft() throws -> MaterialCurveEditorDraft {
        let max = try number(maximum)
        let points = try rows.enumerated().map { index, row in
            try MaterialCurvePoint(stretch: index == rows.count - 1 ? max : number(row.stretch),
                                   tensionNPerM: number(row.tension))
        }
        let curve = try MaterialCurveConfiguration(id: id, name: name, maxStretch: max, points: points,
            pressurePreview: .init(unstretchedRadiusM: number(radius),
                                   ambientPressurePa: number(ambient), tensionScale: number(scale)))
        return MaterialCurveEditorDraft(curve)
    }

    mutating func insertPoint() throws {
        let curve = try draft().validatedCurve()
        guard rows.count < 4096 else { throw InputFailure.cannotInsertPoint }
        // Insert in the widest interval. Stable row UUIDs preserve field focus.
        let upper = (1..<curve.points.count).max {
            curve.points[$0].stretch - curve.points[$0 - 1].stretch <
            curve.points[$1].stretch - curve.points[$1 - 1].stretch
        }!
        let lower = curve.points[upper - 1], higher = curve.points[upper]
        let stretch = lower.stretch + (higher.stretch - lower.stretch) / 2
        guard stretch > lower.stretch, stretch < higher.stretch else { throw InputFailure.cannotInsertPoint }
        let tension = lower.tensionNPerM + (higher.tensionNPerM - lower.tensionNPerM) / 2
        rows.insert(Row(stretch: stretch, tension: tension), at: upper)
    }

    mutating func removePoint(id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), index > 0, index < rows.count - 1 else { return }
        rows.remove(at: index)
    }
}

/// Bounded before decoding, including a file that grows between stat and read.
enum MaterialCurveLibraryFile {
    static let filenameExtension = "bscurve"

    /// Copies get new identities so a reference can coexist with an edited
    /// curve from the same source. The local selection does not change.
    static func appendCopies(from imported: MaterialCurveLibrary, to original: MaterialCurveLibrary) throws -> MaterialCurveLibrary {
        var usedIDs = Set(original.configurations.map(\.id)).union(imported.configurations.map(\.id))
        let copies = try imported.configurations.map { curve in
            var id = UUID().uuidString
            while !usedIDs.insert(id).inserted { id = UUID().uuidString }
            return try MaterialCurveConfiguration(id: id, name: curve.name, maxStretch: curve.maxStretch,
                points: curve.points, pressurePreview: curve.pressurePreview)
        }
        return try MaterialCurveLibrary(configurations: original.configurations + copies, selectedID: original.selectedID)
    }

    static func aliasTarget(at url: URL) throws -> URL? {
        guard try url.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true else { return nil }
        return try URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])
    }

    static func read(_ url: URL) throws -> Data {
        let sourceURL = url.resolvingSymlinksInPath()
        let fileURL = try aliasTarget(at: sourceURL)?.resolvingSymlinksInPath() ?? sourceURL
        guard try fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw MaterialCurveFailure.corruptArchive
        }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= 1_048_576 {
            guard let chunk = try handle.read(upToCount: 1_048_577 - data.count), !chunk.isEmpty else { break }
            data.append(chunk)
        }
        _ = try MaterialCurveLibrary.read(data)
        return data
    }
}
