import Foundation

// Phase-3 P3-M contact-side pure math (docs/handoff/v2-world-phase3-design-2026-09-23.md A.2, B.2, C.2): the frozen
// smooth-Coulomb friction row, the Huber anchor potentials for grab / hand damping / move, and the polygon overlap
// area with its exact vertex Jacobian plus the saturated separation potential. Nothing here is wired into World; it
// compiles together with Kernel.swift and reuses Vec2, Ring, Ground, SelfContactBarrier, BoundaryIntegratedContact and
// the GlobalLowRankRow / GlobalEnergyJacobianEntry row types so a later World batch can append the output directly.

/// One term's contribution in an island DOF space. Full gradient = baseGradient + sum over rows of
/// firstDerivative * jacobian; second-order model = sum over rows of secondDerivative * jacobian * jacobian^T.
/// Every row has secondDerivative > 0 because `solveSparsePositiveDefinite` rejects any other row; gradient along
/// directions without curvature (friction sliding, Huber linear segments) is carried by baseGradient instead.
struct P3Contribution {
    var energy: Double
    var baseGradient: [GlobalEnergyJacobianEntry]
    var rows: [GlobalLowRankRow]

    static let zero = P3Contribution(energy: 0.0, baseGradient: [], rows: [])

    func denseGradient(dofCount: Int) -> [Double] {
        var gradient = Array(repeating: 0.0, count: dofCount)
        for entry in baseGradient { gradient[entry.dof] += entry.value }
        for row in rows {
            for entry in row.jacobian { gradient[entry.dof] += row.firstDerivative * entry.value }
        }
        return gradient
    }

    /// Gradient coefficient `scale` times `jacobian`, as a row when `curvature` > 0, otherwise as base gradient.
    fileprivate static func single(
        energy: Double, slope: Double, curvature: Double, jacobian: [GlobalEnergyJacobianEntry]
    ) -> P3Contribution {
        if jacobian.isEmpty { return P3Contribution(energy: energy, baseGradient: [], rows: []) }
        if curvature > 0.0 {
            return P3Contribution(
                energy: energy, baseGradient: [],
                rows: [GlobalLowRankRow(firstDerivative: slope, secondDerivative: curvature, jacobian: jacobian)]
            )
        }
        return P3Contribution(
            energy: energy,
            baseGradient: jacobian.map { GlobalEnergyJacobianEntry(dof: $0.dof, value: slope * $0.value) },
            rows: []
        )
    }
}

/// Jacobian entries of sum_k coefficients[k] * direction . x_k over the free particles (dofByParticle >= 0).
private func linearJacobian(
    particles: [Int], coefficients: [Double], direction: Vec2, dofByParticle: [Int]
) -> [GlobalEnergyJacobianEntry] {
    var entries: [GlobalEnergyJacobianEntry] = []
    for (k, particle) in particles.enumerated() {
        let base = dofByParticle[particle]
        if base < 0 { continue }
        let value = direction * coefficients[k]
        if value.x != 0.0 { entries.append(GlobalEnergyJacobianEntry(dof: base, value: value.x)) }
        if value.y != 0.0 { entries.append(GlobalEnergyJacobianEntry(dof: base + 1, value: value.y)) }
    }
    return entries
}

// MARK: - A.2 friction

/// IPC smooth Coulomb pieces with eps = v_eps * h (design A.2).
enum SmoothCoulomb {
    static func f0(_ y: Double, epsilon: Double) -> Double {
        y < epsilon ? -y * y * y / (3.0 * epsilon * epsilon) + y * y / epsilon + epsilon / 3.0 : y
    }

    static func f1(_ y: Double, epsilon: Double) -> Double {
        y < epsilon ? 2.0 * y / epsilon - y * y / (epsilon * epsilon) : 1.0
    }

    static func f1Prime(_ y: Double, epsilon: Double) -> Double {
        y < epsilon ? 2.0 / epsilon - 2.0 * y / (epsilon * epsilon) : 0.0
    }
}

