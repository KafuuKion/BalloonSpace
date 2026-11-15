#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
// ISOLATED SOURCE CANDIDATE. Swift compilation/execution remains unrun.
// Pair arithmetic is supplied through PairCertifier; none is implemented here.
import Foundation

public struct CoveragePoint: Equatable {
    public let x: Double
    public let y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct CoveragePair: Hashable, Comparable {
    // Material edge directions are significant; caller supplies canonical pair order.
    public let vertices: [Int]
    public init(_ a: Int, _ b: Int, _ c: Int, _ d: Int) { vertices = [a,b,c,d] }
    public static func < (a: Self, b: Self) -> Bool {
        a.vertices.lexicographicallyPrecedes(b.vertices)
    }
}

public enum CoveragePairState: Equatable {
    case free
    case unoriented
    case ordered(edge: Int, sign: Int)
    fileprivate var valid: Bool {
        if case let .ordered(edge, sign) = self { return (edge == 0 || edge == 1) && (sign == -1 || sign == 1) }
        return true
    }
}

public struct CoverageRequestBinding: Equatable {
    public let startBits: [UInt64]
    public let endBits: [UInt64]
    public let key: CoveragePair
    public let state: CoveragePairState?
    public let generation: UInt64
    public let bodyIncarnation: UUID
    public let eligibilityPolicy: [UInt8]
    public let topologyVersion: UInt64
    public let initializing: Bool
    public let maxDepth: Int
    public let maxNodes: Int
}
public struct CoveragePairInput {
    public let start: [CoveragePoint]
    public let end: [CoveragePoint]
    public let binding: CoverageRequestBinding
}
public struct CoveragePairOutput {
    public let state: CoveragePairState?
    public let binding: CoverageRequestBinding? // exact echo required on acceptance
    public let weakCertified: Bool
    public let weakNodes: Int
    public let orderedNodes: Int
    public let rejection: String?
    public init(state: CoveragePairState?, binding: CoverageRequestBinding?, weakCertified: Bool,
                weakNodes: Int, orderedNodes: Int, rejection: String? = nil) {
        self.state = state; self.binding = binding; self.weakCertified = weakCertified
        self.weakNodes = weakNodes; self.orderedNodes = orderedNodes; self.rejection = rejection
    }
}

public typealias CoveragePairCertifier = (CoveragePairInput) -> CoveragePairOutput

public struct CoverageEpisode: Equatable {
    public let pair: CoveragePair
    public let state: CoveragePairState // never .free in a root
}

public enum CoverageFailure: Error {
    case invalidPose, invalidTopology, missingPolicy, overflow, missingRoot
    case staleBinding, pendingStage, certificateBudget, incompleteCoverage
    case pairRejected(String), malformedPairResult, rejectedFinalGates
}

public final class CoverageRoot {
    public let poseBits: [UInt64]
    public let pairs: [CoveragePair]
    public let topologyVersion: UInt64
    public let eligibilityPolicy: [UInt8] // exact serialization; caller defines and validates it
    public let bodyIncarnation: UUID
    public let generation: UInt64
    public let episodes: [CoverageEpisode] // strictly sorted, complete coverage authorizes omissions
    fileprivate init(bits: [UInt64], pairs: [CoveragePair], topology: UInt64,
                     policy: [UInt8], incarnation: UUID, generation: UInt64,
                     episodes: [CoverageEpisode]) {
        poseBits = bits; self.pairs = pairs; topologyVersion = topology
        eligibilityPolicy = policy; bodyIncarnation = incarnation
        self.generation = generation; self.episodes = episodes
    }
}

public final class CoverageStage {
    fileprivate let ownerToken: UUID
    fileprivate let source: CoverageRoot?
    fileprivate let inputBits: [UInt64]
    fileprivate let inputIncarnation: UUID
    fileprivate let inputTopology: UInt64
    fileprivate let inputPolicy: [UInt8]
    fileprivate let targetPose: [CoveragePoint]
    public let target: CoverageRoot
    public let chargedNodes: Int
    fileprivate init(owner: UUID, source: CoverageRoot?, inputBits: [UInt64],
                     incarnation: UUID, topology: UInt64, policy: [UInt8],
                     pose: [CoveragePoint], target: CoverageRoot, nodes: Int) {
        ownerToken = owner; self.source = source; self.inputBits = inputBits
        inputIncarnation = incarnation; inputTopology = topology; inputPolicy = policy
        targetPose = pose; self.target = target; chargedNodes = nodes
    }
}

// Single-executor draft. No actor annotation is selected here. Integration MUST
// audit actual executor confinement before any use; this class is not Sendable.
// No public root/map setter and no initializer accepting a detached episode vector.
public final class SparseContactCoverage {
    /// Finite edge-pair envelope derived from the largest authenticated bundled
    /// ordinary boundary (267), not a vertex limit on larger sparse/custom poses.
    /// Literal arithmetic is bounded: 267 * 266 = 71,022, then /2 = 35,511.
    public static let maximumPairCount = (267 * (267 - 1)) / 2
    public private(set) var committed: CoverageRoot?
    public private(set) var pose: [CoveragePoint]
    private var pairs: [CoveragePair]
    private var policy: [UInt8]
    private var topologyVersion: UInt64
    private var incarnation: UUID
    private let ownerToken = UUID()
    private var pending: CoverageStage?
    private var attempts = 0
    private let pairCapacity: Int
    private let proofBearingHole: Bool
#if BALLOON_PHYSICAL_DRAWABLE_EPOCHS_R1
    private let runtimeSweptDomain: RuntimeSweptEdgeCandidates?
#endif
    private let recordLimit: Int
    private let totalNodeLimit: Int
    private let chargeExternalAttempt: (() -> Bool)?
    private let chargeExternalNodes: ((Int) -> Bool)?
    private var installing = false
    private var traversing = false

