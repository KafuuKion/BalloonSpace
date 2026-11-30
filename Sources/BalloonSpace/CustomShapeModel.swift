import Foundation

/// Persistent identity, independent of display name, source bytes and regenerated revisions.
/// This namespace is deliberately separate from the built-in BalloonShape raw values.
struct CustomShapeID: Hashable, Codable, Sendable {
    let uuid: UUID
    var rawValue: String { "custom:" + uuid.uuidString.lowercased() }
    init(uuid: UUID = UUID()) { self.uuid = uuid }
    init?(rawValue: String) {
        guard rawValue.hasPrefix("custom:"), let uuid = UUID(uuidString: String(rawValue.dropFirst(7))), rawValue == "custom:" + uuid.uuidString.lowercased() else { return nil }
        self.uuid = uuid
    }
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        guard let id = Self(rawValue: rawValue) else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid custom shape ID") }
        self = id
    }
    func encode(to encoder: Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
}

/// Coordinates in the saved preview frame: x right, y down, both 0...1.
/// The future shared parser maps the saved frame through its SVG-to-meter conversion.
struct CustomShapePoint: Codable, Equatable, Sendable {
    let x: Double
    let y: Double
    var isValid: Bool { x.isFinite && y.isFinite && (0...1).contains(x) && (0...1).contains(y) }
}

/// Exact viewport in resolved SVG user space, after element/group transforms.
/// Saving its bounds prevents a later preview resize or different fit mode moving the selection.
struct CustomShapePreviewFrame: Codable, Equatable, Sendable {
    enum Basis: String, Codable, Sendable { case svgViewBox, resolvedDrawingBounds }
    let basis: Basis
    let minX: Double
    let minY: Double
    let width: Double
    let height: Double
    func validate() throws {
        guard minX.isFinite, minY.isFinite, width.isFinite, height.isFinite, width > 0, height > 0, (minX + width).isFinite, (minY + height).isFinite else { throw CustomShapeError.invalidInput("SVG预览坐标范围无效") }
    }
}

enum CustomShapeNeckSelection: Codable, Equatable, Sendable {
    case automaticStandard
    /// Direction is a vector in the same x-right/y-down coordinates, not a second point.
    case nozzle(base: CustomShapePoint, directionX: Double, directionY: Double)
    case preserveSVGNeck(region: [CustomShapePoint])
}

struct CustomShapeImportOptions: Codable, Equatable, Sendable {
    struct StandardNeckConnection: Codable, Equatable, Sendable {
        static let defaults = Self(cutDepthSVGUnits: 10, transitionHeightMeters: 0.08)
        let cutDepthSVGUnits: Double
        let transitionHeightMeters: Double
    }
    let neckSelection: CustomShapeNeckSelection
    let previewFrame: CustomShapePreviewFrame?
    /// Optional refinement of an explicit nozzle pick. Older drafts omit it.
    let standardNeckConnection: StandardNeckConnection?
    /// Relative to the finalized round neck. Applied before each balloon's size scale.
    let neckLengthMultiplier: Double
    init(neckSelection: CustomShapeNeckSelection = .automaticStandard, neckLengthMultiplier: Double = 1.0,
         previewFrame: CustomShapePreviewFrame? = nil, standardNeckConnection: StandardNeckConnection? = nil) throws {
        self.neckSelection = neckSelection
        self.neckLengthMultiplier = neckLengthMultiplier
        self.previewFrame = previewFrame
        self.standardNeckConnection = standardNeckConnection
        try validate()
    }
    func validate() throws {
        guard neckLengthMultiplier.isFinite, (0.6...1.5).contains(neckLengthMultiplier) else { throw CustomShapeError.invalidInput("颈长倍率必须在0.6至1.5之间") }
        try previewFrame?.validate()
        if let connection = standardNeckConnection {
            guard case .nozzle = neckSelection, connection.cutDepthSVGUnits.isFinite, connection.cutDepthSVGUnits > 0,
                  connection.transitionHeightMeters.isFinite, connection.transitionHeightMeters > 0 else {
                throw CustomShapeError.invalidInput("手选气嘴的切深和过渡高度必须大于零。")
            }
        }
        if case .automaticStandard = neckSelection {} else {
            guard previewFrame != nil else { throw CustomShapeError.invalidInput("用户选择必须保存SVG预览坐标范围") }
        }
        switch neckSelection {
        case .automaticStandard: break
        case .nozzle(let base, let dx, let dy):
            guard base.isValid, dx.isFinite, dy.isFinite, hypot(dx, dy).isFinite, hypot(dx, dy) > 0 else { throw CustomShapeError.invalidInput("气嘴位置或方向无效") }
        case .preserveSVGNeck(let region):
            guard region.count >= 3, region.allSatisfy(\.isValid) else { throw CustomShapeError.invalidInput("颈部区域至少需要3个有效点") }
            let area = region.indices.reduce(0.0) { result, i in let next = region[(i + 1) % region.count]; return result + region[i].x * next.y - next.x * region[i].y }
            guard abs(area) > 0 else { throw CustomShapeError.invalidInput("颈部区域面积不能为0") }
        }
    }
}

