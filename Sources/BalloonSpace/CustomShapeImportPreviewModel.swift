import Foundation
import CoreGraphics
import BalloonCore
import BalloonMeshKit

/// Screen layout only. Persistent selections stay in the original SVG frame.
struct CustomShapeImportPreviewLayout {
    let frame: CustomShapePreviewFrame
    let drawingRect: CGRect
    init(frame: CustomShapePreviewFrame, viewport: CGRect, padding: CGFloat = 24) throws {
        try frame.validate()
        let available = viewport.insetBy(dx: padding, dy: padding)
        guard viewport.origin.x.isFinite, viewport.origin.y.isFinite, padding.isFinite, padding >= 0, available.width.isFinite, available.height.isFinite, available.width > 0, available.height > 0 else { throw CustomShapeError.invalidInput("预览区域太小") }
        let scale = min(available.width / frame.width, available.height / frame.height)
        let size = CGSize(width: frame.width * scale, height: frame.height * scale)
        self.frame = frame
        drawingRect = CGRect(x: available.midX - size.width / 2, y: available.midY - size.height / 2, width: size.width, height: size.height)
    }
    func screenPoint(_ point: CustomShapePoint) -> CGPoint { CGPoint(x: drawingRect.minX + point.x * drawingRect.width, y: drawingRect.minY + point.y * drawingRect.height) }
    /// A direction endpoint may lie outside the frame; it is never saved as a base or region point.
    func normalizedPosition(_ point: CGPoint) -> CustomShapePoint? {
        // Exact far edges can round just above 1 when the centered origin is subtracted.
        let result = CustomShapePoint(
            x: point.x == drawingRect.maxX ? 1 : (point.x - drawingRect.minX) / drawingRect.width,
            y: point.y == drawingRect.maxY ? 1 : (point.y - drawingRect.minY) / drawingRect.height)
        return result.x.isFinite && result.y.isFinite ? result : nil
    }
    func normalizedPoint(_ point: CGPoint) -> CustomShapePoint? {
        guard let result = normalizedPosition(point), result.isValid else { return nil }
        return result
    }
    func svgPoint(_ point: CGPoint) -> CGPoint { screenPoint(.init(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height)) }

    /// Snap only a deliberate gesture near the drawn outer edge, in screen points.
    func nozzleBase(near location: CGPoint, outer: [CGPoint]) -> CustomShapePoint? {
        guard outer.count >= 2 else { return nil }
        let target = Vector2(x: location.x, y: location.y)
        let points = outer.map { source -> Vector2 in
            let point = svgPoint(source)
            return Vector2(x: point.x, y: point.y)
        }
        let roundoff = 1e-9
        var nearest: Vector2?
        var distance = Double.infinity
        var ambiguous = false
        for i in points.indices {
            let point = PolygonMath.closestPoint(on: points[i], points[(i + 1) % points.count], to: target)
            let candidateDistance = point.distance(to: target)
            guard candidateDistance <= 6 else { continue }
            if let nearest, abs(candidateDistance - distance) <= roundoff {
                if point.distance(to: nearest) > roundoff { ambiguous = true }
            } else if candidateDistance < distance {
                nearest = point
                distance = candidateDistance
                ambiguous = false
            }
        }
        guard !ambiguous, let nearest else { return nil }
        return normalizedPoint(CGPoint(x: nearest.x, y: nearest.y))
    }
}

struct CustomShapeImportPreviewDocument {
    let sourceSVG: Data
    let originalFilename: String
    let frame: CustomShapePreviewFrame
    /// Resolved original SVG user coordinates, x right and y down.
    let outer: [CGPoint]
    let holes: [[CGPoint]]
    let suggestedNozzle: CustomShapeNeckSelection?

