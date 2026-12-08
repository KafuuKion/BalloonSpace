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
    /// The draft the editor was opened with; `isDirty` and `revert()` compare against it.
    private let opened: MaterialCurveEditorDraft
    private var undoHistory: [Snapshot] = []
    private var redoHistory: [Snapshot] = []

    var canUndoPointEdit: Bool { !undoHistory.isEmpty }
    var canRedoPointEdit: Bool { !redoHistory.isEmpty }

    init(_ curve: MaterialCurveConfiguration) { self.init(MaterialCurveEditorDraft(curve)) }
    init(_ draft: MaterialCurveEditorDraft) {
        id = draft.id; name = draft.name; maximum = String(draft.maxStretch)
        radius = String(draft.unstretchedRadiusM)
        ambient = String(draft.ambientPressurePa)
        scale = String(draft.tensionScale)
        rows = draft.points.map { Row(stretch: $0.stretch, tension: $0.tensionNPerM) }
        opened = draft
    }

    /// True when the form no longer describes the opened draft. Unparsable or
    /// invalid text always counts as an unsaved change.
    var isDirty: Bool {
        guard let current = try? draft() else { return true }
        return current != opened
    }

    /// Resets every field and the edit history to the opened draft.
    mutating func revert() {
        self = Self(opened)
    }

    struct Snapshot: Equatable {
        let name: String
        let maximum: String
        let radius: String
        let ambient: String
        let scale: String
        let rows: [Row]
    }

    func captureSnapshot() -> Snapshot {
        Snapshot(name: name, maximum: maximum, radius: radius, ambient: ambient, scale: scale, rows: rows)
    }

    mutating func recordEdit(from before: Snapshot) {
        guard before != captureSnapshot() else { return }
        undoHistory.append(before)
        redoHistory.removeAll()
    }

    mutating func setAmbientPressure(_ pascals: Double) {
        let before = captureSnapshot()
        ambient = String(pascals)
        recordEdit(from: before)
    }

    /// Preview defaults of a new curve; CSV import uses the same values.
    static let defaultRadiusM = 0.035
    static let defaultTensionScale = 1.0

    static func example(name: String) throws -> MaterialCurveConfiguration {
        // Explicitly labelled uncalibrated example, not an approximation of the
        // shipping law or a mutation of LatexProperties/calibrated defaults.
        try .init(id: UUID().uuidString, name: name, maxStretch: 2,
                  points: [.init(stretch: 1, tensionNPerM: 0), .init(stretch: 2, tensionNPerM: 100)],
                  pressurePreview: .init(unstretchedRadiusM: defaultRadiusM, tensionScale: defaultTensionScale))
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
        let controlOverpressure: [UUID: Double]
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
        let sampleAtStretch = Dictionary(pressure.map { ($0.stretch, $0) },
                                         uniquingKeysWith: { first, _ in first })
        let controlSamples = zip(rows, curve.points).compactMap { row, point in
            sampleAtStretch[point.stretch].map { (row.id, $0) }
        }
        let controlPressure = Dictionary(uniqueKeysWithValues: controlSamples.map { ($0.0, $0.1.absolutePressurePa) })
        let controlOverpressure = Dictionary(uniqueKeysWithValues: controlSamples.map { ($0.0, $0.1.overpressurePa) })
        return Preview(tensionKnots: curve.points, pressure: pressure,
                       controlPressure: controlPressure, controlOverpressure: controlOverpressure)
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
        let before = captureSnapshot()
        let inserted = Row(stretch: stretch, tension: tension)
        rows.insert(inserted, at: upper)
        recordEdit(from: before)
        return inserted.id
    }

    mutating func removePoint(id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), index > 0, index < rows.count - 1 else { return }
        let before = captureSnapshot()
        rows.remove(at: index)
        recordEdit(from: before)
    }

    @discardableResult
    mutating func undoPointEdit() -> UUID? {
        guard let previous = undoHistory.popLast() else { return nil }
        redoHistory.append(captureSnapshot())
        return restore(previous)
    }

    @discardableResult
    mutating func redoPointEdit() -> UUID? {
        guard let next = redoHistory.popLast() else { return nil }
        undoHistory.append(captureSnapshot())
        return restore(next)
    }

    private mutating func restore(_ snapshot: Snapshot) -> UUID? {
        let currentIDs = Set(rows.map(\.id))
        let insertedID = snapshot.rows.first { !currentIDs.contains($0.id) }?.id
        name = snapshot.name
        maximum = snapshot.maximum
        radius = snapshot.radius
        ambient = snapshot.ambient
        scale = snapshot.scale
        rows = snapshot.rows
        return insertedID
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

    static func readBytes(_ url: URL) throws -> Data {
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

/// Long measured curves arrive as `lambda,dP_Pa[,T_N_per_m]` CSV. Every file
/// row becomes one knot exactly as written (no resampling or smoothing); only
/// the fixed (1, 0) start knot is added when the file does not contain it.
/// The source file is only read.
enum MaterialCurveCSV {
    enum Failure: Error, Equatable {
        case header
        case row(line: Int, reason: String)
        case pressureMismatch(line: Int, relativeError: Double)
    }
    struct Result {
        let curve: MaterialCurveConfiguration
        let fileKnots: Int
        let addedStartKnot: Bool
        let tensionFromFile: Bool
        /// Largest |2T·scale/(λr₀) − ΔP| / ΔP over the rows (T column only).
        let maxRelativePressureError: Double?
        /// Median of 2T/(λ·ΔP) over the rows, i.e. the file's r₀/scale (T column only).
        let derivedRadiusPerScale: Double?
        var library: MaterialCurveLibrary { try! MaterialCurveLibrary(configurations: [curve]) }
    }
    /// Agreement required between ΔP and the preview formula (the real file is ~3e-6).
    static let pressureTolerance = 1e-4

    static func read(_ url: URL, radius: Double = MaterialCurveEditorForm.defaultRadiusM,
                     scale: Double = MaterialCurveEditorForm.defaultTensionScale) throws -> Result {
        let data = try MaterialCurveLibraryFile.readBytes(url)
        guard data.count <= MaterialCurveLibrary.archiveByteLimit, let text = String(data: data, encoding: .utf8) else {
            throw MaterialCurveFailure.corruptArchive
        }
        let name = url.deletingPathExtension().lastPathComponent
        return try parse(text, name: name.isEmpty ? "CSV" : name, radius: radius, scale: scale)
    }

    static func parse(_ text: String, name: String, radius: Double, scale: Double) throws -> Result {
        var lines = text.components(separatedBy: "\n").enumerated().map { ($0.offset + 1, $0.element
            .trimmingCharacters(in: .whitespacesAndNewlines)) }.filter { !$0.1.isEmpty }
        guard !lines.isEmpty else { throw Failure.header }
        let header = lines.removeFirst().1.replacingOccurrences(of: "\u{FEFF}", with: "")
            .split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let lambdaColumn = header.firstIndex(of: "lambda"), let pressureColumn = header.firstIndex(of: "dP_Pa") else {
            throw Failure.header
        }
        let tensionColumn = header.firstIndex(of: "T_N_per_m")
        guard !lines.isEmpty, lines.count <= 4096 else { throw Failure.row(line: lines.first?.0 ?? 1, reason: "row count") }

        var rows: [(line: Int, lambda: Double, dp: Double, t: Double?)] = []
        for (line, content) in lines {
            let cells = content.split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count == header.count else { throw Failure.row(line: line, reason: "column count") }
            func value(_ column: Int) throws -> Double {
                guard let v = Double(cells[column]), v.isFinite else { throw Failure.row(line: line, reason: "number") }
                return v
            }
            let lambda = try value(lambdaColumn), dp = try value(pressureColumn)
            let t = try tensionColumn.map(value)
            guard lambda >= 1, dp >= 0, (t ?? 0) >= 0 else { throw Failure.row(line: line, reason: "range") }
            rows.append((line, lambda, dp, t))
        }

        var ratio: Double?, maxError: Double?
        var usedRadius = radius, usedScale = scale
        if tensionColumn != nil {
            // The file fixes r₀/scale; keep the editor default when it already matches.
            let estimates = rows.filter { $0.dp > 0 && $0.t! > 0 }.map { 2 * $0.t! / ($0.lambda * $0.dp) }.sorted()
            if !estimates.isEmpty {
                let median = estimates[estimates.count / 2]
                ratio = median
                usedScale = MaterialCurveEditorForm.defaultTensionScale
                usedRadius = abs(median / MaterialCurveEditorForm.defaultRadiusM - 1) <= pressureTolerance
                    ? MaterialCurveEditorForm.defaultRadiusM : median
            }
            var worst = 0.0
            for row in rows {
                let predicted = try MaterialCurveConfiguration.overpressure(tension: row.t!, lambda: row.lambda,
                                                                           radius: usedRadius, scale: usedScale)
                let error = row.dp == 0 ? (predicted == 0 ? 0 : .infinity) : abs(predicted - row.dp) / row.dp
                guard error <= pressureTolerance else { throw Failure.pressureMismatch(line: row.line, relativeError: error) }
                worst = max(worst, error)
            }
            maxError = worst
        }
        guard usedScale > 0 else { throw MaterialCurveFailure.invalidConfiguration("tension scale") }

        var points: [MaterialCurvePoint] = []
        var previous: (line: Int, lambda: Double, t: Double)?
        for row in rows {
            let t = row.t ?? row.dp * row.lambda * usedRadius / (2 * usedScale)
            if let p = previous {
                guard row.lambda > p.lambda, t >= p.t, ((t - p.t) / (row.lambda - p.lambda)).isFinite else {
                    throw Failure.row(line: row.line, reason: "nonmonotone")
                }
            } else if row.lambda == 1, t != 0 {
                throw Failure.row(line: row.line, reason: "start")
            }
            guard t.isFinite else { throw Failure.row(line: row.line, reason: "number") }
            points.append(try MaterialCurvePoint(stretch: row.lambda, tensionNPerM: t))
            previous = (row.line, row.lambda, t)
        }
        let addsStart = points[0].stretch != 1
        if addsStart { points.insert(try MaterialCurvePoint(stretch: 1, tensionNPerM: 0), at: 0) }
        let curve = try MaterialCurveConfiguration(id: UUID().uuidString, name: String(name.prefix(200)),
            maxStretch: points.last!.stretch, points: points,
            pressurePreview: .init(unstretchedRadiusM: usedRadius, tensionScale: usedScale))
        return Result(curve: curve, fileKnots: rows.count, addedStartKnot: addsStart,
                      tensionFromFile: tensionColumn != nil, maxRelativePressureError: maxError,
                      derivedRadiusPerScale: ratio)
    }
}

/// The curve library stored in the settings could not be read or decoded by this
/// build. Nothing is repaired or overwritten; every library write is refused.
struct MaterialCurveLibraryUnreadable: Error, Equatable {
    static func refuseWriteIfUnreadable(_ unreadable: Bool) throws {
        if unreadable { throw MaterialCurveLibraryUnreadable() }
    }
}

extension MaterialCurveLibraryFile {
    /// Same curve content: everything except the identity (id).
    static func hasSameContent(_ a: MaterialCurveConfiguration, _ b: MaterialCurveConfiguration) -> Bool {
        a.name == b.name && a.maxStretch == b.maxStretch && a.points == b.points
            && a.pressurePreview == b.pressurePreview
    }

    struct AppendOutcome {
        let library: MaterialCurveLibrary
        let added: [MaterialCurveConfiguration]
        /// Names of selected curves whose identical content is already in the library.
        let alreadyPresent: [String]
    }

    /// Like `appendCopies`, but a curve with the same content as one already in the
    /// library (or earlier in this batch) is not added again. Different content
    /// under the same name is still added as a copy.
    static func appendNewCopies(from imported: MaterialCurveLibrary, to original: MaterialCurveLibrary,
                                selecting copyIDs: Set<String>? = nil) throws -> AppendOutcome {
        var known = original.configurations
        var fresh: [MaterialCurveConfiguration] = []
        var present: [String] = []
        for curve in imported.configurations where copyIDs?.contains(curve.id) ?? true {
            if known.contains(where: { hasSameContent($0, curve) }) { present.append(curve.name); continue }
            known.append(curve); fresh.append(curve)
        }
        let kept = try MaterialCurveLibrary(configurations: fresh, selectedID: nil)
        let library = fresh.isEmpty ? original
            : try appendCopies(from: kept, to: original, selecting: nil)
        let added = Array(library.configurations.dropFirst(original.configurations.count))
        return AppendOutcome(library: library, added: added, alreadyPresent: present)
    }

    /// Keeps `library` as an automatic .bscurve backup (newest 10) under
    /// `<root>/curve-backups`. Returns the backup's file name, or nil when
    /// there is nothing to keep or the write failed.
    static func backup(_ library: MaterialCurveLibrary, root: URL?) -> String? {
        guard !library.configurations.isEmpty, let root else { return nil }
        let folder = root.appendingPathComponent("curve-backups", isDirectory: true)
        let formatter = DateFormatter(); formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let url = folder.appendingPathComponent("material-curves-" + formatter.string(from: Date()) + "-"
            + UUID().uuidString.prefix(8) + ".bscurve")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try library.savedData().write(to: url, options: .withoutOverwriting)
            let backups = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for old in backups.filter({ $0.pathExtension == "bscurve" && $0.lastPathComponent.hasPrefix("material-curves-") })
                .sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).dropFirst(10) {
                try? FileManager.default.removeItem(at: old)
            }
            return url.lastPathComponent
        } catch { return nil }
    }
}