enum CustomShapeAppliedNeck: String, Codable, Sendable { case standard, preservedSVGNeck }

/// Records what the generator actually used; does not overwrite the user's requested region.
struct CustomShapeGeneration: Codable, Equatable, Sendable {
    let pipelineRevision: String
    let appliedNeck: CustomShapeAppliedNeck
    let fallbackReason: String?
    func validate(options: CustomShapeImportOptions) throws {
        guard !pipelineRevision.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CustomShapeError.invalidInput("缺少生成器版本") }
        let requestedOriginal: Bool
        if case .preserveSVGNeck = options.neckSelection { requestedOriginal = true } else { requestedOriginal = false }
        guard appliedNeck != .preservedSVGNeck || requestedOriginal else { throw CustomShapeError.invalidInput("未选择保留原颈部") }
        if requestedOriginal && appliedNeck == .standard {
            guard let reason = fallbackReason, !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CustomShapeError.invalidInput("标准气嘴回退必须说明原因") }
        } else if fallbackReason != nil { throw CustomShapeError.invalidInput("没有颈部回退时不能记录回退原因") }
    }
}

enum CustomShapeCertificationState: String, Codable, Sendable { case pending, failed, passed }
struct CustomShapeCertificationGate: Codable, Equatable, Sendable {
    let name: String
    let passed: Bool
    let detail: String
}

/// Supplied by a future real certification runner. SHA bindings ensure a report cannot be
/// reused after source, generated bytes, neck choices or generator version change.
/// This is local provenance, not a signature or a certification implementation.
struct CustomShapeCertification: Codable, Equatable, Sendable {
    let state: CustomShapeCertificationState
    let policyRevision: String
    let sourceSHA256: String
    let assetSHA256: String
    let recipeSHA256: String
    let evaluatedAt: Date
    let expiresAt: Date?
    let gates: [CustomShapeCertificationGate]
}

/// No permissive default: the later product integration must name every required gate,
/// including the real geometry, three-state, neck and local-fill mapping contracts.
struct CustomShapeCertificationPolicy: Sendable {
    let revision: String
    let requiredGates: Set<String>
    init(revision: String, requiredGates: Set<String>) throws {
        guard !revision.isEmpty, !requiredGates.isEmpty, requiredGates.allSatisfy({ !$0.isEmpty }) else { throw CustomShapeError.invalidInput("认证策略必须指定版本和必需检查") }
        self.revision = revision
        self.requiredGates = requiredGates
    }
}

struct CustomShapeRecord: Codable, Equatable, Sendable {
    let schema: Int
    let id: CustomShapeID
    let revision: UUID
    let displayName: String
    /// Informational only; never used as a storage path or a dependency on the original file.
    let originalFilename: String
    let savedAt: Date
    let options: CustomShapeImportOptions
    let sourceSHA256: String
    let assetSHA256: String?
    let generation: CustomShapeGeneration?
    let certification: CustomShapeCertification?
}

enum CustomShapeError: Error, Equatable {
    case invalidInput(String)
    case conflict
    case integrity(String)
    case unavailable([CustomShapeIssue])
}

enum CustomShapeIssueCode: String, Codable, Sendable {
    case missingRecord, unreadableRecord, unsupportedSchema, identityMismatch, invalidOptions
    case missingSource, changedSource, missingAsset, changedAsset, invalidAsset, assetProvenanceMismatch
    case uncertified, certificationFailed, staleCertification, certificationBindingMismatch, certificationGatesFailed
}
struct CustomShapeIssue: Codable, Equatable, Sendable {
    let code: CustomShapeIssueCode
    let detail: String
}
struct CustomShapeInspection: Sendable {
    let id: CustomShapeID
    let record: CustomShapeRecord?
    let issues: [CustomShapeIssue]
    /// Eligibility only. The store never registers a shape in the App or physics world.
    var isEligibleForRegistration: Bool { record != nil && issues.isEmpty }
}

/// Read-only inventory entry for draft editing. Readability covers the source record,
/// import options and source SVG bytes; certification and generated-asset status are separate.
struct CustomShapeDraftInspection: Sendable {
    let id: CustomShapeID
    let record: CustomShapeRecord?
    let issues: [CustomShapeIssue]
    let isReadable: Bool
}

/// Source-only snapshot for an editor. It carries no asset or registration eligibility.
struct CustomShapeDraftFiles: Sendable {
    let record: CustomShapeRecord
    let sourceSVG: Data
}

/// Verified file snapshot for a future importer/catalog caller. No runtime registration.
struct CustomShapeVerifiedFiles: Sendable {
    let record: CustomShapeRecord
    let sourceSVG: Data
    let generatedAsset: Data
}

enum CustomShapeDigest {
    static func sha256(_ data: Data) -> String { PatternImageLibrary.sha256Hex(data) }
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }
    private struct Recipe: Encodable { let options: CustomShapeImportOptions; let generation: CustomShapeGeneration }
    static func recipe(options: CustomShapeImportOptions, generation: CustomShapeGeneration) throws -> String {
        try options.validate()
        try generation.validate(options: options)
        return sha256(try encode(Recipe(options: options, generation: generation)))
    }
}