    static func read(fileURL: URL) throws -> Self {
        try read(data: SVGOutlineReader.readSourceData(at: fileURL), originalFilename: fileURL.lastPathComponent)
    }
    static func read(data: Data, originalFilename: String = "source.svg") throws -> Self {
        let parsed = try SVGOutlineReader.read(data: data)
        let preview = parsed.preview
        let frame = CustomShapePreviewFrame(basis: preview.basis == .svgViewBox ? .svgViewBox : .resolvedDrawingBounds, minX: preview.frame.minX, minY: preview.frame.minY, width: preview.frame.width, height: preview.frame.height)
        try frame.validate()
        let base = CustomShapePoint(x: (parsed.outline.nozzleBase.x - frame.minX) / frame.width, y: (-parsed.outline.nozzleBase.y - frame.minY) / frame.height)
        let dx = parsed.outline.nozzleDirection.x / frame.width
        let dy = -parsed.outline.nozzleDirection.y / frame.height
        let suggestion: CustomShapeNeckSelection? = base.isValid && hypot(dx, dy).isFinite && hypot(dx, dy) > 0 ? .nozzle(base: base, directionX: dx, directionY: dy) : nil
        return Self(sourceSVG: data, originalFilename: originalFilename, frame: frame, outer: preview.outer.map { CGPoint(x: $0.x, y: $0.y) }, holes: preview.holes.map { $0.map { CGPoint(x: $0.x, y: $0.y) } }, suggestedNozzle: suggestion)
    }
}

/// Resolve selected Finder aliases without opening UI or mounting other volumes.
enum BalloonSpaceDocumentLocation {
    static func fileAndSuffix(_ url: URL) throws -> (URL, String) {
        let file = try resolvingFinderAlias(url)
        let fileExtension = file.pathExtension
        let suffix = fileExtension.isEmpty ? file.resolvingSymlinksInPath().pathExtension : fileExtension
        return (file, suffix.lowercased())
    }

    static func resolvingFinderAlias(_ url: URL) throws -> URL {
        let file = url.resolvingSymlinksInPath()
        guard try file.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true else { return url }
        return try URL(resolvingAliasFileAt: file, options: [.withoutUI, .withoutMounting]).resolvingSymlinksInPath()
    }
}

/// A portable source draft. The original filename is display metadata.
struct CustomShapeDraftFile: Codable, Sendable {
    static let filenameExtension = "bsshape"
    static let currentSchema = "balloonspace-shape-draft/1"

    let schema: String
    let displayName: String
    let originalFilename: String
    let sourceSVG: Data
    let options: CustomShapeImportOptions
    struct FileSnapshot: Equatable, Sendable {
        let url: URL
        private let digest: String

        init(url: URL, bytes: Data) {
            self.url = url
            digest = CustomShapeDigest.sha256(bytes)
        }

        func requireCurrentContents(at destination: URL) throws {
            let current: Data
            do {
                current = try Data(contentsOf: destination, options: .mappedIfSafe)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                return
            }
            guard CustomShapeDigest.sha256(current) == digest else {
                throw CustomShapeError.invalidInput("此路径的草稿已被替换。请另存为新文件，或重新打开该草稿后再保存。")
            }
        }
    }
    private(set) var openedFile: FileSnapshot?

    private enum CodingKeys: String, CodingKey {
        case schema, displayName, originalFilename, sourceSVG, options
    }

    init(displayName: String, document: CustomShapeImportPreviewDocument, options: CustomShapeImportOptions) {
        schema = Self.currentSchema
        self.displayName = displayName
        originalFilename = document.originalFilename
        sourceSVG = document.sourceSVG
        self.options = options
    }

    /// A portable backup can supply exact source bytes without applying its draft settings.
    static func readSourceForRelinking(from url: URL) throws -> Data {
        let (file, suffix) = try BalloonSpaceDocumentLocation.fileAndSuffix(url)
        if suffix == filenameExtension || suffix == "json" {
            return try read(from: file).sourceSVG
        }
        return try SVGOutlineReader.readSourceData(at: file)
    }

