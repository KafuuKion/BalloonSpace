import Foundation

// P3-M contact-side math gates (design A.2 / A.4 F1 and F4 plus function-level F2f, F3f; B.2 / B.4 G1 plus
// function-level G5f; C.2 overlap area, Jacobian and E_sep as O1-O5). Build from
// behavior-prototype:
// swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate Kernel.swift P3ContactMath.swift \
//   P3ContactMathTests.swift -o p3-contact-math-tests

private enum TestFailure: Error, CustomStringConvertible {
    case assertion(String)

    var description: String {
        switch self {
        case .assertion(let message): return message
        }
    }
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw TestFailure.assertion(message) }
}

private func say(_ text: String) { print("  " + text) }

// MARK: - Shared helpers

private struct SplitMix {
    var state: UInt64

    mutating func unit() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return 2.0 * Double(z >> 11) / Double(1 << 53) - 1.0
    }
}

private func norm(_ values: [Double]) -> Double { sqrt(values.reduce(0.0) { $0 + $1 * $1 }) }

private func difference(_ a: [Double], _ b: [Double]) -> [Double] { zip(a, b).map { $0 - $1 } }

private func identityDOFs(_ count: Int) -> [Int] { (0..<count).map { 2 * $0 } }

private func moved(_ positions: [Vec2], particle: Int, axis: Int, by step: Double) -> [Vec2] {
    var result = positions
    if axis == 0 { result[particle].x += step } else { result[particle].y += step }
    return result
}

private func coordinate(_ p: Vec2, _ axis: Int) -> Double { axis == 0 ? p.x : p.y }

/// Central differences of a scalar over every free coordinate, dividing by the step actually represented.
private func finiteDifferenceGradient(
    positions: [Vec2], dofByParticle: [Int], dofCount: Int, step: Double, _ f: ([Vec2]) -> Double
) -> [Double] {
    var result = Array(repeating: 0.0, count: dofCount)
    for (particle, base) in dofByParticle.enumerated() where base >= 0 {
        for axis in 0..<2 {
            let plus = moved(positions, particle: particle, axis: axis, by: step)
            let minus = moved(positions, particle: particle, axis: axis, by: -step)
            let actual = coordinate(plus[particle], axis) - coordinate(minus[particle], axis)
            result[base + axis] = (f(plus) - f(minus)) / actual
        }
    }
    return result
}

private func finiteDifferenceHessian(
    positions: [Vec2], dofByParticle: [Int], dofCount: Int, step: Double, _ g: ([Vec2]) -> [Double]
) -> [[Double]] {
    var result = Array(repeating: Array(repeating: 0.0, count: dofCount), count: dofCount)
    for (particle, base) in dofByParticle.enumerated() where base >= 0 {
        for axis in 0..<2 {
            let plus = moved(positions, particle: particle, axis: axis, by: step)
            let minus = moved(positions, particle: particle, axis: axis, by: -step)
            let actual = coordinate(plus[particle], axis) - coordinate(minus[particle], axis)
            let column = difference(g(plus), g(minus)).map { $0 / actual }
            for row in 0..<dofCount { result[row][base + axis] = column[row] }
        }
    }
    return result
}

private func denseHessian(_ contribution: P3Contribution, dofCount: Int) -> [[Double]] {
    var matrix = Array(repeating: Array(repeating: 0.0, count: dofCount), count: dofCount)
    for row in contribution.rows {
        for a in row.jacobian {
            for b in row.jacobian { matrix[a.dof][b.dof] += row.secondDerivative * a.value * b.value }
        }
    }
    return matrix
}

private func maxAbs(_ matrix: [[Double]]) -> Double { matrix.flatMap { $0 }.reduce(0.0) { max($0, abs($1)) } }

private func maxAbsDifference(_ a: [[Double]], _ b: [[Double]]) -> Double {
    zip(a, b).reduce(0.0) { current, pair in max(current, zip(pair.0, pair.1).reduce(0.0) { max($0, abs($1.0 - $1.1)) }) }
}

/// Cyclic Jacobi eigenvalues of a symmetric matrix restricted to its nonzero rows (the support of the rows).
private func symmetricEigenvalues(_ source: [[Double]]) -> [Double] {
    let support = source.indices.filter { i in source[i].contains { $0 != 0.0 } }
    if support.isEmpty { return [0.0] }
    var a = support.map { i in support.map { j in source[i][j] } }
    let n = a.count
    for _ in 0..<60 {
        var off = 0.0
        for p in 0..<n { for q in (p + 1)..<n { off += a[p][q] * a[p][q] } }
        if off <= 1e-30 * max(1e-300, a.flatMap { $0 }.reduce(0.0) { $0 + $1 * $1 }) { break }
        for p in 0..<n {
            for q in (p + 1)..<n where a[p][q] != 0.0 {
                let theta = 0.5 * (a[q][q] - a[p][p]) / a[p][q]
                let t = (theta >= 0.0 ? 1.0 : -1.0) / (abs(theta) + sqrt(theta * theta + 1.0))
                let c = 1.0 / sqrt(t * t + 1.0)
                let s = t * c
                for k in 0..<n {
                    let kp = a[k][p]
                    let kq = a[k][q]
                    a[k][p] = c * kp - s * kq
                    a[k][q] = s * kp + c * kq
                }
                for k in 0..<n {
                    let pk = a[p][k]
                    let qk = a[q][k]
                    a[p][k] = c * pk - s * qk
                    a[q][k] = s * pk + c * qk
                }
            }
        }
    }
    return (0..<n).map { a[$0][$0] }.sorted()
}

/// PSD and rank check: min eigenvalue >= -1e-10 max|eig|; when rankOne, the second largest <= 1e-10 max|eig|.
private func checkPSD(_ matrix: [[Double]], rankOne: Bool, label: String) throws -> (min: Double, max: Double) {
    let values = symmetricEigenvalues(matrix)
    let largest = values.reduce(0.0) { max($0, abs($1)) }
    let minimum = values.first ?? 0.0
    try expect(minimum >= -1e-10 * largest, "\(label): min eigenvalue \(minimum) vs max \(largest)")
    if rankOne && values.count >= 2 {
        let second = values[values.count - 2]
        try expect(abs(second) <= 1e-10 * largest, "\(label): second eigenvalue \(second) vs max \(largest) (rank > 1)")
    }
    return (minimum, largest)
}

// MARK: - Friction fixtures (F1-F3)

private let substepH = PrototypeDefaults.timeStep / Double(PrototypeDefaults.substeps)
private let barrierH = SelfContactBarrier.activationDistance

private struct FrictionFixture {
    let name: String
    let startPositions: [Vec2]
    let dofByParticle: [Int]
    let frame: FrictionFrame
    let mu: Double
    let groundY: Double?
    /// Particles moved with the prescribed geometry (window node); their segment-end positions carry W1 - W0.
    let prescribed: [Int]
    /// Independent lambda readings for the log (central-difference net barrier force, closest-edge-only value).
    let lambdaNote: String

    var dofCount: Int { dofByParticle.reduce(0) { max($0, $1 + 2) } }
    var allFree: Bool { frame.particles.allSatisfy { dofByParticle[$0] >= 0 } }

    func row() -> FrictionRow { FrictionRow(frame: frame, mu: mu, h: substepH) }

    /// Segment-end positions with a random free displacement of size ~eps, a prescribed window displacement, and a
    /// tangential correction on the free frame particle with the largest coefficient so that s equals `slip`.
    func positions(slip: Double, seed: UInt64) -> [Vec2] {
        let row = self.row()
        var random = SplitMix(state: seed)
        var x = startPositions
        for particle in x.indices where dofByParticle[particle] >= 0 || prescribed.contains(particle) {
            x[particle] += Vec2(x: random.unit(), y: random.unit()) * (0.5 * row.epsilon)
        }
        for particle in prescribed { x[particle] += Vec2(x: 0.7, y: -0.2) * row.epsilon }
        let free = frame.particles.indices.filter { dofByParticle[frame.particles[$0]] >= 0 }
        let pick = free.max { abs(frame.coefficients[$0]) < abs(frame.coefficients[$1]) }!
        let current = row.slip(positions: x)
        x[frame.particles[pick]] += frame.tangent * ((slip - current) / frame.coefficients[pick])
        return x
    }
}

/// Independent frame direction check: t is a unit vector orthogonal to n, moving the source along n leaves s
/// unchanged and moving it along perp(n) changes s by the same amount (up to the orientation sign).
private func checkFrameDirections(_ name: String, frame: FrictionFrame, mu: Double) throws {
    let row = FrictionRow(frame: frame, mu: mu, h: substepH)
    let delta = row.epsilon
    var positions = Array(repeating: Vec2.zero, count: (frame.particles.max() ?? 0) + 1)
    for (k, particle) in frame.particles.enumerated() { positions[particle] = frame.startPositions[k] }
    let q = frame.particles[0]
    var alongNormal = positions
    alongNormal[q] += frame.normal * delta
    var alongPerpendicular = positions
    alongPerpendicular[q] += frame.normal.perpendicularCCW * delta
    let normalSlip = row.slip(positions: alongNormal)
    let perpendicularSlip = row.slip(positions: alongPerpendicular)
    try expect(abs(frame.normal.length - 1.0) <= 1e-12 && abs(frame.tangent.length - 1.0) <= 1e-12
               && abs(Vec2.dot(frame.tangent, frame.normal)) <= 1e-12
               && abs(normalSlip) <= 1e-9 * delta && abs(abs(perpendicularSlip) - delta) <= 1e-9 * delta,
               "\(name): frame directions |n|=\(frame.normal.length) |t|=\(frame.tangent.length) t.n=\(Vec2.dot(frame.tangent, frame.normal)) ds(n)/eps=\(normalSlip / delta) ds(perp n)/eps=\(perpendicularSlip / delta)")
}