enum FrictionCoefficient {
    /// Default static-creep speed v_eps (design A.2, K item 21).
    static let defaultCreepSpeed = 1e-4 // m/s
    /// Q13 mu(f) = 0.25*(f/100)/(1-f/100); f = 100 is infinite and maps to mu_cap = mu(99) (K item 1).
    static func mu(slider: Double) -> Double {
        precondition(slider >= 0.0 && slider <= 100.0)
        let f = min(slider, 99.0) / 100.0
        return 0.25 * f / (1.0 - f)
    }
}

/// Quantities frozen at the segment start x0 for one active source point q (design A.2):
/// s(x) = t . sum_k coefficients[k] * (x_k - startPositions[k]); particles[0] is q with coefficient 1, the rest are
/// target points with coefficient -beta. A prescribed particle (window node or target, dofByParticle < 0) enters s
/// through the segment-end position the caller puts into `positions`, so W1 - W0 lands in the constant part.
struct FrictionFrame {
    static let tieTolerance = 1e-9

    let particles: [Int]
    let coefficients: [Double]
    let startPositions: [Vec2]
    let normal: Vec2
    let tangent: Vec2
    let normalForce: Double

    /// Point source q against a target boundary graph with barrier weight kappa_q (for example mu_AB*w_q/(2h)).
    /// lambda and n come from the net gradient of kappa_q * Psi_target(x_q) including the PP correction; beta comes
    /// from the active target edge closest to q (largest barrier derivative), its clamped edge parameter giving the
    /// PE weights (1-alpha, alpha) or the PP weight 1 on an end vertex. Distances within `tieTolerance` (relative)
    /// count as a tie and keep the lower edge index, so the choice does not flip under translation rounding (the
    /// concave-corner source is equidistant from both edges). Nil when q has no active target edge.
    static func pointTarget(
        positions: [Vec2], source q: Int, kappa: Double, target: BoundaryIntegratedContact.TargetGraph
    ) -> FrictionFrame? {
        let h = SelfContactBarrier.activationDistance
        var closest: (distance: Double, edge: BoundaryIntegratedContact.Edge, alpha: Double)?
        for edge in target.edges where edge.a != q && edge.b != q {
            guard let value = SelfContactBarrier.pointEdgeDistance(
                vertex: positions[q], edge0: positions[edge.a], edge1: positions[edge.b]
            ) else { return nil }
            if value.distance >= h { continue }
            if let current = closest, value.distance >= current.distance * (1.0 - tieTolerance) { continue }
            closest = (value.distance, edge, value.edgeParameter)
        }
        guard let closest else { return nil }
        var sourceDOF = Array(repeating: -1, count: positions.count)
        sourceDOF[q] = 0
        let contribution = BoundaryIntegratedContact.evaluate(
            positions: positions, sources: [q], kappas: [kappa], target: target, dofByParticle: sourceDOF, dofCount: 2
        )
        guard contribution.energy.isFinite else { return nil }
        let gradient = Vec2(x: contribution.gradient[0], y: contribution.gradient[1])
        let lambda = gradient.length
        guard lambda > 0.0 else { return nil }
        let normal = -gradient / lambda
        var particles = [q]
        var coefficients = [1.0]
        for (particle, beta) in [(closest.edge.a, 1.0 - closest.alpha), (closest.edge.b, closest.alpha)] where beta != 0.0 {
            particles.append(particle)
            coefficients.append(-beta)
        }
        return FrictionFrame(
            particles: particles, coefficients: coefficients, startPositions: particles.map { positions[$0] },
            normal: normal, tangent: normal.perpendicularCCW, normalForce: lambda
        )
    }

    /// Point source q above the static ground half-plane with barrier weight kappa_q (World uses mu_A*w_q/h).
    static func ground(positions: [Vec2], source q: Int, kappa: Double, ground: Ground) -> FrictionFrame? {
        let gap = positions[q].y - ground.y
        guard gap > 0.0, gap < SelfContactBarrier.activationDistance else { return nil }
        let lambda = -SelfContactBarrier.evaluate(distance: gap, stiffnessKappa: kappa).firstDerivative
        guard lambda > 0.0 else { return nil }
        let normal = Vec2(x: 0.0, y: 1.0)
        return FrictionFrame(
            particles: [q], coefficients: [1.0], startPositions: [positions[q]],
            normal: normal, tangent: normal.perpendicularCCW, normalForce: lambda
        )
    }

