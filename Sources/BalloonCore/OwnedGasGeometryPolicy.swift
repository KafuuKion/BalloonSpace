#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Internal, immutable experiment selection. This changes geometric obligations,
/// never the calibrated c0 gas capacity, its gradient, or the stock/material laws.
package enum OwnedGasGeometryPolicy: String, Equatable, Sendable {
    case legacyEmbeddedPartitions
    case dryRetainedBodyScalarV1
    case dryZeroStockTerminalScalarV2

    var usesRetainedBodyScalars: Bool { self != .legacyEmbeddedPartitions }

    var protectsArtificialSeam: Bool { self == .legacyEmbeddedPartitions }

    /// Numerical construction only: no simplicity, containment or occupancy claim.
    /// The actual physical boundary is independently validated by every caller.
    func validateScalarCycles(_ domain: OrientedBoundaryDomain, in points: [Vector2]) throws {
        guard self != .dryZeroStockTerminalScalarV2 else {
            throw OwnedRuntimeFailure.unsupportedTransition("untyped_terminal_scalar_domain")
        }
        let tolerance=PreparedApprovedHoleGeometry.areaTolerance
        guard try domain.signedMeasure(in:points).area > tolerance else {
            throw OrientedBoundaryDomain.Failure.nonpositiveArea
        }
        for cycle in domain.cycles {
            let numericalCycle=try OrientedBoundaryDomain(outer:cycle.vertexIDs)
            let area=try numericalCycle.signedMeasure(in:points).area
            guard (cycle.role == .outer ? area > tolerance : area < -tolerance) else {
                throw OrientedBoundaryDomain.Failure.wrongWinding
            }
        }
        _ = try domain.areaGradient(in:points)
    }

    /// Role authority is immutable construction identity, never the candidate's sign.
    func validateScalarCycles(_ typed: OwnedScalarDomain, in points: [Vector2],
                              binding: OwnedTerminalScalarBinding) throws {
        guard self == .dryZeroStockTerminalScalarV2 else {
            throw OwnedRuntimeFailure.unsupportedTransition("typed_terminal_scalar_policy")
        }
        switch typed.role {
        case .retainedBody:
            guard typed === binding.body else {throw OwnedTerminalScalarBinding.Failure.binding}
            try Self.dryRetainedBodyScalarV1.validateScalarCycles(typed.domain,in:points)
        case .zeroStockDryElasticTerminal:
            guard typed === binding.terminal else {throw OwnedTerminalScalarBinding.Failure.binding}
            _ = try typed.domain.signedMeasure(in:points) // includes finite first moment
            _ = try typed.domain.areaGradient(in:points)
        }
    }
}

/// Only the checked binding below constructs a role/domain pair. Sharing this
/// immutable object avoids repeated bounded body-cycle comparisons per candidate.
final class OwnedScalarDomain: @unchecked Sendable {
    enum Role { case retainedBody, zeroStockDryElasticTerminal }
    let role: Role
    let domain: OrientedBoundaryDomain
    fileprivate init(role: Role, domain: OrientedBoundaryDomain) {
        self.role=role;self.domain=domain
    }
}

/// Construction identity only. Current zero-stock/dry/elastic applicability is
/// rechecked by SoftBalloon under the serial owner before use and publication.
final class OwnedTerminalScalarBinding: @unchecked Sendable, Equatable {
    enum Failure: Error { case binding }
    let bodyIndex: Int, terminalIndex: Int
    let terminalIDs: [Int], terminalEdges: [HoleGeometryKernel.Edge]
    let rootA: Int, rootB: Int, lipA: Int, lipB: Int, knotA: Int, knotB: Int
    let successors: [Int], loops: [[Int]]
    let physicalReference: String, materialIdentity: String, sourceSHA256: String
    let referenceVersion: String, demandVersion: String, terminalReferenceIdentity: String
    let body: OwnedScalarDomain, terminal: OwnedScalarDomain

    static func == (a: OwnedTerminalScalarBinding,b: OwnedTerminalScalarBinding) -> Bool { a === b }