/// |d(kappa*Psi_target)/dx_q| by central differences of the target energy alone: the net source force including the
/// PP correction, not split by group (design A.2).
private func netBarrierForce(positions: [Vec2], source q: Int, kappa: Double, target: BoundaryIntegratedContact.TargetGraph) -> Double {
    var dof = Array(repeating: -1, count: positions.count)
    dof[q] = 0
    let g = finiteDifferenceGradient(positions: positions, dofByParticle: dof, dofCount: 2, step: 1e-10) {
        BoundaryIntegratedContact.evaluate(positions: $0, sources: [q], kappas: [kappa], target: target, dofByParticle: dof, dofCount: 2).energy
    }
    return sqrt(g[0] * g[0] + g[1] * g[1])
}

/// Regular pentagon target ring (particles 0-4) with a source particle 5 placed 0.5*h_hat off edge 1-2 at alpha.
private func pentagonWithSource(alpha: Double) -> (positions: [Vec2], ring: Ring, foot: Vec2, outward: Vec2) {
    var positions = (0..<5).map { k -> Vec2 in
        let angle = 0.3 + 2.0 * Double.pi * Double(k) / 5.0
        return Vec2(x: 0.11 + 0.03 * cos(angle), y: 0.07 + 0.03 * sin(angle))
    }
    let a = positions[1]
    let b = positions[2]
    let foot = a + (b - a) * alpha
    let edge = b - a
    let outward = Vec2(x: edge.y, y: -edge.x) / edge.length
    positions.append(foot + outward * (0.5 * barrierH))
    return (positions, Ring(indices: [0, 1, 2, 3, 4], role: .outer), foot, outward)
}

private func frictionFixtures() throws -> [FrictionFixture] {
    let mu = FrictionCoefficient.mu(slider: 80)
    let muWindow = FrictionCoefficient.mu(slider: 60)
    var fixtures: [FrictionFixture] = []

    // PE: ball-ball, source 5 against the interior of target edge 1-2.
    let pe = pentagonWithSource(alpha: 0.37)
    let peTarget = BoundaryIntegratedContact.TargetGraph(rings: [pe.ring], particleCount: pe.positions.count)
    guard let peFrame = FrictionFrame.pointTarget(positions: pe.positions, source: 5, kappa: 2500.0, target: peTarget) else {
        throw TestFailure.assertion("PE frame missing")
    }
    try expect((peFrame.normal - pe.outward).length <= 1e-9, "PE normal \(peFrame.normal) vs outward \(pe.outward)")
    try expect(peFrame.particles == [5, 1, 2] && abs(peFrame.coefficients[1] + 0.63) <= 1e-9 && abs(peFrame.coefficients[2] + 0.37) <= 1e-9,
               "PE beta \(peFrame.particles) \(peFrame.coefficients)")
    try checkFrameDirections("PE", frame: peFrame, mu: mu)
    // Only edge 1-2 is within h_hat, so lambda is also the single-edge barrier force -kappa*b'(0.5*h_hat).
    let peNet = netBarrierForce(positions: pe.positions, source: 5, kappa: 2500.0, target: peTarget)
    let peSingle = -SelfContactBarrier.evaluate(distance: 0.5 * barrierH, stiffnessKappa: 2500.0).firstDerivative
    try expect(abs(peFrame.normalForce - peNet) <= 1e-6 * peNet && abs(peFrame.normalForce - peSingle) <= 1e-9 * peSingle,
               "PE lambda \(peFrame.normalForce) vs net FD \(peNet), -kappa*b'(0.5h) \(peSingle)")
    fixtures.append(FrictionFixture(name: "PE", startPositions: pe.positions, dofByParticle: identityDOFs(6), frame: peFrame, mu: mu, groundY: nil, prescribed: [],
                                    lambdaNote: "net FD \(peNet) -kappa*b'(0.5h) \(peSingle)"))

    // Concave PE+PP: the reflex vertex 3 of a notched target; the source sits on the 150-degree exterior bisector
    // 0.8*h_hat from the vertex, so both PE edges and the PP correction at vertex 3 are active.
    let depth = 0.03 * tan(15.0 * Double.pi / 180.0)
    var notch = [
        Vec2(x: 0.07, y: 0.08), Vec2(x: 0.13, y: 0.08), Vec2(x: 0.13, y: 0.12),
        Vec2(x: 0.10, y: 0.12 - depth), Vec2(x: 0.07, y: 0.12),
    ]
    notch.append(notch[3] + Vec2(x: 0.0, y: 0.8 * barrierH))
    let notchTarget = BoundaryIntegratedContact.TargetGraph(rings: [Ring(indices: [0, 1, 2, 3, 4], role: .outer)], particleCount: notch.count)
    guard let notchFrame = FrictionFrame.pointTarget(positions: notch, source: 5, kappa: 2500.0, target: notchTarget) else {
        throw TestFailure.assertion("concave frame missing")
    }
    try expect(abs(notchFrame.normal.x) <= 1e-9 && notchFrame.normal.y > 0.0, "concave normal \(notchFrame.normal)")
    try checkFrameDirections("concave PE+PP", frame: notchFrame, mu: mu)
    // Two PE edges plus the PP correction: lambda is the net force, which differs from the closest edge alone.
    let notchNet = netBarrierForce(positions: notch, source: 5, kappa: 2500.0, target: notchTarget)
    guard let closestEdge = SelfContactBarrier.pointEdgeDistance(vertex: notch[5], edge0: notch[2], edge1: notch[3]) else {
        throw TestFailure.assertion("concave closest edge distance missing")
    }
    let notchClosest = -SelfContactBarrier.evaluate(distance: closestEdge.distance, stiffnessKappa: 2500.0).firstDerivative
    try expect(abs(notchFrame.normalForce - notchNet) <= 1e-6 * notchNet && abs(notchNet - notchClosest) >= 0.05 * notchNet,
               "concave lambda \(notchFrame.normalForce) vs net FD \(notchNet) (closest edge alone \(notchClosest))")
    fixtures.append(FrictionFixture(name: "concave PE+PP", startPositions: notch, dofByParticle: identityDOFs(6), frame: notchFrame, mu: mu, groundY: nil, prescribed: [],
                                    lambdaNote: "net FD \(notchNet) closest edge alone \(notchClosest)"))

    // Window node source: particle 5 is a prescribed window node against the free ball edge 1-2.
    let window = pentagonWithSource(alpha: 0.58)
    var windowDOFs = identityDOFs(6)
    windowDOFs[5] = -1
    let windowTarget = BoundaryIntegratedContact.TargetGraph(rings: [window.ring], particleCount: window.positions.count)
    guard let windowFrame = FrictionFrame.pointTarget(positions: window.positions, source: 5, kappa: 900.0, target: windowTarget) else {
        throw TestFailure.assertion("window frame missing")
    }
    try checkFrameDirections("window node", frame: windowFrame, mu: muWindow)
    let windowNet = netBarrierForce(positions: window.positions, source: 5, kappa: 900.0, target: windowTarget)
    try expect(abs(windowFrame.normalForce - windowNet) <= 1e-6 * windowNet, "window lambda \(windowFrame.normalForce) vs net FD \(windowNet)")
    fixtures.append(FrictionFixture(name: "window node", startPositions: window.positions, dofByParticle: windowDOFs, frame: windowFrame, mu: muWindow, groundY: nil, prescribed: [5],
                                    lambdaNote: "net FD \(windowNet)"))

    // Ground: one boundary point 0.5*h_hat above the static half-plane.
    let groundY = 0.013
    let groundPositions = [Vec2(x: 0.2, y: groundY + 0.5 * barrierH)]
    let kappa = 700.0
    guard let groundFrame = FrictionFrame.ground(positions: groundPositions, source: 0, kappa: kappa, ground: Ground(y: groundY)) else {
        throw TestFailure.assertion("ground frame missing")
    }
    let expectedLambda = -SelfContactBarrier.evaluate(distance: 0.5 * barrierH, stiffnessKappa: kappa).firstDerivative
    try expect(abs(groundFrame.normalForce - expectedLambda) <= 1e-9 * expectedLambda, "ground lambda \(groundFrame.normalForce) vs \(expectedLambda)")
    try checkFrameDirections("ground", frame: groundFrame, mu: muWindow)
    fixtures.append(FrictionFixture(name: "ground", startPositions: groundPositions, dofByParticle: [0], frame: groundFrame, mu: muWindow, groundY: groundY, prescribed: [],
                                    lambdaNote: "-kappa*b'(0.5h) \(expectedLambda)"))
    return fixtures
}

