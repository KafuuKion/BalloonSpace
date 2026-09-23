import Foundation
import Accelerate
import Darwin

// Decision 272 world contact core (data prototype): several bodies, static external polylines and a ground half-plane
// solved as one implicit problem per contact island. Every body keeps its own Kernel (topology, material reference,
// masses, cavity, fill and grab); the World only concatenates their DOFs and adds the cross-object contact energies.

/// One keyframe of a prescribed external-geometry translation.
struct KinematicKeyframe {
    let time: Double
    let offset: Vec2
}

/// Closed polyline of fixed size. It is a solid obstacle: a body inside the polygon is illegal. It has no mass and no
/// DOF; straight edges stay straight. `vertices` are the shape at zero offset; the prescribed translation W(t) is the
/// piecewise-linear interpolation of `keyframes` (constant before the first and after the last; empty means static).
struct KinematicPolyline {
    let vertices: [Vec2]
    var keyframes: [KinematicKeyframe] = []

    func offset(at time: Double) -> Vec2 {
        guard let first = keyframes.first, let last = keyframes.last else { return .zero }
        if time <= first.time { return first.offset }
        if time >= last.time { return last.offset }
        for k in 1..<keyframes.count where time <= keyframes[k].time {
            let a = keyframes[k - 1]
            let b = keyframes[k]
            let u = (time - a.time) / (b.time - a.time)
            return a.offset + (b.offset - a.offset) * u
        }
        return last.offset
    }

    func vertices(offset: Vec2) -> [Vec2] { vertices.map { $0 + offset } }
}

/// Collinear quadrature split of one external polyline for the reverse integral I(W->A). Every straight edge is split
/// into equal collinear pieces no longer than the spacing; node weights are the arc-length shares (half of the two
/// adjacent pieces), frozen for the substep.
struct KinematicQuadrature {
    let nodes: [Vec2]
    let weights: [Double]
    let cornerNodes: [Int]

    init(polyline: KinematicPolyline, spacing: Double) {
        var nodes: [Vec2] = []
        var corners: [Int] = []
        let vertices = polyline.vertices
        for k in vertices.indices {
            let a = vertices[k]
            let b = vertices[(k + 1) % vertices.count]
            // Relative slack keeps an exact multiple of the spacing from gaining a spurious extra piece.
            let segments = max(1, Int(((b - a).length / spacing * (1.0 - 1e-12)).rounded(.up)))
            corners.append(nodes.count)
            nodes.append(a)
            for j in 1..<segments { nodes.append(a + (b - a) * (Double(j) / Double(segments))) }
        }
        self.nodes = nodes
        self.cornerNodes = corners
        self.weights = BoundaryIntegratedContact.referenceWeights(
            restPositions: nodes, rings: [Ring(indices: Array(nodes.indices), role: .outer)], particleCount: nodes.count
        )
    }
}

struct WorldConfiguration {
    var areaCoupling: GlobalMaterialAreaCoupling = .sharedCavity
    var selfContact: GlobalMaterialSelfContact = .boundaryIntegratedBarrier
    var shapeEnergy: GlobalMaterialShapeEnergy = .compressionResistant
    var inflationReferenceMode: GlobalMaterialInflationReferenceMode = .sharedGeometry
    /// Prototype input: world spacing of the collinear quadrature split of external straight edges (m).
    var kinematicQuadratureSpacing: Double = 5e-3
    var ground: Ground?
    var obstacles: [KinematicPolyline] = []
    var outerIterationBudget: Int = 8
    /// Newton start of every segment. `.feasibleSeed` is the decision 272 algorithm; `.committedStart` starts from x0 with
    /// the external geometry already at W1 (the first-batch path) and is kept only for the W1 Kernel comparison and the
    /// naive-baseline gate.
    var newtonStart: WorldNewtonStart = .feasibleSeed
    /// Prototype input: a failed segment is halved at most this many times (same physical time, local h).
    var maxSplitDepth: Int = 3
    /// Prototype input: space-time CCD rounds of the seed search per segment.
    var seedRoundBudget: Int = 128
}

enum WorldNewtonStart {
    case feasibleSeed
    case committedStart
}

enum WorldInputError: Error, Equatable {
    case unsupportedSelfContact
    case invalidQuadratureSpacing
    case invalidSegmentControl
    case inflationReferenceModeUnsupported(body: Int)
    case angleConstraintsUnsupported(body: Int)
    case missingShearModulus(body: Int)
    case nonUniformShearModulus(body: Int)
    case zeroComplianceGrab(body: Int)
    case bodyTopologyInvalid(body: Int)
    case boundariesIntersect(first: Int, second: Int)
    case materialContainment(inner: Int, outer: Int)
    case invalidObstacle(obstacle: Int)
    case obstacleIntersectsBody(obstacle: Int, body: Int)
    case bodyInsideObstacle(body: Int, obstacle: Int)
    case obstacleInsideBodyMaterial(obstacle: Int, body: Int)
    case bodyBelowGround(body: Int)
}

enum WorldStopReason: String {
    case completed
    case converged
    case stalled
    case factorizationFailed
    case nonFiniteState
    case invalidTopology
    case crossBodyIntersection
    case obstacleIntersection
    case groundPenetration
    /// `.committedStart` only: x0 is not a legal state against the external geometry at W1.
    case infeasibleStart
    /// Seed search: the committed start already touches along the space-time path (should not happen for a legal start).
    case seedStartInContact
    /// Seed search: the accumulated relative normal constraints admit no position (LDP/NNLS certificate).
    case seedInfeasible
    /// Seed search: the round budget ran out with contact still predicted along the path.
    case seedBudgetExhausted
    /// Seed search: the contact-free candidate inverts or flattens a material triangle along x0 -> z.
    case seedTriangleInfeasible
    /// Seed search: the small NNLS system could not be factorized or did not terminate within its iteration cap.
    case seedSolverFailed
    /// Acceptance: the space-time path (x0, W0) -> (x, W1) reaches contact.
    case acceptPathContact
    /// Acceptance: a material triangle inverts or flattens along x0 -> x.
    case acceptTriangleInfeasible

    var isSuccess: Bool { self == .completed || self == .converged }
}

struct WorldBody {
    var kernel: Kernel
    /// Uniform triangle shear modulus mu_A of this body (N/m).
    let shearModulusMu2D: Double
    /// Normal-reference boundary weights w_i (half the adjacent reference edge lengths), local particle index.
    let boundaryWeights: [Double]
    /// Boundary vertices in ring order, local particle index.
    let boundaryVertices: [Int]
}

struct WorldOuterDiagnostic {
    var island: Int
    var outerIteration: Int
    var energyBefore: Double
    var energyAfter: Double
    var acceptedStepScale: Double
    var linearResidualNorm: Double
    var relativeLinearResidual: Double
    var cpuSeconds: Double
    var crossRows: Int
    var externalRows: Int
    var groundRows: Int
    var selfRows: Int
}

struct WorldSegmentDiagnostic {
    var time: Double
    var h: Double
    var stopReason: WorldStopReason
    var islands: [[Int]]
    var islandMerges: Int
    var outer: [WorldOuterDiagnostic]
    var crossRows: Int
    var externalRows: Int
    var groundRows: Int
    var selfRows: Int
    var minimumCrossGap: Double?
    var minimumExternalGap: Double?
    var minimumGroundGap: Double?
    var linearMomentum: Vec2
    var angularMomentum: Double
    var cpuSeconds: Double
    /// Halvings of the physical segment that produced this committed piece (0 = unsplit).
    var splitDepth: Int = 0
    /// Space-time CCD rounds and relative normal constraints of the seed search.
    var seedRounds: Int = 0
    var seedConstraints: Int = 0
    /// External-geometry work (dE/dW . dW at the committed end state), drag and material dissipation of this piece (J).
    var externalWork: Double = 0.0
    var dragDissipation: Double = 0.0
    var materialDissipation: Double = 0.0
    var obstacleOffsets: [Vec2] = []
}

/// Relative normal displacement constraint n.[(z_p-x0_p)-((1-s)(z_a-x0_a)+s(z_b-x0_b))] >= 0 built from the earliest
/// space-time event. Indices are in the all-body layout (bodies' particles, then external quadrature nodes); owners are
/// the body index or -1-k for external geometry k. The ground has edge0 = edge1 = -1 and normal +y.
struct WorldSeedConstraint {
    var point: Int
    var edge0: Int
    var edge1: Int
    var pointOwner: Int
    var edgeOwner: Int
    var edgeParameter: Double
    var normal: Vec2
    var eventFraction: Double
}

/// Frozen inputs of a failed segment: committed start state, inertial target y, Newton initial iterate (the seed z when
/// one was found), external-geometry offsets W0/W1, the seed constraints and the unresolved event.
struct WorldFrozenSegment {
    var time: Double
    var h: Double
    var positions: [[Vec2]]
    var velocities: [[Vec2]]
    var inverseMasses: [[Double]]
    var inertialTarget: [[Vec2]]
    var initialIterate: [[Vec2]]
    var fills: [Double]
    var grabs: [GrabConstraint?]
    var reason: WorldStopReason = .completed
    var splitDepth: Int = 0
    var obstacleTime: Double = 0.0
    var obstacleOffsetsStart: [Vec2] = []
    var obstacleOffsetsEnd: [Vec2] = []
    var seedRounds: Int = 0
    var seedConstraints: [WorldSeedConstraint] = []
    var failingEvent: WorldSeedConstraint?
}

struct WorldStepResult {
    var stopReason: WorldStopReason
    var segments: [WorldSegmentDiagnostic]
    var failure: WorldFrozenSegment?
    /// Number of segment halvings performed during this step (successful or not).
    var splits: Int = 0
}

struct WorldSegmentSolution {
    var positions: [[Vec2]]
    var stopReason: WorldStopReason
    var islands: [[Int]]
    var islandMerges: Int
    var outer: [WorldOuterDiagnostic]
}

