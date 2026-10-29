#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
import CryptoKit

/// A copied observation of an actual private committed owner, never an archive.
struct NC7DonutChartReadback: Equatable {
    let incarnation: UUID, revision: UInt64, root: ObjectIdentifier
    let policyToken: SoftBalloon.DonutPublicationPolicy
    let liveNeckSoftness: Double, liveNeckGain: Double
    let frozenContourIdentity: String?
    let material: String, committedMeshDigest: String?
    let physicalReference: String, loopSizes: [Int]
    let positions: [Vector2], boundaryLambda: [Float]
    let boundaryOpticalMembraneStretch: [Float]
    let opticalMembraneStretchPolicyIdentity: String
    let displayShapes: [Float]
    let lambdaMax: Float
}

/// Independent chart proof bound to the same owner epoch as physical coverage.
struct NC7DonutProductChartAdmission {
    enum Failure: Error { case identity, stale, incomplete }
    struct GeometryReceipt {
        fileprivate let owner: ObjectIdentifier, incarnation: UUID, from: UInt64, to: UInt64, material: String
        let geometry: SelectedHoleIndependentChartRealizer.Geometry
    }
    struct Snapshot {
        fileprivate let owner: ObjectIdentifier, incarnation: UUID, revision: UInt64, root: ObjectIdentifier, material: String
        let geometry: SelectedHoleIndependentChartRealizer.Geometry
        let attributes: SelectedHoleIndependentChartRealizer.LogicalAttributes
        let readbackDigest: String
        let opticalMembraneStretch: [Float], attributeDigest: String
    }
    let realizer: SelectedHoleIndependentChartRealizer
    let material: String
    init(prepared: PreparedApprovedHoleGeometry, material: String) throws {
        guard prepared.content.family.rawValue == "donut", !material.isEmpty else { throw Failure.identity }
        realizer = try .init(prepared); self.material = material
    }
    private static func bits(_ p: [Vector2]) -> [UInt64] { p.flatMap { [$0.x.bitPattern, $0.y.bitPattern] } }
    private static func readbackDigest(_ r: NC7DonutChartReadback) -> String {
        let observation = NC7PerformanceObservation.begin("publication.readback-digest")
        defer { NC7PerformanceObservation.end(observation) }
        var e = SelectedHoleMappedMeshV5.Encoding(); e.string("donut-product-owner-readback/2-optical-membrane")
        e.string(r.incarnation.uuidString); e.u(r.revision); e.u(UInt64(UInt(bitPattern:r.root)))
        e.string(r.policyToken.transportIdentity)
        e.string(OrdinaryLocalNeckSoftness.identity); e.u(r.liveNeckSoftness.bitPattern); e.u(r.liveNeckGain.bitPattern)
        e.string(r.frozenContourIdentity ?? "unfrozen"); e.string(r.material); e.string(r.physicalReference); e.ints(r.loopSizes); e.string(r.committedMeshDigest ?? "missing"); e.points(r.positions)
        e.floats(r.boundaryLambda); e.string(r.opticalMembraneStretchPolicyIdentity); e.floats(r.boundaryOpticalMembraneStretch); e.floats(r.displayShapes); e.u(UInt64(r.lambdaMax.bitPattern)); return e.hash
    }
    func verify(_ pose: [Vector2], owner: SoftBalloon, incarnation: UUID, from: UInt64, to: UInt64) throws -> GeometryReceipt {
        guard to == from || (from < UInt64.max && to == from + 1) else { throw Failure.identity }
        return .init(owner: ObjectIdentifier(owner), incarnation: incarnation, from: from, to: to,
            material: material, geometry: try realizer.realizeChart(pose))
    }
    func authorize(_ r: GeometryReceipt, pose: [Vector2], owner: SoftBalloon, incarnation: UUID, revision: UInt64, committed: Bool) throws {
        guard r.owner == ObjectIdentifier(owner), r.incarnation == incarnation,
              (committed ? r.to : r.from) == revision, r.material == material,
              r.geometry.reference == realizer.prepared.referenceIdentity,
              r.geometry.policy == realizer.identity, Self.bits(pose) == Self.bits(r.geometry.boundary) else { throw Failure.stale }
    }
    func finalize(_ receipt: GeometryReceipt, source: SoftBalloon) throws -> Snapshot {
        let observation = NC7PerformanceObservation.begin("publication.finalize-attributes")
        defer { NC7PerformanceObservation.end(observation) }
        let before = try source.copyDonutChartReadback()
        try authorize(receipt, pose: before.positions, owner: source, incarnation: before.incarnation, revision: before.revision, committed: true)
        guard before.material == material, before.committedMeshDigest == receipt.geometry.digest else { throw Failure.stale }
        let a = try realizer.logicalAttributes(receipt.geometry, boundaryLambda: before.boundaryLambda,
            displayShapes: before.displayShapes, lambdaMax: before.lambdaMax)
        guard before.opticalMembraneStretchPolicyIdentity == OpticalMembraneStretchPolicy.identity else { throw Failure.identity }
        let optical = try realizer.logicalAttributes(receipt.geometry, boundaryLambda: before.boundaryOpticalMembraneStretch,
            displayShapes: before.displayShapes, lambdaMax: before.lambdaMax).lambda
        var attribute = SelectedHoleMappedMeshV5.Encoding(); attribute.string("product-chart-attributes/2-optical-membrane")
        attribute.string(a.digest); attribute.string(before.opticalMembraneStretchPolicyIdentity); attribute.floats(optical)
        let attributeDigest = attribute.hash
        let after = try source.copyDonutChartReadback()
        guard Self.readbackDigest(before) == Self.readbackDigest(after) else { throw Failure.stale }
        var e = SelectedHoleMappedMeshV5.Encoding(); e.string(Self.readbackDigest(before)); e.string(receipt.geometry.digest); e.string(attributeDigest)
        return .init(owner: ObjectIdentifier(source), incarnation: before.incarnation, revision: before.revision,
            root: before.root, material: material, geometry: receipt.geometry, attributes: a, readbackDigest: e.hash, opticalMembraneStretch: optical, attributeDigest: attributeDigest)
    }
    func authorize(_ s: Snapshot, source: SoftBalloon) throws {
        let r = try source.copyDonutChartReadback()
        var e = SelectedHoleMappedMeshV5.Encoding(); e.string(Self.readbackDigest(r)); e.string(s.geometry.digest); e.string(s.attributeDigest)
        guard s.owner == ObjectIdentifier(source), s.incarnation == r.incarnation, s.revision == r.revision,
              s.root == r.root, s.material == material, r.material == material,
              r.committedMeshDigest == s.geometry.digest, s.geometry.reference == realizer.prepared.referenceIdentity,
              s.geometry.policy == realizer.identity, s.readbackDigest == e.hash else { throw Failure.stale }
    }
    func publication(_ s: Snapshot, source: SoftBalloon, balloonID: BalloonID) throws -> NC7DonutAuthenticatedChartPublication {
        let observation = NC7PerformanceObservation.begin("publication.authenticate")
        defer { NC7PerformanceObservation.end(observation) }
        try authorize(s, source: source)
        let state = try source.copyDonutChartReadback()
        let physicalReference = state.physicalReference, loopSizes = state.loopSizes
        let binding = SelectedHoleRenderPayload.Binding(balloonID: balloonID, shape: "donut", incarnation: s.incarnation,
            revision: s.revision, committedRoot: String(UInt(bitPattern:s.root)),
            sourceIdentity: NC7DonutProductPreparationCapabilities.sourceIdentity,
            atlasIdentity: realizer.prepared.preparationReceipt.resourceSHA256, referenceIdentity: s.geometry.reference,
            policyIdentity: s.geometry.policy, materialIdentity: material, geometryDigest: s.geometry.digest,
            attributeDigest: s.attributeDigest, readbackDigest: s.readbackDigest)
        let p = try NC7DonutAuthenticatedChartPublication(binding: binding, physicalReference: physicalReference,
            policyToken: state.policyToken, geometry: s.geometry, attributes: s.attributes, opticalMembraneStretch: s.opticalMembraneStretch, loopSizes: loopSizes)
        try authorize(s, source: source)
        return p
    }
}

