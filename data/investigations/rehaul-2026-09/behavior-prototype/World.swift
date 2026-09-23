import Foundation
import Accelerate
import Darwin

// Decision 272 world contact core (data prototype): several bodies, static external polylines and a ground half-plane
// solved as one implicit problem per contact island. Every body keeps its own Kernel (topology, material reference,
// masses, cavity, fill and grab); the World only concatenates their DOFs and adds the cross-object contact energies.

/// Closed polyline of fixed world coordinates. It is a solid obstacle: a body inside the polygon is illegal.
/// It has no mass and no DOF; straight edges stay straight.
struct KinematicPolyline {
    let vertices: [Vec2]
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
}

enum WorldInputError: Error, Equatable {
    case unsupportedSelfContact
    case invalidQuadratureSpacing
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
}

/// Frozen inputs of a failed segment: committed start state, inertial target y and Newton initial iterate.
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
}

struct WorldStepResult {
    var stopReason: WorldStopReason
    var segments: [WorldSegmentDiagnostic]
    var failure: WorldFrozenSegment?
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
        self.bodies = bodies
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
            for a in bodies.indices {
                if Self.ringSetsIntersect(ring, obstacle.vertices, bodies[a].kernel.reference.rings, positions[a]) {
                    throw WorldInputError.obstacleIntersectsBody(obstacle: k, body: a)
                }
                if bodies[a].boundaryVertices.contains(where: { Self.pointInRing(positions[a][$0], indices: ring[0].indices, positions: obstacle.vertices) }) {
                    throw WorldInputError.bodyInsideObstacle(body: a, obstacle: k)
                }
                if obstacle.vertices.contains(where: { Self.pointInMaterial($0, rings: bodies[a].kernel.reference.rings, positions: positions[a]) }) {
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

    func islandPositions(layout: IslandLayout, bodyPositions: [[Vec2]]) -> [Vec2] {
        var positions: [Vec2] = []
        positions.reserveCapacity(layout.particleCount)
        for k in layout.bodyIndices.indices { positions.append(contentsOf: bodyPositions[k]) }
        for quadrature in quadratures { positions.append(contentsOf: quadrature.nodes) }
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
        substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double
    ) -> IslandResult {
        var positions = islandPositions(layout: layout, bodyPositions: initialIterate)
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
    /// inertial prediction y. Contact islands start from the x0/y/initial-iterate bounds grown by h; after solving,
    /// any two bodies of different islands whose Newton-path bounds come within h are merged and re-solved.
    func solveSegment(initialIterate: [[Vec2]], inertialTarget: [[Vec2]], h: Double) -> WorldSegmentSolution {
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
                    h: h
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

    /// End-state feasibility of a solved segment against every body pair, external geometry and the ground.
    func endStateViolation(_ positions: [[Vec2]]) -> WorldStopReason? {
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
        for obstacle in configuration.obstacles {
            let ring = [Ring(indices: Array(obstacle.vertices.indices), role: .outer)]
            for b in bodies.indices where Self.ringSetsIntersect(ring, obstacle.vertices, bodies[b].kernel.reference.rings, positions[b]) {
                return .obstacleIntersection
            }
        }
        if let ground = configuration.ground {
            for b in bodies.indices where positions[b].contains(where: { $0.y <= ground.y }) { return .groundPenetration }
        }
        return nil
    }

    mutating func step(dt: Double = PrototypeDefaults.timeStep, substeps: Int = PrototypeDefaults.substeps, gravity: Vec2) -> WorldStepResult {
        precondition(dt > 0.0 && dt.isFinite && substeps > 0 && gravity.isFinite)
        var segments: [WorldSegmentDiagnostic] = []
        for b in bodies.indices { bodies[b].kernel.updateActiveInflationReference(mode: configuration.inflationReferenceMode) }
        if let violation = endStateViolation(bodies.map(\.kernel.state.positions)) {
            return WorldStepResult(stopReason: violation, segments: segments, failure: frozen(inertialTarget: [], initialIterate: [], h: 0.0))
        }
        if !bodies.allSatisfy({ $0.kernel.state.velocities.allSatisfy(\.isFinite) }) {
            return WorldStepResult(stopReason: .nonFiniteState, segments: segments, failure: frozen(inertialTarget: [], initialIterate: [], h: 0.0))
        }
        let h = dt / Double(substeps)
        var stopReason: WorldStopReason = .converged
        for _ in 0..<substeps {
            for b in bodies.indices { bodies[b].kernel.updateActiveInflationReference(mode: configuration.inflationReferenceMode) }
            let cpuStarted = clock()
            let substepStart = bodies.map(\.kernel.state.positions)
            let inertialTarget = bodies.map { $0.kernel.globalInertialTarget(h: h, gravity: gravity) }
            let initialIterate = substepStart
            let solution = solveSegment(initialIterate: initialIterate, inertialTarget: inertialTarget, h: h)
            let violation = solution.stopReason.isSuccess ? endStateViolation(solution.positions) : solution.stopReason
            if let violation {
                segments.append(segmentDiagnostic(solution: solution, reason: violation, positions: substepStart, h: h, cpuStarted: cpuStarted))
                return WorldStepResult(stopReason: violation, segments: segments, failure: frozen(inertialTarget: inertialTarget, initialIterate: initialIterate, h: h))
            }
            for b in bodies.indices {
                var state = bodies[b].kernel.state
                for particle in state.positions.indices {
                    if state.inverseMasses[particle] > 0.0 {
                        state.positions[particle] = solution.positions[b][particle]
                        state.velocities[particle] = (state.positions[particle] - substepStart[b][particle]) / h
                    } else {
                        state.positions[particle] = substepStart[b][particle]
                        state.velocities[particle] = .zero
                    }
                }
                state.previousPositions = substepStart[b]
                bodies[b].kernel.state = state
            }
            time += h
            if solution.stopReason == .completed { stopReason = .completed }
            segments.append(segmentDiagnostic(solution: solution, reason: solution.stopReason, positions: bodies.map(\.kernel.state.positions), h: h, cpuStarted: cpuStarted))
        }
        return WorldStepResult(stopReason: stopReason, segments: segments, failure: nil)
    }

    private func frozen(inertialTarget: [[Vec2]], initialIterate: [[Vec2]], h: Double) -> WorldFrozenSegment {
        WorldFrozenSegment(
            time: time, h: h,
            positions: bodies.map(\.kernel.state.positions),
            velocities: bodies.map(\.kernel.state.velocities),
            inverseMasses: bodies.map(\.kernel.state.inverseMasses),
            inertialTarget: inertialTarget, initialIterate: initialIterate,
            fills: bodies.map(\.kernel.fill), grabs: bodies.map(\.kernel.grab)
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
    func contactState(positions bodyPositions: [[Vec2]]) -> (counts: WorldContactCounts, cross: Double?, external: Double?, ground: Double?) {
        let layout = makeLayout(bodyIndices: Array(bodies.indices))
        let positions = islandPositions(layout: layout, bodyPositions: bodyPositions)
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
            for b in bodies.indices {
                let gap = min(
                    Self.minimumGap(points: bodies[b].boundaryVertices.map { bodyPositions[b][$0] }, rings: ring, positions: obstacle.vertices),
                    Self.minimumGap(points: obstacle.vertices, rings: bodies[b].kernel.reference.rings, positions: bodyPositions[b])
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
