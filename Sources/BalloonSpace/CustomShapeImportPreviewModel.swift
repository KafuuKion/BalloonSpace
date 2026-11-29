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
        let result = CustomShapePoint(x: (point.x - drawingRect.minX) / drawingRect.width, y: (point.y - drawingRect.minY) / drawingRect.height)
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
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= SVGOutlineReader.maxSourceBytes {
            guard let part = try handle.read(upToCount: SVGOutlineReader.maxSourceBytes + 1 - data.count), !part.isEmpty else { break }
            data.append(part)
        }
        return try read(data: data, originalFilename: fileURL.lastPathComponent)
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
    struct OpenedFile: Sendable {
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
    private(set) var openedFile: OpenedFile?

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
        draft.openedFile = openedFrom.map { OpenedFile(url: $0, bytes: bytes) }
        return draft
    }

    @discardableResult
    func write(to url: URL, replacing original: OpenedFile? = nil) throws -> OpenedFile? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let bytes = try encoder.encode(self)
        let requested = url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent)
        guard let original, requested.path == original.url.path ||
                url.resolvingSymlinksInPath().path == original.url.path else {
            try bytes.write(to: url, options: .atomic)
            return nil
        }

        try original.requireCurrentContents(at: url)
        try bytes.write(to: url, options: .atomic)
        return OpenedFile(url: url.resolvingSymlinksInPath(), bytes: bytes)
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
    private var beforeSuggestedNozzle: (mode: Mode, nozzle: CustomShapeNeckSelection?)?
    var canUndoSuggestedNozzle: Bool { beforeSuggestedNozzle != nil }

    init(document: CustomShapeImportPreviewDocument, restoredOptions: CustomShapeImportOptions? = nil) throws {
        self.document = document
        guard let restoredOptions else { return }
        try restoredOptions.validate()
        // Changing the source frame requires a deliberate edit, never an automatic refit.
        if let savedFrame = restoredOptions.previewFrame, savedFrame != document.frame { throw CustomShapeError.invalidInput("保存的选择与当前SVG坐标范围不一致") }
        neckLengthMultiplier = restoredOptions.neckLengthMultiplier
        standardNeckConnection = restoredOptions.standardNeckConnection
        switch restoredOptions.neckSelection {
        case .automaticStandard: mode = .automatic
        case .nozzle: mode = .nozzle; nozzle = restoredOptions.neckSelection
        case .preserveSVGNeck(let points): mode = .region; region = points; regionIsComplete = true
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
        beforeSuggestedNozzle = (mode, nozzle)
        mode = .nozzle; nozzle = suggested
    }
    mutating func undoSuggestedNozzle() {
        guard let previous = beforeSuggestedNozzle else { return }
        mode = previous.mode
        nozzle = previous.nozzle
        beforeSuggestedNozzle = nil
    }
    mutating func setNozzle(base: CustomShapePoint, end: CustomShapePoint) throws {
        let selection = CustomShapeNeckSelection.nozzle(base: base, directionX: end.x - base.x, directionY: end.y - base.y)
        _ = try CustomShapeImportOptions(neckSelection: selection, neckLengthMultiplier: neckLengthMultiplier, previewFrame: document.frame)
        beforeSuggestedNozzle = nil
        nozzle = selection; mode = .nozzle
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
    mutating func undoRegionPoint() { if !region.isEmpty { region.removeLast() }; regionIsComplete = false }
    mutating func resetRegion() { region = []; regionIsComplete = false }
    mutating func completeRegion() throws {
        _ = try CustomShapeImportOptions(neckSelection: .preserveSVGNeck(region: region), neckLengthMultiplier: neckLengthMultiplier, previewFrame: document.frame)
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
        return try CustomShapeImportOptions(neckSelection: selection, neckLengthMultiplier: neckLengthMultiplier,
                                            previewFrame: document.frame, standardNeckConnection: mode == .nozzle ? standardNeckConnection : nil)
    }
    func saveDraft(store: CustomShapeStore, id: CustomShapeID, expectedRevision: UUID?, displayName: String, now: Date = Date()) throws -> CustomShapeRecord {
        try store.save(id: id, expectedRevision: expectedRevision, displayName: displayName, originalFilename: document.originalFilename, sourceSVG: document.sourceSVG, options: options(), now: now)
    }
}
