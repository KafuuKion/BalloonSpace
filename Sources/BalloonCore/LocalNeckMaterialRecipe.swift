import Foundation
import CryptoKit

#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Restricted CPU material recipe, selected explicitly by the ordinary fresh
/// factory/World before the first seal. Default App routing remains unchanged;
/// archive restore requires an exact versioned recipe; noncalibrated laws remain unsupported.
/// Endpoint admissibility is not physical calibration or an equilibrium proof.
public struct LocalNeckMaterialRecipe {
    public enum Failure: Error, Equatable {
        case unsupportedIdentity, invalidReference, ownerMismatch, reserveFailure
        case unsupportedControl(String), invalidMaterialState(String)
    }
    public static let ruleIdentity = "approved-local-neck/D-taper-capped-N-DNMAX-reserve/frozen-fluid-surrogate/2-scale-aware"
    static let scalePolicyIdentity = "ordinary0.0625-16/scaled50um/pinned-endpoint-error2^-23/v1"
    /// Bound only to the five authenticated resources accepted by prepare().
    /// Exact endpoint proof receipt0f747918; no world-pose or physical certificate.
    static func reserve(sizeScale: Double) throws -> Double {
        guard sizeScale.isFinite, (0.0625...16).contains(sizeScale) else {
            throw Failure.unsupportedControl("local material requires admitted scale/calibrated fresh construction")
        }
        let numerical = sizeScale * 0x1p-23 // exact, normal binary64 over the admitted range
        return max(0.00005 * sizeScale, numerical)
    }
    public let identity: String
    public let archiveIdentity: OrdinaryMaterialArchive
    let asset: BalloonMeshAsset
    /// The exact admitted render asset. A caller receives a value copy; mutation
    /// cannot alter the recipe and is rejected by selected World registration.
    public var sourceBoundAsset: BalloonMeshAsset { asset }
    let rightJoin: Int
    let leftJoin: Int

    // The exact adapter hash gate is the only public constructor. In particular,
    // ordinary144 and approved-hole geometry cannot masquerade as these disks.
    #if BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT
    public static func prepare(indexData: Data, resourceData: Data, family: String,
                               policy: NC7LegacyGeometryAdapter.CompatibilityPolicy) throws -> Self {
        var asset = try NC7LegacyGeometryAdapter.makeAsset(indexData: indexData,
            resourceData: resourceData, family: family, policy: policy)
        #if BALLOON_NC7_ORDINARY_APP_CANDIDATE
        if family == "round" { asset.nc7OrdinaryGeometryIdentity = NC7OrdinaryGeometry.identity }
        #if BALLOON_NC7_ORDINARY_FAMILY_EXTENSION
        if family != "round" { asset.nc7OrdinaryGeometryIdentity = NC7OrdinaryFamilyGeometry.identity(for: policy) }
        #endif
        #endif
        let joins: (Int, Int)
        switch family {
        case "round": joins = (62, 62)
        case "heart": joins = (57, 57)
        case "bunny": joins = (60, 60)
        case "rabbit-cookie": joins = (59, 57)
        case "notes": joins = (61, 65)
        default: throw Failure.unsupportedIdentity
        }
        let identity = Self.ruleIdentity + "/" + family + "/" + policy.descriptor.sourceSHA256
        let archived = OrdinaryMaterialArchive(schemaVersion: 2, recipeIdentity: identity,
            family: family, resourceSHA256: policy.descriptor.sourceSHA256,
            scalePolicyIdentity: Self.scalePolicyIdentity, constitutiveLawIdentity: "calibrated",
            softnessPolicyIdentity: OrdinaryLocalNeckSoftness.identity)
        return Self(identity: identity, archiveIdentity: archived,
                    asset: asset, rightJoin: joins.0, leftJoin: joins.1)
    }
    #endif

    /// General capability for a registered, single connected body with its authored nozzle.
    /// No NC7 family membership, fixed join indices, or new material rests are inferred.
    // Capability of the existing preserved-material installer, not a general SVG
    // authoring requirement. Other topology keeps its existing construction path.
    static func supportsPreservedRegisteredAsset(_ asset: BalloonMeshAsset) -> Bool {
        asset.chambers.count == 1 && asset.chambers[0].kind == .blob &&
        asset.throats.count == 1 && asset.throats[0].isNozzle &&
        asset.loops.count == 1 && asset.nozzle.vertices.count == 6
    }