    static func read(from url: URL) throws -> Self {
        let fileURL = try BalloonSpaceDocumentLocation.resolvingFinderAlias(url).resolvingSymlinksInPath()
        guard try fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CustomShapeError.invalidInput("形状草稿文件格式无效。")
        }
        return try read(Data(contentsOf: fileURL, options: .mappedIfSafe), openedFrom: fileURL)
    }

    static func read(_ bytes: Data, openedFrom: URL? = nil) throws -> Self {
        var draft: Self
        do { draft = try JSONDecoder().decode(Self.self, from: bytes) }
        catch is DecodingError { throw CustomShapeError.invalidInput("形状草稿文件格式无效。") }
        guard draft.schema == currentSchema else {
            throw CustomShapeError.invalidInput("此形状草稿文件版本暂不支持。")
        }
        guard !draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CustomShapeError.invalidInput("形状草稿文件缺少名称。")
        }
        draft.openedFile = openedFrom.map { FileSnapshot(url: $0, bytes: bytes) }
        return draft
    }

    @discardableResult
    func write(to url: URL, knownFiles: [String: FileSnapshot] = [:]) throws -> FileSnapshot {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let bytes = try encoder.encode(self)
        let requested = url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent)
        let previous = knownFiles[requested.path] ?? knownFiles[url.resolvingSymlinksInPath().path]
        try previous?.requireCurrentContents(at: url)
        try bytes.write(to: url, options: .atomic)
        return FileSnapshot(url: url.resolvingSymlinksInPath(), bytes: bytes)
    }
}

/// A draft editor, independent of mesh generation, certification and the physics world.
struct CustomShapeImportPreviewSession {
    enum Mode: Int, CaseIterable { case automatic, nozzle, region }
    let document: CustomShapeImportPreviewDocument
    private(set) var mode: Mode = .automatic
    private(set) var neckLengthMultiplier: Double = 1
    private(set) var standardNeckConnection: CustomShapeImportOptions.StandardNeckConnection?
    private(set) var nozzle: CustomShapeNeckSelection?
    private(set) var region: [CustomShapePoint] = []
    private(set) var regionIsComplete = false
    private var beforeClosedRegionMoves: [[CustomShapePoint]] = []
    var canUndoClosedRegionMove: Bool { !beforeClosedRegionMoves.isEmpty }
    private var regionPointsWereRestored = false
    private var beforeRegionResets: [(points: [CustomShapePoint], complete: Bool, moves: [[CustomShapePoint]], restored: Bool)] = []
    private var canUndoRegionPoint: Bool { !region.isEmpty && !regionPointsWereRestored }
    var canUndoRegionEdit: Bool { canUndoClosedRegionMove || canUndoRegionPoint || canUndoRegionReset }
    var canUndoRegionReset: Bool { region.isEmpty && !beforeRegionResets.isEmpty }
    private var beforeSuggestedNozzle: (mode: Mode, nozzle: CustomShapeNeckSelection?,
                                        connection: CustomShapeImportOptions.StandardNeckConnection?,
                                        manualHistory: [CustomShapeNeckSelection?])?
    var canUndoSuggestedNozzle: Bool {
        beforeSuggestedNozzle != nil && nozzle == document.suggestedNozzle
    }
    private var beforeManualNozzles: [CustomShapeNeckSelection?] = []
    var canUndoManualNozzle: Bool { !beforeManualNozzles.isEmpty }