    public convenience init(pose: [CoveragePoint], pairs: [CoveragePair], topologyVersion: UInt64,
                eligibilityPolicy: [UInt8], bodyIncarnation: UUID = UUID(), recordLimit: Int = SparseContactCoverage.maximumPairCount,
                totalNodeLimit: Int = 100_000,
                chargeExternalAttempt: (() -> Bool)? = nil,
                chargeExternalNodes: ((Int) -> Bool)? = nil) throws {
        try self.init(pose:pose,pairs:pairs,topologyVersion:topologyVersion,eligibilityPolicy:eligibilityPolicy,
            bodyIncarnation:bodyIncarnation,recordLimit:recordLimit,totalNodeLimit:totalNodeLimit,
            chargeExternalAttempt:chargeExternalAttempt,chargeExternalNodes:chargeExternalNodes,
            pairCapacity:Self.maximumPairCount,proofBearingHole:false)
    }
#if (BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
    convenience init(pose: [CoveragePoint], pairs: [CoveragePair], topologyVersion: UInt64,
        eligibilityPolicy: [UInt8], bodyIncarnation: UUID = UUID(),
        holeCapacity: SelectedHoleContactCapacity, recordLimit: Int? = nil, totalNodeLimit: Int = 100_000,
        chargeExternalAttempt: (() -> Bool)? = nil, chargeExternalNodes: ((Int) -> Bool)? = nil) throws {
        let binding=Array(holeCapacity.policyBinding.utf8)
        guard eligibilityPolicy.suffix(binding.count).elementsEqual(binding),
              pose.count == holeCapacity.vertexCount, pairs == holeCapacity.pairs,
              holeCapacity.limit <= SelectedHoleContactDomain.hardPairEnvelope,
              holeCapacity.limit >= pairs.count else { throw CoverageFailure.invalidTopology }
        try self.init(pose:pose,pairs:pairs,topologyVersion:topologyVersion,eligibilityPolicy:eligibilityPolicy,
            bodyIncarnation:bodyIncarnation,recordLimit:recordLimit ?? holeCapacity.limit,totalNodeLimit:totalNodeLimit,
            chargeExternalAttempt:chargeExternalAttempt,chargeExternalNodes:chargeExternalNodes,
            pairCapacity:holeCapacity.limit,proofBearingHole:true)
    }
    convenience init(pose: [CoveragePoint], pairs: [CoveragePair], topologyVersion: UInt64,
        eligibilityPolicy: [UInt8], bodyIncarnation: UUID = UUID(),
        registeredHolePairCapacity: Int, totalNodeLimit: Int = 100_000,
        chargeExternalAttempt: (() -> Bool)? = nil, chargeExternalNodes: ((Int) -> Bool)? = nil) throws {
        guard registeredHolePairCapacity <= max(Self.maximumPairCount, SelectedHoleContactDomain.hardPairEnvelope),
              registeredHolePairCapacity >= pairs.count else { throw CoverageFailure.overflow }
        try self.init(pose:pose,pairs:pairs,topologyVersion:topologyVersion,eligibilityPolicy:eligibilityPolicy,
            bodyIncarnation:bodyIncarnation,recordLimit:registeredHolePairCapacity,totalNodeLimit:totalNodeLimit,
            chargeExternalAttempt:chargeExternalAttempt,chargeExternalNodes:chargeExternalNodes,
            pairCapacity:registeredHolePairCapacity,proofBearingHole:false)
    }
#endif
    private init(pose: [CoveragePoint], pairs: [CoveragePair], topologyVersion: UInt64,
                eligibilityPolicy: [UInt8], bodyIncarnation: UUID = UUID(), recordLimit: Int = SparseContactCoverage.maximumPairCount,
                totalNodeLimit: Int = 100_000,
                chargeExternalAttempt: (() -> Bool)? = nil,
                chargeExternalNodes: ((Int) -> Bool)?, pairCapacity: Int, proofBearingHole: Bool) throws {
        _ = try Self.bits(pose)
        self.pairs = try Self.validatedPairs(pairs, count: pose.count, capacity:pairCapacity)
        guard !eligibilityPolicy.isEmpty else { throw CoverageFailure.missingPolicy }
        guard pairCapacity >= 0, (0...pairCapacity).contains(recordLimit), (0...100_000).contains(totalNodeLimit)
        else { throw CoverageFailure.overflow }
        self.pose = pose; self.policy = eligibilityPolicy; self.topologyVersion = topologyVersion
        self.incarnation = bodyIncarnation
        self.pairCapacity = pairCapacity; self.proofBearingHole = proofBearingHole
#if BALLOON_PHYSICAL_DRAWABLE_EPOCHS_R1
        runtimeSweptDomain = proofBearingHole && RuntimeContactAblation.swept
            ? try RuntimeSweptEdgeCandidates(pairs: self.pairs, capacity: pairCapacity, vertexCount: pose.count) : nil
#endif
        self.recordLimit = recordLimit; self.totalNodeLimit = totalNodeLimit
        self.chargeExternalAttempt = chargeExternalAttempt; self.chargeExternalNodes = chargeExternalNodes
    }

