import Foundation
import BalloonCore

/// Explicit startup input, not a scan of all drafts or a new certification registry.
/// The existing App loader consumes these assets for renderer and World registration.
enum CustomShapeStartupAssetCollection {
    struct Loaded {
        let assets: [BalloonMeshAsset]
        let references: [String: CustomShapeWorldAssetReference]
    }

    static func load(baseAssets: [BalloonMeshAsset], snapshots: [CustomShapeCandidateStore.Snapshot],
                     registerAsset: (BalloonMeshAsset) -> Void) throws -> Loaded {
        var assets = baseAssets
        var references: [String: CustomShapeWorldAssetReference] = [:]
        var customAssets: [BalloonMeshAsset] = []
        for snapshot in snapshots {
            let m = snapshot.bundle.manifest
            guard let file = snapshot.bundle.files.first(where: { $0.role == .mesh }),
                  CustomShapeDigest.sha256(file.bytes) == m.assetSHA256,
                  CustomShapeDigest.sha256(snapshot.sourceSVG) == m.sourceSHA256 else { throw CustomShapeError.conflict }
            let asset = try BalloonMeshAsset.load(file.bytes)
            guard asset.shape == m.id.rawValue, asset.sourceSHA256 == m.sourceSHA256,
                  let shape = BalloonShape(rawValue: asset.shape), shape.isCustom else { throw CustomShapeError.conflict }
            let reference = CustomShapeWorldAssetReference(shapeID: m.id.rawValue,
                candidateRevision: snapshot.revision, assetSHA256: m.assetSHA256, sourceSHA256: m.sourceSHA256)
            // An ambiguous same-ID batch must not silently pick one content revision.
            if let old = references[m.id.rawValue] {
                guard old.assetSHA256 == reference.assetSHA256, old.sourceSHA256 == reference.sourceSHA256 else {
                    throw CustomShapeError.conflict
                }
                continue
            }
            // Existing same-ID startup bytes must also agree; never substitute another asset.
            if let old = assets.first(where: { $0.shape == asset.shape }) {
                guard old == asset else { throw CustomShapeError.conflict }
            } else {
                assets.append(asset)
                customAssets.append(asset)
            }
            references[m.id.rawValue] = reference
        }
        // All snapshot bindings checked before publishing any renderer registrations.
        for asset in customAssets { registerAsset(asset) }
        return Loaded(assets: assets, references: references)
    }
}
