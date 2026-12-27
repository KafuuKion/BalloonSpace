import Foundation
import BalloonCore
import SwiftUI

enum CustomShapeAuthoringStatus: Equatable {
    case idle, loading, ready, running, cancelling, cancelled, completed
    case refused(String)

    static func refusalCode(for error: Error) -> String {
        switch error {
        case let failure as CustomShapeGenerationFailure:
            // Codes with their own wording below stay codes; any other refusal
            // carries its concrete reason instead of a generic "not completed".
            return describedCodes.contains(failure.code) ? failure.code : reasonPrefix + failure.reason
        case CustomShapeError.conflict: return "stale_draft"
        case CustomShapeNeckCutGeometry.PreparationError.ambiguousCut: return "ambiguous_cut"
        case CustomShapeNeckCutGeometry.PreparationError.baseOffOuterBoundary,
             CustomShapeNeckCutGeometry.PreparationError.ambiguousProjection,
             CustomShapeNeckCutGeometry.PreparationError.axisNotOutward: return "nozzle_selection"
        case CustomShapeNeckCutGeometry.PreparationError.invalidTopology,
             CustomShapeStandardNeckBoundary.PreparationError.invalidBoundary:
            return reasonPrefix + L("SVG轮廓或孔洞存在相交，或接入气嘴后轮廓无效。原草稿和已有结果已保留。")
        case CustomShapeNeckCutGeometry.PreparationError.holeAffected,
             CustomShapeStandardNeckBoundary.PreparationError.holeAffected:
            return reasonPrefix + L("连接处与孔洞相交。请调整气嘴位置或切深，原草稿和已有结果已保留。")
        case CustomShapeStandardNeckBoundary.PreparationError.unsupportedBodyTangent:
            return reasonPrefix + L("此处轮廓无法平顺连接标准气嘴。请调整气嘴位置或切深后重试。")
        case CustomShapeStandardNeckBoundary.PreparationError.cutTooNarrow: return "cut_too_narrow"
        case let CustomShapeStandardNeckBoundary.PreparationError.transitionHeightLimit(height):
            let millimeters = (height * 10_000).rounded(.down) / 10
            return reasonPrefix + String(format: L("此处连接过渡高度最多%.1f毫米。请调低后重试。"),
                                         locale: Locale.current, millimeters)
        case CustomShapeStandardNeckBoundary.PreparationError.transitionHeightUnavailable:
            return reasonPrefix + L("此处没有可用的过渡高度。请调整气嘴位置或切深后重试。")
        case CustomShapeStandardNeckBoundary.PreparationError.transitionNotMonotone: return "transition_not_monotone"
        case CustomShapeStandardMeshBuilder.PreparationError.resourceLimit,
             CustomShapeStandardMeshSeedExporter.ExportError.resourceLimit:
            return reasonPrefix + L("当前轮廓细节过多。请简化SVG轮廓后重试，原草稿已保留。")
        default: return "failed"
        }
    }

    private static let reasonPrefix = "reason:"
    private static let describedCodes: Set<String> = ["provider_unconfigured", "provider_binding", "tool_configuration",
        "tool_drift", "runtime_binding", "profile_unavailable", "neck_order", "band_infeasible",
        "preserved_neck_unavailable", "preserved_neck_length", "ambiguous_cut", "nozzle_selection", "cut_too_narrow",
        "transition_not_monotone", "resource_limit", "recipe_scope", "timeout", "stale_draft", "duplicate_request"]

    var text: String {
        switch self {
        case .idle: return L("生成仅在明确启用后运行。")
        case .loading: return L("正在检查受信任生成器及已有结果…")
        case .ready: return L("生成器就绪。请先保存所有修改。")
        case .running: return L("正在生成并检查候选…")
        case .cancelling: return L("正在取消生成，等待任务结束…")
        case .cancelled: return L("生成已取消。原草稿和已有结果保留。")
        case .completed: return L("候选已生成。")
        case .refused(let code):
            switch code {
            case "provider_unconfigured", "provider_binding", "tool_configuration", "tool_drift", "runtime_binding": return L("受信任生成器未配置或已改变。请联系构建提供者，原草稿保留。")
            case "profile_unavailable": return L("此构建不提供草稿生成。")
            case "neck_order": return L("气嘴连接处的几何顺序不符合生成条件。请调整形状或连接高度。")
            case "band_infeasible": return L("形状空间不足以满足生成带区约束。请调整形状或连接高度。")
            case "preserved_neck_unavailable": return L("选区未明确包含可用气嘴，请调整原颈部选区或选择标准气嘴。")
            case "preserved_neck_length": return L("保留原颈部时请将颈长保持为1.00倍，或选择标准气嘴。")
            case "ambiguous_cut": return L("无法确定单一切口。请手选嘴部外缘中间的位置，向外拖拽后保存草稿。")
            case "nozzle_selection": return L("请从外轮廓边缘向外拖拽。")
            case "cut_too_narrow": return L("此处切口太窄，无法接入标准气嘴。原草稿已保留。")
            case "transition_not_monotone": return L("颈部无法平顺接入。请减小连接过渡高度后重试。")
            case "resource_limit": return L("生成输入超出当前资源限制，原草稿已保留。")
            case "recipe_scope": return L("当前生成配方不支持孔洞。原草稿保留。")
            case "timeout": return L("生成超时。原草稿和已有结果保留。")
            case "stale_draft": return L("已保存的草稿已改变，请关闭并重新打开最新版本。")
            case "duplicate_request": return L("此草稿已有生成任务，请等待其结束。")
            default:
                if code.hasPrefix(Self.reasonPrefix) { return L(String(code.dropFirst(Self.reasonPrefix.count))) }
                return L("生成未完成。原草稿和已有结果保留。")
            }
        }
    }
}