    /// Static arbitrary-orientation screen wall with inward unit normal and allowed gap n·x - d > 0.
    static func halfPlane(positions: [Vec2], source q: Int, kappa: Double, normal: Vec2, offset: Double) -> FrictionFrame? {
        let gap = Vec2.dot(normal, positions[q]) - offset
        guard gap > 0.0, gap < SelfContactBarrier.activationDistance else { return nil }
        let lambda = -SelfContactBarrier.evaluate(distance: gap, stiffnessKappa: kappa).firstDerivative
        guard lambda > 0.0 else { return nil }
        return FrictionFrame(
            particles: [q], coefficients: [1.0], startPositions: [positions[q]],
            normal: normal, tangent: normal.perpendicularCCW, normalForce: lambda
        )
    }
}

/// D_fric = mu*lambda*f0(|s|) for one frozen frame (design A.2).
struct FrictionRow {
    let frame: FrictionFrame
    let mu: Double
    let epsilon: Double

    init(frame: FrictionFrame, mu: Double, creepSpeed: Double = FrictionCoefficient.defaultCreepSpeed, h: Double) {
        precondition(mu >= 0.0 && creepSpeed > 0.0 && h > 0.0)
        self.frame = frame
        self.mu = mu
        epsilon = creepSpeed * h
    }

    func slip(positions: [Vec2]) -> Double {
        var relative = Vec2.zero
        for (k, particle) in frame.particles.enumerated() {
            relative += (positions[particle] - frame.startPositions[k]) * frame.coefficients[k]
        }
        return Vec2.dot(frame.tangent, relative)
    }

    func evaluate(positions: [Vec2], dofByParticle: [Int]) -> P3Contribution {
        let s = slip(positions: positions)
        let y = abs(s)
        let scale = mu * frame.normalForce
        let sign: Double = s > 0.0 ? 1.0 : (s < 0.0 ? -1.0 : 0.0)
        return P3Contribution.single(
            energy: scale * SmoothCoulomb.f0(y, epsilon: epsilon),
            slope: scale * SmoothCoulomb.f1(y, epsilon: epsilon) * sign,
            curvature: scale * SmoothCoulomb.f1Prime(y, epsilon: epsilon),
            jacobian: linearJacobian(
                particles: frame.particles, coefficients: frame.coefficients, direction: frame.tangent,
                dofByParticle: dofByParticle
            )
        )
    }

    /// frictionDissipation = mu*lambda*f1(|s(x1)|)*|s(x1)| >= 0: the applied friction force times the slip.
    func dissipation(positions: [Vec2]) -> Double {
        let y = abs(slip(positions: positions))
        return mu * frame.normalForce * SmoothCoulomb.f1(y, epsilon: epsilon) * y
    }
}

// MARK: - B.2 Huber anchor potentials

/// H(r) = k r^2/2 for r <= r_c = F/k, F (r - r_c/2) beyond: convex, C1, slope min(k r, F).
enum Huber {
    static func value(_ r: Double, stiffness k: Double, cap F: Double) -> Double {
        let rc = F / k
        return r <= rc ? 0.5 * k * r * r : F * (r - 0.5 * rc)
    }

    static func slope(_ r: Double, stiffness k: Double, cap F: Double) -> Double {
        r <= F / k ? k * r : F
    }
}

enum GrabWeights {
    /// sigma = 0.3 * sqrt(A/pi), the 1.x SoftAnchor width.
    static func sigma(area: Double) -> Double { 0.3 * sqrt(area / Double.pi) }