/// Index space of one island: island bodies' particles concatenated, then every external quadrature node.
struct IslandLayout {
    let bodyIndices: [Int]
    let particleOffsets: [Int]
    let particleCounts: [Int]
    let obstacleNodeOffsets: [Int]
    let particleCount: Int
    let bodyDOFMaps: [[Int]]
    let dofByParticle: [Int]
    let dofCount: Int
    let rowDOFs: [[Int]]
    let rowOffsets: [Int]
    let includeDragCoupling: Bool
    let bodyRings: [[Ring]]
    let bodyTargets: [BoundaryIntegratedContact.TargetGraph]
    let bodySources: [[Int]]
    let bodySourceWeights: [[Double]]
    let obstacleTargets: [BoundaryIntegratedContact.TargetGraph]
    let obstacleSources: [[Int]]
    let obstacleCornerNodes: [[Int]]
    let ccdEdges: [(i0: Int, i1: Int)]
    let ccdOwners: [Int]
}

struct WorldContactCounts {
    var crossRows = 0
    var externalRows = 0
    var groundRows = 0
    var selfRows = 0
}

struct World {
    private(set) var bodies: [WorldBody]
    let configuration: WorldConfiguration
    let quadratures: [KinematicQuadrature]
    private(set) var time: Double = 0.0
    /// Committed external-geometry clock and translations W(obstacleTime); written only together with the body state.
    private(set) var obstacleTime: Double = 0.0
    private(set) var obstacleOffsets: [Vec2]

    init(bodies kernels: [Kernel], configuration: WorldConfiguration = WorldConfiguration()) throws {
        guard configuration.selfContact == .disabled || configuration.selfContact == .boundaryIntegratedBarrier else {
            throw WorldInputError.unsupportedSelfContact
        }
        guard configuration.kinematicQuadratureSpacing > 0.0, configuration.kinematicQuadratureSpacing.isFinite else {
            throw WorldInputError.invalidQuadratureSpacing
        }
        var bodies: [WorldBody] = []
        for (index, kernel) in kernels.enumerated() {
            guard configuration.inflationReferenceMode == .sharedGeometry
                || (configuration.areaCoupling == .sharedCavity && kernel.reference.inflationReferenceGeometry != nil) else {
                throw WorldInputError.inflationReferenceModeUnsupported(body: index)
            }
            guard kernel.reference.angleConstraints.isEmpty else { throw WorldInputError.angleConstraintsUnsupported(body: index) }
            guard let mu = kernel.reference.triangleConstraints.first?.shearModulusMu2D else {
                throw WorldInputError.missingShearModulus(body: index)
            }
            guard kernel.reference.triangleConstraints.allSatisfy({ $0.shearModulusMu2D == mu }) else {
                throw WorldInputError.nonUniformShearModulus(body: index)
            }
            guard kernel.grab?.compliance != 0.0 else { throw WorldInputError.zeroComplianceGrab(body: index) }
            guard kernel.topologyIsValid(positions: kernel.state.positions, checkOrientation: true) else {
                throw WorldInputError.bodyTopologyInvalid(body: index)
            }
            bodies.append(WorldBody(
                kernel: kernel,
                shearModulusMu2D: mu,
                boundaryWeights: BoundaryIntegratedContact.referenceWeights(
                    restPositions: kernel.reference.restPositions, rings: kernel.reference.rings,
                    particleCount: kernel.state.positions.count
                ),
                boundaryVertices: kernel.reference.rings.flatMap(\.indices)
            ))
        }
        for (index, obstacle) in configuration.obstacles.enumerated() {
            guard Self.obstacleIsValid(obstacle) else { throw WorldInputError.invalidObstacle(obstacle: index) }
        }
        guard configuration.maxSplitDepth >= 0, configuration.seedRoundBudget > 0 else { throw WorldInputError.invalidSegmentControl }
        self.bodies = bodies
        self.obstacleOffsets = configuration.obstacles.map { $0.offset(at: 0.0) }
        self.configuration = configuration
        self.quadratures = configuration.obstacles.map {
            KinematicQuadrature(polyline: $0, spacing: configuration.kinematicQuadratureSpacing)
        }
        try validateInitialState()
    }

    static func pairShearModulus(_ first: Double, _ second: Double) -> Double {
        2.0 * first * second / (first + second)
    }

    mutating func setFill(_ amount: Double, body: Int) { bodies[body].kernel.setFill(amount) }
    mutating func setGrab(_ value: GrabConstraint?, body: Int) { bodies[body].kernel.setGrab(value) }

    // MARK: Initial legality

    private func validateInitialState() throws {
        let positions = bodies.map(\.kernel.state.positions)
        for a in bodies.indices {
            for b in bodies.indices where b > a {
                if Self.ringSetsIntersect(bodies[a].kernel.reference.rings, positions[a], bodies[b].kernel.reference.rings, positions[b]) {
                    throw WorldInputError.boundariesIntersect(first: a, second: b)
                }
            }
        }
        for a in bodies.indices {
            for b in bodies.indices where b != a {
                if bodies[a].boundaryVertices.contains(where: { Self.pointInMaterial(positions[a][$0], rings: bodies[b].kernel.reference.rings, positions: positions[b]) }) {
                    throw WorldInputError.materialContainment(inner: a, outer: b)
                }
            }
        }
        for (k, obstacle) in configuration.obstacles.enumerated() {
            let ring = [Ring(indices: Array(obstacle.vertices.indices), role: .outer)]
            let vertices = obstacle.vertices(offset: obstacleOffsets[k])
            for a in bodies.indices {
                if Self.ringSetsIntersect(ring, vertices, bodies[a].kernel.reference.rings, positions[a]) {
                    throw WorldInputError.obstacleIntersectsBody(obstacle: k, body: a)
                }
                if bodies[a].boundaryVertices.contains(where: { Self.pointInRing(positions[a][$0], indices: ring[0].indices, positions: vertices) }) {
                    throw WorldInputError.bodyInsideObstacle(body: a, obstacle: k)
                }
                if vertices.contains(where: { Self.pointInMaterial($0, rings: bodies[a].kernel.reference.rings, positions: positions[a]) }) {
                    throw WorldInputError.obstacleInsideBodyMaterial(obstacle: k, body: a)
                }
            }
        }
        if let ground = configuration.ground {
            for a in bodies.indices where positions[a].contains(where: { $0.y <= ground.y }) {
                throw WorldInputError.bodyBelowGround(body: a)
            }
        }
    }

    private static func obstacleIsValid(_ obstacle: KinematicPolyline) -> Bool {
        let v = obstacle.vertices
        guard v.count >= 3, v.allSatisfy(\.isFinite) else { return false }
        guard obstacle.keyframes.allSatisfy({ $0.time.isFinite && $0.offset.isFinite }),
              zip(obstacle.keyframes, obstacle.keyframes.dropFirst()).allSatisfy({ $0.time < $1.time }) else { return false }
        for k in v.indices where (v[(k + 1) % v.count] - v[k]).length <= 0.0 { return false }
        for i in v.indices {
            for j in v.indices where j > i + 1 && !(i == 0 && j == v.count - 1) {
                if Geometry.segmentsIntersect(v[i], v[(i + 1) % v.count], v[j], v[(j + 1) % v.count]) { return false }
            }
        }
        return abs(Geometry.signedArea(positions: v, indices: Array(v.indices))) > 0.0
    }