    private static func bits(_ pose: [CoveragePoint]) throws -> [UInt64] {
        guard !pose.isEmpty, pose.allSatisfy({ $0.x.isFinite && $0.y.isFinite })
        else { throw CoverageFailure.invalidPose }
        return pose.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
    }
    // Preserve the original per-pair nonempty/finite check and error ordering.
    // IDs belong to validatedPairs, and sourceBits is an existing full-pose
    // vector: 2*id+1 is therefore within its successfully allocated 2*N words.
    private static func pairBits(_ points: [CoveragePoint], sourceBits: [UInt64],
        ids: [Int]) throws -> [UInt64] {
        guard !points.isEmpty, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite })
        else { throw CoverageFailure.invalidPose }
        let a = 2 * ids[0], b = 2 * ids[1], c = 2 * ids[2], d = 2 * ids[3]
        return [sourceBits[a],sourceBits[a+1],sourceBits[b],sourceBits[b+1],
            sourceBits[c],sourceBits[c+1],sourceBits[d],sourceBits[d+1]]
    }
    private static func validatedPairs(_ input: [CoveragePair], count: Int, capacity: Int) throws -> [CoveragePair] {
        guard input.count <= capacity else { throw CoverageFailure.overflow }
        let result = input.sorted()
        for (i,p) in result.enumerated() {
            guard p.vertices.count == 4, Set(p.vertices).count == 4,
                  p.vertices.allSatisfy({ $0 >= 0 && $0 < count }),
                  i == 0 || result[i-1] != p else { throw CoverageFailure.invalidTopology }
        }
        return result
    }
    private func validateOwner() throws {
        guard !installing && !traversing else { throw CoverageFailure.staleBinding }
        let b = try Self.bits(pose)
        if let r = committed {
            guard r.poseBits == b, r.pairs == pairs, r.eligibilityPolicy == policy,
                  r.topologyVersion == topologyVersion, r.bodyIncarnation == incarnation
            else { throw CoverageFailure.staleBinding }
        }
    }
    public func begin(epoch: [CoveragePoint]) throws -> CoverageRoot {
        try validateOwner()
        guard let root = committed else { throw CoverageFailure.missingRoot }
        guard try Self.bits(epoch) == root.poseBits else { throw CoverageFailure.staleBinding }
        return root // routine begin preserves every episode
    }
    public func state(for pair: CoveragePair, in root: CoverageRoot) throws -> CoveragePairState {
        try validateOwner()
        guard let current = committed, root === current, pairs.contains(pair)
        else { throw CoverageFailure.staleBinding }
        var lo = 0, hi = root.episodes.count
        while lo < hi {
            let mid = lo + (hi-lo)/2
            if root.episodes[mid].pair < pair { lo = mid+1 } else { hi = mid }
        }
        return lo < root.episodes.count && root.episodes[lo].pair == pair ? root.episodes[lo].state : .free
    }

    /// Discrete current-step admission for the selected 2D contour path. It checks
    /// the actual endpoint against every eligible edge pair and replaces pair
    /// history with the endpoint's current state. It deliberately makes no claim
    /// about the private affine chord between substeps.
    /// Numerical 2D transaction. The caller supplies the actual endpoint check;
    /// pair history and strict-zero-crossing enumeration are not a second gate.
    /// No continuous collision or historical coverage certificate is claimed.
    func stageCurrentNumericalEndpoint(_ target:[CoveragePoint],validate:() throws -> Void) throws -> CoverageStage {
        try validateOwner()
        guard pending == nil else {throw CoverageFailure.pendingStage}
        let targetBits=try Self.bits(target),inputBits=try Self.bits(pose)
        guard target.count==pose.count else {throw CoverageFailure.invalidPose}
        let generation=committed?.generation ?? 0
        guard generation<UInt64.max else {throw CoverageFailure.overflow}
        try validate()
        let root=CoverageRoot(bits:targetBits,pairs:pairs,topology:topologyVersion,
            policy:policy,incarnation:incarnation,generation:generation+1,episodes:[])
        let stage=CoverageStage(owner:ownerToken,source:committed,inputBits:inputBits,
            incarnation:incarnation,topology:topologyVersion,policy:policy,
            pose:target,target:root,nodes:0)
        pending=stage
        return stage
    }

    public func proposeCurrentEndpoint(_ target: [CoveragePoint]) throws -> CoverageStage {
        try validateOwner()
        guard pending == nil else { throw CoverageFailure.pendingStage }
        let targetBits = try Self.bits(target), inputBits = try Self.bits(pose)
        guard target.count == pose.count else { throw CoverageFailure.invalidPose }
        let generation = committed?.generation ?? 0
        guard generation < UInt64.max else { throw CoverageFailure.overflow }
        func orient(_ a: CoveragePoint, _ b: CoveragePoint, _ c: CoveragePoint) -> Double {
            (b.x-a.x)*(c.y-a.y) - (b.y-a.y)*(c.x-a.x)
        }
        func onSegment(_ a: CoveragePoint, _ b: CoveragePoint, _ p: CoveragePoint) -> Bool {
            p.x >= min(a.x,b.x) && p.x <= max(a.x,b.x)
                && p.y >= min(a.y,b.y) && p.y <= max(a.y,b.y)
        }
        func intersects(_ a: CoveragePoint, _ b: CoveragePoint, _ c: CoveragePoint, _ d: CoveragePoint) -> Bool {
            let abC=orient(a,b,c), abD=orient(a,b,d), cdA=orient(c,d,a), cdB=orient(c,d,b)
            if abC == 0 && onSegment(a,b,c) { return true }
            if abD == 0 && onSegment(a,b,d) { return true }
            if cdA == 0 && onSegment(c,d,a) { return true }
            if cdB == 0 && onSegment(c,d,b) { return true }
            return (abC < 0) != (abD < 0) && (cdA < 0) != (cdB < 0)
        }
        for pair in pairs {
            let v=pair.vertices
            guard !intersects(target[v[0]],target[v[1]],target[v[2]],target[v[3]]) else {
                throw CoverageFailure.pairRejected("current_endpoint_crossing")
            }
        }
        let root=CoverageRoot(bits:targetBits,pairs:pairs,topology:topologyVersion,
            policy:policy,incarnation:incarnation,generation:generation+1,episodes:[])
        let stage=CoverageStage(owner:ownerToken,source:committed,inputBits:inputBits,
            incarnation:incarnation,topology:topologyVersion,policy:policy,
            pose:target,target:root,nodes:0)
        pending=stage
        return stage
    }

    public func propose(_ target: [CoveragePoint], certify: CoveragePairCertifier) throws -> CoverageStage {
        try validateOwner()
        guard pending == nil else { throw CoverageFailure.pendingStage }
        traversing = true
        defer { traversing = false }
        if let charge = chargeExternalAttempt {
            guard charge() else { throw CoverageFailure.certificateBudget }
        } else {
            guard attempts < 14 else { throw CoverageFailure.certificateBudget }
            attempts += 1 // standalone only; external ledger is never reset by commit
        }
        let targetBits = try Self.bits(target), inputBits = try Self.bits(pose)
        guard target.count == pose.count else { throw CoverageFailure.invalidPose }
        let generation = committed?.generation ?? 0
        guard generation < UInt64.max else { throw CoverageFailure.overflow }
        var output: [CoverageEpisode] = []
        var oldIndex = 0, nodes = 0, visits = 0
        let old = committed?.episodes ?? []
        let visitPairs: [CoveragePair]
#if BALLOON_PHYSICAL_DRAWABLE_EPOCHS_R1
        if let domain = runtimeSweptDomain {
            try domain.validateAdjacentSweep(from: pose, to: target)
            visitPairs = try domain.candidates(from: pose, to: target, retained: old)
            NC7PerformanceObservation.counter("runtime.coverage-canonical-domain", Double(pairs.count))
            NC7PerformanceObservation.counter("runtime.coverage-candidates", Double(visitPairs.count))
        } else { visitPairs = pairs }
#else
        visitPairs = pairs
#endif
        for pair in visitPairs { // R2 omissions have a complete closed-sweep AABB miss.
            let state: CoveragePairState?
            if committed == nil { state = nil }
            else if oldIndex < old.count && old[oldIndex].pair == pair {
                state = old[oldIndex].state; oldIndex += 1
            } else { state = .free }
            let remaining = totalNodeLimit - nodes
            guard remaining > 0 else { throw CoverageFailure.certificateBudget }
            let allowance = min(1_024, remaining)
            let start = pair.vertices.map { pose[$0] }, end = pair.vertices.map { target[$0] }
            let binding = CoverageRequestBinding(startBits: try Self.pairBits(start,sourceBits:inputBits,ids:pair.vertices),
                endBits: try Self.pairBits(end,sourceBits:targetBits,ids:pair.vertices),
                key: pair, state: state, generation: generation, bodyIncarnation: incarnation,
                eligibilityPolicy: policy, topologyVersion: topologyVersion,
                initializing: committed == nil, maxDepth: 36, maxNodes: allowance)
            let input = CoveragePairInput(start: start, end: end, binding: binding)
            let result = certify(input)
            let rejected = result.rejection != nil || result.state == nil
            let chargedLimit = allowance + (rejected ? 1 : 0)
            guard result.weakNodes >= 0, result.orderedNodes >= 0,
                  result.weakNodes <= chargedLimit, result.orderedNodes <= chargedLimit-result.weakNodes
            else { throw CoverageFailure.malformedPairResult }
            let charged = result.weakNodes + result.orderedNodes
            nodes += charged; visits += 1
            if let charge = chargeExternalNodes, !charge(charged) { throw CoverageFailure.certificateBudget }
            guard nodes <= totalNodeLimit else { throw CoverageFailure.certificateBudget }
            guard result.rejection == nil, let next = result.state else {
                throw CoverageFailure.pairRejected(result.rejection ?? "missing result")
            }
            guard result.weakCertified, result.binding == binding else { throw CoverageFailure.malformedPairResult }
            guard next.valid else { throw CoverageFailure.malformedPairResult }
            if next != .free {
                guard output.count < recordLimit else { throw CoverageFailure.overflow }
                output.append(CoverageEpisode(pair: pair, state: next))
            }
        }
        guard visits == visitPairs.count, oldIndex == old.count else { throw CoverageFailure.incompleteCoverage }
        let root = CoverageRoot(bits: targetBits, pairs: pairs, topology: topologyVersion,
                                policy: policy, incarnation: incarnation, generation: generation+1, episodes: output)
        let stage = CoverageStage(owner: ownerToken, source: committed, inputBits: inputBits,
                                  incarnation: incarnation, topology: topologyVersion, policy: policy,
                                  pose: target, target: root, nodes: nodes)
        pending = stage
        return stage
    }
    // Pure exact common translation, proven on the actual rounded endpoint arrays.
    // No cold initialization and no full-pair attempt charge. Pair state/chart is invariant.
    public func proposeTranslation(_ target: [CoveragePoint],
        certifyExactTranslation: ([CoveragePoint], [CoveragePoint]) -> Bool) throws -> CoverageStage {
        try validateOwner()
        guard pending == nil else { throw CoverageFailure.pendingStage }
        guard let source = committed else { throw CoverageFailure.missingRoot }
        traversing = true
        defer { traversing = false }
        let targetBits = try Self.bits(target), inputBits = try Self.bits(pose)
        guard target.count == pose.count else { throw CoverageFailure.invalidPose }
        guard source.generation < UInt64.max else { throw CoverageFailure.overflow }
        guard certifyExactTranslation(pose, target) else {
            throw CoverageFailure.pairRejected("exact actual-output translation unresolved")
        }
        let root = CoverageRoot(bits:targetBits,pairs:pairs,topology:topologyVersion,
            policy:policy,incarnation:incarnation,generation:source.generation+1,episodes:source.episodes)
        let stage = CoverageStage(owner:ownerToken,source:source,inputBits:inputBits,
            incarnation:incarnation,topology:topologyVersion,policy:policy,
            pose:target,target:root,nodes:0)
        pending = stage
        return stage
    }

    public func discard(_ stage: CoverageStage) {
        if pending === stage { pending = nil }
    }

    // Internal model commit only. Core must compose this inside its audited, synchronous
    // final transaction and install the matching physical fields with no later rejection.
    // This method alone does not prove atomicity of external SoftBalloon fields.
    @discardableResult
    func commit(_ stage: CoverageStage, target: [CoveragePoint], otherGates: Bool) throws -> CoverageRoot {
        try validateOwner()
        guard pending === stage else { throw CoverageFailure.staleBinding }
        pending = nil
        guard otherGates else { throw CoverageFailure.rejectedFinalGates }
        guard stage.ownerToken == ownerToken, stage.source === committed,
              stage.inputBits == (try Self.bits(pose)), stage.inputIncarnation == incarnation,
              stage.inputTopology == topologyVersion, stage.inputPolicy == policy,
              stage.target.poseBits == (try Self.bits(target)), stage.target.pairs == pairs,
              stage.target.eligibilityPolicy == policy, stage.target.bodyIncarnation == incarnation,
              stage.target.topologyVersion == topologyVersion else { throw CoverageFailure.staleBinding }
        installing = true
        pose = stage.targetPose; committed = stage.target; attempts = 0
        installing = false
        return stage.target
    }

    // Explicit external lifecycle reset only; NEVER called for scratch/live solver writes.
    public func reset(pose: [CoveragePoint], pairs: [CoveragePair], topologyVersion: UInt64,
                      eligibilityPolicy: [UInt8]) throws {
        guard !installing && !traversing else { throw CoverageFailure.staleBinding }
        _ = try Self.bits(pose)
        guard !proofBearingHole else { throw CoverageFailure.invalidTopology }
        let newPairs = try Self.validatedPairs(pairs, count: pose.count, capacity:pairCapacity)
        guard !eligibilityPolicy.isEmpty else { throw CoverageFailure.missingPolicy }
        self.pose = pose; self.pairs = newPairs; self.policy = eligibilityPolicy
        self.topologyVersion = topologyVersion; incarnation = UUID()
        committed = nil; pending = nil; attempts = 0
    }
