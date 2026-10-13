import Foundation

extension BalloonMeshAsset {
    /// A closed, per-asset render policy; unchanged legacy assets never enter it.
    /// The source digest and recipe marker travel with the SAME value registered
    /// in PhysicsWorld and BalloonRenderer. This is not a world-save identity.
    public var usesNC7OrdinaryExactBoundary: Bool {
        #if BALLOON_NC7_ORDINARY_APP_CANDIDATE && BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT
        let round = nc7OrdinaryGeometryIdentity == NC7OrdinaryGeometry.identity
            && sourceSHA256 == NC7OrdinaryGeometry.sourceSHA256
            && shape == "round" && vertexCount == 166
        #if BALLOON_NC7_ORDINARY_FAMILY_EXTENSION
        return round || NC7OrdinaryFamilyGeometry.matchesExactBoundary(self)
        #else
        return round
        #endif
        #else
        return false
        #endif
    }
}

#if BALLOON_NC7_ORDINARY_APP_CANDIDATE && BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT
public enum NC7OrdinaryGeometry {
    public static let identity = "nc7-ordinary-round/current1x-single-body-v1/exact-boundary-v1"
    public static let sourceSHA256 = "77787f0a5698d1362bb39d6e70983a269cc1e7e4dadc169d2f97ffcd045e9a81"

    public static func makeAsset(indexData: Data, resourceData: Data) throws -> BalloonMeshAsset {
        var asset = try NC7LegacyGeometryAdapter.makeAsset(indexData: indexData,
            resourceData: resourceData, family: "round", policy: .current1xSingleBodyV1)
        asset.nc7OrdinaryGeometryIdentity = identity
        return asset
    }
}
#endif

#if BALLOON_NC7_ORDINARY_APP_CANDIDATE && BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT && BALLOON_NC7_ORDINARY_FAMILY_EXTENSION
/// Closed additions only. ROUND retains its reviewed factory and marker above.
public enum NC7OrdinaryFamilyGeometry {
    public typealias Policy = NC7LegacyGeometryAdapter.CompatibilityPolicy
    public static let addedPolicies: [Policy] = [.heartCurrent1xSingleBodyV1,
        .bunnyCurrent1xSingleBodyV1, .rabbitCookieCurrent1xSingleBodyV1, .notesCurrent1xSingleBodyV1]

    public static func identity(for policy: Policy) -> String {
        // Include the full recipe identity; two families can never share a marker.
        policy.identity + "/exact-boundary-v1"
    }
    public static func makeAsset(indexData: Data, resourceData: Data, family: String,
                                 policy: Policy) throws -> BalloonMeshAsset {
        guard addedPolicies.contains(policy), family == policy.descriptor.family else {
            throw NC7LegacyGeometryAdapter.Failure.unsupportedFamily
        }
        var asset = try NC7LegacyGeometryAdapter.makeAsset(indexData: indexData,
            resourceData: resourceData, family: family, policy: policy)
        asset.nc7OrdinaryGeometryIdentity = identity(for: policy)
        return asset
    }
    static func matchesExactBoundary(_ asset: BalloonMeshAsset) -> Bool {
        addedPolicies.contains { policy in
            let descriptor = policy.descriptor
            return asset.shape == descriptor.family
                && asset.sourceSHA256 == descriptor.sourceSHA256
                && asset.vertexCount == descriptor.boundaryCount
                && asset.nc7OrdinaryGeometryIdentity == identity(for: policy)
        }
    }
}
#endif