/// Immutable, non-Codable production-consumer data. Its constructor is confined
/// to the private-owner publication bridge above. It conveys no execution permit.
struct NC7DonutAuthenticatedChartPublication: Equatable, @unchecked Sendable {
    static func ==(a: Self, b: Self) -> Bool {
        a.expected == b.expected && a.geometry.provenance == b.geometry.provenance && a.logicalLambda == b.logicalLambda && a.logicalShape == b.logicalShape && a.logicalDistance == b.logicalDistance && a.logicalOpticalMembraneStretch == b.logicalOpticalMembraneStretch && a.opticalMembraneStretchPolicyIdentity == b.opticalMembraneStretchPolicyIdentity && a.loopSizes == b.loopSizes
    }
    enum Consumer: String { case productNormalAppearanceV1 }
    struct Expected: Equatable, Sendable {
        let ownerBinding: SelectedHoleRenderPayload.Binding
        let physicalReference: String, transportDigest: String
        let worldPublication: NC7DonutPublicationGate.WorldPublication?
        let policyToken: SoftBalloon.DonutPublicationPolicy?
        // Defaults preserve standalone construction/forgery-control source APIs.
        // An unscoped expectation is never accepted by a World publication gate.
        init(ownerBinding: SelectedHoleRenderPayload.Binding, physicalReference: String, transportDigest: String,
             worldPublication: NC7DonutPublicationGate.WorldPublication? = nil,
             policyToken: SoftBalloon.DonutPublicationPolicy? = nil) {
            self.ownerBinding = ownerBinding; self.physicalReference = physicalReference
            self.transportDigest = transportDigest; self.worldPublication = worldPublication
            self.policyToken = policyToken
        }
    }
    struct Receipt {
        let expected: Expected
        let consumer: Consumer
        fileprivate init(expected: Expected, consumer: Consumer) { self.expected = expected; self.consumer = consumer }
    }
    static let policy = "productNormalAppearanceV1"
    static let contract = "donut-authenticated-independent-chart-normal-appearance/2-optical-membrane"
    static let frame = "body-local-Float/1-physical-bbox-midpoint-Double-origin"
    let ownerBinding: SelectedHoleRenderPayload.Binding
    let physicalReference: String, transportDigest: String
    let policyToken: SoftBalloon.DonutPublicationPolicy
    let worldPublication: NC7DonutPublicationGate.WorldPublication?
    let geometry: SelectedHoleIndependentChartRealizer.Geometry
    let logicalLambda: [Float], logicalShape: [Float], logicalDistance: [Float], loopSizes: [Int]
    let logicalOpticalMembraneStretch: [Float]
    let opticalMembraneStretchPolicyIdentity: String
    var expected: Expected { .init(ownerBinding: ownerBinding, physicalReference: physicalReference,
        transportDigest: transportDigest, worldPublication: worldPublication, policyToken: policyToken) }
    fileprivate init(binding: SelectedHoleRenderPayload.Binding, physicalReference: String,
        policyToken: SoftBalloon.DonutPublicationPolicy, geometry: SelectedHoleIndependentChartRealizer.Geometry,
        attributes: SelectedHoleIndependentChartRealizer.LogicalAttributes, opticalMembraneStretch: [Float], loopSizes: [Int]) throws {
        ownerBinding = binding; self.physicalReference = physicalReference; self.geometry = geometry
        self.policyToken = policyToken; worldPublication = nil
        logicalLambda = attributes.lambda; logicalShape = attributes.regionShape; logicalDistance = attributes.boundaryDistance
        self.loopSizes = loopSizes
        logicalOpticalMembraneStretch = opticalMembraneStretch
        opticalMembraneStretchPolicyIdentity = OpticalMembraneStretchPolicy.identity
        transportDigest = try Self.digest(binding, physicalReference, geometry, logicalLambda, logicalShape, logicalDistance,
            loopSizes, optical: logicalOpticalMembraneStretch, opticalPolicy: opticalMembraneStretchPolicyIdentity, policyToken: policyToken, worldPublication: nil)
    }
    /// Bind authenticated owner data to one fresh World publication. This only
    /// adds transport freshness; it cannot manufacture owner/chart authority.
    func bound(to worldPublication: NC7DonutPublicationGate.WorldPublication) throws -> Self {
        try Self(self, worldPublication: worldPublication)
    }
    private init(_ original: Self, worldPublication: NC7DonutPublicationGate.WorldPublication) throws {
        guard original.worldPublication == nil else { throw NC7DonutProductChartAdmission.Failure.stale }
        ownerBinding = original.ownerBinding; physicalReference = original.physicalReference
        geometry = original.geometry; logicalLambda = original.logicalLambda
        logicalOpticalMembraneStretch = original.logicalOpticalMembraneStretch
        opticalMembraneStretchPolicyIdentity = original.opticalMembraneStretchPolicyIdentity
        logicalShape = original.logicalShape; logicalDistance = original.logicalDistance; loopSizes = original.loopSizes
        policyToken = original.policyToken; self.worldPublication = worldPublication
        transportDigest = try Self.digest(ownerBinding, physicalReference, geometry, logicalLambda, logicalShape,
            logicalDistance, loopSizes, optical: logicalOpticalMembraneStretch, opticalPolicy: opticalMembraneStretchPolicyIdentity, policyToken: policyToken, worldPublication: worldPublication)
    }
    private static func digest(_ b: SelectedHoleRenderPayload.Binding, _ physical: String,
        _ g: SelectedHoleIndependentChartRealizer.Geometry, _ lambda: [Float], _ shape: [Float], _ distance: [Float], _ loops: [Int],
        optical: [Float], opticalPolicy: String, policyToken: SoftBalloon.DonutPublicationPolicy, worldPublication: NC7DonutPublicationGate.WorldPublication?) throws -> String {
        guard b.shape == "donut", b.sourceIdentity == NC7DonutProductPreparationCapabilities.sourceIdentity,
              b.atlasIdentity == PreparedApprovedHoleGeometry.Family.donut.descriptor.resourceSHA256,
              b.referenceIdentity == g.reference, b.policyIdentity == g.policy, b.geometryDigest == g.digest,
              g.hashExecuted, g.hashEscrow == (g.provenance.count + 7) / 8,
              g.work >= g.capacity.bookkeepingWork, g.work <= g.capacity.limit else { throw NC7DonutProductChartAdmission.Failure.identity }
        _ = try SelectedHoleIndependentChartRealizer.authenticateSourceDeclaration(g, source: g.source,
            resource: b.atlasIdentity, reference: b.referenceIdentity, schema: 1, conversion: 1)
        let n = g.logicalWorld.count
        guard opticalPolicy == OpticalMembraneStretchPolicy.identity, optical.count == n,
              optical.allSatisfy({ $0.isFinite && $0 >= 0 }),
              n > 0, n <= 4096, lambda.count == n, shape.count == n, distance.count == n,
              g.logicalUV.count == n, g.logicalLocalFloat.count == n, g.drawToLogical.count <= n,
              g.logicalToDraw.count == n, g.triangles.count <= 8192, g.boundary.count <= n,
              loops.count == 2, loops.allSatisfy({ $0 >= 3 && $0 <= 4096 }), loops.reduce(0,+) == g.boundary.count,
              g.provenance.count <= 8*1024*1024, lambda.allSatisfy(\.isFinite), shape.allSatisfy(\.isFinite), distance.allSatisfy(\.isFinite),
              SHA256.hash(data:g.provenance).map({ String(format:"%02x",$0) }).joined() == g.digest else { throw NC7DonutProductChartAdmission.Failure.identity }
        var e = SelectedHoleMappedMeshV5.Encoding(); e.string(contract); e.string(policy); e.string(frame)
        e.string(String(b.balloonID)); e.string(b.shape); e.string(b.incarnation.uuidString); e.u(b.revision)
        for s in [b.committedRoot,b.sourceIdentity,b.atlasIdentity,b.referenceIdentity,b.policyIdentity,b.materialIdentity,b.geometryDigest,b.attributeDigest,b.readbackDigest,physical] {
            guard !s.isEmpty, s.utf8.count <= 4096 else { throw NC7DonutProductChartAdmission.Failure.identity }; e.string(s)
        }
        e.string(policyToken.transportIdentity)
        if let epoch = worldPublication {
            e.string("donut-world-publication/1"); e.string(epoch.worldIncarnation.uuidString); e.u(epoch.generation)
        } else { e.string("unscoped-owner-publication") }
        e.ints(loops); e.floats(lambda); e.floats(shape); e.floats(distance); e.string(opticalPolicy); e.floats(optical); return e.hash
    }
    func consume(expected: Expected, balloonID: BalloonID, shape: BalloonShape, physicalReference: String?, physicalBoundary: [SIMD2<Float>], loopSizes: [Int], consumer: Consumer) throws -> Receipt {
        let observation = NC7PerformanceObservation.begin("publication.consume")
        defer { NC7PerformanceObservation.end(observation) }
        guard balloonID == ownerBinding.balloonID, shape.rawValue == ownerBinding.shape, physicalReference == self.physicalReference,
              expected == self.expected, loopSizes == self.loopSizes, physicalBoundary.count == geometry.boundary.count,
              physicalBoundary.indices.allSatisfy({ physicalBoundary[$0].x.bitPattern == Float(geometry.boundary[$0].x).bitPattern && physicalBoundary[$0].y.bitPattern == Float(geometry.boundary[$0].y).bitPattern }),
              try Self.digest(ownerBinding, self.physicalReference, geometry, logicalLambda, logicalShape, logicalDistance, self.loopSizes,
                optical: logicalOpticalMembraneStretch, opticalPolicy: opticalMembraneStretchPolicyIdentity, policyToken: policyToken, worldPublication: worldPublication) == transportDigest else { throw NC7DonutProductChartAdmission.Failure.identity }
        return .init(expected: expected, consumer: consumer)
    }
}
#endif