#if DEBUG
    // Internal test seam only; never compiled into release and never exposed publicly.
    func _testOnlySetGeneration(_ generation: UInt64) throws {
        try validateOwner()
        guard pending == nil, let r = committed else { throw CoverageFailure.missingRoot }
        committed = CoverageRoot(bits:r.poseBits,pairs:r.pairs,topology:r.topologyVersion,
            policy:r.eligibilityPolicy,incarnation:r.bodyIncarnation,generation:generation,episodes:r.episodes)
    }
#endif

    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_committed=committed;let tx_pose=pose;let tx_pairs=pairs;let tx_policy=policy;let tx_topologyVersion=topologyVersion;let tx_incarnation=incarnation
        let tx_pending=pending;let tx_attempts=attempts;let tx_installing=installing;let tx_traversing=traversing
        func transactionalRestore() {
            committed=tx_committed;pose=tx_pose;pairs=tx_pairs;policy=tx_policy;topologyVersion=tx_topologyVersion;incarnation=tx_incarnation
            pending=tx_pending;attempts=tx_attempts;installing=tx_installing;traversing=tx_traversing
        }
        return transactionalRestore
    }
    // END transactional capture
}
#else
// ISOLATED SOURCE CANDIDATE. Swift compilation/execution remains unrun.
// Pair arithmetic is supplied through PairCertifier; none is implemented here.
import Foundation