    static func preservingRegisteredAsset(_ asset: BalloonMeshAsset, family: String) throws -> Self {
        guard Self.supportsPreservedRegisteredAsset(asset) else { throw Failure.invalidReference }
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let digest=SHA256.hash(data:try encoder.encode(asset)).map{String(format:"%02x",$0)}.joined()
        let identity=OrdinaryMaterialArchive.preservedAssetRule + "/" + family + "/" + digest
        let archive=OrdinaryMaterialArchive(schemaVersion:3,recipeIdentity:identity,family:family,
            resourceSHA256:digest,scalePolicyIdentity:Self.scalePolicyIdentity,
            constitutiveLawIdentity:"calibrated",softnessPolicyIdentity:OrdinaryLocalNeckSoftness.identity)
        return Self(identity:identity,archiveIdentity:archive,asset:asset,rightJoin:0,leftJoin:0)
    }

    /// Ephemeral admission inputs. Validation is pure and grants no owner or certificate.
    struct ConstructionAdmission {
        let registeredAsset: BalloonMeshAsset?
        let sizeScale: Double
        let law: LatexLaw
    }
    struct WorldBirthAdmission {
        let construction: ConstructionAdmission
        let archiveOrigin: Bool
        var archiveIdentity: OrdinaryMaterialArchive? = nil
        let effectiveSoftness: Double
        let configuredSoftness: Double
        let currentSoftness: Double
        let configuredLaw: LatexLaw
    }
    func validateConstruction(_ admission: ConstructionAdmission) throws {
        guard admission.registeredAsset == sourceBoundAsset else { throw Failure.unsupportedIdentity }
        guard admission.sizeScale.isFinite, (0.0625...16).contains(admission.sizeScale), admission.law == .calibrated else {
            throw Failure.unsupportedControl("local material requires admitted scale/calibrated fresh construction")
        }
    }
    func validateWorldBirth(_ admission: WorldBirthAdmission) throws {
        if admission.archiveOrigin {
            guard admission.archiveIdentity?.matchesCurrentRecipe(archiveIdentity,
                effectiveSoftness: admission.effectiveSoftness) == true else { throw Failure.unsupportedIdentity }
        } else if admission.archiveIdentity != nil { throw Failure.unsupportedIdentity }
        _ = try OrdinaryLocalNeckSoftness.stiffnessGain(admission.effectiveSoftness)
        guard admission.configuredSoftness.isFinite, (0...100).contains(admission.configuredSoftness),
              admission.currentSoftness.isFinite, (0...100).contains(admission.currentSoftness) else {
            throw Failure.unsupportedControl("global softness outside ordinary range")
        }
        guard admission.configuredLaw == .calibrated else {
            throw Failure.unsupportedControl("initial local material law")
        }
        try validateConstruction(admission.construction)
    }

    struct Prepared {
        let owner: ObjectIdentifier
        let archiveIdentity: OrdinaryMaterialArchive
        let identity: String
        let sizeScale: Double
        let reservePolicy: String
        let rest: [Double]
        let originalRest: [Double]
        let standardLengths: [Double]
        let localEdges: [Int]
        let softness: Double
        let stiffnessGain: Double
    }

