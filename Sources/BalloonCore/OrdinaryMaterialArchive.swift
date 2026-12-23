import Foundation

/// Versioned recipe identity only. Live provenance, rest arrays and pending
/// gas/liquid operations are intentionally not persisted here.
public struct OrdinaryMaterialArchive: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var recipeIdentity: String
    public var family: String
    public var resourceSHA256: String
    public var scalePolicyIdentity: String
    public var constitutiveLawIdentity: String
    public var latexMass: Double? = nil
    public var referenceLambdaStd:Double? = nil
    public var effectiveReferenceLambdaStd:Double {referenceLambdaStd ?? BalloonCalibration.lambdaStd}
    public var effectiveLatexMass: Double {latexMass ?? PhysicsConstants.latexMass}
    /// Nil only for schema1, whose sole admitted local setting was neutral50.
    public var softnessPolicyIdentity: String? = nil
    public enum Failure: Error, Equatable { case unsupportedIdentity, unsupportedBackend }
    public static let preservedAssetRule = "registered-single-cavity/preserved-mechanical-material/v1"
    public var preservesRegisteredAssetMaterial: Bool { schemaVersion == 3 && recipeIdentity == Self.preservedAssetRule + "/" + family + "/" + resourceSHA256 }
    public static let rule = "approved-local-neck/D-taper-capped-N-DNMAX-reserve/frozen-fluid-surrogate/2-scale-aware"
    public static let scalePolicy = "ordinary0.0625-16/scaled50um/pinned-endpoint-error2^-23/v1"
    static let resources: [String: String] = [
        "round": "77787f0a5698d1362bb39d6e70983a269cc1e7e4dadc169d2f97ffcd045e9a81",
        "heart": "c467ebaf67a953dadc01f687af2de31f95a018abc662f67eabeca3f94143c91e",
        "bunny": "ac6a2171e82c0a877444a38ee387a3f94d353ed09adeb4dec648203605d15fec",
        "rabbit-cookie": "c9498f8bc0fe63a66592627da6b3a059940b766ddd0ac96cc1d1280dedc2f447",
        "notes": "84bbf6696a93f645a4f11b499f70c4799494920f27f799fbcb4d7dd1c331781d"
    ]
    /// The local-arc recipe changes edge stiffness and the contact-loaded neck.
    /// Preserved built-in assets retain their authored edges and use the same
    /// softness control for neck growth under load.
    public var hasAdjustableNeckMaterial: Bool {
        guard softnessPolicyIdentity == OrdinaryLocalNeckSoftness.identity else { return false }
        return schemaVersion == 2 || (preservesRegisteredAssetMaterial && BalloonShape(rawValue: family)?.isCustom == false)
    }
    /// Strict persisted-value admission; never clamp archive data.
    public func admitsSoftness(_ value: Double) -> Bool {
        guard value.isFinite, (0...100).contains(value) else { return false }
        if schemaVersion == 1 { return softnessPolicyIdentity == nil && value == 50 }
        return (schemaVersion == 2 || preservesRegisteredAssetMaterial) && softnessPolicyIdentity == OrdinaryLocalNeckSoftness.identity
    }
    /// Compatibility is intentionally asymmetric: only old neutral records migrate.
    public func matchesCurrentRecipe(_ recipe: Self, effectiveSoftness: Double) -> Bool {
        guard admitsSoftness(effectiveSoftness) else { return false }
        if preservesRegisteredAssetMaterial { return self == recipe }
        var upgraded = self
        upgraded.schemaVersion = 2
        upgraded.softnessPolicyIdentity = OrdinaryLocalNeckSoftness.identity
        return upgraded == recipe
    }
    public func validate(shape: BalloonShape, sizeScale: Double, sizeMultiplier: Double,
                         effectiveNeckSoftness: Double) throws {
        guard effectiveReferenceLambdaStd.isFinite,effectiveReferenceLambdaStd>1,effectiveLatexMass.isFinite,effectiveLatexMass>0 else {throw Failure.unsupportedIdentity}
        if preservesRegisteredAssetMaterial {
            guard admitsSoftness(effectiveNeckSoftness), family == shape.rawValue,
                  resourceSHA256.count == 64, resourceSHA256.allSatisfy({ "0123456789abcdef".contains($0) }),
                  scalePolicyIdentity == Self.scalePolicy, LatexLaw.materialIdentity(constitutiveLawIdentity) != nil,
                  sizeScale.isFinite && (0.0625...16).contains(sizeScale),
                  sizeMultiplier.isFinite && (0.25...4).contains(sizeMultiplier) else { throw Failure.unsupportedIdentity }
            return // Exact registered asset digest is independently checked by World.
        }
        guard admitsSoftness(effectiveNeckSoftness), family == shape.rawValue,
              Self.resources[family] == resourceSHA256,
              recipeIdentity == Self.rule + "/" + family + "/" + resourceSHA256,
              scalePolicyIdentity == Self.scalePolicy, LatexLaw.materialIdentity(constitutiveLawIdentity) != nil,
              sizeScale.isFinite && (0.0625...16).contains(sizeScale),
              sizeMultiplier.isFinite && (0.25...4).contains(sizeMultiplier) else { throw Failure.unsupportedIdentity }
    }
}

/// New physical resistance policy, not the historical Q71 inflation-timing law.
/// Dimensionless stiffness gain; inverse gain is the relative compliance.
/// Bounded engineering trial, not a calibrated material modulus.
public enum OrdinaryLocalNeckSoftness {
    public static let identity = "ordinary-local-elastic-gain/base4-rigid-v2"
    public static func stiffnessGain(_ value: Double) throws -> Double {
        guard value.isFinite, (0...100).contains(value) else {
            throw OrdinaryMaterialArchive.Failure.unsupportedIdentity
        }
        if value == 50 { return 1 } // exact legacy mechanical identity
        return exp2((50 - value) / 25) // 4 at0, 1 at50, 0.25 at100
    }
}