public struct CoveragePoint: Equatable {
    public let x: Double
    public let y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct CoveragePair: Hashable, Comparable {
    // Material edge directions are significant; caller supplies canonical pair order.
    public let vertices: [Int]
    public init(_ a: Int, _ b: Int, _ c: Int, _ d: Int) { vertices = [a,b,c,d] }
    public static func < (a: Self, b: Self) -> Bool {
        a.vertices.lexicographicallyPrecedes(b.vertices)
    }
}

public enum CoveragePairState: Equatable {
    case free
    case unoriented
    case ordered(edge: Int, sign: Int)
    fileprivate var valid: Bool {
        if case let .ordered(edge, sign) = self { return (edge == 0 || edge == 1) && (sign == -1 || sign == 1) }
        return true
    }
}

public struct CoverageRequestBinding: Equatable {
    public let startBits: [UInt64]
    public let endBits: [UInt64]
    public let key: CoveragePair
    public let state: CoveragePairState?
    public let generation: UInt64
    public let bodyIncarnation: UUID
    public let eligibilityPolicy: [UInt8]
    public let topologyVersion: UInt64
    public let initializing: Bool
    public let maxDepth: Int
    public let maxNodes: Int
}
public struct CoveragePairInput {
    public let start: [CoveragePoint]
    public let end: [CoveragePoint]
    public let binding: CoverageRequestBinding
}
public struct CoveragePairOutput {
    public let state: CoveragePairState?
    public let binding: CoverageRequestBinding? // exact echo required on acceptance
    public let weakCertified: Bool
    public let weakNodes: Int
    public let orderedNodes: Int
    public let rejection: String?
    public init(state: CoveragePairState?, binding: CoverageRequestBinding?, weakCertified: Bool,
                weakNodes: Int, orderedNodes: Int, rejection: String? = nil) {
        self.state = state; self.binding = binding; self.weakCertified = weakCertified
        self.weakNodes = weakNodes; self.orderedNodes = orderedNodes; self.rejection = rejection
    }
}

public typealias CoveragePairCertifier = (CoveragePairInput) -> CoveragePairOutput

public struct CoverageEpisode: Equatable {
    public let pair: CoveragePair
    public let state: CoveragePairState // never .free in a root
}

public enum CoverageFailure: Error {
    case invalidPose, invalidTopology, missingPolicy, overflow, missingRoot
    case staleBinding, pendingStage, certificateBudget, incompleteCoverage
    case pairRejected(String), malformedPairResult, rejectedFinalGates
}

public final class CoverageRoot {
    public let poseBits: [UInt64]
    public let pairs: [CoveragePair]
    public let topologyVersion: UInt64
    public let eligibilityPolicy: [UInt8] // exact serialization; caller defines and validates it
    public let bodyIncarnation: UUID
    public let generation: UInt64
    public let episodes: [CoverageEpisode] // strictly sorted, complete coverage authorizes omissions
    fileprivate init(bits: [UInt64], pairs: [CoveragePair], topology: UInt64,
                     policy: [UInt8], incarnation: UUID, generation: UInt64,
                     episodes: [CoverageEpisode]) {
        poseBits = bits; self.pairs = pairs; topologyVersion = topology
        eligibilityPolicy = policy; bodyIncarnation = incarnation
        self.generation = generation; self.episodes = episodes
    }
}

public final class CoverageStage {
    fileprivate let ownerToken: UUID
    fileprivate let source: CoverageRoot?
    fileprivate let inputBits: [UInt64]
    fileprivate let inputIncarnation: UUID
    fileprivate let inputTopology: UInt64
    fileprivate let inputPolicy: [UInt8]
    fileprivate let targetPose: [CoveragePoint]
    public let target: CoverageRoot
    public let chargedNodes: Int
    fileprivate init(owner: UUID, source: CoverageRoot?, inputBits: [UInt64],
                     incarnation: UUID, topology: UInt64, policy: [UInt8],
                     pose: [CoveragePoint], target: CoverageRoot, nodes: Int) {
        ownerToken = owner; self.source = source; self.inputBits = inputBits
        inputIncarnation = incarnation; inputTopology = topology; inputPolicy = policy
        targetPose = pose; self.target = target; chargedNodes = nodes
    }
}

// Single-executor draft. No actor annotation is selected here. Integration MUST
// audit actual executor confinement before any use; this class is not Sendable.
// No public root/map setter and no initializer accepting a detached episode vector.
public final class SparseContactCoverage {
    /// Finite edge-pair envelope derived from the largest authenticated bundled
    /// ordinary boundary (267), not a vertex limit on larger sparse/custom poses.
    /// Literal arithmetic is bounded: 267 * 266 = 71,022, then /2 = 35,511.
    public static let maximumPairCount = (267 * (267 - 1)) / 2
    public private(set) var committed: CoverageRoot?
    public private(set) var pose: [CoveragePoint]
    private var pairs: [CoveragePair]
    private var policy: [UInt8]
    private var topologyVersion: UInt64
    private var incarnation: UUID
    private let ownerToken = UUID()
    private var pending: CoverageStage?
    private var attempts = 0
    private let recordLimit: Int
    private let totalNodeLimit: Int
    private let chargeExternalAttempt: (() -> Bool)?
    private let chargeExternalNodes: ((Int) -> Bool)?
    private var installing = false
    private var traversing = false