    /// Internal checked construction; never accepts a policy bit or six IDs alone.
    init(prepared: PreparedApprovedHoleGeometry, material: SelectedHoleMaterialIdentity,
         bodyIndex: Int, terminalIndex: Int, bodyDomain: OrientedBoundaryDomain,
         terminalDomain: OrientedBoundaryDomain, successors: [Int], nozzle: NozzleDescriptor,
         referenceVersion: String, demandVersion: String, terminalReference: ShortTerminalGeometryReference) throws {
        let c=prepared.content, count=c.frames.standard.count
        guard (3...4096).contains(count),successors.count==count,
              c.frames.deflated.count==count,c.frames.max.count==count,
              c.loops.count==2,c.loops.allSatisfy({$0.start>=0 && $0.start<=count && $0.count>2 && $0.count<=count-$0.start}),
              c.nozzleMembers.count==6,c.nozzleMembers.allSatisfy({(0..<count).contains($0)}),
              c.nozzleMembrane.count==5,c.nozzleMembrane.allSatisfy({(0..<count).contains($0.a) && (0..<count).contains($0.b)}),
              c.nozzle.lips.count==2,c.nozzle.knot.count==2,
              material.capBits.count==count,
              bodyIndex==0,terminalIndex==1,nozzle.chamberIndex==bodyIndex,nozzle.regionIndex==terminalIndex,
              material.geometryReferenceIdentity==prepared.referenceIdentity,
              material.sourceSHA256==c.family.descriptor.resourceSHA256,!material.persistable,
              material.nextVertex==successors,material.terminalVertices==c.nozzleMembers,
              material.bodyCycles==bodyDomain.cycles.map({$0.vertexIDs}),
              bodyDomain.cycles.map({$0.vertexIDs})==[c.bodyOuter,c.bodyHole],
              terminalDomain.cycles.count==1,terminalDomain.cycles[0].role == .outer,
              terminalDomain.cycles[0].vertexIDs==c.nozzleMembers,
              material.bodyEdges==c.bodyMembrane.map({$0.a}),
              nozzle.rootA==c.nozzleMembers[0],nozzle.rootB==c.nozzleMembers[5],
              nozzle.lipA==c.nozzle.lips[0],nozzle.lipB==c.nozzle.lips[1],
              nozzle.knotA==c.nozzle.knot[0],nozzle.knotB==c.nozzle.knot[1],
              terminalReference.vertexIDs==c.nozzleMembers,
              referenceVersion==BodyGasReference.version,demandVersion==BodyGasReference.bulkDemandVersion,
              terminalReference.identity==ShortTerminalPressureReference.version + "/" + ShortTerminalGeometryReference.version + "/" + material.recipeIdentity,
              terminalReference.pressureReference.identity==terminalReference.identity,
              terminalReference.deflated==c.nozzleMembers.map({.init(x:c.frames.deflated[$0].x,y:c.frames.deflated[$0].y)}),
              terminalReference.normal==c.nozzleMembers.map({.init(x:c.frames.standard[$0].x,y:c.frames.standard[$0].y)}),
              terminalReference.maximum==c.nozzleMembers.map({.init(x:c.frames.max[$0].x,y:c.frames.max[$0].y)}),
              terminalReference.existingEdgeLengthCaps.count==5,
              c.nozzleMembrane.allSatisfy({terminalReference.existingEdgeLengthCaps[$0.a]?.bitPattern==material.capBits[$0.a]}),
              [material.recipeIdentity,prepared.referenceIdentity,terminalReference.identity].allSatisfy({!$0.isEmpty && $0.utf8.count<=4096}) else {throw Failure.binding}
        let loops=c.loops.map{Array($0.start..<($0.start+$0.count))}
        guard loops.flatMap({$0}).sorted()==Array(0..<count),
              loops.allSatisfy({ids in ids.indices.allSatisfy{successors[ids[$0]]==ids[($0+1)%ids.count]}}),
              c.nozzleMembrane.enumerated().allSatisfy({k,e in
                  e.a==c.nozzleMembers[k] && e.b==c.nozzleMembers[k+1] && successors[e.a]==e.b
              }),successors[c.nozzleMembers[5]] != c.nozzleMembers[0] else {throw Failure.binding}
        self.bodyIndex=bodyIndex;self.terminalIndex=terminalIndex
        terminalIDs=c.nozzleMembers;terminalEdges=c.nozzleMembrane.map{.init(a:$0.a,b:$0.b)}
        rootA=nozzle.rootA;rootB=nozzle.rootB;lipA=nozzle.lipA;lipB=nozzle.lipB;knotA=nozzle.knotA;knotB=nozzle.knotB
        self.successors=successors;self.loops=loops
        physicalReference=prepared.referenceIdentity;materialIdentity=material.recipeIdentity;sourceSHA256=material.sourceSHA256
        self.referenceVersion=referenceVersion;self.demandVersion=demandVersion
        terminalReferenceIdentity=terminalReference.identity
        body=OwnedScalarDomain(role:.retainedBody,domain:bodyDomain)
        terminal=OwnedScalarDomain(role:.zeroStockDryElasticTerminal,domain:terminalDomain)
    }
    /// Full bounded structural comparison occurs at geometry/builder installation,
    /// not per endpoint. Arrays are immutable COW values shared with their owners.
    func matches(successors: [Int], loops: [[Int]], domains: [OrientedBoundaryDomain]) -> Bool {
        self.successors==successors && self.loops==loops && domains.count==2
            && domains[0]==body.domain && domains[1]==terminal.domain
    }
    func matches(prepared: PreparedApprovedHoleGeometry, materialIdentity: String,
                 physicalReference: String, body: OrientedBoundaryDomain, terminal: OrientedBoundaryDomain) -> Bool {
        self.materialIdentity==materialIdentity && self.physicalReference==physicalReference
            && prepared.referenceIdentity==physicalReference
            && prepared.content.family.descriptor.resourceSHA256==sourceSHA256
            && prepared.content.nozzleMembers==terminalIDs
            && self.body.domain==body && self.terminal.domain==terminal
    }
    func validate(in points: [Vector2]) throws {
        try OwnedGasGeometryPolicy.dryZeroStockTerminalScalarV2.validateScalarCycles(body,in:points,binding:self)
        try OwnedGasGeometryPolicy.dryZeroStockTerminalScalarV2.validateScalarCycles(terminal,in:points,binding:self)
    }
    /// Same finite signed diagnostic gradient, with only six local checks. No
    /// candidate-wide temporary is introduced after removing the orientation row.
    func requireFiniteTerminalGradient(in points: [Vector2]) throws {
        guard terminalIDs.allSatisfy({points.indices.contains($0)}) else {throw Failure.binding}
        for k in terminalIDs.indices {
            let p=points[terminalIDs[(k+5)%6]],n=points[terminalIDs[(k+1)%6]]
            guard (0.5*(n.y-p.y)).isFinite,(0.5*(p.x-n.x)).isFinite else {
                throw OrientedBoundaryDomain.Failure.nonfiniteResult
            }
        }
    }
}
#endif