    /// Prepares exact edge ownership BEFORE installing it into the fresh object.
    /// Scaled reference reserve with a resource-bound numerical floor. Actual
    /// rounded cap/rest checks remain mandatory; no physical similarity is implied.
    func prepareForInstallation(_ balloon: SoftBalloon, sizeScale: Double = 1, softness: Double = 50) throws -> Prepared {
        let legacyRegions=try balloon.legacyRegionReferences()
        if archiveIdentity.preservesRegisteredAssetMaterial {
            try validateConstruction(.init(registeredAsset:asset,sizeScale:sizeScale,law:balloon.law))
            let standard=sizeScale == 1 ? asset.keyframes.standard : asset.keyframes.standard.map{$0 * sizeScale}
            guard legacyRegions.count == 2, legacyRegions.filter({!$0.isThroat}).count == 1,
                  balloon.keyframeSet?.standard == standard, balloon.vertexCount == asset.vertexCount else {throw Failure.ownerMismatch}
            let rests=balloon.restEdgeLengths
            return Prepared(owner:ObjectIdentifier(balloon),archiveIdentity:archiveIdentity,identity:identity,
                sizeScale:sizeScale,reservePolicy:Self.scalePolicyIdentity,rest:rests,originalRest:rests,
                standardLengths:standard.indices.map{standard[$0].distance(to:standard[balloon.nextVertex[$0]])},
                localEdges:[],softness:softness,stiffnessGain:try OrdinaryLocalNeckSoftness.stiffnessGain(softness))
        }

        let stiffnessGain = try OrdinaryLocalNeckSoftness.stiffnessGain(softness)
        let reserve = try Self.reserve(sizeScale: sizeScale)
        func scaled(_ frame: [Vector2]) -> [Vector2] {
            sizeScale == 1 ? frame : frame.map { $0 * sizeScale }
        }
        let deflated = scaled(asset.keyframes.deflated)
        let standardFrame = scaled(asset.keyframes.standard)
        let maximum = scaled(asset.keyframes.max)
        let n = asset.vertexCount
        guard balloon.law == .calibrated, balloon.vertexCount == n,
              balloon.latexMass == PhysicsConstants.latexMass,
              balloon.loopRanges.count == 1,
              balloon.keyframeSet?.standard == standardFrame,
              balloon.keyframeSet?.deflated == deflated,
              balloon.keyframeSet?.max == maximum,
              balloon.keyframeSet?.areaTables == legacyRegions.map({ region in
                  let values = asset.areaTables.first(where: { $0.regionName == region.name })?.values ?? []
                  return sizeScale == 1 ? values : values.map { $0 * sizeScale * sizeScale }
              }),
              legacyRegions.count == 2, legacyRegions[0].name == "body",
              legacyRegions[0].lambdaStd == BalloonCalibration.lambdaStd,
              legacyRegions[0].thicknessScale == 1,
              legacyRegions[1].name == "nozzle" else { throw Failure.ownerMismatch }
        let local = Array(2..<rightJoin) + Array((n - 1 - leftJoin)..<(n - 3))
        let standard = (0..<n).map { standardFrame[$0].distance(to: standardFrame[($0 + 1) % n]) }
        var rest = balloon.restEdgeLengths
        let capLambda = 0.999 * balloon.law.lambdaMax
        for edge in local {
            let next = (edge + 1) % n
            let d = deflated[edge].distance(to: deflated[next])
            let x = maximum[edge].distance(to: maximum[next])
            let old = rest[edge]
            // Edge midpoint in material-row coordinates, traversed root→body on
            // each side. Row22 is shoulder start, join is retained-body boundary.
            let right = edge < rightJoin
            let row = right ? Double(edge) + 0.5 : Double(n) - 1.5 - Double(edge)
            let join = Double(right ? rightJoin : leftJoin)
            let t = min(max((row - 22) / (join - 22), 0), 1)
            let smooth = t * t * (3 - 2 * t)
            let seed = min(d * (1 - smooth) + old * smooth, standard[edge])
            // Geometry reaches Float-backed render/snapshot paths. Envelope both
            // representations so rounding does not consume the stated reserve.
            func floatLength(_ frame: [Vector2]) -> Double {
                let a = Vector2(x: Double(Float(frame[edge].x)), y: Double(Float(frame[edge].y)))
                let b = Vector2(x: Double(Float(frame[next].x)), y: Double(Float(frame[next].y)))
                return a.distance(to: b)
            }
            let endpoint = max(max(d, max(standard[edge], x)),
                max(floatLength(deflated), max(floatLength(standardFrame), floatLength(maximum))))
            let floor = max(endpoint / (0.95 * capLambda), (endpoint + reserve) / capLambda)
            // Tiny outward numeric guard, not a cap relaxation. Endpoint reserve
            // is rechecked below rather than assumed from rounded coordinates.
            let selected = max(seed, floor * (1 + 1e-12))
            guard selected.isFinite, selected > 0, selected <= 1.30 * max(d, old),
                  selected <= standard[edge], standard[edge] > 0, x > 0 else { throw Failure.invalidReference }
            let cap = capLambda * selected
            guard cap - endpoint >= max(reserve, 0.05 * cap) else { throw Failure.reserveFailure }
            rest[edge] = selected
        }
        return Prepared(owner: ObjectIdentifier(balloon), archiveIdentity: archiveIdentity, identity: identity, sizeScale: sizeScale,
                        reservePolicy: Self.scalePolicyIdentity, rest: rest, originalRest: balloon.restEdgeLengths,
                        standardLengths: standard, localEdges: local, softness: softness, stiffnessGain: stiffnessGain)
    }

    /// Opt-in fresh construction returning the material body and its one existing
    /// GasNetwork, with installation completed before the first provenance seal.
    public func makeBalloon() throws -> (SoftBalloon, GasNetwork) {
        try MeshInstantiation.makeBalloon(asset: asset, materialPolicy: .authenticatedLocalNeck(self))
    }
}
#endif
