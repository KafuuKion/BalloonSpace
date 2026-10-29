#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
#if (BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
import CryptoKit

/// Exact-resource geometry only. No owner, material law, inventory or runtime admission.
/// All values are immutable copies. Construction authenticates original raw bytes;
/// a uniform-scale derivative retains that canonical source and obtains a new identity.
public struct PreparedApprovedHoleGeometry: Sendable {
    public static let acceptedIndexSHA256 = "087316d54b9a5de0efe0df0d290abbfc64ab5dc40bd37c0730bf646dd4d0888f"
    public enum Family: String, CaseIterable, Sendable {
        case donut, treble
        public var descriptor: Descriptor {
            switch self {
            case .donut: return Descriptor(resourceSHA256: "25ec6b0b44b3b040513e145d490063d680159bd67d60141b06e49b0129f68dfb", resourceBytes: 2_903_827, outerCount: 195, boundaryCount: 243, interiorCount: 1175, triangleCount: 2593)
            case .treble: return Descriptor(resourceSHA256: "773a42ea842cb35a1278b271c8f30a98e4f86bbd0b04422849f1d27efb8edb64", resourceBytes: 3_921_039, outerCount: 237, boundaryCount: 285, interiorCount: 1110, triangleCount: 2505)
            }
        }
    }
    public struct Descriptor: Sendable {
        public let resourceSHA256: String
        public let resourceBytes: Int
        public let outerCount: Int
        public let boundaryCount: Int
        public let interiorCount: Int
        public let triangleCount: Int
        public var totalCount: Int { boundaryCount + interiorCount }
        fileprivate init(resourceSHA256: String, resourceBytes: Int, outerCount: Int, boundaryCount: Int, interiorCount: Int, triangleCount: Int) {
            self.resourceSHA256 = resourceSHA256; self.resourceBytes = resourceBytes
            self.outerCount = outerCount; self.boundaryCount = boundaryCount
            self.interiorCount = interiorCount; self.triangleCount = triangleCount
        }
    }
    public static let referenceVersion = "approved-A-W2-L30-hole/geometry-reference/1"
    public static let interpolationVersion = "source-piecewise-D-N-MAX-exact-endpoints-binary64/1"
    public static let mappingVersion = "source-ordered-weights-nozzle-last-max-weight-first-tie/1"
    public static let policyVersion = "exact-approved-annulus-positive-full-mesh-binary64-float32-map/1"
    public static let uniformScalePolicyVersion = "approved-hole/authenticated-source-uniform-scale/1"
    public static let scaledPoseAreaPolicyVersion = "finite-point-signed-area/existing-bounded-expansion-with-safe-fallback/1"
    public static let lengthTolerance = 1e-12
    public static let areaTolerance = 1e-18
    public static let partitionTolerance = 1e-12

    public typealias Frames = HoleGeometryKernel.Frames
    public typealias Loop = HoleGeometryKernel.Loop
    public typealias Nozzle = HoleGeometryKernel.Nozzle
    public typealias Weights = HoleGeometryKernel.Weights
    public typealias Mapping = HoleGeometryKernel.Mapping
    public typealias AreaTable = HoleGeometryKernel.AreaTable
    public typealias Edge = HoleGeometryKernel.Edge
    public struct Content: Equatable, Sendable {
        public let rawIndex: Data
        public let family: Family
        public let rawResource: Data
        public let schema: String
        public let frames: Frames
        public let loops: [Loop]
        public let nozzle: Nozzle
        public let mapping: Mapping
        public let bodyOuter: [Int]
        public let bodyHole: [Int]
        public let bodyMembers: [Int]
        public let nozzleMembers: [Int]
        public let bodyMembrane: [Edge]
        public let nozzleMembrane: [Edge]
        public let bodyFluidCap: Edge
        public let nozzleFluidCap: Edge
        /// body=0, nozzle=1. Shared roots use nozzle-last ownership for rendering only.
        public let renderRegionByVertex: [Int]
        public let areaTables: [AreaTable]
    }
    public struct Parameters: Equatable, Sendable {
        public let body: Double
        public let nozzle: Double
        public init(body: Double, nozzle: Double) { self.body = body; self.nozzle = nozzle }
    }
    public struct TriangleFailure: Equatable, Sendable {
        public let triangleIndex: Int
        public let vertexIDs: [Int]
        public let doubleArea: Double
        public let floatMappedArea: Double
    }
    public enum Reason: String, Sendable {
        case resourceIdentity, decoding, sourceLayout, mappingTopology, referenceIdentity
        case parameters, finalBoundary, nonpositiveMappedTriangle, boundaryDomain, meshPartition
    }
    public struct Refusal: Error, Sendable {
        public let reason: Reason
        public let referenceIdentity: String?
        public let parameters: Parameters?
        public let triangles: [TriangleFailure]
        public let detail: String
    }
    public typealias TopologyReceipt = HoleGeometryKernel.TopologyReceipt
    public struct GeometryReceipt: Sendable {
        public let referenceIdentity: String
        public let policyVersion: String
        public let parameters: Parameters?
        /// Receipt covers ONLY these actual positions, not future transformed goals.
        public let finalBoundary: [Vector2]
        public let doubleMappedMesh: [Vector2]
        public let sequentialFloatMappedMesh: [Vector2]
        public let minimumDoubleDoubledArea: Double
        public let minimumFloatMappedDoubledArea: Double
        public let topology: TopologyReceipt
    }
    public struct SampleReceipt: Sendable {
        public let parameter: Double
        public let minimumDoubleDoubledArea: Double
        public let minimumFloatMappedDoubledArea: Double
    }
    public struct PartitionReceipt: Sendable {
        public let parameter: Double
        public let areaResidual: Double
        public let firstMomentResidual: Vector2
    }
    public struct PreparationReceipt: Sendable {
        public let resourceSHA256: String
        public let referenceIdentity: String
        public let topology: TopologyReceipt
        /// Samples only. No continuum, reachable-state, translated-screen or native certificate.
        public let commonParameterSamples: [SampleReceipt]
        public let storedFrameCapPartitions: [PartitionReceipt]
    }
    public enum GoalResult: Sendable {
        case geometry(GeometryReceipt)
        case refused(Refusal)
    }
    public struct IdentityReceipt: Sendable { public let referenceIdentity: String }