private func testF0ScalarPieces() throws {
    let mapping = [(80.0, 1.0), (60.0, 0.375), (100.0, 24.75), (0.0, 0.0)]
    for (slider, expected) in mapping {
        let mu = FrictionCoefficient.mu(slider: slider)
        try expect(abs(mu - expected) <= 1e-12 * max(1.0, expected), "mu(\(slider))=\(mu), expected \(expected)")
    }
    let epsilon = FrictionCoefficient.defaultCreepSpeed * substepH
    var worst0 = 0.0
    var worst1 = 0.0
    for fraction in [0.1, 0.3, 0.7, 0.999, 1.5, 3.0] {
        let y = fraction * epsilon
        let step = 1e-5 * epsilon
        let d0 = (SmoothCoulomb.f0(y + step, epsilon: epsilon) - SmoothCoulomb.f0(y - step, epsilon: epsilon)) / (2.0 * step)
        let d1 = (SmoothCoulomb.f1(y + step, epsilon: epsilon) - SmoothCoulomb.f1(y - step, epsilon: epsilon)) / (2.0 * step)
        worst0 = max(worst0, abs(d0 - SmoothCoulomb.f1(y, epsilon: epsilon)))
        worst1 = max(worst1, abs(d1 - SmoothCoulomb.f1Prime(y, epsilon: epsilon)) * epsilon / 2.0)
        try expect(SmoothCoulomb.f1Prime(y, epsilon: epsilon) >= 0.0, "f1' < 0 at y/eps=\(fraction)")
    }
    let below = epsilon * (1.0 - 1e-12)
    let above = epsilon * (1.0 + 1e-12)
    let jump0 = abs(SmoothCoulomb.f0(above, epsilon: epsilon) - SmoothCoulomb.f0(below, epsilon: epsilon)) / epsilon
    let jump1 = abs(SmoothCoulomb.f1(above, epsilon: epsilon) - SmoothCoulomb.f1(below, epsilon: epsilon))
    say("eps=\(epsilon) f0'-f1 max=\(worst0) (f1'-FD)*eps/2 max=\(worst1) jump f0/eps=\(jump0) jump f1=\(jump1) f1(0)=\(SmoothCoulomb.f1(0.0, epsilon: epsilon))")
    try expect(worst0 <= 1e-8 && worst1 <= 1e-6, "scalar derivative mismatch")
    try expect(jump0 <= 1e-9 && jump1 <= 1e-9 && SmoothCoulomb.f1(0.0, epsilon: epsilon) == 0.0, "scalar continuity")
}

private func testF1FrictionDerivatives() throws {
    for fixture in try frictionFixtures() {
        let row = fixture.row()
        let epsilon = row.epsilon
        let dofCount = fixture.dofCount
        let scale = fixture.mu * fixture.frame.normalForce
        var worstGradient = 0.0
        var worstHessian = 0.0
        var eigen: (min: Double, max: Double) = (0.0, 0.0)
        for (index, fraction) in [0.3, 1.0, 3.0].enumerated() {
            let slip = (index % 2 == 0 ? 1.0 : -1.0) * fraction * epsilon
            let x = fixture.positions(slip: slip, seed: 17 + UInt64(index))
            let label = "\(fixture.name) s/eps=\(slip / epsilon)"
            let achieved = row.slip(positions: x)
            try expect(abs(achieved - slip) <= 1e-6 * epsilon, "\(label): slip \(achieved)")
            let contribution = row.evaluate(positions: x, dofByParticle: fixture.dofByParticle)
            let gradient = contribution.denseGradient(dofCount: dofCount)
            let numeric = finiteDifferenceGradient(positions: x, dofByParticle: fixture.dofByParticle, dofCount: dofCount, step: 1e-4 * epsilon) {
                row.evaluate(positions: $0, dofByParticle: fixture.dofByParticle).energy
            }
            let gradientError = norm(difference(numeric, gradient)) / norm(gradient)
            worstGradient = max(worstGradient, gradientError)
            try expect(gradientError <= 1e-5, "\(label): gradient FD relative error \(gradientError)")
            let hessian = denseHessian(contribution, dofCount: dofCount)
            if fraction != 1.0 {
                let numericHessian = finiteDifferenceHessian(positions: x, dofByParticle: fixture.dofByParticle, dofCount: dofCount, step: 1e-4 * epsilon) {
                    row.evaluate(positions: $0, dofByParticle: fixture.dofByParticle).denseGradient(dofCount: dofCount)
                }
                let hessianScale = scale * 2.0 / epsilon
                let hessianError = maxAbsDifference(numericHessian, hessian) / hessianScale
                worstHessian = max(worstHessian, hessianError)
                try expect(hessianError <= 1e-5, "\(label): Hessian FD error \(hessianError) of mu*lambda*2/eps")
            }
            let spectrum = try checkPSD(hessian, rankOne: true, label: label)
            if spectrum.max > eigen.max { eigen = spectrum }
            if fraction == 0.3 { try expect(contribution.rows.count == 1, "\(label): stick region must give one Schur row") }
            if fraction == 3.0 { try expect(contribution.rows.isEmpty && !contribution.baseGradient.isEmpty, "\(label): sliding must give no row") }
            if fixture.allFree && fixture.frame.particles.count > 1 {
                var total = Vec2.zero
                for particle in fixture.frame.particles {
                    let base = fixture.dofByParticle[particle]
                    total += Vec2(x: gradient[base], y: gradient[base + 1])
                }
                try expect(total.length <= 1e-12 * norm(gradient), "\(label): source and target forces do not cancel (\(total.length))")
            }
        }
        let below = row.evaluate(positions: fixture.positions(slip: epsilon * (1.0 - 1e-6), seed: 5), dofByParticle: fixture.dofByParticle).denseGradient(dofCount: dofCount)
        let above = row.evaluate(positions: fixture.positions(slip: epsilon * (1.0 + 1e-6), seed: 5), dofByParticle: fixture.dofByParticle).denseGradient(dofCount: dofCount)
        let jump = norm(difference(above, below)) / norm(above)
        say("\(fixture.name): lambda=\(fixture.frame.normalForce) (\(fixture.lambdaNote)) t=\(fixture.frame.tangent) particles=\(fixture.frame.particles) coefficients=\(fixture.frame.coefficients) gradFD=\(worstGradient) hessFD=\(worstHessian) eig=[\(eigen.min), \(eigen.max)] jump(eps)=\(jump)")
        try expect(jump <= 1e-9, "\(fixture.name): gradient jump across eps \(jump)")
    }
}

private func testF2Galilean() throws {
    for fixture in try frictionFixtures() {
        let row = fixture.row()
        let epsilon = row.epsilon
        let x = fixture.positions(slip: 0.3 * epsilon, seed: 23)
        let reference = row.evaluate(positions: x, dofByParticle: fixture.dofByParticle)
        let referenceGradient = reference.denseGradient(dofCount: fixture.dofCount)
        // (a) Frame translation of x0, x and the ground: rebuild the frame at the translated start.
        let shift = Vec2(x: 0.37, y: -0.21)
        let shiftedStart = fixture.startPositions.map { $0 + shift }
        let shiftedFrame: FrictionFrame?
        if let groundY = fixture.groundY {
            shiftedFrame = FrictionFrame.ground(positions: shiftedStart, source: 0, kappa: 700.0, ground: Ground(y: groundY + shift.y))
        } else {
            let target = BoundaryIntegratedContact.TargetGraph(rings: [Ring(indices: [0, 1, 2, 3, 4], role: .outer)], particleCount: shiftedStart.count)
            shiftedFrame = FrictionFrame.pointTarget(positions: shiftedStart, source: fixture.frame.particles[0], kappa: fixture.name == "window node" ? 900.0 : 2500.0, target: target)
        }
        guard let shiftedFrame else { throw TestFailure.assertion("\(fixture.name): translated frame missing") }
        let shiftedRow = FrictionRow(frame: shiftedFrame, mu: fixture.mu, h: substepH)
        let shiftedX = x.map { $0 + shift }
        let shifted = shiftedRow.evaluate(positions: shiftedX, dofByParticle: fixture.dofByParticle)
        let slipChange = abs(shiftedRow.slip(positions: shiftedX) - row.slip(positions: x)) / epsilon
        let energyChange = abs(shifted.energy - reference.energy) / (fixture.mu * fixture.frame.normalForce * epsilon)
        let gradientChange = norm(difference(shifted.denseGradient(dofCount: fixture.dofCount), referenceGradient)) / norm(referenceGradient)
        try expect(slipChange <= 1e-8 && energyChange <= 1e-8 && gradientChange <= 1e-7,
                   "\(fixture.name): translation changed s/eps by \(slipChange), D by \(energyChange), gradient by \(gradientChange)")
        // (b) Uniform motion of everything in the frame, including the prescribed window node: s = 0, D = mu*lambda*eps/3.
        var uniform = "n/a (static half-plane)"
        if fixture.groundY == nil {
            let velocity = Vec2(x: 1e-3, y: 4e-4)
            let together = fixture.startPositions.map { $0 + velocity }
            let slip = row.slip(positions: together)
            let contribution = row.evaluate(positions: together, dofByParticle: fixture.dofByParticle)
            let baseline = fixture.mu * fixture.frame.normalForce * epsilon / 3.0
            let force = norm(contribution.denseGradient(dofCount: fixture.dofCount)) / (fixture.mu * fixture.frame.normalForce)
            uniform = "s/eps=\(slip / epsilon) D-baseline=\(contribution.energy - baseline) |grad|/(mu*lambda)=\(force)"
            try expect(abs(slip) <= 1e-8 * epsilon && abs(contribution.energy - baseline) <= 1e-8 * baseline && force <= 1e-7,
                       "\(fixture.name): uniform motion is not friction free: \(uniform)")
        }
        say("\(fixture.name): translation ds/eps=\(slipChange) dD=\(energyChange) dgrad=\(gradientChange); uniform \(uniform)")
    }
}

// MARK: - F4 single-particle implicit step