    public init(pose: [CoveragePoint], pairs: [CoveragePair], topologyVersion: UInt64,
                eligibilityPolicy: [UInt8], bodyIncarnation: UUID = UUID(), recordLimit: Int = SparseContactCoverage.maximumPairCount,
                totalNodeLimit: Int = 100_000,
                chargeExternalAttempt: (() -> Bool)? = nil,
                chargeExternalNodes: ((Int) -> Bool)? = nil) throws {
        _ = try Self.bits(pose)
        self.pairs = try Self.validatedPairs(pairs, count: pose.count)
        guard !eligibilityPolicy.isEmpty else { throw CoverageFailure.missingPolicy }
        guard (0...Self.maximumPairCount).contains(recordLimit), (0...100_000).contains(totalNodeLimit)
        else { throw CoverageFailure.overflow }
        self.pose = pose; self.policy = eligibilityPolicy; self.topologyVersion = topologyVersion
        self.incarnation = bodyIncarnation
        self.recordLimit = recordLimit; self.totalNodeLimit = totalNodeLimit
        self.chargeExternalAttempt = chargeExternalAttempt; self.chargeExternalNodes = chargeExternalNodes
    }

    private static func bits(_ pose: [CoveragePoint]) throws -> [UInt64] {
        guard !pose.isEmpty, pose.allSatisfy({ $0.x.isFinite && $0.y.isFinite })
        else { throw CoverageFailure.invalidPose }
        return pose.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
    }
    // Preserve the original per-pair nonempty/finite check and error ordering.
    // IDs belong to validatedPairs, and sourceBits is an existing full-pose
    // vector: 2*id+1 is therefore within its successfully allocated 2*N words.
    private static func pairBits(_ points: [CoveragePoint], sourceBits: [UInt64],
        ids: [Int]) throws -> [UInt64] {
        guard !points.isEmpty, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite })
        else { throw CoverageFailure.invalidPose }
        let a = 2 * ids[0], b = 2 * ids[1], c = 2 * ids[2], d = 2 * ids[3]
        return [sourceBits[a],sourceBits[a+1],sourceBits[b],sourceBits[b+1],
            sourceBits[c],sourceBits[c+1],sourceBits[d],sourceBits[d+1]]
    }
    private static func validatedPairs(_ input: [CoveragePair], count: Int) throws -> [CoveragePair] {
        guard input.count <= Self.maximumPairCount else { throw CoverageFailure.overflow }
        let result = input.sorted()
        for (i,p) in result.enumerated() {
            guard p.vertices.count == 4, Set(p.vertices).count == 4,
                  p.vertices.allSatisfy({ $0 >= 0 && $0 < count }),
                  i == 0 || result[i-1] != p else { throw CoverageFailure.invalidTopology }
        }
        return result
    }
    private func validateOwner() throws {
        guard !installing && !traversing else { throw CoverageFailure.staleBinding }
        let b = try Self.bits(pose)
        if let r = committed {
            guard r.poseBits == b, r.pairs == pairs, r.eligibilityPolicy == policy,
                  r.topologyVersion == topologyVersion, r.bodyIncarnation == incarnation
            else { throw CoverageFailure.staleBinding }
        }
    }
    public func begin(epoch: [CoveragePoint]) throws -> CoverageRoot {
        try validateOwner()
        guard let root = committed else { throw CoverageFailure.missingRoot }
        guard try Self.bits(epoch) == root.poseBits else { throw CoverageFailure.staleBinding }
        return root // routine begin preserves every episode
    }
    public func state(for pair: CoveragePair, in root: CoverageRoot) throws -> CoveragePairState {
        try validateOwner()
        guard let current = committed, root === current, pairs.contains(pair)
        else { throw CoverageFailure.staleBinding }
        var lo = 0, hi = root.episodes.count
        while lo < hi {
            let mid = lo + (hi-lo)/2
            if root.episodes[mid].pair < pair { lo = mid+1 } else { hi = mid }
        }
        return lo < root.episodes.count && root.episodes[lo].pair == pair ? root.episodes[lo].state : .free
    }

    public func propose(_ target: [CoveragePoint], certify: CoveragePairCertifier) throws -> CoverageStage {
        try validateOwner()
        guard pending == nil else { throw CoverageFailure.pendingStage }
        traversing = true
        defer { traversing = false }
        if let charge = chargeExternalAttempt {
            guard charge() else { throw CoverageFailure.certificateBudget }
        } else {
            guard attempts < 14 else { throw CoverageFailure.certificateBudget }
            attempts += 1 // standalone only; external ledger is never reset by commit
        }
        let targetBits = try Self.bits(target), inputBits = try Self.bits(pose)
        guard target.count == pose.count else { throw CoverageFailure.invalidPose }
        let generation = committed?.generation ?? 0
        guard generation < UInt64.max else { throw CoverageFailure.overflow }
        var output: [CoverageEpisode] = []
        var oldIndex = 0, nodes = 0, visits = 0
        let old = committed?.episodes ?? []
        for pair in pairs { // canonical full enumeration; no skip/exemption API
            let state: CoveragePairState?
            if committed == nil { state = nil }
            else if oldIndex < old.count && old[oldIndex].pair == pair {
                state = old[oldIndex].state; oldIndex += 1
            } else { state = .free }
            let remaining = totalNodeLimit - nodes
            guard remaining > 0 else { throw CoverageFailure.certificateBudget }
            let allowance = min(1_024, remaining)
            let start = pair.vertices.map { pose[$0] }, end = pair.vertices.map { target[$0] }
            let binding = CoverageRequestBinding(startBits: try Self.pairBits(start,sourceBits:inputBits,ids:pair.vertices),
                endBits: try Self.pairBits(end,sourceBits:targetBits,ids:pair.vertices),
                key: pair, state: state, generation: generation, bodyIncarnation: incarnation,
                eligibilityPolicy: policy, topologyVersion: topologyVersion,
                initializing: committed == nil, maxDepth: 36, maxNodes: allowance)
            let input = CoveragePairInput(start: start, end: end, binding: binding)
            let result = certify(input)
            let rejected = result.rejection != nil || result.state == nil
            let chargedLimit = allowance + (rejected ? 1 : 0)
            guard result.weakNodes >= 0, result.orderedNodes >= 0,
                  result.weakNodes <= chargedLimit, result.orderedNodes <= chargedLimit-result.weakNodes
            else { throw CoverageFailure.malformedPairResult }
            let charged = result.weakNodes + result.orderedNodes
            nodes += charged; visits += 1
            if let charge = chargeExternalNodes, !charge(charged) { throw CoverageFailure.certificateBudget }
            guard nodes <= totalNodeLimit else { throw CoverageFailure.certificateBudget }
            guard result.rejection == nil, let next = result.state else {
                throw CoverageFailure.pairRejected(result.rejection ?? "missing result")
            }
            guard result.weakCertified, result.binding == binding else { throw CoverageFailure.malformedPairResult }
            guard next.valid else { throw CoverageFailure.malformedPairResult }
            if next != .free {
                guard output.count < recordLimit else { throw CoverageFailure.overflow }
                output.append(CoverageEpisode(pair: pair, state: next))
            }
        }
        guard visits == pairs.count, oldIndex == old.count else { throw CoverageFailure.incompleteCoverage }
        let root = CoverageRoot(bits: targetBits, pairs: pairs, topology: topologyVersion,
                                policy: policy, incarnation: incarnation, generation: generation+1, episodes: output)
        let stage = CoverageStage(owner: ownerToken, source: committed, inputBits: inputBits,
                                  incarnation: incarnation, topology: topologyVersion, policy: policy,
                                  pose: target, target: root, nodes: nodes)
        pending = stage
        return stage
    }
    // Pure exact common translation, proven on the actual rounded endpoint arrays.
    // No cold initialization and no full-pair attempt charge. Pair state/chart is invariant.
    public func proposeTranslation(_ target: [CoveragePoint],
        certifyExactTranslation: ([CoveragePoint], [CoveragePoint]) -> Bool) throws -> CoverageStage {
        try validateOwner()
        guard pending == nil else { throw CoverageFailure.pendingStage }
        guard let source = committed else { throw CoverageFailure.missingRoot }
        traversing = true
        defer { traversing = false }
        let targetBits = try Self.bits(target), inputBits = try Self.bits(pose)
        guard target.count == pose.count else { throw CoverageFailure.invalidPose }
        guard source.generation < UInt64.max else { throw CoverageFailure.overflow }
        guard certifyExactTranslation(pose, target) else {
            throw CoverageFailure.pairRejected("exact actual-output translation unresolved")
        }
        let root = CoverageRoot(bits:targetBits,pairs:pairs,topology:topologyVersion,
            policy:policy,incarnation:incarnation,generation:source.generation+1,episodes:source.episodes)
        let stage = CoverageStage(owner:ownerToken,source:source,inputBits:inputBits,
            incarnation:incarnation,topology:topologyVersion,policy:policy,
            pose:target,target:root,nodes:0)
        pending = stage
        return stage
    }

    public func discard(_ stage: CoverageStage) {
        if pending === stage { pending = nil }
    }

    // Internal model commit only. Core must compose this inside its audited, synchronous
    // final transaction and install the matching physical fields with no later rejection.
    // This method alone does not prove atomicity of external SoftBalloon fields.
    @discardableResult
    func commit(_ stage: CoverageStage, target: [CoveragePoint], otherGates: Bool) throws -> CoverageRoot {
        try validateOwner()
        guard pending === stage else { throw CoverageFailure.staleBinding }
        pending = nil
        guard otherGates else { throw CoverageFailure.rejectedFinalGates }
        guard stage.ownerToken == ownerToken, stage.source === committed,
              stage.inputBits == (try Self.bits(pose)), stage.inputIncarnation == incarnation,
              stage.inputTopology == topologyVersion, stage.inputPolicy == policy,
              stage.target.poseBits == (try Self.bits(target)), stage.target.pairs == pairs,
              stage.target.eligibilityPolicy == policy, stage.target.bodyIncarnation == incarnation,
              stage.target.topologyVersion == topologyVersion else { throw CoverageFailure.staleBinding }
        installing = true
        pose = stage.targetPose; committed = stage.target; attempts = 0
        installing = false
        return stage.target
    }

    // Explicit external lifecycle reset only; NEVER called for scratch/live solver writes.
    public func reset(pose: [CoveragePoint], pairs: [CoveragePair], topologyVersion: UInt64,
                      eligibilityPolicy: [UInt8]) throws {
        guard !installing && !traversing else { throw CoverageFailure.staleBinding }
        _ = try Self.bits(pose)
        let newPairs = try Self.validatedPairs(pairs, count: pose.count)
        guard !eligibilityPolicy.isEmpty else { throw CoverageFailure.missingPolicy }
        self.pose = pose; self.pairs = newPairs; self.policy = eligibilityPolicy
        self.topologyVersion = topologyVersion; incarnation = UUID()
        committed = nil; pending = nil; attempts = 0
    }
#if DEBUG
    // Internal test seam only; never compiled into release and never exposed publicly.
    func _testOnlySetGeneration(_ generation: UInt64) throws {
        try validateOwner()
        guard pending == nil, let r = committed else { throw CoverageFailure.missingRoot }
        committed = CoverageRoot(bits:r.poseBits,pairs:r.pairs,topology:r.topologyVersion,
            policy:r.eligibilityPolicy,incarnation:r.bodyIncarnation,generation:generation,episodes:r.episodes)
    }
#endif

}
#endif