    public let content: Content
    public let sizeScale: Double
    public let referenceIdentity: String
    public let preparationReceipt: PreparationReceipt
    private let bodyDomain: OrientedBoundaryDomain
    private let nozzleDomain: OrientedBoundaryDomain
    private let physicalDomain: OrientedBoundaryDomain
    private struct CanonicalSource: Sendable {
        let content: Content
        let receipt: PreparationReceipt
    }
    private let canonicalSource: CanonicalSource

    private struct Envelope: Decodable {
        let format: String
        let family: String
        let geometry_revision: String
        let geometry_payload: Source
    }
    private struct Source: Decodable {
        let schema: String
        let shape: String
        let vertexCount: Int
        let loops: [Loop]
        let nozzle: Nozzle
        let keyframes: Frames
        let interior: Mapping
    }
    private init(content: Content, identity: String, receipt: PreparationReceipt,
                 body: OrientedBoundaryDomain, nozzle: OrientedBoundaryDomain,
                 physical: OrientedBoundaryDomain, sizeScale: Double = 1,
                 canonicalSource: CanonicalSource? = nil) {
        self.content = content; self.sizeScale = sizeScale
        referenceIdentity = identity; preparationReceipt = receipt
        bodyDomain = body; nozzleDomain = nozzle; physicalDomain = physical
        self.canonicalSource = canonicalSource ?? CanonicalSource(content: content, receipt: receipt)
    }
    private static func refusal(_ reason: Reason, _ detail: String) -> Refusal {
        Refusal(reason: reason, referenceIdentity: nil, parameters: nil, triangles: [], detail: detail)
    }
    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    /// Authenticate both original byte strings before a geometry-only whitelist decode.
    /// This does not decode donor chambers, stocks, material, lambda or rest metadata.
    public static func prepare(indexData: Data, resourceData raw: Data, family: Family,
                               sizeScale: Double = 1) throws -> Self {
        let canonical = try prepareUnscaled(indexData: indexData, resourceData: raw, family: family)
        return try canonical.scaled(to: sizeScale)
    }
    private static func prepareUnscaled(indexData: Data, resourceData raw: Data, family: Family) throws -> Self {
        let d = family.descriptor
        guard hash(indexData) == acceptedIndexSHA256,
              raw.count == d.resourceBytes, hash(raw) == d.resourceSHA256 else {
            throw refusal(.resourceIdentity, "Exact accepted index and complete family resource bytes required.")
        }
        let e: Envelope
        do { e = try JSONDecoder().decode(Envelope.self, from: raw) }
        catch { throw refusal(.decoding, String(describing: error)) }
        let s = e.geometry_payload
        let outer = Array(2...(d.outerCount - 3)), hole = Array(d.outerCount..<d.boundaryCount)
        let nozzleIDs = [d.outerCount - 3, d.outerCount - 2, d.outerCount - 1, 0, 1, 2]
        guard e.format == "balloon-selection-geometry/1.0", e.family == family.rawValue,
              e.geometry_revision == "selected-natural-A-L30-W2-20261004",
              s.schema == "balloonmesh/1.1", s.shape == family.rawValue,
              s.vertexCount == d.boundaryCount,
              s.loops == [Loop(kind: "outer", start: 0, count: d.outerCount), Loop(kind: "hole", start: d.outerCount, count: 48)],
              s.nozzle == Nozzle(regionName: "nozzle", vertices: nozzleIDs, knot: [d.outerCount - 2, 1], lips: [d.outerCount - 1, 0], axis: Vector2(x: 0, y: -1)),
              [s.keyframes.deflated, s.keyframes.standard, s.keyframes.max].allSatisfy({ $0.count == d.boundaryCount && $0.allSatisfy(HoleGeometryKernel.finite) }),
              s.interior.interiorPoints.count == d.interiorCount, s.interior.meanValueWeights.count == d.interiorCount,
              s.interior.triangles.count == d.triangleCount, s.interior.uv.count == d.totalCount,
              s.interior.boundaryDistance.count == d.totalCount,
              s.interior.uv.allSatisfy(HoleGeometryKernel.finite), s.interior.interiorPoints.allSatisfy(HoleGeometryKernel.finite),
              s.interior.boundaryDistance.allSatisfy({ $0.isFinite }),
              s.interior.meanValueWeights.allSatisfy({ row in
                  row.indices.count == row.weights.count && !row.indices.isEmpty &&
                  Set(row.indices).count == row.indices.count && row.indices.allSatisfy({ (0..<d.boundaryCount).contains($0) }) &&
                  row.weights.allSatisfy({ $0.isFinite }) && abs(row.weights.reduce(0, +) - 1) < 1e-12
              }) else { throw refusal(.sourceLayout, "Counts, source order, nozzle roles or mapping differ from this exact family.") }
        let body = try OrientedBoundaryDomain(outer: outer, holes: [hole])
        let nozzle = try OrientedBoundaryDomain(outer: nozzleIDs)
        let physical = try OrientedBoundaryDomain(outer: Array(0..<d.outerCount), holes: [hole])
        var next = Array(repeating: 0, count: d.boundaryCount)
        for loop in s.loops { for i in 0..<loop.count { next[loop.start + i] = loop.start + (i + 1) % loop.count } }
        let bEdges = try body.membraneEdges(nextVertex: next).map { Edge(a: $0.a, b: $0.b) }
        let nEdges = try nozzle.membraneEdges(nextVertex: next).map { Edge(a: $0.a, b: $0.b) }
        let physicalEdges = physical.edges.map { Edge(a: $0.a, b: $0.b) }
        guard body.vertexIDs.count == d.boundaryCount - 4, bEdges.count == d.boundaryCount - 5, nEdges.count == 5,
              Set(body.vertexIDs).intersection(nozzleIDs) == Set([d.outerCount - 3, 2]),
              Set(bEdges).isDisjoint(with: Set(nEdges)), Set(bEdges + nEdges) == Set(physicalEdges),
              !Set(physicalEdges).contains(Edge(a: d.outerCount - 3, b: 2)), !Set(physicalEdges).contains(Edge(a: 2, b: d.outerCount - 3))
        else { throw refusal(.sourceLayout, "Membership, physical edges or root caps differ.") }
        let topology = try HoleGeometryKernel.validateTopology(s.interior.triangles, boundary: Set(physicalEdges),
            boundaryCount: d.boundaryCount, totalCount: d.totalCount)
        let normalMap = HoleGeometryKernel.map(s.keyframes.standard, mapping: s.interior, float: false)
        guard zip(normalMap.dropFirst(d.boundaryCount), s.interior.interiorPoints).allSatisfy({ ($0 - $1).length <= 1e-12 }) else {
            throw refusal(.sourceLayout, "Stored NORMAL interior differs from source-ordered mapping.")
        }
        var bodyAreas: [Double] = [], nozzleAreas: [Double] = []
        for i in 0..<65 {
            let p = HoleGeometryKernel.interpolate(s.keyframes, -1 + 2 * Double(i) / 64)
            bodyAreas.append(try body.signedMeasure(in: p).area)
            nozzleAreas.append(try nozzle.signedMeasure(in: p).area)
        }
        guard [bodyAreas, nozzleAreas].allSatisfy({ a in
            a.count == 65 && a.allSatisfy({ $0.isFinite && $0 > 0 }) && zip(a, a.dropFirst()).allSatisfy({ $0 < $1 })
        }) else { throw refusal(.sourceLayout, "Exact signed-domain tables must have 65 strictly increasing entries.") }
        var regionMap = Array(repeating: 0, count: d.boundaryCount)
        for id in nozzleIDs { regionMap[id] = 1 }
        for row in s.interior.meanValueWeights {
            var best = -Double.infinity, region = 0
            for (id, weight) in zip(row.indices, row.weights) {
                if weight > best { best = weight; region = regionMap[id] }
            }
            regionMap.append(region)
        }
        let content = Content(rawIndex: indexData, family: family, rawResource: raw, schema: s.schema, frames: s.keyframes, loops: s.loops,
            nozzle: s.nozzle, mapping: s.interior, bodyOuter: outer, bodyHole: hole,
            bodyMembers: body.vertexIDs, nozzleMembers: nozzleIDs, bodyMembrane: bEdges, nozzleMembrane: nEdges,
            bodyFluidCap: Edge(a: d.outerCount - 3, b: 2), nozzleFluidCap: Edge(a: 2, b: d.outerCount - 3), renderRegionByVertex: regionMap,
            areaTables: [AreaTable(regionName: "body", values: bodyAreas), AreaTable(regionName: "nozzle", values: nozzleAreas)])
        let identity = digest(content)
        let empty = PreparationReceipt(resourceSHA256: d.resourceSHA256, referenceIdentity: identity, topology: topology,
                                       commonParameterSamples: [], storedFrameCapPartitions: [])
        let reference = Self(content: content, identity: identity, receipt: empty, body: body, nozzle: nozzle, physical: physical)
        var samples: [SampleReceipt] = [], partitions: [PartitionReceipt] = []
        for i in 0..<65 {
            let parameter = -1 + 2 * Double(i) / 64
            let p = HoleGeometryKernel.interpolate(s.keyframes, parameter)
            let r = try reference.checkedBoundary(p, parameters: Parameters(body: parameter, nozzle: parameter))
            samples.append(SampleReceipt(parameter: parameter, minimumDoubleDoubledArea: r.minimumDoubleDoubledArea,
                                         minimumFloatMappedDoubledArea: r.minimumFloatMappedDoubledArea))
            if i == 0 || i == 32 || i == 64 {
                let b = try body.signedMeasure(in: p), n = try nozzle.signedMeasure(in: p), w = try physical.signedMeasure(in: p)
                let residual = b.firstMoment + n.firstMoment - w.firstMoment
                guard abs(b.area + n.area - w.area) <= partitionTolerance, residual.length <= partitionTolerance else {
                    throw refusal(.meshPartition, "Opposite artificial caps do not cancel area and first moment.")
                }
                partitions.append(PartitionReceipt(parameter: parameter, areaResidual: b.area + n.area - w.area,
                                                   firstMomentResidual: residual))
            }
        }
        let receipt = PreparationReceipt(resourceSHA256: d.resourceSHA256, referenceIdentity: identity, topology: topology,
                                         commonParameterSamples: samples, storedFrameCapPartitions: partitions)
        return Self(content: content, identity: identity, receipt: receipt, body: body, nozzle: nozzle, physical: physical)
    }

