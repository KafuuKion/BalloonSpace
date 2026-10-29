#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION && BALLOON_DONUT_PRODUCT_PREPARATION
#if !BALLOON_OWNED_MATERIAL_GRID_FAILURE_OBSERVER
#error("Drawable growth observation requires the existing publication diagnostic binding")
#endif
import Foundation
import CryptoKit

/// Detached diagnostic bytes only. Never a motion, acceptance or publication capability.
struct OwnedDrawableGrowthFailureSnapshot: Codable {
    let schema = "owned-drawable-growth-failure-v1"
    let diagnosticOnly = true
    let physicsAccepted = false
    let terminalReason: String
    let captureStatus: String
    let unavailableReason: String?
    let binding: [String:String]
    let acceptedStateRevision: String
    var worldAttemptedFrame: String?
    var bodyID: String?
    let payloadJSON: Data?
    let payloadBytes: Int
    let payloadSHA256: String?
}

/// One synchronous builder invocation. No global history, callback, retry or numeric authority.
final class OwnedDrawableGrowthObservation {
    static let maximumPayloadBytes = 262_144
    static let maximumIntegerSlots = 32_768
    static let maximumPreparedWords = 327_680
    struct Component: Codable {
        let faces: [Int]
        let ring: [Int]
        let validatedRepresentationCount: Int
        let failedRepresentation: Int?
        let failureType: String?
        let failureReason: String?
    }
    struct Round: Codable {
        let growth: Int
        let selectedBefore: [Int]
        var components: [Component] = []
        var failedComponentCount: Int = 0
        var witnessAdded: [Int] = []
        var hadIntersectionWitnesses: Bool? = nil
        var enclosedFilled: [Int] = []
        var added: [Int] = []
        var minimumAdjacentFallback: Int? = nil
        var counters: [String:Int] = [:]
    }
    private(set) var unavailableReason: String?
    private var integerSlots = 0
    private var originalBadFaces: [Int] = []
    private var rounds: [Round] = []
    private var representation = 0

