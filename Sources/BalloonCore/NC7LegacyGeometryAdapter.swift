import Foundation

#if BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT
/// Source-only candidate for the ordinary 1.x asset factory. This is not the
/// accepted-product bridge and does not change any WorldCommand or lifecycle.
/// ROUND remains the original API. Four additional families require their own
/// explicit policy and BALLOON_NC7_ORDINARY_FAMILY_EXTENSION. No startup effects.
public enum NC7LegacyGeometryAdapter {
    public enum Failure: Error, Equatable {
        case unsupportedFamily, unsupportedTopology, geometryPartition, geometricAreaTable
    }

    /// An explicit approximation from the current 1.x body/nozzle policy. Approval
    /// of the donor silhouette is NOT approval of this mechanical assignment.
    public struct FamilyDescriptor: Sendable {
        public let family: String
        public let sourceSHA256: String
        public let revision: String
        public let boundaryCount: Int
        public let interiorCount: Int
        public let triangleCount: Int
        public var totalCount: Int { boundaryCount + interiorCount }
        // No public custom descriptor or generic NC7 admission.
        fileprivate init(family: String, sourceSHA256: String, revision: String,
                         boundaryCount: Int, interiorCount: Int, triangleCount: Int) {
            self.family = family; self.sourceSHA256 = sourceSHA256; self.revision = revision
            self.boundaryCount = boundaryCount; self.interiorCount = interiorCount
            self.triangleCount = triangleCount
        }
    }

    /// Separate source-bound choices, deliberately sharing the current ordinary
    /// coefficients as an UNVALIDATED approximation. They do not adopt any donor
    /// physical field or claim D/N/MAX equilibrium, appendage or chamber parity.
    public enum CompatibilityPolicy: String, Sendable, CaseIterable {
        case current1xSingleBodyV1 = "nc7-legacy-round-current1x-single-body/1"
        #if BALLOON_NC7_ORDINARY_FAMILY_EXTENSION
        case heartCurrent1xSingleBodyV1 = "nc7-legacy-heart-current1x-single-body/1"
        case bunnyCurrent1xSingleBodyV1 = "nc7-legacy-bunny-current1x-single-body/1"
        case rabbitCookieCurrent1xSingleBodyV1 = "nc7-legacy-rabbit-cookie-current1x-single-body/1"
        case notesCurrent1xSingleBodyV1 = "nc7-legacy-notes-current1x-single-body/1"
        #endif
        public var identity: String { rawValue }
        public var endpointMechanicsValidated: Bool { false }
        public var bodyLambdaStd: Double { BalloonCalibration.lambdaStd }
        public var incomingNozzleLambdaStd: Double { PhysicsWorld.nozzleLambdaStd }
        public var law: LatexLaw { .calibrated }
        // The ordinary factory still owns default thickness, mass, final lambda
        // and rest allocation. These getters describe incoming metadata only.
        public var descriptor: FamilyDescriptor {
            switch self {
            case .current1xSingleBodyV1:
                return FamilyDescriptor(family: "round",
                    sourceSHA256: "77787f0a5698d1362bb39d6e70983a269cc1e7e4dadc169d2f97ffcd045e9a81",
                    revision: "selected-natural-A-L30-W2-20261004",
                    boundaryCount: 166, interiorCount: 578, triangleCount: 1320)
            #if BALLOON_NC7_ORDINARY_FAMILY_EXTENSION
            case .heartCurrent1xSingleBodyV1:
                return FamilyDescriptor(family: "heart",
                    sourceSHA256: "c467ebaf67a953dadc01f687af2de31f95a018abc662f67eabeca3f94143c91e",
                    revision: "selected-natural-A-L30-W2-20261004",
                    boundaryCount: 199, interiorCount: 880, triangleCount: 1957)
            case .bunnyCurrent1xSingleBodyV1:
                return FamilyDescriptor(family: "bunny",
                    sourceSHA256: "ac6a2171e82c0a877444a38ee387a3f94d353ed09adeb4dec648203605d15fec",
                    revision: "selected-natural-A-L30-W2-20261004",
                    boundaryCount: 235, interiorCount: 982, triangleCount: 2197)
            case .rabbitCookieCurrent1xSingleBodyV1:
                return FamilyDescriptor(family: "rabbit-cookie",
                    sourceSHA256: "c9498f8bc0fe63a66592627da6b3a059940b766ddd0ac96cc1d1280dedc2f447",
                    revision: "selected-natural-A-L30-W2-20261004",
                    boundaryCount: 226, interiorCount: 1085, triangleCount: 2394)
            case .notesCurrent1xSingleBodyV1:
                return FamilyDescriptor(family: "notes",
                    sourceSHA256: "80b96e5769140498ad4ce3c563b0dec02d40dce90dcfc8f8c991f086fb97d497",
                    revision: "selected-natural-A-L30-W2-notes-level-candidate-20261004",
                    boundaryCount: 267, interiorCount: 1145, triangleCount: 2555)
            #endif
            }
        }
    }
    // Retain the exact ROUND interface and identity for all existing callers.
    public static let policyIdentity = "nc7-legacy-round-current1x-single-body/1"
    public static let supportedFamily = "round"