    /// Normalized Gaussian weights of the ring vertices in the arc-length distance from the boundary point closest to
    /// `point` (design B.2), computed on the grab-time positions and frozen afterwards. Weights below 1e-9 of the
    /// peak are dropped before normalizing so the Schur row keeps only the anchor support.
    static func gaussianArcLength(positions: [Vec2], ring: [Int], point: Vec2, sigma: Double) -> (particles: [Int], weights: [Double]) {
        let n = ring.count
        precondition(n >= 3 && sigma > 0.0)
        var cumulative = [0.0]
        for k in 0..<n { cumulative.append(cumulative[k] + (positions[ring[(k + 1) % n]] - positions[ring[k]]).length) }
        let perimeter = cumulative[n]
        var foot = 0.0
        var best = Double.infinity
        for k in 0..<n {
            let a = positions[ring[k]]
            let d = positions[ring[(k + 1) % n]] - a
            let t = d.lengthSquared > 0.0 ? min(max(Vec2.dot(point - a, d) / d.lengthSquared, 0.0), 1.0) : 0.0
            let distance = (a + d * t - point).length
            if distance < best {
                best = distance
                foot = cumulative[k] + t * (cumulative[k + 1] - cumulative[k])
            }
        }
        var particles: [Int] = []
        var raw: [Double] = []
        for k in 0..<n {
            let along = abs(cumulative[k] - foot)
            let arc = min(along, perimeter - along)
            let w = exp(-0.5 * arc * arc / (sigma * sigma))
            if w < 1e-9 { continue }
            particles.append(ring[k])
            raw.append(w)
        }
        let total = raw.reduce(0.0, +)
        return (particles, raw.map { $0 / total })
    }
}

/// H_{k,F}(|a(x) - target|) with a(x) = sum_i w_i x_i. Grab, hand damping and move are three instances (design B.2).
struct HuberAnchor {
    let particles: [Int]
    let weights: [Double]
    let target: Vec2
    let stiffness: Double
    let forceCap: Double

    /// E_grab with target g1 = g(t0+h), k = omega_g^2 M, F = F_cap.
    static func grab(particles: [Int], weights: [Double], target: Vec2, stiffness: Double, forceCap: Double) -> HuberAnchor {
        HuberAnchor(particles: particles, weights: weights, target: target, stiffness: stiffness, forceCap: forceCap)
    }

    /// D_hand = h*phi(|u|/h), u = (a(x)-a(x0)) - (g1-g0), phi Huber with (c, F_d). This equals H_{c/h,F_d}(|u|)
    /// (quadratic h*c(|u|/h)^2/2 = (c/h)|u|^2/2, linear kink at |u| = h*v_c = h*F_d/c = F_d/(c/h)), so the target is
    /// a(x0) + (g1 - g0) and the stiffness c/h.
    static func handDamping(
        particles: [Int], weights: [Double], startPositions: [Vec2], handStart: Vec2, handEnd: Vec2,
        damping: Double, forceCap: Double, h: Double
    ) -> HuberAnchor {
        var start = Vec2.zero
        for (k, particle) in particles.enumerated() { start += startPositions[particle] * weights[k] }
        return HuberAnchor(
            particles: particles, weights: weights, target: start + (handEnd - handStart),
            stiffness: damping / h, forceCap: forceCap
        )
    }

    /// E_move on the mass-weighted centroid: weights m_i/M.
    static func move(particles: [Int], masses: [Double], target: Vec2, stiffness: Double, forceCap: Double) -> HuberAnchor {
        let total = masses.reduce(0.0, +)
        return HuberAnchor(
            particles: particles, weights: masses.map { $0 / total }, target: target, stiffness: stiffness, forceCap: forceCap
        )
    }

    var kinkRadius: Double { forceCap / stiffness }

    func anchor(positions: [Vec2]) -> Vec2 {
        var a = Vec2.zero
        for (k, particle) in particles.enumerated() { a += positions[particle] * weights[k] }
        return a
    }

    /// Force the term applies to the anchor (minus the gradient with respect to a): the hand-force readout piece.
    func force(positions: [Vec2]) -> Vec2 {
        let d = anchor(positions: positions) - target
        let r = d.length
        if r == 0.0 { return .zero }
        return d * (-Huber.slope(r, stiffness: stiffness, cap: forceCap) / r)
    }