    init(input: DirectDrawableInput, builder: DirectDrawableBuilder) {
        let c = builder.prepared.content
        // Admit containers before retaining values, walking rows or serializing.
        guard input.boundary.count == 243, input.boundaryLambda.count == 243,
              input.boundaryOpticalMembraneStretch.count == 243, input.displayShapes.count == 2,
              c.frames.deflated.count == 243, c.frames.standard.count == 243, c.frames.max.count == 243,
              c.mapping.uv.count == 1418, c.mapping.triangles.count == 2593,
              c.mapping.interiorPoints.count == 1175, c.mapping.meanValueWeights.count == 1175,
              c.mapping.boundaryDistance.count == 1418, c.renderRegionByVertex.count == 1418,
              c.loops.count == 2, c.nozzleMembers.count == 6,
              c.rawIndex.count <= 1_048_576, c.rawResource.count <= 4_194_304,
              [input.materialIdentity,input.physicalReference,builder.materialIdentity,builder.physicalReference,
               builder.prepared.referenceIdentity,c.schema,c.nozzle.regionName].allSatisfy({$0.utf8.count <= 4096}) else {
            unavailableReason = "unsupported_diagnostic_shape"; return
        }
    }
    private func admit(_ count: Int) -> Bool {
        guard unavailableReason == nil else { return false }
        guard count >= 0, count <= Self.maximumIntegerSlots - integerSlots else {
            unavailableReason = "integer_slot_cap"; return false
        }
        integerSlots += count; return true
    }
    private func refuse(_ reason: String) { if unavailableReason == nil { unavailableReason = reason } }
    func original(_ faces: [Int]) {
        guard faces.count <= 384 else { refuse("original_face_cap"); return }
        guard admit(faces.count) else { return }; originalBadFaces = faces
    }
    func beginRound(_ growth: Int, selected: Set<Int>) {
        guard rounds.count < 9, growth == rounds.count, selected.count <= 384 else { refuse("round_shape_cap"); return }
        guard admit(selected.count) else { return }
        rounds.append(Round(growth: growth, selectedBefore: selected.sorted()))
    }
    func beginComponent() { representation = 0 }
    func validatedRepresentation() { if representation < 4 { representation += 1 } }
    func component(faces: Set<Int>, ring: [Int], error: Error? = nil) {
        guard unavailableReason == nil else { return }
        guard !rounds.isEmpty, rounds[rounds.count-1].components.count < 16,
              faces.count <= 384, ring.count <= 96 else { refuse("component_shape_cap"); return }
        guard admit(faces.count + ring.count) else { return }
        let reason = error.map { String(describing:$0) }
        guard reason == nil || reason!.utf8.count <= 32 else { refuse("reason_string_cap"); return }
        rounds[rounds.count-1].components.append(Component(faces:faces.sorted(),ring:ring,
            validatedRepresentationCount:representation,failedRepresentation:error == nil ? nil:representation,
            failureType:error == nil ? nil:"OrientedBoundaryDomain.Failure",failureReason:reason))
    }
    func endPreparation(failedCount: Int, counters: [String:Int]) {
        guard unavailableReason == nil, !rounds.isEmpty else { return }
        guard failedCount >= 0, failedCount <= 16, counters.count <= 16,
              counters.allSatisfy({$0.key.utf8.count <= 64 && $0.value >= 0 && $0.value <= 10_000_000}) else {
            refuse("counter_shape_cap"); return
        }
        rounds[rounds.count-1].failedComponentCount = failedCount
        rounds[rounds.count-1].counters = counters
    }
    func witnesses(_ added: Set<Int>, hadWitnesses: Bool) {
        guard unavailableReason == nil, !rounds.isEmpty else { return }
        guard added.count <= 384 else { refuse("witness_face_cap"); return }
        guard admit(added.count) else { return }
        rounds[rounds.count-1].witnessAdded = added.sorted()
        rounds[rounds.count-1].hadIntersectionWitnesses = hadWitnesses
    }
    func enclosed(_ filled: Set<Int>) {
        guard unavailableReason == nil, !rounds.isEmpty else { return }
        guard filled.count <= 384 else { refuse("enclosed_face_cap"); return }
        guard admit(filled.count) else { return }; rounds[rounds.count-1].enclosedFilled = filled.sorted()
    }
    func growthAdded(_ added: Set<Int>, fallback: Int?) {
        guard unavailableReason == nil, !rounds.isEmpty else { return }
        guard added.count <= 384 else { refuse("added_face_cap"); return }
        guard admit(added.count) else { return }
        rounds[rounds.count-1].added = added.sorted()
        rounds[rounds.count-1].minimumAdjacentFallback = fallback
    }
    static func hex(_ value: UInt64, width: Int = 16) -> String {
        let digits = String(value,radix:16)
        return String(repeating:"0",count:max(0,width-digits.count)) + digits
    }
    private static func points(_ values: [Vector2]) -> String {
        values.map { hex($0.x.bitPattern) + hex($0.y.bitPattern) }.joined()
    }
    private static func floats(_ values: [Float]) -> String {
        values.map { hex(UInt64($0.bitPattern),width:8) }.joined()
    }
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    }
    /// Streaming, count-prefixed big-endian words. At most4096 scratch bytes.
    private struct Fingerprint {
        var h = SHA256()
        var buffer = Data()
        var words = 0
        mutating func word(_ x: UInt64) {
            var value = x.bigEndian
            withUnsafeBytes(of:&value) { buffer.append(contentsOf:$0) }
            words += 1
            if buffer.count >= 4096 { h.update(data:buffer); buffer.removeAll(keepingCapacity:true) }
        }
        mutating func ints(_ a: [Int]) { word(UInt64(a.count)); for x in a { word(UInt64(bitPattern:Int64(x))) } }
        mutating func doubles(_ a: [Double]) { word(UInt64(a.count)); for x in a { word(x.bitPattern) } }
        mutating func points(_ a: [Vector2]) { word(UInt64(a.count)); for p in a { word(p.x.bitPattern); word(p.y.bitPattern) } }
        mutating func string(_ s: String) {
            word(UInt64(s.utf8.count)); h.update(data:buffer); buffer.removeAll(keepingCapacity:true)
            h.update(data:Data(s.utf8))
        }
        mutating func finish() -> String {
            h.update(data:buffer); buffer.removeAll(keepingCapacity:true)
            return h.finalize().map { String(format:"%02x",$0) }.joined()
        }
    }
    /// Hash actual immutable values, not merely a caller-supplied identity label.
    static func preparedFingerprint(_ prepared: PreparedApprovedHoleGeometry) -> (String,Int)? {
        let c = prepared.content
        // Repeat shape admission so an isolated replay may safely recompute this digest.
        guard c.frames.deflated.count == 243, c.frames.standard.count == 243, c.frames.max.count == 243,
              c.mapping.uv.count == 1418, c.mapping.triangles.count == 2593,
              c.mapping.interiorPoints.count == 1175, c.mapping.meanValueWeights.count == 1175,
              c.mapping.boundaryDistance.count == 1418, c.renderRegionByVertex.count == 1418,
              c.loops.count == 2, c.rawIndex.count <= 1_048_576, c.rawResource.count <= 4_194_304,
              [c.schema,c.nozzle.regionName,prepared.referenceIdentity].allSatisfy({$0.utf8.count <= 4096}) else { return nil }
        let groups = [c.bodyOuter,c.bodyHole,c.bodyMembers,c.nozzleMembers,c.nozzle.vertices,c.nozzle.knot,c.nozzle.lips]
        guard groups.allSatisfy({$0.count <= 243}), c.bodyMembrane.count <= 243, c.nozzleMembrane.count <= 6,
              c.loops.allSatisfy({$0.kind.utf8.count <= 64}),
              c.mapping.triangles.allSatisfy({$0.count == 3}) else { return nil }
        var totalWeights = 0
        for row in c.mapping.meanValueWeights {
            guard row.indices.count == row.weights.count, row.indices.count <= 243,
                  row.indices.count <= 131_072-totalWeights else { return nil }
            totalWeights += row.indices.count
        }
        var f = Fingerprint()
        f.string("owned-drawable-prepared-consumed-values/1")
        f.string(c.family.rawValue); f.string(c.schema); f.string(prepared.referenceIdentity); f.word(prepared.sizeScale.bitPattern)
        f.string(digest(c.rawIndex)); f.string(digest(c.rawResource))
        f.points(c.frames.deflated); f.points(c.frames.standard); f.points(c.frames.max)
        f.word(UInt64(c.loops.count)); for x in c.loops { f.string(x.kind); f.ints([x.start,x.count]) }
        f.string(c.nozzle.regionName); f.ints(c.nozzle.vertices); f.ints(c.nozzle.knot); f.ints(c.nozzle.lips); f.points([c.nozzle.axis])
        f.points(c.mapping.uv); f.points(c.mapping.interiorPoints)
        f.word(UInt64(c.mapping.triangles.count)); for row in c.mapping.triangles { f.ints(row) }
        f.word(UInt64(c.mapping.meanValueWeights.count)); for row in c.mapping.meanValueWeights { f.ints(row.indices); f.doubles(row.weights) }
        f.doubles(c.mapping.boundaryDistance)
        for group in [c.bodyOuter,c.bodyHole,c.bodyMembers,c.nozzleMembers] { f.ints(group) }
        for edges in [c.bodyMembrane,c.nozzleMembrane] { f.word(UInt64(edges.count)); for edge in edges { f.ints([edge.a,edge.b]) } }
        f.ints([c.bodyFluidCap.a,c.bodyFluidCap.b,c.nozzleFluidCap.a,c.nozzleFluidCap.b]); f.ints(c.renderRegionByVertex)
        f.doubles([PreparedApprovedHoleGeometry.lengthTolerance,PreparedApprovedHoleGeometry.areaTolerance,PreparedApprovedHoleGeometry.partitionTolerance])
        guard f.words <= maximumPreparedWords else { return nil }
        let words = f.words; return (f.finish(),words)
    }
    private static func terminalDescriptor(_ binding: OwnedTerminalScalarBinding?) -> [String:Any]? {
        guard let b = binding, b.successors.count == 243, b.loops.count == 2,
              b.loops.allSatisfy({$0.count <= 243}), b.terminalIDs.count == 6, b.terminalEdges.count == 5,
              b.body.domain.cycles.count == 2, b.terminal.domain.cycles.count == 1,
              b.body.domain.cycles.allSatisfy({$0.vertexIDs.count <= 243}),
              b.terminal.domain.cycles.allSatisfy({$0.vertexIDs.count <= 6}),
              [b.physicalReference,b.materialIdentity,b.sourceSHA256,b.referenceVersion,b.demandVersion,b.terminalReferenceIdentity].allSatisfy({$0.utf8.count <= 4096}) else { return nil }
        return ["bodyIndex":b.bodyIndex,"terminalIndex":b.terminalIndex,
            "terminalIDs":b.terminalIDs,"terminalEdges":b.terminalEdges.map{[$0.a,$0.b]},
            "rootA":b.rootA,"rootB":b.rootB,"lipA":b.lipA,"lipB":b.lipB,"knotA":b.knotA,"knotB":b.knotB,
            "successors":b.successors,"loops":b.loops,"physicalReference":b.physicalReference,
            "materialIdentity":b.materialIdentity,"sourceSHA256":b.sourceSHA256,
            "referenceVersion":b.referenceVersion,"demandVersion":b.demandVersion,"terminalReferenceIdentity":b.terminalReferenceIdentity,
            "bodyCycles":b.body.domain.cycles.map{$0.vertexIDs},"terminalCycles":b.terminal.domain.cycles.map{$0.vertexIDs},
            "bodyRole":"retainedBody","terminalRole":"zeroStockDryElasticTerminal"]
    }
    func snapshot(input: DirectDrawableInput, builder: DirectDrawableBuilder,
                  binding: [String:String], acceptedRevision: UInt64) -> OwnedDrawableGrowthFailureSnapshot {
        func unavailable(_ reason: String) -> OwnedDrawableGrowthFailureSnapshot {
            OwnedDrawableGrowthFailureSnapshot(terminalReason:"growthBudget",captureStatus:"unavailable",
                unavailableReason:reason,binding:binding,acceptedStateRevision:String(acceptedRevision),
                worldAttemptedFrame:nil,bodyID:nil,payloadJSON:nil,payloadBytes:0,payloadSHA256:nil)
        }
        if let reason = unavailableReason { return unavailable(reason) }
        guard rounds.count == 9, rounds.last?.growth == 8,
              (rounds.last?.failedComponentCount ?? 0) > 0 else { return unavailable("growth_terminal_join") }
        guard let fingerprint = Self.preparedFingerprint(builder.prepared),
              let terminal = Self.terminalDescriptor(input.owner.terminalScalarBinding),
              let terminalBytes = try? JSONSerialization.data(withJSONObject:terminal,options:[.sortedKeys, .withoutEscapingSlashes]),
              terminalBytes.count <= 32768 else { return unavailable("prepared_or_terminal_bounds") }
        let c = builder.prepared.content
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        guard let roundBytes = try? encoder.encode(rounds), roundBytes.count <= 196608,
              let roundObject = try? JSONSerialization.jsonObject(with:roundBytes) else { return unavailable("round_encoding_cap") }
        let payload: [String:Any] = [
            "schema":"owned-drawable-growth-payload/1", "diagnosticOnly":true,
            "input":["boundaryCount":input.boundary.count,"boundaryBitsHex":Self.points(input.boundary),
                "boundaryLambdaBitsHex":Self.floats(input.boundaryLambda),
                "boundaryOpticalMembraneStretchBitsHex":Self.floats(input.boundaryOpticalMembraneStretch),
                "displayShapesBitsHex":Self.floats(input.displayShapes),"lambdaMaxBitsHex":Self.hex(UInt64(input.lambdaMax.bitPattern),width:8),
                "materialIdentity":input.materialIdentity,"physicalReference":input.physicalReference,
                "gasGeometryPolicy":input.gasGeometryPolicy.rawValue,
                "owner":["incarnation":input.owner.incarnation.uuidString,"stateRevision":String(input.owner.stateRevision),
                    "materialRevision":String(input.owner.materialRevision),"frame":String(input.owner.frame),
                    "gasGeometryPolicy":input.owner.gasGeometryPolicy.rawValue]],
            "prepared":["fingerprintSchema":"owned-drawable-prepared-consumed-values/1","fingerprintSHA256":fingerprint.0,
                "fingerprintWords":fingerprint.1,"referenceIdentity":builder.prepared.referenceIdentity,
                "sizeScaleBitsHex":Self.hex(builder.prepared.sizeScale.bitPattern),
                "rawIndexSHA256":Self.digest(c.rawIndex),"rawResourceSHA256":Self.digest(c.rawResource),
                "boundaryCount":243,"mappingVertexCount":1418,"atlasFaceCount":2593],
            "terminalBinding":terminal,"terminalBindingJSONSHA256":Self.digest(terminalBytes),
            "originalBadFaces":originalBadFaces,"rounds":roundObject,"retainedIntegerSlots":integerSlots,
            "representationOrder":["worldDouble","centeredLocalFloat","uvDouble","uvFloat"],
            "maximumGrowthUnchanged":8,"maximumFacesUnchanged":384,"maximumRingUnchanged":96,
            "maximumCavitiesUnchanged":16,"maximumInsertionsUnchanged":128,
            "physicalAcceptance":false,"materialCellsReached":false]
        guard let data = try? JSONSerialization.data(withJSONObject:payload,options:[.sortedKeys, .withoutEscapingSlashes]),
              data.count <= Self.maximumPayloadBytes else { return unavailable("payload_encoding_cap") }
        return OwnedDrawableGrowthFailureSnapshot(terminalReason:"growthBudget",captureStatus:"complete",
            unavailableReason:nil,binding:binding,acceptedStateRevision:String(acceptedRevision),
            worldAttemptedFrame:nil,bodyID:nil,payloadJSON:data,payloadBytes:data.count,payloadSHA256:Self.digest(data))
    }
}
#endif