private struct CreepRun {
    let velocity: Double
    let acceleration: Double
    let frozenLambda: Double
    let minDissipation: Double
    let maxIterations: Int
}

/// One particle of inertial mass m and weight m*r pressed on the ground by the barrier; each step freezes lambda from
/// the barrier gradient at x0 and minimizes inertia + barrier + friction - F_t*(x - x0).
private func creepRun(ratio: Double, steps: Int = 60) throws -> CreepRun {
    let m = 1e-3
    let weightRatio = 0.117
    let g = 9.81
    let h = substepH
    let mu = FrictionCoefficient.mu(slider: 60)
    let gap0 = 0.5 * barrierH
    let kappa = m * weightRatio * g / -SelfContactBarrier.evaluate(distance: gap0, stiffnessKappa: 1.0).firstDerivative
    let ground = Ground(y: 0.0)
    let lambda = m * weightRatio * g
    let tangentialForce = ratio * mu * lambda
    var x = Vec2(x: 0.2, y: gap0)
    var v = Vec2.zero
    var previous = Vec2.zero
    var minDissipation = Double.infinity
    var maxIterations = 0
    var frozenLambda = 0.0
    for _ in 0..<steps {
        let x0 = x
        let y = x0 + v * h + Vec2(x: 0.0, y: -weightRatio * g * h * h)
        guard let frame = FrictionFrame.ground(positions: [x0], source: 0, kappa: kappa, ground: ground) else {
            throw TestFailure.assertion("particle left the ground barrier")
        }
        frozenLambda = frame.normalForce
        let row = FrictionRow(frame: frame, mu: mu, h: h)
        let epsilon = row.epsilon
        func phi(_ p: Vec2) -> Double {
            if p.y <= 0.0 { return .infinity }
            let relative = p - y
            return m * relative.lengthSquared / (2.0 * h * h) + SelfContactBarrier.evaluate(distance: p.y, stiffnessKappa: kappa).energy
                + row.evaluate(positions: [p], dofByParticle: [0]).energy - tangentialForce * (p.x - x0.x)
        }
        var iterations = 0
        while iterations < 100 {
            iterations += 1
            let friction = row.evaluate(positions: [x], dofByParticle: [0])
            let frictionGradient = friction.denseGradient(dofCount: 2)
            let frictionHessian = denseHessian(friction, dofCount: 2)
            let barrier = SelfContactBarrier.evaluate(distance: x.y, stiffnessKappa: kappa)
            let gradient = Vec2(
                x: m * (x.x - y.x) / (h * h) + frictionGradient[0] - tangentialForce,
                y: m * (x.y - y.y) / (h * h) + barrier.firstDerivative + frictionGradient[1]
            )
            let step = Vec2(
                x: -gradient.x / (m / (h * h) + frictionHessian[0][0]),
                y: -gradient.y / (m / (h * h) + barrier.secondDerivative + frictionHessian[1][1])
            )
            var alpha = 1.0
            let current = phi(x)
            while alpha > 1e-12 && !(phi(x + step * alpha) <= current) { alpha *= 0.5 }
            x += step * alpha
            if alpha <= 1e-12 || (abs(step.x * alpha) <= 1e-9 * epsilon && abs(step.y * alpha) <= 1e-9 * barrierH) { break }
        }
        maxIterations = max(maxIterations, iterations)
        previous = v
        v = (x - x0) / h
        minDissipation = min(minDissipation, row.dissipation(positions: [x]))
    }
    return CreepRun(velocity: v.x, acceleration: (v.x - previous.x) / h, frozenLambda: frozenLambda, minDissipation: minDissipation, maxIterations: maxIterations)
}

private func testF3DissipationSign() throws {
    var worst = Double.infinity
    var worstLedger = 0.0
    for fixture in try frictionFixtures() {
        let row = fixture.row()
        let scale = fixture.mu * fixture.frame.normalForce
        // A resting contact (s = 0) books no dissipation.
        let rest = row.dissipation(positions: fixture.startPositions)
        try expect(rest == 0.0, "\(fixture.name): frictionDissipation at s=0 is \(rest) J")
        for (index, fraction) in [0.3, 1.0, 3.0].enumerated() {
            let x = fixture.positions(slip: (index % 2 == 0 ? -1.0 : 1.0) * fraction * row.epsilon, seed: 41 + UInt64(index))
            let dissipation = row.dissipation(positions: x)
            worst = min(worst, dissipation)
            // Ledger value mu*lambda*f1(|s|)*|s| with f1 written out here: 2r - r^2 below eps, 1 above (r = |s|/eps).
            let y = abs(row.slip(positions: x))
            let r = y / row.epsilon
            let expected = scale * (r < 1.0 ? 2.0 * r - r * r : 1.0) * y
            worstLedger = max(worstLedger, abs(dissipation - expected) / (scale * row.epsilon))
        }
    }
    try expect(worstLedger <= 1e-12, "frictionDissipation differs from mu*lambda*f1(|s|)*|s| by \(worstLedger) of mu*lambda*eps")
    for ratio in [0.25, 0.5, 0.9, 1.5] {
        let run = try creepRun(ratio: ratio, steps: 20)
        worst = min(worst, run.minDissipation)
    }
    say("min frictionDissipation over F1 fixtures and F4 steps = \(worst) J; ledger vs mu*lambda*f1(|s|)|s| max \(worstLedger) of mu*lambda*eps, s=0 gives 0")
    try expect(worst >= -1e-15, "negative friction dissipation \(worst)")
}

private func testF4CreepAndSlide() throws {
    let m = 1e-3
    let mu = FrictionCoefficient.mu(slider: 60)
    let lambda = m * 0.117 * 9.81
    let creepSpeed = FrictionCoefficient.defaultCreepSpeed
    // Every ratio runs and prints before the gate decides, so a red control shows all the cases it turns red.
    var failures: [String] = []
    for ratio in [0.25, 0.5, 0.9, 1.5] {
        let run = try creepRun(ratio: ratio)
        let lambdaError = abs(run.frozenLambda - lambda) / lambda
        if lambdaError > 1e-9 { failures.append("ratio \(ratio): frozen lambda \(run.frozenLambda) vs m*r*g \(lambda)") }
        if ratio < 1.0 {
            let expected = creepSpeed * (1.0 - sqrt(1.0 - ratio))
            let error = abs(run.velocity - expected) / expected
            say("F_t/(mu*lambda)=\(ratio): creep \(run.velocity) m/s expected \(expected) relative error \(error) lambda error \(lambdaError) Newton max \(run.maxIterations)")
            if error > 0.02 { failures.append("ratio \(ratio): creep speed error \(error)") }
        } else {
            let expected = (ratio - 1.0) * mu * lambda / m
            let error = abs(run.acceleration - expected) / expected
            say("F_t/(mu*lambda)=\(ratio): acceleration \(run.acceleration) m/s^2 expected \(expected) relative error \(error) velocity \(run.velocity) Newton max \(run.maxIterations)")
            if error > 0.02 { failures.append("ratio \(ratio): sliding acceleration error \(error)") }
        }
    }
    try expect(failures.isEmpty, failures.joined(separator: "; "))
}

// MARK: - G1 Huber anchor

private struct AnchorFixture {
    let positions: [Vec2]
    let particles: [Int]
    let weights: [Double]
    let masses: [Double]
}

private func anchorFixture() -> AnchorFixture {
    var random = SplitMix(state: 91)
    let count = 64
    let positions = (0..<count).map { k -> Vec2 in
        let angle = 2.0 * Double.pi * Double(k) / Double(count)
        return Vec2(x: 0.3 + 0.15 * cos(angle) + 1e-3 * random.unit(), y: 0.2 + 0.13 * sin(angle) + 1e-3 * random.unit())
    }
    var area = 0.0
    for k in 0..<count { area += 0.5 * Vec2.cross(positions[k], positions[(k + 1) % count]) }
    let grabPoint = Vec2(x: 0.3 + 0.14 * cos(0.4), y: 0.2 + 0.12 * sin(0.4))
    let support = GrabWeights.gaussianArcLength(positions: positions, ring: Array(0..<count), point: grabPoint, sigma: GrabWeights.sigma(area: area))
    let masses = (0..<count).map { _ in (0.03 / Double(count)) * (1.0 + 0.5 * random.unit()) }
    return AnchorFixture(positions: positions, particles: support.particles, weights: support.weights, masses: masses)
}

/// Arc-length shape of the grab weights on a regular 64-gon of radius R: the grab point sits 0.1R radially outside
/// vertex 0, so the foot is vertex 0 and the arc to vertex k is min(k, n-k)*L (L the edge length) on both sides.
private func checkGrabWeightShape() throws -> String {
    let n = 64
    let radius = 0.15
    let ring = (0..<n).map { k -> Vec2 in
        let angle = 2.0 * Double.pi * Double(k) / Double(n)
        return Vec2(x: 0.4 + radius * cos(angle), y: 0.3 + radius * sin(angle))
    }
    let center = Vec2(x: 0.4, y: 0.3)
    let point = center + (ring[0] - center) * 1.1
    let sigma = GrabWeights.sigma(area: Double.pi * radius * radius)
    try expect(abs(sigma - 0.3 * radius) <= 1e-15, "sigma(pi R^2) = \(sigma), expected 0.3R")
    let shape = GrabWeights.gaussianArcLength(positions: ring, ring: Array(0..<n), point: point, sigma: sigma)
    guard let peakIndex = shape.particles.firstIndex(of: 0) else { throw TestFailure.assertion("grab weights: foot vertex 0 missing") }
    let peak = shape.weights[peakIndex]
    let edge = 2.0 * radius * sin(Double.pi / Double(n))
    var worst = 0.0
    for k in [1, 2, 3, 5, 8, 13] {
        let arc = Double(k) * edge
        let expected = exp(-0.5 * arc * arc / (sigma * sigma))
        for vertex in [k, n - k] {
            guard let index = shape.particles.firstIndex(of: vertex) else { throw TestFailure.assertion("grab weights: vertex \(vertex) (arc \(arc) m) dropped") }
            worst = max(worst, abs(shape.weights[index] / peak - expected) / expected)
        }
    }
    try expect(worst <= 1e-10, "grab weights differ from exp(-arc^2/(2 sigma^2)) relative to the foot by \(worst)")
    return "regular 64-gon: support=\(shape.particles.count) w_k/w_0 vs exp(-arc^2/2sigma^2) at k=+-1..13 max relative error \(worst)"
}