    static func pointInRing(_ point: Vec2, indices: [Int], positions: [Vec2]) -> Bool {
        var inside = false
        for offset in indices.indices {
            let a = positions[indices[offset]]
            let b = positions[indices[(offset + 1) % indices.count]]
            if (a.y > point.y) != (b.y > point.y) {
                let crossingX = (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
                if point.x < crossingX { inside.toggle() }
            }
        }
        return inside
    }

    /// Material domain = inside the outer ring and outside every hole ring.
    static func pointInMaterial(_ point: Vec2, rings: [Ring], positions: [Vec2]) -> Bool {
        guard let outer = rings.first(where: { $0.role == .outer }),
              pointInRing(point, indices: outer.indices, positions: positions) else { return false }
        return !rings.contains { $0.role == .hole && pointInRing(point, indices: $0.indices, positions: positions) }
    }

    static func ringSetsIntersect(_ first: [Ring], _ firstPositions: [Vec2], _ second: [Ring], _ secondPositions: [Vec2]) -> Bool {
        for ringA in first {
            for i in ringA.indices.indices {
                let a = firstPositions[ringA.indices[i]]
                let b = firstPositions[ringA.indices[(i + 1) % ringA.indices.count]]
                for ringB in second {
                    for j in ringB.indices.indices {
                        let c = secondPositions[ringB.indices[j]]
                        let d = secondPositions[ringB.indices[(j + 1) % ringB.indices.count]]
                        if Geometry.segmentsIntersect(a, b, c, d) { return true }
                    }
                }
            }
        }
        return false
    }

    // MARK: Island layout

    func makeLayout(bodyIndices: [Int]) -> IslandLayout {
        var particleOffsets: [Int] = []
        var particleCounts: [Int] = []
        var bodyDOFMaps: [[Int]] = []
        var dofByParticle: [Int] = []
        var rowDOFs: [[Int]] = []
        var rowOffsets: [Int] = []
        var nextParticle = 0
        var nextDOF = 0
        for body in bodyIndices {
            let kernel = bodies[body].kernel
            particleOffsets.append(nextParticle)
            particleCounts.append(kernel.state.positions.count)
            var map = Array(repeating: -1, count: kernel.state.positions.count)
            for particle in map.indices where kernel.state.inverseMasses[particle] > 0.0 {
                map[particle] = nextDOF
                nextDOF += 2
            }
            bodyDOFMaps.append(map)
            dofByParticle.append(contentsOf: map)
            nextParticle += kernel.state.positions.count
        }
        for (k, body) in bodyIndices.enumerated() {
            rowOffsets.append(rowDOFs.count)
            rowDOFs.append(contentsOf: bodies[body].kernel.makeGlobalRowDOFs(
                dofByParticle: bodyDOFMaps[k], areaCoupling: configuration.areaCoupling, shapeEnergy: configuration.shapeEnergy
            ))
        }
        var obstacleNodeOffsets: [Int] = []
        for quadrature in quadratures {
            obstacleNodeOffsets.append(nextParticle)
            dofByParticle.append(contentsOf: Array(repeating: -1, count: quadrature.nodes.count))
            nextParticle += quadrature.nodes.count
        }
        let particleCount = nextParticle
        var bodyRings: [[Ring]] = []
        var bodyTargets: [BoundaryIntegratedContact.TargetGraph] = []
        var bodySources: [[Int]] = []
        var bodySourceWeights: [[Double]] = []
        var ccdEdges: [(i0: Int, i1: Int)] = []
        var ccdOwners: [Int] = []
        for (k, body) in bodyIndices.enumerated() {
            let offset = particleOffsets[k]
            let rings = bodies[body].kernel.reference.rings.map { ring in
                Ring(indices: ring.indices.map { $0 + offset }, role: ring.role)
            }
            bodyRings.append(rings)
            bodyTargets.append(BoundaryIntegratedContact.TargetGraph(rings: rings, particleCount: particleCount))
            bodySources.append(bodies[body].boundaryVertices.map { $0 + offset })
            bodySourceWeights.append(bodies[body].boundaryVertices.map { bodies[body].boundaryWeights[$0] })
            for ring in rings {
                for edge in ring.indices.indices {
                    ccdEdges.append((ring.indices[edge], ring.indices[(edge + 1) % ring.indices.count]))
                    ccdOwners.append(k)
                }
            }
        }
        var obstacleTargets: [BoundaryIntegratedContact.TargetGraph] = []
        var obstacleSources: [[Int]] = []
        var obstacleCornerNodes: [[Int]] = []
        for (k, quadrature) in quadratures.enumerated() {
            let offset = obstacleNodeOffsets[k]
            let nodes = quadrature.nodes.indices.map { $0 + offset }
            obstacleTargets.append(BoundaryIntegratedContact.TargetGraph(rings: [Ring(indices: nodes, role: .outer)], particleCount: particleCount))
            obstacleSources.append(nodes)
            let corners = quadrature.cornerNodes.map { $0 + offset }
            obstacleCornerNodes.append(corners)
            for c in corners.indices {
                ccdEdges.append((corners[c], corners[(c + 1) % corners.count]))
                ccdOwners.append(-1 - k)
            }
        }
        return IslandLayout(
            bodyIndices: bodyIndices,
            particleOffsets: particleOffsets,
            particleCounts: particleCounts,
            obstacleNodeOffsets: obstacleNodeOffsets,
            particleCount: particleCount,
            bodyDOFMaps: bodyDOFMaps,
            dofByParticle: dofByParticle,
            dofCount: nextDOF,
            rowDOFs: rowDOFs,
            rowOffsets: rowOffsets,
            includeDragCoupling: bodyIndices.contains { bodies[$0].kernel.parameters.airDragCoefficient > 0.0 },
            bodyRings: bodyRings,
            bodyTargets: bodyTargets,
            bodySources: bodySources,
            bodySourceWeights: bodySourceWeights,
            obstacleTargets: obstacleTargets,
            obstacleSources: obstacleSources,
            obstacleCornerNodes: obstacleCornerNodes,
            ccdEdges: ccdEdges,
            ccdOwners: ccdOwners
        )
    }

    /// Island index-space positions; external quadrature nodes are translated by `obstacleOffsets` (default: committed).
    func islandPositions(layout: IslandLayout, bodyPositions: [[Vec2]], obstacleOffsets offsets: [Vec2]? = nil) -> [Vec2] {
        let offsets = offsets ?? obstacleOffsets
        var positions: [Vec2] = []
        positions.reserveCapacity(layout.particleCount)
        for k in layout.bodyIndices.indices { positions.append(contentsOf: bodyPositions[k]) }
        for (k, quadrature) in quadratures.enumerated() { positions.append(contentsOf: quadrature.nodes.map { $0 + offsets[k] }) }
        return positions
    }

    func bodySlice(_ values: [Vec2], layout: IslandLayout, body k: Int) -> [Vec2] {
        Array(values[layout.particleOffsets[k]..<(layout.particleOffsets[k] + layout.particleCounts[k])])
    }

    // MARK: Contact energies

    private static func bounds(_ indices: [Int], positions: [Vec2]) -> (lower: Vec2, upper: Vec2) {
        var lower = Vec2(x: Double.infinity, y: Double.infinity)
        var upper = Vec2(x: -Double.infinity, y: -Double.infinity)
        for index in indices {
            let p = positions[index]
            lower = Vec2(x: min(lower.x, p.x), y: min(lower.y, p.y))
            upper = Vec2(x: max(upper.x, p.x), y: max(upper.y, p.y))
        }
        return (lower, upper)
    }

    /// Sum_q kappa_q Psi_target(x_q) with kappa_q = mu*w_q/(2h), restricted to sources inside the target bounds grown
    /// by h; other sources have no active target edge, so the restriction does not change any value.
    static func sourceContact(
        positions: [Vec2], sources: [Int], weights: [Double], mu: Double,
        target: BoundaryIntegratedContact.TargetGraph, dofByParticle: [Int], dofCount: Int
    ) -> BoundaryIntegratedContribution? {
        let h = SelfContactBarrier.activationDistance
        let box = bounds(target.vertices, positions: positions)
        var selected: [Int] = []
        var kappas: [Double] = []
        for (local, q) in sources.enumerated() {
            let p = positions[q]
            if p.x < box.lower.x - h || p.x > box.upper.x + h || p.y < box.lower.y - h || p.y > box.upper.y + h { continue }
            selected.append(q)
            kappas.append(mu * weights[local] / (2.0 * h))
        }
        if selected.isEmpty { return nil }
        return BoundaryIntegratedContact.evaluate(
            positions: positions, sources: selected, kappas: kappas, target: target,
            dofByParticle: dofByParticle, dofCount: dofCount
        )
    }

    static func accumulate(_ contribution: BoundaryIntegratedContribution?, into total: inout BoundaryIntegratedContribution) {
        guard let contribution else { return }
        total.energy += contribution.energy
        for dof in total.gradient.indices {
            total.gradient[dof] += contribution.gradient[dof]
            total.baseGradient[dof] += contribution.baseGradient[dof]
        }
        total.rows.append(contentsOf: contribution.rows)
    }

    /// E_AB = mu_AB*(I(A->B)+I(B->A))/(2h) for island bodies `first` and `second`.
    func crossContact(layout: IslandLayout, positions: [Vec2], first: Int, second: Int) -> BoundaryIntegratedContribution {
        let mu = Self.pairShearModulus(bodies[layout.bodyIndices[first]].shearModulusMu2D, bodies[layout.bodyIndices[second]].shearModulusMu2D)
        var total = BoundaryIntegratedContribution(
            energy: 0.0, gradient: Array(repeating: 0.0, count: layout.dofCount),
            baseGradient: Array(repeating: 0.0, count: layout.dofCount), rows: []
        )
        Self.accumulate(Self.sourceContact(
            positions: positions, sources: layout.bodySources[first], weights: layout.bodySourceWeights[first], mu: mu,
            target: layout.bodyTargets[second], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount
        ), into: &total)
        Self.accumulate(Self.sourceContact(
            positions: positions, sources: layout.bodySources[second], weights: layout.bodySourceWeights[second], mu: mu,
            target: layout.bodyTargets[first], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount
        ), into: &total)
        return total
    }

    /// E_AW = mu_A*(I(A->W)+I(W->A))/(2h); the W sources carry the frozen arc-length quadrature weights.
    func externalContact(layout: IslandLayout, positions: [Vec2], body: Int, obstacle: Int) -> BoundaryIntegratedContribution {
        let mu = bodies[layout.bodyIndices[body]].shearModulusMu2D
        var total = BoundaryIntegratedContribution(
            energy: 0.0, gradient: Array(repeating: 0.0, count: layout.dofCount),
            baseGradient: Array(repeating: 0.0, count: layout.dofCount), rows: []
        )
        Self.accumulate(Self.sourceContact(
            positions: positions, sources: layout.bodySources[body], weights: layout.bodySourceWeights[body], mu: mu,
            target: layout.obstacleTargets[obstacle], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount
        ), into: &total)
        Self.accumulate(Self.sourceContact(
            positions: positions, sources: layout.obstacleSources[obstacle], weights: quadratures[obstacle].weights, mu: mu,
            target: layout.bodyTargets[body], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount
        ), into: &total)
        return total
    }

    /// E_ground = mu_A/h*Sum_i w_i b(g_i) over boundary points with exact signed height g_i < h; no PP term. Each active
    /// free point gives one rank-one y row (Schur side, not K0), so the gradient is carried by the row, not baseGradient.
    func groundContact(layout: IslandLayout, positions: [Vec2], body: Int, ground: Ground) -> (energy: Double, gradient: [Int: Double], rows: [GlobalLowRankRow]) {
        let h = SelfContactBarrier.activationDistance
        let mu = bodies[layout.bodyIndices[body]].shearModulusMu2D
        var energy = 0.0
        var gradient: [Int: Double] = [:]
        var rows: [GlobalLowRankRow] = []
        for (local, q) in layout.bodySources[body].enumerated() {
            let gap = positions[q].y - ground.y
            if gap >= h { continue }
            guard gap > 0.0 else { return (.infinity, gradient, rows) }
            let barrier = SelfContactBarrier.evaluate(distance: gap, stiffnessKappa: mu * layout.bodySourceWeights[body][local] / h)
            energy += barrier.energy
            let base = layout.dofByParticle[q]
            if base < 0 { continue }
            gradient[base + 1, default: 0.0] += barrier.firstDerivative
            rows.append(GlobalLowRankRow(
                firstDerivative: barrier.firstDerivative,
                secondDerivative: barrier.secondDerivative,
                jacobian: [GlobalEnergyJacobianEntry(dof: base + 1, value: 1.0)]
            ))
        }
        return (energy, gradient, rows)
    }

    private static func boxesOverlap(_ first: (lower: Vec2, upper: Vec2), _ second: (lower: Vec2, upper: Vec2), margin: Double) -> Bool {
        first.upper.x + margin >= second.lower.x && second.upper.x + margin >= first.lower.x
            && first.upper.y + margin >= second.lower.y && second.upper.y + margin >= first.lower.y
    }

    private static func addContact(_ contribution: BoundaryIntegratedContribution, to system: inout GlobalEnergySystem) -> Int {
        system.energy += contribution.energy
        for dof in system.gradient.indices {
            system.gradient[dof] += contribution.gradient[dof]
            system.baseGradient[dof] += contribution.baseGradient[dof]
        }
        for row in contribution.rows {
            system.lowRankRows.append(GlobalLowRankRow(
                firstDerivative: row.firstDerivative,
                secondDerivative: row.secondDerivative,
                jacobian: zip(row.dofs, row.values).map { GlobalEnergyJacobianEntry(dof: $0.0, value: $0.1) }
            ))
        }
        return contribution.rows.count
    }

    /// One island system: body inertia/material/drag/dissipation/self-contact/area rows on shifted DOFs, then the
    /// cross-body, external and ground rows, all in one K0 + Schur system.
    func assemble(
        layout: IslandLayout, positions: [Vec2], substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double
    ) -> (system: GlobalEnergySystem, counts: WorldContactCounts) {
        var counts = WorldContactCounts()
        let areaRows = configuration.areaCoupling == .sharedCavity ? 1 : 0
        var system: GlobalEnergySystem?
        for k in layout.bodyIndices.indices {
            let body = bodies[layout.bodyIndices[k]]
            let part = body.kernel.makeGlobalEnergySystem(
                positions: bodySlice(positions, layout: layout, body: k),
                inertialTarget: inertialTarget[k],
                substepStart: substepStart[k],
                h: h,
                dofByParticle: layout.bodyDOFMaps[k],
                dofCount: layout.dofCount,
                areaCoupling: configuration.areaCoupling,
                selfContact: configuration.selfContact,
                selfContactKappas: nil,
                shapeEnergy: configuration.shapeEnergy
            )
            counts.selfRows += part.lowRankRows.count - areaRows
            guard var merged = system else {
                system = part
                continue
            }
            merged.energy += part.energy
            for dof in 0..<layout.dofCount {
                merged.gradient[dof] += part.gradient[dof]
                merged.baseGradient[dof] += part.baseGradient[dof]
                merged.baseDiagonal[dof] += part.baseDiagonal[dof]
            }
            for index in merged.dragOffDiagonal.indices { merged.dragOffDiagonal[index] += part.dragOffDiagonal[index] }
            let offset = layout.rowOffsets[k]
            merged.rows.append(contentsOf: part.rows.map {
                GlobalEnergyRow(patternIndex: $0.patternIndex + offset, residual: $0.residual, inverseCompliance: $0.inverseCompliance, jacobian: $0.jacobian)
            })
            merged.lowRankRows.append(contentsOf: part.lowRankRows)
            system = merged
        }
        guard var total = system else { preconditionFailure("island must contain a body") }
        let h0 = SelfContactBarrier.activationDistance
        let boxes = layout.bodySources.map { Self.bounds($0, positions: positions) }
        for first in layout.bodyIndices.indices {
            for second in layout.bodyIndices.indices where second > first {
                if !Self.boxesOverlap(boxes[first], boxes[second], margin: h0) { continue }
                counts.crossRows += Self.addContact(crossContact(layout: layout, positions: positions, first: first, second: second), to: &total)
            }
        }
        for obstacle in quadratures.indices {
            let box = Self.bounds(layout.obstacleSources[obstacle], positions: positions)
            for body in layout.bodyIndices.indices where Self.boxesOverlap(boxes[body], box, margin: h0) {
                counts.externalRows += Self.addContact(externalContact(layout: layout, positions: positions, body: body, obstacle: obstacle), to: &total)
            }
        }
        if let ground = configuration.ground {
            for body in layout.bodyIndices.indices where boxes[body].lower.y - ground.y < h0 {
                let contact = groundContact(layout: layout, positions: positions, body: body, ground: ground)
                total.energy += contact.energy
                for (dof, value) in contact.gradient { total.gradient[dof] += value }
                total.lowRankRows.append(contentsOf: contact.rows)
                counts.groundRows += contact.rows.count
            }
        }
        return (total, counts)
    }

    // MARK: CCD

    func earliestContactFraction(layout: IslandLayout, positions: [Vec2], displacements: [Vec2]) -> Double? {
        var fraction = BoundaryCCD.earliestContactFraction(
            positions: positions, displacements: displacements,
            edges: layout.ccdEdges, owners: layout.ccdOwners,
            includeSameOwner: configuration.selfContact != .disabled
        )
        if let ground = configuration.ground {
            for sources in layout.bodySources {
                for q in sources where layout.dofByParticle[q] >= 0 {
                    let gap = positions[q].y - ground.y
                    let dy = displacements[q].y
                    if gap <= 0.0 {
                        fraction = 0.0
                    } else if dy < 0.0 && gap + dy <= 0.0 {
                        let root = gap / -dy
                        fraction = min(fraction ?? root, root)
                    }
                }
            }
        }
        return fraction
    }

    // MARK: Island solve

    struct IslandResult {
        var positions: [[Vec2]]
        var stopReason: WorldStopReason
        var outer: [WorldOuterDiagnostic]
        var pathLower: [Vec2]
        var pathUpper: [Vec2]
    }

    func solveIsland(
        layout: IslandLayout, islandIndex: Int, initialIterate: [[Vec2]],
        substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double, obstacleOffsets: [Vec2]? = nil
    ) -> IslandResult {
        var positions = islandPositions(layout: layout, bodyPositions: initialIterate, obstacleOffsets: obstacleOffsets)
        var pathLower: [Vec2] = []
        var pathUpper: [Vec2] = []
        for k in layout.bodyIndices.indices {
            let all = substepStart[k] + initialIterate[k]
            let box = Self.bounds(Array(all.indices), positions: all)
            pathLower.append(box.lower)
            pathUpper.append(box.upper)
        }
        func finish(_ reason: WorldStopReason, _ outer: [WorldOuterDiagnostic]) -> IslandResult {
            IslandResult(
                positions: layout.bodyIndices.indices.map { bodySlice(positions, layout: layout, body: $0) },
                stopReason: reason, outer: outer, pathLower: pathLower, pathUpper: pathUpper
            )
        }
        var outerDiagnostics: [WorldOuterDiagnostic] = []
        guard var pattern = Kernel.makeGlobalSparsePattern(
            rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling
        ) else { return finish(.factorizationFailed, outerDiagnostics) }
        defer {
            if let symbolicFactorization = pattern.symbolicFactorization { SparseCleanup(symbolicFactorization) }
        }
        let contactCCD = configuration.selfContact != .disabled || layout.bodyIndices.count > 1
            || !quadratures.isEmpty || configuration.ground != nil
        func energy(_ trial: [Vec2]) -> Double {
            assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h).system.energy
        }
        func record(_ accepted: [Vec2]) {
            for k in layout.bodyIndices.indices {
                let slice = bodySlice(accepted, layout: layout, body: k)
                let box = Self.bounds(Array(slice.indices), positions: slice)
                pathLower[k] = Vec2(x: min(pathLower[k].x, box.lower.x), y: min(pathLower[k].y, box.lower.y))
                pathUpper[k] = Vec2(x: max(pathUpper[k].x, box.upper.x), y: max(pathUpper[k].y, box.upper.y))
            }
        }
        var stopReason: WorldStopReason = .completed
        for outerIteration in 0..<configuration.outerIterationBudget {
            let cpuStarted = clock()
            let (system, counts) = assemble(layout: layout, positions: positions, substepStart: substepStart, inertialTarget: inertialTarget, h: h)
            func diagnostic(after: Double, scale: Double, residual: Double, relative: Double) -> WorldOuterDiagnostic {
                WorldOuterDiagnostic(
                    island: islandIndex, outerIteration: outerIteration, energyBefore: system.energy, energyAfter: after,
                    acceptedStepScale: scale, linearResidualNorm: residual, relativeLinearResidual: relative,
                    cpuSeconds: Kernel.cpuSeconds(since: cpuStarted), crossRows: counts.crossRows,
                    externalRows: counts.externalRows, groundRows: counts.groundRows, selfRows: counts.selfRows
                )
            }
            let gradientNormSquared = system.gradient.reduce(0.0) { $0 + $1 * $1 }
            if gradientNormSquared == 0.0 {
                outerDiagnostics.append(diagnostic(after: system.energy, scale: 0.0, residual: 0.0, relative: 0.0))
                stopReason = .converged
                break
            }
            guard let linear = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern) else {
                outerDiagnostics.append(diagnostic(after: system.energy, scale: 0.0, residual: .infinity, relative: .infinity))
                stopReason = .factorizationFailed
                break
            }
            var displacements = Array(repeating: Vec2.zero, count: layout.particleCount)
            for particle in 0..<layout.particleCount {
                let base = layout.dofByParticle[particle]
                if base >= 0 { displacements[particle] = Vec2(x: linear.solution[base], y: linear.solution[base + 1]) }
            }
            let maximumCorrection = displacements.reduce(0.0) { max($0, $1.length) }
            var materialScale = 1.0
            for k in layout.bodyIndices.indices {
                materialScale = min(materialScale, bodies[layout.bodyIndices[k]].kernel.feasiblePredictionScale(
                    positions: bodySlice(positions, layout: layout, body: k),
                    displacements: bodySlice(displacements, layout: layout, body: k)
                ))
            }
            var feasibilityScale = materialScale
            if contactCCD && materialScale > 0.0 {
                let materialLimitedDisplacements = displacements.map { $0 * materialScale }
                if let fraction = earliestContactFraction(layout: layout, positions: positions, displacements: materialLimitedDisplacements) {
                    feasibilityScale *= 0.9 * fraction
                }
            }
            if maximumCorrection <= Kernel.globalMaterialCorrectionTolerance && feasibilityScale == 1.0 {
                let trial = zip(positions, displacements).map { $0 + $1 }
                outerDiagnostics.append(diagnostic(after: energy(trial), scale: 1.0, residual: linear.residualNorm, relative: linear.relativeResidual))
                positions = trial
                record(trial)
                stopReason = .converged
                break
            }
            var acceptedScale = feasibilityScale
            var acceptedPositions: [Vec2]?
            var acceptedEnergy = system.energy
            while acceptedScale >= Double.ulpOfOne {
                let trial = zip(positions, displacements).map { $0 + $1 * acceptedScale }
                let trialEnergy = energy(trial)
                if trialEnergy.isFinite && trialEnergy < system.energy {
                    acceptedPositions = trial
                    acceptedEnergy = trialEnergy
                    break
                }
                acceptedScale *= 0.5
            }
            outerDiagnostics.append(diagnostic(
                after: acceptedEnergy, scale: acceptedPositions == nil ? 0.0 : acceptedScale,
                residual: linear.residualNorm, relative: linear.relativeResidual
            ))
            guard let acceptedPositions else {
                stopReason = .stalled
                break
            }
            positions = acceptedPositions
            record(acceptedPositions)
        }
        return finish(stopReason, outerDiagnostics)
    }

    // MARK: Segment

    /// Newton from `initialIterate` toward the implicit target built on the committed start state x0 and the true
    /// inertial prediction y, with the external geometry fixed at `obstacleOffsets` (default: committed). Contact
    /// islands start from the x0/y/initial-iterate bounds grown by h; after solving, any two bodies of different
    /// islands whose Newton-path bounds come within h are merged and re-solved.
    func solveSegment(initialIterate: [[Vec2]], inertialTarget: [[Vec2]], h: Double, obstacleOffsets: [Vec2]? = nil) -> WorldSegmentSolution {
        let substepStart = bodies.map(\.kernel.state.positions)
        let h0 = SelfContactBarrier.activationDistance
        let initialBoxes = bodies.indices.map { b -> (lower: Vec2, upper: Vec2) in
            let all = substepStart[b] + inertialTarget[b] + initialIterate[b]
            return Self.bounds(Array(all.indices), positions: all)
        }
        var parent = Array(bodies.indices)
        func root(_ index: Int) -> Int {
            var current = index
            while parent[current] != current { current = parent[current] }
            return current
        }
        for a in bodies.indices {
            for b in bodies.indices where b > a && Self.boxesOverlap(initialBoxes[a], initialBoxes[b], margin: h0) {
                parent[root(b)] = root(a)
            }
        }
        var groups: [[Int]] = []
        for body in bodies.indices {
            if let index = groups.firstIndex(where: { root($0[0]) == root(body) }) { groups[index].append(body) }
            else { groups.append([body]) }
        }
        var solved: [[Int]: IslandResult] = [:]
        var merges = 0
        while true {
            for (index, group) in groups.enumerated() where solved[group] == nil {
                let layout = makeLayout(bodyIndices: group)
                let result = solveIsland(
                    layout: layout, islandIndex: index,
                    initialIterate: group.map { initialIterate[$0] },
                    substepStart: group.map { substepStart[$0] },
                    inertialTarget: group.map { inertialTarget[$0] },
                    h: h, obstacleOffsets: obstacleOffsets
                )
                solved[group] = result
                if !result.stopReason.isSuccess {
                    return WorldSegmentSolution(
                        positions: substepStart, stopReason: result.stopReason, islands: groups,
                        islandMerges: merges, outer: groups.compactMap { solved[$0]?.outer }.flatMap { $0 }
                    )
                }
            }
            func pathBox(_ body: Int) -> (lower: Vec2, upper: Vec2) {
                let group = groups.first { $0.contains(body) }!
                let local = group.firstIndex(of: body)!
                let result = solved[group]!
                return (result.pathLower[local], result.pathUpper[local])
            }
            var mergePair: (Int, Int)?
            search: for i in groups.indices {
                for j in groups.indices where j > i {
                    for a in groups[i] {
                        for b in groups[j] where Self.boxesOverlap(pathBox(a), pathBox(b), margin: h0) {
                            mergePair = (i, j)
                            break search
                        }
                    }
                }
            }
            guard let (i, j) = mergePair else { break }
            let merged = (groups[i] + groups[j]).sorted()
            groups.remove(at: j)
            groups[i] = merged
            merges += 1
        }
        var positions = substepStart
        var reason: WorldStopReason = .converged
        var outer: [WorldOuterDiagnostic] = []
        for group in groups {
            let result = solved[group]!
            for (local, body) in group.enumerated() { positions[body] = result.positions[local] }
            if result.stopReason == .completed { reason = .completed }
            outer.append(contentsOf: result.outer)
        }
        return WorldSegmentSolution(positions: positions, stopReason: reason, islands: groups, islandMerges: merges, outer: outer)
    }

    /// End-state feasibility of a solved segment against every body pair, external geometry (at `obstacleOffsets`,
    /// default committed) and the ground.
    func endStateViolation(_ positions: [[Vec2]], obstacleOffsets offsets: [Vec2]? = nil) -> WorldStopReason? {
        let offsets = offsets ?? obstacleOffsets
        if !positions.allSatisfy({ $0.allSatisfy(\.isFinite) }) { return .nonFiniteState }
        for b in bodies.indices where !bodies[b].kernel.topologyIsValid(positions: positions[b], checkOrientation: true) {
            return .invalidTopology
        }
        for a in bodies.indices {
            for b in bodies.indices where b > a {
                if Self.ringSetsIntersect(bodies[a].kernel.reference.rings, positions[a], bodies[b].kernel.reference.rings, positions[b]) {
                    return .crossBodyIntersection
                }
            }
        }
        for (k, obstacle) in configuration.obstacles.enumerated() {
            let ring = [Ring(indices: Array(obstacle.vertices.indices), role: .outer)]
            let vertices = obstacle.vertices(offset: offsets[k])
            for b in bodies.indices {
                if Self.ringSetsIntersect(ring, vertices, bodies[b].kernel.reference.rings, positions[b])
                    || bodies[b].boundaryVertices.contains(where: { Self.pointInRing(positions[b][$0], indices: ring[0].indices, positions: vertices) }) {
                    return .obstacleIntersection
                }
            }
        }
        if let ground = configuration.ground {
            for b in bodies.indices where positions[b].contains(where: { $0.y <= ground.y }) { return .groundPenetration }
        }
        return nil
    }

    // MARK: Space-time path

    /// Island-space start positions (bodies at `start`, external geometry at W0) and displacements (bodies `end - start`,
    /// external geometry W1 - W0) of the linear space-time path (start, W0) -> (end, W1).
    func relativePath(layout: IslandLayout, start: [[Vec2]], end: [[Vec2]], from w0: [Vec2], to w1: [Vec2]) -> (positions: [Vec2], displacements: [Vec2]) {
        let positions = islandPositions(layout: layout, bodyPositions: start, obstacleOffsets: w0)
        var displacements = Array(repeating: Vec2.zero, count: layout.particleCount)
        for k in layout.bodyIndices.indices {
            for particle in 0..<layout.particleCounts[k] {
                displacements[layout.particleOffsets[k] + particle] = end[k][particle] - start[k][particle]
            }
        }
        for (k, quadrature) in quadratures.enumerated() {
            let delta = w1[k] - w0[k]
            for node in quadrature.nodes.indices { displacements[layout.obstacleNodeOffsets[k] + node] = delta }
        }
        return (positions, displacements)
    }

    struct SpaceTimeEvent {
        var fraction: Double
        /// Moving point reaching `edge0`-`edge1`; -1 when the pair already touches at the start.
        var point: Int
        /// -1 for the ground half-plane.
        var edge0: Int
        var edge1: Int
    }

    /// Earliest contact along the linear path: every body boundary edge pair (same body when self contact is on), every
    /// body edge against the unsplit external polyline edges (both moving), and every boundary point against the ground.
    func earliestSpaceTimeEvent(layout: IslandLayout, positions: [Vec2], displacements: [Vec2]) -> SpaceTimeEvent? {
        var event = BoundaryCCD.earliestContactEvent(
            positions: positions, displacements: displacements, edges: layout.ccdEdges, owners: layout.ccdOwners,
            includeSameOwner: configuration.selfContact != .disabled
        ).map { SpaceTimeEvent(fraction: $0.fraction, point: $0.point, edge0: $0.edge0, edge1: $0.edge1) }
        if let ground = configuration.ground {
            for sources in layout.bodySources {
                for q in sources {
                    let gap = positions[q].y - ground.y
                    let dy = displacements[q].y
                    let root: Double? = gap <= 0.0 ? 0.0 : (dy < 0.0 && gap + dy <= 0.0 ? gap / -dy : nil)
                    if let root, root < (event?.fraction ?? .infinity) {
                        event = SpaceTimeEvent(fraction: root, point: gap <= 0.0 ? -1 : q, edge0: -1, edge1: -1)
                    }
                }
            }
        }
        return event
    }

    func particleOwner(layout: IslandLayout, particle: Int) -> Int {
        for k in layout.bodyIndices.indices.reversed() where particle >= layout.particleOffsets[k] {
            if particle < layout.particleOffsets[k] + layout.particleCounts[k] { return layout.bodyIndices[k] }
        }
        for k in layout.obstacleNodeOffsets.indices.reversed() where particle >= layout.obstacleNodeOffsets[k] { return -1 - k }
        return Int.min
    }

    /// Relative normal constraint of an event: normal and edge parameter at the contact fraction, oriented toward the side
    /// the point approaches from (the strictly positive-gap side just before contact).
    func seedConstraint(layout: IslandLayout, event: SpaceTimeEvent, positions: [Vec2], displacements: [Vec2]) -> WorldSeedConstraint {
        let t = event.fraction
        let owner = particleOwner(layout: layout, particle: event.point)
        guard event.edge0 >= 0 else {
            return WorldSeedConstraint(point: event.point, edge0: -1, edge1: -1, pointOwner: owner, edgeOwner: Int.min, edgeParameter: 0.0, normal: Vec2(x: 0.0, y: 1.0), eventFraction: t)
        }
        let p0 = positions[event.point], a0 = positions[event.edge0], b0 = positions[event.edge1]
        let dp = displacements[event.point], da = displacements[event.edge0], db = displacements[event.edge1]
        let p = p0 + dp * t, a = a0 + da * t, b = b0 + db * t
        let edge = b - a
        let lengthSquared = edge.lengthSquared
        let s = lengthSquared > 0.0 ? min(max(Vec2.dot(p - a, edge) / lengthSquared, 0.0), 1.0) : 0.0
        // c(tau) = cross(b-a, p-a) vanishes at t; the approach side is the sign of c just before t, i.e. -sign(c'(t)).
        let slope = Vec2.cross(db - da, p - a) + Vec2.cross(edge, dp - da)
        let c0 = Vec2.cross(b0 - a0, p0 - a0)
        var normal: Vec2
        if slope != 0.0 || c0 != 0.0 {
            let side = slope != 0.0 ? (slope < 0.0 ? 1.0 : -1.0) : (c0 > 0.0 ? 1.0 : -1.0)
            normal = edge.perpendicularCCW * (side / sqrt(lengthSquared))
        } else {
            let away = p0 - (a0 + (b0 - a0) * s)
            normal = away.length > 0.0 ? away / away.length : edge.perpendicularCCW / sqrt(lengthSquared)
        }
        return WorldSeedConstraint(
            point: event.point, edge0: event.edge0, edge1: event.edge1, pointOwner: owner,
            edgeOwner: particleOwner(layout: layout, particle: event.edge0), edgeParameter: s, normal: normal, eventFraction: t
        )
    }

    enum SeedProjection {
        case solved([Double])
        case infeasible
        case solverFailed
    }

    /// min Sum_i m_i |z_i - y_i|^2/2 subject to a_c . z >= b_c. The rows are scaled to unit norm in the mass metric and the
    /// least-distance problem is solved exactly by Lawson-Hanson NNLS on its Gram matrix (Lawson and Hanson, ch. 23): a
    /// zero NNLS residual certifies that the constraints admit no position.
    static func seedProjection(rows: [[(dof: Int, value: Double)]], rhs: [Double], target: [Double], mass: [Double]) -> SeedProjection {
        var unitRows: [[(dof: Int, value: Double)]] = []
        var unitRHS: [Double] = []
        for (c, row) in rows.enumerated() {
            let scaled = row.map { (dof: $0.dof, value: $0.value / sqrt(mass[$0.dof])) }
            let norm = sqrt(scaled.reduce(0.0) { $0 + $1.value * $1.value })
            let violation = rhs[c] - row.reduce(0.0) { $0 + $1.value * target[$1.dof] }
            if norm == 0.0 {
                if violation > 0.0 { return .infeasible }
                continue
            }
            unitRows.append(scaled.map { (dof: $0.dof, value: $0.value / norm) })
            unitRHS.append(violation / norm)
        }
        let scale = unitRHS.reduce(0.0) { max($0, $1) }
        if scale == 0.0 { return .solved(target) }
        let r = unitRHS.map { $0 / scale }
        let m = r.count
        var q = Array(repeating: Array(repeating: 0.0, count: m), count: m)
        // Rows sorted by DOF and merged: the Gram products are summed in a fixed order (a Dictionary walk would follow the
        // per-process hash seed and change the last bits from run to run).
        let sparse = unitRows.map { row -> [(dof: Int, value: Double)] in
            var merged: [(dof: Int, value: Double)] = []
            for entry in row.sorted(by: { $0.dof < $1.dof }) {
                if let last = merged.last, last.dof == entry.dof { merged[merged.count - 1].value += entry.value } else { merged.append(entry) }
            }
            return merged
        }
        for i in 0..<m {
            for j in i..<m {
                var dot = 0.0
                var a = 0
                var b = 0
                while a < sparse[i].count && b < sparse[j].count {
                    if sparse[i][a].dof == sparse[j][b].dof {
                        dot += sparse[i][a].value * sparse[j][b].value
                        a += 1
                        b += 1
                    } else if sparse[i][a].dof < sparse[j][b].dof {
                        a += 1
                    } else {
                        b += 1
                    }
                }
                q[i][j] = dot + r[i] * r[j]
                q[j][i] = q[i][j]
            }
        }
        var w = Array(repeating: 0.0, count: m)
        var passive = Array(repeating: false, count: m)
        let tolerance = 1e-13
        func solvePassive() -> [Double]? {
            let indices = (0..<m).filter { passive[$0] }
            let n = indices.count
            var l = Array(repeating: Array(repeating: 0.0, count: n), count: n)
            for i in 0..<n {
                for j in 0...i {
                    var sum = q[indices[i]][indices[j]]
                    for k in 0..<j { sum -= l[i][k] * l[j][k] }
                    if i == j {
                        guard sum > 0.0 else { return nil }
                        l[i][i] = sqrt(sum)
                    } else {
                        l[i][j] = sum / l[j][j]
                    }
                }
            }
            var v = indices.map { r[$0] }
            for i in 0..<n {
                for k in 0..<i { v[i] -= l[i][k] * v[k] }
                v[i] /= l[i][i]
            }
            for i in (0..<n).reversed() {
                for k in (i + 1)..<n { v[i] -= l[k][i] * v[k] }
                v[i] /= l[i][i]
            }
            var full = Array(repeating: 0.0, count: m)
            for (k, index) in indices.enumerated() { full[index] = v[k] }
            return full
        }
        var terminated = false
        for _ in 0..<(3 * m + 3) {
            var best = -1
            var bestGradient = tolerance
            for j in 0..<m where !passive[j] {
                var gradient = r[j]
                for k in 0..<m { gradient -= q[j][k] * w[k] }
                if gradient > bestGradient { best = j; bestGradient = gradient }
            }
            if best < 0 { terminated = true; break }
            passive[best] = true
            while true {
                guard let candidate = solvePassive() else { return .solverFailed }
                if (0..<m).allSatisfy({ !passive[$0] || candidate[$0] > 0.0 }) {
                    w = candidate
                    break
                }
                var alpha = 1.0
                for i in 0..<m where passive[i] && candidate[i] <= 0.0 { alpha = min(alpha, w[i] / (w[i] - candidate[i])) }
                for i in 0..<m where passive[i] {
                    w[i] += alpha * (candidate[i] - w[i])
                    if w[i] <= tolerance * 1e-3 { w[i] = 0.0; passive[i] = false }
                }
                if !passive.contains(true) { break }
            }
        }
        guard terminated else { return .solverFailed }
        var rw = 0.0
        var wqw = 0.0
        for i in 0..<m {
            rw += r[i] * w[i]
            for j in 0..<m { wqw += w[i] * q[i][j] * w[j] }
        }
        let residualSquared = wqw - 2.0 * rw + 1.0
        if residualSquared <= 1e-12 || 1.0 - rw <= 0.0 { return .infeasible }
        var z = target
        let factor = scale / (1.0 - rw)
        for (c, row) in unitRows.enumerated() where w[c] != 0.0 {
            for entry in row { z[entry.dof] += factor * w[c] * entry.value / sqrt(mass[entry.dof]) }
        }
        return .solved(z)
    }

    struct SeedOutcome {
        var z: [[Vec2]]?
        var reason: WorldStopReason
        var rounds: Int
        var constraints: [WorldSeedConstraint]
        var failingEvent: WorldSeedConstraint?
    }

    /// Feasible Newton start z for the segment (x0, W0) -> (., W1): starts at y; while the space-time CCD of
    /// (x0, W0) -> (z, W1) finds an event, adds the relative normal constraint of the earliest event and re-projects y
    /// onto all constraints in the mass metric; finally the material triangles must stay feasible along x0 -> z.
    func feasibleSeed(x0: [[Vec2]], y: [[Vec2]], w0: [Vec2], w1: [Vec2]) -> SeedOutcome {
        let layout = makeLayout(bodyIndices: Array(bodies.indices))
        var target = Array(repeating: 0.0, count: layout.dofCount)
        var mass = Array(repeating: 0.0, count: layout.dofCount)
        var start = Array(repeating: Vec2.zero, count: layout.particleCount)
        var known = Array(repeating: Vec2.zero, count: layout.particleCount)
        for k in layout.bodyIndices.indices {
            let state = bodies[layout.bodyIndices[k]].kernel.state
            for particle in 0..<layout.particleCounts[k] {
                let index = layout.particleOffsets[k] + particle
                start[index] = x0[k][particle]
                let base = layout.dofByParticle[index]
                if base < 0 { continue }
                target[base] = y[k][particle].x
                target[base + 1] = y[k][particle].y
                mass[base] = 1.0 / state.inverseMasses[particle]
                mass[base + 1] = mass[base]
            }
        }
        for (k, quadrature) in quadratures.enumerated() {
            for node in quadrature.nodes.indices { known[layout.obstacleNodeOffsets[k] + node] = w1[k] - w0[k] }
        }
        var z = y
        var constraints: [WorldSeedConstraint] = []
        var rows: [[(dof: Int, value: Double)]] = []
        var rhs: [Double] = []
        for round in 1...configuration.seedRoundBudget {
            let path = relativePath(layout: layout, start: x0, end: z, from: w0, to: w1)
            guard let event = earliestSpaceTimeEvent(layout: layout, positions: path.positions, displacements: path.displacements) else {
                for k in layout.bodyIndices.indices {
                    let displacement = zip(z[k], x0[k]).map { $0 - $1 }
                    if bodies[layout.bodyIndices[k]].kernel.feasiblePredictionScale(positions: x0[k], displacements: displacement) < 1.0 {
                        return SeedOutcome(z: nil, reason: .seedTriangleInfeasible, rounds: round, constraints: constraints, failingEvent: nil)
                    }
                }
                return SeedOutcome(z: z, reason: .converged, rounds: round, constraints: constraints, failingEvent: nil)
            }
            guard event.point >= 0 else {
                return SeedOutcome(z: nil, reason: .seedStartInContact, rounds: round, constraints: constraints, failingEvent: nil)
            }
            let constraint = seedConstraint(layout: layout, event: event, positions: path.positions, displacements: path.displacements)
            constraints.append(constraint)
            if round == configuration.seedRoundBudget {
                return SeedOutcome(z: nil, reason: .seedBudgetExhausted, rounds: round, constraints: constraints, failingEvent: constraint)
            }
            // n.[(z_p-x0_p) - (1-s)(z_a-x0_a) - s(z_b-x0_b)] >= 0; known displacements (external nodes, fixed particles) move to the right side.
            let terms: [(particle: Int, coefficient: Double)] = constraint.edge0 < 0
                ? [(constraint.point, 1.0)]
                : [(constraint.point, 1.0), (constraint.edge0, -(1.0 - constraint.edgeParameter)), (constraint.edge1, -constraint.edgeParameter)]
            var row: [(dof: Int, value: Double)] = []
            var bound = 0.0
            for term in terms {
                let base = layout.dofByParticle[term.particle]
                if base >= 0 {
                    row.append((base, term.coefficient * constraint.normal.x))
                    row.append((base + 1, term.coefficient * constraint.normal.y))
                    bound += term.coefficient * Vec2.dot(constraint.normal, start[term.particle])
                } else {
                    bound -= term.coefficient * Vec2.dot(constraint.normal, known[term.particle])
                }
            }
            rows.append(row)
            rhs.append(bound)
            switch Self.seedProjection(rows: rows, rhs: rhs, target: target, mass: mass) {
            case .infeasible:
                return SeedOutcome(z: nil, reason: .seedInfeasible, rounds: round, constraints: constraints, failingEvent: constraint)
            case .solverFailed:
                return SeedOutcome(z: nil, reason: .seedSolverFailed, rounds: round, constraints: constraints, failingEvent: constraint)
            case .solved(let solution):
                for k in layout.bodyIndices.indices {
                    for particle in 0..<layout.particleCounts[k] {
                        let base = layout.dofByParticle[layout.particleOffsets[k] + particle]
                        if base >= 0 { z[k][particle] = Vec2(x: solution[base], y: solution[base + 1]) }
                    }
                }
            }
        }
        preconditionFailure("seed loop returns inside the budget")
    }

    // MARK: Energy ledger

    /// Stored potential of a state: every energy term of the implicit objective except inertia, drag and material
    /// dissipation (target = start = positions), including self, cross-body, external and ground contact.
    func storedEnergy(positions bodyPositions: [[Vec2]], obstacleOffsets offsets: [Vec2]? = nil) -> Double {
        let layout = makeLayout(bodyIndices: Array(bodies.indices))
        let positions = islandPositions(layout: layout, bodyPositions: bodyPositions, obstacleOffsets: offsets)
        return assemble(layout: layout, positions: positions, substepStart: bodyPositions, inertialTarget: bodyPositions, h: 1.0).system.energy
    }

    /// dE/dW of external geometry k at a state (sum of the exact contact gradient over its translated nodes).
    func externalGeneralizedForce(positions bodyPositions: [[Vec2]], obstacleOffsets offsets: [Vec2], obstacle k: Int) -> Vec2 {
        let layout = makeLayout(bodyIndices: Array(bodies.indices))
        let positions = islandPositions(layout: layout, bodyPositions: bodyPositions, obstacleOffsets: offsets)
        let dofByParticle = Array(stride(from: 0, to: 2 * layout.particleCount, by: 2))
        let dofCount = 2 * layout.particleCount
        var force = Vec2.zero
        for body in layout.bodyIndices.indices {
            let mu = bodies[layout.bodyIndices[body]].shearModulusMu2D
            let parts = [
                Self.sourceContact(positions: positions, sources: layout.bodySources[body], weights: layout.bodySourceWeights[body], mu: mu,
                                   target: layout.obstacleTargets[k], dofByParticle: dofByParticle, dofCount: dofCount),
                Self.sourceContact(positions: positions, sources: layout.obstacleSources[k], weights: quadratures[k].weights, mu: mu,
                                   target: layout.bodyTargets[body], dofByParticle: dofByParticle, dofCount: dofCount),
            ]
            for part in parts.compactMap({ $0 }) {
                for node in layout.obstacleSources[k] { force += Vec2(x: part.gradient[2 * node], y: part.gradient[2 * node + 1]) }
            }
        }
        return force
    }

    /// External work Sum_k dE/dW_k(x1, W1).(W1-W0) and the drag and material dissipation F_diss(x1).(x1-x0) of one piece.
    func segmentLedger(x0: [[Vec2]], x1: [[Vec2]], w0: [Vec2], w1: [Vec2], h: Double) -> (external: Double, drag: Double, material: Double) {
        var external = 0.0
        for k in quadratures.indices where w1[k] != w0[k] {
            external += Vec2.dot(externalGeneralizedForce(positions: x1, obstacleOffsets: w1, obstacle: k), w1[k] - w0[k])
        }
        let layout = makeLayout(bodyIndices: Array(bodies.indices))
        let positions = islandPositions(layout: layout, bodyPositions: x1, obstacleOffsets: w1)
        let dissipative = assemble(layout: layout, positions: positions, substepStart: x0, inertialTarget: x1, h: h).system.gradient
        let conservative = assemble(layout: layout, positions: positions, substepStart: x1, inertialTarget: x1, h: h).system.gradient
        var total = 0.0
        var drag = 0.0
        for k in layout.bodyIndices.indices {
            let kernel = bodies[layout.bodyIndices[k]].kernel
            for particle in 0..<layout.particleCounts[k] {
                let base = layout.dofByParticle[layout.particleOffsets[k] + particle]
                if base < 0 { continue }
                let delta = x1[k][particle] - x0[k][particle]
                total += (dissipative[base] - conservative[base]) * delta.x + (dissipative[base + 1] - conservative[base + 1]) * delta.y
                drag += Vec2.dot(QuadraticAirDrag.evaluate(displacement: delta, coefficient: kernel.airDragCoefficients[particle], h: h).gradient, delta)
            }
        }
        return (external, drag, total - drag)
    }

    // MARK: Segment advance

    /// Acceptance of a solved segment: the end state is feasible against W1, the full space-time path (x0, W0) -> (x, W1)
    /// is contact-free and every material triangle stays feasible along x0 -> x. Returns the first violation.
    func acceptanceViolation(x0: [[Vec2]], x: [[Vec2]], w0: [Vec2], w1: [Vec2]) -> (reason: WorldStopReason, event: WorldSeedConstraint?)? {
        if let violation = endStateViolation(x, obstacleOffsets: w1) { return (violation, nil) }
        let layout = makeLayout(bodyIndices: Array(bodies.indices))
        let path = relativePath(layout: layout, start: x0, end: x, from: w0, to: w1)
        if let event = earliestSpaceTimeEvent(layout: layout, positions: path.positions, displacements: path.displacements) {
            let constraint = event.point >= 0 ? seedConstraint(layout: layout, event: event, positions: path.positions, displacements: path.displacements) : nil
            return (.acceptPathContact, constraint)
        }
        for b in x.indices where bodies[b].kernel.feasiblePredictionScale(positions: x0[b], displacements: zip(x[b], x0[b]).map { $0 - $1 }) < 1.0 {
            return (.acceptTriangleInfeasible, nil)
        }
        return nil
    }

    /// Keyframe times of the prescribed external motion strictly inside (t0, t1). A segment is cut at them, so W(t) is
    /// linear on every piece and the chord W0 -> W1 used by the CCD, the seed and the work ledger is the prescribed path.
    /// A keyframe closer than `keyframeSnap` to a piece end (accumulated time rounding) is not a cut; the chord then
    /// deviates from W(t) by at most the velocity jump times that distance.
    func interiorKeyframeTimes(from t0: Double, to t1: Double) -> [Double] {
        let snap = World.keyframeSnap * (t1 - t0)
        let times = configuration.obstacles.flatMap { $0.keyframes.map(\.time) }.filter { $0 > t0 + snap && $0 < t1 - snap }
        return Array(Set(times)).sorted()
    }

    static let keyframeSnap = 1e-9

    enum SegmentOutcome {
        case committed(WorldSegmentDiagnostic)
        case failed(WorldFrozenSegment)
    }

    /// One physical segment [time, time+h]: save the start state, predict y, find the feasible seed z (or x0 in the
    /// `.committedStart` baseline), solve Newton from z toward y with the external geometry at W1, check the end state,
    /// the full space-time path and the triangles, then commit positions, velocities, previous positions, references,
    /// World time and external-geometry time and offsets together. Any failure leaves `self` untouched.
    mutating func advanceSegment(h: Double, gravity: Vec2, splitDepth: Int) -> SegmentOutcome {
        let cpuStarted = clock()
        var trial = self
        for b in trial.bodies.indices { trial.bodies[b].kernel.updateActiveInflationReference(mode: configuration.inflationReferenceMode) }
        let x0 = trial.bodies.map(\.kernel.state.positions)
        let t1 = time + h
        let w0 = obstacleOffsets
        let w1 = configuration.obstacles.map { $0.offset(at: t1) }
        let y = trial.bodies.map { $0.kernel.globalInertialTarget(h: h, gravity: gravity) }
        var seedRounds = 0
        var seedConstraints: [WorldSeedConstraint] = []
        func failure(_ reason: WorldStopReason, iterate: [[Vec2]], event: WorldSeedConstraint?) -> SegmentOutcome {
            var record = frozen(inertialTarget: y, initialIterate: iterate, h: h)
            record.reason = reason
            record.splitDepth = splitDepth
            record.obstacleOffsetsStart = w0
            record.obstacleOffsetsEnd = w1
            record.seedRounds = seedRounds
            record.seedConstraints = seedConstraints
            record.failingEvent = event
            return .failed(record)
        }
        let z: [[Vec2]]
        switch configuration.newtonStart {
        case .committedStart:
            if trial.endStateViolation(x0, obstacleOffsets: w1) != nil { return failure(.infeasibleStart, iterate: x0, event: nil) }
            z = x0
        case .feasibleSeed:
            let seed = trial.feasibleSeed(x0: x0, y: y, w0: w0, w1: w1)
            seedRounds = seed.rounds
            seedConstraints = seed.constraints
            guard let found = seed.z else { return failure(seed.reason, iterate: x0, event: seed.failingEvent) }
            z = found
        }
        let solution = trial.solveSegment(initialIterate: z, inertialTarget: y, h: h, obstacleOffsets: w1)
        guard solution.stopReason.isSuccess else { return failure(solution.stopReason, iterate: z, event: nil) }
        let x = x0.indices.map { b in
            x0[b].indices.map { trial.bodies[b].kernel.state.inverseMasses[$0] > 0.0 ? solution.positions[b][$0] : x0[b][$0] }
        }
        if let violation = trial.acceptanceViolation(x0: x0, x: x, w0: w0, w1: w1) {
            return failure(violation.reason, iterate: z, event: violation.event)
        }
        let ledger = trial.segmentLedger(x0: x0, x1: x, w0: w0, w1: w1, h: h)
        for b in trial.bodies.indices {
            var state = trial.bodies[b].kernel.state
            for particle in state.positions.indices {
                state.positions[particle] = x[b][particle]
                state.velocities[particle] = state.inverseMasses[particle] > 0.0 ? (x[b][particle] - x0[b][particle]) / h : .zero
            }
            state.previousPositions = x0[b]
            trial.bodies[b].kernel.state = state
        }
        trial.time = t1
        trial.obstacleTime = t1
        trial.obstacleOffsets = w1
        self = trial
        var diagnostic = segmentDiagnostic(solution: solution, reason: solution.stopReason, positions: x, h: h, cpuStarted: cpuStarted)
        diagnostic.splitDepth = splitDepth
        diagnostic.seedRounds = seedRounds
        diagnostic.seedConstraints = seedConstraints.count
        diagnostic.externalWork = ledger.external
        diagnostic.dragDissipation = ledger.drag
        diagnostic.materialDissipation = ledger.material
        diagnostic.obstacleOffsets = w1
        return .committed(diagnostic)
    }

    /// Advances [time, time+h], first cut at the interior keyframes of the external motion (pieces keep their local h).
    private mutating func advance(h: Double, gravity: Vec2, segments: inout [WorldSegmentDiagnostic], splits: inout Int) -> WorldFrozenSegment? {
        let cuts = interiorKeyframeTimes(from: time, to: time + h)
        if cuts.isEmpty { return advancePiece(h: h, gravity: gravity, splitDepth: 0, segments: &segments, splits: &splits) }
        let end = time + h
        for cut in cuts {
            if let record = advancePiece(h: cut - time, gravity: gravity, splitDepth: 0, segments: &segments, splits: &splits) { return record }
        }
        return advancePiece(h: end - time, gravity: gravity, splitDepth: 0, segments: &segments, splits: &splits)
    }

    /// Advances one keyframe-free piece; a failed piece is replaced by two halves of the same physical time (local h/2 in
    /// inertia, dissipation, drag and W(t)) down to `maxSplitDepth`, after which the shortest failing segment is returned.
    private mutating func advancePiece(h: Double, gravity: Vec2, splitDepth: Int, segments: inout [WorldSegmentDiagnostic], splits: inout Int) -> WorldFrozenSegment? {
        switch advanceSegment(h: h, gravity: gravity, splitDepth: splitDepth) {
        case .committed(let diagnostic):
            segments.append(diagnostic)
            return nil
        case .failed(let record):
            guard splitDepth < configuration.maxSplitDepth else { return record }
            splits += 1
            if let record = advancePiece(h: 0.5 * h, gravity: gravity, splitDepth: splitDepth + 1, segments: &segments, splits: &splits) { return record }
            return advancePiece(h: 0.5 * h, gravity: gravity, splitDepth: splitDepth + 1, segments: &segments, splits: &splits)
        }
    }

    mutating func step(dt: Double = PrototypeDefaults.timeStep, substeps: Int = PrototypeDefaults.substeps, gravity: Vec2) -> WorldStepResult {
        precondition(dt > 0.0 && dt.isFinite && substeps > 0 && gravity.isFinite)
        var segments: [WorldSegmentDiagnostic] = []
        if let violation = endStateViolation(bodies.map(\.kernel.state.positions)) {
            var record = frozen(inertialTarget: [], initialIterate: [], h: 0.0)
            record.reason = violation
            return WorldStepResult(stopReason: violation, segments: segments, failure: record)
        }
        if !bodies.allSatisfy({ $0.kernel.state.velocities.allSatisfy(\.isFinite) }) {
            var record = frozen(inertialTarget: [], initialIterate: [], h: 0.0)
            record.reason = .nonFiniteState
            return WorldStepResult(stopReason: .nonFiniteState, segments: segments, failure: record)
        }
        let h = dt / Double(substeps)
        var splits = 0
        for _ in 0..<substeps {
            if let record = advance(h: h, gravity: gravity, segments: &segments, splits: &splits) {
                return WorldStepResult(stopReason: record.reason, segments: segments, failure: record, splits: splits)
            }
        }
        let stopReason: WorldStopReason = segments.contains { $0.stopReason == .completed } ? .completed : .converged
        return WorldStepResult(stopReason: stopReason, segments: segments, failure: nil, splits: splits)
    }

    private func frozen(inertialTarget: [[Vec2]], initialIterate: [[Vec2]], h: Double) -> WorldFrozenSegment {
        WorldFrozenSegment(
            time: time, h: h,
            positions: bodies.map(\.kernel.state.positions),
            velocities: bodies.map(\.kernel.state.velocities),
            inverseMasses: bodies.map(\.kernel.state.inverseMasses),
            inertialTarget: inertialTarget, initialIterate: initialIterate,
            fills: bodies.map(\.kernel.fill), grabs: bodies.map(\.kernel.grab),
            obstacleTime: obstacleTime
        )
    }

    // MARK: Diagnostics

    static func pointSegmentDistance(_ p: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let edge = b - a
        let lengthSquared = edge.lengthSquared
        let t = lengthSquared > 0.0 ? min(max(Vec2.dot(p - a, edge) / lengthSquared, 0.0), 1.0) : 0.0
        return (p - (a + edge * t)).length
    }

    static func minimumGap(points: [Vec2], rings: [Ring], positions: [Vec2]) -> Double {
        var minimum = Double.infinity
        for ring in rings {
            for edge in ring.indices.indices {
                let a = positions[ring.indices[edge]]
                let b = positions[ring.indices[(edge + 1) % ring.indices.count]]
                for p in points { minimum = min(minimum, pointSegmentDistance(p, a, b)) }
            }
        }
        return minimum
    }

    /// End-state contact rows (all bodies in one layout), minimum gaps, total momentum and angular momentum.
    func contactState(positions bodyPositions: [[Vec2]], obstacleOffsets offsets: [Vec2]? = nil) -> (counts: WorldContactCounts, cross: Double?, external: Double?, ground: Double?) {
        let offsets = offsets ?? obstacleOffsets
        let layout = makeLayout(bodyIndices: Array(bodies.indices))
        let positions = islandPositions(layout: layout, bodyPositions: bodyPositions, obstacleOffsets: offsets)
        var counts = WorldContactCounts()
        let h0 = SelfContactBarrier.activationDistance
        if configuration.selfContact == .boundaryIntegratedBarrier {
            for b in bodies.indices {
                let kernel = bodies[b].kernel
                counts.selfRows += BoundaryIntegratedContact.evaluate(
                    positions: bodyPositions[b], restPositions: kernel.reference.restPositions, rings: kernel.reference.rings,
                    shearModulusMu2D: bodies[b].shearModulusMu2D, dofByParticle: layout.bodyDOFMaps[b], dofCount: layout.dofCount
                ).rows.count
            }
        }
        var crossGap: Double?
        let boxes = layout.bodySources.map { Self.bounds($0, positions: positions) }
        for a in bodies.indices {
            for b in bodies.indices where b > a {
                let gap = min(
                    Self.minimumGap(points: bodies[a].boundaryVertices.map { bodyPositions[a][$0] }, rings: bodies[b].kernel.reference.rings, positions: bodyPositions[b]),
                    Self.minimumGap(points: bodies[b].boundaryVertices.map { bodyPositions[b][$0] }, rings: bodies[a].kernel.reference.rings, positions: bodyPositions[a])
                )
                crossGap = min(crossGap ?? gap, gap)
                if Self.boxesOverlap(boxes[a], boxes[b], margin: h0) {
                    counts.crossRows += crossContact(layout: layout, positions: positions, first: a, second: b).rows.count
                }
            }
        }
        var externalGap: Double?
        for (k, obstacle) in configuration.obstacles.enumerated() {
            let ring = [Ring(indices: Array(obstacle.vertices.indices), role: .outer)]
            let vertices = obstacle.vertices(offset: offsets[k])
            for b in bodies.indices {
                let gap = min(
                    Self.minimumGap(points: bodies[b].boundaryVertices.map { bodyPositions[b][$0] }, rings: ring, positions: vertices),
                    Self.minimumGap(points: vertices, rings: bodies[b].kernel.reference.rings, positions: bodyPositions[b])
                )
                externalGap = min(externalGap ?? gap, gap)
                counts.externalRows += externalContact(layout: layout, positions: positions, body: b, obstacle: k).rows.count
            }
        }
        var groundGap: Double?
        if let ground = configuration.ground {
            for b in bodies.indices {
                let gap = bodies[b].boundaryVertices.map { bodyPositions[b][$0].y - ground.y }.min() ?? .infinity
                groundGap = min(groundGap ?? gap, gap)
                counts.groundRows += groundContact(layout: layout, positions: positions, body: b, ground: ground).rows.count
            }
        }
        return (counts, crossGap, externalGap, groundGap)
    }

    func momentum() -> (linear: Vec2, angular: Double) {
        var linear = Vec2.zero
        var angular = 0.0
        for body in bodies {
            let state = body.kernel.state
            for particle in state.positions.indices where state.inverseMasses[particle] > 0.0 {
                let mass = 1.0 / state.inverseMasses[particle]
                linear += state.velocities[particle] * mass
                angular += mass * Vec2.cross(state.positions[particle], state.velocities[particle])
            }
        }
        return (linear, angular)
    }

    private func segmentDiagnostic(
        solution: WorldSegmentSolution, reason: WorldStopReason, positions: [[Vec2]], h: Double, cpuStarted: clock_t
    ) -> WorldSegmentDiagnostic {
        let contact = contactState(positions: positions)
        let momentum = momentum()
        return WorldSegmentDiagnostic(
            time: time, h: h, stopReason: reason, islands: solution.islands, islandMerges: solution.islandMerges,
            outer: solution.outer, crossRows: contact.counts.crossRows, externalRows: contact.counts.externalRows,
            groundRows: contact.counts.groundRows, selfRows: contact.counts.selfRows,
            minimumCrossGap: contact.cross, minimumExternalGap: contact.external, minimumGroundGap: contact.ground,
            linearMomentum: momentum.linear, angularMomentum: momentum.angular,
            cpuSeconds: Kernel.cpuSeconds(since: cpuStarted)
        )
    }
}