    // Deliberate decoder whitelist. Never decode the envelope as BalloonMeshAsset.
    // Keyframes/LoopInfo/InteriorMesh contain geometry/topology only. NozzleIndices
    // has optional physical knobs, so it is reconstructed from the narrower type.
    private struct GeometricNozzle: Decodable {
        let regionName: String
        let vertices: [Int]
        let lips: [Int]
        let knot: [Int]
        let axis: Vector2
    }
    private struct Geometry: Decodable {
        let shape: String
        let vertexCount: Int
        let loops: [LoopInfo]
        let keyframes: Keyframes
        let nozzle: GeometricNozzle
        let interior: InteriorMesh
    }
    private struct Envelope: Decodable { let geometry_payload: Geometry }

    /// Produces the existing asset type for isolated/source fixtures. Coordinates,
    /// loops, keyframes, triangulation, interpolation weights and UV stay exact.
    /// The caller must explicitly choose the compatibility recipe. Registration,
    /// stepping, App activation and archive migration are intentionally not done here.
    public static func makeAsset(indexData: Data, resourceData: Data, family: String,
                                 policy: CompatibilityPolicy) throws -> BalloonMeshAsset {
        let descriptor = policy.descriptor
        guard family == descriptor.family else { throw Failure.unsupportedFamily }
        // The closed original-byte gate runs before our whitelist decode. It has no
        // dependency on any AcceptedDry/normal-birth/mixed-remap controller.
        let admitted = try AcceptedGeometryDisplayAsset.load(indexData: indexData,
            resourceData: resourceData, family: family)
        guard admitted.sourceSHA256 == descriptor.sourceSHA256,
              admitted.revision == descriptor.revision else { throw Failure.unsupportedFamily }
        let g = try JSONDecoder().decode(Envelope.self, from: admitted.sourceBytes).geometry_payload
        let n = g.vertexCount
        guard n == descriptor.boundaryCount, g.shape == family,
              g.interior.interiorPoints.count == descriptor.interiorCount,
              g.interior.triangles.count == descriptor.triangleCount, g.loops == [LoopInfo(kind: .outer, start: 0, count: n)],
              g.nozzle.regionName == "nozzle", g.nozzle.vertices == [n-3,n-2,n-1,0,1,2],
              g.nozzle.lips == [n-1,0], g.nozzle.knot == [n-2,1],
              g.nozzle.axis == Vector2(x: 0, y: -1) else { throw Failure.unsupportedTopology }

        // This geometric partition is created here; donor chamber/throat/material
        // fields are not decoded. The neck is not a new gas or liquid chamber.
        let bodyIDs = Array(2...(n-3))
        let nozzleIDs = g.nozzle.vertices
        for frame in [g.keyframes.deflated, g.keyframes.standard, g.keyframes.max] {
            let body = PolygonMath.signedArea(of: frame, indices: bodyIDs)
            let nozzle = PolygonMath.signedArea(of: frame, indices: nozzleIDs)
            let whole = PolygonMath.signedArea(of: frame, indices: Array(0..<n))
            guard body.isFinite, nozzle.isFinite, whole.isFinite,
                  body > 0, nozzle > 0, whole > 0, abs(body + nozzle - whole) < 1e-12 else {
                throw Failure.geometryPartition
            }
        }
        let chamber = PlannedChamber(name: "body", kind: .blob, vertexIDs: bodyIDs,
            lambdaStd: policy.bodyLambdaStd, adjacentThroats: [], adjacentChambers: [])
        let throat = PlannedThroat(name: "nozzle", vertexIDs: nozzleIDs,
            sideRanges: [(n-3)...(n-1), 0...2], neighbors: ["body"],
            lambdaStd: policy.incomingNozzleLambdaStd, isNozzle: true)
        let nozzle = NozzleIndices(regionName: "nozzle", vertices: nozzleIDs,
            lips: g.nozzle.lips, knot: g.nozzle.knot, axis: g.nozzle.axis)
        let tables = try [bodyIDs, nozzleIDs].enumerated().map { region, ids -> AreaTable in
            let values = (0..<AreaTable.sampleCount).map { sample -> Double in
                let t = 2 * Double(sample) / Double(AreaTable.sampleCount - 1)
                let a = t <= 1 ? g.keyframes.deflated : g.keyframes.standard
                let b = t <= 1 ? g.keyframes.standard : g.keyframes.max
                let f = t <= 1 ? t : t - 1
                let boundary = zip(a, b).map { $0 * (1 - f) + $1 * f }
                return PolygonMath.signedArea(of: boundary, indices: ids)
            }
            guard values.allSatisfy({ $0.isFinite && $0 > 0 }),
                  zip(values, values.dropFirst()).allSatisfy({ $0 < $1 }) else {
                throw Failure.geometricAreaTable
            }
            return AreaTable(regionName: region == 0 ? "body" : "nozzle", values: values)
        }
        // Compatibility metadata only: the ordinary SoftBalloon/GasNetwork factory
        // derives its own final rest allocation. Never import donor rest lengths.
        let restMetadata = (0..<n).map { edge -> Double in
            let bodyEdge = edge >= 2 && edge < n - 3
            let lambda = bodyEdge ? policy.bodyLambdaStd : policy.incomingNozzleLambdaStd
            return g.keyframes.standard[edge].distance(to: g.keyframes.standard[(edge + 1) % n]) / lambda
        }
        return BalloonMeshAsset(shape: family, sourceSVG: nil, sourceSHA256: admitted.sourceSHA256,
            vertexCount: n, loops: g.loops, keyframes: g.keyframes,
            unstretchedEdgeLength: restMetadata, lambdaMax: policy.law.lambdaMax,
            chambers: [chamber], throats: [throat], nozzle: nozzle,
            areaTables: tables, interior: g.interior)
    }
}
#endif