private func testG1HuberAnchor() throws {
    let fixture = anchorFixture()
    let weightSum = fixture.weights.reduce(0.0, +)
    try expect(abs(weightSum - 1.0) <= 1e-14 && fixture.particles.count >= 20, "anchor weights: sum \(weightSum), support \(fixture.particles.count)")
    say(try checkGrabWeightShape())
    let mass = 0.03
    let omega = 26.0
    let zeta = 0.9
    let k = omega * omega * mass
    let c = 2.0 * zeta * omega * mass
    let cap = max(2.0, mass * 9.81)
    let h = substepH
    let dofByParticle = identityDOFs(fixture.positions.count)
    let dofCount = 2 * fixture.positions.count
    let direction = Vec2(x: cos(0.7), y: sin(0.7))
    let all = Array(0..<fixture.positions.count)
    let start = fixture.positions
    var deformed = fixture.positions
    var random = SplitMix(state: 7)
    for index in deformed.indices { deformed[index] += Vec2(x: random.unit(), y: random.unit()) * 1e-3 }

    typealias Builder = (Double) -> HuberAnchor
    let builders: [(String, Builder)] = [
        ("grab", { r in
            let a = HuberAnchor.grab(particles: fixture.particles, weights: fixture.weights, target: .zero, stiffness: k, forceCap: cap).anchor(positions: deformed)
            return HuberAnchor.grab(particles: fixture.particles, weights: fixture.weights, target: a - direction * r, stiffness: k, forceCap: cap)
        }),
        ("hand damping", { r in
            let probe = HuberAnchor.grab(particles: fixture.particles, weights: fixture.weights, target: .zero, stiffness: 1.0, forceCap: 1.0)
            let travel = probe.anchor(positions: deformed) - probe.anchor(positions: start)
            return HuberAnchor.handDamping(
                particles: fixture.particles, weights: fixture.weights, startPositions: start, handStart: .zero,
                handEnd: travel - direction * r, damping: c, forceCap: cap, h: h
            )
        }),
        ("move", { r in
            let probe = HuberAnchor.move(particles: all, masses: fixture.masses, target: .zero, stiffness: k, forceCap: cap)
            return HuberAnchor.move(particles: all, masses: fixture.masses, target: probe.anchor(positions: deformed) - direction * r, stiffness: k, forceCap: cap)
        }),
    ]
    for (name, build) in builders {
        let kink = build(0.0).kinkRadius
        let below = build(kink * (1.0 - 1e-12)).evaluate(positions: deformed, dofByParticle: dofByParticle).denseGradient(dofCount: dofCount)
        let above = build(kink * (1.0 + 1e-12)).evaluate(positions: deformed, dofByParticle: dofByParticle).denseGradient(dofCount: dofCount)
        let jump = norm(difference(above, below)) / norm(above)
        try expect(jump <= 1e-9, "\(name): gradient jump at r_c \(jump)")
        var worstGradient = 0.0
        var worstHessian = 0.0
        var worstEigen = 0.0
        var maxForce = 0.0
        var worstReadout = 0.0
        var worstUniform = 0.0
        var rowProblems: [String] = []
        for fraction in [0.5, 1.0 - 1e-9, 1.0 + 1e-9, 3.0] {
            let term = build(fraction * kink)
            let label = "\(name) r/r_c=\(fraction)"
            let contribution = term.evaluate(positions: deformed, dofByParticle: dofByParticle)
            let gradient = contribution.denseGradient(dofCount: dofCount)
            let numeric = finiteDifferenceGradient(positions: deformed, dofByParticle: dofByParticle, dofCount: dofCount, step: 1e-7 * kink) {
                term.evaluate(positions: $0, dofByParticle: dofByParticle).energy
            }
            let error = norm(difference(numeric, gradient)) / norm(gradient)
            worstGradient = max(worstGradient, error)
            try expect(error <= 1e-6, "\(label): gradient FD error \(error)")
            let hessian = denseHessian(contribution, dofCount: dofCount)
            if fraction == 0.5 || fraction == 3.0 {
                let numericHessian = finiteDifferenceHessian(positions: deformed, dofByParticle: dofByParticle, dofCount: dofCount, step: 1e-6 * kink) {
                    term.evaluate(positions: $0, dofByParticle: dofByParticle).denseGradient(dofCount: dofCount)
                }
                let hessianError = maxAbsDifference(numericHessian, hessian) / max(maxAbs(numericHessian), term.stiffness * (term.weights.max()! * term.weights.max()!))
                worstHessian = max(worstHessian, hessianError)
                try expect(hessianError <= 1e-6, "\(label): Hessian FD error \(hessianError)")
            }
            let spectrum = try checkPSD(hessian, rankOne: false, label: label)
            worstEigen = min(worstEigen, spectrum.min / spectrum.max)
            let forceVector = term.force(positions: deformed)
            let force = forceVector.length
            maxForce = max(maxForce, force)
            try expect(force <= term.forceCap * (1.0 + 1e-12), "\(label): force \(force) above cap \(term.forceCap)")
            // Readout sign: the weights sum to 1, so -dE/da is minus the particle gradients summed, and it points from
            // the anchor back toward the target.
            var gradientSum = Vec2.zero
            for particle in 0..<fixture.positions.count { gradientSum += Vec2(x: gradient[2 * particle], y: gradient[2 * particle + 1]) }
            let readout = (forceVector + gradientSum).length / term.forceCap
            worstReadout = max(worstReadout, readout)
            try expect(readout <= 1e-12 && Vec2.dot(forceVector, term.anchor(positions: deformed) - term.target) < 0.0,
                       "\(label): force readout \(forceVector) is not -sum(dE/dx_i) \(gradientSum * -1.0)")
            if name == "move" && (fraction == 0.5 || fraction == 3.0) {
                // Uniform acceleration field: -dE/dx_i / m_i is the same vector for every particle.
                let reference = Vec2(x: gradient[0], y: gradient[1]) / fixture.masses[0]
                for particle in 0..<fixture.positions.count {
                    let perMass = Vec2(x: gradient[2 * particle], y: gradient[2 * particle + 1]) / fixture.masses[particle]
                    worstUniform = max(worstUniform, (perMass - reference).length / reference.length)
                }
                try expect(worstUniform <= 1e-12, "\(label): move force per mass is not uniform (\(worstUniform))")
            }
            if contribution.rows.count != (fraction <= 1.0 ? 2 : 1) { rowProblems.append("\(label): \(contribution.rows.count) rows") }
        }
        let cap3 = build(3.0 * kink).force(positions: deformed).length
        let uniform = name == "move" ? " force/m_i spread=\(worstUniform)" : ""
        say("\(name): k=\(build(0.0).stiffness) F=\(cap) r_c=\(kink) support=\(build(0.0).particles.count) gradFD=\(worstGradient) hessFD=\(worstHessian) minEig/maxEig=\(worstEigen) |force|max=\(maxForce) |force|(3r_c)=\(cap3) jump(r_c)=\(jump) |force+sum grad|/F=\(worstReadout)\(uniform)")
        try expect(abs(cap3 - cap) <= 1e-12 * cap, "\(name): saturated force \(cap3) is not the cap \(cap)")
        try expect(rowProblems.isEmpty, "row structure (two rows inside r_c, one beyond): \(rowProblems)")
    }
    // Hand damping in physical units: stiffness c/h, kink h*F_d/c, and D_hand = h*phi(|u|/h) with phi the (c, F_d)
    // Huber in velocity written out here; the builder places u = direction*r, so |u| = r.
    let hand = builders[1].1
    let criticalSpeed = cap / c
    func phi(_ v: Double) -> Double { v <= criticalSpeed ? 0.5 * c * v * v : cap * (v - 0.5 * criticalSpeed) }
    try expect(abs(hand(0.0).stiffness - c / h) <= 1e-14 * c / h && abs(hand(0.0).kinkRadius - h * criticalSpeed) <= 1e-14 * h * criticalSpeed,
               "hand damping: stiffness \(hand(0.0).stiffness) vs c/h \(c / h), kink \(hand(0.0).kinkRadius) vs h*F_d/c \(h * criticalSpeed)")
    var worstUnits = 0.0
    for fraction in [0.5, 3.0] {
        let r = fraction * h * criticalSpeed
        let energy = hand(r).evaluate(positions: deformed, dofByParticle: dofByParticle).energy
        let expected = h * phi(r / h)
        worstUnits = max(worstUnits, abs(energy - expected) / expected)
    }
    say("hand damping units: k=c/h=\(c / h) r_c=h*F_d/c=\(h * criticalSpeed) m; D_hand vs h*phi(|u|/h) at |u|/(h v_c)=0.5 and 3 max relative error \(worstUnits)")
    try expect(worstUnits <= 1e-10, "hand damping: D_hand differs from h*phi(|u|/h) by \(worstUnits)")
}