    /// r <= r_c: two rows (x, y), secondDerivative k, jacobian w_i on that axis. r > r_c: the gradient F*w_i*n goes to
    /// baseGradient and one row along n_perp carries the exact Hessian (F/r)(I - n n^T).
    func evaluate(positions: [Vec2], dofByParticle: [Int]) -> P3Contribution {
        let d = anchor(positions: positions) - target
        let r = d.length
        let energy = Huber.value(r, stiffness: stiffness, cap: forceCap)
        if r <= kinkRadius {
            let xRow = linearJacobian(particles: particles, coefficients: weights, direction: Vec2(x: 1.0, y: 0.0), dofByParticle: dofByParticle)
            let yRow = linearJacobian(particles: particles, coefficients: weights, direction: Vec2(x: 0.0, y: 1.0), dofByParticle: dofByParticle)
            var rows: [GlobalLowRankRow] = []
            if !xRow.isEmpty { rows.append(GlobalLowRankRow(firstDerivative: stiffness * d.x, secondDerivative: stiffness, jacobian: xRow)) }
            if !yRow.isEmpty { rows.append(GlobalLowRankRow(firstDerivative: stiffness * d.y, secondDerivative: stiffness, jacobian: yRow)) }
            return P3Contribution(energy: energy, baseGradient: [], rows: rows)
        }
        let n = d / r
        let along = linearJacobian(particles: particles, coefficients: weights, direction: n, dofByParticle: dofByParticle)
        let across = linearJacobian(particles: particles, coefficients: weights, direction: n.perpendicularCCW, dofByParticle: dofByParticle)
        return P3Contribution(
            energy: energy,
            baseGradient: along.map { GlobalEnergyJacobianEntry(dof: $0.dof, value: forceCap * $0.value) },
            rows: across.isEmpty ? [] : [GlobalLowRankRow(firstDerivative: 0.0, secondDerivative: forceCap / r, jacobian: across)]
        )
    }
}

// MARK: - C.2 polygon overlap area and separation potential

/// Overlap area of two material domains (outer rings minus holes, even-odd membership) and dA/dx for every particle.
struct PolygonOverlap {
    let area: Double
    let gradient: [Vec2]
}

/// A(P cap Q) = 1/2 * (sum over boundary pieces of P inside Q + pieces of Q inside P) of cross(p0, p1), each ring
/// oriented with its domain on the left. dA/dx is the shape derivative: for every included piece [t0, t1] of edge
/// a->b, the outward normal times |b-a| weighted by the hat integrals int(1-t) and int(t) goes to a and b. The
/// intersection points move with both polygons, and their chain-rule terms cancel between the two pieces that meet
/// there, which is why no explicit intersection-point Jacobian appears.
///
/// Ties are resolved as if the first domain were eroded by an infinitesimal amount: a piece lying on a collinear edge
/// of the other domain counts only when it belongs to the first domain and both edges run in the same effective
/// direction; opposite-direction contact counts for neither. Area and gradient are then the limits under that erosion.
enum PolygonOverlapMath {
    /// Two edges are collinear when all four endpoint-to-line distances are within this fraction of the longer edge.
    static let collinearTolerance = 1e-12
    /// Slack on the segment-intersection parameters; an extra split point is harmless, a missed one is not.
    static let splitTolerance = 1e-10

    private struct DomainEdge {
        let a: Int
        let b: Int
        let orientation: Double
    }

    private static func domainEdges(_ rings: [Ring], positions: [Vec2]) -> [DomainEdge] {
        var edges: [DomainEdge] = []
        for ring in rings {
            let n = ring.indices.count
            let origin = positions[ring.indices[0]]
            var twiceArea = 0.0
            for k in 0..<n {
                twiceArea += Vec2.cross(positions[ring.indices[k]] - origin, positions[ring.indices[(k + 1) % n]] - origin)
            }
            let orientation = (twiceArea > 0.0 ? 1.0 : -1.0) * (ring.role == .outer ? 1.0 : -1.0)
            for k in 0..<n { edges.append(DomainEdge(a: ring.indices[k], b: ring.indices[(k + 1) % n], orientation: orientation)) }
        }
        return edges
    }