    /// Derive from the authenticated canonical source, never from previously scaled positions.
    /// The actual transformed Double/Float geometry is checked again under unchanged
    /// acceptance tolerances. This grants no physical similarity or owner authority.
    public func scaled(to requestedScale: Double) throws -> Self {
        guard requestedScale.isFinite, (0.0625...16).contains(requestedScale) else {
            throw Self.refusal(.parameters, "Uniform scale requires the ordinary effective construction range 0.0625...16; no clamp.")
        }
        if requestedScale == sizeScale { return self }
        let base = canonicalSource
        if requestedScale == 1 {
            return Self(content: base.content, identity: base.receipt.referenceIdentity,
                receipt: base.receipt, body: bodyDomain, nozzle: nozzleDomain, physical: physicalDomain)
        }
        let c = base.content
        func points(_ p: [Vector2]) -> [Vector2] { p.map { $0 * requestedScale } }
        let frames = Frames(deflated: points(c.frames.deflated), standard: points(c.frames.standard), max: points(c.frames.max))
        let mapping = Mapping(triangles: c.mapping.triangles, interiorPoints: points(c.mapping.interiorPoints),
            meanValueWeights: c.mapping.meanValueWeights, boundaryDistance: c.mapping.boundaryDistance, uv: c.mapping.uv)
        guard [frames.deflated, frames.standard, frames.max, mapping.interiorPoints].allSatisfy({ $0.allSatisfy(HoleGeometryKernel.finite) }) else {
            throw Self.refusal(.finalBoundary, "Uniform-scale reference contains nonfinite positions.")
        }
        let normalMap = HoleGeometryKernel.map(frames.standard, mapping: mapping, float: false)
        guard zip(normalMap.dropFirst(c.family.descriptor.boundaryCount), mapping.interiorPoints).allSatisfy({ ($0 - $1).length <= Self.lengthTolerance }) else {
            throw Self.refusal(.sourceLayout, "Scaled NORMAL interior differs from source-ordered mapping.")
        }
        var bodyAreas: [Double] = [], nozzleAreas: [Double] = []
        for i in 0..<65 {
            let p = HoleGeometryKernel.interpolate(frames, -1 + 2 * Double(i) / 64)
            bodyAreas.append(try bodyDomain.signedMeasure(in: p).area)
            nozzleAreas.append(try nozzleDomain.signedMeasure(in: p).area)
        }
        guard [bodyAreas, nozzleAreas].allSatisfy({ a in
            a.count == 65 && a.allSatisfy({ $0.isFinite && $0 > 0 }) && zip(a, a.dropFirst()).allSatisfy({ $0 < $1 })
        }) else { throw Self.refusal(.sourceLayout, "Scaled signed-domain tables must have 65 strictly increasing entries.") }
        let content = Content(rawIndex: c.rawIndex, family: c.family, rawResource: c.rawResource, schema: c.schema,
            frames: frames, loops: c.loops, nozzle: c.nozzle, mapping: mapping,
            bodyOuter: c.bodyOuter, bodyHole: c.bodyHole, bodyMembers: c.bodyMembers, nozzleMembers: c.nozzleMembers,
            bodyMembrane: c.bodyMembrane, nozzleMembrane: c.nozzleMembrane,
            bodyFluidCap: c.bodyFluidCap, nozzleFluidCap: c.nozzleFluidCap, renderRegionByVertex: c.renderRegionByVertex,
            areaTables: [AreaTable(regionName: "body", values: bodyAreas), AreaTable(regionName: "nozzle", values: nozzleAreas)])
        let identity = Self.scaledDigest(content, canonicalReference: base.receipt.referenceIdentity, sizeScale: requestedScale)
        let empty = PreparationReceipt(resourceSHA256: base.receipt.resourceSHA256, referenceIdentity: identity,
            topology: base.receipt.topology, commonParameterSamples: [], storedFrameCapPartitions: [])
        let reference = Self(content: content, identity: identity, receipt: empty,
            body: bodyDomain, nozzle: nozzleDomain, physical: physicalDomain,
            sizeScale: requestedScale, canonicalSource: base)
        var samples: [SampleReceipt] = [], partitions: [PartitionReceipt] = []
        for i in 0..<65 {
            let parameter = -1 + 2 * Double(i) / 64
            let p = HoleGeometryKernel.interpolate(frames, parameter)
            let r = try reference.checkedBoundary(p, parameters: Parameters(body: parameter, nozzle: parameter))
            samples.append(SampleReceipt(parameter: parameter, minimumDoubleDoubledArea: r.minimumDoubleDoubledArea,
                minimumFloatMappedDoubledArea: r.minimumFloatMappedDoubledArea))
            if i == 0 || i == 32 || i == 64 {
                let b = try bodyDomain.signedMeasure(in: p), n = try nozzleDomain.signedMeasure(in: p), w = try physicalDomain.signedMeasure(in: p)
                let residual = b.firstMoment + n.firstMoment - w.firstMoment
                guard abs(b.area + n.area - w.area) <= Self.partitionTolerance, residual.length <= Self.partitionTolerance else {
                    throw Self.refusal(.meshPartition, "Scaled opposite artificial caps do not cancel area and first moment.")
                }
                partitions.append(PartitionReceipt(parameter: parameter, areaResidual: b.area + n.area - w.area,
                    firstMomentResidual: residual))
            }
        }
        let receipt = PreparationReceipt(resourceSHA256: base.receipt.resourceSHA256, referenceIdentity: identity,
            topology: base.receipt.topology, commonParameterSamples: samples, storedFrameCapPartitions: partitions)
        return Self(content: content, identity: identity, receipt: receipt,
            body: bodyDomain, nozzle: nozzleDomain, physical: physicalDomain,
            sizeScale: requestedScale, canonicalSource: base)
    }