private func testG5RelativeDamping() throws {
    let fixture = anchorFixture()
    let dofByParticle = identityDOFs(fixture.positions.count)
    let shift = Vec2(x: 2.3e-3, y: -1.1e-3)
    let moved = fixture.positions.map { $0 + shift }
    let term = HuberAnchor.handDamping(
        particles: fixture.particles, weights: fixture.weights, startPositions: fixture.positions,
        handStart: Vec2(x: 0.5, y: 0.5), handEnd: Vec2(x: 0.5, y: 0.5) + shift, damping: 1.404, forceCap: 2.0, h: substepH
    )
    let contribution = term.evaluate(positions: moved, dofByParticle: dofByParticle)
    let gradient = norm(contribution.denseGradient(dofCount: 2 * fixture.positions.count))
    say("anchor co-moving with the hand: D_hand=\(contribution.energy) J |grad|=\(gradient) N")
    try expect(contribution.energy <= 1e-18 && gradient <= 1e-12, "hand damping acts on co-motion: D=\(contribution.energy), |grad|=\(gradient)")
}

// MARK: - Polygon overlap fixtures (O1-O5)

private struct PolygonPair {
    var positions: [Vec2]
    var first: [Ring]
    var second: [Ring]
}

private func makePair(first: [([Vec2], RingRole)], second: [([Vec2], RingRole)]) -> PolygonPair {
    var positions: [Vec2] = []
    func rings(_ list: [([Vec2], RingRole)]) -> [Ring] {
        list.map { vertices, role in
            let start = positions.count
            positions.append(contentsOf: vertices)
            return Ring(indices: Array(start..<positions.count), role: role)
        }
    }
    let firstRings = rings(first)
    let secondRings = rings(second)
    return PolygonPair(positions: positions, first: firstRings, second: secondRings)
}

private func transform(_ points: [Vec2], rotate angle: Double, about pivot: Vec2 = .zero, shift: Vec2 = .zero) -> [Vec2] {
    points.map { p in
        let d = p - pivot
        return pivot + Vec2(x: cos(angle) * d.x - sin(angle) * d.y, y: sin(angle) * d.x + cos(angle) * d.y) + shift
    }
}

private func regular(_ count: Int, radius: Double, center: Vec2, phase: Double) -> [Vec2] {
    (0..<count).map { k in
        let angle = phase + 2.0 * Double.pi * Double(k) / Double(count)
        return center + Vec2(x: radius * cos(angle), y: radius * sin(angle))
    }
}