    /// Even-odd membership over all rings (outer minus holes); exact for points off the boundary.
    static func contains(_ point: Vec2, rings: [Ring], positions: [Vec2]) -> Bool {
        var inside = false
        for ring in rings {
            let n = ring.indices.count
            for k in 0..<n {
                let a = positions[ring.indices[k]]
                let b = positions[ring.indices[(k + 1) % n]]
                if (a.y > point.y) != (b.y > point.y) {
                    let x = a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y)
                    if point.x < x { inside.toggle() }
                }
            }
        }
        return inside
    }

    private static func bounds(_ rings: [Ring], positions: [Vec2]) -> (lower: Vec2, upper: Vec2) {
        var lower = Vec2(x: Double.infinity, y: Double.infinity)
        var upper = Vec2(x: -Double.infinity, y: -Double.infinity)
        for ring in rings {
            for index in ring.indices {
                let p = positions[index]
                lower = Vec2(x: min(lower.x, p.x), y: min(lower.y, p.y))
                upper = Vec2(x: max(upper.x, p.x), y: max(upper.y, p.y))
            }
        }
        return (lower, upper)
    }

    static func overlap(positions: [Vec2], first: [Ring], second: [Ring]) -> PolygonOverlap {
        var gradient = Array(repeating: Vec2.zero, count: positions.count)
        let firstBox = bounds(first, positions: positions)
        let secondBox = bounds(second, positions: positions)
        if firstBox.upper.x < secondBox.lower.x || secondBox.upper.x < firstBox.lower.x
            || firstBox.upper.y < secondBox.lower.y || secondBox.upper.y < firstBox.lower.y {
            return PolygonOverlap(area: 0.0, gradient: gradient)
        }
        let origin = Vec2(
            x: 0.5 * (max(firstBox.lower.x, secondBox.lower.x) + min(firstBox.upper.x, secondBox.upper.x)),
            y: 0.5 * (max(firstBox.lower.y, secondBox.lower.y) + min(firstBox.upper.y, secondBox.upper.y))
        )
        let firstEdges = domainEdges(first, positions: positions)
        let secondEdges = domainEdges(second, positions: positions)
        var twiceArea = 0.0
        accumulate(
            edges: firstEdges, others: secondEdges, otherRings: second, countsSharedBoundary: true,
            positions: positions, origin: origin, twiceArea: &twiceArea, gradient: &gradient
        )
        accumulate(
            edges: secondEdges, others: firstEdges, otherRings: first, countsSharedBoundary: false,
            positions: positions, origin: origin, twiceArea: &twiceArea, gradient: &gradient
        )
        return PolygonOverlap(area: 0.5 * twiceArea, gradient: gradient)
    }

    private static func accumulate(
        edges: [DomainEdge], others: [DomainEdge], otherRings: [Ring], countsSharedBoundary: Bool,
        positions: [Vec2], origin: Vec2, twiceArea: inout Double, gradient: inout [Vec2]
    ) {
        for e in edges {
            let a = positions[e.a]
            let b = positions[e.b]
            let d = b - a
            let lengthSquared = d.lengthSquared
            if lengthSquared == 0.0 { continue }
            let length = sqrt(lengthSquared)
            var splits = [0.0, 1.0]
            var collinear: [DomainEdge] = []
            for f in others {
                let c = positions[f.a]
                let g = positions[f.b] - c
                let otherLength = g.length
                if otherLength == 0.0 { continue }
                let tolerance = collinearTolerance * max(length, otherLength)
                let fEnd = positions[f.b]
                if max(a.x, b.x) < min(c.x, fEnd.x) - tolerance || max(c.x, fEnd.x) < min(a.x, b.x) - tolerance
                    || max(a.y, b.y) < min(c.y, fEnd.y) - tolerance || max(c.y, fEnd.y) < min(a.y, b.y) - tolerance { continue }
                let lineDistances = [
                    abs(Vec2.cross(d, c - a)) / length, abs(Vec2.cross(d, fEnd - a)) / length,
                    abs(Vec2.cross(g, a - c)) / otherLength, abs(Vec2.cross(g, b - c)) / otherLength,
                ]
                if lineDistances.allSatisfy({ $0 <= tolerance }) {
                    collinear.append(f)
                    for p in [c, fEnd] {
                        let t = Vec2.dot(p - a, d) / lengthSquared
                        if t > 0.0 && t < 1.0 { splits.append(t) }
                    }
                    continue
                }
                let denominator = Vec2.cross(d, g)
                if denominator == 0.0 { continue }
                let t = Vec2.cross(c - a, g) / denominator
                let u = Vec2.cross(c - a, d) / denominator
                if t >= -splitTolerance && t <= 1.0 + splitTolerance && u >= -splitTolerance && u <= 1.0 + splitTolerance {
                    splits.append(min(max(t, 0.0), 1.0))
                }
            }
            splits.sort()
            let outward = Vec2(x: d.y, y: -d.x) * e.orientation
            for k in 0..<(splits.count - 1) {
                let t0 = splits[k]
                let t1 = splits[k + 1]
                if !(t1 > t0) { continue }
                let middle = a * (1.0 - 0.5 * (t0 + t1)) + b * (0.5 * (t0 + t1))
                var shared: Bool?
                for f in collinear {
                    let c = positions[f.a]
                    let g = positions[f.b] - c
                    let u = Vec2.dot(middle - c, g) / g.lengthSquared
                    if u >= -splitTolerance && u <= 1.0 + splitTolerance {
                        shared = Vec2.dot(d * e.orientation, g * f.orientation) > 0.0
                        break
                    }
                }
                let included = shared.map { $0 && countsSharedBoundary } ?? contains(middle, rings: otherRings, positions: positions)
                if !included { continue }
                let p0 = a * (1.0 - t0) + b * t0 - origin
                let p1 = a * (1.0 - t1) + b * t1 - origin
                twiceArea += e.orientation * Vec2.cross(p0, p1)
                let hatB = 0.5 * (t1 * t1 - t0 * t0)
                let hatA = (t1 - t0) - hatB
                gradient[e.a] += outward * hatA
                gradient[e.b] += outward * hatB
            }
        }
    }
}