    init(document: CustomShapeImportPreviewDocument, restoredOptions: CustomShapeImportOptions? = nil) throws {
        self.document = document
        guard let restoredOptions else { return }
        try restoredOptions.validate()
        // Saved points are normalised to the saved frame in SVG user space. When the
        // current frame differs (e.g. drawing bounds of an SVG without viewBox after a
        // flattening change), map them through SVG space instead of refusing the draft.
        var selection = restoredOptions.neckSelection
        if let saved = restoredOptions.previewFrame, saved != document.frame {
            let now = document.frame
            func map(_ p: CustomShapePoint) -> CustomShapePoint {
                let x = (saved.minX + p.x * saved.width - now.minX) / now.width
                let y = (saved.minY + p.y * saved.height - now.minY) / now.height
                return CustomShapePoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
            }
            switch selection {
            case .automaticStandard: break
            case let .nozzle(base, dx, dy):
                selection = .nozzle(base: map(base), directionX: dx * saved.width / now.width, directionY: dy * saved.height / now.height)
            case let .preserveSVGNeck(points): selection = .preserveSVGNeck(region: points.map(map))
            }
        }
        neckLengthMultiplier = restoredOptions.neckLengthMultiplier
        standardNeckConnection = restoredOptions.standardNeckConnection
        switch selection {
        case .automaticStandard: mode = .automatic
        case .nozzle: mode = .nozzle; nozzle = selection
        case .preserveSVGNeck(let points):
            mode = .region; region = points; regionIsComplete = true
            regionPointsWereRestored = true
        }
    }
    mutating func selectMode(_ mode: Mode) { self.mode = mode }
    mutating func setNeckLength(_ length: Double) throws {
        _ = try CustomShapeImportOptions(neckLengthMultiplier: length)
        neckLengthMultiplier = length
    }
    func connectionForEditing(transitionHeightMeters: Double) -> CustomShapeImportOptions.StandardNeckConnection {
        standardNeckConnection ?? .init(cutDepthSVGUnits: CustomShapeImportOptions.StandardNeckConnection.defaults.cutDepthSVGUnits,
                                       transitionHeightMeters: transitionHeightMeters)
    }
    mutating func setStandardNeckConnection(_ connection: CustomShapeImportOptions.StandardNeckConnection) throws {
        guard let nozzle else { throw CustomShapeError.invalidInput("请拖拽选择气嘴位置和方向") }
        _ = try CustomShapeImportOptions(neckSelection: nozzle, neckLengthMultiplier: neckLengthMultiplier,
                                         previewFrame: document.frame, standardNeckConnection: connection)
        standardNeckConnection = connection
    }
    mutating func useSuggestedNozzle() throws {
        guard let suggested = document.suggestedNozzle else { throw CustomShapeError.invalidInput("无法建议气嘴位置，请在轮廓上手选") }
        // An unchanged suggestion must not replace the author's undo point.
        guard mode != .nozzle || nozzle != suggested else { return }
        beforeSuggestedNozzle = (mode, nozzle, standardNeckConnection, beforeManualNozzles)
        beforeManualNozzles.removeAll()
        mode = .nozzle; nozzle = suggested
    }
    mutating func undoSuggestedNozzle() {
        guard canUndoSuggestedNozzle, let previous = beforeSuggestedNozzle else { return }
        mode = previous.mode
        nozzle = previous.nozzle
        standardNeckConnection = previous.connection
        beforeManualNozzles = previous.manualHistory
        beforeSuggestedNozzle = nil
    }
    mutating func setNozzle(base: CustomShapePoint, end: CustomShapePoint) throws {
        let dx = end.x - base.x, dy = end.y - base.y
        let selection = CustomShapeNeckSelection.nozzle(base: base, directionX: dx, directionY: dy)
        _ = try CustomShapeImportOptions(neckSelection: selection, neckLengthMultiplier: neckLengthMultiplier, previewFrame: document.frame)
        if case let .nozzle(savedBase, savedX, savedY)? = nozzle, savedBase == base {
            // The arrow's length is not authored geometry. Keep the exact saved request for the same ray.
            let savedScale = max(abs(savedX), abs(savedY)), scale = max(abs(dx), abs(dy))
            if savedX / savedScale == dx / scale && savedY / savedScale == dy / scale {
                mode = .nozzle
                return
            }
        }
        if selection != nozzle {
            beforeManualNozzles.append(nozzle)
        }
        nozzle = selection; mode = .nozzle
    }
    mutating func undoManualNozzle() {
        guard let previous = beforeManualNozzles.popLast() else { return }
        nozzle = previous
    }
    mutating func setNozzle(start: CGPoint, end: CGPoint, layout: CustomShapeImportPreviewLayout) throws {
        guard let base = layout.nozzleBase(near: start, outer: document.outer) else {
            throw CustomShapeError.invalidInput("请从外轮廓边缘向外拖拽。")
        }
        // The snap moves the base only. Retain the user's drag vector.
        try setNozzle(base: base, end: .init(x: base.x + (end.x - start.x) / layout.drawingRect.width,
                                            y: base.y + (end.y - start.y) / layout.drawingRect.height))
    }
    mutating func appendRegionPoint(_ point: CustomShapePoint) throws {
        guard point.isValid, !regionIsComplete else { throw CustomShapeError.invalidInput("请先重新选择颈部区域") }
        region.append(point); mode = .region
    }
    mutating func undoLastRegionEdit() {
        if let previous = beforeClosedRegionMoves.popLast() {
            region = previous
        } else if canUndoRegionPoint {
            region.removeLast()
            regionIsComplete = false
        } else if region.isEmpty, let previous = beforeRegionResets.popLast() {
            region = previous.points
            regionIsComplete = previous.complete
            beforeClosedRegionMoves = previous.moves
            regionPointsWereRestored = previous.restored
        }
    }
    mutating func resetRegion() {
        guard !region.isEmpty else { return }
        beforeRegionResets.append((region, regionIsComplete, beforeClosedRegionMoves, regionPointsWereRestored))
        regionPointsWereRestored = false
        region = []
        regionIsComplete = false
        beforeClosedRegionMoves.removeAll()
    }
    func closedRegionAfterDrag(from start: CGPoint, to end: CGPoint,
                               layout: CustomShapeImportPreviewLayout, markerRadius: CGFloat) -> [CustomShapePoint]? {
        guard mode == .region, regionIsComplete, start != end,
              let index = region.indices.min(by: {
                  let a = layout.screenPoint(region[$0]), b = layout.screenPoint(region[$1])
                  return hypot(a.x - start.x, a.y - start.y) < hypot(b.x - start.x, b.y - start.y)
              }) else { return nil }
        let handle = layout.screenPoint(region[index])
        guard hypot(handle.x - start.x, handle.y - start.y) <= markerRadius,
              let point = layout.normalizedPoint(CGPoint(x: handle.x + end.x - start.x,
                                                        y: handle.y + end.y - start.y)) else { return nil }
        var updated = region
        updated[index] = point
        return updated
    }
    mutating func applyClosedRegionDrag(_ updated: [CustomShapePoint]) throws {
        guard updated != region else { return }
        _ = try CustomShapeImportOptions(neckSelection: .preserveSVGNeck(region: updated),
                                         neckLengthMultiplier: 1, previewFrame: document.frame)
        beforeClosedRegionMoves.append(region)
        region = updated
    }
    mutating func completeRegion() throws {
        _ = try CustomShapeImportOptions(neckSelection: .preserveSVGNeck(region: region), neckLengthMultiplier: 1, previewFrame: document.frame)
        regionIsComplete = true
    }
    func options() throws -> CustomShapeImportOptions {
        let selection: CustomShapeNeckSelection
        switch mode {
        case .automatic: selection = .automaticStandard
        case .nozzle:
            guard let nozzle else { throw CustomShapeError.invalidInput("请拖拽选择气嘴位置和方向") }
            selection = nozzle
        case .region:
            guard regionIsComplete else { throw CustomShapeError.invalidInput("请完成颈部区域选择") }
            selection = .preserveSVGNeck(region: region)
        }
        // A preserved SVG neck keeps its own length (generation requires 1.00×).
        return try CustomShapeImportOptions(neckSelection: selection, neckLengthMultiplier: mode == .region ? 1 : neckLengthMultiplier,
                                            previewFrame: document.frame, standardNeckConnection: mode == .nozzle ? standardNeckConnection : nil)
    }
    func saveDraft(store: CustomShapeStore, id: CustomShapeID, expectedRevision: UUID?, displayName: String, now: Date = Date()) throws -> CustomShapeRecord {
        try store.save(id: id, expectedRevision: expectedRevision, displayName: displayName, originalFilename: document.originalFilename, sourceSVG: document.sourceSVG, options: options(), now: now)
    }
}