    /// No mutable owner snapshot: nil or any substituted data, ordering, table, role or mapping is refused.
    public func verifyReference(_ proposed: Content?) throws -> IdentityReceipt {
        guard let candidate = proposed, candidate == content else {
            throw Self.refusal(.referenceIdentity, "Frozen geometry reference cannot be replaced under this identity.")
        }
        let identity = sizeScale == 1 ? Self.digest(candidate) :
            Self.scaledDigest(candidate, canonicalReference: canonicalSource.receipt.referenceIdentity, sizeScale: sizeScale)
        guard identity == referenceIdentity else {
            throw Self.refusal(.referenceIdentity, "Frozen geometry reference cannot be replaced under this identity.")
        }
        return IdentityReceipt(referenceIdentity: referenceIdentity)
    }
    public func validatePairedGoal(body: Double, nozzle: Double) -> GoalResult {
        let pair = Parameters(body: body, nozzle: nozzle)
        guard body.isFinite, nozzle.isFinite, (-1...1).contains(body), (-1...1).contains(nozzle) else {
            return .refused(Refusal(reason: .parameters, referenceIdentity: referenceIdentity, parameters: pair,
                                    triangles: [], detail: "Parameters outside the source interpolation interval are unsupported; no clamp."))
        }
        var p = HoleGeometryKernel.interpolate(content.frames, body)
        let n = HoleGeometryKernel.interpolate(content.frames, nozzle)
        // Explicit geometry-only pairing: body first, nozzle last including the two roots.
        // It is a diagnostic policy, not a promise that an operational solver uses it.
        for id in content.nozzleMembers { p[id] = n[id] }
        return validateFinalBoundary(p, parameters: pair)
    }
    /// Validate actual final combined geometry after ALL transforms/role edits, not an earlier goal.
#if BALLOON_PHYSICAL_DRAWABLE_EPOCHS_R1
    /// R1 old-law physical domains only. Fine mapping and Float chart are frame work.
    func validateRuntimePhysicalDomains(_ positions: [Vector2]) throws {
        guard positions.count == content.family.descriptor.boundaryCount else {
            throw OrientedBoundaryDomain.Failure.invalidIndex
        }
        for domain in [physicalDomain, bodyDomain, nozzleDomain] {
            try domain.validate(in: positions, lengthTolerance: Self.lengthTolerance, areaTolerance: Self.areaTolerance)
        }
    }
#endif
    public func validateFinalBoundary(_ positions: [Vector2]) -> GoalResult {
        validateFinalBoundary(positions, parameters: nil)
    }
    private func validateFinalBoundary(_ positions: [Vector2], parameters: Parameters?) -> GoalResult {
        do { return .geometry(try checkedBoundary(positions, parameters: parameters)) }
        catch let refusal as Refusal { return .refused(refusal) }
        catch { return .refused(Refusal(reason: .boundaryDomain, referenceIdentity: referenceIdentity, parameters: parameters,
                                       triangles: [], detail: String(describing: error))) }
    }
    /// Source-only scalar policy goal check; no occupied-domain receipt is returned.
    func validateRetainedScalarPhysicalGoal(_ p: [Vector2]) throws {
        let parameters: Parameters? = nil
        // BEGIN inner physical observation: physical.geometry-admission
        let innerPhysicalObservation = NC7PerformanceObservation.begin("physical.geometry-admission")
        defer { NC7PerformanceObservation.end(innerPhysicalObservation) }
        // END inner physical observation

        func fail(_ reason: Reason, _ message: String, _ triangles: [TriangleFailure] = []) -> Refusal {
            Refusal(reason: reason, referenceIdentity: referenceIdentity, parameters: parameters, triangles: triangles, detail: message)
        }
        let d = content.family.descriptor
        guard p.count == d.boundaryCount, p.allSatisfy(HoleGeometryKernel.finite) else { throw fail(.finalBoundary, "Exact family boundary count and finite source-numbered positions required.") }
        let q = HoleGeometryKernel.map(p, mapping: content.mapping, float: false)
        let f = HoleGeometryKernel.map(p, mapping: content.mapping, float: true)
        guard q.count == d.totalCount, f.count == d.totalCount, q.allSatisfy(HoleGeometryKernel.finite), f.allSatisfy(HoleGeometryKernel.finite) else {
            throw fail(.finalBoundary, "Full mapped mesh contains nonfinite positions, including Float overflow.")
        }
        var bad: [TriangleFailure] = [], minQ = Double.infinity, minF = Double.infinity, sumQ = 0.0, sumF = 0.0
        for (i, ids) in content.mapping.triangles.enumerated() {
            let a = HoleGeometryKernel.determinant(q, ids), b = HoleGeometryKernel.determinant(f, ids)
            minQ = min(minQ, a); minF = min(minF, b); sumQ += a * 0.5; sumF += b * 0.5
            if !a.isFinite || !b.isFinite || a <= Self.areaTolerance || b <= Self.areaTolerance {
                bad.append(TriangleFailure(triangleIndex: i, vertexIDs: ids, doubleArea: a, floatMappedArea: b))
            }
        }
        guard bad.isEmpty else { throw fail(.nonpositiveMappedTriangle, "Unsupported full mapped goal; no geometry repair, fallback, solver object or admission.", bad) }
        do {
            for positions in [p, Array(f.prefix(d.boundaryCount))] {
                try OwnedGasGeometryPolicy.dryRetainedBodyScalarV1.validateScalarCycles(bodyDomain,in:positions)
                try OwnedGasGeometryPolicy.dryRetainedBodyScalarV1.validateScalarCycles(nozzleDomain,in:positions)
                try physicalDomain.validate(in: positions, lengthTolerance: Self.lengthTolerance, areaTolerance: Self.areaTolerance)
            }
        } catch { throw fail(.boundaryDomain, String(describing: error)) }
        let qa = try physicalDomain.signedMeasure(in: p).area
        let fa = try physicalDomain.signedMeasure(in: Array(f.prefix(d.boundaryCount))).area
        guard abs(sumQ - qa) <= Self.partitionTolerance, abs(sumF - fa) <= Self.partitionTolerance else {
            throw fail(.meshPartition, "Mapped oriented triangles do not cover the signed physical annulus.")
        }
        // Fixed oriented manifold topology + simple injective boundary + strictly positive faces:
        // degree one in the annulus, zero outside/in the hole. No duplicated/folded coverage.
        // No legacy GeometryReceipt: this method certifies only the stated physical/mesh/numerical checks.
    }
    private func checkedBoundary(_ p: [Vector2], parameters: Parameters?) throws -> GeometryReceipt {
        // BEGIN inner physical observation: physical.geometry-admission
        let innerPhysicalObservation = NC7PerformanceObservation.begin("physical.geometry-admission")
        defer { NC7PerformanceObservation.end(innerPhysicalObservation) }
        // END inner physical observation

        func fail(_ reason: Reason, _ message: String, _ triangles: [TriangleFailure] = []) -> Refusal {
            Refusal(reason: reason, referenceIdentity: referenceIdentity, parameters: parameters, triangles: triangles, detail: message)
        }
        let d = content.family.descriptor
        guard p.count == d.boundaryCount, p.allSatisfy(HoleGeometryKernel.finite) else { throw fail(.finalBoundary, "Exact family boundary count and finite source-numbered positions required.") }
        let q = HoleGeometryKernel.map(p, mapping: content.mapping, float: false)
        let f = HoleGeometryKernel.map(p, mapping: content.mapping, float: true)
        guard q.count == d.totalCount, f.count == d.totalCount, q.allSatisfy(HoleGeometryKernel.finite), f.allSatisfy(HoleGeometryKernel.finite) else {
            throw fail(.finalBoundary, "Full mapped mesh contains nonfinite positions, including Float overflow.")
        }
        var bad: [TriangleFailure] = [], minQ = Double.infinity, minF = Double.infinity, sumQ = 0.0, sumF = 0.0
        for (i, ids) in content.mapping.triangles.enumerated() {
            let a = HoleGeometryKernel.determinant(q, ids), b = HoleGeometryKernel.determinant(f, ids)
            minQ = min(minQ, a); minF = min(minF, b); sumQ += a * 0.5; sumF += b * 0.5
            if !a.isFinite || !b.isFinite || a <= Self.areaTolerance || b <= Self.areaTolerance {
                bad.append(TriangleFailure(triangleIndex: i, vertexIDs: ids, doubleArea: a, floatMappedArea: b))
            }
        }
        guard bad.isEmpty else { throw fail(.nonpositiveMappedTriangle, "Unsupported full mapped goal; no geometry repair, fallback, solver object or admission.", bad) }
        do {
            for positions in [p, Array(f.prefix(d.boundaryCount))] {
                try bodyDomain.validate(in: positions, lengthTolerance: Self.lengthTolerance, areaTolerance: Self.areaTolerance)
                try nozzleDomain.validate(in: positions, lengthTolerance: Self.lengthTolerance, areaTolerance: Self.areaTolerance)
                try physicalDomain.validate(in: positions, lengthTolerance: Self.lengthTolerance, areaTolerance: Self.areaTolerance)
            }
        } catch { throw fail(.boundaryDomain, String(describing: error)) }
        let qa = try physicalDomain.signedMeasure(in: p).area
        let fa = try physicalDomain.signedMeasure(in: Array(f.prefix(d.boundaryCount))).area
        guard abs(sumQ - qa) <= Self.partitionTolerance, abs(sumF - fa) <= Self.partitionTolerance else {
            throw fail(.meshPartition, "Mapped oriented triangles do not cover the signed physical annulus.")
        }
        // Fixed oriented manifold topology + simple injective boundary + strictly positive faces:
        // degree one in the annulus, zero outside/in the hole. No duplicated/folded coverage.
        return GeometryReceipt(referenceIdentity: referenceIdentity, policyVersion: Self.policyVersion, parameters: parameters,
            finalBoundary: p, doubleMappedMesh: q, sequentialFloatMappedMesh: f,
            minimumDoubleDoubledArea: minQ, minimumFloatMappedDoubledArea: minF, topology: preparationReceipt.topology)
    }
    /// Fixed scale and pose-area policy text, two fixed-width SHA256 strings, BE binary64 scale bits,
    /// then the fixed-width transformed-content digest. Canonical scale1 keeps v1 unchanged.
    private static func scaledDigest(_ c: Content, canonicalReference: String, sizeScale: Double) -> String {
        var bytes = Data((uniformScalePolicyVersion + "|" + scaledPoseAreaPolicyVersion + "|").utf8)
        bytes.append(Data(canonicalReference.utf8))
        bytes.append(Data(c.family.descriptor.resourceSHA256.utf8))
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8(truncatingIfNeeded: sizeScale.bitPattern >> shift))
        }
        bytes.append(Data(digest(c).utf8))
        return hash(bytes)
    }
    /// Deterministic binary encoding v1: UTF-8 strings/Data length-prefixed by BE UInt64;
    /// arrays length-prefixed likewise; Ints nonnegative UInt64 BE; Double IEEE754 bits BE.
    /// Field order below is part of the version. No JSON serialization or Swift hashValue.
    private static func digest(_ c: Content) -> String {
        var bytes = Data()
        func u(_ n: UInt64) { for shift in stride(from: 56, through: 0, by: -8) { bytes.append(UInt8(truncatingIfNeeded: n >> shift)) } }
        func d(_ n: Double) { u(n.bitPattern) }
        func text(_ s: String) { let data = Data(s.utf8); u(UInt64(data.count)); bytes.append(data) }
        func ints(_ a: [Int]) { u(UInt64(a.count)); for n in a { u(UInt64(bitPattern: Int64(n))) } }
        func doubles(_ a: [Double]) { u(UInt64(a.count)); for n in a { d(n) } }
        func points(_ a: [Vector2]) { u(UInt64(a.count)); for p in a { d(p.x); d(p.y) } }
        func edges(_ a: [Edge]) { u(UInt64(a.count)); for e in a { ints([e.a, e.b]) } }
        text(referenceVersion); text(interpolationVersion); text(mappingVersion); text(policyVersion)
        d(lengthTolerance); d(areaTolerance); d(partitionTolerance)
        text(c.family.rawValue)
        u(UInt64(c.rawIndex.count)); bytes.append(c.rawIndex)
        u(UInt64(c.rawResource.count)); bytes.append(c.rawResource); text(c.schema)
        points(c.frames.deflated); points(c.frames.standard); points(c.frames.max)
        u(UInt64(c.loops.count)); for l in c.loops { text(l.kind); ints([l.start, l.count]) }
        text(c.nozzle.regionName); ints(c.nozzle.vertices); ints(c.nozzle.knot); ints(c.nozzle.lips); points([c.nozzle.axis])
        u(UInt64(c.mapping.triangles.count)); for t in c.mapping.triangles { ints(t) }
        points(c.mapping.interiorPoints); u(UInt64(c.mapping.meanValueWeights.count))
        for row in c.mapping.meanValueWeights { ints(row.indices); doubles(row.weights) }
        doubles(c.mapping.boundaryDistance); points(c.mapping.uv)
        ints(c.bodyOuter); ints(c.bodyHole); ints(c.bodyMembers); ints(c.nozzleMembers)
        edges(c.bodyMembrane); edges(c.nozzleMembrane); edges([c.bodyFluidCap, c.nozzleFluidCap])
        ints(c.renderRegionByVertex); u(UInt64(c.areaTables.count))
        for table in c.areaTables { text(table.regionName); doubles(table.values) }
        return hash(bytes)
    }
}
#endif
#endif