/// E_sep = P_sep * Hub(A_ov; A_c) with Hub the Huber function of slope 1/A_c capped at 1 (design C.2).
struct SeparationPotential {
    static let defaultForce = 0.1 // N, F_sep
    static let defaultSaturationArea = 1e-4 // m^2, A_c

    let pressure: Double
    let saturationArea: Double

    /// P_sep = F_sep / l_ref, l_ref = 2 sqrt(A_normal/pi) of the smaller body (a window pair passes only the ball).
    static func pressure(force: Double = defaultForce, normalAreas: [Double]) -> Double {
        force / (2.0 * sqrt(normalAreas.min()! / Double.pi))
    }

    func energy(area: Double) -> Double {
        pressure * Huber.value(area, stiffness: 1.0 / saturationArea, cap: 1.0)
    }

    /// Quadratic segment: one row, secondDerivative P_sep/A_c on grad A (the A_ov Hessian itself is dropped).
    /// Linear segment: gradient P_sep*grad A in baseGradient, no row.
    func evaluate(overlap: PolygonOverlap, dofByParticle: [Int]) -> P3Contribution {
        if overlap.area <= 0.0 { return .zero }
        var jacobian: [GlobalEnergyJacobianEntry] = []
        for (particle, value) in overlap.gradient.enumerated() {
            let base = dofByParticle[particle]
            if base < 0 { continue }
            if value.x != 0.0 { jacobian.append(GlobalEnergyJacobianEntry(dof: base, value: value.x)) }
            if value.y != 0.0 { jacobian.append(GlobalEnergyJacobianEntry(dof: base + 1, value: value.y)) }
        }
        let quadratic = overlap.area <= saturationArea
        return P3Contribution.single(
            energy: energy(area: overlap.area),
            slope: pressure * Huber.slope(overlap.area, stiffness: 1.0 / saturationArea, cap: 1.0),
            curvature: quadratic ? pressure / saturationArea : 0.0,
            jacobian: jacobian
        )
    }
}