private func rectangle(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [Vec2] {
    [Vec2(x: x0, y: y0), Vec2(x: x1, y: y0), Vec2(x: x1, y: y1), Vec2(x: x0, y: y1)]
}

private func star(center: Vec2, outer: Double, inner: Double, phase: Double) -> [Vec2] {
    (0..<10).map { k in
        let angle = phase + Double.pi / 2.0 + Double.pi * Double(k) / 5.0
        let r = k % 2 == 0 ? outer : inner
        return center + Vec2(x: r * cos(angle), y: r * sin(angle))
    }
}

private func shoelace(_ points: [Vec2]) -> Double {
    var twice = 0.0
    for k in points.indices { twice += Vec2.cross(points[k] - points[0], points[(k + 1) % points.count] - points[0]) }
    return 0.5 * twice
}

/// Sutherland-Hodgman clip of any simple subject by a convex CCW clip polygon; the shoelace area of the output is the
/// exact overlap area (bridging edges of a nonconvex subject have zero net area).
private func clippedArea(subject: [Vec2], convexClip: [Vec2]) -> Double {
    var output = shoelace(subject) < 0.0 ? Array(subject.reversed()) : subject
    let clip = shoelace(convexClip) < 0.0 ? Array(convexClip.reversed()) : convexClip
    for k in clip.indices {
        let a = clip[k]
        let b = clip[(k + 1) % clip.count]
        let input = output
        output = []
        if input.isEmpty { break }
        func inside(_ p: Vec2) -> Bool { Vec2.cross(b - a, p - a) >= 0.0 }
        func cut(_ p: Vec2, _ q: Vec2) -> Vec2 {
            let t = Vec2.cross(b - a, a - p) / Vec2.cross(b - a, q - p)
            return p + (q - p) * t
        }
        for index in input.indices {
            let current = input[index]
            let previous = input[(index + input.count - 1) % input.count]
            if inside(current) {
                if !inside(previous) { output.append(cut(previous, current)) }
                output.append(current)
            } else if inside(previous) {
                output.append(cut(previous, current))
            }
        }
    }
    return output.count < 3 ? 0.0 : abs(shoelace(output))
}

private struct OverlapCase {
    let name: String
    let pair: PolygonPair
    let reference: Double?
}

private func wobblyCircle(center: Vec2, radius: Double, count: Int, seed: UInt64) -> [Vec2] {
    var random = SplitMix(state: seed)
    return (0..<count).map { k in
        let angle = 2.0 * Double.pi * Double(k) / Double(count)
        let r = radius * (1.0 + 0.03 * random.unit())
        return center + Vec2(x: r * cos(angle), y: r * sin(angle))
    }
}

private func generalOverlapCases() -> [OverlapCase] {
    var cases: [OverlapCase] = []
    let hexagon = regular(6, radius: 0.1, center: .zero, phase: 0.1)
    let square = transform(rectangle(-0.08, -0.08, 0.08, 0.08), rotate: 0.37, shift: Vec2(x: 0.09, y: 0.03))
    cases.append(OverlapCase(name: "convex-convex", pair: makePair(first: [(hexagon, .outer)], second: [(square, .outer)]), reference: clippedArea(subject: hexagon, convexClip: square)))

    let starShape = star(center: .zero, outer: 0.12, inner: 0.05, phase: 0.05)
    let bar = transform(rectangle(-0.2, -0.08, 0.2, -0.06), rotate: 0.02)
    cases.append(OverlapCase(name: "star-bar two components", pair: makePair(first: [(starShape, .outer)], second: [(bar, .outer)]), reference: clippedArea(subject: starShape, convexClip: bar)))

    let u = [
        Vec2(x: 0.0, y: 0.0), Vec2(x: 0.3, y: 0.0), Vec2(x: 0.3, y: 0.3), Vec2(x: 0.2, y: 0.3),
        Vec2(x: 0.2, y: 0.1), Vec2(x: 0.1, y: 0.1), Vec2(x: 0.1, y: 0.3), Vec2(x: 0.0, y: 0.3),
    ]
    let pivot = Vec2(x: 0.15, y: 0.3)
    let offset = Vec2(x: 0.004, y: -0.013)
    let pi = transform([
        Vec2(x: -0.05, y: 0.2), Vec2(x: 0.05, y: 0.2), Vec2(x: 0.05, y: 0.3), Vec2(x: 0.25, y: 0.3),
        Vec2(x: 0.25, y: 0.2), Vec2(x: 0.35, y: 0.2), Vec2(x: 0.35, y: 0.4), Vec2(x: -0.05, y: 0.4),
    ], rotate: 0.03, about: pivot, shift: offset)
    let piPieces = [rectangle(-0.05, 0.2, 0.05, 0.3), rectangle(0.25, 0.2, 0.35, 0.3), rectangle(-0.05, 0.3, 0.35, 0.4)]
        .map { transform($0, rotate: 0.03, about: pivot, shift: offset) }
    cases.append(OverlapCase(name: "U vs inverted U", pair: makePair(first: [(u, .outer)], second: [(pi, .outer)]),
                             reference: piPieces.reduce(0.0) { $0 + clippedArea(subject: u, convexClip: $1) }))

    // Frame with a hole; the hole ring is given counterclockwise on purpose so ring orientation is inferred.
    let outer = rectangle(-0.2, -0.2, 0.2, 0.2)
    let hole = rectangle(-0.1, -0.1, 0.1, 0.1)
    let framePieces = [rectangle(-0.2, -0.2, 0.2, -0.1), rectangle(-0.2, 0.1, 0.2, 0.2), rectangle(-0.2, -0.1, -0.1, 0.1), rectangle(0.1, -0.1, 0.2, 0.1)]
    let crossing = transform(rectangle(-0.3, -0.03, 0.3, 0.04), rotate: 0.07, shift: Vec2(x: 0.003, y: 0.001))
    cases.append(OverlapCase(name: "frame with hole vs bar", pair: makePair(first: [(outer, .outer), (hole, .hole)], second: [(crossing, .outer)]),
                             reference: framePieces.reduce(0.0) { $0 + clippedArea(subject: crossing, convexClip: $1) }))

    let small = regular(6, radius: 0.03, center: Vec2(x: 0.01, y: 0.02), phase: 0.2)
    let big = transform(rectangle(-0.1, -0.1, 0.1, 0.1), rotate: 0.2)
    cases.append(OverlapCase(name: "containment", pair: makePair(first: [(small, .outer)], second: [(big, .outer)]), reference: abs(shoelace(small))))
    cases.append(OverlapCase(name: "containment reversed", pair: makePair(first: [(big, .outer)], second: [(small, .outer)]), reference: abs(shoelace(small))))

    let first = wobblyCircle(center: Vec2(x: 0.0, y: 0.0), radius: 0.15, count: 64, seed: 3)
    let second = wobblyCircle(center: Vec2(x: 0.2, y: 0.03), radius: 0.15, count: 64, seed: 4)
    cases.append(OverlapCase(name: "64-vertex balloons", pair: makePair(first: [(first, .outer)], second: [(second, .outer)]), reference: nil))
    return cases
}

private func overlap(_ pair: PolygonPair) -> PolygonOverlap {
    PolygonOverlapMath.overlap(positions: pair.positions, first: pair.first, second: pair.second)
}

private func swapped(_ pair: PolygonPair) -> PolygonPair { PolygonPair(positions: pair.positions, first: pair.second, second: pair.first) }

private func ringArea(_ pair: PolygonPair, _ ring: Ring) -> Double { abs(shoelace(ring.indices.map { pair.positions[$0] })) }

private func testO1OverlapArea() throws {
    var cases = generalOverlapCases()
    let hexagon = regular(6, radius: 0.05, center: .zero, phase: 0.0)
    cases.append(OverlapCase(name: "disjoint", pair: makePair(first: [(hexagon, .outer)], second: [(rectangle(0.25, -0.05, 0.35, 0.05), .outer)]), reference: 0.0))
    let u = [
        Vec2(x: 0.0, y: 0.0), Vec2(x: 0.3, y: 0.0), Vec2(x: 0.3, y: 0.3), Vec2(x: 0.2, y: 0.3),
        Vec2(x: 0.2, y: 0.1), Vec2(x: 0.1, y: 0.1), Vec2(x: 0.1, y: 0.3), Vec2(x: 0.0, y: 0.3),
    ]
    cases.append(OverlapCase(name: "disjoint in the notch", pair: makePair(first: [(u, .outer)], second: [(rectangle(0.12, 0.15, 0.18, 0.25), .outer)]), reference: 0.0))
    for test in cases {
        let result = overlap(test.pair)
        let reverse = overlap(swapped(test.pair)).area
        let scale = max(ringArea(test.pair, test.pair.first[0]), ringArea(test.pair, test.pair.second[0]))
        let symmetry = abs(result.area - reverse) / scale
        var line = "\(test.name): A=\(result.area) swapped=\(reverse)"
        if let reference = test.reference {
            let error = abs(result.area - reference) / scale
            line += " reference=\(reference) relative error=\(error)"
            try expect(error <= 1e-12, "\(test.name): area \(result.area) vs reference \(reference)")
        }
        say(line)
        try expect(symmetry <= 1e-13, "\(test.name): A(P,Q)=\(result.area) but A(Q,P)=\(reverse)")
        if test.reference == 0.0 { try expect(result.gradient.allSatisfy { $0 == .zero }, "\(test.name): disjoint gradient is not zero") }
    }
}

private func testO2OverlapJacobian() throws {
    for test in generalOverlapCases() {
        let pair = test.pair
        let dofByParticle = identityDOFs(pair.positions.count)
        let dofCount = 2 * pair.positions.count
        let result = overlap(pair)
        let gradient = result.gradient.flatMap { [$0.x, $0.y] }
        let numeric = finiteDifferenceGradient(positions: pair.positions, dofByParticle: dofByParticle, dofCount: dofCount, step: 1e-8) {
            PolygonOverlapMath.overlap(positions: $0, first: pair.first, second: pair.second).area
        }
        let error = norm(difference(numeric, gradient)) / max(norm(gradient), norm(numeric))
        var translation = Vec2.zero
        var rotation = 0.0
        var magnitude = 0.0
        let center = pair.positions.reduce(Vec2.zero, +) / Double(pair.positions.count)
        for (particle, value) in result.gradient.enumerated() {
            translation += value
            rotation += Vec2.cross(pair.positions[particle] - center, value)
            magnitude += value.length
        }
        say("\(test.name): A=\(result.area) Jacobian FD relative error=\(error) |sum grad|=\(translation.length) sum x cross grad=\(rotation) (sum |grad|=\(magnitude))")
        try expect(error <= 1e-6, "\(test.name): Jacobian FD error \(error)")
        try expect(translation.length <= 1e-12 * magnitude && abs(rotation) <= 1e-12 * magnitude * 0.3,
                   "\(test.name): Jacobian not translation/rotation invariant (\(translation.length), \(rotation))")
    }
}

/// First domain scaled about its vertex centroid by (1 - s): the erosion that defines the tie rule.
private func eroded(_ pair: PolygonPair, by s: Double) -> PolygonPair {
    var result = pair
    let indices = pair.first.flatMap(\.indices)
    let center = indices.reduce(Vec2.zero) { $0 + pair.positions[$1] } / Double(indices.count)
    for index in indices { result.positions[index] = center + (pair.positions[index] - center) * (1.0 - s) }
    return result
}

private func testO3DegenerateTies() throws {
    let q = 0.125
    let hexagon = regular(6, radius: 0.1, center: Vec2(x: 0.02, y: -0.01), phase: 0.3)
    let cases: [(String, PolygonPair, Double, Bool)] = [
        ("identical hexagons", makePair(first: [(hexagon, .outer)], second: [(hexagon, .outer)]), abs(shoelace(hexagon)), false),
        ("collinear same direction", makePair(first: [(rectangle(0.0, 0.0, 2 * q, q), .outer)], second: [(rectangle(q, 0.0, 3 * q, q), .outer)]), q * q, false),
        ("collinear opposite (edge touch)", makePair(first: [(rectangle(0.0, 0.0, q, q), .outer)], second: [(rectangle(q, 0.5 * q, 2 * q, 1.5 * q), .outer)]), 0.0, false),
        ("vertex coincidence", makePair(first: [(rectangle(0.0, 0.0, 2 * q, 2 * q), .outer)],
                                        second: [([Vec2(x: 0.0, y: 0.0), Vec2(x: q, y: q), Vec2(x: 0.0, y: 2 * q), Vec2(x: -q, y: q)], .outer)]), q * q, true),
        ("vertex on edge", makePair(first: [(rectangle(0.0, 0.0, 2 * q, 2 * q), .outer)],
                                    second: [([Vec2(x: q, y: 0.0), Vec2(x: 1.5 * q, y: q), Vec2(x: 0.5 * q, y: q)], .outer)]), 0.5 * q * q, true),
        ("edge through vertex", makePair(first: [(rectangle(0.0, 0.0, 2 * q, 2 * q), .outer)],
                                         second: [([Vec2(x: q, y: 0.0), Vec2(x: 1.5 * q, y: -0.5 * q), Vec2(x: 1.5 * q, y: 0.5 * q)], .outer)]), 0.125 * q * q, true),
    ]
    for (name, pair, expected, differentiable) in cases {
        let result = overlap(pair)
        let again = overlap(pair)
        try expect(result.area == again.area && zip(result.gradient, again.gradient).allSatisfy { $0 == $1 }, "\(name): not deterministic")
        let areaError = abs(result.area - expected) / max(expected, q * q)
        let reverse = overlap(swapped(pair)).area
        try expect(areaError <= 1e-13 && abs(reverse - result.area) <= 1e-13 * q * q, "\(name): area \(result.area) (swapped \(reverse)) vs exact \(expected)")
        let limit = overlap(eroded(pair, by: 1e-9))
        let scale = max(result.gradient.reduce(0.0) { max($0, $1.length) }, q)
        let limitError = zip(result.gradient, limit.gradient).reduce(0.0) { max($0, ($1.0 - $1.1).length) } / scale
        var line = "\(name): A=\(result.area) exact=\(expected) eroded-limit gradient error=\(limitError)"
        try expect(limitError <= 1e-6, "\(name): gradient differs from the eroded-first-domain limit by \(limitError)")
        if differentiable {
            let dofByParticle = identityDOFs(pair.positions.count)
            let numeric = finiteDifferenceGradient(positions: pair.positions, dofByParticle: dofByParticle, dofCount: 2 * pair.positions.count, step: 1e-9) {
                PolygonOverlapMath.overlap(positions: $0, first: pair.first, second: pair.second).area
            }
            let gradient = result.gradient.flatMap { [$0.x, $0.y] }
            let error = norm(difference(numeric, gradient)) / norm(gradient)
            line += " C1 FD error=\(error)"
            try expect(error <= 1e-5, "\(name): FD error \(error) at a C1 degeneracy")
        }
        say(line)
    }
}

private func balloonPair(separation: Double) -> PolygonPair {
    let first = wobblyCircle(center: .zero, radius: 0.15, count: 64, seed: 3)
    let second = wobblyCircle(center: Vec2(x: separation, y: 0.02), radius: 0.15, count: 64, seed: 4)
    return makePair(first: [(first, .outer)], second: [(second, .outer)])
}

private func separationFor(area: Double) -> Double {
    var low = 0.0
    var high = 0.4
    for _ in 0..<100 {
        let middle = 0.5 * (low + high)
        if overlap(balloonPair(separation: middle)).area > area { low = middle } else { high = middle }
    }
    return 0.5 * (low + high)
}

private func separationPotential() -> SeparationPotential {
    SeparationPotential(
        pressure: SeparationPotential.pressure(normalAreas: [Double.pi * 0.15 * 0.15]),
        saturationArea: SeparationPotential.defaultSaturationArea
    )
}

private func testO4SeparationDerivatives() throws {
    let potential = separationPotential()
    let ac = potential.saturationArea
    for targetArea in [0.4 * ac, 0.9 * ac, 3.0 * ac, 0.3 * Double.pi * 0.15 * 0.15] {
        let pair = balloonPair(separation: separationFor(area: targetArea))
        let dofByParticle = identityDOFs(pair.positions.count)
        let dofCount = 2 * pair.positions.count
        let result = overlap(pair)
        let contribution = potential.evaluate(overlap: result, dofByParticle: dofByParticle)
        let gradient = contribution.denseGradient(dofCount: dofCount)
        let numeric = finiteDifferenceGradient(positions: pair.positions, dofByParticle: dofByParticle, dofCount: dofCount, step: 1e-8) {
            potential.energy(area: PolygonOverlapMath.overlap(positions: $0, first: pair.first, second: pair.second).area)
        }
        let error = norm(difference(numeric, gradient)) / norm(gradient)
        let areaGradient = result.gradient.flatMap { [$0.x, $0.y] }
        let label = "A/A_c=\(result.area / ac)"
        if result.area <= ac {
            try expect(contribution.rows.count == 1 && contribution.baseGradient.isEmpty, "\(label): quadratic segment must be one row")
            let row = contribution.rows[0]
            var dense = Array(repeating: 0.0, count: dofCount)
            for entry in row.jacobian { dense[entry.dof] = entry.value }
            try expect(abs(row.secondDerivative - potential.pressure / ac) <= 1e-12 * potential.pressure / ac
                       && abs(row.firstDerivative - potential.pressure * result.area / ac) <= 1e-12 * potential.pressure
                       && dense == areaGradient, "\(label): row is not (P A/A_c, P/A_c, grad A)")
        } else {
            try expect(contribution.rows.isEmpty, "\(label): linear segment must not add a row")
            let base = contribution.denseGradient(dofCount: dofCount)
            let expected = areaGradient.map { potential.pressure * $0 }
            try expect(norm(difference(base, expected)) <= 1e-14 * norm(expected), "\(label): linear gradient is not P*grad A")
        }
        say("\(label): E_sep=\(contribution.energy) J rows=\(contribution.rows.count) FD relative error=\(error)")
        try expect(error <= 1e-6, "\(label): E_sep gradient FD error \(error)")
    }
    let below = Huber.slope(ac * (1.0 - 1e-12), stiffness: 1.0 / ac, cap: 1.0)
    let above = Huber.slope(ac * (1.0 + 1e-12), stiffness: 1.0 / ac, cap: 1.0)
    let valueJump = abs(potential.energy(area: ac * (1.0 + 1e-12)) - potential.energy(area: ac * (1.0 - 1e-12))) / (potential.pressure * ac)
    say("Hub at A_c: slope jump=\(abs(above - below)) value jump/(P A_c)=\(valueJump)")
    try expect(abs(above - below) <= 1e-9 && valueJump <= 1e-9, "Hub is not C1 at A_c")
}

/// Proper crossings of the two single-ring boundaries, edge parameters taken half-open so a vertex counts once.
private func boundaryCrossings(_ pair: PolygonPair) -> [Vec2] {
    let a = pair.first[0].indices
    let b = pair.second[0].indices
    var points: [Vec2] = []
    for i in a.indices {
        let p = pair.positions[a[i]]
        let d = pair.positions[a[(i + 1) % a.count]] - p
        for j in b.indices {
            let c = pair.positions[b[j]]
            let g = pair.positions[b[(j + 1) % b.count]] - c
            let denominator = Vec2.cross(d, g)
            if denominator == 0.0 { continue }
            let t = Vec2.cross(c - p, g) / denominator
            let u = Vec2.cross(c - p, d) / denominator
            if t >= 0.0 && t < 1.0 && u >= 0.0 && u < 1.0 { points.append(p + d * t) }
        }
    }
    return points
}

private func testO5SeparationBounds() throws {
    let potential = separationPotential()
    // Smaller-body rule for l_ref, in both argument orders.
    let smallArea = Double.pi * 0.1 * 0.1
    let bigArea = Double.pi * 0.15 * 0.15
    let smallerPressure = SeparationPotential.defaultForce / (2.0 * 0.1)
    for areas in [[smallArea, bigArea], [bigArea, smallArea]] {
        let value = SeparationPotential.pressure(normalAreas: areas)
        try expect(abs(value - smallerPressure) <= 1e-14 * smallerPressure, "P_sep(\(areas))=\(value), expected F_sep/(2 sqrt(A_small/pi))=\(smallerPressure)")
    }
    // Net force on one body: for a single lens, the net area gradient over the first body's particles has the length
    // of the chord between the two boundary crossings, so the net E_sep force is P_sep*Hub'*chord, at most
    // F_sep*chord/l_ref <= F_sep*D/l_ref with D the body's diameter.
    let lRef = 2.0 * sqrt(bigArea / Double.pi)
    var worstEnergy = -Double.infinity
    var worstChord = 0.0
    var maxNetRatio = 0.0
    var maxBoundRatio = 0.0
    var lensSteps = 0
    var maxArea = 0.0
    for step in 0...40 {
        let pair = balloonPair(separation: 0.31 - 0.3 * Double(step) / 40.0)
        let result = overlap(pair)
        maxArea = max(maxArea, result.area)
        let contribution = potential.evaluate(overlap: result, dofByParticle: identityDOFs(pair.positions.count))
        worstEnergy = max(worstEnergy, contribution.energy - potential.pressure * result.area)
        let crossings = boundaryCrossings(pair)
        if result.area <= 0.0 || crossings.count != 2 { continue }
        lensSteps += 1
        let gradient = contribution.denseGradient(dofCount: 2 * pair.positions.count)
        var netArea = Vec2.zero
        var netForce = Vec2.zero
        var diameter = 0.0
        let firstIndices = pair.first[0].indices
        for particle in firstIndices {
            netArea += result.gradient[particle]
            netForce += Vec2(x: gradient[2 * particle], y: gradient[2 * particle + 1])
            for other in firstIndices { diameter = max(diameter, (pair.positions[particle] - pair.positions[other]).length) }
        }
        let chord = (crossings[0] - crossings[1]).length
        worstChord = max(worstChord, abs(netArea.length - chord) / chord)
        maxNetRatio = max(maxNetRatio, netForce.length / SeparationPotential.defaultForce)
        maxBoundRatio = max(maxBoundRatio, netForce.length / (SeparationPotential.defaultForce * diameter / lRef))
    }
    say("sweep to A_ov=\(maxArea) m^2: max(E_sep - P A_ov)=\(worstEnergy) J; \(lensSteps) single-lens steps: ||sum_first dA/dx| - chord|/chord max=\(worstChord), |net E_sep force|/F_sep max=\(maxNetRatio), /(F_sep*D/l_ref) max=\(maxBoundRatio)")
    try expect(worstEnergy <= 1e-15, "E_sep exceeds P_sep*A_ov")
    try expect(lensSteps >= 20 && worstChord <= 1e-9, "net area gradient on one body is not the chord (\(worstChord), \(lensSteps) lens steps)")
    try expect(maxBoundRatio <= 1.0 + 1e-12, "net E_sep force on one body exceeds F_sep*D/l_ref (ratio \(maxBoundRatio))")
    // Design C.2 quoted values for round (l_ref ~= 0.306 m, P_sep ~= 0.33 N/m).
    let round = SeparationPotential(pressure: SeparationPotential.pressure(normalAreas: [Double.pi * 0.153 * 0.153]), saturationArea: SeparationPotential.defaultSaturationArea)
    let normalArea = Double.pi * 0.153 * 0.153
    let quoted = [(0.3, 7.2e-3), (0.4, 9.6e-3), (0.95, 2.3e-2)]
    var line = "round P_sep=\(round.pressure) N/m"
    for (fraction, expected) in quoted {
        let energy = round.energy(area: fraction * normalArea)
        line += " E(\(fraction))=\(energy)"
        try expect(abs(energy - expected) <= 0.02 * expected && energy <= round.pressure * fraction * normalArea, "round E_sep(\(fraction))=\(energy) vs quoted \(expected)")
    }
    say(line)
}

@main
private enum P3ContactMathTestMain {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let tests: [(String, () throws -> Void)] = [
            ("F0 friction mapping and smooth Coulomb pieces", testF0ScalarPieces),
            ("F1 friction row derivatives", testF1FrictionDerivatives),
            ("F2f friction Galilean invariance (function level)", testF2Galilean),
            ("F3f friction dissipation sign (F1 fixtures and F4 steps)", testF3DissipationSign),
            ("F4 static creep and sliding (single-particle implicit step)", testF4CreepAndSlide),
            ("G1 Huber anchor derivatives, C1 and force cap", testG1HuberAnchor),
            ("G5f hand damping ignores co-motion (function level)", testG5RelativeDamping),
            ("O1 overlap area", testO1OverlapArea),
            ("O2 overlap Jacobian", testO2OverlapJacobian),
            ("O3 overlap degenerate ties", testO3DegenerateTies),
            ("O4 E_sep derivatives and rows", testO4SeparationDerivatives),
            ("O5 E_sep energy and force bounds", testO5SeparationBounds),
        ]
        var passed = 0
        var failed = 0
        for (name, test) in tests {
            let id = String(name.split(separator: " ")[0])
            print("RUN \(name)")
            do {
                try test()
                passed += 1
                print("PASS \(id) \(name)")
            } catch {
                failed += 1
                print("FAIL \(id) \(name): \(error)")
            }
        }
        print("RESULT passed=\(passed) failed=\(failed) total=\(tests.count)")
        if failed > 0 { exit(1) }
    }
}