/// Existing outline preview accepts an isolated runtime body or the saved standard boundary.
/// Neither path registers a live production asset.
struct CustomShapeGeneratedPreview: Sendable {
    struct Point: Sendable { let x: Double; let y: Double }
    let loops: [[Point]]
    let boundaryDisposition: CustomShapeBoundaryDisposition
    let usesRuntimeBody: Bool
    let validationReport: CustomShapeV2Validation.Report?
    init(snapshot: CustomShapeCandidateStore.Snapshot, runtimeSession: CustomShapeRuntimeSession? = nil) throws {
        guard snapshot.stage == .generatedUncertified,
              let file = snapshot.bundle.files.first(where: { $0.role == .mesh }),
              file.bytes.count <= CustomShapeCandidateBundle.generatedPayloadByteLimit else { throw CustomShapeError.unavailable([]) }
        validationReport = CustomShapeAuthoringProvider.validationReport(from: snapshot)
        // Read the same source-bound result used by generation routing. Historical
        // candidates without this diagnostic remain viewable and unclassified.
        struct MappingEvidence: Decodable { let packagedMeshSHA256: String; let rawMeshSHA256: String; let toolReceiptBytes: Data }
        if validationReport != nil {
            boundaryDisposition = .v3ValidationPassed
        } else if let mapping = snapshot.bundle.files.first(where: { $0.role == .mappingRecipe }),
           let evidence = try? JSONDecoder().decode(MappingEvidence.self, from: mapping.bytes),
           evidence.packagedMeshSHA256 == CustomShapeDigest.sha256(file.bytes) {
            boundaryDisposition = .read(receipt: evidence.toolReceiptBytes, expectedMeshSHA256: evidence.rawMeshSHA256)
        } else { boundaryDisposition = .unclassified }
        let asset = try BalloonMeshAsset.load(file.bytes)
        guard !asset.loops.isEmpty, asset.loops.count <= 32,
              asset.loops.reduce(0, { $0 + $1.count }) <= 4096 else { throw CustomShapeError.unavailable([]) }
        if let runtimeSession {
            guard runtimeSession.shapeID == snapshot.bundle.manifest.id.rawValue,
                  runtimeSession.sourceSHA256 == snapshot.bundle.manifest.sourceSHA256,
                  runtimeSession.assetSHA256 == snapshot.bundle.manifest.assetSHA256,
                  runtimeSession.vertexCount == asset.vertexCount else { throw CustomShapeError.conflict }
        }
        usesRuntimeBody = runtimeSession != nil
        let points = asset.keyframes.standard
        loops = try asset.loops.map { loop in
            guard loop.start >= 0, loop.count >= 3, loop.start <= points.count, loop.count <= points.count - loop.start else { throw CustomShapeError.unavailable([]) }
            return try points[loop.start..<(loop.start + loop.count)].map { p in
                guard p.x.isFinite, p.y.isFinite else { throw CustomShapeError.unavailable([]) }
                return Point(x: p.x, y: p.y)
            }
        }
    }
}

struct CustomShapeGeneratedPreviewView: View {
    let preview: CustomShapeGeneratedPreview
    var body: some View {
        Canvas { context, size in
            let points = preview.loops.flatMap { $0 }
            guard let first = points.first else { return }
            let minX = points.reduce(first.x) { min($0, $1.x) }, maxX = points.reduce(first.x) { max($0, $1.x) }
            let minY = points.reduce(first.y) { min($0, $1.y) }, maxY = points.reduce(first.y) { max($0, $1.y) }
            guard maxX > minX, maxY > minY else { return }
            let scale = min((size.width - 16) / (maxX - minX), (size.height - 16) / (maxY - minY))
            for loop in preview.loops {
                var path = Path()
                for (i, point) in loop.enumerated() {
                    let p = CGPoint(x: 8 + (point.x - minX) * scale, y: size.height - 8 - (point.y - minY) * scale)
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                path.closeSubpath(); context.stroke(path, with: .color(.accentColor), lineWidth: 1.5)
            }
        }.frame(height: 160).accessibilityLabel(L(preview.usesRuntimeBody ? "未认证候选的隔离物理体轮廓预览" : "未认证候选的标准轮廓预览"))
    }
}
