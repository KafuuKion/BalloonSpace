import Foundation

/// Existing immutable CandidateStore identity, not a new certification system.
struct CustomShapeWorldAssetReference: Codable, Equatable, Sendable {
    let shapeID: String
    let candidateRevision: UUID
    let assetSHA256: String
    let sourceSHA256: String

    func hasSameContent(as other: Self) -> Bool {
        shapeID == other.shapeID && assetSHA256 == other.assetSHA256 && sourceSHA256 == other.sourceSHA256
    }
}

enum CustomShapeWorldRestoreError: Error, Equatable, CustomStringConvertible {
    case missingSavedReference(String)
    case missingLoadedAsset(String)
    case changedAssetContent(String)
    case needsOriginalDrafts([CustomShapeWorldAssetReference])
    var description: String {
        switch self {
        case .needsOriginalDrafts: return L("此世界需要原始形状草稿和已生成的网格。")
        case .missingSavedReference(let id): return "Custom asset restore has no saved content reference: \(id)"
        case .missingLoadedAsset(let id): return "Custom asset is not loaded with its verified content reference: \(id)"
        case .changedAssetContent(let id): return "Custom asset content changed since the saved world: \(id)"
        }
    }
}

enum CustomShapeWorldReferences {
    static func capture(shapeIDs: [String], loaded: [String: CustomShapeWorldAssetReference]) throws -> [String: CustomShapeWorldAssetReference]? {
        var result: [String: CustomShapeWorldAssetReference] = [:]
        for id in shapeIDs where id.hasPrefix("custom:") {
            guard let reference = loaded[id], reference.shapeID == id else {
                throw CustomShapeWorldRestoreError.missingLoadedAsset(id)
            }
            result[id] = reference
        }
        return result.isEmpty ? nil : result
    }

    static func validate(shapeIDs: [String], saved: [String: CustomShapeWorldAssetReference]?, loaded: [String: CustomShapeWorldAssetReference]) throws {
        for id in Set(shapeIDs.filter { $0.hasPrefix("custom:") }) {
            guard let expected = saved?[id], expected.shapeID == id else {
                throw CustomShapeWorldRestoreError.missingSavedReference(id)
            }
            guard let actual = loaded[id], actual.shapeID == id else {
                throw CustomShapeWorldRestoreError.missingLoadedAsset(id)
            }
            // Revision is a locator, not an extra behavioral gate: an identical
            // regenerated mesh/source may safely retain this same physical state.
            guard expected.hasSameContent(as: actual) else {
                throw CustomShapeWorldRestoreError.changedAssetContent(id)
            }
        }
    }
}
